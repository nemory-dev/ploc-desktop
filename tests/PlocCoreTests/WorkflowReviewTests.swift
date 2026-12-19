import Foundation
import Testing
@testable import PlocCore

struct WorkflowReviewTests {
    @Test func reviewRequiresExactBindingCompleteCoverageAndValidation() throws {
        let f = WorkflowReviewFixture()
        #expect(try f.gate().isEmpty)
        #expect(try f.gate(validations: []).contains(.validationFailed))
        #expect(try f.gate(validations: [f.validation, f.validation]).contains(.validationFailed))
        #expect(try f.gate(readOnlyVerified: false).contains(.readOnlyUnverified))
        #expect(try f.gate(inputComplete: false).contains(.incompleteInput))
        let foreign = WorkflowValidationEvidence(attemptID: UUID(), targetDigest: f.target, validationID: "test", source: .synthetic, exitCode: 0, timedOut: false)
        #expect(try f.gate(validations: [foreign]).contains(.validationFailed))
        let failed = WorkflowValidationEvidence(attemptID: f.attemptID, targetDigest: f.target, validationID: "test", source: .synthetic, exitCode: 1, timedOut: false)
        #expect(try f.gate(validations: [failed]).contains(.validationFailed))
        let partial = try f.review(coverage: .init(complete: false, omissions: ["diff"]))
        #expect(try f.gate(review: partial).contains(.incompleteInput))
        let stale = try f.review(binding: .init(planHash: f.target, baseOID: String(repeating: "b", count: 40), instructionVersion: 2,
            testConfigurationVersion: 1, manifestDigest: f.target))
        #expect(try f.gate(review: stale).contains(.bindingMismatch))
    }

    @Test func reviewBlockingFindingNeedsHumanRejectionOrFreshReview() throws {
        let f = WorkflowReviewFixture()
        let finding = WorkflowReviewFinding(id: "one", severity: .high, location: "src/file:1", evidence: "missing check", impact: "unsafe write", suggestion: "validate")
        let review = try f.review(findings: [finding], verdict: .revise)
        #expect(try f.gate(review: review).contains(.unresolvedFinding))
        let applied = try WorkflowReviewDisposition(findingID: "one", reviewDigest: review.digest, action: .applied, decidedBy: .agent, reason: "fixed")
        #expect(try f.gate(review: review, dispositions: [applied]).contains(.unresolvedFinding))
        let rejected = try WorkflowReviewDisposition(findingID: "one", reviewDigest: review.digest, action: .rejected, decidedBy: .human, reason: "verified false positive")
        #expect(try f.gate(review: review, dispositions: [rejected]).isEmpty)
        let changed = WorkflowReviewFinding(id: "one", severity: .high, location: "src/file:2", evidence: "new independent bug",
            impact: "data loss", suggestion: "new fix")
        #expect(try f.gate(review: f.review(findings: [changed], verdict: .revise), dispositions: [rejected]).contains(.unresolvedFinding))
        let agentRejection = try WorkflowReviewDisposition(findingID: "one", reviewDigest: review.digest, action: .rejected, decidedBy: .agent, reason: "disagree")
        #expect(try f.gate(review: review, dispositions: [agentRejection]).contains(.unresolvedFinding))
    }

    @Test func reviewRejectsMalformedOrPartialNormalizedSchema() throws {
        let f = WorkflowReviewFixture()
        let review = try f.review()
        var json = try #require(JSONSerialization.jsonObject(with: WorkflowDigest.encode(review)) as? [String: Any])
        json.removeValue(forKey: "findings")
        #expect(throws: (any Error).self) { try WorkflowReviewResult.decode(JSONSerialization.data(withJSONObject: json)) }
        json["findings"] = []; json["schemaVersion"] = 2
        #expect(throws: (any Error).self) { try WorkflowReviewResult.decode(JSONSerialization.data(withJSONObject: json)) }
        #expect(throws: (any Error).self) { try WorkflowReviewResult.decode(Data("accept".utf8)) }
        #expect(throws: (any Error).self) {
            try WorkflowReviewBinding(planHash: f.target, baseOID: "main", instructionVersion: 1, testConfigurationVersion: 1,
                manifestDigest: f.target).validate()
        }
        #expect(throws: (any Error).self) {
            try WorkflowReviewBinding(planHash: f.target, baseOID: String(repeating: "b", count: 40), instructionVersion: 1,
                testConfigurationVersion: 1, manifestDigest: f.target, candidateOID: String(repeating: "c", count: 40)).validate()
        }
    }
}

private struct WorkflowReviewFixture {
    let attemptID = UUID()
    let target = String(repeating: "a", count: 64)
    var binding: WorkflowReviewBinding { .init(planHash: target, baseOID: String(repeating: "b", count: 40),
        instructionVersion: 1, testConfigurationVersion: 1, manifestDigest: target) }
    var validation: WorkflowValidationEvidence { .init(attemptID: attemptID, targetDigest: target, validationID: "test", source: .synthetic, exitCode: 0, timedOut: false) }
    func review(binding: WorkflowReviewBinding? = nil, coverage: WorkflowReviewCoverage = .init(complete: true, omissions: []),
                findings: [WorkflowReviewFinding] = [], verdict: WorkflowReviewVerdict = .accept) throws -> WorkflowReviewResult {
        try .decode(WorkflowDigest.encode(WorkflowReviewResult(schemaVersion: 1, binding: binding ?? self.binding,
            coverage: coverage, findings: findings, verdict: verdict)))
    }
    func gate(review: WorkflowReviewResult? = nil, validations: [WorkflowValidationEvidence]? = nil,
              dispositions: [WorkflowReviewDisposition] = [], readOnlyVerified: Bool = true, inputComplete: Bool = true) throws -> Set<WorkflowReviewBlocker> {
        try (review ?? self.review()).blockers(expected: binding, attemptID: attemptID, validationTargetDigest: target,
            requiredValidationIDs: ["test"], validations: validations ?? [validation], dispositions: dispositions,
            readOnlyVerified: readOnlyVerified, inputComplete: inputComplete)
    }
}
