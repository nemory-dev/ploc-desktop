import Foundation
import PlocCore

/// A local human attestation. This is not provider output, termination evidence or approval of a result.
public struct WorkflowTerminationConfirmation: Codable, Equatable, Sendable {
    public let processesStopped: Bool
    public let note: String
    public init(processesStopped: Bool, note: String) {
        self.processesStopped = processesStopped; self.note = note
    }
    func validate() throws {
        guard processesStopped, !note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              note.utf8.count <= 2048, !note.contains("\0") else { throw WorkflowValidationError.invalidBinding }
    }
}

public typealias WorkflowValidationRecoverySnapshot = WorkflowValidationRecovery<WorkflowCodeArtifact>
public struct WorkflowValidationRecovery<Target: Codable & Equatable & Sendable>: Codable, Equatable, Sendable {
    public let id: UUID
    public let artifact: Target
    public let validationID: String
    public let registrationDigest: String
    public let recordDigest: String?
    public let process: WorkflowValidationProcess?
    public let observation: WorkflowRecoveryEvidence.Child
    /// A same-boot group may remain after its leader exits. Unknown ownership never permits signalling it.
    public let liveGroupObserved: Bool
    public let resolved: Bool
    func matchesRecord(_ other: Self) -> Bool {
        id == other.id && artifact == other.artifact && validationID == other.validationID &&
        registrationDigest == other.registrationDigest && recordDigest == other.recordDigest &&
        process == other.process && resolved == other.resolved
    }
}

public typealias WorkflowValidationRelease = WorkflowValidationTerminationRelease<WorkflowCodeArtifact>
public struct WorkflowValidationTerminationRelease<Target: Codable & Equatable & Sendable>: Codable, Equatable, Sendable {
    public let snapshot: WorkflowValidationRecovery<Target>
    public let confirmation: WorkflowTerminationConfirmation
    public let confirmedAt: Date
}

public struct WorkflowFinalizationRecoverySnapshot: Codable, Equatable, Sendable {
    public let workflowID: UUID
    public let attemptID: UUID
    public let selectionDigest: String
    public let progressDigest: String?
    public let validations: [WorkflowValidationRecoverySnapshot]
    func matchesRecords(_ other: Self) -> Bool {
        workflowID == other.workflowID && attemptID == other.attemptID && selectionDigest == other.selectionDigest &&
        progressDigest == other.progressDigest && validations.count == other.validations.count &&
        zip(validations, other.validations).allSatisfy { $0.matchesRecord($1) }
    }
}

public struct WorkflowFinalizationAbandonment: Codable, Equatable, Sendable {
    public let snapshot: WorkflowFinalizationRecoverySnapshot
    public let confirmation: WorkflowTerminationConfirmation
    public let confirmedAt: Date
}
