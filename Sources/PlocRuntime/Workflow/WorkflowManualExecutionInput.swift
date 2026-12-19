import Foundation
import PlocCore

/// Human-selected local execution input, distinct from the usage interchange format.
public struct WorkflowManualExecutionInput: Codable, Equatable, Sendable {
    public let dispatch: WorkflowDispatch
    public let registration: WorkflowRegistration
    public let context: WorkflowContextPacket
    public let reviewBinding: WorkflowReviewBinding?
    public let artifactPreparation: WorkflowArtifactPreparation?
    public let candidatePreparation: WorkflowCandidateReviewPreparation?
    public let planReviewPreparation: WorkflowManualPlanReviewPreparation?

    public init(dispatch: WorkflowDispatch, registration: WorkflowRegistration, context: WorkflowContextPacket,
                reviewBinding: WorkflowReviewBinding? = nil, artifactPreparation: WorkflowArtifactPreparation? = nil,
                candidatePreparation: WorkflowCandidateReviewPreparation? = nil,
                planReviewPreparation: WorkflowManualPlanReviewPreparation? = nil) {
        self.dispatch = dispatch; self.registration = registration; self.context = context
        self.reviewBinding = reviewBinding; self.artifactPreparation = artifactPreparation; self.candidatePreparation = candidatePreparation
        self.planReviewPreparation = planReviewPreparation
    }
    public func encoded() throws -> Data {
        try validate()
        let bytes = try WorkflowDigest.encode(self)
        guard bytes.count <= 524_288 else { throw WorkflowError.invalidValue }
        return bytes
    }
    public static func decode(_ bytes: Data) throws -> Self {
        guard !bytes.isEmpty, bytes.count <= 524_288 else { throw WorkflowError.invalidValue }
        let value = try JSONDecoder().decode(Self.self, from: bytes)
        guard try value.encoded() == bytes else { throw WorkflowError.invalidValue }
        return value
    }
    func validate() throws {
        let m = context.manifest, d = dispatch
        _ = try context.validatedPrompt()
        guard d.manualMeasurement != nil, d.attempt.id == d.attempt.commandID,
              registration.projectID == d.projectID, registration.provider == d.attempt.provider,
              registration.role == d.attempt.role, m.projectID == d.projectID, m.workflowID == d.workflowID,
              m.attemptID == d.attempt.id, m.role == d.attempt.role, m.planDigest == d.planDigest,
              m.artifacts.map(\.id) == d.reservation.inputArtifactIDs,
              [artifactPreparation != nil, candidatePreparation != nil, planReviewPreparation != nil].filter({ $0 }).count <= 1
        else { throw WorkflowError.invalidReference }
        if let artifactPreparation {
            guard d.attempt.provider == .codex, artifactPreparation.space.dispatch == d,
                  artifactPreparation.context == context else { throw WorkflowError.invalidReference }
        }
        if let candidatePreparation {
            guard d.attempt.role == .review, candidatePreparation.dispatch == d,
                  candidatePreparation.context == context, candidatePreparation.binding == reviewBinding
            else { throw WorkflowError.invalidReference }
        }
        if let planReviewPreparation {
            guard d.attempt.role == .review, planReviewPreparation.dispatch == d,
                  planReviewPreparation.context == context, planReviewPreparation.binding == reviewBinding,
                  reviewBinding?.candidateOID == nil, reviewBinding?.targetExpectedOID == nil
            else { throw WorkflowError.invalidReference }
        }
        if d.attempt.role == .review {
            guard let reviewBinding else { throw WorkflowError.invalidReference }
            _ = try WorkflowClaudeReviewer.launch(registration: registration, context: context, binding: reviewBinding)
        } else {
            guard reviewBinding == nil, candidatePreparation == nil, planReviewPreparation == nil else { throw WorkflowError.invalidReference }
            _ = try WorkflowCodexAdapter.launch(registration: registration, context: context)
        }
    }
    func launch(bridge: WorkflowArtifactBridge?) throws -> WorkflowRuntimeLaunch {
        _ = try encoded()
        if let artifactPreparation {
            guard let bridge else { throw WorkflowArtifactError.incomplete }
            return try WorkflowCodexAdapter.launch(registration: registration, preparation: artifactPreparation, artifacts: bridge.artifacts)
        }
        if let candidatePreparation {
            guard let bridge else { throw WorkflowArtifactError.incomplete }
            let launch = try WorkflowClaudeReviewer.launch(registration: registration, preparation: candidatePreparation)
            return .init(registration: registration, capabilities: launch.capabilities, prompt: launch.prompt,
                adapter: .claudeReview, context: context, reviewBinding: reviewBinding,
                candidatePreparation: candidatePreparation, candidateBridge: bridge)
        }
        if let planReviewPreparation {
            guard let bridge, let reviewBinding else { throw WorkflowArtifactError.incomplete }
            let launch = try WorkflowClaudeReviewer.launch(registration: registration, context: context, binding: reviewBinding)
            return .init(registration: registration, capabilities: launch.capabilities, prompt: launch.prompt,
                adapter: .claudeReview, context: context, reviewBinding: reviewBinding,
                planReviewPreparation: planReviewPreparation, candidateBridge: bridge)
        }
        if let reviewBinding { return try WorkflowClaudeReviewer.launch(registration: registration, context: context, binding: reviewBinding) }
        return try WorkflowCodexAdapter.launch(registration: registration, context: context)
    }
}
