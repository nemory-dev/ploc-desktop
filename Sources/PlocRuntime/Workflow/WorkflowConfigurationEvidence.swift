import Foundation
import PlocCore

public enum WorkflowInstructionScope: String, Codable, Sendable { case project, retrospectiveContract }

/// The original host reservation, not proof that the provider obeyed a whole-workflow budget.
public struct WorkflowCallBounds: Codable, Equatable, Sendable {
    public let scheduledAt: Date
    public let deadline: Date
    init(_ reservation: WorkflowReservation) {
        scheduledAt = reservation.scheduledAt; deadline = reservation.deadline
    }
    func validate() throws {
        guard scheduledAt.timeIntervalSince1970.isFinite, deadline.timeIntervalSince1970.isFinite,
              deadline > scheduledAt else { throw WorkflowAdapterError.invalidBinding }
    }
}

/// Facts from the original local binding, not declarations copied from a study manifest.
/// Observed model/effort requests are recorded separately from the independent CLI version probe.
public struct WorkflowConfigurationEvidence: Codable, Equatable, Sendable {
    public let executableDigest: String
    public let contextManifestDigest: String
    public let instructionVersion: Int
    public let instructionsDigest: String
    public let instructionScope: WorkflowInstructionScope
    public let reviewCheckpoint: WorkflowStudyReviewCheckpoint?
    public let cliVersionEvidence: WorkflowCLIVersionEvidence?
    public let callBounds: WorkflowCallBounds?

    init(registration: WorkflowRegistration, context: WorkflowContextPacket,
         reviewBinding: WorkflowReviewBinding?, instructionScope: WorkflowInstructionScope = .project,
         reservation: WorkflowReservation? = nil) throws {
        try registration.validate()
        _ = try context.validatedPrompt()
        let manifest = context.manifest
        guard registration.projectID == manifest.projectID, registration.role == manifest.role,
              (registration.role == .review) == (reviewBinding != nil),
              instructionScope != .retrospectiveContract || registration.role == .retrospective
        else { throw WorkflowAdapterError.invalidBinding }
        if let reviewBinding {
            try reviewBinding.validate()
            guard reviewBinding.manifestDigest == (try manifest.digest), reviewBinding.planHash == manifest.planDigest,
                  reviewBinding.instructionVersion == manifest.instructionVersion,
                  reviewBinding.testConfigurationVersion == manifest.testConfigurationVersion
            else { throw WorkflowAdapterError.invalidBinding }
        }
        executableDigest = registration.executableDigest
        callBounds = reservation.map(WorkflowCallBounds.init)
        try callBounds?.validate()
        if let reservation {
            guard reservation.attemptID == manifest.attemptID else { throw WorkflowAdapterError.invalidBinding }
        }
        cliVersionEvidence = registration.cliVersionEvidence
        contextManifestDigest = try manifest.digest
        instructionVersion = manifest.instructionVersion
        instructionsDigest = WorkflowDigest.hash(try WorkflowDigest.encode(manifest.instructions))
        self.instructionScope = instructionScope
        reviewCheckpoint = reviewBinding.map { $0.candidateOID == nil ? .plan : .candidate }
    }

    func validate(role: WorkflowRole) throws {
        try callBounds?.validate()
        guard [executableDigest, contextManifestDigest, instructionsDigest].allSatisfy(WorkflowDigest.isValid),
              instructionVersion > 0, (role == .review) == (reviewCheckpoint != nil),
              instructionScope != .retrospectiveContract || role == .retrospective
        else { throw WorkflowAdapterError.invalidBinding }
    }
}
