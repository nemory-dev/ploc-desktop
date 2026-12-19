import Foundation
import PlocCore

public enum WorkflowAdapterError: Error, Equatable, Sendable {
    case unsupportedCapability, actualGateClosed, invalidBinding
}

public enum WorkflowProviderCapability: String, Codable, Hashable, Sendable {
    case planning, implementation, review, retrospective, structuredResult, approvals, questions, exactResume, usage
}

/// Explicit capabilities; an absent capability never selects a different provider.
public struct WorkflowProviderCapabilities: Codable, Equatable, Sendable {
    public let provider: WorkflowProvider
    public let supported: Set<WorkflowProviderCapability>
    public init(provider: WorkflowProvider, supported: Set<WorkflowProviderCapability>) {
        self.provider = provider; self.supported = supported
    }
    public func require(role: WorkflowRole, requiring: Set<WorkflowProviderCapability> = []) throws {
        guard let capability = WorkflowProviderCapability(rawValue: role.rawValue),
              supported.contains(capability), requiring.isSubset(of: supported) else {
            throw WorkflowAdapterError.unsupportedCapability
        }
    }
}
