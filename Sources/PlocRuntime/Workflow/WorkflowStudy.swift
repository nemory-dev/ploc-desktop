import Foundation
import PlocCore

/// Local, immutable protocol. Free text and original identities never enter the public dataset.
public struct WorkflowStudyManifest: Codable, Equatable, Sendable {
    public let id: UUID
    public let protocolVersion: Int
    public let protocolText: String
    public let assignmentSeed: UInt64
    public let appVersion: String
    public let blocks: [WorkflowStudyBlock]
    public let assignments: [WorkflowStudyAssignment]
    public init(id: UUID = UUID(), protocolVersion: Int, protocolText: String, assignmentSeed: UInt64,
                appVersion: String, blocks: [WorkflowStudyBlock], assignments: [WorkflowStudyAssignment]) {
        self.id = id; self.protocolVersion = protocolVersion; self.protocolText = protocolText
        self.assignmentSeed = assignmentSeed; self.appVersion = appVersion; self.blocks = blocks; self.assignments = assignments
    }
    public var digest: String { get throws { try WorkflowDigest.hash(WorkflowDigest.encode(self)) } }
    func validate() throws {
        guard protocolVersion > 0, Self.text(protocolText), Self.text(appVersion),
              !blocks.isEmpty, blocks.count <= 256, !assignments.isEmpty, assignments.count <= 512,
              Set(blocks.map(\.id)).count == blocks.count, Set(assignments.map(\.id)).count == assignments.count,
              Set(assignments.map(\.workflowID)).count == assignments.count,
              try WorkflowDigest.encode(self).count <= 524_288 else { throw WorkflowError.invalidValue }
        for block in blocks {
            guard block.durationSeconds.isFinite, block.durationSeconds > 0, block.durationSeconds <= 604_800,
                  assignments.contains(where: { $0.blockID == block.id }) else { throw WorkflowError.invalidValue }
        }
        // Corresponding conditions share one time budget and population; order is explicit in blocks.
        for pair in Dictionary(grouping: blocks, by: \.pairID).values {
            guard pair.count == 2, Set(pair.map(\.condition)) == Set([.manual, .workflow]),
                  pair[0].durationSeconds == pair[1].durationSeconds,
                  assignments.filter({ $0.blockID == pair[0].id }).count == assignments.filter({ $0.blockID == pair[1].id }).count
            else { throw WorkflowError.invalidValue }
        }
        for assignment in assignments {
            try assignment.configuration?.validate()
            guard blocks.contains(where: { $0.id == assignment.blockID }),
                  Self.oid(assignment.baseOID), assignment.rubricVersion > 0,
                  !assignment.requirements.isEmpty, assignment.requirements.count <= 128,
                  assignment.requirements.allSatisfy(Self.text), !assignment.checks.isEmpty,
                  assignment.checks.count <= 64, Set(assignment.checks.map(\.validationID)).count == assignment.checks.count
            else { throw WorkflowError.invalidValue }
            for check in assignment.checks {
                guard Self.text(check.validationID), WorkflowDigest.isValid(check.commandDigest), check.fixedFiles.count <= 128,
                      check.fixedFiles.allSatisfy({ WorkflowValidationCommand.safePath($0.key) && WorkflowDigest.isValid($0.value) })
                else { throw WorkflowError.invalidValue }
            }
        }
        let configurations = assignments.compactMap(\.configuration)
        if let first = configurations.first {
            guard configurations.count == assignments.count, configurations.allSatisfy({ $0.hasSameControls(as: first) })
            else { throw WorkflowError.invalidValue }
        }
    }
    static func text(_ value: String) -> Bool {
        !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && value.utf8.count <= 65_536 && !value.contains("\0")
    }
    static func oid(_ value: String) -> Bool {
        [40, 64].contains(value.utf8.count) && value.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
    }
}

public struct WorkflowStudyBlock: Codable, Equatable, Sendable {
    public let id: UUID
    public let pairID: UUID
    public let condition: WorkflowStudyCondition
    public let durationSeconds: TimeInterval
    public init(id: UUID = UUID(), pairID: UUID, condition: WorkflowStudyCondition, durationSeconds: TimeInterval) {
        self.id = id; self.pairID = pairID; self.condition = condition; self.durationSeconds = durationSeconds
    }
}

