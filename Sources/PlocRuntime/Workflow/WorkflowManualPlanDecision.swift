import Foundation
import PlocCore

extension WorkflowReviewRequestSnapshot {
    func planPreparation() throws -> WorkflowManualPlanReviewPreparation {
        try directory.validate(directory: true, privateDirectory: true)
        let root = URL(fileURLWithPath: directory.path)
        let preparation = try RuntimeStoragePolicy.read(WorkflowManualPlanReviewPreparation.self,
            at: root.appendingPathComponent("plan-review-preparation-\(dispatch.attempt.id).json"))
        guard purpose == .plan, dispatch.manualMeasurement != nil,
              preparation.dispatch == dispatch, preparation.binding.candidateOID == nil,
              preparation.binding.targetExpectedOID == nil,
              try WorkflowDigest.hash(WorkflowDigest.encode(preparation)) == preparationDigest,
              try RuntimeStoragePolicy.read(Self.self, at: root.appendingPathComponent("review-request-\(dispatch.attempt.id).json")) == self
        else { throw WorkflowArtifactError.invalidBinding }
        try source.validate()
        return preparation
    }
    func validatePlanCurrent(store: WorkflowStore) throws -> WorkflowManualPlanReviewPreparation {
        let record = try WorkflowArtifactBridge.current(dispatch, store: store), preparation = try planPreparation()
        guard directory.path == store.directory.appendingPathComponent("artifacts").path,
              record.attempts.first(where: { $0.id == dispatch.attempt.id })?.runtime == runtime,
              try WorkflowManualInputPreparation.read(dispatch, store: store)?.input?.planReviewPreparation == preparation
        else { throw WorkflowArtifactError.invalidBinding }
        try preparation.validateEvidence(store: store, record: record)
        return preparation
    }
}

private struct WorkflowPlanReviewChoice: Codable {
    let id: UUID
    let action: WorkflowCandidateReviewDecision.Action
    let dispositions: [WorkflowReviewDisposition]
    let reason: String
    let decidedAt: Date
    let snapshot: WorkflowReviewRequestSnapshot
    func result(review: WorkflowClaudeReview, preparation: WorkflowManualPlanReviewPreparation) throws -> WorkflowStepResult {
        let digest = try WorkflowDigest.hash(WorkflowDigest.encode(self)), dispatch = snapshot.dispatch
        return .init(attemptID: dispatch.attempt.id,
            artifact: .init(id: dispatch.attempt.id, attemptID: dispatch.attempt.id, digest: digest,
                parentArtifactIDs: dispatch.reservation.inputArtifactIDs, source: .synthetic), validations: [],
            planReview: .init(binding: preparation.binding, reviewDigest: try review.result.digest, artifactDigest: digest))
    }
}

extension WorkflowCandidateReviewDecision {
    func planReviewResult() throws -> WorkflowClaudeReview {
        try validatePlanFiles(recorded: false)
        let preparation = try snapshot.planPreparation()
        let response = try RuntimeStoragePolicy.read(WorkflowProviderResponse.self,
            at: URL(fileURLWithPath: snapshot.source.parent.path).appendingPathComponent("provider-response.json"))
        return try WorkflowClaudeReviewer.decodeSynthetic(response.stdout, expected: preparation.binding,
            expectedSessionID: dispatch.attempt.id.uuidString)
    }
    /// Checks immutable evidence only; this neither grants current approval nor completes a saved intent.
    func validatePlanFiles(recorded: Bool = true) throws {
        let preparation = try snapshot.planPreparation()
        let response = try RuntimeStoragePolicy.read(WorkflowProviderResponse.self,
            at: URL(fileURLWithPath: snapshot.source.parent.path).appendingPathComponent("provider-response.json"))
        let review = try WorkflowClaudeReviewer.decodeSynthetic(response.stdout, expected: preparation.binding,
            expectedSessionID: dispatch.attempt.id.uuidString)
        guard try WorkflowDigest.hash(WorkflowDigest.encode(review)) == snapshot.reviewDigest,
              result == (try WorkflowPlanReviewChoice(id: id, action: action, dispositions: dispositions, reason: reason,
                decidedAt: decidedAt, snapshot: snapshot).result(review: review, preparation: preparation)),
              !reason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !reason.contains("\0"), reason.utf8.count <= 32_768,
              decidedAt.timeIntervalSince1970.isFinite,
              Set(dispositions.map(\.findingID)).count == dispositions.count,
              dispositions.allSatisfy({ disposition in
                  disposition.reviewDigest == result.planReview?.reviewDigest &&
                  !disposition.reason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
                  !disposition.reason.contains("\0") && disposition.reason.utf8.count <= 32_768 &&
                  review.result.findings.contains { $0.id == disposition.findingID }
              }) else { throw WorkflowArtifactError.invalidBinding }
        if action == .approve {
            guard try review.result.contentBlockers(expected: preparation.binding, dispositions: dispositions,
                readOnlyVerified: review.source == .synthetic, inputComplete: true).isEmpty else { throw WorkflowArtifactError.incomplete }
        }
        let root = URL(fileURLWithPath: snapshot.directory.path)
        for kind in recorded ? ["review-decision-intent", "review-decision"] : ["review-decision-intent"] {
            guard try RuntimeStoragePolicy.read(Self.self, at: root.appendingPathComponent("\(kind)-\(dispatch.attempt.id).json")) == self
            else { throw WorkflowArtifactError.invalidBinding }
        }
    }
}

