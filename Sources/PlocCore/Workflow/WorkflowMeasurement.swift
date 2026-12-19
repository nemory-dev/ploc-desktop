import Foundation

public enum WorkflowCoverage: String, Codable, Sendable { case complete, partial, unknown }
public enum WorkflowTrialOutcome: String, Codable, Sendable { case accepted, failed, cancelled, deadlineExceeded, unknown }
public enum WorkflowStudyCondition: String, Codable, Sendable { case manual, workflow }

public struct WorkflowStudy: Codable, Equatable, Sendable {
    public let id: UUID
    public let protocolDigest: String
    public let metricVersion: Int
    public init(id: UUID = UUID(), protocolDigest: String, metricVersion: Int = 1) {
        self.id = id; self.protocolDigest = protocolDigest; self.metricVersion = metricVersion
    }
}

/// One provider/condition scope. Provider totals are never silently combined.
public struct WorkflowTrial: Codable, Equatable, Sendable {
    public let id: UUID
    public let studyID: UUID
    public let workflowID: UUID
    public let condition: WorkflowStudyCondition
    public let provider: WorkflowProvider
    public let outcome: WorkflowTrialOutcome
    public let humanMinutes: Double?
    public let inputTokens: Int64?
    public let coverage: WorkflowCoverage
    public let source: WorkflowEvidenceSource
    public init(id: UUID = UUID(), studyID: UUID, workflowID: UUID, condition: WorkflowStudyCondition = .workflow,
                provider: WorkflowProvider = .codex, outcome: WorkflowTrialOutcome = .unknown,
                humanMinutes: Double? = nil, inputTokens: Int64? = nil, coverage: WorkflowCoverage = .unknown,
                source: WorkflowEvidenceSource = .manual) {
        self.id = id; self.studyID = studyID; self.workflowID = workflowID; self.condition = condition; self.provider = provider
        self.outcome = outcome; self.humanMinutes = humanMinutes; self.inputTokens = inputTokens; self.coverage = coverage; self.source = source
    }
    public func validate() throws {
        if let humanMinutes, !humanMinutes.isFinite || humanMinutes < 0 { throw WorkflowError.invalidValue }
        if let inputTokens, inputTokens < 0 { throw WorkflowError.invalidValue }
        if coverage == .complete && inputTokens == nil { throw WorkflowError.invalidValue }
    }
}

public struct WorkflowMetricSummary: Equatable, Sendable {
    public let assigned: Int
    public let accepted: Int
    public let unknown: Int
    public let humanMinutesPerAccepted: Double?
    public let observedInputTokens: Int64?
    public let inputTokensPerAccepted: Double?
    public let coverage: Double
    public var completionRate: Double? { assigned == 0 ? nil : Double(accepted) / Double(assigned) }
}

public enum WorkflowMeasurement {
    /// Pure trial-level baseline; block interval allocation and provider usage normalization belong to later stages.
    public static func aggregate(_ trials: [WorkflowTrial]) throws -> WorkflowMetricSummary {
        guard Set(trials.map(\.id)).count == trials.count else { throw WorkflowError.invalidValue }
        if let first = trials.first {
            guard trials.allSatisfy({ $0.studyID == first.studyID && $0.condition == first.condition && $0.provider == first.provider })
            else { throw WorkflowError.invalidReference }
        }
        var minutes = 0.0, tokens: Int64 = 0, observed = 0, complete = 0
        for trial in trials {
            try trial.validate()
            minutes += trial.humanMinutes ?? 0
            if let input = trial.inputTokens {
                let (sum, overflow) = tokens.addingReportingOverflow(input)
                guard !overflow else { throw WorkflowError.invalidValue }
                tokens = sum; observed += 1
            }
            // A manually entered number is an observation, never provider scope attestation.
            if trial.coverage == .complete && trial.source != .manual { complete += 1 }
        }
        guard minutes.isFinite else { throw WorkflowError.invalidValue }
        let accepted = trials.filter { $0.outcome == .accepted }.count
        return .init(assigned: trials.count, accepted: accepted, unknown: trials.filter { $0.outcome == .unknown }.count,
            humanMinutesPerAccepted: accepted > 0 && trials.allSatisfy({ $0.humanMinutes != nil }) ? minutes / Double(accepted) : nil,
            observedInputTokens: observed == 0 ? nil : tokens,
            inputTokensPerAccepted: accepted > 0 && complete == trials.count ? Double(tokens) / Double(accepted) : nil,
            coverage: trials.isEmpty ? 0 : Double(complete) / Double(trials.count))
    }
}

public struct WorkflowClockSample: Codable, Equatable, Sendable {
    public let utc: Date
    public let epoch: UUID
    public let monotonicSeconds: Double
    public init(utc: Date, epoch: UUID, monotonicSeconds: Double) { self.utc = utc; self.epoch = epoch; self.monotonicSeconds = monotonicSeconds }
    public func duration(to end: Self) -> Double? {
        guard epoch == end.epoch, monotonicSeconds.isFinite, end.monotonicSeconds.isFinite,
              monotonicSeconds >= 0, end.monotonicSeconds >= monotonicSeconds else { return nil }
        return end.monotonicSeconds - monotonicSeconds
    }
}

public enum WorkflowEventKind: String, Codable, Sendable {
    case workflowCreated = "workflow.created", workflowTransitioned = "workflow.transitioned"
    case commandAccepted = "command.accepted", commandUnknown = "command.unknown", commandRecoveryObserved = "command.recoveryObserved"
    case requestCreated = "request.created", requestResolved = "request.resolved", requestExpired = "request.expired", requestUnknown = "request.unknown"
    case evaluationRecorded = "evaluation.recorded"
    case studyRecorded = "study.recorded"
    case humanMeasurementRecorded = "humanMeasurement.recorded"
    case workflowArchived = "workflow.archived"
    case retrospectiveCaptured = "retrospective.captured"
    case improvementRecorded = "improvement.recorded"
    case retrospectiveCallStarted = "retrospectiveCall.started", retrospectiveCallResolved = "retrospectiveCall.resolved"
}
public struct WorkflowEvent: Codable, Equatable, Sendable {
    public let id: UUID
    public let schemaVersion: Int
    public let metricVersion: Int
    public let workflowID: UUID
    public let studyID: UUID?
    public let trialID: UUID?
    public let stepID: UUID?
    public let attemptID: UUID?
    public let commandID: UUID?
    public let sequence: UInt64
    public let timestamp: WorkflowClockSample
    public let source: WorkflowEvidenceSource
    public let sourceEventID: String
    public let coverage: WorkflowCoverage
    public let kind: WorkflowEventKind
    public init(id: UUID = UUID(), workflowID: UUID, studyID: UUID? = nil, trialID: UUID? = nil,
                stepID: UUID? = nil, attemptID: UUID? = nil, commandID: UUID? = nil, sequence: UInt64,
                timestamp: WorkflowClockSample, source: WorkflowEvidenceSource, sourceEventID: String,
                coverage: WorkflowCoverage = .unknown, kind: WorkflowEventKind) {
        self.id = id; schemaVersion = 1; metricVersion = 1; self.workflowID = workflowID; self.studyID = studyID; self.trialID = trialID
        self.stepID = stepID; self.attemptID = attemptID; self.commandID = commandID; self.sequence = sequence; self.timestamp = timestamp
        self.source = source; self.sourceEventID = sourceEventID; self.coverage = coverage; self.kind = kind
    }
}
