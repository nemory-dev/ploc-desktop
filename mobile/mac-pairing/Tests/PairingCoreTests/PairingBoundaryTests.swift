import CryptoKit
import Foundation
import Testing
@testable import PairingCore

struct PairingBoundaryTests {
    let helpers = PairingAuthorityTests()
    @Test func consumedAndExpiredOffersCannotCreateAnotherPendingDevice() async throws {
        let root = try helpers.directory(); defer { try? FileManager.default.removeItem(at: root) }
        let host = try PairingAuthority(directory: root, hostID: String(repeating: "a", count: 64)), key = P256.Signing.PrivateKey(), other = P256.Signing.PrivateKey()
        let now = Date(), token = try await host.offer(now: now)
        let body = "{\"operation\":\"pair\",\"token\":\"\(token)\",\"name\":\"Android\"}"
        let expired = try await helpers.proof(host, key: key, body: body, now: now.addingTimeInterval(121))
        await #expect(throws: PairingError.self) { try await host.submit(expired, now: now.addingTimeInterval(121)) }
        let fresh = try await host.offer(), freshBody = "{\"operation\":\"pair\",\"token\":\"\(fresh)\",\"name\":\"Android\"}"
        _ = try await host.submit(helpers.proof(host, key: key, body: freshBody))
        await #expect(throws: PairingError.self) { try await host.submit(helpers.proof(host, key: other, body: freshBody)) }
        #expect(await host.pendingDevices().count == 1)
    }
    @Test func replayTamperingAndWrongKeyNeverAuthorizeRequests() async throws {
        let root = try helpers.directory(); defer { try? FileManager.default.removeItem(at: root) }
        let host = try PairingAuthority(directory: root, hostID: String(repeating: "a", count: 64)), key = P256.Signing.PrivateKey()
        let token = try await host.offer()
        let body = "{\"operation\":\"pair\",\"token\":\"\(token)\",\"name\":\"Android\"}"
        let first = try await helpers.proof(host, key: key, body: body)
        _ = try await host.submit(first)
        let device = try #require(await host.pendingDevices().first); try await host.approve(device.id)
        await #expect(throws: PairingError.self) { try await host.submit(first) }
        var changed = try await helpers.proof(host, key: key, body: "{\"operation\":\"state\"}")
        changed.body = Data(#"{"operation":"execute"}"#.utf8)
        let tampered = changed
        await #expect(throws: PairingError.self) { try await host.submit(tampered) }
        var wrong = try await helpers.proof(host, key: key, body: "{\"operation\":\"state\"}")
        wrong.publicKey = P256.Signing.PrivateKey().publicKey.derRepresentation
        let wrongKey = wrong
        await #expect(throws: PairingError.self) { try await host.submit(wrongKey) }
    }
    @Test func challengeExpiresAndOldChallengesDoNotSurviveRestart() async throws {
        let root = try helpers.directory(); defer { try? FileManager.default.removeItem(at: root) }
        let host = try PairingAuthority(directory: root, hostID: String(repeating: "a", count: 64)), key = P256.Signing.PrivateKey(), now = Date()
        let old = try await helpers.proof(host, key: key, body: "{\"operation\":\"state\"}", now: now)
        await #expect(throws: PairingError.self) { try await host.submit(old, now: now.addingTimeInterval(31)) }
        let proof = try await helpers.proof(host, key: key, body: "{\"operation\":\"state\"}")
        let restarted = try PairingAuthority(directory: root, hostID: String(repeating: "a", count: 64))
        await #expect(throws: PairingError.self) { try await restarted.submit(proof) }
    }
    @Test func failedGrantPersistenceNeverApprovesAndCorruptionIsNotEmptySuccess() async throws {
        let root = try helpers.directory(); defer { try? FileManager.default.removeItem(at: root) }
        let host = try PairingAuthority(directory: root, hostID: String(repeating: "a", count: 64)), key = P256.Signing.PrivateKey()
        let token = try await host.offer()
        _ = try await host.submit(helpers.proof(host, key: key, body: "{\"operation\":\"pair\",\"token\":\"\(token)\",\"name\":\"Android\"}"))
        let id = try #require(await host.pendingDevices().first?.id)
        let devices = root.appendingPathComponent("devices.json")
        try FileManager.default.createDirectory(at: devices, withIntermediateDirectories: false)
        await #expect(throws: (any Error).self) { try await host.approve(id) }
        #expect(await host.grants().isEmpty)
        try FileManager.default.removeItem(at: devices)
        try PrivateFiles.write(Data("invalid json".utf8), to: devices)
        #expect(throws: (any Error).self) { try PairingAuthority(directory: root, hostID: String(repeating: "a", count: 64)) }
    }
    @Test func outstandingChallengeBudgetCannotGrowWithoutBound() async throws {
        let root = try helpers.directory(); defer { try? FileManager.default.removeItem(at: root) }
        let host = try PairingAuthority(directory: root, hostID: String(repeating: "a", count: 64)), now = Date()
        for _ in 0..<128 { _ = try await host.challenge(now: now) }
        await #expect(throws: PairingError.self) { try await host.challenge(now: now) }
        #expect(try await host.challenge(now: now.addingTimeInterval(31)).count > 0)
    }
    @Test func approvedDeviceCanRepairLostHostInfoWithAFreshQr() async throws {
        let root = try helpers.directory(); defer { try? FileManager.default.removeItem(at: root) }
        let host = try PairingAuthority(directory: root, hostID: String(repeating: "a", count: 64)), key = P256.Signing.PrivateKey()
        func body(_ token: String) -> String { "{\"operation\":\"pair\",\"token\":\"\(token)\",\"name\":\"Android\"}" }
        let initialToken = try await host.offer()
        _ = try await host.submit(helpers.proof(host, key: key, body: body(initialToken)))
        let device = try #require(await host.pendingDevices().first)
        try await host.approve(device.id)
        let token = try await host.offer()
        let repaired = try await host.submit(helpers.proof(host, key: key, body: body(token)))
        #expect(String(decoding: repaired, as: UTF8.self) == #"{"status":"approved"}"#)
        #expect(await host.grants().count == 1)
        #expect(await host.pendingDevices().isEmpty)
    }
    @Test func signatureCannotMoveToAnotherHost() async throws {
        let firstRoot = try helpers.directory(), secondRoot = try helpers.directory()
        defer { try? FileManager.default.removeItem(at: firstRoot); try? FileManager.default.removeItem(at: secondRoot) }
        let first = try PairingAuthority(directory: firstRoot, hostID: String(repeating: "a", count: 64))
        let second = try PairingAuthority(directory: secondRoot, hostID: String(repeating: "b", count: 64))
        let key = P256.Signing.PrivateKey(), token = try await second.offer()
        let body = Data("{\"operation\":\"pair\",\"token\":\"\(token)\",\"name\":\"Android\"}".utf8)
        let nonce = try await second.challenge()
        // An unrelated paired host relays the victim's nonce but gets a signature in its own host domain.
        let proof = DeviceProof(publicKey: key.publicKey.derRepresentation, nonce: nonce, body: body,
            signature: try key.signature(for: PairingAuthority.message(hostID: String(repeating: "a", count: 64), nonce: nonce, body: body)).derRepresentation)
        await #expect(throws: PairingError.self) { try await second.submit(proof) }
        #expect(await second.pendingDevices().isEmpty)
        #expect(await first.grants().isEmpty)
    }
    @Test func httpRejectsSmugglingOversizeAndExtraRequests() throws {
        func request(_ headers: String, _ body: String = "{}") -> Data { Data(("POST /v1/challenge HTTP/1.1\r\n" + headers + "\r\n\r\n" + body).utf8) }
        #expect(try HTTPMessage.parse(request("Content-Length: 2"))?.path == "/v1/challenge")
        #expect(try HTTPMessage.parse(request("Content-Length: 3")) == nil)
        for data in [request("Content-Length: 2\r\nContent-Length: 2"), request("Content-Length: 2\r\nTransfer-Encoding: chunked"),
            request("Content-Length: 100001"), request("Content-Length: 1"), request("Content-Length: 2", "{}{}") ] {
            #expect(throws: PairingError.self) { try HTTPMessage.parse(data) }
        }
        #expect(throws: PairingError.self) { try HTTPMessage.parse(Data(repeating: 65, count: 8193)) }
    }
}
