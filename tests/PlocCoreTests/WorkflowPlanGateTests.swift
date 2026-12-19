import Foundation
import Testing
@testable import PlocCore

struct WorkflowPlanGateTests {
    @Test func workflowPlanApprovalRequiresCurrentReview() throws {
        let f = try PlanGateFixture()
        #expect(throws: (any Error).self) { try f.gate(review: .some(nil)).approval(workflowRevision: 4) }
        let request = try f.gate().approval(workflowRevision: 4)
        #expect(request.planID == f.plan.id && request.workflowRevision == 4)
        let digest = try f.review.digest
        #expect(request.reviewDigest == digest)
    }
    @Test func workflowPlanChangeInvalidatesReview() throws {
        let f = try PlanGateFixture()
        let changed = try WorkflowPlanVersion(workflowID: f.plan.workflowID, version: 2, steps: f.plan.steps)
        #expect(throws: (any Error).self) { try f.gate(plan: changed).approval(workflowRevision: 4) }
    }
    @Test func workflowInstructionVersionChangeInvalidatesPlanReview() throws {
        let f = try PlanGateFixture()
        for binding in [
            WorkflowReviewBinding(planHash: f.plan.digest, baseOID: String(repeating: "c", count: 40), instructionVersion: 1, testConfigurationVersion: 1, manifestDigest: f.hash),
            WorkflowReviewBinding(planHash: f.plan.digest, baseOID: f.base, instructionVersion: 2, testConfigurationVersion: 1, manifestDigest: f.hash),
            WorkflowReviewBinding(planHash: f.plan.digest, baseOID: f.base, instructionVersion: 1, testConfigurationVersion: 2, manifestDigest: f.hash),
            WorkflowReviewBinding(planHash: f.plan.digest, baseOID: f.base, instructionVersion: 1, testConfigurationVersion: 1, manifestDigest: String(repeating: "d", count: 64))
        ] { #expect(throws: (any Error).self) { try f.gate(binding: binding).approval(workflowRevision: 4) } }
    }
    @Test func workflowReviewFailureNeverPassesGate() throws {
        let f = try PlanGateFixture()
        #expect(throws: (any Error).self) { try f.gate(readOnly: false).approval(workflowRevision: 4) }
        #expect(throws: (any Error).self) { try f.gate(complete: false).approval(workflowRevision: 4) }
        let partial = WorkflowReviewResult(schemaVersion: 1, binding: f.binding, coverage: .init(complete: false, omissions: ["plan"]), findings: [], verdict: .accept)
        #expect(throws: (any Error).self) { try f.gate(review: partial).approval(workflowRevision: 4) }
    }
    @Test func workflowDissentOnBlockingFindingRequiresHuman() throws {
        let f = try PlanGateFixture()
        let review = WorkflowReviewResult(schemaVersion: 1, binding: f.binding, coverage: .init(complete: true, omissions: []), findings: [
            .init(id: "risk", severity: .blocking, location: "step 1", evidence: "scope", impact: "write", suggestion: "narrow")
        ], verdict: .revise)
        for actor in [WorkflowReviewDisposition.Actor.agent, .human] {
            let decision = try WorkflowReviewDisposition(findingID: "risk", reviewDigest: review.digest, action: .rejected, decidedBy: actor, reason: "대조한 근거")
            if actor == .human { _ = try f.gate(review: review, dispositions: [decision]).approval(workflowRevision: 4) }
            else { #expect(throws: (any Error).self) { try f.gate(review: review, dispositions: [decision]).approval(workflowRevision: 4) } }
        }
    }
}

private struct PlanGateFixture {
    let plan: WorkflowPlanVersion
    let hash = String(repeating: "a", count: 64), base = String(repeating: "b", count: 40)
    init() throws { plan = try .init(workflowID: UUID(), version: 1, steps: [.init(role: .implementation, allowedPaths: ["src"], validationIDs: ["test"])]) }
    var binding: WorkflowReviewBinding { .init(planHash: plan.digest, baseOID: base, instructionVersion: 1, testConfigurationVersion: 1, manifestDigest: hash) }
    var review: WorkflowReviewResult { .init(schemaVersion: 1, binding: binding, coverage: .init(complete: true, omissions: []), findings: [], verdict: .accept) }
    func gate(plan: WorkflowPlanVersion? = nil, binding: WorkflowReviewBinding? = nil, review: WorkflowReviewResult?? = nil,
              readOnly: Bool = true, complete: Bool = true, dispositions: [WorkflowReviewDisposition] = []) -> WorkflowPlanGate {
        .init(plan: plan ?? self.plan, binding: binding ?? self.binding, review: review ?? self.review,
              scopeDigest: hash, readOnlyVerified: readOnly, inputComplete: complete, dispositions: dispositions)
    }
}
