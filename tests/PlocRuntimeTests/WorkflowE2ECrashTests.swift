import Darwin
import Foundation
import PlocCore
import Testing
@testable import PlocRuntime

@Suite(.serialized) struct WorkflowE2ECrashTests {
    @Test func workflowE2EParentExitNeverReplaysGitOrValidation() async throws {
        let environment = ProcessInfo.processInfo.environment
        if let control = environment["PLOC_E2E_CONTROL"], let point = environment["PLOC_E2E_POINT"] {
            let manifest = try RuntimeStoragePolicy.read(E2ECrashManifest.self, at: URL(fileURLWithPath: control).appendingPathComponent("manifest.json"))
            let session = try await manifest.open(); defer { session.store.close() }
            _ = try await CommandExecutionPolicy.$allowedTestExecutables.withValue([manifest.launcher.path, manifest.command.executable.path]) {
                try await session.runner.runE2E(session.merge, artifacts: session.artifacts, store: session.store) { checkpoint in
                    let parts = point.split(separator: ".").map(String.init)
                    guard String(describing: checkpoint) == parts.last else { return }
                    if parts.count == 2 {
                        let intent = try RuntimeStoragePolicy.read(WorkflowE2EIntent.self, at: WorkflowE2EIntent.file(manifest.merge, root: manifest.runner))
                        guard try WorkflowE2EJournal.read(intent).commands.last?.kind.rawValue == parts[0] else { return }
                    }
                    try RuntimeStoragePolicy.write(point, at: URL(fileURLWithPath: control).appendingPathComponent("hit.json"))
                    guard kill(getpid(), SIGKILL) == 0 else { throw WorkflowValidationError.incomplete }
                    while true { pause() }
                }
            }
            Issue.record("Requested parent checkpoint was not reached"); return
        }
        let f = try await E2EFixture.make(); defer { f.remove() }
        let base = f.base.base.base
        let originalIndex = try Data(contentsOf: f.repo.appendingPathComponent(".git/index"))
        let originalFile = try Data(contentsOf: f.repo.appendingPathComponent("a.txt"))
        let testExecutable = URL(fileURLWithPath: CommandLine.arguments[0])
        let bundle = try #require(Bundle(for: E2ECrashBundleToken.self).executableURL)
        await f.base.runtime.shutdown(); f.store.close()
        for point in ["intentSaved", "worktree.commandSaved", "worktree.childPrepared", "worktree.beforeGO", "worktree.afterGO",
                      "worktree.resultSaved", "worktreeReady", "validation.commandSaved", "validation.childPrepared", "validation.beforeGO",
                      "validation.afterGO", "validation.resultSaved", "beforeResult", "finished"] {
            let control = try RuntimeFixture(); defer { control.remove() }
            let runnerRoot = base.git.root.appendingPathComponent("crash-\(point)")
            let manifest = E2ECrashManifest(root: base.git.root, project: base.git.project, plan: base.git.plan,
                merge: f.merge.intent, validator: base.validator, launcher: base.launcher, command: f.command, runner: runnerRoot)
            _ = try manifest.registerRunner()
            try RuntimeStoragePolicy.write(manifest, at: control.root.appendingPathComponent("manifest.json"))
            var env = environment.filter { ["DYLD_FRAMEWORK_PATH", "DYLD_LIBRARY_PATH"].contains($0.key) }
            env["PLOC_TEST_MODE"] = "1"; env["PLOC_E2E_CONTROL"] = control.root.path; env["PLOC_E2E_POINT"] = point
            let killed = try await CommandExecutionPolicy.$allowedTestExecutables.withValue([RuntimePath.canonical(testExecutable)]) {
                try await BoundedCommand.run(executable: testExecutable, arguments: ["--test-bundle-path", bundle.path,
                    "--testing-library", "swift-testing", "--filter", "workflowE2EParentExitNeverReplaysGitOrValidation"],
                    directory: URL(fileURLWithPath: FileManager.default.currentDirectoryPath), environment: env, timeout: 45, limit: 65_536)
            }
            try #require(killed.exitCode == SIGKILL && !killed.truncated, "\(point): \(killed.stdout) \(killed.stderr)")
            #expect(try RuntimeStoragePolicy.read(String.self, at: control.root.appendingPathComponent("hit.json")) == point)
            let session = try await manifest.open(); defer { session.store.close() }
            let snapshot = try await session.runner.e2eStatus(manifest.merge, store: session.store)
            #expect(snapshot.state == (point == "finished" ? .passed : .incomplete), "\(point): \(snapshot)")
            let intent = try RuntimeStoragePolicy.read(WorkflowE2EIntent.self, at: WorkflowE2EIntent.file(manifest.merge, root: runnerRoot))
            let journalBefore = try Data(contentsOf: intent.journalFile)
            #expect(try await session.runner.e2eStatus(manifest.merge, store: session.store) == snapshot)
            await #expect(throws: (any Error).self) { try await session.runner.runE2E(session.merge, artifacts: session.artifacts, store: session.store) }
            #expect(try Data(contentsOf: intent.journalFile) == journalBefore)
            #expect(try Data(contentsOf: f.repo.appendingPathComponent(".git/index")) == originalIndex)
            #expect(try Data(contentsOf: f.repo.appendingPathComponent("a.txt")) == originalFile)
            #expect(try await WorkflowGit.oid(["rev-parse", "HEAD"], at: f.repo) == manifest.merge.candidate.commitOID)
            #expect(try await session.artifacts.observeIntegration(manifest.merge, store: session.store).state == .applied)
            try FileHandle.standardError.write(contentsOf: Data("E2E crash checkpoint observed: \(point)\n".utf8))
        }
    }
}

private struct E2ECrashManifest: Codable {
    let root: URL
    let project: WorkflowProject
    let plan: WorkflowPlanVersion
    let merge: WorkflowMergeIntent
    let validator: URL
    let launcher: URL
    let command: WorkflowValidationCommand
    let runner: URL
    func registerRunner() throws -> WorkflowValidationRunner {
        try WorkflowValidationRunner.openSynthetic(project: project, plan: plan,
            commands: [.init(id: "test", executable: validator, timeout: 5)], launcher: launcher,
            directory: runner, lockDirectory: root.appendingPathComponent("locks"), e2eCommand: command)
    }
    func open() async throws -> E2ECrashSession {
        let store = try WorkflowStore.open(storageDirectory: root.appendingPathComponent("workflow"))
        do {
            let artifacts = try await WorkflowArtifacts.openIntegration(project: project, plan: plan, directory: root.appendingPathComponent("artifacts"),
                lockDirectory: root.appendingPathComponent("locks"), intent: merge, store: store)
            return try await .init(store: store, artifacts: artifacts, runner: registerRunner(), merge: artifacts.observeIntegration(merge, store: store))
        } catch { store.close(); throw error }
    }
}
private struct E2ECrashSession {
    let store: WorkflowStore
    let artifacts: WorkflowArtifacts
    let runner: WorkflowValidationRunner
    let merge: WorkflowMergeSnapshot
}
private final class E2ECrashBundleToken: NSObject {}
