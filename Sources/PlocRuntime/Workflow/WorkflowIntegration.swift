import Foundation
import PlocCore

/// A fresh, read-only view of the exact candidate and its original review evidence.
/// Viewing this record is neither local-application approval nor an E2E result.
public struct WorkflowIntegrationPreview: Sendable {
    public let dispatch: WorkflowDispatch
    public let candidate: WorkflowGitCandidate
    public let changes: WorkflowArtifactExport
    public let review: WorkflowClaudeReview
    public let validations: [WorkflowCandidateValidationResult]
    public let decision: WorkflowCandidateReviewDecision?
    public let target: WorkflowIntegrationTarget
    public let sampledAt: Date
    public var reviewApproved: Bool { decision?.action == .approve }
}

public struct WorkflowIntegrationTarget: Codable, Equatable, Sendable {
    public let checkout: String
    public let targetRef: String
    public let expectedOID: String
    public let indexTreeOID: String
    let repository: RuntimeFileIdentity
    let administrative: RuntimeFileIdentity
    let common: RuntimeFileIdentity
    let registrationDigest: String
    let indexDigest: String
}

struct WorkflowIntegration: Sendable {
    let bridge: WorkflowArtifactBridge
    let runtime: WorkflowRuntimeBinding
    let checkpoint: @Sendable (WorkflowMergeCheckpoint) async throws -> Void
    init(bridge: WorkflowArtifactBridge, runtime: WorkflowRuntimeBinding,
         checkpoint: @escaping @Sendable (WorkflowMergeCheckpoint) async throws -> Void = { _ in }) {
        self.bridge = bridge; self.runtime = runtime; self.checkpoint = checkpoint
    }

    func preview(_ dispatch: WorkflowDispatch) async throws -> WorkflowIntegrationPreview {
        try Task.checkCancellation()
        let record = try WorkflowArtifactBridge.current(dispatch, store: bridge.store)
        guard dispatch.attempt.role == .review else { throw WorkflowArtifactError.invalidBinding }
        let preparation = try RuntimeStoragePolicy.read(WorkflowCandidateReviewPreparation.self,
            at: bridge.store.directory.appendingPathComponent("artifacts/review-preparation-\(dispatch.attempt.id).json"))
        guard let request = try await bridge.reviewRequest(dispatch, runtime: runtime) else { throw WorkflowArtifactError.incomplete }
        let recovery = try await bridge.reviewDecisionRecovery(dispatch)
        if let recovery {
            guard recovery.recorded, recovery.applied,
                  recovery.decision.snapshot == request.snapshot else { throw WorkflowArtifactError.incomplete }
        }
        let changes: WorkflowArtifactExport
        let manualScope = try WorkflowManualExecutionResources.read(record.id, store: bridge.store)?.scope
        if let scope = record.planning?.scope ?? manualScope {
            guard scope.allowedPaths == bridge.allowedPaths else { throw WorkflowArtifactError.invalidBinding }
            changes = try await bridge.artifacts.exportCandidate(preparation.candidate, withinScopes: scope.allowedPaths)
        } else {
            changes = try await bridge.artifacts.exportCandidate(preparation.candidate, allowedPaths: bridge.allowedPaths)
        }
        let target = try await bridge.artifacts.integrationTarget(preparation.candidate)
        // Revalidate after Git awaits. A concurrent retry/stop/decision cannot lend authority
        // from a different candidate to the bytes that were just read.
        guard try bridge.store.loadWorkflow(record.id) == record,
              try request.snapshot.validateCurrent(store: bridge.store) == preparation,
              try await bridge.reviewDecisionRecovery(dispatch)?.decision == recovery?.decision,
              changes.candidateOID == preparation.candidate.commitOID,
              changes.baseOID == target.expectedOID else { throw WorkflowArtifactError.invalidBinding }
        return .init(dispatch: dispatch, candidate: preparation.candidate, changes: changes, review: request.review,
            validations: preparation.candidateValidations ?? [], decision: recovery?.decision, target: target, sampledAt: Date())
    }
}
