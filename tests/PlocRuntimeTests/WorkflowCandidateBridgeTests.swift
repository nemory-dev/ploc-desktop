import Foundation
import PlocCore
import Testing
@testable import PlocRuntime

struct WorkflowCandidateBridgeTests {
    @Test(arguments: [false, true])
    func workflowCandidateReviewRequiresCurrentMixedArtifactsAndOriginalEvidence(invalidateBeforeGO: Bool) async throws {
        let f = try await DocumentBridgeFixture.make(); defer { f.remove() }
        let reviewer = f.git.root.appendingPathComponent("reviewer.py")
        try Data(Self.reviewer.utf8).write(to: reviewer)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: reviewer.path)
        let afterGO = f.git.root.appendingPathComponent("review-after-go")
        let runtime = try WorkflowRuntimeBinding(store: f.store, artifacts: f.artifacts,
            candidateBridge: f.bridge(paths: ["shared.txt", "a.txt", "b.txt"]), launch: { d in
            if d.attempt.role == .review {
                let p = try RuntimeStoragePolicy.read(WorkflowCandidateReviewPreparation.self, at: f.git.root.appendingPathComponent("review.json"))
                return try WorkflowClaudeReviewer.launch(registration: .init(project: f.git.project, provider: .claude, role: .review,
                    directory: f.git.root, executable: reviewer, launcher: f.launcher), preparation: p)
            }
            let p = try RuntimeStoragePolicy.read(WorkflowArtifactPreparation.self, at: f.git.root.appendingPathComponent("launch-\(d.attempt.id).json"))
            return try WorkflowCodexAdapter.launch(registration: .init(project: f.git.project, provider: .codex, role: d.attempt.role,
                directory: p.space.directory, executable: p.space.directory.appendingPathComponent("provider.py"), launcher: f.launcher), preparation: p)
        }, fault: { point in
            let record = try f.store.loadWorkflow(f.git.plan.workflowID)
            guard record.attempts.last?.role == .review else { return }
            if case .beforeGO = point, invalidateBeforeGO {
                let first = try #require(record.attempts.first)
                try f.store.updateWorkflow(record.id, expectedRevision: record.revision) { $0.execution?.retryAuthorizedAttemptIDs.insert(first.id) }
            }
            if case .afterGO = point { try Data("sent".utf8).write(to: afterGO) }
        })
        let coordinator = try WorkflowCoordinator(store: f.store, driver: runtime)
        try await f.activate(coordinator)
        var roots: [WorkflowDispatch] = []
        for index in 0..<4 {
            let dispatch = try f.reserve(), bridge = f.bridge(paths: index < 2 ? ["shared.txt"] : ["shared.txt", "a.txt"])
            roots.append(dispatch)
            let prepared = try await bridge.prepare(dispatch)
            try await f.execute(runtime, dispatch, prepared)
            if dispatch.attempt.role == .implementation {
                let code = try await f.artifacts.finalize(attemptID: dispatch.attempt.id)
                let result = try await CommandExecutionPolicy.$allowedTestExecutables.withValue([f.validator.path, f.launcher.path]) {
                    try await f.runner.run(id: UUID(), artifactID: code.id, validationID: "test", artifacts: f.artifacts)
                }
                _ = try await bridge.finish(dispatch, runtime: runtime, coordinator: coordinator, validationRunIDs: [result.id])
            } else {
                _ = try await bridge.finishDocument(dispatch, runtime: runtime, coordinator: coordinator)
            }
        }
        let dispatch = try f.reserve(), bridge = f.bridge(paths: ["shared.txt", "a.txt", "b.txt"])
        let review = try await bridge.prepareReview(dispatch)
        #expect(review.candidate.artifactIDs == roots.map { $0.attempt.id })
        #expect(review.binding.candidateOID == review.candidate.commitOID)
        #expect(review.context.manifest.inputs.filter { $0.id.hasPrefix("document-") }.count == 2)
        #expect(review.context.manifest.inputs.filter { $0.kind == .validation }.count == 4)
        #expect(try await bridge.prepareReview(dispatch) == review)
        let completionFile = f.store.directory.appendingPathComponent("artifacts/completion-\(roots[0].attempt.id).json")
        let completion = try RuntimeStoragePolicy.read(WorkflowArtifactCompletionRecord.self, at: completionFile)
        var replaced = completion; replaced.responseDigest = String(repeating: "a", count: 64)
        try RuntimeStoragePolicy.write(replaced, at: completionFile)
        await #expect(throws: (any Error).self) { try await bridge.validateReview(review, dispatch: dispatch) }
        try RuntimeStoragePolicy.write(completion, at: completionFile)
        try RuntimeStoragePolicy.write(review, at: f.git.root.appendingPathComponent("review.json"))
        try await CommandExecutionPolicy.$allowedTestExecutables.withValue([reviewer.path, f.launcher.path, "/usr/bin/sandbox-exec"]) {
            _ = try await runtime.start(dispatch)
            let deadline = ContinuousClock.now.advanced(by: .seconds(8))
            while try await runtime.observe(dispatch).holdsProviderSlot && ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(10)) }
            #expect(try await runtime.observe(dispatch).decision == .terminationObserved)
        }
        if invalidateBeforeGO {
            #expect(!FileManager.default.fileExists(atPath: afterGO.path))
            await #expect(throws: (any Error).self) { try await bridge.currentReviewResult(dispatch, runtime: runtime) }
            #expect(try f.store.loadWorkflow(dispatch.workflowID).execution?.results.count == 4)
            await runtime.shutdown(); return
        }
        #expect(FileManager.default.fileExists(atPath: afterGO.path))
        let result = try await bridge.currentReviewResult(dispatch, runtime: runtime)
        #expect(result?.result.binding == review.binding)
        #expect(try f.store.loadWorkflow(dispatch.workflowID).state == .running)
        await runtime.shutdown()
        let reopened = try WorkflowRuntimeBinding(store: f.store, artifacts: f.artifacts, candidateBridge: bridge,
            launch: { _ in throw WorkflowAdapterError.invalidBinding })
        let restoredCoordinator = try WorkflowCoordinator(store: f.store, driver: reopened)
        #expect(try await bridge.currentReviewResult(dispatch, runtime: reopened) == result)
        try await restoredCoordinator.retryStep(dispatch.workflowID, stepID: roots[0].attempt.stepID, expectedRevision: f.store.loadWorkflow(dispatch.workflowID).revision)
        await #expect(throws: (any Error).self) { try await bridge.prepareReview(dispatch) }
        await #expect(throws: (any Error).self) { try await bridge.currentReviewResult(dispatch, runtime: reopened) }
        #expect(try await reopened.reviewResult(dispatch) == result)
        #expect(try f.store.loadWorkflow(dispatch.workflowID).execution?.results.count == 4)
        await reopened.shutdown()
    }
    static let reviewer = #"""
#!/Library/Developer/CommandLineTools/usr/bin/python3
import json,sys
packet=json.loads(sys.stdin.read()); args=sys.argv[1:]
result={'schemaVersion':1,'binding':packet['reviewBinding'],'coverage':{'complete':True,'omissions':[]},'findings':[],'verdict':'accept'}
print(json.dumps({'type':'result','subtype':'success','is_error':False,'permission_denials':[],'session_id':args[args.index('--session-id')+1],'structured_output':result}))
"""#
}

extension DocumentBridgeFixture {
    func bridge(paths: [String]) -> WorkflowArtifactBridge {
        .init(store: store, artifacts: artifacts, runner: runner, allowedPaths: paths, instructions: Self.instructions,
            documentContracts: [Self.contract(.planning), Self.contract(.retrospective)])
    }
}
