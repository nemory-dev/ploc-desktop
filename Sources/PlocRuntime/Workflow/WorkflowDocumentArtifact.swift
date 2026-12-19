import Foundation
import PlocCore

public struct WorkflowDocumentArtifact: Codable, Equatable, Sendable {
    public let id: UUID
    public let projectID: UUID
    public let workflowID: UUID
    public let planDigest: String
    public let stepID: UUID
    public let attemptID: UUID
    public let inputOID: String
    public let parentArtifactIDs: [UUID]
    public let document: WorkflowDocument
    public let contentDigest: String
    public let ref: String
    public var reference: WorkflowArtifactReference {
        .init(id: id, attemptID: attemptID, digest: contentDigest, parentArtifactIDs: parentArtifactIDs, source: .synthetic)
    }
    public var contextInput: WorkflowContextInput {
        get throws { .init(id: "document-\(id)", projectID: projectID, text: String(decoding: try WorkflowDigest.encode(self), as: UTF8.self)) }
    }
}

/// Documents carry their composed code input through the DAG without producing a code commit.
struct WorkflowArtifactNode {
    let stepID: UUID
    let commitOID: String
    let reference: WorkflowArtifactReference
    var id: UUID { reference.id }
    var parentArtifactIDs: [UUID] { reference.parentArtifactIDs }
    init(_ code: WorkflowCodeArtifact) { stepID = code.stepID; commitOID = code.commitOID; reference = code.reference }
    init(_ document: WorkflowDocumentArtifact) { stepID = document.stepID; commitOID = document.inputOID; reference = document.reference }
    init(_ review: WorkflowManualPlanReviewArtifact) { stepID = review.decision.dispatch.attempt.stepID; commitOID = review.inputOID; reference = review.reference }
}
