import Foundation
import PlocCore

/// Explicit adapter input. This is neither an effective-model nor an effective-effort attestation.
public struct WorkflowModelRequest: Codable, Equatable, Sendable {
    public let model: String
    public let effort: String
    public init(model: String, effort: String) { self.model = model; self.effort = effort }

    func validate(provider: WorkflowProvider) throws {
        let efforts = provider == .codex ? ["none", "minimal", "low", "medium", "high", "xhigh"] :
            ["low", "medium", "high", "xhigh", "max"]
        guard model.utf8.count <= 256,
              model.range(of: "^[A-Za-z0-9][A-Za-z0-9._:/-]*$", options: .regularExpression) != nil,
              !model.unicodeScalars.contains(where: { CharacterSet.whitespacesAndNewlines.contains($0) }),
              efforts.contains(effort) else { throw WorkflowAdapterError.invalidBinding }
    }
}

extension WorkflowUsageRecord {
    /// Only the original synthetic Claude final response can substantiate an effective-model field.
    /// Codex thread metadata and outbound effort requests never acquire this meaning.
    func validateEffectiveModel(responseURL: URL) throws {
        guard let effectiveModel else { return }
        guard attribution.dispatch.attempt.provider == .claude, let sessionID,
              attribution.runtime != nil else { throw WorkflowAdapterError.invalidBinding }
        let response = try RuntimeStoragePolicy.read(WorkflowProviderResponse.self, at: responseURL)
        let collector = WorkflowUsageCollector(attribution: attribution, scope: .claudeFinal)
        collector.claudeResult(response.stdout, sessionID: sessionID, truncated: response.truncated)
        let original = collector.snapshot()
        guard original.effectiveModel == effectiveModel, original.sessionID == sessionID,
              samples.allSatisfy({ $0.sourceDigest == WorkflowDigest.hash(response.stdout) })
        else { throw WorkflowAdapterError.invalidBinding }
    }

    /// Reconcile observed outbound settings with the original local binding, never with a study declaration.
    func validateModelRequest(registration: WorkflowRegistration) throws {
        if let modelRequest {
            try modelRequest.validate(provider: registration.provider)
            guard attribution.runtime != nil, modelRequest == registration.modelRequest else {
                throw WorkflowAdapterError.invalidBinding
            }
        }
    }
}
