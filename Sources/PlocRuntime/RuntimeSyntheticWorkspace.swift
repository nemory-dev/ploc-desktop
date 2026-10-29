import CryptoKit
import Foundation
import PlocCore
import PlocRuntimeProtocol

/// Explicit paths only; never discovers installed CLIs or touches personal provider logs.
public struct RuntimeSyntheticWorkspace: Sendable {
    public let root: URL
    public let launcher: URL
    public let codex: URL
    public let claude: URL
    public init(root: URL, launcher: URL, codex: URL, claude: URL) throws {
        let canonical = try OwnedProcess.validateSyntheticRoot(root)
        guard canonical.path == root.path,
              [codex, claude].allSatisfy({ $0.path == RuntimePath.canonical($0) && $0.path.hasPrefix(root.path + "/") && FileManager.default.isExecutableFile(atPath: $0.path) }) else { throw RuntimeFailure.invalidScope }
        self.root = root; self.launcher = launcher; self.codex = codex; self.claude = claude
    }
    public func open(legacyDirectory: URL, lockDirectory: URL) async throws -> RuntimeWorkspaceEngine {
        guard legacyDirectory.path.hasPrefix(root.path + "/") else { throw RuntimeFailure.invalidScope }
        try FileManager.default.createDirectory(at: legacyDirectory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let key = SHA256.hash(data: Data(legacyDirectory.path.utf8)).map { String(format: "%02x", $0) }.joined()
        let directory = root.appendingPathComponent("Runtime/workspaces/" + key)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        return try await RuntimeWorkspaceEngine(syntheticDirectory: directory, legacyDirectory: legacyDirectory, lockDirectory: lockDirectory) { path, run, resuming in
            let workspace = URL(fileURLWithPath: path)
            guard path.hasPrefix(root.path + "/") || path == root.path else { throw RuntimeFailure.invalidScope }
            // The adapter enforces temporary root, auth/read-only policy and executable allowlists too.
            if run.provider == .codex {
                return CodexRuntimeExecution(launcher: launcher, executable: codex, directory: workspace,
                    sessionID: resuming ? run.sessionID : nil, reviewing: run.effectivePurpose == .review)
            }
            guard let session = run.sessionID else { throw RuntimeFailure.invalidScope }
            return ClaudeRuntimeExecution(launcher: launcher, executable: claude, directory: workspace, sessionID: session,
                resuming: resuming, reviewing: run.effectivePurpose == .review,
                responseFile: workspace.appendingPathComponent("synthetic-claude-\(session).jsonl"))
        }
    }
    public func openParallel(legacyDirectory: URL, lockDirectory: URL) async throws -> RuntimeParallelEngine {
        guard legacyDirectory.path.hasPrefix(root.path + "/") else { throw RuntimeFailure.invalidScope }
        try FileManager.default.createDirectory(at: legacyDirectory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let key = SHA256.hash(data: Data(legacyDirectory.path.utf8)).map { String(format: "%02x", $0) }.joined()
        let directory = root.appendingPathComponent("Runtime/parallel/" + key)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        return try await RuntimeParallelEngine(syntheticRoot: root, syntheticDirectory: directory, legacyDirectory: legacyDirectory, lockDirectory: lockDirectory) { group, path, run, resuming in
            // Git must carry the exact configured fixture into each worktree. Never copy or authorize another executable.
            let original = run.provider == .codex ? codex : claude
            guard original.path.hasPrefix(group.repository + "/") else { throw RuntimeFailure.invalidScope }
            let executable = URL(fileURLWithPath: path).appendingPathComponent(String(original.path.dropFirst(group.repository.count + 1)))
            guard executable.path == RuntimePath.canonical(executable), FileManager.default.isExecutableFile(atPath: executable.path),
                  let expected = try RuntimeParallelSource.read(original), let actual = try RuntimeParallelSource.read(executable),
                  RuntimeParallelSource.hash(expected) == RuntimeParallelSource.hash(actual) else { throw RuntimeFailure.invalidScope }
            let workspace = URL(fileURLWithPath: path)
            if run.provider == .codex {
                return CodexRuntimeExecution(launcher: launcher, executable: executable, directory: workspace,
                    sessionID: resuming ? run.sessionID : nil, reviewing: run.effectivePurpose == .review)
            }
            guard let session = run.sessionID else { throw RuntimeFailure.invalidScope }
            return ClaudeRuntimeExecution(launcher: launcher, executable: executable, directory: workspace, sessionID: session,
                resuming: resuming, reviewing: run.effectivePurpose == .review,
                responseFile: workspace.appendingPathComponent("synthetic-claude-\(session).jsonl"))
        }
    }

}
