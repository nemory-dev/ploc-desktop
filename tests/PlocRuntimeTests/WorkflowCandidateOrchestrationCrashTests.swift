import Darwin
import Foundation
import PlocCore
import Testing
@testable import PlocRuntime

@Suite(.serialized) struct WorkflowCandidateOrchestrationCrashTests {
    @Test func workflowCandidateOrchestrationParentSIGKILLRetainsSelectionAndDecision() async throws {
        let environment = ProcessInfo.processInfo.environment
        if let control = environment["PLOC_CANDIDATE_ORCHESTRATION_CONTROL"], let point = environment["PLOC_CANDIDATE_ORCHESTRATION_POINT"] {
            try await crashParent(control: URL(fileURLWithPath: control), point: point)
            Issue.record("The isolated orchestration parent did not crash")
            return
        }
        let executable = URL(fileURLWithPath: CommandLine.arguments[0])
        let bundle = try #require(Bundle(for: CandidateOrchestrationCrashBundleToken.self).executableURL)
        for point in ["selection", "intent", "submission", "returned", "result", "preparation", "prepared", "abandonment", "release"] {
            let control = try RuntimeFixture(); defer { control.remove() }
            var env = environment.filter { ["DYLD_FRAMEWORK_PATH", "DYLD_LIBRARY_PATH"].contains($0.key) }
            env["PLOC_TEST_MODE"] = "1"; env["PLOC_CANDIDATE_ORCHESTRATION_CONTROL"] = control.root.path
            env["PLOC_CANDIDATE_ORCHESTRATION_POINT"] = point
            let killed = try await CommandExecutionPolicy.$allowedTestExecutables.withValue([RuntimePath.canonical(executable)]) {
                try await BoundedCommand.run(executable: executable, arguments: ["--test-bundle-path", bundle.path,
                    "--testing-library", "swift-testing", "--filter", "workflowCandidateOrchestrationParentSIGKILLRetainsSelectionAndDecision"],
                    directory: URL(fileURLWithPath: FileManager.default.currentDirectoryPath), environment: env, timeout: 45, limit: 65536)
            }
            try #require(killed.exitCode == SIGKILL, "\(point): \(killed.exitCode) \(killed.stderr) \(killed.stdout)")
            let manifest = try RuntimeStoragePolicy.read(CandidateOrchestrationCrashManifest.self, at: control.root.appendingPathComponent("manifest.json"))
            defer { try? FileManager.default.removeItem(at: manifest.root) }
            #expect(!killed.truncated)
            let store = try WorkflowStore.open(storageDirectory: manifest.root.appendingPathComponent("workflow")); defer { store.close() }
            let artifacts = try await WorkflowArtifacts.openSynthetic(project: manifest.project, plan: manifest.plan,
                repository: URL(fileURLWithPath: manifest.project.repositoryIdentity), directory: manifest.root.appendingPathComponent("artifacts"),
                lockDirectory: manifest.root.appendingPathComponent("locks"))
            let runner = try manifest.runner()
            let bridge = WorkflowArtifactBridge(store: store, artifacts: artifacts, runner: runner,
                allowedPaths: ["shared.txt", "a.txt"], instructions: DocumentBridgeFixture.instructions)
            let runtime = try WorkflowRuntimeBinding(store: store, artifacts: artifacts, candidateBridge: bridge,
                launch: { _ in throw WorkflowAdapterError.invalidBinding })
            let coordinator = try WorkflowCoordinator(store: store, driver: runtime)
            let orchestrator = WorkflowArtifactOrchestrator(bridge: bridge, runtime: runtime, coordinator: coordinator)
            let dispatch = manifest.dispatch
            let selectionFile = store.directory.appendingPathComponent("artifacts/candidate-selection-\(dispatch.attempt.id).json")
            let selection = try Data(contentsOf: selectionFile)
            let snapshot = try await orchestrator.candidateRecovery(workflowID: dispatch.workflowID, attemptID: dispatch.attempt.id)
            let ran = ["returned", "result", "preparation", "prepared"].contains(point)
            #expect(snapshot.validations.map(\.resolved) == [ran])
            let starts = try? Data(contentsOf: manifest.count)
            #expect(starts == (ran ? Data("run\n".utf8) : nil))
            if ran {
                // No executable allowance: recovery must only read the original result.
                let prepared = try await orchestrator.prepareCandidateReview(dispatch)
                #expect(prepared.candidateValidations?.map(\.id) == snapshot.validations.map(\.id))
                #expect(try Data(contentsOf: manifest.count) == starts)
            } else if point == "intent" {
                let prepared = try await CommandExecutionPolicy.$allowedTestExecutables.withValue([manifest.executable.path, manifest.launcher.path]) {
                    try await orchestrator.prepareCandidateReview(dispatch)
                }
                #expect(prepared.candidateValidations?.map(\.id) == snapshot.validations.map(\.id))
                #expect(try Data(contentsOf: manifest.count) == Data("run\n".utf8))
            } else {
                await #expect(throws: (any Error).self) { try await orchestrator.prepareCandidateReview(dispatch) }
                let saved = try await orchestrator.candidateAbandonment(workflowID: dispatch.workflowID, attemptID: dispatch.attempt.id)
                #expect((saved != nil) == ["abandonment", "release"].contains(point))
                let confirmation = saved?.confirmation ?? .init(processesStopped: true, note: "합성 orchestration 부모 종료 후 원래 기록 확인")
                let release = try await orchestrator.confirmAbandonment(saved?.snapshot ?? snapshot, confirmation: confirmation)
                #expect(try await orchestrator.candidateAbandonment(workflowID: dispatch.workflowID, attemptID: dispatch.attempt.id) == release)
                #expect(try await runner.candidateTerminationRelease(id: snapshot.validations[0].id) != nil)
                #expect(try await runner.candidateResult(id: snapshot.validations[0].id) == nil)
                await #expect(throws: WorkflowValidationError.incomplete) { try await orchestrator.prepareCandidateReview(dispatch) }
                #expect(!FileManager.default.fileExists(atPath: manifest.count.path))
            }
            #expect(try Data(contentsOf: selectionFile) == selection)
            #expect(try store.loadWorkflow(dispatch.workflowID).execution?.results.count == 1)
            #expect(try store.loadWorkflow(dispatch.workflowID).attempts.last?.runtime == nil)
            await runtime.shutdown()
        }
    }

