import Foundation
import PlocCore

public struct WorkflowManualDispatchBinding: Codable, Equatable, Sendable {
    public let studyID: UUID
    public let trialID: UUID
    public let manifestDigest: String
    public let workflowRevision: UInt64
    public let blockDeadline: Date
}

/// Local interchange only. No prompt, path, arbitrary provider JSON or outcome is imported.
public struct WorkflowManualUsageCall: Codable, Equatable, Sendable {
    public let callID: UUID
    public let commandID: UUID
    public let provider: WorkflowProvider
    public let role: WorkflowRole
    public let scope: WorkflowUsageScope
    public let counterEpoch: UUID
    public let storageID: UUID
    public let serviceEpoch: UUID
    public let runtime: WorkflowRuntimeReference?
    public let bindingDigest: String
    public let dispatchDigest: String
    public let recordDigest: String
    public let sessionID: String?
    public let turnID: String?
    public let reportedModel: String?
    public let effectiveModel: String?
    public let modelRequest: WorkflowModelRequest?
    public let cliVersion: String?
    public let scheduledAt: Date
    public let deadline: Date
    public let freshSession: Bool
    public let startConfirmed: Bool
    public let finalBoundary: Bool
    public let samples: [WorkflowUsageSample]
    public let reasons: [WorkflowUsageReason]

    init(_ record: WorkflowUsageRecord) throws {
        _ = try record.report()
        let attribution = record.attribution, dispatch = attribution.dispatch
        callID = dispatch.attempt.id; commandID = dispatch.attempt.commandID
        provider = dispatch.attempt.provider; role = dispatch.attempt.role; scope = record.scope
        counterEpoch = record.counterEpoch; storageID = attribution.storageID; serviceEpoch = attribution.serviceEpoch
        runtime = attribution.runtime; bindingDigest = attribution.bindingDigest
        dispatchDigest = try WorkflowDigest.hash(WorkflowDigest.encode(dispatch))
        recordDigest = try WorkflowDigest.hash(WorkflowDigest.encode(record))
        sessionID = record.sessionID; turnID = record.turnID; reportedModel = record.reportedModel
        effectiveModel = record.effectiveModel; modelRequest = record.modelRequest
        cliVersion = record.configurationEvidence?.cliVersionEvidence?.version
        scheduledAt = dispatch.reservation.scheduledAt; deadline = dispatch.reservation.deadline
        freshSession = record.freshSession; startConfirmed = record.startConfirmed; finalBoundary = record.finalBoundary
        samples = record.samples; reasons = record.reasons
    }
    func validate() throws {
        guard provider == (role == .review ? .claude : .codex),
              scope == (provider == .codex ? .codexSessionCumulative : .claudeFinal),
              [bindingDigest, dispatchDigest, recordDigest].allSatisfy(WorkflowDigest.isValid),
              [sessionID, turnID, reportedModel, effectiveModel, cliVersion, runtime?.sessionID].compactMap({ $0 }).allSatisfy(WorkflowUsageCollector.validID),
              scheduledAt.timeIntervalSince1970.isFinite, deadline.timeIntervalSince1970.isFinite, deadline > scheduledAt,
              samples.count <= 64, Set(reasons).count == reasons.count else { throw WorkflowError.invalidValue }
        try modelRequest?.validate(provider: provider)
        for (index, sample) in samples.enumerated() {
            guard sample.sequence == index + 1, sample.timestamp.timeIntervalSince1970.isFinite,
                  WorkflowDigest.isValid(sample.sourceDigest), sample.modelContextWindow.map({ $0 >= 0 }) ?? true,
                  !sample.malformed || reasons.contains(.malformedUsage) else { throw WorkflowError.invalidValue }
            try WorkflowUsageCollector.validateRaw(sample.total, scope: scope)
            try WorkflowUsageCollector.validateRaw(sample.last, scope: scope)
            if !sample.malformed {
                _ = try WorkflowUsageCollector.counts(sample.total, scope: scope)
                if scope == .codexSessionCumulative { _ = try WorkflowUsageCollector.counts(sample.last, scope: scope) }
            }
        }
    }
}