public struct WorkflowStudyCheck: Codable, Equatable, Sendable {
    public let validationID: String
    public let commandDigest: String
    /// Paths and SHA-256 of evaluator dependencies in the candidate tree, fixed before execution.
    public let fixedFiles: [String: String]
    public init(validationID: String, commandDigest: String, fixedFiles: [String: String]) {
        self.validationID = validationID; self.commandDigest = commandDigest; self.fixedFiles = fixedFiles
    }
}

public struct WorkflowStudyAssignment: Codable, Equatable, Sendable {
    public let id: UUID
    public let blockID: UUID
    public let workflowID: UUID
    public let projectID: UUID
    public let baseOID: String
    public let requirements: [String]
    public let rubricVersion: Int
    public let checks: [WorkflowStudyCheck]
    /// nil preserves legacy preregistrations; it never implies verified parity.
    public let configuration: WorkflowStudyConfiguration?
    public init(id: UUID = UUID(), blockID: UUID, workflowID: UUID, projectID: UUID, baseOID: String,
                requirements: [String], rubricVersion: Int, checks: [WorkflowStudyCheck],
                configuration: WorkflowStudyConfiguration? = nil) {
        self.id = id; self.blockID = blockID; self.workflowID = workflowID; self.projectID = projectID
        self.baseOID = baseOID; self.requirements = requirements; self.rubricVersion = rubricVersion; self.checks = checks
        self.configuration = configuration
    }
}

enum WorkflowStudyAction: Codable, Equatable, Sendable {
    case start(UUID)
    case assess(WorkflowStudyAssessment)
    case evaluate(WorkflowStudyEvaluation)
    case settle(WorkflowStudySettlement)
    case manualUsage(WorkflowManualUsageImport)
}
/// A user's declaration about work outside the registered collector, not provider attestation.
public enum WorkflowStudyExternalCalls: String, Codable, Sendable { case registeredOnly, untrackedOrUnknown }
struct WorkflowStudySource: Codable, Equatable, Sendable {
    let workflow: WorkflowRecord
    let commands: [WorkflowCommandIntent]
    let retrospectiveCalls: [WorkflowRetrospectiveCall]
    let human: WorkflowHumanLedger
    /// Delivery/archival does not rewrite the execution state (which may remain paused).
    let archive: WorkflowArchiveRecord?
}
struct WorkflowStudySettlement: Codable, Equatable, Sendable {
    let trialID: UUID
    let source: WorkflowStudySource
    let usageRecords: [WorkflowUsageRecord]
    let terminationDigest: String
    let externalCalls: WorkflowStudyExternalCalls
    func validate(assignment: WorkflowStudyAssignment) throws {
        let workflow = source.workflow
        guard workflow.id == assignment.workflowID, workflow.projectID == assignment.projectID,
              [.completed, .cancelled, .failed, .archived].contains(workflow.state) || source.archive != nil,
              workflow.planning?.activeCallID == nil, source.commands.allSatisfy({ !$0.holdsProviderSlot }),
              source.retrospectiveCalls.allSatisfy({ $0.resolution != nil }),
              WorkflowDigest.isValid(terminationDigest), externalCalls == .registeredOnly else { throw WorkflowError.invalidTransition }
        if let archive = source.archive {
            guard archive.preview.workflow == workflow, archive.preview.terminationDigest == terminationDigest,
                  WorkflowDeliveryProgress(merge: .init(intent: archive.preview.merge, state: .applied,
                    journalDigest: archive.preview.mergeJournalDigest, message: ""), e2e: archive.preview.e2e).state == .completed
            else { throw WorkflowError.invalidReference }
        }
        let ids = workflow.attempts.map(\.id) + (workflow.planning?.calls.map(\.id) ?? []) + source.retrospectiveCalls.map(\.id)
        guard !ids.isEmpty, Set(ids).count == ids.count, Set(usageRecords.map { $0.attribution.dispatch.attempt.id }) == Set(ids),
              usageRecords.count == ids.count,
              Set(source.commands.map(\.id)) == Set(workflow.attempts.map(\.commandID)) else { throw WorkflowError.invalidReference }
        for value in usageRecords {
            let dispatch = value.attribution.dispatch
            guard value.source == .synthetic, value.attribution.runtime != nil,
                  dispatch.workflowID == workflow.id, dispatch.projectID == workflow.projectID,
                  try value.report().coverage == .complete else { throw WorkflowError.invalidReference }
            if let attempt = workflow.attempts.first(where: { $0.id == dispatch.attempt.id }) {
                guard let command = source.commands.first(where: { $0.id == attempt.commandID }),
                      try JSONDecoder().decode(WorkflowDispatch.self, from: command.payload) == dispatch
                else { throw WorkflowError.invalidReference }
            } else if let call = workflow.planning?.calls.first(where: { $0.id == dispatch.attempt.id }) {
                guard dispatch.attempt.commandID == call.id, dispatch.attempt.role == call.role,
                      dispatch.planDigest == (try call.context().manifest.planDigest) else { throw WorkflowError.invalidReference }
            } else {
                guard let call = source.retrospectiveCalls.first(where: { $0.id == dispatch.attempt.id }),
                      dispatch.attempt.commandID == call.id, dispatch.attempt.role == .retrospective,
                      dispatch.planDigest == call.request.recordDigest else { throw WorkflowError.invalidReference }
            }
        }
    }
}
struct WorkflowStudyAssessment: Codable, Equatable, Sendable {
    let trialID: UUID
    let target: WorkflowCandidateValidationTarget
    let criteria: [Bool]
    let acceptsResult: Bool
}
struct WorkflowStudyValidationProof: Codable, Equatable, Sendable {
    let result: WorkflowCandidateValidationResult
    let snapshot: WorkflowValidationRecordSnapshot
    func validate() throws {
        try snapshot.validate()
        let record = try RuntimeStoragePolicy.read(WorkflowValidationRunner.Record.self,
            at: URL(fileURLWithPath: snapshot.directory.path).appendingPathComponent("validation-\(snapshot.id).json"))
        guard record.state == .finished, record.id == result.id,
              try record.result?.mapArtifact({ try $0.candidate() }) == result else { throw WorkflowError.conflict }
    }
}
struct WorkflowStudyEvaluation: Codable, Equatable, Sendable {
    let trialID: UUID
    let assessmentID: UUID
    let validations: [WorkflowStudyValidationProof]
}
struct WorkflowStudyEntry: Codable, Equatable, Sendable {
    let requestID: UUID
    let expectedRevision: Int
    let recordedAt: Date
    let action: WorkflowStudyAction
}

