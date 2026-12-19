import Foundation
import PlocCore
import Testing
@testable import PlocRuntime

struct WorkflowFailureFollowUpTests {
    @Test(arguments: ["pass", "fail", "timeout"])
    func workflowFailureEvidenceIsBoundToOriginalCandidateAndFinishedJournal(mode: String) async throws {
        let f = try await E2EFixture.make(mode: mode); defer { f.remove() }
        let unrun = try await f.runner.e2eStatus(f.merge.intent, store: f.store)
        await #expect(throws: (any Error).self) {
            try await f.runner.e2eFailureEvidence(f.merge.intent, expected: unrun, store: f.store)
        }
        let result = try await f.grant {
            try await f.runner.runE2E(f.merge, artifacts: f.base.base.base.artifacts, store: f.store)
        }
        if mode == "pass" {
            #expect(!result.canCreateFailureFollowUp)
            await #expect(throws: (any Error).self) {
                try await f.runner.e2eFailureEvidence(f.merge.intent, expected: result, store: f.store)
            }
        } else {
            #expect(result.canCreateFailureFollowUp)
            let evidence = try await f.runner.e2eFailureEvidence(f.merge.intent, expected: result, store: f.store)
            let restored = try await f.runner.e2eFailureEvidence(f.merge.intent,
                expected: f.runner.e2eStatus(f.merge.intent, store: f.store), store: f.store)
            #expect(evidence.origin == restored.origin)
            #expect(evidence.origin.candidateOID == f.merge.intent.candidate.commitOID)
            #expect(Set(evidence.origin.artifactIDs) == Set(f.merge.intent.candidate.artifactIDs))
            #expect(evidence.origin.sourceWorkflowID == f.merge.intent.dispatch.workflowID)
            #expect(evidence.origin.reviewAttemptID == f.merge.intent.dispatch.attempt.id)
            let wrong = WorkflowE2ESnapshot(mergeID: UUID(), candidateOID: result.candidateOID, state: result.state,
                targetPreserved: result.targetPreserved, command: result.command, commands: result.commands,
                failure: result.failure, worktree: result.worktree)
            await #expect(throws: WorkflowError.conflict) {
                try await f.runner.e2eFailureEvidence(f.merge.intent, expected: wrong, store: f.store)
            }
            let intent = try RuntimeStoragePolicy.read(WorkflowE2EIntent.self, at: WorkflowE2EIntent.file(f.merge.intent, root: f.root))
            let original = try WorkflowE2EJournal.read(intent)
            var incomplete = original; incomplete.commands[incomplete.commands.count - 1].terminationConfirmed = false
            try incomplete.save(intent)
            let unknown = try await f.runner.e2eStatus(f.merge.intent, store: f.store)
            #expect(unknown.state == .incomplete && !unknown.canCreateFailureFollowUp)
            await #expect(throws: (any Error).self) {
                try await f.runner.e2eFailureEvidence(f.merge.intent, expected: unknown, store: f.store)
            }
            await #expect(throws: WorkflowError.conflict) {
                try await f.runner.e2eFailureEvidence(f.merge.intent, expected: result, store: f.store)
            }
            try original.save(intent)
        }
        #expect(try await f.base.base.base.git.git(["rev-parse", "HEAD"]) == f.merge.intent.candidate.commitOID)
        await f.base.runtime.shutdown()
    }
}
