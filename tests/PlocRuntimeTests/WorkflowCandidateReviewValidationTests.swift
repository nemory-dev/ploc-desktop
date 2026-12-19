import Foundation
import PlocCore
import Testing
@testable import PlocRuntime

struct WorkflowCandidateReviewValidationTests {
    @Test(arguments: ["passed", "failed", "missing"])
    func workflowCandidateReviewBindsExactValidationAndDoesNotWaiveFailures(mode: String) async throws {
        let original = try await DocumentBridgeFixture.make(); defer { original.remove() }
        let check = original.git.root.appendingPathComponent("integration-check")
        try Data(("#!/bin/sh\n" + (mode == "failed" ? "exit 7\n" : "test -f a.txt && test -f b.txt\n")).utf8).write(to: check)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: check.path)
        let runner = try WorkflowValidationRunner.openSynthetic(project: original.git.project, plan: original.git.plan,
            commands: [.init(id: "test", executable: original.validator, timeout: 5), .init(id: "review", executable: check, timeout: 5)],
            launcher: original.launcher, directory: original.git.root.appendingPathComponent("candidate-runner"), lockDirectory: original.git.locks)
        let f = DocumentBridgeFixture(git: original.git, store: original.store, artifacts: original.artifacts,
            runner: runner, launcher: original.launcher, validator: original.validator)
        let reviewer = f.git.root.appendingPathComponent("reviewer.py")
        try Data(WorkflowCandidateBridgeTests.reviewer.utf8).write(to: reviewer)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: reviewer.path)
        let bridge = f.bridge(paths: ["shared.txt", "a.txt", "b.txt"])
        let runtime = try WorkflowRuntimeBinding(store: f.store, artifacts: f.artifacts, candidateBridge: bridge, launch: { d in
            if d.attempt.role == .review {
                let preparation = try RuntimeStoragePolicy.read(WorkflowCandidateReviewPreparation.self, at: f.git.root.appendingPathComponent("review.json"))
                return try WorkflowClaudeReviewer.launch(registration: .init(project: f.git.project, provider: .claude, role: .review,
                    directory: f.git.root, executable: reviewer, launcher: f.launcher), preparation: preparation)
            }
            let p = try RuntimeStoragePolicy.read(WorkflowArtifactPreparation.self, at: f.git.root.appendingPathComponent("launch-\(d.attempt.id).json"))
            return try WorkflowCodexAdapter.launch(registration: .init(project: f.git.project, provider: .codex, role: d.attempt.role,
                directory: p.space.directory, executable: p.space.directory.appendingPathComponent("provider.py"), launcher: f.launcher), preparation: p)
        })
        let coordinator = try WorkflowCoordinator(store: f.store, driver: runtime)
        try await f.activate(coordinator)
        var producers: [WorkflowDispatch] = []
        for index in 0..<4 {
            let dispatch = try f.reserve(), producerBridge = f.bridge(paths: index < 2 ? ["shared.txt"] : ["shared.txt", "a.txt"])
            producers.append(dispatch)
            let preparation = try await producerBridge.prepare(dispatch)
            try await f.execute(runtime, dispatch, preparation)
            if dispatch.attempt.role == .implementation {
                let code = try await f.artifacts.finalize(attemptID: dispatch.attempt.id)
                let result = try await CommandExecutionPolicy.$allowedTestExecutables.withValue([f.validator.path, f.launcher.path]) {
                    try await runner.run(id: UUID(), artifactID: code.id, validationID: "test", artifacts: f.artifacts)
                }
                _ = try await producerBridge.finish(dispatch, runtime: runtime, coordinator: coordinator, validationRunIDs: [result.id])
            } else { _ = try await producerBridge.finishDocument(dispatch, runtime: runtime, coordinator: coordinator) }
        }
        let dispatch = try f.reserve()
        let target = try await bridge.candidateValidationTarget(dispatch)
        let validation = try await CommandExecutionPolicy.$allowedTestExecutables.withValue([check.path, f.launcher.path]) {
            try await runner.runCandidate(id: UUID(), target: target, validationID: "review", artifacts: f.artifacts)
        }
        #expect(try validation.evidence.passed == (mode != "failed"))
        await #expect(throws: (any Error).self) { try await bridge.prepareReview(dispatch, validationRunIDs: []) }
        await #expect(throws: (any Error).self) { try await bridge.prepareReview(dispatch, validationRunIDs: [validation.id, validation.id]) }
        let prepared: WorkflowCandidateReviewPreparation
        if mode == "missing" { prepared = try await bridge.prepareReview(dispatch) }
        else { prepared = try await bridge.prepareReview(dispatch, validationRunIDs: [validation.id]) }
        #expect(prepared.context.manifest.inputs.filter { $0.id.hasPrefix("candidate-validation-") }.count == (mode == "missing" ? 0 : 1))
        if mode == "passed" {
            let file = f.git.root.appendingPathComponent("candidate-runner/validation-\(validation.id).json")
            let bytes = try Data(contentsOf: file)
            try Data("{}".utf8).write(to: file)
            #expect(throws: (any Error).self) { try prepared.validateCurrent(store: f.store) }
            try bytes.write(to: file)
            try prepared.validateCurrent(store: f.store)
        }
        try RuntimeStoragePolicy.write(prepared, at: f.git.root.appendingPathComponent("review.json"))
        try await CommandExecutionPolicy.$allowedTestExecutables.withValue([reviewer.path, f.launcher.path, "/usr/bin/sandbox-exec"]) {
            _ = try await runtime.start(dispatch)
            let deadline = ContinuousClock.now.advanced(by: .seconds(8))
            while try await runtime.observe(dispatch).holdsProviderSlot && ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(10)) }
            #expect(try await runtime.observe(dispatch).decision == .terminationObserved)
        }
        let assessment = try await bridge.assessCurrentReview(dispatch, runtime: runtime, dispositions: [])
        #expect(assessment.blockers == (mode == "passed" ? [] : [.validationFailed]))
        #expect(assessment.review.result.verdict == .accept)
        #expect(try f.store.loadWorkflow(dispatch.workflowID).state == .running)
        #expect(try f.store.loadWorkflow(dispatch.workflowID).execution?.results.count == 4)
        if mode != "missing" {
            let file = f.git.root.appendingPathComponent("candidate-runner/validation-\(validation.id).json")
            let bytes = try Data(contentsOf: file)
            try Data("{}".utf8).write(to: file)
            await #expect(throws: (any Error).self) { try await bridge.assessCurrentReview(dispatch, runtime: runtime, dispositions: []) }
            try bytes.write(to: file)
        }
        try await coordinator.retryStep(dispatch.workflowID, stepID: producers[0].attempt.stepID,
            expectedRevision: f.store.loadWorkflow(dispatch.workflowID).revision)
        await #expect(throws: (any Error).self) { try await bridge.assessCurrentReview(dispatch, runtime: runtime, dispositions: []) }
        await runtime.shutdown()
    }
}
