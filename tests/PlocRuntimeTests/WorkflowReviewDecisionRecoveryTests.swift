import Foundation
import PlocCore
import Testing
@testable import PlocRuntime

struct WorkflowReviewDecisionRecoveryTests {
    @Test func workflowReviewKnownRequestCannotDisappearWithMissingRuntime() async throws {
        let f = try await ReviewDecisionFixture.make(); defer { f.remove() }
        let request = try #require(try await f.router().request(f.base.review))
        await f.runtime.shutdown()
        let directory = f.base.base.store.directory.appendingPathComponent("runtimes/\(request.id)")
        try FileManager.default.moveItem(at: directory, to: directory.appendingPathExtension("moved"))
        let runtime = try WorkflowRuntimeBinding(store: f.base.base.store, artifacts: f.base.base.artifacts,
            candidateBridge: f.base.bridge, launch: { _ in throw WorkflowAdapterError.invalidBinding })
        let coordinator = try WorkflowCoordinator(store: f.base.base.store, driver: runtime)
        let router = WorkflowReviewRouter(store: f.base.base.store, bridge: f.base.bridge, runtime: runtime, coordinator: coordinator)
        await #expect(throws: (any Error).self) { try await router.request(f.base.review) }
        #expect(try f.base.base.store.loadWorkflow(f.base.review.workflowID).execution?.results.count == 1)
        await runtime.shutdown()
    }

