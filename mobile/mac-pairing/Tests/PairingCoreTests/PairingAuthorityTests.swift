import CryptoKit
import Foundation
import Testing
@testable import PairingCore

struct PairingAuthorityTests {
    func directory() throws -> URL {
        let url = URL(fileURLWithPath: "/private/tmp/ploc-pair-test-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        return url
    }
    func proof(_ host: PairingAuthority, key: P256.Signing.PrivateKey, body: String, now: Date = Date()) async throws -> DeviceProof {
        let nonce = try await host.challenge(now: now), bytes = Data(body.utf8)
        return DeviceProof(publicKey: key.publicKey.derRepresentation, nonce: nonce, body: bytes,
            signature: try key.signature(for: PairingAuthority.message(hostID: String(repeating: "a", count: 64), nonce: nonce, body: bytes)).derRepresentation)
    }
    @Test func pairingRequiresLocalApprovalAndSurvivesRestartThenRevokes() async throws {
        let root = try directory(); defer { try? FileManager.default.removeItem(at: root) }
        let host = try PairingAuthority(directory: root, hostID: String(repeating: "a", count: 64)), key = P256.Signing.PrivateKey()
        let token = try await host.offer()
        let body = "{\"operation\":\"pair\",\"token\":\"\(token)\",\"name\":\"Test Android\"}"
        _ = try await host.submit(proof(host, key: key, body: body))
        let device = try #require(await host.pendingDevices().first)
        let rpc = try await proof(host, key: key, body: "{\"operation\":\"state\"}")
        await #expect(throws: PairingError.self) { try await host.submit(rpc) }
        try await host.approve(device.id)
        #expect(try await host.submit(proof(host, key: key, body: "{\"operation\":\"state\"}")).count > 0)
        let restarted = try PairingAuthority(directory: root, hostID: String(repeating: "a", count: 64))
        #expect(await restarted.grants().count == 1)
        try await restarted.revoke(device.id)
        await #expect(throws: PairingError.self) {
            try await restarted.submit(proof(restarted, key: key, body: "{\"operation\":\"state\"}"))
        }
    }
}
