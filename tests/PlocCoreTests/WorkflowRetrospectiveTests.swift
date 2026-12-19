import Foundation
import Testing
@testable import PlocCore

struct WorkflowRetrospectiveTests {
    @Test func retrospectiveEvidenceRetainsExactSourceAndDigest() throws {
        let item = try WorkflowRetrospectiveEvidence(id: "result:1", kind: .result, sourceIDs: ["attempt:1"],
            title: "실패한 결과", value: ["outcome": "failed", "reason": "timeout"])
        try item.validate()
        #expect(item.digest == WorkflowDigest.hash(Data(item.body.utf8)))
        #expect(item.body.contains("failed"))
        let record = sample([item])
        try record.validate()
        #expect(try JSONDecoder().decode(WorkflowRetrospectiveRecord.self, from: WorkflowDigest.encode(record)) == record)
    }
    @Test func retrospectiveEvidenceRejectsMissingSourceAndChangedContent() throws {
        let item = try WorkflowRetrospectiveEvidence(id: "result:1", kind: .result, sourceIDs: [], title: "결과", value: ["state": "failed"])
        #expect(throws: WorkflowError.invalidValue) { try item.validate() }
        let valid = try WorkflowRetrospectiveEvidence(id: "result:1", kind: .result, sourceIDs: ["workflow:1"], title: "결과", value: ["state": "failed"])
        let bytes = try WorkflowDigest.encode(valid)
        let changed = String(decoding: bytes, as: UTF8.self).replacingOccurrences(of: "failed", with: "passed")
        let forged = try JSONDecoder().decode(WorkflowRetrospectiveEvidence.self, from: Data(changed.utf8))
        #expect(throws: WorkflowError.invalidDigest) { try forged.validate() }
        #expect(throws: WorkflowError.invalidValue) { try sample([valid, valid]).validate() }
    }
    @Test func retrospectiveUnknownAndMissingUsageRemainObservations() throws {
        let item = try WorkflowRetrospectiveEvidence(id: "usage:1", kind: .usage, sourceIDs: ["attempt:1"],
            title: "사용량 미확인", value: ["coverage": "unknown"])
        let record = sample([item], state: .unknown, issues: [.init(sourceID: "attempt:1", message: "원래 호출 조회 실패")])
        try record.validate()
        #expect(record.workflowState == .unknown)
        #expect(record.issues.count == 1)
        #expect(!item.body.contains("inputTokens"))
    }
    private func sample(_ items: [WorkflowRetrospectiveEvidence], state: WorkflowState = .failed,
                        issues: [WorkflowRetrospectiveIssue] = []) -> WorkflowRetrospectiveRecord {
        .init(capture: .init(workflowID: UUID(), expectedRevision: 3), projectID: UUID(), goal: "합성 회고",
            workflowState: state, capturedAt: Date(), sourceDigest: WorkflowDigest.hash(Data("source".utf8)), evidence: items, issues: issues)
    }
}
