import Foundation

/// Historical provenance only. A new draft must obtain its own plan review and approval.
public struct WorkflowRestartOrigin: Codable, Equatable, Sendable {
    public let sourceWorkflowID: UUID
    public let sourceRevision: UInt64
    public let sourcePlanID: UUID
    public let originalDeadline: Date
    public let originalReviewDeadline: Date?
    public let sourceDigest: String
    public let evidenceDigest: String
    public let scopeDigest: String
    public let attemptIDs: [UUID]
    public let artifactIDs: [UUID]
    public let reservationCount: Int

    public init(source: WorkflowRecord, scope: WorkflowPlanningScope, evidenceDigest: String) throws {
        guard let execution = source.execution else { throw WorkflowError.invalidReference }
        sourceWorkflowID = source.id; sourceRevision = source.revision; sourcePlanID = execution.planID
        originalDeadline = execution.deadline
        originalReviewDeadline = Self.reviewDeadline(source)
        sourceDigest = try Self.digest(source)
        self.evidenceDigest = evidenceDigest
        scopeDigest = try WorkflowDigest.hash(WorkflowDigest.encode(scope))
        attemptIDs = source.attempts.map(\.id).sorted { $0.uuidString < $1.uuidString }
        artifactIDs = execution.results.compactMap { $0.artifact?.id }.sorted { $0.uuidString < $1.uuidString }
        reservationCount = execution.reservations.count
        try validate()
    }
    public static func reviewDeadline(_ source: WorkflowRecord) -> Date? {
        guard let execution = source.execution,
              let review = source.attempts.last(where: { $0.planID == execution.planID && $0.role == .review }),
              !execution.invalidatedAttemptIDs.contains(review.id), !execution.retryAuthorizedAttemptIDs.contains(review.id),
              execution.refinements?.contains(where: { $0.reviewAttemptID == review.id }) != true
        else { return nil }
        return execution.reservations.first { $0.attemptID == review.id }?.deadline
    }
    /// Set encoding order may change after decoding. Keep ordered history and sort only sets.
    public static func digest(_ source: WorkflowRecord) throws -> String {
        struct Evidence: Encodable {
            let record: WorkflowRecord
            let invalidated: [UUID]
            let retryAuthorized: [UUID]
            let timedOut: [UUID]
        }
        func ordered(_ values: Set<UUID>?) -> [UUID] { (values ?? []).sorted { $0.uuidString < $1.uuidString } }
        var record = source
        record.execution?.invalidatedAttemptIDs = []
        record.execution?.retryAuthorizedAttemptIDs = []
        record.execution?.timedOutAttemptIDs = []
        return try WorkflowDigest.hash(WorkflowDigest.encode(Evidence(record: record,
            invalidated: ordered(source.execution?.invalidatedAttemptIDs),
            retryAuthorized: ordered(source.execution?.retryAuthorizedAttemptIDs),
            timedOut: ordered(source.execution?.timedOutAttemptIDs))))
    }
    public func validate() throws {
        guard sourceRevision < UInt64(Int64.max), originalDeadline.timeIntervalSince1970.isFinite,
              originalReviewDeadline.map({ $0.timeIntervalSince1970.isFinite && $0 <= originalDeadline }) != false,
              [sourceDigest, evidenceDigest, scopeDigest].allSatisfy(WorkflowDigest.isValid),
              reservationCount == attemptIDs.count,
              Set(attemptIDs).count == attemptIDs.count, Set(artifactIDs).count == artifactIDs.count,
              attemptIDs == attemptIDs.sorted(by: { $0.uuidString < $1.uuidString }),
              artifactIDs == artifactIDs.sorted(by: { $0.uuidString < $1.uuidString })
        else { throw WorkflowError.invalidValue }
    }
}
