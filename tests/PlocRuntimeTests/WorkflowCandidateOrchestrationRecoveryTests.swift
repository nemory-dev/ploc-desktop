import Foundation
import PlocCore
import Testing
@testable import PlocRuntime

struct WorkflowCandidateOrchestrationRecoveryTests {
    @Test(arguments: ["selection", "submission", "missing-progress"])
    func workflowCandidateHumanAbandonmentKeepsOriginalEvidenceAndReleasesFutureCode(boundary: String) async throws {
        let f = try await CandidateOrchestrationFixture.make(); defer { f.remove() }
        let interrupted = f.orchestrator { point in
            switch point {
            case .selectionSaved where boundary == "selection", .submissionStarted where boundary != "selection": throw WorkflowError.conflict
            default: break
            }
        }
        await #expect(throws: WorkflowError.conflict) { try await interrupted.prepareCandidateReview(f.review) }
        if boundary == "missing-progress" { try FileManager.default.removeItem(at: f.progress) }
        let selected = try Data(contentsOf: f.selection), progress = try? Data(contentsOf: f.progress)
        let snapshot = try await f.orchestrator().candidateRecovery(workflowID: f.review.workflowID, attemptID: f.review.attempt.id)
        #expect(snapshot.validations.count == 1 && snapshot.validations.allSatisfy { !$0.resolved && $0.observation == .unknown })
        await #expect(throws: (any Error).self) { try await f.orchestrator().candidateRecovery(workflowID: UUID(), attemptID: f.review.attempt.id) }
        try await f.coordinator.retryStep(f.review.workflowID, stepID: f.producer.attempt.stepID,
            expectedRevision: f.base.store.loadWorkflow(f.review.workflowID).revision)
        let next = try f.base.reserve(), input = try await f.bridge.prepare(next)
        try await f.base.execute(f.runtime, next, input)
        let blocked = try await f.grant { try await f.orchestrator().finalizePending(workflowID: f.review.workflowID) }
        #expect(blocked.completedAttemptIDs.isEmpty && blocked.failures.count == 1)
        let confirmation = WorkflowTerminationConfirmation(processesStopped: true, note: "합성 후보의 미확인 제출 종료 확인")
        let release = try await f.orchestrator().confirmAbandonment(snapshot, confirmation: confirmation)
        #expect(try await f.orchestrator().confirmAbandonment(snapshot, confirmation: confirmation) == release)
        #expect(try await f.orchestrator().candidateAbandonment(workflowID: f.review.workflowID, attemptID: f.review.attempt.id) == release)
        await #expect(throws: WorkflowValidationError.invalidBinding) {
            try await f.orchestrator().confirmAbandonment(snapshot, confirmation: .init(processesStopped: true, note: "다른 결정"))
        }
        #expect(try Data(contentsOf: f.selection) == selected)
        #expect((try? Data(contentsOf: f.progress)) == progress)
        #expect(try await f.runner.candidateResult(id: snapshot.validations[0].id) == nil)
        let resumed = try await f.grant { try await f.orchestrator().finalizePending(workflowID: f.review.workflowID) }
        #expect(resumed.completedAttemptIDs == [next.attempt.id])
        #expect(try f.base.store.loadWorkflow(f.review.workflowID).execution?.results.contains { $0.attemptID == f.review.attempt.id } == false)
        await f.runtime.shutdown()
    }

    @Test(arguments: ["abandonment", "release"])
    func workflowCandidatePartialAbandonmentResumesOriginalDecision(boundary: String) async throws {
        let f = try await CandidateOrchestrationFixture.make(validationIDs: ["a", "b"]); defer { f.remove() }
        let interrupted = f.orchestrator { point in
            switch point {
            case .validationSaved: throw WorkflowError.conflict
            case .abandonmentSaved where boundary == "abandonment", .terminationReleased where boundary == "release": throw WorkflowError.conflict
            default: break
            }
        }
        await #expect(throws: WorkflowError.conflict) { try await f.grant { try await interrupted.prepareCandidateReview(f.review) } }
        let snapshot = try await interrupted.candidateRecovery(workflowID: f.review.workflowID, attemptID: f.review.attempt.id)
        #expect(snapshot.validations.map(\.resolved) == [true, false])
        let first = try #require(try await f.runner.candidateResult(id: snapshot.validations[0].id))
        let confirmation = WorkflowTerminationConfirmation(processesStopped: true, note: "첫 검증 결과 보존 후 나머지 포기")
        await #expect(throws: WorkflowError.conflict) { try await interrupted.confirmAbandonment(snapshot, confirmation: confirmation) }
        let saved = try #require(try await f.orchestrator().candidateAbandonment(workflowID: f.review.workflowID, attemptID: f.review.attempt.id))
        #expect(saved.snapshot == snapshot && saved.confirmation == confirmation)
        await #expect(throws: WorkflowValidationError.incomplete) { try await f.orchestrator().prepareCandidateReview(f.review) }
        let release = try await f.orchestrator().confirmAbandonment(saved.snapshot, confirmation: saved.confirmation)
        #expect(release == saved)
        #expect(try await f.runner.candidateResult(id: first.id) == first)
        #expect(try await f.runner.candidateTerminationRelease(id: first.id) == nil)
        #expect(try await f.runner.candidateTerminationRelease(id: snapshot.validations[1].id) != nil)
        await f.runtime.shutdown()
    }

    @Test func workflowCandidateRecoveryRejectsStaleSnapshotAndCompletedPreparation() async throws {
        let f = try await CandidateOrchestrationFixture.make(); defer { f.remove() }
        let interrupted = f.orchestrator { point in if case .intentSaved = point { throw WorkflowError.conflict } }
        await #expect(throws: WorkflowError.conflict) { try await interrupted.prepareCandidateReview(f.review) }
        let snapshot = try await interrupted.candidateRecovery(workflowID: f.review.workflowID, attemptID: f.review.attempt.id)
        let progress = try Data(contentsOf: f.progress)
        try FileManager.default.removeItem(at: f.progress)
        let confirmation = WorkflowTerminationConfirmation(processesStopped: true, note: "원래 화면의 확인")
        await #expect(throws: WorkflowValidationError.invalidBinding) { try await interrupted.confirmAbandonment(snapshot, confirmation: confirmation) }
        try progress.write(to: f.progress)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: f.progress.path)
        _ = try await f.grant { try await f.orchestrator().prepareCandidateReview(f.review) }
        let completed = try await f.orchestrator().candidateRecovery(workflowID: f.review.workflowID, attemptID: f.review.attempt.id)
        await #expect(throws: WorkflowValidationError.invalidBinding) { try await interrupted.confirmAbandonment(completed, confirmation: confirmation) }
        #expect(try await f.orchestrator().candidateAbandonment(workflowID: f.review.workflowID, attemptID: f.review.attempt.id) == nil)
        await f.runtime.shutdown()
    }
}
