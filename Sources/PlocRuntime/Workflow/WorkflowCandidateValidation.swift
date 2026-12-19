import Foundation
import PlocCore

/// Validation of the composed candidate, bound to the review attempt that requested it.
public struct WorkflowCandidateValidationTarget: Codable, Equatable, Sendable {
    public let candidate: WorkflowGitCandidate
    public let stepID: UUID
    public let attemptID: UUID
    public init(candidate: WorkflowGitCandidate, stepID: UUID, attemptID: UUID) {
        self.candidate = candidate; self.stepID = stepID; self.attemptID = attemptID
    }
    public var digest: String { get throws { try WorkflowDigest.hash(WorkflowDigest.encode(self)) } }
}

public typealias WorkflowCandidateValidationResult = WorkflowValidationRunResult<WorkflowCandidateValidationTarget>
public typealias WorkflowCandidateValidationRecovery = WorkflowValidationRecovery<WorkflowCandidateValidationTarget>
public typealias WorkflowCandidateValidationRelease = WorkflowValidationTerminationRelease<WorkflowCandidateValidationTarget>

struct WorkflowValidationRecordSnapshot: Codable, Equatable, Sendable {
    let directory: RuntimeFileIdentity
    let id: UUID
    let digest: String
    func validate() throws {
        try directory.validate(directory: true, privateDirectory: true)
        let record = try RuntimeStoragePolicy.read(WorkflowValidationRunner.Record.self,
            at: URL(fileURLWithPath: directory.path).appendingPathComponent("validation-\(id).json"))
        guard record.id == id, try WorkflowDigest.hash(WorkflowDigest.encode(record)) == digest
        else { throw WorkflowValidationError.changedInput }
        try directory.validate(directory: true, privateDirectory: true)
    }
}

extension WorkflowValidationRunResult where Target == WorkflowCandidateValidationTarget {
    public var evidence: WorkflowValidationEvidence {
        get throws {
            .init(attemptID: artifact.attemptID, targetDigest: try artifact.digest, validationID: validationID,
                source: .synthetic, exitCode: outcome == .passed && terminationConfirmed && !timedOut && !cancelled && !truncated && failure == nil ? exitCode : nil,
                timedOut: timedOut)
        }
    }
}

/// Transparent code encoding keeps existing record/result digests unchanged. Candidates
/// carry a distinct nested key and cannot be decoded as producer artifacts.
enum WorkflowValidationTarget: Codable, Equatable, Sendable {
    case code(WorkflowCodeArtifact)
    case candidate(WorkflowCandidateValidationTarget)
    private enum Keys: String, CodingKey { case candidate, id }
    init(from decoder: any Decoder) throws {
        let keys = try decoder.container(keyedBy: Keys.self)
        if keys.contains(.candidate) {
            guard !keys.contains(.id) else { throw WorkflowValidationError.invalidBinding }
            self = .candidate(try WorkflowCandidateValidationTarget(from: decoder))
        } else { self = .code(try WorkflowCodeArtifact(from: decoder)) }
    }
    func encode(to encoder: any Encoder) throws {
        switch self {
        case .code(let value): try value.encode(to: encoder)
        case .candidate(let value): try value.encode(to: encoder)
        }
    }
    func code() throws -> WorkflowCodeArtifact {
        guard case .code(let value) = self else { throw WorkflowValidationError.invalidBinding }; return value
    }
    func candidate() throws -> WorkflowCandidateValidationTarget {
        guard case .candidate(let value) = self else { throw WorkflowValidationError.invalidBinding }; return value
    }
    func validate(project: WorkflowProject, plan: WorkflowPlanVersion, validationID: String) throws {
        let projectID: UUID, workflowID: UUID, planDigest: String, stepID: UUID, role: WorkflowRole
        switch self {
        case .code(let value):
            projectID = value.projectID; workflowID = value.workflowID; planDigest = value.planDigest
            stepID = value.stepID; role = .implementation
        case .candidate(let value):
            projectID = value.candidate.projectID; workflowID = value.candidate.workflowID; planDigest = value.candidate.planDigest
            stepID = value.stepID; role = .review
        }
        guard project.id == projectID, plan.workflowID == workflowID, plan.digest == planDigest,
              plan.steps.contains(where: { $0.id == stepID && $0.role == role && $0.validationIDs.contains(validationID) })
        else { throw WorkflowValidationError.invalidBinding }
    }
}

extension WorkflowValidationRunResult {
    func mapArtifact<T>(_ transform: (Target) throws -> T) rethrows -> WorkflowValidationRunResult<T> {
        try .init(id: id, artifact: transform(artifact), validationID: validationID, commandDigest: commandDigest,
            executable: executable, arguments: arguments, directory: directory, environment: environment,
            timeout: timeout, startedAt: startedAt, finishedAt: finishedAt, process: process, outcome: outcome,
            timedOut: timedOut, cancelled: cancelled, exitCode: exitCode, terminationConfirmed: terminationConfirmed,
            stdout: stdout, stderr: stderr, truncated: truncated, failure: failure)
    }
}
extension WorkflowValidationRecovery {
    func mapArtifact<T>(_ transform: (Target) throws -> T) rethrows -> WorkflowValidationRecovery<T> {
        try .init(id: id, artifact: transform(artifact), validationID: validationID, registrationDigest: registrationDigest,
            recordDigest: recordDigest, process: process, observation: observation, liveGroupObserved: liveGroupObserved, resolved: resolved)
    }
}
extension WorkflowValidationTerminationRelease {
    func mapArtifact<T>(_ transform: (Target) throws -> T) rethrows -> WorkflowValidationTerminationRelease<T> {
        try .init(snapshot: snapshot.mapArtifact(transform), confirmation: confirmation, confirmedAt: confirmedAt)
    }
}
