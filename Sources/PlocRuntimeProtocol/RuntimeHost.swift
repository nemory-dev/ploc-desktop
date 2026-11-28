import Foundation

public protocol RuntimeHost: Sendable {
    func handshake(protocolMajor: Int) async throws -> RuntimeHandshake
    func health() async throws -> RuntimeHealth
    func execute(_ command: RuntimeCommand) async throws -> RuntimeReceipt
    /// Bounded IPC admission. Long operations return their durable receipt before completion.
    func accept(_ command: RuntimeCommand) async throws -> RuntimeReceipt
    func queryReceipt(_ commandID: UUID) async throws -> RuntimeReceipt
    func snapshot() async throws -> RuntimeSnapshot
    func events(after sequence: UInt64) async throws -> RuntimeEventPage
    func attachTerminal(runID: UUID) async throws -> RuntimeTerminalLease
    func releaseTerminal(leaseID: UUID) async throws
    func attachOutput(runID: UUID) async throws -> RuntimeOutputLease
    func releaseOutput(leaseID: UUID) async throws
    func workspaceState(_ route: RuntimeWorkspaceRoute) async throws -> RuntimeWorkspaceProjection
    func workspacePage(_ route: RuntimeWorkspaceRoute, cursor: RuntimeWorkspaceCursor?) async throws -> RuntimeWorkspacePage
    func workspaceScope() async throws -> RuntimeWorkspaceScope
}

public extension RuntimeHost {
    func accept(_ command: RuntimeCommand) async throws -> RuntimeReceipt { try await execute(command) }
    func workspaceScope() async throws -> RuntimeWorkspaceScope { throw RuntimeFailure.unsupported }
    func workspacePage(_ route: RuntimeWorkspaceRoute, cursor: RuntimeWorkspaceCursor?) async throws -> RuntimeWorkspacePage { throw RuntimeFailure.unsupported }
    func workspaceState(_ route: RuntimeWorkspaceRoute) async throws -> RuntimeWorkspaceProjection { throw RuntimeFailure.unsupported }
    func attachOutput(runID: UUID) async throws -> RuntimeOutputLease { throw RuntimeFailure.unsupported }
    func releaseOutput(leaseID: UUID) async throws { throw RuntimeFailure.unsupported }
}
