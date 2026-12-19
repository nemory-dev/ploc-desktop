import Foundation
import Testing
@testable import PlocCore

struct WorkflowPlanReviewEvidenceTests {
    @Test func planApprovalDoesNotFabricateCodeValidationAndLegacyEncodingIsUnchanged() throws {
        let id = UUID(), digest = String(repeating: "a", count: 64)
        let artifact = WorkflowArtifactReference(id: id, attemptID: id, digest: digest, parentArtifactIDs: [], source: .synthetic)
        let reservation = WorkflowReservation(attemptID: id, inputArtifactIDs: [], scheduledAt: Date(), deadline: Date().addingTimeInterval(10), ordinal: 1)
        let legacy = WorkflowStepResult(attemptID: id, artifact: artifact, validations: [])
        let encoded = try WorkflowDigest.encode(legacy)
        #expect(!String(decoding: encoded, as: UTF8.self).contains("planReview"))
        #expect(try WorkflowDigest.encode(JSONDecoder().decode(WorkflowStepResult.self, from: encoded)) == encoded)
        let plan = WorkflowStep(role: .review, allowedPaths: ["src"], validationIDs: ["code-test"])
        #expect(!legacy.satisfies(plan, reservation: reservation))
        let binding = WorkflowReviewBinding(planHash: digest, baseOID: String(repeating: "b", count: 40),
            instructionVersion: 1, testConfigurationVersion: 1, manifestDigest: digest)
        let result = WorkflowStepResult(attemptID: id, artifact: artifact, validations: [],
            planReview: .init(binding: binding, reviewDigest: digest, artifactDigest: digest))
        #expect(result.satisfies(plan, reservation: reservation))
        #expect(!result.satisfies(.init(role: .implementation, allowedPaths: ["src"], validationIDs: ["code-test"]), reservation: reservation))
        let candidate = WorkflowReviewBinding(planHash: digest, baseOID: binding.baseOID, instructionVersion: 1,
            testConfigurationVersion: 1, manifestDigest: digest, candidateOID: binding.baseOID, targetExpectedOID: binding.baseOID)
        #expect(!WorkflowStepResult(attemptID: id, artifact: artifact, validations: [],
            planReview: .init(binding: candidate, reviewDigest: digest, artifactDigest: digest)).satisfies(plan, reservation: reservation))
    }
}
