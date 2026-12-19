import Foundation
import Testing
@testable import PlocCore

struct WorkflowRetrospectiveSelectionTests {
    @Test func explicitSelectionPreservesWholeRecordIdentityAndListsEveryOmission() throws {
        let record = try sample(), original = try WorkflowDigest.encode(record)
        let request = try selected(record, ids: ["small"])
        let call = WorkflowRetrospectiveCall(request: request, workflowID: record.capture.workflowID,
            projectID: record.projectID, startedAt: Date())
        let packet = try call.context(record: record)
        #expect(try packet.validatedPrompt().utf8.count <= 32_768)
        let digest = try record.digest
        #expect(packet.manifest.planDigest == digest)
        #expect(packet.manifest.instructionVersion == 2)
        let input = try #require(packet.inputs.first { $0.id == "retrospective-evidence" })
        let object = try #require(JSONSerialization.jsonObject(with: Data(input.text.utf8)) as? [String: Any])
        #expect(object["recordDigest"] as? String == request.recordDigest)
        #expect(object["omittedEvidenceIDs"] as? [String] == ["large"])
        #expect(object["totalEvidenceCount"] as? Int == 2)
        let items = try #require(object["evidence"] as? [[String: Any]])
        #expect(items.count == 1 && items[0]["body"] as? String == record.evidence[1].body)
        #expect(items[0]["digest"] as? String == record.evidence[1].digest)
        #expect(try WorkflowDigest.encode(record) == original)
        #expect(call.deadline == call.startedAt.addingTimeInterval(600))
    }

    @Test(arguments: [[], ["unknown"], ["small", "small"], ["small", "large"]])
    func selectionRejectsEmptyForeignDuplicateOrUnsortedIDs(ids: [String]) throws {
        let record = try sample()
        #expect(throws: (any Error).self) { try selected(record, ids: ids).validate(record: record) }
    }

    @Test func selectedOversizeEvidenceStillFailsAndLegacyEncodingIsUnchanged() throws {
        let record = try sample()
        for request in [try WorkflowRetrospectiveDraftRequest(record: record), try selected(record, ids: ["large"])] {
            let call = WorkflowRetrospectiveCall(request: request, workflowID: record.capture.workflowID,
                projectID: record.projectID, startedAt: Date())
            #expect(throws: WorkflowError.invalidValue) { try call.context(record: record) }
        }
        let request = try WorkflowRetrospectiveDraftRequest(record: record)
        let object = try #require(JSONSerialization.jsonObject(with: WorkflowDigest.encode(request)) as? [String: Any])
        #expect(object["selectedEvidenceIDs"] == nil)
        #expect(try JSONDecoder().decode(WorkflowRetrospectiveDraftRequest.self, from: WorkflowDigest.encode(request)) == request)
    }

    @Test func selectedDraftCannotCiteUndeliveredEvidenceOrOmitCoverageNotice() throws {
        let record = try sample(), request = try selected(record, ids: ["small"])
        let item = record.evidence[0]
        let notice = try #require(try request.coverageNotice(record: record))
        let draft = WorkflowRetrospectiveDraft(requestID: request.id, recordDigest: request.recordDigest,
            observations: [.init(id: "o1", text: "원문에서 본 관찰", citations: [.init(evidenceID: item.id, digest: item.digest, quote: "가")])],
            hypotheses: [], limitations: [notice])
        #expect(throws: (any Error).self) { try draft.validate(request: request, record: record) }
        let selectedItem = record.evidence[1]
        let missingNotice = WorkflowRetrospectiveDraft(requestID: request.id, recordDigest: request.recordDigest,
            observations: [.init(id: "o1", text: "실패 기록", citations: [.init(evidenceID: selectedItem.id, digest: selectedItem.digest, quote: "failed")])],
            hypotheses: [], limitations: [])
        #expect(throws: (any Error).self) { try missingNotice.validate(request: request, record: record) }
        let valid = WorkflowRetrospectiveDraft(requestID: request.id, recordDigest: request.recordDigest,
            observations: missingNotice.observations, hypotheses: [], limitations: [notice])
        try valid.validate(request: request, record: record)
    }

    @Test(arguments: ["omissions", "issues"])
    func selectionNeverTruncatesOversizedOmissionInventoryOrCollectionIssues(kind: String) throws {
        let original = try sample()
        var evidence = [original.evidence[1]], issues: [WorkflowRetrospectiveIssue] = []
        if kind == "omissions" {
            for index in 0..<200 {
                let id = "\(index)-" + String(repeating: "x", count: 240)
                evidence.append(try .init(id: id, kind: .history, sourceIDs: [id], title: "보존 근거", value: ["value": index]))
            }
        } else {
            issues = (0..<4).map { .init(sourceID: "issue-\($0)", message: String(repeating: "가", count: 4_000)) }
        }
        let record = WorkflowRetrospectiveRecord(capture: original.capture, projectID: original.projectID, goal: original.goal,
            workflowState: original.workflowState, capturedAt: original.capturedAt, sourceDigest: original.sourceDigest,
            evidence: evidence, issues: issues)
        try record.validate()
        let request = try WorkflowRetrospectiveDraftRequest(record: record, selectedEvidenceIDs: ["small"])
        let call = WorkflowRetrospectiveCall(request: request, workflowID: record.capture.workflowID,
            projectID: record.projectID, startedAt: Date())
        #expect(throws: WorkflowError.invalidValue) { try call.context(record: record) }
    }

    private func selected(_ record: WorkflowRetrospectiveRecord, ids: [String]) throws -> WorkflowRetrospectiveDraftRequest {
        var object = try #require(JSONSerialization.jsonObject(with: WorkflowDigest.encode(WorkflowRetrospectiveDraftRequest(record: record))) as? [String: Any])
        object["selectedEvidenceIDs"] = ids
        return try JSONDecoder().decode(WorkflowRetrospectiveDraftRequest.self, from: JSONSerialization.data(withJSONObject: object))
    }
    private func sample() throws -> WorkflowRetrospectiveRecord {
        try .init(capture: .init(workflowID: UUID(), expectedRevision: 1), projectID: UUID(), goal: "전체 원기록의 명시 입력 선택",
            workflowState: .failed, capturedAt: Date(), sourceDigest: WorkflowDigest.hash(Data("source".utf8)),
            evidence: [.init(id: "large", kind: .history, sourceIDs: ["original-large"], title: "큰 원문", value: String(repeating: "가", count: 14_000)),
                       .init(id: "small", kind: .result, sourceIDs: ["original-small"], title: "결과", value: ["outcome": "failed"])],
            issues: [.init(sourceID: "usage", message: "사용량 미확인")])
    }
}