    @Test(arguments: ["intent", "decision", "before", "completed"])
    func workflowReviewSavedChoiceResumesWithoutProviderReplay(boundary: String) async throws {
        let f = try await ReviewDecisionFixture.make(); defer { f.remove() }
        let request = try #require(try await f.router().request(f.base.review)), id = UUID()
        let interrupted = f.router { point in
            switch point {
            case .intentSaved where boundary == "intent", .decisionSaved where boundary == "decision", .beforeCompletion where boundary == "before",
                 .completionSaved where boundary == "completed": throw WorkflowError.conflict
            default: break
            }
        }
        await #expect(throws: WorkflowError.conflict) {
            try await interrupted.decide(request, id: id, action: .approve, dispositions: [], reason: "원래 사람 확인")
        }
        let recovery = try #require(try await f.router().recovery(f.base.review))
        let original = recovery.decision
        #expect(recovery.recorded == (boundary != "intent"))
        #expect(recovery.applied == (boundary == "completed"))
        #expect(try f.base.base.store.loadWorkflow(f.base.review.workflowID).execution?.results.count == (boundary == "completed" ? 2 : 1))
        await f.runtime.shutdown()
        let runtime = try WorkflowRuntimeBinding(store: f.base.base.store, artifacts: f.base.base.artifacts,
            candidateBridge: f.base.bridge, launch: { _ in throw WorkflowAdapterError.invalidBinding })
        let coordinator = try WorkflowCoordinator(store: f.base.base.store, driver: runtime)
        let router = WorkflowReviewRouter(store: f.base.base.store, bridge: f.base.bridge, runtime: runtime, coordinator: coordinator)
        #expect(try await router.recovery(f.base.review)?.decision == original)
        let restored = try #require(try await router.request(f.base.review))
        #expect(restored.snapshot == request.snapshot)
        #expect(try await router.decide(restored, id: id, action: .approve, dispositions: [], reason: "원래 사람 확인") == original)
        #expect(try f.base.base.store.loadWorkflow(f.base.review.workflowID).execution?.results.count == 2)
        #expect(try await router.recovery(f.base.review)?.applied == true)
        #expect(try String(contentsOf: f.base.count, encoding: .utf8) == "run\n")
        await runtime.shutdown()
    }

    @Test(arguments: ["decision", "request"])
    func workflowReviewMissingSavedChoiceCannotBeReplaced(file: String) async throws {
        let f = try await ReviewDecisionFixture.make(); defer { f.remove() }
        let request = try #require(try await f.router().request(f.base.review))
        let interrupted = f.router { point in if case .decisionSaved = point { throw WorkflowError.conflict } }
        await #expect(throws: WorkflowError.conflict) {
            try await interrupted.decide(request, id: UUID(), action: .approve, dispositions: [], reason: "최초 결정")
        }
        let original = try #require(try await f.router().decision(f.base.review))
        let target = f.base.base.store.directory.appendingPathComponent("artifacts/review-\(file)-\(request.id).json")
        try FileManager.default.removeItem(at: target)
        await #expect(throws: (any Error).self) { try await f.router().decision(f.base.review) }
        await #expect(throws: (any Error).self) {
            try await f.router().decide(request, id: UUID(), action: .requestChanges, dispositions: [], reason: "누락 뒤 다른 결정")
        }
        #expect(try f.base.base.store.loadWorkflow(f.base.review.workflowID).execution?.results.count == 1)
        if file == "request" {
            #expect(!FileManager.default.fileExists(atPath: target.path))
            let saved = try RuntimeStoragePolicy.read(WorkflowCandidateReviewDecision.self,
                at: request.snapshot.file("review-decision", store: f.base.base.store))
            #expect(saved == original)
        }
        await f.runtime.shutdown()
    }

    @Test(arguments: ["invalidate", "preparation", "validation", "response", "decision", "intent"])
    func workflowReviewAdmissionRechecksEvidenceAfterAwait(change: String) async throws {
        let f = try await ReviewDecisionFixture.make(); defer { f.remove() }
        let store = f.base.base.store, dispatch = f.base.review
        let request = try #require(try await f.router().request(dispatch))
        let interrupted = f.router { point in
            guard case .beforeCompletion = point else { return }
            if change == "invalidate" {
                let record = try store.loadWorkflow(dispatch.workflowID)
                try store.updateWorkflow(record.id, expectedRevision: record.revision) { $0.execution?.invalidatedAttemptIDs.insert(dispatch.attempt.id) }
            } else {
                let file: URL
                switch change {
                case "preparation": file = request.snapshot.file("review-preparation", store: store)
                case "validation": file = f.base.base.git.root.appendingPathComponent("candidate-runner/validation-\(f.prepared.candidateValidations![0].id).json")
                case "response": file = store.directory.appendingPathComponent("runtimes/\(dispatch.attempt.id)/provider-response.json")
                case "intent": file = request.snapshot.file("review-decision-intent", store: store)
                default: file = request.snapshot.file("review-decision", store: store)
                }
                try Data("{}".utf8).write(to: file)
            }
        }
        await #expect(throws: (any Error).self) {
            try await interrupted.decide(request, id: UUID(), action: .approve, dispositions: [], reason: "await 뒤 경계 시험")
        }
        #expect(try store.loadWorkflow(dispatch.workflowID).execution?.results.count == 1)
        if !["decision", "intent"].contains(change) { #expect(try await f.router().decision(dispatch)?.action == .approve) }
        await f.runtime.shutdown()
    }

    @Test func workflowReviewConcurrentChoicesKeepExactlyOneOriginal() async throws {
        let f = try await ReviewDecisionFixture.make(); defer { f.remove() }
        let router = f.router(), request = try #require(try await router.request(f.base.review))
        let approved = UUID(), changes = UUID()
        let results = await withTaskGroup(of: WorkflowCandidateReviewDecision?.self) { group in
            group.addTask { try? await router.decide(request, id: approved, action: .approve, dispositions: [], reason: "승인") }
            group.addTask { try? await router.decide(request, id: changes, action: .requestChanges, dispositions: [], reason: "보완") }
            var results: [WorkflowCandidateReviewDecision] = []
            for await result in group { if let result { results.append(result) } }
            return results
        }
        try #require(results.count == 1)
        #expect(try await router.decision(f.base.review) == results[0])
        #expect(try f.base.base.store.loadWorkflow(f.base.review.workflowID).execution?.results.count == 2)
        await f.runtime.shutdown()
    }
}
