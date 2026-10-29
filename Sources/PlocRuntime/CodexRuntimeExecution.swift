import Foundation
import PlocRuntimeProtocol

/// Uses the same provider with explicit synthetic or locally registered process preparation.
/// CLI paths are supplied locally; no ambient discovery or API fallback is performed.
public struct CodexRuntimeExecution: RuntimeExecution {
    let launcher: URL
    let executable: URL
    let directory: URL
    let sessionID: String?
    let reviewing: Bool
    let requestTimeout: TimeInterval
    let approvalTimeout: TimeInterval
    let registration: RuntimeLocalRegistration?
    public init(launcher: URL, executable: URL, directory: URL, sessionID: String? = nil,
                reviewing: Bool = false, requestTimeout: TimeInterval = 20, approvalTimeout: TimeInterval = 600) {
        registration = nil
        self.launcher = launcher; self.executable = executable; self.directory = directory
        self.sessionID = sessionID; self.reviewing = reviewing
        self.requestTimeout = requestTimeout; self.approvalTimeout = approvalTimeout
    }
    init(launcher: URL, executable: URL, directory: URL, registration: RuntimeLocalRegistration) {
        self.launcher = launcher; self.executable = executable; self.directory = directory; self.registration = registration
        sessionID = nil; reviewing = false; requestTimeout = 20; approvalTimeout = 600
    }
    public func prepare(runID: UUID, generation: UUID) async throws -> any PreparedRuntimeExecution {
        throw RuntimeFailure.invalidScope // Full engine context is mandatory for a provider.
    }
    public func prepare(context: RuntimeExecutionContext) async throws -> any PreparedRuntimeExecution {
        try Task.checkCancellation()
        guard requestTimeout.isFinite, requestTimeout > 0, requestTimeout <= 120,
              approvalTimeout.isFinite, approvalTimeout > 0, approvalTimeout <= 600 else { throw RuntimeFailure.malformed }
        let process: OwnedProcess
        if let registration {
            try registration.validate()
            process = try OwnedProcess.prepareRegistered(launcher: launcher, executable: executable,
                arguments: CodexProvider.arguments(reviewing: reviewing), directory: directory,
                registration: registration)
        } else {
            process = try OwnedProcess.prepareSynthetic(launcher: launcher, executable: executable,
                arguments: CodexProvider.arguments(reviewing: reviewing), directory: directory, mode: .stdio)
        }
        return CodexPreparedExecution(process: process, provider: CodexProvider(process: process, context: context,
            directory: directory, sessionID: sessionID, reviewing: reviewing,
            requestTimeout: requestTimeout, approvalTimeout: approvalTimeout))
    }
}

private struct CodexPreparedExecution: PreparedRuntimeExecution {
    let process: OwnedProcess
    let provider: CodexProvider
    var identity: RuntimeProcessRecord {
        let value = process.identity
        return .init(pid: value.pid, pgid: value.pgid, uid: value.uid, startSeconds: value.start.startSeconds,
            startMicroseconds: value.start.startMicroseconds, bootID: value.bootID)
    }
    func start() throws { try process.sendGO() }
    func collect() async throws -> RuntimeExecutionResult { try await provider.run() }
    func interrupt() async { await provider.interrupt() }
    func stop() -> Bool { process.close() && kill(-process.identity.pgid, 0) == -1 && errno == ESRCH }
}
