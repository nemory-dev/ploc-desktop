import Foundation
import PlocCore
import Testing
@testable import PlocRuntime

struct WorkflowInitialDeliveryWorkspaceTests {
    @Test func initialDeliveryReopensBeforeAndAfterFirstApplication() async throws {
        let f = try await PlanningWorkspaceFixture.make(reviewStep: true); defer { f.git.remove() }
        var project = f.project
        project.e2eCommand = .init(id: "e2e", executable: project.commands[0].executable, timeout: 5)
        try RuntimeStoragePolicy.write(WorkflowWorkspaceLaunch(storageDirectory: f.storage, registrations: [], planningProjects: [project]), at: f.config)
        try await f.grant {
            var workspace = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.storage, syntheticConfiguration: f.config))
            do {
                let id = try await workspace.createWorkflow(projectID: project.id, goal: "최초 반영 전 만료")
                try await workspace.generatePlan(id, revision: 0)
                let approval = try await workspace.planApproval(id, dispositions: [])
                let dispatch = try #require(try await workspace.prepareApprovedPlan(approval).first)
                let preparation = try RuntimeStoragePolicy.read(WorkflowArtifactPreparation.self,
                    at: f.storage.appendingPathComponent("Workflows/v1/artifacts/preparation-\(dispatch.attempt.id).json"))
                try await CommandExecutionPolicy.$allowedTestExecutables.withValue(CommandExecutionPolicy.allowedTestExecutables.union([preparation.space.directory.appendingPathComponent("provider.py").path])) {
                    try await workspace.submitPrepared(dispatch)
                    let end = ContinuousClock.now.advanced(by: .seconds(20))
                    while ContinuousClock.now < end {
                        let snapshot = try await workspace.snapshot()
                        if snapshot.commands.count == 2 && snapshot.commands.allSatisfy({ $0.submissionStarted && !$0.holdsProviderSlot }) { break }
                        try await Task.sleep(for: .milliseconds(25))
                    }
                    let detail = try await workspace.inspect(id)
                    let request = try #require(detail.reviews.first?.request)
                    try await workspace.decide(request, id: UUID(), action: .approve, dispositions: [], reason: "원래 검토 승인")
                    await workspace.close()
                    let store = try WorkflowStore.open(storageDirectory: f.storage)
                    let deadline = try #require(try store.loadWorkflow(id).execution?.deadline)
                    let coordinator = try WorkflowCoordinator(store: store, driver: InitialDeliveryNoChildDriver())
                    _ = try await coordinator.pollRuntime(now: deadline.addingTimeInterval(1))
                    let original = try store.loadWorkflow(id)
                    store.close()
                    workspace = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.storage, syntheticConfiguration: f.config))
                    let expired = try await workspace.inspect(id)
                    #expect(expired.reviews.contains { $0.dispatch == request.dispatch && $0.recovery?.applied == true })
                    #expect(expired.delivery?.merge == nil)
                    let shown = try await workspace.initialDelivery(request.dispatch)
                    let merge = try await workspace.applyInitialDelivery(shown, reason: "별도 최초 반영", durationSeconds: 900)
                    #expect(merge.state == .applied && merge.intent.initialApproval != nil)
                    await workspace.close()
                    workspace = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.storage, syntheticConfiguration: f.config))
                    #expect(try await workspace.mergeStatus(request.dispatch) == merge)
                    await #expect(throws: (any Error).self) { try await workspace.runE2E(merge) }
                    let e2e = try await workspace.deliveryContinuation(merge)
                    _ = try await workspace.continueDelivery(e2e, reason: "E2E 별도 승인", durationSeconds: 900)
                    await workspace.close()
                    workspace = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.storage, syntheticConfiguration: f.config))
                    let result = try await workspace.inspect(id)
                    #expect(result.delivery?.state == .completed && result.workflow == original)
                    #expect(result.delivery?.merge?.intent.initialApproval == merge.intent.initialApproval)
                }
                await workspace.close()
            } catch { await workspace.close(); throw error }
        }
    }
}
private struct InitialDeliveryNoChildDriver: WorkflowObservationDriver {
    func start(_ dispatch: WorkflowDispatch) async throws -> WorkflowRecoveryEvidence { throw WorkflowError.invalidTransition }
    func interrupt(_ dispatch: WorkflowDispatch) async throws -> WorkflowRecoveryEvidence { throw WorkflowError.invalidTransition }
    func observe(_ dispatch: WorkflowDispatch) async throws -> WorkflowRecoveryEvidence { throw WorkflowError.invalidTransition }
}
