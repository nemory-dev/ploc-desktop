import Foundation
import PlocCore

public enum WorkflowManualReviewPurpose: String, Codable, Sendable { case plan, candidate }

/// A human-authored call input. A saved intent alone is not a prepared or submitted call.
public struct WorkflowManualInputPreparation: Codable, Equatable, Sendable {
    public let dispatch: WorkflowDispatch
    public let prompt: String
    public var input: WorkflowManualExecutionInput?
    public let reviewPurpose: WorkflowManualReviewPurpose?

    public init(dispatch: WorkflowDispatch, prompt: String, input: WorkflowManualExecutionInput? = nil,
                reviewPurpose: WorkflowManualReviewPurpose? = nil) {
        self.dispatch = dispatch; self.prompt = prompt; self.input = input; self.reviewPurpose = reviewPurpose
    }

    public func validate() throws {
        try Self.validatePrompt(prompt, dispatch: dispatch)
        guard (dispatch.attempt.role == .review) == (reviewPurpose != nil) else { throw WorkflowArtifactError.invalidBinding }
        if let input {
            guard input.dispatch == dispatch,
                  input.context.inputs.first(where: { $0.id == "manual-prompt" })?.text == prompt,
                  input.context.manifest.inputs.first(where: { $0.id == "manual-prompt" })?.required == true,
                  input.context.manifest.inputs.first(where: { $0.id == "manual-prompt" })?.kind == .evidence
            else { throw WorkflowArtifactError.invalidBinding }
            switch reviewPurpose {
            case nil:
                guard let preparation = input.artifactPreparation, preparation.manualPrompt == prompt,
                      preparation.context == input.context, input.reviewBinding == nil,
                      input.candidatePreparation == nil, input.planReviewPreparation == nil else { throw WorkflowArtifactError.invalidBinding }
            case .plan:
                guard let preparation = input.planReviewPreparation, preparation.manualPrompt == prompt,
                      preparation.context == input.context, preparation.binding == input.reviewBinding,
                      input.artifactPreparation == nil, input.candidatePreparation == nil else { throw WorkflowArtifactError.invalidBinding }
            case .candidate:
                guard let preparation = input.candidatePreparation, preparation.manualPrompt == prompt,
                      preparation.context == input.context, preparation.binding == input.reviewBinding,
                      input.artifactPreparation == nil, input.planReviewPreparation == nil else { throw WorkflowArtifactError.invalidBinding }
            }
            _ = try input.encoded()
        }
    }
    static func validatePrompt(_ prompt: String, dispatch: WorkflowDispatch) throws {
        guard dispatch.manualMeasurement != nil,
              dispatch.attempt.provider == (dispatch.attempt.role == .review ? .claude : .codex),
              [.planning, .implementation, .retrospective, .review].contains(dispatch.attempt.role),
              !prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !prompt.contains("\0"), prompt.utf8.count <= 32_768 else { throw WorkflowError.invalidValue }
    }
    static func file(_ dispatch: WorkflowDispatch, store: WorkflowStore) -> URL {
        store.directory.appendingPathComponent("execution/\(dispatch.workflowID)/manual-inputs/\(dispatch.attempt.id).json")
    }
    static func read(_ dispatch: WorkflowDispatch, store: WorkflowStore) throws -> Self? {
        let path = file(dispatch, store: store)
        guard try RuntimeStoragePolicy.exists(path) else { return nil }
        let value = try RuntimeStoragePolicy.read(Self.self, at: path)
        guard value.dispatch == dispatch,
              let resources = try WorkflowManualExecutionResources.read(dispatch.workflowID, store: store), resources.ready,
              resources.projectID == dispatch.projectID, resources.planID == dispatch.attempt.planID,
              resources.planDigest == dispatch.planDigest,
              resources.studyID == dispatch.manualMeasurement?.studyID, resources.trialID == dispatch.manualMeasurement?.trialID,
              resources.manifestDigest == dispatch.manualMeasurement?.manifestDigest,
              let command = try store.commands(workflowID: dispatch.workflowID).first(where: { $0.id == dispatch.attempt.commandID }),
              try JSONDecoder().decode(WorkflowDispatch.self, from: command.payload) == dispatch
        else { throw WorkflowArtifactError.invalidBinding }
        try value.validate()
        if let input = value.input {
            guard input.context.manifest.instructions == resources.scope.instructions,
                  input.context.manifest.instructionVersion == resources.scope.instructionVersion,
                  input.context.manifest.testConfigurationVersion == resources.scope.testConfigurationVersion
            else { throw WorkflowArtifactError.invalidBinding }
            if let preparation = input.artifactPreparation {
                guard preparation.allowedPaths == resources.scope.allowedPaths,
                      try RuntimeStoragePolicy.read(WorkflowArtifactPreparation.self,
                    at: store.directory.appendingPathComponent("artifacts/preparation-\(dispatch.attempt.id).json")) == preparation
                else { throw WorkflowArtifactError.invalidBinding }
            }
            if let preparation = input.planReviewPreparation {
                guard preparation.binding.baseOID == resources.scope.baseOID,
                      try RuntimeStoragePolicy.read(WorkflowManualPlanReviewPreparation.self,
                        at: WorkflowManualPlanReviewPreparation.file(dispatch, store: store)) == preparation
                else { throw WorkflowArtifactError.invalidBinding }
            }
            if let preparation = input.candidatePreparation {
                guard preparation.binding.baseOID == resources.scope.baseOID,
                      try RuntimeStoragePolicy.read(WorkflowCandidateReviewPreparation.self,
                        at: store.directory.appendingPathComponent("artifacts/review-preparation-\(dispatch.attempt.id).json")) == preparation
                else { throw WorkflowArtifactError.invalidBinding }
                try preparation.validateSelectedRecords(store: store)
            }
        }
        return value
    }
    static func registration(_ preparation: WorkflowArtifactPreparation, project: WorkflowPlanningProject) throws -> WorkflowRegistration {
        // Document producers use the same registered Codex executable inside the prepared
        // input checkout, with their own read-only role and document response contract.
        let original = project.implementation
        let relative = String(original.executable.path.dropFirst(original.directory.path.count + 1))
        let registration = try WorkflowRegistration(project: project.project, provider: .codex, role: preparation.space.dispatch.attempt.role,
            directory: preparation.space.directory, executable: preparation.space.directory.appendingPathComponent(relative),
            launcher: URL(fileURLWithPath: original.launcher.path), modelRequest: original.modelRequest, cliVersionEvidence: original.cliVersionEvidence)
        guard try WorkflowRegistration.digest(registration.executable) == WorkflowRegistration.digest(original.executable)
        else { throw WorkflowAdapterError.invalidBinding }
        return registration
    }
}
