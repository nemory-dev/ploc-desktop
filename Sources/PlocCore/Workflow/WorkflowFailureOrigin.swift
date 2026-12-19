import Foundation

/// Immutable provenance for an explicitly created draft. It grants no execution authority.
public struct WorkflowFailureOrigin: Codable, Equatable, Sendable {
    public let sourceWorkflowID: UUID
    public let planID: UUID
    public let reviewAttemptID: UUID
    public let mergeID: UUID
    public let candidateOID: String
    public let artifactIDs: [UUID]
    public let e2eID: UUID
    public let evidenceDigest: String
    public let fingerprint: String
    public init(sourceWorkflowID: UUID, planID: UUID, reviewAttemptID: UUID, mergeID: UUID,
                candidateOID: String, artifactIDs: [UUID], e2eID: UUID, evidenceDigest: String, fingerprint: String) {
        self.sourceWorkflowID = sourceWorkflowID; self.planID = planID; self.reviewAttemptID = reviewAttemptID
        self.mergeID = mergeID; self.candidateOID = candidateOID; self.artifactIDs = artifactIDs.sorted { $0.uuidString < $1.uuidString }
        self.e2eID = e2eID; self.evidenceDigest = evidenceDigest; self.fingerprint = fingerprint
    }
    public func validate() throws {
        guard !artifactIDs.isEmpty, Set(artifactIDs).count == artifactIDs.count,
              artifactIDs == artifactIDs.sorted(by: { $0.uuidString < $1.uuidString }),
              WorkflowDigest.isValid(evidenceDigest), WorkflowDigest.isValid(fingerprint) else { throw WorkflowError.invalidValue }
        try WorkflowReviewBinding(planHash: fingerprint, baseOID: candidateOID, instructionVersion: 1,
            testConfigurationVersion: 1, manifestDigest: evidenceDigest).validate()
    }
    public var deduplicationKey: String {
        get throws {
            try validate()
            return WorkflowDigest.hash(Data(([sourceWorkflowID.uuidString, candidateOID, fingerprint] + artifactIDs.map(\.uuidString)).joined(separator: "\n").utf8))
        }
    }
}
