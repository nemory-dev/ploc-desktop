import Foundation
import PlocCore

/// A UI request, not a second journal. Existing study entries remain the durable authority.
public struct WorkflowStudyCommand: Equatable, Sendable {
    public enum Action: Equatable, Sendable {
        case register(WorkflowStudyManifest)
        case start(blockID: UUID)
        case importUsage(trialID: UUID, bytes: Data)
        case assess(trialID: UUID, target: WorkflowCandidateValidationTarget, criteria: [Bool], acceptsResult: Bool)
        case evaluate(trialID: UUID, resultIDs: [UUID])
        case settle(trialID: UUID, externalCalls: WorkflowStudyExternalCalls)
    }
    public let id: UUID
    public let studyID: UUID
    public let expectedRevision: Int
    public let action: Action
    public init(id: UUID = UUID(), studyID: UUID, expectedRevision: Int, action: Action) {
        self.id = id; self.studyID = studyID; self.expectedRevision = expectedRevision; self.action = action
    }
    /// Checks request identity AND content. A matching revision alone is never a receipt.
    public func isRecorded(in study: WorkflowMeasurementStudy) throws -> Bool {
        guard study.id == studyID else { throw WorkflowError.invalidReference }
        if case .register(let manifest) = action {
            guard manifest.id == studyID, expectedRevision == 0, study.manifest == manifest else { throw WorkflowError.conflict }
            return true
        }
        guard let entry = study.entries.first(where: { $0.requestID == id }) else { return false }
        guard entry.expectedRevision == expectedRevision else { throw WorkflowError.conflict }
        let matches: Bool
        switch (action, entry.action) {
        case (.start(let id), .start(let saved)): matches = id == saved
        case (.importUsage(let trial, let bytes), .manualUsage(let saved)):
            let encoded = try saved.envelope.encoded()
            matches = trial == saved.envelope.trialID && encoded == bytes
        case (.assess(let trial, let target, let criteria, let accepts), .assess(let saved)):
            matches = trial == saved.trialID && target == saved.target && criteria == saved.criteria && accepts == saved.acceptsResult
        case (.evaluate(let trial, let ids), .evaluate(let saved)):
            matches = trial == saved.trialID && ids.count == saved.validations.count && Set(ids) == Set(saved.validations.map(\.result.id))
        case (.settle(let trial, let calls), .settle(let saved)):
            matches = trial == saved.trialID && calls == saved.externalCalls
        default: matches = false
        }
        guard matches else { throw WorkflowError.conflict }; return true
    }
}

public struct WorkflowStudyRecordedAssessment: Sendable {
    public let target: WorkflowCandidateValidationTarget
    public let criteria: [Bool]
    public let acceptsResult: Bool
}

public struct WorkflowStudyCandidate: Sendable {
    public let target: WorkflowCandidateValidationTarget
    public let validations: [WorkflowCandidateValidationResult]
    public init(target: WorkflowCandidateValidationTarget, validations: [WorkflowCandidateValidationResult]) {
        self.target = target; self.validations = validations
    }
}

extension WorkflowMeasurementStudy {
    public var startedBlocks: [UUID: Date] {
        Dictionary(uniqueKeysWithValues: entries.compactMap { entry in
            if case .start(let id) = entry.action { return (id, entry.recordedAt) }; return nil
        })
    }
    public func recordedAssessment(for trialID: UUID) -> WorkflowStudyRecordedAssessment? {
        guard let entry = assessment(trialID: trialID), case .assess(let saved) = entry.action else { return nil }
        return .init(target: saved.target, criteria: saved.criteria, acceptsResult: saved.acceptsResult)
    }
    public func recordedEvaluationIDs(for trialID: UUID) -> [UUID]? { evaluation(trialID: trialID)?.validations.map(\.result.id) }
    public func recordedManualUsage(for trialID: UUID) -> WorkflowManualUsageImport? {
        entries.reversed().compactMap { entry in
            if case .manualUsage(let saved) = entry.action, saved.envelope.trialID == trialID { return saved }; return nil
        }.first
    }
}

extension WorkflowManualUsageEnvelope {
    /// The original attribution stays intact; manually entered numbers are never collector attestation.
    public func forManualEntry() throws -> Self {
        try validate()
        return .init(version: version, studyID: studyID, trialID: trialID, workflowID: workflowID,
            projectID: projectID, source: .manual, calls: calls)
    }
}

extension WorkflowWorkspace {
    public func performMeasurementCommand(_ command: WorkflowStudyCommand) async throws -> WorkflowMeasurementStudy {
        try Task.checkCancellation()
        // Read-back never submits the action again after an uncertain response.
        if let saved = try measurementStudies().first(where: { $0.id == command.studyID }), try command.isRecorded(in: saved) { return saved }
        switch command.action {
        case .register(let manifest):
            guard manifest.id == command.studyID, command.expectedRevision == 0 else { throw WorkflowError.invalidReference }
            return try registerMeasurementStudy(manifest)
        case .start(let block):
            return try startMeasurementBlock(studyID: command.studyID, blockID: block, requestID: command.id, expectedRevision: command.expectedRevision)
        case .importUsage(let trial, let bytes):
            return try await importManualMeasurementUsage(bytes, studyID: command.studyID, trialID: trial, requestID: command.id, expectedRevision: command.expectedRevision)
        case .assess(let trial, let target, let criteria, let accepts):
            return try await assessMeasurementTrial(studyID: command.studyID, trialID: trial, requestID: command.id, expectedRevision: command.expectedRevision,
                target: target, criteria: criteria, acceptsResult: accepts)
        case .evaluate(let trial, let ids):
            return try await evaluateMeasurementTrial(studyID: command.studyID, trialID: trial, requestID: command.id, expectedRevision: command.expectedRevision, resultIDs: ids)
        case .settle(let trial, let calls):
            return try await settleMeasurementTrial(studyID: command.studyID, trialID: trial, requestID: command.id, expectedRevision: command.expectedRevision, externalCalls: calls)
        }
    }
}
