import CryptoKit
import Foundation

public enum WorkflowDigest {
    public static func hash(_ data: Data) -> String { SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() }
    public static func encode<T: Encodable>(_ value: T) throws -> Data {
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(value)
    }
    public static func isValid(_ value: String) -> Bool {
        value.utf8.count == 64 && value.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
    }
}

public enum WorkflowRole: String, Codable, Sendable { case planning, implementation, review, retrospective }
public enum WorkflowProvider: String, Codable, Sendable { case codex, claude }
public enum WorkflowState: String, Codable, Sendable {
    case draft, planning, awaitingPlanApproval, running, paused, needsAttention, integrating, awaitingMergeApproval
    case validating, completed, failed, cancelled, unknown, archived
    public func permits(_ next: Self) -> Bool {
        switch self {
        case .draft: return [.planning, .cancelled].contains(next)
        case .planning: return [.awaitingPlanApproval, .needsAttention, .failed, .cancelled, .unknown].contains(next)
        case .awaitingPlanApproval: return [.planning, .running, .cancelled].contains(next)
        case .running: return [.paused, .needsAttention, .integrating, .failed, .cancelled, .unknown].contains(next)
        case .paused, .needsAttention: return [.running, .failed, .cancelled, .unknown].contains(next)
        case .integrating: return [.awaitingMergeApproval, .needsAttention, .failed, .unknown].contains(next)
        case .awaitingMergeApproval: return [.integrating, .validating, .cancelled, .unknown].contains(next)
        case .validating: return [.completed, .failed, .unknown].contains(next)
        case .unknown: return [.needsAttention, .failed, .cancelled].contains(next)
        case .completed, .failed, .cancelled: return next == .archived
        case .archived: return false
        }
    }
}

public struct WorkflowProject: Codable, Equatable, Sendable {
    public let id: UUID
    public let repositoryIdentity: String
    public let targetRef: String
    public let configurationVersion: Int
    public let isSynthetic: Bool
    public init(id: UUID = UUID(), repositoryIdentity: String, targetRef: String,
                configurationVersion: Int = 1, isSynthetic: Bool = false) {
        self.id = id; self.repositoryIdentity = repositoryIdentity; self.targetRef = targetRef
        self.configurationVersion = configurationVersion; self.isSynthetic = isSynthetic
    }
    public func validate() throws {
        guard !repositoryIdentity.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !repositoryIdentity.contains("\0"), targetRef.hasPrefix("refs/heads/"),
              targetRef.count > 11, !targetRef.contains("\0"), configurationVersion > 0 else { throw WorkflowError.invalidValue }
    }
}

public struct WorkflowStep: Codable, Equatable, Sendable {
    public let id: UUID
    public let role: WorkflowRole
    public let dependencies: [UUID]
    public let allowedPaths: [String]
    public let validationIDs: [String]
    public init(id: UUID = UUID(), role: WorkflowRole, dependencies: [UUID] = [], allowedPaths: [String], validationIDs: [String]) {
        self.id = id; self.role = role; self.dependencies = dependencies; self.allowedPaths = allowedPaths; self.validationIDs = validationIDs
    }
    public func validate() throws {
        guard !allowedPaths.isEmpty, !validationIDs.isEmpty,
              Set(validationIDs).count == validationIDs.count, validationIDs.allSatisfy({ !$0.isEmpty && !$0.contains("\0") }),
              allowedPaths.allSatisfy({ !$0.isEmpty && !$0.hasPrefix("/") && !$0.contains("\0") && !$0.split(separator: "/").contains("..") })
        else { throw WorkflowError.invalidValue }
        guard !dependencies.contains(id), Set(dependencies).count == dependencies.count else { throw WorkflowError.invalidReference }
    }
}

