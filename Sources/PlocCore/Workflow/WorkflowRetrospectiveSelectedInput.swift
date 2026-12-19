import Foundation

/// A bounded, explicitly selected view. Never saved in place of the original record.
/// Every omitted ID is disclosed; the original record digest binds the full population.
struct WorkflowRetrospectiveSelectedInput: Encodable {
    let format = "explicit-evidence-selection-v1"
    let recordID: UUID
    let recordDigest: String
    let capture: WorkflowRetrospectiveCapture
    let projectID: UUID
    let goal: String
    let workflowState: WorkflowState
    let capturedAt: Date
    let sourceDigest: String
    let totalEvidenceCount: Int
    let evidence: [WorkflowRetrospectiveEvidence]
    let omittedEvidenceIDs: [String]
    let issues: [WorkflowRetrospectiveIssue]
    let coverageNotice: String

    init(request: WorkflowRetrospectiveDraftRequest, record: WorkflowRetrospectiveRecord) throws {
        try request.validate(record: record)
        guard let ids = request.selectedEvidenceIDs, let notice = try request.coverageNotice(record: record)
        else { throw WorkflowError.invalidReference }
        let selected = Set(ids)
        recordID = record.id; recordDigest = request.recordDigest; capture = record.capture; projectID = record.projectID
        goal = record.goal; workflowState = record.workflowState; capturedAt = record.capturedAt; sourceDigest = record.sourceDigest
        totalEvidenceCount = record.evidence.count
        evidence = record.evidence.filter { selected.contains($0.id) }
        omittedEvidenceIDs = record.evidence.filter { !selected.contains($0.id) }.map(\.id)
        issues = record.issues; coverageNotice = notice
    }
}
