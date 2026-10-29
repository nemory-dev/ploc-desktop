import Darwin
import Foundation
import PlocRuntimeProtocol

/// Injection verifies rejection plumbing only, not OS code-signature enforcement (G0.5).
public struct RuntimePeerPolicy: Sendable {
    let expectedUID: uid_t
    let signatureCheck: @Sendable (pid_t) -> Bool
    public init(expectedUID: uid_t, signatureCheck: @escaping @Sendable (pid_t) -> Bool) {
        self.expectedUID = expectedUID; self.signatureCheck = signatureCheck
    }
    public func accepts(uid: uid_t, pid: pid_t) -> Bool { uid == expectedUID && signatureCheck(pid) }
}

/// Anonymous, same-process G0 harness. A supplied policy cannot admit another process.
public final class RuntimeXPCListener: NSObject, NSXPCListenerDelegate, @unchecked Sendable {
    private let listener = NSXPCListener.anonymous()
    private let host: any RuntimeHost
    private let policy: RuntimePeerPolicy
    private let lock = NSLock()
    private var connections: [NSXPCConnection] = []
    public var endpoint: NSXPCListenerEndpoint { listener.endpoint }
    public var acceptedConnectionCount: Int { lock.lock(); defer { lock.unlock() }; return connections.count }

    public init(host: any RuntimeHost, policy: RuntimePeerPolicy) {
        self.host = host; self.policy = policy
        super.init()
        listener.delegate = self
        listener.resume()
    }
    public func listener(_ listener: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection) -> Bool {
        guard connection.processIdentifier == getpid(),
              policy.accepts(uid: connection.effectiveUserIdentifier, pid: connection.processIdentifier) else { return false }
        connection.exportedInterface = NSXPCInterface(with: RuntimeXPC.self)
        let exported = RuntimeXPCExport(host: host)
        connection.exportedObject = exported
        connection.invalidationHandler = { Task { await exported.session.disconnect() } }
        connection.interruptionHandler = { Task { await exported.session.disconnect() } }
        lock.lock(); connections.append(connection); lock.unlock()
        connection.resume()
        return true
    }
    public func invalidate() {
        listener.invalidate()
        lock.lock(); let active = connections; connections.removeAll(); lock.unlock()
        for connection in active { connection.invalidate() }
    }
    deinit { invalidate() }
}

private final class RuntimeXPCExport: NSObject, RuntimeXPC, Sendable {
    let session: RuntimeWireSession
    init(host: any RuntimeHost) { session = RuntimeWireSession(host: host) }
    func request(_ data: Data, reply: @escaping @Sendable (Data) -> Void) {
        Task { reply(await session.respond(data)) }
    }
}