public struct WorkflowPlanVersion: Codable, Equatable, Sendable {
    public let id: UUID
    public let workflowID: UUID
    public let version: Int
    public let steps: [WorkflowStep]
    public let digest: String
    private struct Content: Codable { let id: UUID; let workflowID: UUID; let version: Int; let steps: [WorkflowStep] }
    public init(id: UUID = UUID(), workflowID: UUID, version: Int, steps: [WorkflowStep]) throws {
        self.id = id; self.workflowID = workflowID; self.version = version; self.steps = steps
        digest = try WorkflowDigest.hash(WorkflowDigest.encode(Content(id: id, workflowID: workflowID, version: version, steps: steps)))
    }
    public func validate() throws {
        guard version > 0, !steps.isEmpty, steps.count <= 256 else { throw WorkflowError.invalidValue }
        guard digest == (try WorkflowDigest.hash(WorkflowDigest.encode(Content(id: id, workflowID: workflowID, version: version, steps: steps))))
        else { throw WorkflowError.invalidDigest }
        let ids = Set(steps.map(\.id))
        guard ids.count == steps.count else { throw WorkflowError.invalidReference }
        for step in steps {
            try step.validate()
            guard Set(step.dependencies).isSubset(of: ids) else { throw WorkflowError.invalidReference }
        }
        _ = try WorkflowGraph.order(steps)
    }
}

public struct WorkflowRuntimeReference: Codable, Equatable, Sendable {
    public let workspaceID: UUID
    public let runID: UUID
    public let generation: UUID
    public let sessionID: String?
    public init(workspaceID: UUID, runID: UUID, generation: UUID, sessionID: String? = nil) {
        self.workspaceID = workspaceID; self.runID = runID; self.generation = generation; self.sessionID = sessionID
    }
}

public struct WorkflowAttempt: Codable, Equatable, Sendable {
    public let id: UUID
    public let stepID: UUID
    public let planID: UUID
    public let commandID: UUID
    public let provider: WorkflowProvider
    public let role: WorkflowRole
    public var runtime: WorkflowRuntimeReference?
    public var outcome: WorkflowAttemptOutcome = .unknown
    public init(id: UUID = UUID(), stepID: UUID, planID: UUID, commandID: UUID = UUID(), provider: WorkflowProvider, role: WorkflowRole) {
        self.id = id; self.stepID = stepID; self.planID = planID; self.commandID = commandID; self.provider = provider; self.role = role
    }
}
public enum WorkflowAttemptOutcome: String, Codable, Sendable { case unknown, running, succeeded, failed, cancelled, stale }

