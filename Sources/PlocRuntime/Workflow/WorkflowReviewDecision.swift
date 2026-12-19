import Foundation
import PlocCore

typealias WorkflowReviewSourceSnapshot = WorkflowRuntimeBinding.ReviewSourceSnapshot

extension WorkflowReviewRequestSnapshot {
    func validateCurrent(store: WorkflowStore) throws -> WorkflowCandidateReviewPreparation {
        let preparation = try validateEvidence(store: store, record: WorkflowArtifactBridge.current(dispatch, store: store))
        _ = try WorkflowArtifactBridge.current(dispatch, store: store)
        return preparation
    }
    func validateEvidence(store: WorkflowStore, record: WorkflowRecord) throws -> WorkflowCandidateReviewPreparation {
        guard purpose == nil || purpose == .candidate else { throw WorkflowArtifactError.invalidBinding }
        try directory.validate(directory: true, privateDirectory: true)
        guard directory.path == store.directory.appendingPathComponent("artifacts").path,
              record.attempts.first(where: { $0.id == dispatch.attempt.id })?.runtime == runtime,
              try RuntimeStoragePolicy.read(Self.self, at: file("review-request", store: store)) == self
        else { throw WorkflowArtifactError.invalidBinding }
        let preparation = try RuntimeStoragePolicy.read(WorkflowCandidateReviewPreparation.self, at: file("review-preparation", store: store))
        guard preparation.dispatch == dispatch, try WorkflowDigest.hash(WorkflowDigest.encode(preparation)) == preparationDigest
        else { throw WorkflowArtifactError.invalidBinding }
        try preparation.validateEvidence(store: store, record: record)
        try source.validate()
        return preparation
    }
    func file(_ kind: String, store: WorkflowStore) -> URL {
        store.directory.appendingPathComponent("artifacts/\(kind)-\(dispatch.attempt.id).json")
    }
}

extension WorkflowArtifactBridge {
    func reviewRequest(_ dispatch: WorkflowDispatch, runtime: WorkflowRuntimeBinding) async throws -> WorkflowCandidateReviewRequest? {
        if try RuntimeStoragePolicy.exists(WorkflowManualPlanReviewPreparation.file(dispatch, store: store)) {
            return try await planReviewRequest(dispatch, runtime: runtime)
        }
        try Task.checkCancellation()
        let original = try Self.current(dispatch, store: store)
        guard dispatch.attempt.role == .review else { throw WorkflowArtifactError.invalidBinding }
        guard try await runtime.observe(dispatch).decision == .terminationObserved else {
            let directory = store.directory.appendingPathComponent("artifacts")
            for kind in ["review-request", "review-decision-intent", "review-decision"] {
                guard try !RuntimeStoragePolicy.exists(directory.appendingPathComponent("\(kind)-\(dispatch.attempt.id).json"))
                else { throw WorkflowArtifactError.incomplete }
            }
            guard original.execution?.results.contains(where: { $0.attemptID == dispatch.attempt.id }) == false
            else { throw WorkflowArtifactError.incomplete }
            return nil
        }
        let preparation = try RuntimeStoragePolicy.read(WorkflowCandidateReviewPreparation.self,
            at: store.directory.appendingPathComponent("artifacts/review-preparation-\(dispatch.attempt.id).json"))
        try await validateReview(preparation, dispatch: dispatch)
        guard let review = try await runtime.reviewResult(dispatch), review.result.binding == preparation.binding
        else { throw WorkflowArtifactError.incomplete }
        let source = try await runtime.reviewSource(dispatch, expected: review)
        try await validateReview(preparation, dispatch: dispatch)
        let record = try Self.current(dispatch, store: store)
        guard let reference = record.attempts.first(where: { $0.id == dispatch.attempt.id })?.runtime
        else { throw WorkflowArtifactError.invalidBinding }
        let snapshot = try WorkflowReviewRequestSnapshot(dispatch: dispatch, runtime: reference,
            preparationDigest: WorkflowDigest.hash(WorkflowDigest.encode(preparation)), reviewDigest: WorkflowDigest.hash(WorkflowDigest.encode(review)),
            directory: .capture(store.directory.appendingPathComponent("artifacts"), directory: true, privateDirectory: true), source: source)
        let blockers = try reviewBlockers(review, preparation: preparation, dispositions: [])
        try Task.checkCancellation()
        try preserve(snapshot, dispatch: dispatch, kind: "review-request", validating: {
            let current = try Self.current(dispatch, store: self.store)
            if try !RuntimeStoragePolicy.exists(snapshot.file("review-request", store: self.store)) {
                guard try !RuntimeStoragePolicy.exists(snapshot.file("review-decision-intent", store: self.store)),
                      try !RuntimeStoragePolicy.exists(snapshot.file("review-decision", store: self.store)),
                      current.execution?.results.contains(where: { $0.attemptID == dispatch.attempt.id }) == false
                else { throw WorkflowArtifactError.incomplete }
            }
            try preparation.validateCurrent(store: self.store); try source.validate()
        })
        _ = try snapshot.validateCurrent(store: store)
        return .init(review: review, blockers: blockers, snapshot: snapshot)
    }

