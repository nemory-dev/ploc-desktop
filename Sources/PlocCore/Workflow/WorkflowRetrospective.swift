import Foundation

public enum WorkflowRetrospectiveEvidenceKind: String, Codable, CaseIterable, Sendable {
    case result, execution, intervention, validation, usage, context, history
}

/// Local observations only. A provider's interpretation will be a separate, cited draft.
public struct WorkflowRetrospectiveEvidence: Codable, Equatable, Sendable, Identifiable {
    public let id: String
    public let kind: WorkflowRetrospectiveEvidenceKind
    public let sourceIDs: [String]
    public let title: String
    public let body: String
    public let digest: String

    public init<T: Encodable>(id: String, kind: WorkflowRetrospectiveEvidenceKind,
                             sourceIDs: [String], title: String, value: T) throws {
        self.id = id; self.kind = kind; self.sourceIDs = sourceIDs; self.title = title
        body = String(decoding: try WorkflowDigest.encode(value), as: UTF8.self)
        digest = WorkflowDigest.hash(Data(body.utf8))
    }
    public func validate() throws {
        guard retrospectiveText(id, limit: 256), retrospectiveText(title, limit: 1_024),
              !sourceIDs.isEmpty, sourceIDs.count <= 1_000, Set(sourceIDs).count == sourceIDs.count,
              sourceIDs.allSatisfy({ retrospectiveText($0, limit: 256) }), !body.isEmpty, body.utf8.count <= 524_288
        else { throw WorkflowError.invalidValue }
        guard WorkflowDigest.hash(Data(body.utf8)) == digest else { throw WorkflowError.invalidDigest }
        do { _ = try JSONSerialization.jsonObject(with: Data(body.utf8), options: .fragmentsAllowed) }
        catch { throw WorkflowError.invalidValue }
    }
}

public struct WorkflowRetrospectiveIssue: Codable, Equatable, Sendable {
    public let sourceID: String
    public let message: String
    public init(sourceID: String, message: String) { self.sourceID = sourceID; self.message = message }
}

public struct WorkflowRetrospectiveCapture: Codable, Equatable, Sendable, Identifiable {
    public let id: UUID
    public let workflowID: UUID
    public let expectedRevision: UInt64
    public init(id: UUID = UUID(), workflowID: UUID, expectedRevision: UInt64) {
        self.id = id; self.workflowID = workflowID; self.expectedRevision = expectedRevision
    }
}

/// Immutable historical sample; its existence grants neither completion nor archival.
public struct WorkflowRetrospectiveRecord: Codable, Equatable, Sendable, Identifiable {
    public let schemaVersion: Int
    public var id: UUID { capture.id }
    public let capture: WorkflowRetrospectiveCapture
    public let projectID: UUID
    public let goal: String
    public let workflowState: WorkflowState
    public let capturedAt: Date
    public let sourceDigest: String
    public let evidence: [WorkflowRetrospectiveEvidence]
    public let issues: [WorkflowRetrospectiveIssue]
    public var digest: String { get throws { try WorkflowDigest.hash(WorkflowDigest.encode(self)) } }

    public init(capture: WorkflowRetrospectiveCapture, projectID: UUID, goal: String, workflowState: WorkflowState,
                capturedAt: Date, sourceDigest: String, evidence: [WorkflowRetrospectiveEvidence], issues: [WorkflowRetrospectiveIssue]) {
        schemaVersion = 1; self.capture = capture; self.projectID = projectID; self.goal = goal
        self.workflowState = workflowState; self.capturedAt = capturedAt; self.sourceDigest = sourceDigest
        self.evidence = evidence; self.issues = issues
    }
    public func validate() throws {
        guard schemaVersion == 1, retrospectiveText(goal, limit: 32_768), capturedAt.timeIntervalSince1970.isFinite,
              WorkflowDigest.isValid(sourceDigest), !evidence.isEmpty, evidence.count <= 10_000,
              Set(evidence.map(\.id)).count == evidence.count, issues.count <= 10_000,
              issues.allSatisfy({ retrospectiveText($0.sourceID, limit: 256) && retrospectiveText($0.message, limit: 16_384) })
        else { throw WorkflowError.invalidValue }
        for item in evidence { try item.validate() }
        guard try WorkflowDigest.encode(self).count <= 1_048_576 else { throw WorkflowError.invalidValue }
    }
}

private func retrospectiveText(_ value: String, limit: Int) -> Bool {
    !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !value.contains("\0") && value.utf8.count <= limit
}
