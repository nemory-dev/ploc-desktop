import Foundation
import PlocCore

/// Preregistered declarations, not proof of what a provider executed. Never exported verbatim.
public struct WorkflowStudyProviderCondition: Codable, Equatable, Sendable {
    public let role: WorkflowRole
    public let provider: WorkflowProvider
    public let requestedModel: String
    public let effort: String
    public let cliVersion: String
    public let executableDigest: String
    public init(role: WorkflowRole, provider: WorkflowProvider, requestedModel: String, effort: String,
                cliVersion: String, executableDigest: String) {
        self.role = role; self.provider = provider; self.requestedModel = requestedModel
        self.effort = effort; self.cliVersion = cliVersion; self.executableDigest = executableDigest
    }
}

public enum WorkflowStudyReviewCheckpoint: String, Codable, Sendable { case plan, candidate }
public enum WorkflowStudyCacheState: String, Codable, Sendable { case unobserved, cold, warm, mixed }

/// Separate phases are not covered by the implementation workflow's timeout.
public struct WorkflowStudyExecutionBounds: Codable, Equatable, Sendable {
    public let planningCallTimeoutSeconds: Int
    public let retrospectiveCallTimeoutSeconds: Int
    public init(planningCallTimeoutSeconds: Int, retrospectiveCallTimeoutSeconds: Int) {
        self.planningCallTimeoutSeconds = planningCallTimeoutSeconds
        self.retrospectiveCallTimeoutSeconds = retrospectiveCallTimeoutSeconds
    }
    func validate() throws {
        guard (1...3_600).contains(planningCallTimeoutSeconds), (1...3_600).contains(retrospectiveCallTimeoutSeconds)
        else { throw WorkflowError.invalidValue }
    }
}

public struct WorkflowStudyInstructionCondition: Codable, Equatable, Sendable {
    public let version: Int
    public let digest: String
    public init(version: Int, digest: String) { self.version = version; self.digest = digest }
    public static func retrospective() throws -> Self {
        .init(version: WorkflowRetrospectiveCall.instructionVersion,
            digest: WorkflowDigest.hash(try WorkflowDigest.encode(WorkflowRetrospectiveCall.contextInstructions)))
    }
    func validate() throws {
        guard version > 0, WorkflowDigest.isValid(digest) else { throw WorkflowError.invalidValue }
    }
}

/// The same declaration is required across conditions, with project-specific instruction identities.
/// Actual model/effort/CLI evidence must be reconciled separately before a comparison digest exists.
public struct WorkflowStudyConfiguration: Codable, Equatable, Sendable {
    public let providers: [WorkflowStudyProviderCondition]
    public let policy: WorkflowPolicy
    public let instructionVersion: Int
    public let instructionsDigest: String
    public let reviewCheckpoints: [WorkflowStudyReviewCheckpoint]
    public let cacheState: WorkflowStudyCacheState
    /// Optional to preserve historical declarations and hashes; absence never means a default was observed.
    public let executionBounds: WorkflowStudyExecutionBounds?
    public let retrospectiveInstructions: WorkflowStudyInstructionCondition?
    public init(providers: [WorkflowStudyProviderCondition], policy: WorkflowPolicy, instructionVersion: Int,
                instructionsDigest: String, reviewCheckpoints: [WorkflowStudyReviewCheckpoint], cacheState: WorkflowStudyCacheState,
                executionBounds: WorkflowStudyExecutionBounds? = nil, retrospectiveInstructions: WorkflowStudyInstructionCondition? = nil) {
        self.providers = providers; self.policy = policy; self.instructionVersion = instructionVersion
        self.instructionsDigest = instructionsDigest; self.reviewCheckpoints = reviewCheckpoints; self.cacheState = cacheState
        self.executionBounds = executionBounds; self.retrospectiveInstructions = retrospectiveInstructions
    }
    func validate() throws {
        try policy.validate()
        try executionBounds?.validate(); try retrospectiveInstructions?.validate()
        guard providers.count == 4, Set(providers.map(\.role)) == Set([.planning, .implementation, .review, .retrospective]),
              instructionVersion > 0, WorkflowDigest.isValid(instructionsDigest),
              reviewCheckpoints.count == 2, Set(reviewCheckpoints) == Set([.plan, .candidate])
        else { throw WorkflowError.invalidValue }
        for value in providers {
            guard value.provider == (value.role == .review ? .claude : .codex),
                  [value.requestedModel, value.effort, value.cliVersion].allSatisfy({
                      WorkflowStudyManifest.text($0) && $0.utf8.count <= 256
                  }), WorkflowDigest.isValid(value.executableDigest) else { throw WorkflowError.invalidValue }
        }
    }
    func validate(workflow: WorkflowRecord) throws {
        try validate()
        guard workflow.policy == policy else { throw WorkflowError.conflict }
        if let scope = workflow.planning?.scope {
            guard scope.instructionVersion == instructionVersion,
                  try WorkflowDigest.hash(WorkflowDigest.encode(scope.instructions)) == instructionsDigest
            else { throw WorkflowError.conflict }
        }
    }
    func hasSameControls(as other: Self) -> Bool {
        providers.sorted { $0.role.rawValue < $1.role.rawValue } == other.providers.sorted { $0.role.rawValue < $1.role.rawValue } &&
            policy == other.policy && Set(reviewCheckpoints) == Set(other.reviewCheckpoints) &&
            executionBounds == other.executionBounds && retrospectiveInstructions == other.retrospectiveInstructions
    }
}
