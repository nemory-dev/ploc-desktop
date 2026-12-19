import Foundation
import PlocCore
import Testing
@testable import PlocRuntime

struct WorkflowFailureFollowUpWorkspaceTests {
    @Test func workflowFailureFollowUpCreatesOneDraftAndRestoresWithoutExecution() async throws {
        let f = try await PlanningWorkspaceFixture.make(reviewStep: true); defer { f.git.remove() }
        var project = f.project
        try Data("#!/bin/sh\nif [ \"$1\" = e2e ]; then echo 'synthetic e2e failure'; exit 7; fi\nexit 0\n".utf8)
            .write(to: project.commands[0].executable)
        project.e2eCommand = .init(id: "e2e", executable: project.commands[0].executable, arguments: ["e2e"], timeout: 5)
        try RuntimeStoragePolicy.write(WorkflowWorkspaceLaunch(storageDirectory: f.storage, registrations: [], planningProjects: [project]), at: f.config)
        try await f.grant {
            try await CommandExecutionPolicy.$allowedTestExecutables.withValue(CommandExecutionPolicy.allowedTestExecutables.union([f.project.implementation.executable.path])) {
            var workspace = try await Self.open(f, project: project)
            do {
                let id = try await workspace.createWorkflow(projectID: project.id, goal: "실패 근거를 보존한 후속 작업")
                try await workspace.generatePlan(id, revision: 0)
                try await workspace.approvePlan(workspace.planApproval(id, dispositions: []))
                let deadline = ContinuousClock.now.advanced(by: .seconds(30))
                while ContinuousClock.now < deadline {
                    let value = try await workspace.snapshot()
                    if value.commands.count == 2 && value.commands.allSatisfy({ $0.submissionStarted && !$0.holdsProviderSlot }) { break }
                    try await Task.sleep(for: .milliseconds(25))
                }
                let detail = try await workspace.inspect(id)
                let review = try #require(detail.reviews.first?.request)
                try await workspace.decide(review, id: UUID(), action: .approve, dispositions: [], reason: "후속 실패 확인용 후보 승인")
                let preview = try await workspace.changes(review.dispatch)
                let merge = try await workspace.applyChanges(preview)
                let unrun = try await workspace.e2eStatus(merge.intent)
                await #expect(throws: (any Error).self) { try await workspace.createFailureFollowUp(merge.intent, evidence: unrun) }
                let failure = try await workspace.runE2E(merge)
                try #require(failure.state == .failed && failure.targetPreserved == true)
                let progress = try await workspace.inspect(id)
                #expect(progress.delivery?.merge == merge)
                #expect(progress.delivery?.e2e == failure)
                let index = try Data(contentsOf: f.git.repo.appendingPathComponent(".git/index"))
                let bytes = try Data(contentsOf: f.git.repo.appendingPathComponent("src/result.txt"))
                let draftID = try await workspace.createFailureFollowUp(merge.intent, evidence: failure)
                #expect(draftID != id)
                #expect(try await workspace.createFailureFollowUp(merge.intent, evidence: failure) == draftID)
                var snapshot = try await workspace.snapshot()
                let draft = try #require(snapshot.workflows.first { $0.id == draftID })
                #expect(snapshot.workflows.count == 2 && snapshot.commands.count == 2)
                #expect(draft.state == .draft && draft.plans.isEmpty && draft.attempts.isEmpty && draft.execution == nil)
                #expect(draft.planning?.scope.baseOID == merge.intent.candidate.commitOID)
                let origin = try #require(draft.failureOrigin)
                #expect(origin.sourceWorkflowID == id && origin.mergeID == merge.intent.id)
                #expect(Set(origin.artifactIDs) == Set(merge.intent.candidate.artifactIDs))
                await workspace.close()
                workspace = try await Self.open(f, project: project)
                #expect(try await workspace.createFailureFollowUp(merge.intent, evidence: failure) == draftID)
                snapshot = try await workspace.snapshot()
                #expect(snapshot.workflows.first { $0.id == draftID } == draft)
                #expect(snapshot.commands.count == 2)
                #expect(try await workspace.mergeStatus(review.dispatch)?.state == .applied)
                #expect(try await workspace.e2eStatus(merge.intent) == failure)
                let restoredProgress = try await workspace.inspect(id)
                #expect(restoredProgress.delivery?.merge?.state == .applied)
                #expect(restoredProgress.delivery?.e2e == failure)
                #expect(restoredProgress.delivery?.followUpID == draftID)
                #expect(try await f.git.git(["rev-parse", "HEAD"]) == merge.intent.candidate.commitOID)
                #expect(try Data(contentsOf: f.git.repo.appendingPathComponent(".git/index")) == index)
                #expect(try Data(contentsOf: f.git.repo.appendingPathComponent("src/result.txt")) == bytes)
                // The new draft uses the existing explicit planning flow, with fresh scope.
                try await workspace.generatePlan(draftID, revision: 0)
                let planned = try #require(try await workspace.snapshot().workflows.first { $0.id == draftID })
                #expect(planned.state == .awaitingPlanApproval && planned.attempts.isEmpty)
                #expect(planned.failureOrigin == origin)
                for call in planned.planning?.calls ?? [] {
                    #expect(try call.context().manifest.goal.contains(origin.fingerprint))
                    #expect(call.scope.baseOID == origin.candidateOID)
                }
                #expect(try await workspace.createFailureFollowUp(merge.intent, evidence: failure) == draftID)
                await workspace.close()
            } catch { await workspace.close(); throw error }
            }
        }
    }
    private static func open(_ f: PlanningWorkspaceFixture, project: WorkflowPlanningProject) async throws -> WorkflowWorkspace {
        try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.storage, syntheticConfiguration: f.config,
            checkpoint: { _ in }, decorateExecution: { base, registration in
                OwnerFixtureExecution(base: base, registration: registration, projects: [project])
            }))
    }
}
