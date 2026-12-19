import Foundation
import PlocCore

/// The first application of an already approved candidate after its original execution ended.
public struct WorkflowInitialDeliveryPreview: Sendable {
    public let candidate: WorkflowIntegrationPreview
    public let workflowDigest: String
    public let originalDeadline: Date
}

/// Grants only this merge execution; implementation and E2E retain their separate gates.
public struct WorkflowInitialDeliveryApproval: Codable, Equatable, Sendable {
    public let id: UUID
    public let executionID: UUID
    public let dispatch: WorkflowDispatch
    public let candidate: WorkflowGitCandidate
    public let target: WorkflowIntegrationTarget
    public let decision: WorkflowCandidateReviewDecision
    public let workflowDigest: String
    public let originalDeadline: Date
    public let originalAttemptDeadline: Date
    public let approvedAt: Date
    public let expiresAt: Date
    public let reason: String

    init(_ shown: WorkflowInitialDeliveryPreview, reason: String, durationSeconds: Int) throws {
        try WorkflowMergeCancellation.validateReason(reason)
        guard (1...3600).contains(durationSeconds), let decision = shown.candidate.decision,
              decision.action == .approve else { throw WorkflowError.invalidValue }
        id = UUID(); executionID = UUID(); dispatch = shown.candidate.dispatch
        candidate = shown.candidate.candidate; target = shown.candidate.target; self.decision = decision
        workflowDigest = shown.workflowDigest; originalDeadline = shown.originalDeadline
        originalAttemptDeadline = dispatch.reservation.deadline
        approvedAt = Date(); expiresAt = approvedAt.addingTimeInterval(TimeInterval(durationSeconds)); self.reason = reason
    }
    func file(_ store: WorkflowStore) -> URL {
        store.directory.appendingPathComponent("artifacts/initial-delivery-\(id).json")
    }
    static func eligible(_ dispatch: WorkflowDispatch, store: WorkflowStore, now: Date = Date()) throws -> WorkflowRecord {
        let record = try WorkflowArtifactBridge.currentEvidence(dispatch, store: store)
        guard dispatch.attempt.role == .review, let execution = record.execution,
              (execution.control == .stopped && record.state == .failed) ||
                ([.running, .paused].contains(execution.control) && now >= min(execution.deadline, dispatch.reservation.deadline)),
              record.planning?.activeCallID == nil,
              try store.commands(workflowID: record.id).allSatisfy({ !$0.holdsProviderSlot })
        else { throw WorkflowArtifactError.incomplete }
        return record
    }
    func validateEvidence(store: WorkflowStore) throws {
        let record = try Self.eligible(dispatch, store: store)
        guard try WorkflowDeliveryContinuation.digest(record) == workflowDigest,
              record.execution?.deadline == originalDeadline,
              dispatch.reservation.deadline == originalAttemptDeadline,
              decision.dispatch == dispatch, decision.action == .approve,
              record.execution?.results.contains(decision.result) == true,
              try RuntimeStoragePolicy.read(WorkflowCandidateReviewDecision.self, at: decision.snapshot.file("review-decision", store: store)) == decision,
              try RuntimeStoragePolicy.read(WorkflowCandidateReviewDecision.self, at: decision.snapshot.file("review-decision-intent", store: store)) == decision,
              try decision.snapshot.validateEvidence(store: store, record: record).candidate == candidate
        else { throw WorkflowError.conflict }
    }
    func authorize(_ merge: WorkflowMergeIntent, store: WorkflowStore) throws {
        guard try !RuntimeStoragePolicy.exists(WorkflowMergeIntent.file(dispatch.workflowID, store: store)),
              try !RuntimeStoragePolicy.exists(file(store)), merge.initialApproval == self,
              merge.id == executionID, merge.supersedesIntentID == nil, merge.continuation == nil
        else { throw WorkflowError.conflict }
        try validateEvidence(store: store); try Task.checkCancellation()
        try RuntimeStoragePolicy.write(self, at: file(store))
        try validate(merge, store: store)
    }
    func validate(_ merge: WorkflowMergeIntent, store: WorkflowStore, active: Bool = true, now: Date = Date()) throws {
        guard merge.id == executionID, merge.dispatch == dispatch, merge.candidate == candidate,
              merge.target == target, merge.decision == decision, merge.supersedesIntentID == nil, merge.continuation == nil,
              try RuntimeStoragePolicy.read(Self.self, at: file(store)) == self,
              approvedAt.timeIntervalSince1970.isFinite, expiresAt.timeIntervalSince1970.isFinite,
              expiresAt > approvedAt, expiresAt.timeIntervalSince(approvedAt) <= 3600,
              !active || (now >= approvedAt && now < expiresAt) else { throw WorkflowError.invalidTransition }
        try WorkflowMergeCancellation.validateReason(reason)
        if active { try validateEvidence(store: store) }
    }
}