public struct WorkflowMeasurementStudy: Codable, Equatable, Sendable {
    public let manifest: WorkflowStudyManifest
    public let registeredAt: Date
    let initialWorkflows: [WorkflowRecord]
    var entries: [WorkflowStudyEntry]
    public var revision: Int { entries.count }
    public var id: UUID { manifest.id }
    func validate() throws {
        try manifest.validate()
        guard registeredAt.timeIntervalSince1970.isFinite, entries.count <= 100_000,
              initialWorkflows.count == manifest.assignments.count,
              Set(entries.map(\.requestID)).count == entries.count else { throw WorkflowError.invalidValue }
        for (assignment, workflow) in zip(manifest.assignments, initialWorkflows) {
            try assignment.configuration?.validate(workflow: workflow)
            guard assignment.workflowID == workflow.id, assignment.projectID == workflow.projectID,
                  Self.pristine(workflow), workflow.planning.map({ $0.scope.baseOID == assignment.baseOID }) != false
            else { throw WorkflowError.invalidReference }
        }
        var started: [UUID: Date] = [:], assessments: [UUID: WorkflowStudyEntry] = [:]
        var evaluated = Set<UUID>(), previous = registeredAt
        for (index, entry) in entries.enumerated() {
            guard entry.expectedRevision == index, entry.recordedAt.timeIntervalSince1970.isFinite,
                  entry.recordedAt >= previous else { throw WorkflowError.invalidValue }
            previous = entry.recordedAt
            switch entry.action {
            case .start(let id):
                guard manifest.blocks.contains(where: { $0.id == id }), started[id] == nil else { throw WorkflowError.invalidTransition }
                started[id] = entry.recordedAt
            case .assess(let assessment):
                guard let assignment = manifest.assignments.first(where: { $0.id == assessment.trialID }),
                      let start = started[assignment.blockID], entry.recordedAt >= start,
                      assessments[assignment.id] == nil, assessment.criteria.count == assignment.requirements.count,
                      assessment.target.candidate.workflowID == assignment.workflowID,
                      assessment.target.candidate.projectID == assignment.projectID,
                      assessment.target.candidate.baseOID == assignment.baseOID,
                      Self.pristine(initialWorkflows.first { $0.id == assignment.workflowID }!)
                else { throw WorkflowError.invalidReference }
                assessments[assignment.id] = entry
            case .evaluate(let evaluation):
                guard let assignment = manifest.assignments.first(where: { $0.id == evaluation.trialID }),
                      let assessmentEntry = assessments[assignment.id], assessmentEntry.requestID == evaluation.assessmentID,
                      case .assess(let assessment) = assessmentEntry.action,
                      let start = started[assignment.blockID], evaluated.insert(assignment.id).inserted,
                      evaluation.validations.count == assignment.checks.count,
                      Set(evaluation.validations.map(\.result.validationID)) == Set(assignment.checks.map(\.validationID)),
                      Set(evaluation.validations.map(\.result.id)).count == evaluation.validations.count
                else { throw WorkflowError.invalidReference }
                for proof in evaluation.validations {
                    let result = proof.result
                    guard let check = assignment.checks.first(where: { $0.validationID == result.validationID }),
                          result.artifact == assessment.target, result.commandDigest == check.commandDigest,
                          result.startedAt >= start, result.finishedAt >= result.startedAt, result.finishedAt <= entry.recordedAt,
                          result.startedAt.timeIntervalSince1970.isFinite, result.finishedAt.timeIntervalSince1970.isFinite,
                          result.terminationConfirmed else { throw WorkflowError.invalidReference }
                }
            case .settle(let settlement):
                guard let assignment = manifest.assignments.first(where: { $0.id == settlement.trialID }),
                      started[assignment.blockID] != nil else { throw WorkflowError.invalidReference }
                try settlement.validate(assignment: assignment)
            case .manualUsage(let value):
                let envelope = value.envelope
                try envelope.validate()
                guard envelope.studyID == id,
                      let assignment = manifest.assignments.first(where: { $0.id == envelope.trialID }),
                      isManual(assignment.workflowID), started[assignment.blockID] != nil,
                      envelope.workflowID == assignment.workflowID, envelope.projectID == assignment.projectID,
                      WorkflowDigest.isValid(value.sourceDigest), WorkflowDigest.isValid(value.originalDigest)
                else { throw WorkflowError.invalidReference }
                if value.matchesOriginalCollector {
                    guard value.originalDigest == (try WorkflowDigest.hash(envelope.encoded())) else { throw WorkflowError.invalidDigest }
                }
            }
        }
    }
    static func pristine(_ workflow: WorkflowRecord) -> Bool {
        workflow.state == .draft && workflow.attempts.isEmpty && workflow.execution == nil &&
            (workflow.planning?.calls.isEmpty ?? true) && workflow.planning?.approval == nil
    }
    func startedAt(blockID: UUID) -> Date? {
        entries.first { $0.action == .start(blockID) }?.recordedAt
    }
    func dataset() throws -> WorkflowMeasurementDataset {
        try validate()
        var observations: [WorkflowMetricObservation] = []
        for assignment in manifest.assignments {
            guard let assessmentEntry = assessment(trialID: assignment.id), case .assess(let assessment) = assessmentEntry.action
            else { continue }
            var outcome: WorkflowTrialOutcome = .unknown
            if let evaluation = evaluation(trialID: assignment.id) {
                for proof in evaluation.validations { try proof.validate() }
                let block = manifest.blocks.first { $0.id == assignment.blockID }!
                let deadline = startedAt(blockID: block.id)!.addingTimeInterval(block.durationSeconds)
                if assessmentEntry.recordedAt > deadline || evaluation.validations.contains(where: { $0.result.finishedAt > deadline }) {
                    outcome = .deadlineExceeded
                } else {
                    let passed = try evaluation.validations.allSatisfy { try $0.result.evidence.passed }
                    outcome = assessment.acceptsResult && assessment.criteria.allSatisfy({ $0 }) && passed ? .accepted : .failed
                }
            }
            observations.append(.init(trialID: assignment.id, outcome: outcome))
        }
        return .init(studyID: id, source: .synthetic,
            blocks: manifest.blocks.map { .init(id: $0.id, pairID: $0.pairID, condition: $0.condition,
                allocationFixedBeforeStart: true) },
            assignments: manifest.assignments.map { .init(id: $0.id, blockID: $0.blockID) }, observations: observations)
    }
    func assessment(trialID: UUID) -> WorkflowStudyEntry? {
        entries.first { if case .assess(let value) = $0.action { return value.trialID == trialID }; return false }
    }
    func evaluation(trialID: UUID) -> WorkflowStudyEvaluation? {
        for entry in entries { if case .evaluate(let value) = entry.action, value.trialID == trialID { return value } }; return nil
    }
}
