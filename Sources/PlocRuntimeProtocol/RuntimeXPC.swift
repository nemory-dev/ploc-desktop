import Foundation

/// A bounded Codable envelope is the only IPC input; no arbitrary object graph or executable path.
@objc public protocol RuntimeXPC {
    func request(_ data: Data, reply: @escaping @Sendable (Data) -> Void)
}

public actor RuntimeWireSession {
    private let host: any RuntimeHost
    private var connected = false
    private var supportsTerminalLeases = false
    private var connectionGeneration = UUID()
    private var terminalLeases: Set<UUID> = []
    private var outputLeases: Set<UUID> = []
    public init(host: any RuntimeHost) { self.host = host }

    public func respond(_ data: Data) async -> Data {
        let reply: RuntimeReply
        do {
            guard data.count <= RuntimeLimits.maxPayload else { throw RuntimeFailure.payloadTooLarge }
            guard let request = try? JSONDecoder().decode(RuntimeRequest.self, from: data) else { throw RuntimeFailure.malformed }
            guard request.protocolMajor == RuntimeLimits.protocolMajor else {
                await disconnect()
                throw RuntimeFailure.versionMismatch
            }
            guard connected || request.operation == .handshake else { throw RuntimeFailure.handshakeRequired }
            reply = try await dispatch(request)
        } catch {
            reply = RuntimeReply(failure: (error as? RuntimeFailure) ?? .notReady)
        }
        // Every field is a JSON primitive. Encoding failure still returns an explicit error.
        guard let encoded = try? JSONEncoder().encode(reply) else { return Data(#"{"failure":"notReady"}"#.utf8) }
        guard encoded.count <= RuntimeLimits.maxPayload else { return Data(#"{"failure":"payloadTooLarge"}"#.utf8) }
        return encoded
    }

    public func disconnect() async {
        _ = await resetConnection()
    }

    private func resetConnection() async -> UUID {
        let generation = UUID()
        connected = false; connectionGeneration = generation
        supportsTerminalLeases = false
        let leases = terminalLeases; terminalLeases.removeAll()
        let readers = outputLeases; outputLeases.removeAll()
        for lease in leases { try? await host.releaseTerminal(leaseID: lease) }
        for lease in readers { try? await host.releaseOutput(leaseID: lease) }
        return generation
    }

    private func dispatch(_ request: RuntimeRequest) async throws -> RuntimeReply {
        switch request.operation {
        case .handshake:
            let generation = await resetConnection()
            let handshake = try await host.handshake(protocolMajor: request.protocolMajor)
            guard generation == connectionGeneration else { throw RuntimeFailure.connectionLost }
            connected = true
            supportsTerminalLeases = handshake.capabilities.contains(.terminalLeases)
            return .init(handshake: handshake)
        case .health: return .init(health: try await host.health())
        case .execute:
            guard let command = request.command else { throw RuntimeFailure.malformed }
            if supportsTerminalLeases && (command.kind == .terminalInput || command.kind == .terminalResize) {
                guard let id = command.terminalInput?.leaseID, terminalLeases.contains(id) else { throw RuntimeFailure.invalidScope }
            }
            return .init(receipt: try await host.accept(command))
        case .queryReceipt:
            guard let id = request.identifier else { throw RuntimeFailure.malformed }
            return .init(receipt: try await host.queryReceipt(id))
        case .snapshot: return .init(snapshot: try await host.snapshot())
        case .workspaceState: return .init(workspace: try await host.workspaceState(request.workspaceRoute ?? .single))
        case .workspacePage: return .init(workspacePage: try await host.workspacePage(request.workspaceRoute ?? .single, cursor: request.workspaceCursor))
        case .workspaceScope: return .init(workspaceScope: try await host.workspaceScope())
        case .events:
            guard let sequence = request.afterSequence else { throw RuntimeFailure.malformed }
            return .init(events: try await host.events(after: sequence))
        case .attachTerminal:
            guard let id = request.identifier else { throw RuntimeFailure.malformed }
            let generation = connectionGeneration
            let lease = try await host.attachTerminal(runID: id)
            guard connected, generation == connectionGeneration else {
                try? await host.releaseTerminal(leaseID: lease.leaseID)
                throw RuntimeFailure.connectionLost
            }
            terminalLeases.insert(lease.leaseID)
            return .init(terminal: lease)
        case .releaseTerminal:
            guard let id = request.identifier else { throw RuntimeFailure.malformed }
            guard supportsTerminalLeases else { throw RuntimeFailure.unsupported }
            guard terminalLeases.remove(id) != nil else { throw RuntimeFailure.invalidScope }
            try await host.releaseTerminal(leaseID: id)
            return .init()
        case .attachOutput:
            guard let id = request.identifier else { throw RuntimeFailure.malformed }
            let generation = connectionGeneration
            let lease = try await host.attachOutput(runID: id)
            guard connected, generation == connectionGeneration else {
                try? await host.releaseOutput(leaseID: lease.leaseID)
                throw RuntimeFailure.connectionLost
            }
            outputLeases.insert(lease.leaseID)
            return .init(outputLease: lease)
        case .releaseOutput:
            guard let id = request.identifier else { throw RuntimeFailure.malformed }
            guard outputLeases.remove(id) != nil else { throw RuntimeFailure.invalidScope }
            try await host.releaseOutput(leaseID: id)
            return .init()
        }
    }
}

/// G0 client accepts only an in-memory anonymous endpoint. Named services need G0.5 authentication.
public final class RuntimeXPCClient: RuntimeHost, @unchecked Sendable {
    private let connection: NSXPCConnection
    public init(endpoint: NSXPCListenerEndpoint) {
        connection = NSXPCConnection(listenerEndpoint: endpoint)
        connection.remoteObjectInterface = NSXPCInterface(with: RuntimeXPC.self)
        connection.resume()
    }
    public func invalidate() { connection.invalidate() }
    deinit { connection.invalidate() }

    private func call(_ request: RuntimeRequest) async throws -> RuntimeReply {
        let data = try JSONEncoder().encode(request)
        guard data.count <= RuntimeLimits.maxPayload else { throw RuntimeFailure.payloadTooLarge }
        let response: Data = try await withCheckedThrowingContinuation { continuation in
            let pending = PendingReply(continuation)
            // XPC propagates the sending thread's QoS to request/reply callbacks.
            // Keep interactive control traffic out of the default-QoS work backlog.
            let queue = DispatchQueue.global(qos: .userInitiated)
            queue.asyncAfter(deadline: .now() + 3) { pending.finish(.failure(RuntimeFailure.connectionLost)) }
            queue.async { [self] in
                guard pending.isPending else { return }
                guard let proxy = connection.remoteObjectProxyWithErrorHandler({ _ in
                    pending.finish(.failure(RuntimeFailure.connectionLost))
                }) as? RuntimeXPC else {
                    pending.finish(.failure(RuntimeFailure.connectionLost)); return
                }
                proxy.request(data) { pending.finish(.success($0)) }
            }
        }
        guard response.count <= RuntimeLimits.maxPayload else { throw RuntimeFailure.payloadTooLarge }
        let reply = try JSONDecoder().decode(RuntimeReply.self, from: response)
        if let failure = reply.failure { throw failure }
        return reply
    }
    public func handshake(protocolMajor: Int) async throws -> RuntimeHandshake {
        guard let value = try await call(.init(protocolMajor: protocolMajor, operation: .handshake)).handshake else { throw RuntimeFailure.malformed }
        return value
    }
    public func health() async throws -> RuntimeHealth {
        guard let value = try await call(.init(operation: .health)).health else { throw RuntimeFailure.malformed }
        return value
    }
    public func execute(_ command: RuntimeCommand) async throws -> RuntimeReceipt {
        guard let value = try await call(.init(operation: .execute, command: command)).receipt else { throw RuntimeFailure.malformed }
        return value
    }
    public func queryReceipt(_ commandID: UUID) async throws -> RuntimeReceipt {
        guard let value = try await call(.init(operation: .queryReceipt, identifier: commandID)).receipt else { throw RuntimeFailure.malformed }
        return value
    }
    public func snapshot() async throws -> RuntimeSnapshot {
        guard let value = try await call(.init(operation: .snapshot)).snapshot else { throw RuntimeFailure.malformed }
        return value
    }
    public func workspaceState(_ route: RuntimeWorkspaceRoute) async throws -> RuntimeWorkspaceProjection {
        guard let value = try await call(.init(operation: .workspaceState, workspaceRoute: route)).workspace else { throw RuntimeFailure.malformed }
        return value
    }
    public func workspacePage(_ route: RuntimeWorkspaceRoute, cursor: RuntimeWorkspaceCursor?) async throws -> RuntimeWorkspacePage {
        guard let value = try await call(.init(operation: .workspacePage, workspaceRoute: route, workspaceCursor: cursor)).workspacePage else { throw RuntimeFailure.malformed }
        return value
    }
    public func workspaceScope() async throws -> RuntimeWorkspaceScope {
        guard let value = try await call(.init(operation: .workspaceScope)).workspaceScope else { throw RuntimeFailure.malformed }
        return value
    }
    public func events(after sequence: UInt64) async throws -> RuntimeEventPage {
        guard let value = try await call(.init(operation: .events, afterSequence: sequence)).events else { throw RuntimeFailure.malformed }
        return value
    }
    public func attachTerminal(runID: UUID) async throws -> RuntimeTerminalLease {
        guard let value = try await call(.init(operation: .attachTerminal, identifier: runID)).terminal else { throw RuntimeFailure.malformed }
        return value
    }
    public func releaseTerminal(leaseID: UUID) async throws { _ = try await call(.init(operation: .releaseTerminal, identifier: leaseID)) }
    public func attachOutput(runID: UUID) async throws -> RuntimeOutputLease {
        guard let value = try await call(.init(operation: .attachOutput, identifier: runID)).outputLease else { throw RuntimeFailure.malformed }
        return value
    }
    public func releaseOutput(leaseID: UUID) async throws { _ = try await call(.init(operation: .releaseOutput, identifier: leaseID)) }
}

private final class PendingReply: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Data, any Error>?
    init(_ continuation: CheckedContinuation<Data, any Error>) { self.continuation = continuation }
    var isPending: Bool { lock.withLock { continuation != nil } }
    func finish(_ result: Result<Data, any Error>) {
        lock.lock()
        let pending = continuation
        continuation = nil
        lock.unlock()
        pending?.resume(with: result)
    }
}