/// A plan review carries unchanged code ancestry and the exact human choice, not a code candidate.
struct WorkflowManualPlanReviewArtifact: Codable, Equatable, Sendable {
    let decision: WorkflowCandidateReviewDecision
    let inputOID: String
    var ref: String { "refs/ploc/workflow/\(decision.dispatch.workflowID)/plan-reviews/\(decision.dispatch.attempt.id)" }
    var reference: WorkflowArtifactReference { decision.result.artifact! }
    var contextInput: WorkflowContextInput {
        get throws {
            let preparation = try decision.snapshot.planPreparation()
            let response = try RuntimeStoragePolicy.read(WorkflowProviderResponse.self,
                at: URL(fileURLWithPath: decision.snapshot.source.parent.path).appendingPathComponent("provider-response.json"))
            let review = try WorkflowClaudeReviewer.decodeSynthetic(response.stdout, expected: preparation.binding,
                expectedSessionID: decision.dispatch.attempt.id.uuidString)
            let export = Export(artifact: reference, review: review.result, decisionID: decision.id,
                dispositions: decision.dispositions, reason: decision.reason,
                reviewedInputs: preparation.context.inputs.filter { $0.id != "plan" })
            return .init(id: "plan-review-\(reference.id)", projectID: decision.dispatch.projectID,
                text: String(decoding: try WorkflowDigest.encode(export), as: UTF8.self))
        }
    }
    private struct Export: Codable {
        let artifact: WorkflowArtifactReference
        let review: WorkflowReviewResult
        let decisionID: UUID
        let dispositions: [WorkflowReviewDisposition]
        let reason: String
        let reviewedInputs: [WorkflowContextInput]
    }
}

extension WorkflowArtifactBridge {
    func planReviewRequest(_ dispatch: WorkflowDispatch, runtime: WorkflowRuntimeBinding) async throws -> WorkflowCandidateReviewRequest? {
        try Task.checkCancellation()
        let original = try Self.current(dispatch, store: store)
        let preparation = try RuntimeStoragePolicy.read(WorkflowManualPlanReviewPreparation.self,
            at: WorkflowManualPlanReviewPreparation.file(dispatch, store: store))
        guard try WorkflowManualInputPreparation.read(dispatch, store: store)?.input?.planReviewPreparation == preparation,
              try !RuntimeStoragePolicy.exists(store.directory.appendingPathComponent("artifacts/review-preparation-\(dispatch.attempt.id).json"))
        else { throw WorkflowArtifactError.invalidBinding }
        try await validateManualPlanReview(preparation, dispatch: dispatch)
        guard try await runtime.observe(dispatch).decision == .terminationObserved else {
            for kind in ["review-request", "review-decision-intent", "review-decision"] {
                guard try !RuntimeStoragePolicy.exists(store.directory.appendingPathComponent("artifacts/\(kind)-\(dispatch.attempt.id).json"))
                else { throw WorkflowArtifactError.incomplete }
            }
            guard original.execution?.results.contains(where: { $0.attemptID == dispatch.attempt.id }) == false else { throw WorkflowArtifactError.incomplete }
            return nil
        }
        guard let review = try await runtime.reviewResult(dispatch), review.result.binding == preparation.binding else { throw WorkflowArtifactError.incomplete }
        let source = try await runtime.reviewSource(dispatch, expected: review)
        try await validateManualPlanReview(preparation, dispatch: dispatch)
        let record = try Self.current(dispatch, store: store)
        guard let reference = record.attempts.first(where: { $0.id == dispatch.attempt.id })?.runtime else { throw WorkflowArtifactError.invalidBinding }
        let snapshot = try WorkflowReviewRequestSnapshot(dispatch: dispatch, runtime: reference,
            preparationDigest: WorkflowDigest.hash(WorkflowDigest.encode(preparation)), reviewDigest: WorkflowDigest.hash(WorkflowDigest.encode(review)),
            directory: .capture(store.directory.appendingPathComponent("artifacts"), directory: true, privateDirectory: true), source: source, purpose: .plan)
        let blockers = try review.result.contentBlockers(expected: preparation.binding, dispositions: [],
            readOnlyVerified: review.source == .synthetic, inputComplete: true)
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
        _ = try snapshot.validatePlanCurrent(store: store)
        return .init(review: review, blockers: blockers, snapshot: snapshot)
    }

