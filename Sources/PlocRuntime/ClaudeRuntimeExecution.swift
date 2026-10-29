import Darwin
import Foundation
import PlocCore
import PlocRuntimeProtocol

/// Explicit synthetic opt-in. A3 must pass before using a personal workspace or real CLI.
public struct ClaudeRuntimeExecution: RuntimeExecution {
    let launcher: URL
    let executable: URL
    let directory: URL
    let sessionID: String
    let resuming: Bool
    let reviewing: Bool
    let responseFile: URL?
    public init(launcher: URL, executable: URL, directory: URL, sessionID: String,
                resuming: Bool = false, reviewing: Bool = false, responseFile: URL? = nil) {
        self.launcher = launcher; self.executable = executable; self.directory = directory
        self.sessionID = sessionID; self.resuming = resuming; self.reviewing = reviewing; self.responseFile = responseFile
    }
    public func prepare(runID: UUID, generation: UUID) async throws -> any PreparedRuntimeExecution {
        throw RuntimeFailure.invalidScope
    }
    public func prepare(context: RuntimeExecutionContext) async throws -> any PreparedRuntimeExecution {
        let root = try OwnedProcess.validateSyntheticRoot(directory)
        guard UUID(uuidString: sessionID) != nil,
              RuntimePath.canonical(executable).hasPrefix(root.path + "/") else { throw RuntimeFailure.invalidScope }
        let environment = try RuntimeLaunchEnvironment.synthetic(source: [:], root: root.path,
            executable: RuntimePath.canonical(executable))
        let auth = try await BoundedCommand.run(executable: executable,
            arguments: ["--settings", CLIConfiguration.claudeSettings(reviewing: true), "auth", "status", "--json"],
            directory: root, environment: environment, timeout: 15, limit: 16_384)
        guard auth.exitCode == 0, !auth.truncated else { throw RuntimeFailure.notReady }
        try CLIConfiguration.validateAuthentication(.claude, output: auth.stdout)
        try Task.checkCancellation()
        var cursor: ClaudeResponseCursor?
        // Never read the user's ~/.claude in the synthetic path.
        if let responseFile {
            guard RuntimePath.canonical(responseFile).hasPrefix(root.path + "/") else { throw RuntimeFailure.invalidScope }
            cursor = try ClaudeResponseReader.cursor(file: responseFile, sessionID: sessionID)
        }
        let arguments = CLIConfiguration.claudeArguments(sessionID: sessionID, resuming: resuming,
            prompt: context.run.goal, reviewing: reviewing)
        let launch = reviewing ? try await ReviewSandbox.wrap(executable: executable, arguments: arguments, directory: root)
            : RuntimeLaunch(executable: executable, arguments: arguments)
        let process = try OwnedProcess.prepareSynthetic(launcher: launcher, executable: launch.executable,
            arguments: launch.arguments, directory: root, mode: .pty)
        try process.resizeTerminal(.init(columns: 80, rows: 24))
        return ClaudePreparedExecution(process: process, sessionID: sessionID,
            adapter: ClaudePTYAdapter(process: process, context: context, cursor: cursor))
    }
}

private struct ClaudePreparedExecution: PreparedRuntimeExecution {
    let process: OwnedProcess
    let sessionID: String?
    let adapter: ClaudePTYAdapter
    var responseCursor: RuntimeResponseCursor? {
        adapter.cursor.map { .init(file: $0.file, sessionID: $0.sessionID, offset: $0.offset, identity: $0.identity) }
    }
    var terminal: (any RuntimeTerminalController)? { adapter }
    var identity: RuntimeProcessRecord {
        let i = process.identity
        return .init(pid: i.pid, pgid: i.pgid, uid: i.uid, startSeconds: i.start.startSeconds,
            startMicroseconds: i.start.startMicroseconds, bootID: i.bootID)
    }
    func start() throws { try process.sendGO() }
    func collect() async throws -> RuntimeExecutionResult { try await adapter.run() }
    func interrupt() async { await adapter.interrupt() }
    func stop() -> Bool { process.close() && kill(-process.identity.pgid, 0) == -1 && errno == ESRCH }
}
