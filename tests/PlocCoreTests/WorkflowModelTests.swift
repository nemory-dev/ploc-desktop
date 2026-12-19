import Foundation
import Testing
@testable import PlocCore

struct WorkflowModelTests {
    @Test func workflowSyntheticRegistrationMustBeExplicit() {
        #expect(!WorkflowProject(repositoryIdentity: "selected", targetRef: "refs/heads/main").isSynthetic)
    }

    @Test func workflowRejectsInvalidReferences() throws {
        let project = WorkflowProject(repositoryIdentity: "synthetic-repo", targetRef: "refs/heads/main")
        let step = WorkflowStep(role: .implementation, dependencies: [UUID()], allowedPaths: ["Sources"], validationIDs: ["unit"])
        let plan = try WorkflowPlanVersion(workflowID: UUID(), version: 1, steps: [step])
        var record = WorkflowRecord(projectID: project.id, goal: "Synthetic goal")
        record.plans = [plan]
        #expect(throws: WorkflowError.invalidReference) { try record.validate(project: project) }
        record.plans = [try WorkflowPlanVersion(workflowID: record.id, version: 1, steps: [step])]
        #expect(throws: WorkflowError.invalidReference) { try record.validate(project: project) }
        record.plans = []
        record.attempts = [WorkflowAttempt(stepID: UUID(), planID: UUID(), provider: .codex, role: .implementation)]
        #expect(throws: WorkflowError.invalidReference) { try record.validate(project: project) }
    }

    @Test func workflowPlanDigestBindsContentAndRejectsTampering() throws {
        let id = UUID(), workflow = UUID(), step = WorkflowStep(role: .planning, allowedPaths: ["docs"], validationIDs: ["contract"])
        let first = try WorkflowPlanVersion(id: id, workflowID: workflow, version: 1, steps: [step])
        let same = try WorkflowPlanVersion(id: id, workflowID: workflow, version: 1, steps: [step])
        #expect(first.digest == same.digest)
        let bytes = try JSONEncoder().encode(first)
        let changed = Data(String(decoding: bytes, as: UTF8.self).replacingOccurrences(of: "docs", with: "src").utf8)
        let decoded = try JSONDecoder().decode(WorkflowPlanVersion.self, from: changed)
        #expect(throws: WorkflowError.invalidDigest) { try decoded.validate() }
    }

    @Test func workflowTransitionsRequireRevisionAndAllowedState() throws {
        var record = WorkflowRecord(projectID: UUID(), goal: "goal")
        #expect(throws: WorkflowError.conflict) { try record.transition(to: .planning, expectedRevision: 1) }
        #expect(throws: WorkflowError.invalidTransition) { try record.transition(to: .completed, expectedRevision: 0) }
        try record.transition(to: .planning, expectedRevision: 0)
        #expect(record.revision == 1)
        #expect(record.state == .planning)
    }

    @Test func workflowPolicyAndEmptyScopeFailClosed() throws {
        #expect(throws: WorkflowError.invalidPolicy) { try WorkflowPolicy(codexLimit: 3).validate() }
        #expect(throws: WorkflowError.invalidPolicy) { try WorkflowPolicy(attemptTimeoutSeconds: 3_601).validate() }
        #expect(throws: WorkflowError.invalidPolicy) { try WorkflowPolicy(maxRetries: -1).validate() }
        let invalid = WorkflowStep(role: .implementation, allowedPaths: ["../outside"], validationIDs: [])
        #expect(throws: WorkflowError.invalidValue) { try invalid.validate() }
        #expect(WorkflowPolicy().codexLimit == 2)
        #expect(WorkflowPolicy().claudeLimit == 1)
    }

    @Test func workflowAcceptedNotDispatchedRequiresHistoryAndChildExit() throws {
        var evidence = WorkflowRecoveryEvidence()
        evidence.journalIdentityMatches = true
        evidence.historyComplete = true
        evidence.receiptMatches = true
        evidence.dispatch = .notReached
        #expect(evidence.decision == .acceptedNotDispatched)
        #expect(evidence.holdsProviderSlot)
        evidence.child = .exited
        #expect(!evidence.holdsProviderSlot)
        evidence.historyComplete = false
        #expect(evidence.decision == .undecidable)
        #expect(evidence.holdsProviderSlot)
    }

    @Test func workflowRestoredUnknownWithoutMilestoneStaysUndecidable() {
        var evidence = WorkflowRecoveryEvidence()
        evidence.journalIdentityMatches = true
        evidence.receiptMatches = true
        evidence.child = .exited
        #expect(evidence.decision == .undecidable)
        #expect(evidence.holdsProviderSlot)
        evidence.receiptMatches = false
        evidence.historyComplete = true
        evidence.submissionNeverStarted = true
        evidence.noSubmissionInFlight = true
        #expect(evidence.decision == .notSubmitted)
        evidence.submissionNeverStarted = false
        #expect(evidence.decision == .undecidable)
    }

    @Test func workflowPreparedIntentCannotReleaseSlotWithoutJournalEvidence() {
        var intent = WorkflowCommandIntent(workflowID: UUID(), payload: Data("prepared".utf8))
        #expect(intent.recovery == .undecidable)
        #expect(intent.holdsProviderSlot)
        var evidence = WorkflowRecoveryEvidence()
        evidence.journalIdentityMatches = true; evidence.historyComplete = true
        evidence.submissionNeverStarted = true; evidence.noSubmissionInFlight = true; evidence.child = .neverCreated
        intent.evidence = evidence
        #expect(intent.recovery == .notSubmitted && !intent.holdsProviderSlot)
    }

    @Test func workflowRuntimeNonSubmissionKeepsSchemaOneAndDriverBoundary() throws {
        var evidence = WorkflowRecoveryEvidence()
        let old = try JSONDecoder().decode(WorkflowRecoveryEvidence.self, from: JSONEncoder().encode(evidence))
        #expect(old.runtimeSubmissionNeverStarted == nil && old.holdsProviderSlot)
        evidence.runtimeSubmissionNeverStarted = true
        #expect(evidence.holdsProviderSlot)
        evidence.journalIdentityMatches = true; evidence.historyComplete = true; evidence.child = .neverCreated
        #expect(evidence.holdsProviderSlot)
        evidence.noSubmissionInFlight = true
        #expect(evidence.decision == .notSubmitted && !evidence.submissionNeverStarted)
        #expect(try JSONDecoder().decode(WorkflowRecoveryEvidence.self, from: JSONEncoder().encode(evidence)) == evidence)
    }

    @Test func workflowExitIsNotValidationAndRequestUnknownSurvivesCoding() throws {
        let request = WorkflowRequest(workflowID: UUID(), kind: .planApproval, targetDigest: WorkflowDigest.hash(Data()), state: .unknown)
        #expect(try JSONDecoder().decode(WorkflowRequest.self, from: JSONEncoder().encode(request)).state == .unknown)
        let evidence = WorkflowValidationEvidence(attemptID: UUID(), targetDigest: WorkflowDigest.hash(Data()),
            validationID: "unit", source: .synthetic, exitCode: 0, timedOut: true)
        #expect(!evidence.passed)
        #expect(WorkflowRecoveryDecision.acceptedNotDispatched.rawValue == "acceptedNotDispatched")
    }
}