    /// Historical choice only. Reading it neither resumes completion nor grants a new approval.
    func reviewDecision(_ dispatch: WorkflowDispatch) throws -> WorkflowCandidateReviewDecision? {
        guard let recovery = try reviewDecisionRecovery(dispatch) else { return nil }
        guard recovery.recorded else { throw WorkflowArtifactError.incomplete }
        return recovery.decision
    }
    func reviewDecisionRecovery(_ dispatch: WorkflowDispatch) throws -> WorkflowReviewDecisionRecovery? {
        let workflow = try store.loadWorkflow(dispatch.workflowID)
        guard workflow.projectID == dispatch.projectID, try store.project(workflow.projectID).isSynthetic,
              dispatch.attempt.role == .review,
              let command = try store.commands(workflowID: workflow.id).first(where: { $0.id == dispatch.attempt.commandID }),
              try JSONDecoder().decode(WorkflowDispatch.self, from: command.payload) == dispatch
        else { throw WorkflowArtifactError.invalidBinding }
        let file = store.directory.appendingPathComponent("artifacts/review-decision-\(dispatch.attempt.id).json")
        let intent = store.directory.appendingPathComponent("artifacts/review-decision-intent-\(dispatch.attempt.id).json")
        let result = workflow.execution?.results.first(where: { $0.attemptID == dispatch.attempt.id })
        guard try RuntimeStoragePolicy.exists(intent) else {
            guard try !RuntimeStoragePolicy.exists(file), result == nil else { throw WorkflowArtifactError.incomplete }
            return nil
        }
        let decision = try RuntimeStoragePolicy.read(WorkflowCandidateReviewDecision.self, at: intent)
        try decision.snapshot.directory.validate(directory: true, privateDirectory: true)
        guard decision.dispatch == dispatch, decision.snapshot.directory.path == store.directory.appendingPathComponent("artifacts").path,
              decision.decidedAt.timeIntervalSince1970.isFinite, Self.reviewText(decision.reason),
              decision.result.attemptID == dispatch.attempt.id,
              Set(decision.dispositions.map(\.findingID)).count == decision.dispositions.count,
              decision.dispositions.allSatisfy({ Self.reviewText($0.reason) && WorkflowDigest.isValid($0.reviewDigest) }),
              WorkflowDigest.isValid(decision.snapshot.preparationDigest), WorkflowDigest.isValid(decision.snapshot.reviewDigest),
              try RuntimeStoragePolicy.read(WorkflowReviewRequestSnapshot.self, at: decision.snapshot.file("review-request", store: store)) == decision.snapshot
        else { throw WorkflowArtifactError.invalidBinding }
        guard (decision.purpose == .plan) == (decision.result.planReview != nil) else { throw WorkflowArtifactError.invalidBinding }
        if decision.purpose == .plan { try decision.validatePlanFiles(recorded: false) }
        let recorded = try RuntimeStoragePolicy.exists(file)
        if recorded {
            guard try RuntimeStoragePolicy.read(WorkflowCandidateReviewDecision.self, at: file) == decision
            else { throw WorkflowArtifactError.invalidBinding }
        }
        if let result {
            guard recorded, result == decision.result,
                  workflow.attempts.first(where: { $0.id == dispatch.attempt.id })?.outcome == (decision.action == .approve ? .succeeded : .failed)
            else { throw WorkflowArtifactError.invalidBinding }
        }
        return .init(decision: decision, recorded: recorded, applied: result != nil)
    }

