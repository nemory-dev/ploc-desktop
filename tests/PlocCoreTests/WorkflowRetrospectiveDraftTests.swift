import Foundation
import Testing
@testable import PlocCore

struct WorkflowRetrospectiveDraftTests {
    @Test func draftSeparatesObservationsFromHypothesesAndBindsExactEvidence() throws {
        let (record, request, draft) = try sample()
        try draft.validate(request: request, record: record)
        #expect(draft.observations.count == 1 && draft.hypotheses.count == 1)
        #expect(try JSONDecoder().decode(WorkflowRetrospectiveDraft.self, from: WorkflowDigest.encode(draft)) == draft)
    }
    @Test(arguments: ["foreign-id", "wrong-hash", "invented-quote", "missing-citation", "foreign-observation", "foreign-request", "foreign-record"])
    func draftRejectsUnverifiableCitationsAndScope(kind: String) throws {
        let (record, request, draft) = try sample()
        var object = try #require(JSONSerialization.jsonObject(with: WorkflowDigest.encode(draft)) as? [String: Any])
        var observations = try #require(object["observations"] as? [[String: Any]])
        var citations = try #require(observations[0]["citations"] as? [[String: Any]])
        switch kind {
        case "foreign-id": citations[0]["evidenceID"] = "other-task"
        case "wrong-hash": citations[0]["digest"] = String(repeating: "0", count: 64)
        case "invented-quote": citations[0]["quote"] = "검증 통과"
        case "missing-citation": citations = []
        case "foreign-observation":
            var hypotheses = try #require(object["hypotheses"] as? [[String: Any]])
            hypotheses[0]["observationIDs"] = ["other-observation"]; object["hypotheses"] = hypotheses
        case "foreign-request": object["requestID"] = UUID().uuidString
        default: object["recordDigest"] = String(repeating: "0", count: 64)
        }
        observations[0]["citations"] = citations; object["observations"] = observations
        let changed = try JSONDecoder().decode(WorkflowRetrospectiveDraft.self, from: JSONSerialization.data(withJSONObject: object))
        #expect(throws: (any Error).self) { try changed.validate(request: request, record: record) }
    }
    @Test func retrospectiveContextPreservesHistoricalEvidenceAndRequestIdentity() throws {
        let (record, request, _) = try sample()
        let call = WorkflowRetrospectiveCall(request: request, workflowID: record.capture.workflowID, projectID: record.projectID, startedAt: Date())
        let packet = try call.context(record: record)
        #expect(packet.manifest.role == .retrospective && packet.manifest.attemptID == request.id)
        let digest = try record.digest
        #expect(packet.manifest.planDigest == digest)
        let saved = try #require(packet.inputs.first { $0.id == "retrospective-evidence" })
        #expect(try JSONDecoder().decode(WorkflowRetrospectiveRecord.self, from: Data(saved.text.utf8)) == record)
        #expect(call.resolution == nil)
    }
    private func sample() throws -> (WorkflowRetrospectiveRecord, WorkflowRetrospectiveDraftRequest, WorkflowRetrospectiveDraft) {
        let evidence = try WorkflowRetrospectiveEvidence(id: "result:1", kind: .result, sourceIDs: ["attempt:1"], title: "실패 결과", value: ["outcome": "failed"])
        let record = WorkflowRetrospectiveRecord(capture: .init(workflowID: UUID(), expectedRevision: 3), projectID: UUID(), goal: "합성 회고",
            workflowState: .failed, capturedAt: Date(), sourceDigest: WorkflowDigest.hash(Data("source".utf8)), evidence: [evidence], issues: [])
        let request = try WorkflowRetrospectiveDraftRequest(record: record)
        let draft = WorkflowRetrospectiveDraft(requestID: request.id, recordDigest: request.recordDigest,
            observations: [.init(id: "o1", text: "실패 결과가 기록되었다.", citations: [.init(evidenceID: evidence.id, digest: evidence.digest, quote: "failed")])],
            hypotheses: [.init(id: "h1", text: "실패 원인은 추가 조사가 필요하다.", observationIDs: ["o1"])], limitations: ["원인을 확정하지 않는다."])
        return (record, request, draft)
    }
}
