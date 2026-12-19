import Foundation
import PlocCore

public enum WorkflowDeliveryContinuationAction: String, Codable, Sendable {
    case apply, completeFiles, e2e
}

/// A fresh display of one delivery operation, never an extension of the implementation run.
public struct WorkflowDeliveryContinuationPreview: Equatable, Sendable {
    public let merge: WorkflowMergeSnapshot
    public let e2e: WorkflowE2ESnapshot?
    public let action: WorkflowDeliveryContinuationAction
    public let workflowDigest: String
    public let originalDeadline: Date
    public let originalAttemptDeadline: Date
    public let diff: String
}

/// A single new execution's immutable authority. Its file must exist before any child is prepared.
public struct WorkflowDeliveryContinuation: Codable, Equatable, Sendable {
    public let id: UUID
    public let executionID: UUID
    public let action: WorkflowDeliveryContinuationAction
    public let sourceMergeID: UUID
    public let sourceIntentDigest: String
    public let sourceJournalDigest: String
    public let sourceCommandCount: Int
    public let sourceE2EDigest: String?
    public let workflowDigest: String
    public let originalDeadline: Date
    public let originalAttemptDeadline: Date
    public let approvedAt: Date
    public let expiresAt: Date
    public let reason: String

    func file(_ store: WorkflowStore) -> URL {
        store.directory.appendingPathComponent("artifacts/delivery-continuation-\(id).json")
    }
    static func digest<T: Encodable>(_ value: T) throws -> String { try WorkflowDigest.hash(WorkflowDigest.encode(value)) }

    static func eligible(_ merge: WorkflowMergeIntent, store: WorkflowStore, now: Date = Date()) throws -> WorkflowRecord {
        try merge.validate(store: store)
        let record = try WorkflowArtifactBridge.currentEvidence(merge.dispatch, store: store)
        guard let execution = record.execution,
              (execution.control == .stopped && record.state == .failed) ||
                ([.running, .paused].contains(execution.control) && now >= min(execution.deadline, merge.dispatch.reservation.deadline)),
              record.planning?.activeCallID == nil,
              try store.commands(workflowID: record.id).allSatisfy({ !$0.holdsProviderSlot })
        else { throw WorkflowArtifactError.incomplete }
        _ = try merge.decision.snapshot.validateEvidence(store: store, record: record)
        return record
    }

    init(_ shown: WorkflowDeliveryContinuationPreview, reason: String, durationSeconds: Int, store: WorkflowStore) throws {
        try WorkflowMergeCancellation.validateReason(reason)
        guard (1...3600).contains(durationSeconds) else { throw WorkflowError.invalidValue }
        id = UUID(); executionID = UUID(); action = shown.action
        sourceMergeID = shown.merge.intent.id
        sourceIntentDigest = try Self.digest(shown.merge.intent)
        sourceJournalDigest = shown.merge.journalDigest
        sourceCommandCount = try WorkflowMergeJournal.read(shown.merge.intent, store: store).commands.count
        sourceE2EDigest = try shown.e2e.map(Self.digest)
        workflowDigest = shown.workflowDigest
        originalDeadline = shown.originalDeadline; originalAttemptDeadline = shown.originalAttemptDeadline
        approvedAt = Date(); expiresAt = approvedAt.addingTimeInterval(TimeInterval(durationSeconds)); self.reason = reason
    }

    func save(_ store: WorkflowStore) throws {
        guard try !RuntimeStoragePolicy.exists(file(store)) else { throw WorkflowError.conflict }
        try Task.checkCancellation()
        try RuntimeStoragePolicy.write(self, at: file(store))
    }

    func authorize(_ source: WorkflowMergeIntent, store: WorkflowStore) throws {
        let record = try Self.eligible(source, store: store)
        guard source.id == sourceMergeID, try Self.digest(source) == sourceIntentDigest,
              try Self.digest(record) == workflowDigest, record.execution?.deadline == originalDeadline,
              source.dispatch.reservation.deadline == originalAttemptDeadline,
              try WorkflowMergeJournal.read(source, store: store).digest == sourceJournalDigest
        else { throw WorkflowError.conflict }
        try save(store)
    }

    /// Rechecked before every GO and while collecting a child. Historical reads omit the time gate.
    func validate(_ merge: WorkflowMergeIntent, store: WorkflowStore, action: WorkflowDeliveryContinuationAction,
                  executionID: UUID, active: Bool = true, now: Date = Date()) throws {
        guard self.action == action, self.executionID == executionID,
              try RuntimeStoragePolicy.read(Self.self, at: file(store)) == self,
              approvedAt.timeIntervalSince1970.isFinite, expiresAt.timeIntervalSince1970.isFinite,
              expiresAt > approvedAt, expiresAt.timeIntervalSince(approvedAt) <= 3600,
              !active || (now >= approvedAt && now < expiresAt) else { throw WorkflowError.invalidTransition }
        try WorkflowMergeCancellation.validateReason(reason)
        let source: WorkflowMergeIntent
        if action == .apply {
            guard merge.id == executionID, merge.supersedesIntentID == sourceMergeID else { throw WorkflowError.invalidReference }
            source = try RuntimeStoragePolicy.read(WorkflowMergeIntent.self,
                at: store.directory.appendingPathComponent("artifacts/merge-intent-history-\(sourceMergeID).json"))
            guard source.dispatch == merge.dispatch, source.candidate == merge.candidate,
                  source.target == merge.target, source.decision == merge.decision,
                  try WorkflowMergeCancellation.read(source, store: store) != nil else { throw WorkflowError.invalidReference }
        } else { source = merge }
        guard source.id == sourceMergeID, try Self.digest(source) == sourceIntentDigest,
              source.dispatch.reservation.deadline == originalAttemptDeadline else { throw WorkflowError.invalidReference }
        let journal = try RuntimeStoragePolicy.read(WorkflowMergeJournal.self, at: WorkflowMergeJournal.file(source, store: store))
        guard journal.intentID == source.id, sourceCommandCount >= 0, sourceCommandCount <= journal.commands.count,
              try Self.digest(WorkflowMergeJournal(intentID: source.id, commands: Array(journal.commands.prefix(sourceCommandCount)))) == sourceJournalDigest
        else { throw WorkflowError.conflict }
        if active {
            let record = try WorkflowArtifactBridge.currentEvidence(merge.dispatch, store: store)
            guard try Self.digest(record) == workflowDigest, record.execution?.deadline == originalDeadline,
                  try store.commands(workflowID: record.id).allSatisfy({ !$0.holdsProviderSlot }) else { throw WorkflowError.conflict }
            _ = try merge.decision.snapshot.validateEvidence(store: store, record: record)
        }
    }
}

extension WorkflowMergeIntent {
    func validateDelivery(store: WorkflowStore, continuation: WorkflowDeliveryContinuation?,
                          action: WorkflowDeliveryContinuationAction, executionID: UUID) throws {
        if let continuation {
            try validate(store: store)
            guard try WorkflowMergeCancellation.read(self, store: store) == nil else { throw WorkflowError.conflict }
            try continuation.validate(self, store: store, action: action, executionID: executionID)
        } else if action == .apply, executionID == id, let initialApproval {
            try validate(store: store)
            guard try WorkflowMergeCancellation.read(self, store: store) == nil else { throw WorkflowError.conflict }
            try initialApproval.validate(self, store: store)
        } else { try validate(store: store, current: true) }
    }
}
