import Foundation
import Testing
@testable import PairingCore

private struct LifecycleBridge: PairingRuntimeBridge {
    func handle(_ body: Data, deviceID: String) async throws -> Data { Data("{}".utf8) }
}
private final class ListenerCompletion: @unchecked Sendable {
    private let lock = NSLock()
    private var result: Bool?
    var failed: Bool? { lock.withLock { result } }
    func finish(failed: Bool) { lock.withLock { result = failed } }
}
struct TLSServerLifecycleTests {
    @Test func stoppingBeforeStartCompletesPendingStartWithFailure() async throws {
        let root = try PairingAuthorityTests().directory(); defer { try? FileManager.default.removeItem(at: root) }
        let identity = try TLSIdentity(directory: root, advertisedHost: "127.0.0.1")
        let authority = try PairingAuthority(directory: root, hostID: PairingAuthority.digest(identity.certificate))
        let server = try TLSServer(bind: "127.0.0.1", port: 0, identity: identity,
            router: PairingRouter(authority: authority, bridge: LifecycleBridge()))
        server.stop()
        let completion = ListenerCompletion()
        let task = Task.detached {
            do { _ = try await server.start(); completion.finish(failed: false) }
            catch { completion.finish(failed: true) }
        }
        for _ in 0..<20 {
            if completion.failed != nil { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(completion.failed == true, "A cancelled listener must complete its start continuation")
        task.cancel(); server.stop()
    }
}