public struct WorkflowManualUsageEnvelope: Codable, Equatable, Sendable {
    public let version: Int
    public let studyID: UUID
    public let trialID: UUID
    public let workflowID: UUID
    public let projectID: UUID
    public let source: WorkflowEvidenceSource
    public let calls: [WorkflowManualUsageCall]

    public func encoded() throws -> Data {
        try validate()
        let bytes = try WorkflowDigest.encode(self)
        guard bytes.count <= 524_288 else { throw WorkflowError.invalidValue }; return bytes
    }
    /// Version 1 requires canonical bytes. This also rejects ignored/duplicate keys and unknown fields.
    public static func decode(_ bytes: Data) throws -> Self {
        guard !bytes.isEmpty, bytes.count <= 524_288 else { throw WorkflowError.invalidValue }
        let value = try JSONDecoder().decode(Self.self, from: bytes)
        guard try value.encoded() == bytes else { throw WorkflowError.invalidValue }; return value
    }
    func validate() throws {
        guard version == 1, [.synthetic, .manual].contains(source), !calls.isEmpty, calls.count <= 512,
              Set(calls.map(\.callID)).count == calls.count, Set(calls.map(\.commandID)).count == calls.count,
              calls.map(\.callID.uuidString) == calls.map(\.callID.uuidString).sorted()
        else { throw WorkflowError.invalidValue }
        for call in calls { try call.validate() }
    }
    static func make(study: WorkflowMeasurementStudy, assignment: WorkflowStudyAssignment,
                     summary: WorkflowUsageSummary) throws -> Self {
        guard study.isManual(assignment.workflowID), summary.workflowID == assignment.workflowID,
              summary.projectID == assignment.projectID, summary.source == .synthetic,
              summary.planningCalls.isEmpty,
              let block = study.manifest.blocks.first(where: { $0.id == assignment.blockID }),
              let startedAt = study.startedAt(blockID: block.id) else { throw WorkflowError.invalidReference }
        var records = try summary.attempts.map { attempt -> WorkflowUsageRecord in
            guard attempt.error == nil, let record = attempt.report?.record,
                  let manual = record.attribution.dispatch.manualMeasurement,
                  manual.studyID == study.id, manual.trialID == assignment.id,
                  manual.manifestDigest == (try study.manifest.digest) else { throw WorkflowError.invalidReference }
            return record
        }
        // Separate completion retrospectives retain their original P7 invocation and reader.
        // They belong to this trial through its unique workflow assignment, not a copied dispatch.
        for value in summary.retrospectiveCalls {
            let call = value.call
            guard value.error == nil, let record = value.report?.record,
                  call.workflowID == assignment.workflowID, call.projectID == assignment.projectID,
                  call.startedAt >= startedAt, call.deadline <= startedAt.addingTimeInterval(block.durationSeconds),
                  record.attribution.dispatch.attempt.id == call.id,
                  record.attribution.dispatch.attempt.role == .retrospective,
                  record.attribution.dispatch.planDigest == call.request.recordDigest
            else { throw WorkflowError.invalidReference }
            records.append(record)
        }
        _ = try WorkflowMeasurementProjection.observation(summary: summary, trialID: assignment.id)
        let value = try Self(version: 1, studyID: study.id, trialID: assignment.id,
            workflowID: assignment.workflowID, projectID: assignment.projectID, source: .synthetic,
            calls: records.map(WorkflowManualUsageCall.init).sorted { $0.callID.uuidString < $1.callID.uuidString })
        _ = try value.encoded(); return value
    }
    func matchesPopulation(_ original: Self) -> Bool {
        studyID == original.studyID && trialID == original.trialID && workflowID == original.workflowID && projectID == original.projectID &&
            calls.map(\.callID) == original.calls.map(\.callID) && zip(calls, original.calls).allSatisfy {
                $0.commandID == $1.commandID && $0.provider == $1.provider && $0.role == $1.role &&
                    $0.dispatchDigest == $1.dispatchDigest && $0.bindingDigest == $1.bindingDigest &&
                    $0.storageID == $1.storageID && $0.serviceEpoch == $1.serviceEpoch && $0.runtime == $1.runtime &&
                    $0.scope == $1.scope && $0.counterEpoch == $1.counterEpoch && $0.sessionID == $1.sessionID && $0.turnID == $1.turnID
            }
    }
}

