import Foundation
import Testing
@testable import PlocCore

struct WorkflowImprovementTests {
    @Test func workflowImprovementVersionSurvivesPlanningScopeRoundTrip() throws {
        let scope = WorkflowPlanningScope(baseOID: String(repeating: "a", count: 40),
            configurationDigest: WorkflowDigest.hash(Data("config".utf8)), instructionVersion: 2,
            testConfigurationVersion: 1, instructions: [.init(id: "mandatory", version: 1, text: "권한 유지")],
            allowedPaths: ["src"], validationIDs: ["test"])
        var json = try #require(JSONSerialization.jsonObject(with: WorkflowDigest.encode(scope)) as? [String: Any])
        json["improvementVersion"] = 1
        let restored = try JSONDecoder().decode(WorkflowPlanningScope.self, from: JSONSerialization.data(withJSONObject: json))
        let encoded = try #require(JSONSerialization.jsonObject(with: WorkflowDigest.encode(restored)) as? [String: Any])
        #expect(encoded["improvementVersion"] as? Int == 1)
    }
    @Test func improvementPreservesMandatoryRulesAndFreezesOldVersion() throws {
        let evidence = try WorkflowRetrospectiveEvidence(id: "e1", kind: .result, sourceIDs: ["s1"], title: "결과", value: ["state": "failed"])
        let record = WorkflowRetrospectiveRecord(capture: .init(workflowID: UUID(), expectedRevision: 0), projectID: UUID(),
            goal: "목표", workflowState: .failed, capturedAt: Date(), sourceDigest: WorkflowDigest.hash(Data("source".utf8)), evidence: [evidence], issues: [])
        let proposal = try WorkflowImprovementProposal(record: record, evidenceID: evidence.id, text: "검증 근거 확인", reason: "실패 관측")
        var history = try WorkflowImprovementHistory(projectID: record.projectID)
        let base = WorkflowPlanningScope(baseOID: String(repeating: "a", count: 40), configurationDigest: WorkflowDigest.hash(Data("config".utf8)),
            instructionVersion: 1, testConfigurationVersion: 1, instructions: [.init(id: "mandatory", version: 1, text: "권한 유지")], allowedPaths: ["src"], validationIDs: ["test"])
        try history.append(.init(command: .init(projectID: record.projectID, expectedRevision: 0, action: .propose(proposal))))
        let frozen = try history.scope(base, version: 0)
        try history.append(.init(command: .init(projectID: record.projectID, expectedRevision: 1, action: .decide(proposal.id, .deferred))))
        #expect(history.applied.isEmpty)
        try history.append(.init(command: .init(projectID: record.projectID, expectedRevision: 2, action: .decide(proposal.id, .applied))))
        #expect(try history.scope(base, version: nil) == base)
        #expect(try history.scope(base, version: 0) == frozen)
        let next = try history.scope(base, version: 1)
        #expect(next.instructions.first == base.instructions.first)
        #expect(next.instructions.last?.text.contains(proposal.text) == true)
        #expect(next.allowedPaths == base.allowedPaths && next.validationIDs == base.validationIDs && next.reviewEnabled == base.reviewEnabled)
        #expect(throws: (any Error).self) { try history.scope(base, version: 2) }
        #expect(throws: (any Error).self) { try history.append(.init(command: .init(projectID: record.projectID, expectedRevision: 3, action: .decide(proposal.id, .excluded)))) }
        #expect(throws: (any Error).self) { try WorkflowImprovementProposal(record: record, evidenceID: "foreign", text: "절차", reason: "이유") }
        #expect(throws: (any Error).self) { try WorkflowImprovementProposal(record: record, evidenceID: evidence.id, text: " ", reason: "이유") }
    }

}
