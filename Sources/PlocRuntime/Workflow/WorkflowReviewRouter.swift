import Foundation
import PlocCore

struct WorkflowReviewRequestSnapshot: Codable, Equatable, Sendable {
    let dispatch: WorkflowDispatch
    let runtime: WorkflowRuntimeReference
    let preparationDigest: String
    let reviewDigest: String
    let directory: RuntimeFileIdentity
    let source: WorkflowReviewSourceSnapshot
    var purpose: WorkflowManualReviewPurpose? = nil
}

public struct WorkflowCandidateReviewRequest: Sendable {
    public var id: UUID { snapshot.dispatch.attempt.id }
    public var dispatch: WorkflowDispatch { snapshot.dispatch }
    public let review: WorkflowClaudeReview
    public let blockers: Set<WorkflowReviewBlocker>
    public var purpose: WorkflowManualReviewPurpose { snapshot.purpose ?? .candidate }
    let snapshot: WorkflowReviewRequestSnapshot
}

public struct WorkflowCandidateReviewDecision: Codable, Equatable, Sendable {
    public enum Action: String, Codable, Sendable { case approve, requestChanges }
    public let id: UUID
    public let action: Action
    public let dispositions: [WorkflowReviewDisposition]
    public let reason: String
    public let decidedAt: Date
    public let result: WorkflowStepResult
    public var dispatch: WorkflowDispatch { snapshot.dispatch }
    public var purpose: WorkflowManualReviewPurpose { snapshot.purpose ?? .candidate }
    let snapshot: WorkflowReviewRequestSnapshot
}

public struct WorkflowReviewDecisionRecovery: Sendable {
    public let decision: WorkflowCandidateReviewDecision
    public let recorded: Bool
    /// The original step result was recorded. This does not make a stale review eligible again.
    public let applied: Bool
}

enum WorkflowReviewDecisionCheckpoint: Sendable { case intentSaved, decisionSaved, beforeCompletion, completionSaved }

/// Local business decisions. Provider transport approvals remain in WorkflowRequestRouter.
public struct WorkflowReviewRouter: Sendable {
    let store: WorkflowStore
    let bridge: WorkflowArtifactBridge
    let runtime: WorkflowRuntimeBinding
    let coordinator: WorkflowCoordinator
    let checkpoint: @Sendable (WorkflowReviewDecisionCheckpoint) async throws -> Void
    public init(store: WorkflowStore, bridge: WorkflowArtifactBridge, runtime: WorkflowRuntimeBinding, coordinator: WorkflowCoordinator) {
        self.init(store: store, bridge: bridge, runtime: runtime, coordinator: coordinator, checkpoint: { _ in })
    }
    init(store: WorkflowStore, bridge: WorkflowArtifactBridge, runtime: WorkflowRuntimeBinding, coordinator: WorkflowCoordinator,
         checkpoint: @escaping @Sendable (WorkflowReviewDecisionCheckpoint) async throws -> Void) {
        self.store = store; self.bridge = bridge; self.runtime = runtime; self.coordinator = coordinator; self.checkpoint = checkpoint
    }
    public func request(_ dispatch: WorkflowDispatch) async throws -> WorkflowCandidateReviewRequest? {
        try validateStore()
        return try await bridge.reviewRequest(dispatch, runtime: runtime)
    }
    public func decision(_ dispatch: WorkflowDispatch) async throws -> WorkflowCandidateReviewDecision? {
        try validateStore()
        return try await bridge.reviewDecision(dispatch)
    }
    public func recovery(_ dispatch: WorkflowDispatch) async throws -> WorkflowReviewDecisionRecovery? {
        try validateStore()
        return try await bridge.reviewDecisionRecovery(dispatch)
    }
    /// An explicit local business decision. A model response must not call this as human authority.
    /// Retain the ID and complete payload for retries; this never submits a provider or authorizes a retry.
    public func decide(_ request: WorkflowCandidateReviewRequest, id: UUID, action: WorkflowCandidateReviewDecision.Action,
                       dispositions: [WorkflowReviewDisposition], reason: String) async throws -> WorkflowCandidateReviewDecision {
        try validateStore()
        return try await bridge.decideReview(request, id: id, action: action, dispositions: dispositions, reason: reason,
            runtime: runtime, coordinator: coordinator, checkpoint: checkpoint)
    }
    private func validateStore() throws {
        guard store.directory == bridge.store.directory else { throw WorkflowArtifactError.invalidBinding }
    }
}