public struct WorkflowManualUsageImport: Codable, Equatable, Sendable {
    public let envelope: WorkflowManualUsageEnvelope
    /// Exact original source/collector snapshot at import, separate from imported numbers.
    public let sourceDigest: String
    public let originalDigest: String
    public var matchesOriginalCollector: Bool { envelope.source == .synthetic }
}

extension WorkflowMeasurementStudy {
    func isManual(_ workflowID: UUID) -> Bool {
        guard let assignment = manifest.assignments.first(where: { $0.workflowID == workflowID }) else { return false }
        return manifest.blocks.first(where: { $0.id == assignment.blockID })?.condition == .manual
    }
    public func manualUsageImports(trialID: UUID) -> [WorkflowManualUsageImport] {
        entries.compactMap { if case .manualUsage(let value) = $0.action, value.envelope.trialID == trialID { return value }; return nil }
    }
    func manualUsageIsCurrent(assignment: WorkflowStudyAssignment, source: WorkflowStudySource,
                             summary: WorkflowUsageSummary) throws -> Bool {
        guard isManual(assignment.workflowID) else { return true }
        guard let imported = manualUsageImports(trialID: assignment.id).last, imported.matchesOriginalCollector,
              imported.sourceDigest == (try WorkflowDigest.hash(WorkflowDigest.encode(source))) else { return false }
        let current = try WorkflowManualUsageEnvelope.make(study: self, assignment: assignment, summary: summary)
        let digest = try WorkflowDigest.hash(current.encoded())
        return imported.envelope == current && imported.originalDigest == digest
    }
}

/// Read-only collection and explicit import of original local provider records. Never launches a call.
public struct WorkflowManualMeasurement: Sendable {
    let store: WorkflowStore
    let measurement: WorkflowUsageMeasurement
    public init(store: WorkflowStore, reader: any WorkflowUsageReader, retrospectiveReader: (any WorkflowRetrospectiveUsageReader)? = nil) {
        self.store = store; measurement = .init(store: store, reader: reader, retrospectiveReader: retrospectiveReader)
    }
    public func envelope(studyID: UUID, trialID: UUID) async throws -> WorkflowManualUsageEnvelope {
        try await snapshot(studyID: studyID, trialID: trialID).envelope
    }
    public func importUsage(_ bytes: Data, studyID: UUID, trialID: UUID, requestID: UUID,
                            expectedRevision: Int) async throws -> WorkflowMeasurementStudy {
        try Task.checkCancellation()
        let envelope = try WorkflowManualUsageEnvelope.decode(bytes)
        guard envelope.studyID == studyID, envelope.trialID == trialID else { throw WorkflowError.invalidReference }
        let current = try await snapshot(studyID: studyID, trialID: trialID)
        guard envelope.matchesPopulation(current.envelope), envelope.source == .manual || envelope == current.envelope
        else { throw WorkflowError.invalidReference }
        let value = WorkflowManualUsageImport(envelope: envelope,
            sourceDigest: try WorkflowDigest.hash(WorkflowDigest.encode(current.source)),
            originalDigest: try WorkflowDigest.hash(current.envelope.encoded()))
        try Task.checkCancellation()
        return try store.recordMeasurementStudyAction(studyID: studyID, requestID: requestID, expectedRevision: expectedRevision,
            action: .manualUsage(value), source: current.source.workflow)
    }
    private func snapshot(studyID: UUID, trialID: UUID) async throws
        -> (envelope: WorkflowManualUsageEnvelope, source: WorkflowStudySource) {
        try Task.checkCancellation()
        let service = WorkflowStudyMeasurement(store: store), study = try service.load(studyID)
        let assignment = try service.assignment(trialID, in: study)
        guard study.isManual(assignment.workflowID), study.startedAt(blockID: assignment.blockID) != nil else { throw WorkflowError.invalidTransition }
        let source = try store.measurementStudySource(assignment.workflowID)
        let summary = try await measurement.summary(workflowID: assignment.workflowID)
        try Task.checkCancellation()
        let envelope = try WorkflowManualUsageEnvelope.make(study: study, assignment: assignment, summary: summary)
        guard study == (try service.load(studyID)), source == (try store.measurementStudySource(assignment.workflowID))
        else { throw WorkflowError.conflict }
        return (envelope, source)
    }
}
