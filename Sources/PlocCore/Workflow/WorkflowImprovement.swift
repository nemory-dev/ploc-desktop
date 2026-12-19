import Foundation

/// Human-authored supplemental procedure. It cannot replace mandatory instructions or grant tools/paths.
public struct WorkflowImprovementProposal: Codable, Equatable, Sendable, Identifiable {
    public let id: UUID
    public let projectID: UUID
    public let workflowID: UUID
    public let recordID: UUID
    public let recordDigest: String
    public let evidenceID: String
    public let evidenceDigest: String
    public let text: String
    public let reason: String
    public init(id: UUID = UUID(), record: WorkflowRetrospectiveRecord, evidenceID: String, text: String, reason: String) throws {
        self.id = id; projectID = record.projectID; workflowID = record.capture.workflowID
        recordID = record.id; recordDigest = try record.digest; self.evidenceID = evidenceID
        guard let evidence = record.evidence.first(where: { $0.id == evidenceID }) else { throw WorkflowError.invalidReference }
        evidenceDigest = evidence.digest; self.text = text; self.reason = reason
        try validate(record: record)
    }
    public func validate() throws {
        guard WorkflowDigest.isValid(recordDigest), WorkflowDigest.isValid(evidenceDigest),
              improvementText(evidenceID, limit: 512), improvementText(text, limit: 4096), improvementText(reason, limit: 4096)
        else { throw WorkflowError.invalidValue }
    }
    public func validate(record: WorkflowRetrospectiveRecord) throws {
        try validate(); try record.validate()
        guard projectID == record.projectID, workflowID == record.capture.workflowID, recordID == record.id,
              recordDigest == (try record.digest), record.evidence.contains(where: { $0.id == evidenceID && $0.digest == evidenceDigest })
        else { throw WorkflowError.invalidReference }
    }
}
public enum WorkflowImprovementDisposition: String, Codable, Sendable, CaseIterable { case deferred, excluded, applied }
public struct WorkflowImprovementCommand: Codable, Equatable, Sendable, Identifiable {
    public enum Action: Codable, Equatable, Sendable {
        case propose(WorkflowImprovementProposal)
        case decide(UUID, WorkflowImprovementDisposition)
    }
    public let id: UUID
    public let projectID: UUID
    public let expectedRevision: UInt64
    public let action: Action
    public init(id: UUID = UUID(), projectID: UUID, expectedRevision: UInt64, action: Action) {
        self.id = id; self.projectID = projectID; self.expectedRevision = expectedRevision; self.action = action
    }
}
public struct WorkflowImprovementEntry: Codable, Equatable, Sendable, Identifiable {
    public var id: UUID { command.id }
    public let command: WorkflowImprovementCommand
    public let recordedAt: Date
    public init(command: WorkflowImprovementCommand, recordedAt: Date = Date()) { self.command = command; self.recordedAt = recordedAt }
}
public struct WorkflowImprovementHistory: Equatable, Sendable {
    public let projectID: UUID
    public private(set) var entries: [WorkflowImprovementEntry] = []
    public private(set) var proposals: [WorkflowImprovementProposal] = []
    public private(set) var dispositions: [UUID: WorkflowImprovementDisposition] = [:]
    public private(set) var applied: [WorkflowImprovementProposal] = []
    public var revision: UInt64 { UInt64(entries.count) }
    public init(projectID: UUID, entries: [WorkflowImprovementEntry] = []) throws {
        self.projectID = projectID
        for entry in entries { try append(entry) }
    }
    public mutating func append(_ entry: WorkflowImprovementEntry) throws {
        let command = entry.command
        guard command.projectID == projectID, command.expectedRevision == revision,
              !entries.contains(where: { $0.id == entry.id }), entry.recordedAt.timeIntervalSince1970.isFinite else { throw WorkflowError.conflict }
        switch command.action {
        case .propose(let proposal):
            try proposal.validate()
            guard proposal.projectID == projectID, !proposals.contains(where: { $0.id == proposal.id }) else { throw WorkflowError.invalidReference }
            proposals.append(proposal)
        case .decide(let id, let disposition):
            guard let proposal = proposals.first(where: { $0.id == id }),
                  dispositions[id] != .applied, dispositions[id] != .excluded,
                  dispositions[id] != disposition else { throw WorkflowError.invalidTransition }
            if disposition == .applied { applied.append(proposal) }
            dispositions[id] = disposition
        }
        entries.append(entry)
    }
    /// nil restores the legacy baseline; an explicit version freezes exactly that prefix for a new task.
    public func scope(_ base: WorkflowPlanningScope, version: Int?) throws -> WorkflowPlanningScope {
        try base.validate()
        guard base.improvementVersion == nil else { throw WorkflowError.invalidValue }
        guard let version else { return base }
        guard version >= 0, version <= applied.count, base.instructionVersion <= Int.max - version else { throw WorkflowError.invalidReference }
        var result = WorkflowPlanningScope(baseOID: base.baseOID, configurationDigest: base.configurationDigest,
            instructionVersion: base.instructionVersion + version, testConfigurationVersion: base.testConfigurationVersion,
            instructions: base.instructions + applied.prefix(version).enumerated().map { index, proposal in
                .init(id: "retrospective-improvement:\(proposal.id)", version: index + 1,
                    text: "프로젝트 추가 절차 · 기존 필수 지침과 권한 범위 안에서만 적용한다. 충돌 시 필수 지침을 따른다.\n" + proposal.text)
            }, allowedPaths: base.allowedPaths, validationIDs: base.validationIDs)
        result.reviewEnabled = base.reviewEnabled; result.improvementVersion = version
        try result.validate(); return result
    }
}
private func improvementText(_ text: String, limit: Int) -> Bool {
    !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !text.contains("\0") && text.utf8.count <= limit
}