extension WorkflowIntegration {
    func initialDelivery(_ dispatch: WorkflowDispatch) async throws -> WorkflowInitialDeliveryPreview {
        let record = try WorkflowInitialDeliveryApproval.eligible(dispatch, store: bridge.store)
        guard try !RuntimeStoragePolicy.exists(WorkflowMergeIntent.file(record.id, store: bridge.store)),
              let recovery = try await bridge.reviewDecisionRecovery(dispatch), recovery.applied, recovery.recorded,
              recovery.decision.action == .approve else { throw WorkflowArtifactError.incomplete }
        let preparation = try recovery.decision.snapshot.validateEvidence(store: bridge.store, record: record)
        guard let review = try await runtime.reviewResult(dispatch), review.result.binding == preparation.binding,
              try WorkflowDeliveryContinuation.digest(review) == recovery.decision.snapshot.reviewDigest
        else { throw WorkflowArtifactError.invalidBinding }
        let changes: WorkflowArtifactExport
        let manualScope = try WorkflowManualExecutionResources.read(record.id, store: bridge.store)?.scope
        if let scope = record.planning?.scope ?? manualScope {
            guard scope.allowedPaths == bridge.allowedPaths else { throw WorkflowArtifactError.invalidBinding }
            changes = try await bridge.artifacts.exportCandidate(preparation.candidate, withinScopes: scope.allowedPaths)
        } else { changes = try await bridge.artifacts.exportCandidate(preparation.candidate, allowedPaths: bridge.allowedPaths) }
        let target = try await bridge.artifacts.integrationTarget(preparation.candidate)
        guard try bridge.store.loadWorkflow(record.id) == record,
              try recovery.decision.snapshot.validateEvidence(store: bridge.store, record: record) == preparation,
              try await bridge.reviewDecisionRecovery(dispatch)?.decision == recovery.decision,
              changes.candidateOID == preparation.candidate.commitOID, changes.baseOID == target.expectedOID,
              try !RuntimeStoragePolicy.exists(WorkflowMergeIntent.file(record.id, store: bridge.store))
        else { throw WorkflowError.conflict }
        return .init(candidate: .init(dispatch: dispatch, candidate: preparation.candidate, changes: changes, review: review,
            validations: preparation.candidateValidations ?? [], decision: recovery.decision, target: target, sampledAt: Date()),
            workflowDigest: try WorkflowDeliveryContinuation.digest(record), originalDeadline: record.execution!.deadline)
    }
    func applyInitialDelivery(_ shown: WorkflowInitialDeliveryPreview, reason: String, durationSeconds: Int) async throws -> WorkflowMergeSnapshot {
        let fresh = try await initialDelivery(shown.candidate.dispatch), a = fresh.candidate, b = shown.candidate
        guard fresh.workflowDigest == shown.workflowDigest, fresh.originalDeadline == shown.originalDeadline,
              a.candidate == b.candidate, a.target == b.target, a.decision == b.decision,
              a.changes == b.changes, a.review == b.review, a.validations == b.validations
        else { throw WorkflowError.conflict }
        let approval = try WorkflowInitialDeliveryApproval(fresh, reason: reason, durationSeconds: durationSeconds)
        let launcher = try await bridge.runner.integrationLauncher(), git = try await WorkflowGit.mutationExecutable()
        let intent = try WorkflowMergeIntent(id: approval.executionID, dispatch: a.dispatch, candidate: a.candidate,
            target: a.target, decision: approval.decision, approvedAt: approval.approvedAt, launcher: launcher,
            launcherDigest: WorkflowRegistration.digest(launcher), gitExecutable: git, gitDigest: WorkflowRegistration.digest(git), initialApproval: approval)
        return try await bridge.artifacts.applyIntegration(intent, store: bridge.store, checkpoint: checkpoint)
    }
}
