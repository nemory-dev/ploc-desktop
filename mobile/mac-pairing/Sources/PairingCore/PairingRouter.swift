import Foundation
import PlocRuntime

public actor PairingRouter {
    public let authority: PairingAuthority
    public let bridge: any PairingRuntimeBridge
    public init(authority: PairingAuthority, bridge: any PairingRuntimeBridge) {
        self.authority = authority; self.bridge = bridge
    }
    public init(authority: PairingAuthority, host: InProcessRuntimeHost) {
        self.authority = authority; bridge = SyntheticPairingBridge(host: host)
    }
    public func handle(path: String, bytes: Data) async throws -> Data {
        if path == "/v1/challenge" {
            guard bytes == Data("{}".utf8) else { throw PairingError.malformed }
            return try JSONSerialization.data(withJSONObject: ["nonce": try await authority.challenge()])
        }
        guard path == "/v1/request", bytes.count <= 100_000 else { throw PairingError.malformed }
        let proof = try JSONDecoder().decode(DeviceProof.self, from: bytes)
        switch try await authority.submitVerified(proof) {
        case .pairing(let response): return response
        case .authenticated(let deviceID, let body): return try await bridge.handle(body, deviceID: deviceID)
        }
    }
}
