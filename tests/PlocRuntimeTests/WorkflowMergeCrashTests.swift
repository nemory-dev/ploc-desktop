import Darwin
import Foundation
import PlocCore
import Testing
@testable import PlocRuntime

@Suite(.serialized) struct WorkflowMergeCrashTests {
    @Test func workflowMergeParentExitObservesBeforeAnyRecoveryWrite() async throws {
        let environment = ProcessInfo.processInfo.environment
        if let root = environment["PLOC_MERGE_CONTROL"], let point = environment["PLOC_MERGE_POINT"] {
            let manifest = try RuntimeStoragePolicy.read(MergeCrashManifest.self, at: URL(fileURLWithPath: root).appendingPathComponent("manifest.json"))
            let session = try await manifest.open { checkpoint in
                let parts = point.split(separator: ".").map(String.init)
                guard String(describing: checkpoint) == parts.last else { return }
                if parts.count == 2 {
                    let store = manifest.root.appendingPathComponent("workflow/Workflows/v1")
                    let intent = try RuntimeStoragePolicy.read(WorkflowMergeIntent.self,
                        at: store.appendingPathComponent("artifacts/merge-intent-\(manifest.dispatch.workflowID).json"))
                    let journal = try RuntimeStoragePolicy.read(WorkflowMergeJournal.self,
                        at: store.appendingPathComponent("artifacts/merge-journal-\(intent.id).json"))
                    guard journal.commands.last?.operation == .updateFiles else { return }
                }
                try RuntimeStoragePolicy.write(point, at: URL(fileURLWithPath: root).appendingPathComponent("hit.json"))
                guard kill(getpid(), SIGKILL) == 0 else { throw WorkflowArtifactError.incomplete }
                while true { pause() }
            }
            let preview = try await session.service.preview(manifest.dispatch)
            _ = try await CommandExecutionPolicy.$allowedTestExecutables.withValue([manifest.launcher.path]) {
                try await session.service.apply(preview)
            }
            Issue.record("parent did not exit at requested checkpoint"); return
        }
        let executable = URL(fileURLWithPath: CommandLine.arguments[0])
        let bundle = try #require(Bundle(for: MergeCrashBundleToken.self).executableURL)
        for point in ["intentSaved", "commandSaved", "childPrepared", "beforeGO", "afterGO", "resultSaved", "afterCAS",
                      "files.commandSaved", "files.childPrepared", "files.beforeGO", "files.afterGO", "files.resultSaved", "afterFiles"] {
            let control = try RuntimeFixture(); defer { control.remove() }
            let f = try await ReviewDecisionFixture.make(); defer { f.remove() }
            let request = try #require(try await f.router().request(f.base.review))
            _ = try await f.router().decide(request, id: UUID(), action: .approve, dispositions: [], reason: "반영 부모 종료 시험")
            let manifest = MergeCrashManifest(root: f.base.base.git.root, project: f.base.base.git.project, plan: f.base.base.git.plan,
                dispatch: f.base.review, validator: f.base.base.validator, check: f.base.executable, launcher: f.base.base.launcher)
            try RuntimeStoragePolicy.write(manifest, at: control.root.appendingPathComponent("manifest.json"))
            await f.runtime.shutdown(); f.base.base.store.close()
            var env = environment.filter { ["DYLD_FRAMEWORK_PATH", "DYLD_LIBRARY_PATH"].contains($0.key) }
            env["PLOC_TEST_MODE"] = "1"; env["PLOC_MERGE_CONTROL"] = control.root.path; env["PLOC_MERGE_POINT"] = point
            let killed = try await CommandExecutionPolicy.$allowedTestExecutables.withValue([RuntimePath.canonical(executable)]) {
                try await BoundedCommand.run(executable: executable, arguments: ["--test-bundle-path", bundle.path,
                    "--testing-library", "swift-testing", "--filter", "workflowMergeParentExitObservesBeforeAnyRecoveryWrite"],
                    directory: URL(fileURLWithPath: FileManager.default.currentDirectoryPath), environment: env, timeout: 45, limit: 65536)
            }
            try #require(killed.exitCode == SIGKILL && !killed.truncated, "\(point): \(killed.stderr) \(killed.stdout)")
            #expect(try RuntimeStoragePolicy.read(String.self, at: control.root.appendingPathComponent("hit.json")) == point)
            let session = try await manifest.open(); defer { session.store.close() }
            var snapshot = try #require(try await session.service.mergeStatus(manifest.dispatch))
            let deadline = ContinuousClock.now.advanced(by: .seconds(5))
            let permanentlyUnknown = ["commandSaved", "files.commandSaved"].contains(point)
            while snapshot.state == .unknown && !permanentlyUnknown && ContinuousClock.now < deadline {
                try await Task.sleep(for: .milliseconds(25))
                snapshot = try #require(try await session.service.mergeStatus(manifest.dispatch))
            }
            if ["intentSaved", "childPrepared", "beforeGO"].contains(point) { #expect(snapshot.state == .notApplied, "\(point)") }
            if permanentlyUnknown { #expect(snapshot.state == .unknown) }
            if ["resultSaved", "afterCAS", "files.childPrepared", "files.beforeGO"].contains(point) { #expect(snapshot.state == .branchOnly, "\(point)") }
            if ["afterFiles", "files.resultSaved"].contains(point) { #expect(snapshot.state == .applied, "\(point)") }
            if point == "afterGO" { #expect([.notApplied, .branchOnly].contains(snapshot.state)) }
            if point == "files.afterGO" { #expect([.branchOnly, .applied].contains(snapshot.state)) }
            let journal = try WorkflowMergeJournal.read(snapshot.intent, store: session.store)
            let before = try await WorkflowGit.text(["status", "--porcelain=v1"], at: URL(fileURLWithPath: manifest.project.repositoryIdentity))
            #expect(try await session.service.mergeStatus(manifest.dispatch) == snapshot)
            #expect(try WorkflowMergeJournal.read(snapshot.intent, store: session.store) == journal)
            #expect(try await WorkflowGit.text(["status", "--porcelain=v1"], at: URL(fileURLWithPath: manifest.project.repositoryIdentity)) == before)
            if snapshot.state == .branchOnly {
                let recovered = try await CommandExecutionPolicy.$allowedTestExecutables.withValue([manifest.launcher.path]) {
                    try await session.service.completeFiles(snapshot, reason: "관측 후 원래 파일 갱신 승인")
                }
                #expect(recovered.state == .applied)
                #expect(try WorkflowMergeJournal.read(snapshot.intent, store: session.store).commands.filter { $0.operation == .compareAndSwap }.count == 1)
            }
            await session.runtime.shutdown()
        }
    }
}

private struct MergeCrashManifest: Codable {
    let root: URL
    let project: WorkflowProject
    let plan: WorkflowPlanVersion
    let dispatch: WorkflowDispatch
    let validator: URL
    let check: URL
    let launcher: URL
    func open(checkpoint: @escaping @Sendable (WorkflowMergeCheckpoint) async throws -> Void = { _ in }) async throws -> MergeCrashSession {
        let store = try WorkflowStore.open(storageDirectory: root.appendingPathComponent("workflow"))
        let file = WorkflowMergeIntent.file(dispatch.workflowID, store: store)
        let artifacts: WorkflowArtifacts
        if try RuntimeStoragePolicy.exists(file) {
            let intent = try RuntimeStoragePolicy.read(WorkflowMergeIntent.self, at: file)
            artifacts = try await WorkflowArtifacts.openIntegration(project: project, plan: plan, directory: root.appendingPathComponent("artifacts"),
                lockDirectory: root.appendingPathComponent("locks"), intent: intent, store: store)
        } else {
            artifacts = try await WorkflowArtifacts.openSynthetic(project: project, plan: plan, repository: URL(fileURLWithPath: project.repositoryIdentity),
                directory: root.appendingPathComponent("artifacts"), lockDirectory: root.appendingPathComponent("locks"))
        }
        let runner = try WorkflowValidationRunner.openSynthetic(project: project, plan: plan,
            commands: [.init(id: "test", executable: validator, timeout: 5),
                       .init(id: "review", executable: check, arguments: [root.appendingPathComponent("candidate-count").path], timeout: 5)],
            launcher: launcher, directory: root.appendingPathComponent("candidate-runner"), lockDirectory: root.appendingPathComponent("locks"))
        let bridge = WorkflowArtifactBridge(store: store, artifacts: artifacts, runner: runner,
            allowedPaths: ["shared.txt", "a.txt"], instructions: DocumentBridgeFixture.instructions)
        let runtime = try WorkflowRuntimeBinding(store: store, artifacts: artifacts, candidateBridge: bridge, launch: { _ in throw WorkflowArtifactError.invalidBinding })
        return .init(store: store, runtime: runtime, service: .init(bridge: bridge, runtime: runtime, checkpoint: checkpoint))
    }
}
private struct MergeCrashSession {
    let store: WorkflowStore
    let runtime: WorkflowRuntimeBinding
    let service: WorkflowIntegration
}
private final class MergeCrashBundleToken: NSObject {}
