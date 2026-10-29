import CryptoKit
import Foundation
import Testing
@testable import PairingCore

struct PairingPrincipalTests {
    let helpers = PairingAuthorityTests()
    @Test func failedRevokePersistenceStillRejectsDeviceInThisSession() async throws {
        let root = try helpers.directory(); defer { try? FileManager.default.removeItem(at: root) }
        let authority = try PairingAuthority(directory: root, hostID: String(repeating: "a", count: 64))
        let key = P256.Signing.PrivateKey(), token = try await authority.offer()
        _ = try await authority.submit(helpers.proof(authority, key: key,
            body: "{\"operation\":\"pair\",\"token\":\"\(token)\",\"name\":\"Synthetic device\"}"))
        let id = try #require(await authority.pendingDevices().first?.id)
        try await authority.approve(id)
        let devices = root.appendingPathComponent("devices.json")
        try FileManager.default.removeItem(at: devices)
        try FileManager.default.createDirectory(at: devices, withIntermediateDirectories: false)
        await #expect(throws: (any Error).self) { try await authority.revoke(id) }
        await #expect(throws: (any Error).self) {
            try await authority.submit(helpers.proof(authority, key: key, body: #"{"operation":"state"}"#))
        }
    }
}

private actor PrincipalRecordingBridge: PairingRuntimeBridge {
    var devices: [String] = []
    func handle(_ body: Data, deviceID: String) async throws -> Data { devices.append(deviceID); return body }
}
extension PairingPrincipalTests {
    @Test func verifiedPrincipalComesFromSigningKeyAndNonceIsConsumedOnce() async throws {
        let root = try helpers.directory(); defer { try? FileManager.default.removeItem(at: root) }
        let authority = try PairingAuthority(directory: root, hostID: String(repeating: "a", count: 64))
        let key = P256.Signing.PrivateKey(), token = try await authority.offer()
        let pair = try await helpers.proof(authority, key: key, body: "{\"operation\":\"pair\",\"token\":\"\(token)\",\"name\":\"Synthetic\"}")
        guard case .pairing = try await authority.submitVerified(pair) else { Issue.record("Expected pairing status"); return }
        let id = try #require(await authority.pendingDevices().first?.id); try await authority.approve(id)
        let proof = try await helpers.proof(authority, key: key, body: #"{"operation":"state","deviceID":"forged"}"#)
        guard case .authenticated(let principal, let body) = try await authority.submitVerified(proof) else { Issue.record("Expected verified principal"); return }
        #expect(principal == PairingAuthority.digest(key.publicKey.derRepresentation)); #expect(body == proof.body)
        await #expect(throws: (any Error).self) { try await authority.submit(proof) }
        let bridge = PrincipalRecordingBridge(), router = PairingRouter(authority: authority, bridge: bridge)
        _ = try await router.handle(path: "/v1/request", bytes: JSONEncoder().encode(helpers.proof(authority, key: key,
            body: #"{"operation":"state","deviceID":"forged"}"#)))
        #expect(await bridge.devices == [id])
        let unknown = P256.Signing.PrivateKey()
        await #expect(throws: (any Error).self) {
            try await router.handle(path: "/v1/request", bytes: JSONEncoder().encode(helpers.proof(authority, key: unknown, body: #"{"operation":"state"}"#)))
        }
        #expect(await bridge.devices.count == 1)
    }
}