public struct WorkflowRecord: Codable, Equatable, Sendable {
    public let id: UUID
    public let projectID: UUID
    public let goal: String
    public let policy: WorkflowPolicy
    public private(set) var revision: UInt64 = 0
    public private(set) var state: WorkflowState = .draft
    public var acceptedPlanID: UUID?
    public var plans: [WorkflowPlanVersion] = []
    public var attempts: [WorkflowAttempt] = []
    // Optional so the schema-1 P1 payload remains readable without migration.
    public var execution: WorkflowExecutionState?
    // Optional schema-1 payload extension; existing workflows retain their original meaning.
    public var planning: WorkflowPlanningState?
    public let failureOrigin: WorkflowFailureOrigin?
    public let restartOrigin: WorkflowRestartOrigin?
    public init(id: UUID = UUID(), projectID: UUID, goal: String, policy: WorkflowPolicy = .init(), failureOrigin: WorkflowFailureOrigin? = nil,
                restartOrigin: WorkflowRestartOrigin? = nil) {
        self.id = id; self.projectID = projectID; self.goal = goal; self.policy = policy
        self.failureOrigin = failureOrigin
        self.restartOrigin = restartOrigin
    }
    public func validate(project: WorkflowProject) throws {
        try project.validate(); try policy.validate()
        guard !goal.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, goal.utf8.count <= 65_536,
              !goal.contains("\0"), revision < UInt64(Int64.max) else { throw WorkflowError.invalidValue }
        guard project.id == projectID, Set(plans.map(\.id)).count == plans.count,
              Set(plans.map(\.version)).count == plans.count, Set(attempts.map(\.id)).count == attempts.count,
              Set(attempts.map(\.commandID)).count == attempts.count else { throw WorkflowError.invalidReference }
        for plan in plans {
            guard plan.workflowID == id else { throw WorkflowError.invalidReference }
            try plan.validate()
        }
        if let acceptedPlanID, !plans.contains(where: { $0.id == acceptedPlanID }) { throw WorkflowError.invalidReference }
        for attempt in attempts {
            guard let plan = plans.first(where: { $0.id == attempt.planID }),
                  let step = plan.steps.first(where: { $0.id == attempt.stepID }), step.role == attempt.role
            else { throw WorkflowError.invalidReference }
        }
        try execution?.validate(in: self)
        try planning?.validate(in: self)
        if let failureOrigin {
            try failureOrigin.validate()
            guard failureOrigin.sourceWorkflowID != id, planning?.scope.baseOID == failureOrigin.candidateOID
            else { throw WorkflowError.invalidReference }
        }
        if let restartOrigin {
            try restartOrigin.validate()
            guard failureOrigin == nil, restartOrigin.sourceWorkflowID != id, let scope = planning?.scope,
                  try WorkflowDigest.hash(WorkflowDigest.encode(scope)) == restartOrigin.scopeDigest
            else { throw WorkflowError.invalidReference }
        }
    }
    public mutating func transition(to next: WorkflowState, expectedRevision: UInt64) throws {
        guard expectedRevision == revision else { throw WorkflowError.conflict }
        guard revision < UInt64(Int64.max) - 1, state.permits(next) else { throw WorkflowError.invalidTransition }
        state = next; revision += 1
    }
    public mutating func advanceRevision(expectedRevision: UInt64) throws {
        guard revision == expectedRevision else { throw WorkflowError.conflict }
        guard revision < UInt64(Int64.max) - 1 else { throw WorkflowError.invalidValue }
        revision += 1
    }
}

public enum WorkflowRecoveryDecision: String, Codable, Sendable {
    case notSubmitted, acceptedNotDispatched, acceptedRunning, terminationObserved, undecidable
}
/// These observations must be bound to the exact command/journal/run by the runtime adapter.
/// Missing observations default to unknown; restored state strings are not dispatch history.
public struct WorkflowRecoveryEvidence: Codable, Equatable, Sendable {
    public enum Dispatch: String, Codable, Sendable { case unknown, notReached, reached }
    public enum Child: String, Codable, Sendable { case unknown, alive, exited, neverCreated }
    public var journalIdentityMatches = false
    public var historyComplete = false
    public var receiptMatches = false
    public var submissionNeverStarted = false
    // The workflow may have called its driver before the runtime submission boundary.
    // Optional keeps prior schema-1 evidence readable without changing its meaning.
    public var runtimeSubmissionNeverStarted: Bool?
    public var noSubmissionInFlight = false
    public var dispatch: Dispatch = .unknown
    public var child: Child = .unknown
    public var terminalResultMatches = false
    public init() {}
    public var decision: WorkflowRecoveryDecision {
        guard journalIdentityMatches else { return .undecidable }
        if receiptMatches {
            if child == .exited && terminalResultMatches { return .terminationObserved }
            if historyComplete && dispatch == .notReached { return .acceptedNotDispatched }
            if dispatch == .reached && child == .alive { return .acceptedRunning }
        } else if historyComplete && (submissionNeverStarted || runtimeSubmissionNeverStarted == true) &&
                    noSubmissionInFlight && (child == .neverCreated || child == .exited) {
            return .notSubmitted
        }
        return .undecidable
    }
    public var holdsProviderSlot: Bool {
        switch decision {
        case .notSubmitted, .terminationObserved: return false
        case .acceptedNotDispatched: return child != .exited && child != .neverCreated
        case .acceptedRunning, .undecidable: return true
        }
    }
}

