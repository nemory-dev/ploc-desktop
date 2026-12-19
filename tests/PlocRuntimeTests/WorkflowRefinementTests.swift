import Foundation
import PlocCore
import Testing
@testable import PlocRuntime

struct WorkflowRefinementTests {
    @Test func workflowRefinedAncestorCannotMixWithStaleDescendant() async throws {
        let f = try await WorkflowArtifactFixture.make(); defer { f.remove() }
        let artifacts = try await f.manager()
        let first = try await f.complete(artifacts, index: 0, path: "a.txt", text: "original\n")
        let oldChild = try await f.complete(artifacts, index: 1, parents: [first.id], path: "b.txt", text: "old\n")
        let next = f.dispatch(0, parents: [first.id])
        var reservation = next.reservation
        reservation.refinement = .init(artifact: first.reference, dependencyArtifactIDs: [], reviewAttemptID: UUID(),
            reviewDigest: WorkflowDigest.hash(Data()), instruction: "입력 보완")
        let dispatch = WorkflowDispatch(workflowID: next.workflowID, projectID: next.projectID, planDigest: next.planDigest,
            attempt: next.attempt, reservation: reservation)
        let space = try await artifacts.prepare(dispatch)
        try Data("revised\n".utf8).write(to: space.directory.appendingPathComponent("a.txt"))
        let revised = try await artifacts.finalize(attemptID: next.attempt.id)
        let other = try await f.complete(artifacts, index: 2, parents: [revised.id], path: "c.txt", text: "new\n")
        await #expect(throws: WorkflowArtifactError.invalidBinding) {
            try await artifacts.prepare(f.dispatch(3, parents: [oldChild.id, other.id]))
        }
        let newChild = try await f.complete(artifacts, index: 1, parents: [revised.id], path: "b.txt", text: "new\n")
        let join = try await artifacts.prepare(f.dispatch(3, parents: [newChild.id, other.id]))
        #expect(try String(contentsOf: join.directory.appendingPathComponent("a.txt"), encoding: .utf8) == "revised\n")
        #expect(try await artifacts.artifact(id: first.id) == first)
    }

    @Test func workflowRejectedReviewWaitsForExplicitRevision() async throws {
        let f = try WorkflowSchedulingFixture(); defer { f.remove() }
        let coordinator = try WorkflowCoordinator(store: f.store, driver: WorkflowSyntheticDriver())
        let workflow = try await f.activate(coordinator, steps: [f.step(role: .review)])
        let dispatch = try #require(try await coordinator.dispatchReady(now: f.now).first)
        try await f.finish(coordinator, dispatch, outcome: .failed)
        let record = try f.store.loadWorkflow(workflow.id)
        let graph = try WorkflowGraph(plan: #require(record.plans.first))
        #expect(graph.readySteps(in: record, commands: try f.store.commands(workflowID: workflow.id)).isEmpty)
        let bytes = try WorkflowDigest.encode(record)
        #expect(!String(decoding: bytes, as: UTF8.self).contains("refinement"))
        #expect(try JSONDecoder().decode(WorkflowRecord.self, from: bytes) == record)
    }

    @Test func workflowRefinementUsesSelectedArtifactAndInvalidatesReview() async throws {
        let f = try await ReviewDecisionFixture.make(refinement: true); defer { f.remove() }
        do {
            let service = WorkflowIntegration(bridge: f.base.bridge, runtime: f.runtime)
            let preview = try await service.preview(f.base.review)
            let store = f.base.base.store
            let original = try store.loadWorkflow(preview.dispatch.workflowID)
            let artifact = try #require(original.execution?.results.first?.artifact)
            let bytes = try WorkflowDigest.encode(original.execution?.results)
            for instruction in [" ", String(repeating: "x", count: 4097), "bad\0instruction"] {
                await #expect(throws: WorkflowError.invalidValue) {
                    try await service.refine(preview, artifactID: artifact.id, instruction: instruction, coordinator: f.coordinator)
                }
            }
            await #expect(throws: (any Error).self) {
                try await service.refine(preview, artifactID: UUID(), instruction: "다른 artifact", coordinator: f.coordinator)
            }
            let cancelled = Task {
                withUnsafeCurrentTask { $0?.cancel() }
                try await service.refine(preview, artifactID: artifact.id, instruction: "취소된 선택", coordinator: f.coordinator)
            }
            await #expect(throws: CancellationError.self) { try await cancelled.value }
            #expect(try store.loadWorkflow(original.id) == original)
            try await service.refine(preview, artifactID: artifact.id, instruction: "기존 결과를 유지하고 누락 조건을 보완", coordinator: f.coordinator)
            let changed = try store.loadWorkflow(original.id)
            #expect(changed.execution?.control == .paused)
            #expect(changed.execution?.invalidatedAttemptIDs.contains(f.base.review.attempt.id) == true)
            #expect(try WorkflowDigest.encode(changed.execution?.results) == bytes)
            await #expect(throws: (any Error).self) {
                try await service.refine(preview, artifactID: artifact.id, instruction: "중복", coordinator: f.coordinator)
            }
            await #expect(throws: (any Error).self) { try await service.preview(f.base.review) }
            try await f.coordinator.resume(original.id, expectedRevision: changed.revision, now: Date())
            let next = try #require(try store.reserveNext(now: Date(), workflowID: original.id))
            #expect(next.attempt.id != artifact.attemptID)
            #expect(next.reservation.inputArtifactIDs == [artifact.id])
            let input = try await f.base.bridge.prepare(next)
            let source = try await f.base.base.artifacts.artifact(id: artifact.id)
            #expect(input.space.inputOID == source.commitOID)
            #expect(input.context.manifest.artifacts == [artifact])
            #expect(input.context.inputs.contains { $0.text.contains("기존 결과를 유지하고 누락 조건을 보완") })
            try store.markSubmissionStarted(next.attempt.commandID, expectedRevision: 0)
            try await f.base.base.execute(f.runtime, next, input)
            let newArtifact = try await f.base.base.artifacts.finalize(attemptID: next.attempt.id)
            #expect(newArtifact.id != source.id)
            #expect(newArtifact.inputOID == source.commitOID)
            #expect(newArtifact.parentArtifactIDs == [source.id])
            let check = try await f.base.grant {
                try await f.base.runner.run(id: UUID(), artifactID: newArtifact.id, validationID: "test", artifacts: f.base.base.artifacts)
            }
            _ = try await f.base.bridge.finish(next, runtime: f.runtime, coordinator: f.coordinator, validationRunIDs: [check.id])
            let review = try #require(try store.reserveNext(now: Date(), workflowID: original.id))
            #expect(review.attempt.role == .review)
            #expect(review.attempt.id != f.base.review.attempt.id)
            let candidate = try await f.base.grant {
                try await WorkflowArtifactOrchestrator(bridge: f.base.bridge, runtime: f.runtime, coordinator: f.coordinator)
                    .prepareCandidateReview(review)
            }
            #expect(candidate.candidate.artifactIDs == [newArtifact.id])
            #expect(candidate.candidate.commitOID != preview.candidate.commitOID)
            #expect(candidate.candidateValidations?.count == 1)
            #expect(try await f.base.base.artifacts.artifact(id: source.id) == source)
            await f.runtime.shutdown()
        } catch { await f.runtime.shutdown(); throw error }
    }
}