    func decidePlanReview(_ request: WorkflowCandidateReviewRequest, id: UUID, action: WorkflowCandidateReviewDecision.Action,
                          dispositions: [WorkflowReviewDisposition], reason: String, runtime: WorkflowRuntimeBinding,
                          coordinator: WorkflowCoordinator,
                          checkpoint: @Sendable (WorkflowReviewDecisionCheckpoint) async throws -> Void) async throws -> WorkflowCandidateReviewDecision {
        try Task.checkCancellation()
        guard !reason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !reason.contains("\0"), reason.utf8.count <= 32_768,
              let current = try await planReviewRequest(request.dispatch, runtime: runtime),
              current.snapshot == request.snapshot, current.review == request.review else { throw WorkflowArtifactError.invalidBinding }
        let preparation = try request.snapshot.validatePlanCurrent(store: store), sorted = dispositions.sorted { $0.findingID < $1.findingID }
        let digest = try request.review.result.digest
        guard Set(sorted.map(\.findingID)).count == sorted.count, sorted.allSatisfy({ disposition in
            disposition.reviewDigest == digest && !disposition.reason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
            !disposition.reason.contains("\0") && disposition.reason.utf8.count <= 32_768 &&
            request.review.result.findings.contains { $0.id == disposition.findingID }
        }) else { throw WorkflowArtifactError.invalidBinding }
        let blockers = try request.review.result.contentBlockers(expected: preparation.binding, dispositions: sorted,
            readOnlyVerified: request.review.source == .synthetic, inputComplete: true)
        guard action != .approve || blockers.isEmpty else { throw WorkflowArtifactError.incomplete }
        let recovery = try reviewDecisionRecovery(request.dispatch), date = recovery?.decision.decidedAt ?? Date()
        let result = try WorkflowPlanReviewChoice(id: id, action: action, dispositions: sorted, reason: reason,
            decidedAt: date, snapshot: request.snapshot).result(review: request.review, preparation: preparation)
        let choice = WorkflowCandidateReviewDecision(id: id, action: action, dispositions: sorted, reason: reason,
            decidedAt: date, result: result, snapshot: request.snapshot)
        try Task.checkCancellation()
        try preserve(choice, dispatch: request.dispatch, kind: "review-decision-intent", validating: {
            _ = try request.snapshot.validatePlanCurrent(store: self.store)
        })
        try await checkpoint(.intentSaved); try Task.checkCancellation()
        try preserve(choice, dispatch: request.dispatch, kind: "review-decision", validating: {
            _ = try request.snapshot.validatePlanCurrent(store: self.store); try choice.validatePlanFiles(recorded: false)
        })
        try await checkpoint(.decisionSaved); try Task.checkCancellation()
        if action == .approve {
            if recovery?.applied == true {
                guard try await artifacts.planReview(id: request.id).decision == choice else { throw WorkflowArtifactError.invalidBinding }
            } else { _ = try await artifacts.recordPlanReview(choice) }
        }
        guard let refreshed = try await planReviewRequest(request.dispatch, runtime: runtime), refreshed.snapshot == request.snapshot else { throw WorkflowArtifactError.invalidBinding }
        let evidence = try await runtime.observe(request.dispatch)
        try await checkpoint(.beforeCompletion); try Task.checkCancellation()
        try await validateManualPlanReview(preparation, dispatch: request.dispatch)
        let record = try Self.current(request.dispatch, store: store)
        try await coordinator.finishReview(request.dispatch, expectedRevision: record.revision, evidence: evidence,
            outcome: action == .approve ? .succeeded : .failed, result: result, validating: { [store] in
                _ = try request.snapshot.validatePlanCurrent(store: store); try choice.validatePlanFiles()
            })
        try await checkpoint(.completionSaved)
        return choice
    }
}
