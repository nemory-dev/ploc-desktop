import Darwin
import Foundation
import PlocCore
import Testing
@testable import PlocRuntime

@Suite(.serialized) struct WorkflowReviewDecisionCrashTests {
    @Test func workflowReviewDecisionParentSIGKILLKeepsOriginalChoice() async throws {
        let environment = ProcessInfo.processInfo.environment
        if let control = environment["PLOC_REVIEW_DECISION_CONTROL"], let point = environment["PLOC_REVIEW_DECISION_POINT"] {
            try await crashParent(control: URL(fileURLWithPath: control), point: point)
            Issue.record("The isolated review decision parent did not crash")
            return
        }
        let executable = URL(fileURLWithPath: CommandLine.arguments[0])
        let bundle = try #require(Bundle(for: ReviewDecisionCrashBundleToken.self).executableURL)
        for point in ["intentSaved", "decisionSaved", "beforeCompletion", "completionSaved"] {
            let control = try RuntimeFixture(); defer { control.remove() }
            // Build the synthetic Git/provider evidence before starting the bounded crash host.
            // The original 45-second bound then covers decision recovery and the chosen boundary.
            let f = try await ReviewDecisionFixture.make(); defer { f.remove() }
            _ = try #require(try await f.router().request(f.base.review))
            let manifest = ReviewDecisionCrashManifest(root: f.base.base.git.root, project: f.base.base.git.project, plan: f.base.base.git.plan,
                dispatch: f.base.review, decisionID: UUID(), validator: f.base.base.validator, check: f.base.executable, launcher: f.base.base.launcher)
            try RuntimeStoragePolicy.write(manifest, at: control.root.appendingPathComponent("manifest.json"))
            await f.runtime.shutdown(); f.base.base.store.close()
            var env = environment.filter { ["DYLD_FRAMEWORK_PATH", "DYLD_LIBRARY_PATH"].contains($0.key) }
            env["PLOC_TEST_MODE"] = "1"; env["PLOC_REVIEW_DECISION_CONTROL"] = control.root.path
            env["PLOC_REVIEW_DECISION_POINT"] = point
            let killed = try await CommandExecutionPolicy.$allowedTestExecutables.withValue([RuntimePath.canonical(executable)]) {
                try await BoundedCommand.run(executable: executable, arguments: ["--test-bundle-path", bundle.path,
                    "--testing-library", "swift-testing", "--filter", "workflowReviewDecisionParentSIGKILLKeepsOriginalChoice"],
                    directory: URL(fileURLWithPath: FileManager.default.currentDirectoryPath), environment: env, timeout: 45, limit: 65536)
            }
            try #require(killed.exitCode == SIGKILL, "\(point): \(killed.exitCode) \(killed.stderr) \(killed.stdout)")
            #expect(!killed.truncated)
            let session = try await manifest.open(); defer { session.store.close() }
            let store = session.store, runtime = session.runtime, router = session.router
            let recovery = try #require(try await router.recovery(manifest.dispatch))
            #expect(recovery.decision.id == manifest.decisionID)
            #expect(recovery.recorded == (point != "intentSaved"))
            #expect(recovery.applied == (point == "completionSaved"))
            #expect(try String(contentsOf: manifest.count, encoding: .utf8) == "run\n")
            let request = try #require(try await router.request(manifest.dispatch))
            #expect(try await router.decide(request, id: manifest.decisionID, action: .approve, dispositions: [], reason: "합성 부모 종료 경계 확인") == recovery.decision)
            #expect(try await router.recovery(manifest.dispatch)?.applied == true)
            #expect(try store.loadWorkflow(manifest.dispatch.workflowID).execution?.results.count == 2)
            #expect(try String(contentsOf: manifest.count, encoding: .utf8) == "run\n")
            await runtime.shutdown()
        }
    }

    private func crashParent(control: URL, point: String) async throws {
        let manifest = try RuntimeStoragePolicy.read(ReviewDecisionCrashManifest.self, at: control.appendingPathComponent("manifest.json"))
        let session = try await manifest.open { checkpoint in
            guard String(describing: checkpoint) == point else { return }
            guard kill(getpid(), SIGKILL) == 0 else { throw WorkflowValidationError.incomplete }
            while true { pause() }
        }
        let request = try #require(try await session.router.request(manifest.dispatch))
        _ = try await session.router.decide(request, id: manifest.decisionID, action: .approve, dispositions: [], reason: "합성 부모 종료 경계 확인")

    }
}

private struct ReviewDecisionCrashManifest: Codable {
    let root: URL
    let project: WorkflowProject
    let plan: WorkflowPlanVersion
    let dispatch: WorkflowDispatch
    let decisionID: UUID
    let validator: URL
    let check: URL
    let launcher: URL
    var count: URL { root.appendingPathComponent("candidate-count") }
    func open(checkpoint: @escaping @Sendable (WorkflowReviewDecisionCheckpoint) async throws -> Void = { _ in }) async throws -> ReviewDecisionCrashSession {
        let store = try WorkflowStore.open(storageDirectory: root.appendingPathComponent("workflow"))
        let artifacts = try await WorkflowArtifacts.openSynthetic(project: project, plan: plan,
            repository: URL(fileURLWithPath: project.repositoryIdentity), directory: root.appendingPathComponent("artifacts"),
            lockDirectory: root.appendingPathComponent("locks"))
        let runner = try WorkflowValidationRunner.openSynthetic(project: project, plan: plan,
            commands: [.init(id: "test", executable: validator, timeout: 5),
                       .init(id: "review", executable: check, arguments: [count.path], timeout: 5)],
            launcher: launcher, directory: root.appendingPathComponent("candidate-runner"), lockDirectory: root.appendingPathComponent("locks"))
        let bridge = WorkflowArtifactBridge(store: store, artifacts: artifacts, runner: runner,
            allowedPaths: ["shared.txt", "a.txt"], instructions: DocumentBridgeFixture.instructions)
        let runtime = try WorkflowRuntimeBinding(store: store, artifacts: artifacts, candidateBridge: bridge,
            launch: { _ in throw WorkflowAdapterError.invalidBinding })
        let coordinator = try WorkflowCoordinator(store: store, driver: runtime)
        let router = WorkflowReviewRouter(store: store, bridge: bridge, runtime: runtime, coordinator: coordinator, checkpoint: checkpoint)
        return .init(store: store, runtime: runtime, router: router)
    }

}
private final class ReviewDecisionCrashBundleToken: NSObject {}

private struct ReviewDecisionCrashSession {
    let store: WorkflowStore
    let runtime: WorkflowRuntimeBinding
    let router: WorkflowReviewRouter
}
