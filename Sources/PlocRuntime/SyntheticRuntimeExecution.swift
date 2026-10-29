import Darwin
import Foundation
import PlocRuntimeProtocol

/// Trusted host-side adapter boundary. Client commands contain no executable, argv or environment.
public protocol RuntimeExecution: Sendable {
    func prepare(runID: UUID, generation: UUID) async throws -> any PreparedRuntimeExecution
    func prepare(context: RuntimeExecutionContext) async throws -> any PreparedRuntimeExecution
}

public extension RuntimeExecution {
    func prepare(context: RuntimeExecutionContext) async throws -> any PreparedRuntimeExecution {
        try await prepare(runID: context.run.id, generation: context.run.generation)
    }
}

/// Trusted engine callbacks; executables/configuration never arrive in a client command.
public struct RuntimeExecutionContext: Sendable {
    public let run: RuntimeRunSnapshot
    public let taskID: UUID
    public let storageID: UUID
    public let workspaceID: UUID
    public let serviceEpoch: UUID
    public let persistSession: @Sendable (String) async throws -> Void
    public let registerApproval: @Sendable (RuntimeApproval, any RuntimeApprovalWriter) async throws -> Void
    public let invalidateApprovals: @Sendable () async -> Void
    public let observeApproval: @Sendable (RuntimeApprovalScope) async throws -> Void
    public let publishTerminal: @Sendable (Data?, RuntimeTerminalSize?, Bool) async throws -> Void
    public let publishOutput: @Sendable (Data) async throws -> Void
}

/// start/stop are synchronous so the host's final generation check cannot yield before GO.
public protocol PreparedRuntimeExecution: Sendable {
    var identity: RuntimeProcessRecord { get }
    var sessionID: String? { get }
    var responseCursor: RuntimeResponseCursor? { get }
    var terminal: (any RuntimeTerminalController)? { get }
    func start() throws
    func collect() async throws -> RuntimeExecutionResult
    func interrupt() async
    /// True only when the adapter can confirm that its owned process group is gone.
    @discardableResult func stop() -> Bool
}

public extension PreparedRuntimeExecution {
    var sessionID: String? { nil }
    var responseCursor: RuntimeResponseCursor? { nil }
    var terminal: (any RuntimeTerminalController)? { nil }
    func interrupt() async { _ = stop() }
}

public struct RuntimeExecutionResult: Sendable {
    public let stdout: Data
    public let stderr: Data
    public let exitCode: Int32
    public let truncated: Bool
    public let interrupted: Bool
    public var assistantResponse: String?
    public var responseNotice: String?
    public init(stdout: Data, stderr: Data, exitCode: Int32, truncated: Bool, interrupted: Bool = false,
                assistantResponse: String? = nil, responseNotice: String? = nil) {
        self.stdout = stdout; self.stderr = stderr; self.exitCode = exitCode; self.truncated = truncated
        self.interrupted = interrupted
        self.assistantResponse = assistantResponse; self.responseNotice = responseNotice
    }
}

/// Explicit synthetic adapter only; OwnedProcess retains its temp-root and executable allowlists.
public struct SyntheticRuntimeExecution: RuntimeExecution {
    private let launcher: URL
    private let executable: URL
    private let directory: URL
    public init(launcher: URL, executable: URL, directory: URL) {
        self.launcher = launcher; self.executable = executable; self.directory = directory
    }
    public func prepare(runID: UUID, generation: UUID) async throws -> any PreparedRuntimeExecution {
        try Task.checkCancellation()
        return SyntheticPreparedExecution(process: try OwnedProcess.prepareSynthetic(launcher: launcher,
            executable: executable, directory: directory, mode: .stdio))
    }
}

private struct SyntheticPreparedExecution: PreparedRuntimeExecution {
    let process: OwnedProcess
    var identity: RuntimeProcessRecord {
        let value = process.identity
        return .init(pid: value.pid, pgid: value.pgid, uid: value.uid, startSeconds: value.start.startSeconds,
                     startMicroseconds: value.start.startMicroseconds, bootID: value.bootID)
    }
    func start() throws { try process.sendGO() }
    func collect() async throws -> RuntimeExecutionResult {
        let result = try await process.collect(timeout: 5)
        return .init(stdout: result.stdout, stderr: result.stderr, exitCode: result.exitCode, truncated: result.truncated)
    }
    func stop() -> Bool {
        guard process.close() else { return false }
        // A reaped leader does not prove that a remaining tool exited. Probe only;
        // a retired PGID alone is never authority to signal another process.
        return kill(-process.identity.pgid, 0) == -1 && errno == ESRCH
    }
}

/// The adapter actor owns the lease, sequence and final nonblocking syscall together.
public protocol RuntimeTerminalController: Sendable {
    func attach() async throws -> RuntimeTerminalLease
    func release(_ leaseID: UUID) async throws
    func validate(_ input: RuntimeTerminalInput) async throws
    func deliver(_ input: RuntimeTerminalInput) async -> RuntimeReceipt.Delivery
}