    private func crashParent(control: URL, point: String) async throws {
        let f = try await CandidateOrchestrationFixture.make()
        let manifest = CandidateOrchestrationCrashManifest(root: f.base.git.root, project: f.base.git.project,
            plan: f.base.git.plan, dispatch: f.review, executable: f.executable, validator: f.base.validator, launcher: f.base.launcher)
        try RuntimeStoragePolicy.write(manifest, at: control.appendingPathComponent("manifest.json"))
        let orchestrator = f.orchestrator { checkpoint in
            let name: String
            switch checkpoint {
            case .selectionSaved: name = "selection"
            case .intentSaved: name = "intent"
            case .submissionStarted: name = "submission"
            case .validationReturned: name = "returned"
            case .validationSaved: name = "result"
            case .beforeCompletion: name = "preparation"
            case .preparationSaved: name = "prepared"
            case .abandonmentSaved: name = "abandonment"
            case .terminationReleased: name = "release"
            }
            if ["abandonment", "release"].contains(point), name == "submission" { throw WorkflowError.conflict }
            guard name == point else { return }
            guard kill(getpid(), SIGKILL) == 0 else { throw WorkflowValidationError.incomplete }
            while true { pause() }
        }
        if ["abandonment", "release"].contains(point) {
            do { _ = try await orchestrator.prepareCandidateReview(f.review); throw WorkflowValidationError.invalidBinding }
            catch WorkflowError.conflict { }
            let snapshot = try await orchestrator.candidateRecovery(workflowID: f.review.workflowID, attemptID: f.review.attempt.id)
            _ = try await orchestrator.confirmAbandonment(snapshot, confirmation: .init(processesStopped: true, note: "부모 종료 전 합성 확인"))
        } else { _ = try await f.grant { try await orchestrator.prepareCandidateReview(f.review) } }
    }
}

private struct CandidateOrchestrationCrashManifest: Codable {
    let root: URL
    let project: WorkflowProject
    let plan: WorkflowPlanVersion
    let dispatch: WorkflowDispatch
    let executable: URL
    let validator: URL
    let launcher: URL
    var count: URL { root.appendingPathComponent("candidate-count") }
    func runner() throws -> WorkflowValidationRunner {
        try WorkflowValidationRunner.openSynthetic(project: project, plan: plan,
            commands: [.init(id: "test", executable: validator, timeout: 5),
                       .init(id: "review", executable: executable, arguments: [count.path], timeout: 5)], launcher: launcher,
            directory: root.appendingPathComponent("candidate-runner"), lockDirectory: root.appendingPathComponent("locks"))
    }
}
private final class CandidateOrchestrationCrashBundleToken: NSObject {}
