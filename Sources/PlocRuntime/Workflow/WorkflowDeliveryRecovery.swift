import Foundation
import PlocCore

/// A human attestation releases uncertain ownership, never supplies an exit code or a passing result.
public struct WorkflowDeliveryRecovery: Codable, Equatable, Sendable, Identifiable {
    public enum Kind: String, Codable, Sendable { case merge, e2e }
    public struct Child: Codable, Equatable, Sendable {
        public let process: WorkflowValidationProcess?
        public let observation: WorkflowRecoveryEvidence.Child
        public let liveGroupObserved: Bool
        init(_ process: WorkflowValidationProcess?) {
            self.process = process
            observation = process.map {
                WorkflowRuntimeProcessProbe.observe(.init(pid: $0.pid, pgid: $0.pgid, uid: $0.uid,
                    startSeconds: $0.startSeconds, startMicroseconds: $0.startMicroseconds, bootID: $0.bootID))
            } ?? .unknown
            liveGroupObserved = process.map { WorkflowValidationRunner.liveGroupObserved($0) } ?? false
        }
        var canConfirm: Bool { observation != .alive && !liveGroupObserved }
    }
    public let id: UUID
    public let mergeID: UUID
    public let kind: Kind
    public let intentDigest: String
    public let recordDigest: String
    public let children: [Child]
    public var canConfirm: Bool { children.allSatisfy(\.canConfirm) }
    func matchesRecord(_ other: Self) -> Bool {
        id == other.id && mergeID == other.mergeID && kind == other.kind && intentDigest == other.intentDigest &&
        recordDigest == other.recordDigest && children.map(\.process) == other.children.map(\.process)
    }
    func file(root: URL) -> URL { root.appendingPathComponent("delivery-termination-\(kind.rawValue)-\(id).json") }
}

public struct WorkflowDeliveryTerminationRelease: Codable, Equatable, Sendable {
    public let recovery: WorkflowDeliveryRecovery
    public let confirmation: WorkflowTerminationConfirmation
    public let confirmedAt: Date

    static func read(_ current: WorkflowDeliveryRecovery, root: URL) throws -> Self? {
        let file = current.file(root: root)
        guard try RuntimeStoragePolicy.exists(file) else { return nil }
        let value = try RuntimeStoragePolicy.read(Self.self, at: file)
        try value.confirmation.validate()
        guard value.recovery.matchesRecord(current), current.canConfirm, value.recovery.canConfirm,
              value.confirmedAt.timeIntervalSince1970.isFinite else { throw WorkflowValidationError.invalidBinding }
        return value
    }
    static func confirm(_ shown: WorkflowDeliveryRecovery, current: WorkflowDeliveryRecovery,
                        confirmation: WorkflowTerminationConfirmation, root: URL) throws {
        try confirmation.validate()
        guard shown.matchesRecord(current), current.canConfirm, shown.canConfirm else { throw WorkflowValidationError.invalidBinding }
        if let existing = try read(current, root: root) {
            guard existing.recovery == shown, existing.confirmation == confirmation else { throw WorkflowValidationError.invalidBinding }
            return
        }
        try Task.checkCancellation()
        try RuntimeStoragePolicy.write(Self(recovery: shown, confirmation: confirmation, confirmedAt: Date()), at: current.file(root: root))
    }
}

extension WorkflowMergeCommand {
    func recovery(_ intent: WorkflowMergeIntent) throws -> WorkflowDeliveryRecovery {
        try .init(id: id, mergeID: intent.id, kind: .merge,
            intentDigest: WorkflowDigest.hash(WorkflowDigest.encode(intent)),
            recordDigest: WorkflowDigest.hash(WorkflowDigest.encode(self)), children: [.init(process)])
    }
    func terminationReleased(_ intent: WorkflowMergeIntent, store: WorkflowStore) throws -> Bool {
        try WorkflowDeliveryTerminationRelease.read(recovery(intent), root: store.directory.appendingPathComponent("artifacts")) != nil
    }
}

extension WorkflowE2EIntent {
    var historyFile: URL { URL(fileURLWithPath: authority.root.path).appendingPathComponent("e2e-history-\(id).json") }
    func recovery() throws -> WorkflowDeliveryRecovery {
        let journal = try WorkflowE2EJournal.read(self)
        guard journal.snapshot(self).state == .incomplete else { throw WorkflowValidationError.invalidBinding }
        return try .init(id: id, mergeID: merge.id, kind: .e2e,
            intentDigest: WorkflowDigest.hash(WorkflowDigest.encode(self)),
            recordDigest: WorkflowDigest.hash(WorkflowDigest.encode(journal)), children: journal.commands.map { .init($0.process) })
    }
    func terminationRelease() throws -> WorkflowDeliveryTerminationRelease? {
        try WorkflowDeliveryTerminationRelease.read(recovery(), root: URL(fileURLWithPath: authority.root.path))
    }
}
