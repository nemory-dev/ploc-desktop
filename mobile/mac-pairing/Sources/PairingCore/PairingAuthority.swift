import CryptoKit
import Foundation
import Security

public enum PairingError: Error { case denied, expired, malformed, capacity, storage }
public struct DeviceProof: Codable, Sendable {
    public var publicKey: Data
    public var nonce: String
    public var body: Data
    public var signature: Data
}
public enum PairingSubmission: Sendable {
    case pairing(Data)
    case authenticated(deviceID: String, body: Data)
}
public struct DeviceGrant: Codable, Identifiable, Sendable {
    public let id: String
    public let name: String
    public let publicKey: Data
}
private struct PairRequest: Decodable {
    let operation: String
    let token: String?
    let name: String?
}

/// TLS provides confidentiality and host authentication. This actor provides device proof,
/// explicit local consent, single-use challenges and a single synthetic-workspace grant.
public actor PairingAuthority {
    private struct Deadline {
        let wall: Date
        let uptime: UInt64
        init(now: Date, seconds: TimeInterval) {
            wall = now.addingTimeInterval(seconds)
            uptime = DispatchTime.now().uptimeNanoseconds + UInt64(seconds * 1_000_000_000)
        }
        func valid(_ now: Date) -> Bool { now < wall && DispatchTime.now().uptimeNanoseconds < uptime }
    }
    private let directory: URL
    private let hostID: String
    private var offered: (String, Deadline)?
    private var nonces: [String: Deadline] = [:]
    private var pending: [String: (DeviceGrant, Deadline)] = [:]
    private var allowed: [String: DeviceGrant]
    private let accessGate: WorkspaceAccessGate?
    private var storageBlocked = false

    public init(directory: URL, hostID: String, accessGate: WorkspaceAccessGate? = nil) throws {
        guard hostID.count == 64, hostID.allSatisfy({ "0123456789abcdef".contains($0) }) else { throw PairingError.malformed }
        self.hostID = hostID; self.accessGate = accessGate
        try PrivateFiles.validateDirectory(directory)
        self.directory = directory
        let file = directory.appendingPathComponent("devices.json")
        if let data = try PrivateFiles.read(file, maximum: 32_768) {
            try StrictJSONKeys.validate(data)
            let grants = try JSONDecoder().decode([DeviceGrant].self, from: data)
            guard grants.count <= 16, Set(grants.map(\.id)).count == grants.count else { throw PairingError.storage }
            for grant in grants {
                _ = try P256.Signing.PublicKey(derRepresentation: grant.publicKey)
                guard grant.id == Self.digest(grant.publicKey), (1...80).contains(grant.name.utf8.count),
                      !grant.name.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) else { throw PairingError.storage }
            }
            allowed = Dictionary(uniqueKeysWithValues: grants.map { ($0.id, $0) })
        } else { allowed = [:] }
        accessGate?.setRegisteredDevices(Set(allowed.keys))
    }
    public func offer(now: Date = Date()) throws -> String {
        guard !storageBlocked else { throw PairingError.storage }
        let value = try Self.random()
        offered = (value, Deadline(now: now, seconds: 120))
        return value
    }
    public func challenge(now: Date = Date()) throws -> String {
        nonces = nonces.filter { $0.value.valid(now) }
        guard nonces.count < 128 else { throw PairingError.capacity }
        let value = try Self.random()
        nonces[value] = Deadline(now: now, seconds: 30)
        return value
    }
    public func submit(_ proof: DeviceProof, now: Date = Date()) throws -> Data {
        switch try submitVerified(proof, now: now) {
        case .pairing(let result): return result
        case .authenticated(_, let body): return body
        }
    }
    public func submitVerified(_ proof: DeviceProof, now: Date = Date()) throws -> PairingSubmission {
        guard !storageBlocked, proof.body.count <= 65_536, proof.publicKey.count <= 256, proof.signature.count <= 80,
              let deadline = nonces.removeValue(forKey: proof.nonce), deadline.valid(now) else { throw PairingError.denied }
        let key = try P256.Signing.PublicKey(derRepresentation: proof.publicKey)
        let signature = try P256.Signing.ECDSASignature(derRepresentation: proof.signature)
        guard key.isValidSignature(signature, for: Self.message(hostID: hostID, nonce: proof.nonce, body: proof.body)) else { throw PairingError.denied }
        let id = Self.digest(proof.publicKey)
        let request = try? JSONDecoder().decode(PairRequest.self, from: proof.body)
        pending = pending.filter { $0.value.1.valid(now) }
        if let request, request.operation == "pair" {
            guard let offer = offered, offer.1.valid(now), request.token == offer.0,
                  let name = request.name, (1...80).contains(name.utf8.count),
                  !name.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }),
                  pending.count < 16 else { throw PairingError.denied }
            offered = nil // One presentation, including while local approval is pending.
            if allowed[id]?.publicKey == proof.publicKey { return .pairing(Data(#"{"status":"approved"}"#.utf8)) }
            guard allowed.count < 16 else { throw PairingError.capacity }
            pending[id] = (DeviceGrant(id: id, name: name, publicKey: proof.publicKey), Deadline(now: now, seconds: 120))
            return .pairing(Data(#"{"status":"pending"}"#.utf8))
        }
        if let request, request.operation == "pairStatus" {
            if allowed[id] != nil { return .pairing(Data(#"{"status":"approved"}"#.utf8)) }
            if pending[id] != nil { return .pairing(Data(#"{"status":"pending"}"#.utf8)) }
            throw PairingError.denied
        }
        guard let grant = allowed[id], grant.publicKey == proof.publicKey else { throw PairingError.denied }
        return .authenticated(deviceID: grant.id, body: proof.body)
    }
    public func pendingDevices(now: Date = Date()) -> [DeviceGrant] {
        pending = pending.filter { $0.value.1.valid(now) }
        return pending.values.map(\.0).sorted { $0.id < $1.id }
    }
    public func approve(_ id: String, now: Date = Date()) throws {
        guard let candidate = pending[id], candidate.1.valid(now), allowed.count < 16 else { throw PairingError.denied }
        var updated = allowed; updated[id] = candidate.0
        try save(updated)
        allowed = updated; pending.removeValue(forKey: id); accessGate?.addIdentity(id)
    }
    public func reject(_ id: String) { pending.removeValue(forKey: id) }
    public func revoke(_ id: String) throws {
        // Registration revocation closes the final command gate before disk I/O.
        accessGate?.revokeIdentity(id)
        allowed.removeValue(forKey: id); pending.removeValue(forKey: id)
        try save(allowed)
    }
    public func grants() -> [DeviceGrant] { allowed.values.sorted { $0.id < $1.id } }
    public func devices() -> [DeviceGrant] { grants() }
    private func save(_ updated: [String: DeviceGrant]) throws {
        do {
            try PrivateFiles.write(JSONEncoder().encode(updated.values.sorted { $0.id < $1.id }), to: directory.appendingPathComponent("devices.json"))
        } catch { storageBlocked = true; accessGate?.failClosed(); throw PairingError.storage }
    }
    public static func digest(_ data: Data) -> String { SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() }
    public static func message(hostID: String, nonce: String, body: Data) -> Data {
        Data(("ploc-device-v1\n" + hostID + "\n" + nonce + "\n" + digest(body)).utf8)
    }
    public static func random() throws -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        guard SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess else { throw PairingError.storage }
        return Data(bytes).base64EncodedString()
    }
}