    func decideReview(_ request: WorkflowCandidateReviewRequest, id: UUID, action: WorkflowCandidateReviewDecision.Action,
                      dispositions: [WorkflowReviewDisposition], reason: String, runtime: WorkflowRuntimeBinding,
                      coordinator: WorkflowCoordinator,
                      checkpoint: @Sendable (WorkflowReviewDecisionCheckpoint) async throws -> Void) async throws -> WorkflowCandidateReviewDecision {
        if request.purpose == .plan {
            return try await decidePlanReview(request, id: id, action: action, dispositions: dispositions, reason: reason,
                runtime: runtime, coordinator: coordinator, checkpoint: checkpoint)
        }
        try Task.checkCancellation()
        guard Self.reviewText(reason), let current = try await reviewRequest(request.dispatch, runtime: runtime),
              current.snapshot == request.snapshot, current.review == request.review else { throw WorkflowArtifactError.invalidBinding }
        let preparation = try request.snapshot.validateCurrent(store: store)
        let sorted = dispositions.sorted { $0.findingID < $1.findingID }
        let digest = try request.review.result.digest
        guard Set(sorted.map(\.findingID)).count == sorted.count,
              sorted.allSatisfy({ decision in
                  decision.reviewDigest == digest && Self.reviewText(decision.reason) &&
                  request.review.result.findings.contains(where: { $0.id == decision.findingID })
              }) else { throw WorkflowArtifactError.invalidBinding }
        let blockers = try reviewBlockers(request.review, preparation: preparation, dispositions: sorted)
        guard action != .approve || blockers.isEmpty else { throw WorkflowArtifactError.incomplete }
        let target = WorkflowCandidateValidationTarget(candidate: preparation.candidate, stepID: request.dispatch.attempt.stepID, attemptID: request.id)
        let artifact = try WorkflowArtifactReference(id: request.id, attemptID: request.id, digest: target.digest,
            parentArtifactIDs: request.dispatch.reservation.inputArtifactIDs, source: .synthetic)
        let result = try WorkflowStepResult(attemptID: request.id, artifact: artifact,
            validations: (preparation.candidateValidations ?? []).map { try $0.evidence })
        let prior = try reviewDecisionRecovery(request.dispatch)?.decision
        let choice = WorkflowCandidateReviewDecision(id: id, action: action, dispositions: sorted, reason: reason,
            decidedAt: prior?.decidedAt ?? Date(), result: result, snapshot: request.snapshot)
        try Task.checkCancellation()
        try preserve(choice, dispatch: request.dispatch, kind: "review-decision-intent", validating: {
            _ = try request.snapshot.validateCurrent(store: self.store)
        })
        try await checkpoint(.intentSaved)
        try Task.checkCancellation()
        try preserve(choice, dispatch: request.dispatch, kind: "review-decision", validating: {
            _ = try request.snapshot.validateCurrent(store: self.store)
            guard try RuntimeStoragePolicy.read(WorkflowCandidateReviewDecision.self, at: request.snapshot.file("review-decision-intent", store: self.store)) == choice
            else { throw WorkflowArtifactError.invalidBinding }
        })
        try await checkpoint(.decisionSaved)
        try Task.checkCancellation()
        // A saved choice alone cannot finish a stale attempt. Re-query original authority.
        guard let refreshed = try await reviewRequest(request.dispatch, runtime: runtime), refreshed.snapshot == request.snapshot
        else { throw WorkflowArtifactError.invalidBinding }
        let evidence = try await runtime.observe(request.dispatch)
        let record = try Self.current(request.dispatch, store: store)
        try await checkpoint(.beforeCompletion)
        try Task.checkCancellation()
        try await coordinator.finishReview(request.dispatch, expectedRevision: record.revision, evidence: evidence,
            outcome: action == .approve ? .succeeded : .failed, result: result, validating: { [store] in
                _ = try request.snapshot.validateCurrent(store: store)
                guard try RuntimeStoragePolicy.read(WorkflowCandidateReviewDecision.self, at: request.snapshot.file("review-decision", store: store)) == choice,
                      try RuntimeStoragePolicy.read(WorkflowCandidateReviewDecision.self, at: request.snapshot.file("review-decision-intent", store: store)) == choice
                else { throw WorkflowArtifactError.invalidBinding }
            })
        try await checkpoint(.completionSaved)
        return choice
    }

    private func reviewBlockers(_ review: WorkflowClaudeReview, preparation: WorkflowCandidateReviewPreparation,
                                dispositions: [WorkflowReviewDisposition]) throws -> Set<WorkflowReviewBlocker> {
        let dispatch = preparation.dispatch, record = try Self.current(dispatch, store: store)
        guard let step = record.plans.first(where: { $0.id == dispatch.attempt.planID })?.steps.first(where: { $0.id == dispatch.attempt.stepID })
        else { throw WorkflowArtifactError.invalidBinding }
        let target = WorkflowCandidateValidationTarget(candidate: preparation.candidate, stepID: step.id, attemptID: dispatch.attempt.id)
        return try review.result.blockers(expected: preparation.binding, attemptID: dispatch.attempt.id, validationTargetDigest: target.digest,
            requiredValidationIDs: step.validationIDs, validations: (preparation.candidateValidations ?? []).map { try $0.evidence },
            dispositions: dispositions, readOnlyVerified: review.source == .synthetic, inputComplete: true)
    }
    private static func reviewText(_ text: String) -> Bool {
        !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !text.contains("\0") && text.utf8.count <= 32_768
    }
}