public enum WorkflowRequestKind: String, Codable, Sendable { case planApproval, mergeApproval, providerApproval, question, recovery }
public enum WorkflowRequestState: String, Codable, Sendable { case pending, sending, resolved, expired, unknown }
public struct WorkflowRequest: Codable, Equatable, Sendable {
    public let id: UUID
    public let workflowID: UUID
    public let kind: WorkflowRequestKind
    public let targetDigest: String
    public let revision: UInt64
    public let deadline: Date?
    public let runtime: WorkflowRuntimeReference?
    public let approvalID: UUID?
    /// Runtime journal watermark for provider projections; nil for legacy/business requests.
    public let runtimeRevision: UInt64?
    public let state: WorkflowRequestState
    public init(id: UUID = UUID(), workflowID: UUID, kind: WorkflowRequestKind, targetDigest: String,
                revision: UInt64 = 0, deadline: Date? = nil, runtime: WorkflowRuntimeReference? = nil,
                approvalID: UUID? = nil, state: WorkflowRequestState = .pending, runtimeRevision: UInt64? = nil) {
        self.id = id; self.workflowID = workflowID; self.kind = kind; self.targetDigest = targetDigest; self.revision = revision
        self.deadline = deadline; self.runtime = runtime; self.approvalID = approvalID; self.state = state; self.runtimeRevision = runtimeRevision
    }
    public func validate() throws {
        guard WorkflowDigest.isValid(targetDigest), revision < UInt64(Int64.max),
              deadline?.timeIntervalSince1970.isFinite != false else { throw WorkflowError.invalidValue }
        if kind == .providerApproval, runtime == nil || approvalID == nil { throw WorkflowError.invalidReference }
        if let runtimeRevision {
            guard runtimeRevision < UInt64(Int64.max), [.providerApproval, .question].contains(kind),
                  runtime != nil, approvalID != nil else { throw WorkflowError.invalidReference }
        }
    }
    public func restoringUncertainDelivery() throws -> Self {
        try validate()
        guard state == .sending else { return self }
        guard revision < UInt64(Int64.max) - 1 else { throw WorkflowError.invalidValue }
        return .init(id: id, workflowID: workflowID, kind: kind, targetDigest: targetDigest, revision: revision + 1,
                     deadline: deadline, runtime: runtime, approvalID: approvalID, state: .unknown, runtimeRevision: runtimeRevision)
    }
}

public enum WorkflowEvidenceSource: String, Codable, Sendable { case synthetic, runtime, manual }
public struct WorkflowValidationEvidence: Codable, Equatable, Sendable {
    public let attemptID: UUID
    public let targetDigest: String
    public let validationID: String
    public let source: WorkflowEvidenceSource
    public let exitCode: Int32?
    public let timedOut: Bool
    public init(attemptID: UUID, targetDigest: String, validationID: String, source: WorkflowEvidenceSource, exitCode: Int32?, timedOut: Bool) {
        self.attemptID = attemptID; self.targetDigest = targetDigest; self.validationID = validationID
        self.source = source; self.exitCode = exitCode; self.timedOut = timedOut
    }
    public var passed: Bool { exitCode == 0 && !timedOut && WorkflowDigest.isValid(targetDigest) && !validationID.isEmpty }
}

public struct WorkflowCommandIntent: Codable, Equatable, Sendable {
    public let id: UUID
    public let workflowID: UUID
    public let payload: Data
    public var revision: UInt64 = 0
    public var submissionStarted = false
    public var evidence: WorkflowRecoveryEvidence?
    public init(id: UUID = UUID(), workflowID: UUID, payload: Data) { self.id = id; self.workflowID = workflowID; self.payload = payload }
    public var payloadHash: String { WorkflowDigest.hash(Data(workflowID.uuidString.utf8) + payload) }
    public var recovery: WorkflowRecoveryDecision { evidence?.decision ?? .undecidable }
    public var holdsProviderSlot: Bool { evidence?.holdsProviderSlot ?? true }
}
