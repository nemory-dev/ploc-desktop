import Foundation
import PlocCore
import Testing
@testable import PlocRuntime

extension WorkflowDeliveryContinuationTests {
    @Test func expiredContinuationReopensThroughRegisteredWorkspace() async throws {
        let f = try await PlanningWorkspaceFixture.make(reviewStep: true); defer { f.git.remove() }
        var project = f.project
        project.e2eCommand = .init(id: "e2e", executable: project.commands[0].executable, timeout: 5)
        try RuntimeStoragePolicy.write(WorkflowWorkspaceLaunch(storageDirectory: f.storage, registrations: [], planningProjects: [project]), at: f.config)
        try await f.grant {
            var workspace = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.storage, syntheticConfiguration: f.config))
            do {
                let id = try await workspace.createWorkflow(projectID: project.id, goal: "종료 확인과 새 실행 재개방")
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
                    try await workspace.decide(request, id: UUID(), action: .approve, dispositions: [], reason: "복구 전 승인")
                    let preview = try await workspace.changes(request.dispatch)
                    await #expect(throws: (any Error).self) {
                        try await workspace.applyChanges(preview, checkpoint: { point in
                            if case .commandSaved = point { throw WorkflowArtifactError.incomplete }
                        })
                    }
                    let unknown = try #require(try await workspace.mergeStatus(request.dispatch))
                    let recovery = try #require(try await workspace.deliveryRecoveries(unknown.intent).first)
                    try await workspace.confirmDeliveryTermination(unknown.intent, recovery: recovery,
                        confirmation: .init(processesStopped: true, note: "재개방 전 확인"))
                    await workspace.close()
                    workspace = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.storage, syntheticConfiguration: f.config))
                    let observed = try #require(try await workspace.mergeStatus(request.dispatch))
                    #expect(observed.state == .notApplied && observed.terminationReleases.count == 1)
                    let cancelled = try await workspace.cancelMerge(observed, reason: "새 승인")
                    await workspace.close()
                    // Advance the coordinator's clock only; the original persisted deadline is unchanged.
                    let store = try WorkflowStore.open(storageDirectory: f.storage)
                    let deadline = try #require(try store.loadWorkflow(id).execution?.deadline)
                    let coordinator = try WorkflowCoordinator(store: store, driver: ContinuationNoChildDriver())
                    let expired = try await coordinator.pollRuntime(now: deadline.addingTimeInterval(1))
                    #expect(expired.failures.isEmpty)
                    let original = try store.loadWorkflow(id)
                    store.close()
                    workspace = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.storage, syntheticConfiguration: f.config))
                    let application = try await workspace.deliveryContinuation(cancelled)
                    let merge = try await workspace.continueDelivery(application, reason: "새 반영 범위 확인", durationSeconds: 900)
                    await workspace.close()
                    workspace = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.storage, syntheticConfiguration: f.config))
                    #expect(try await workspace.mergeStatus(request.dispatch) == merge)
                    let e2eApproval = try await workspace.deliveryContinuation(merge)
                    _ = try await workspace.continueDelivery(e2eApproval, reason: "E2E 범위 별도 확인", durationSeconds: 900)
                    #expect(try await workspace.e2eStatus(merge.intent).state == .passed)
                    let root = f.storage.appendingPathComponent("Workflows/v1/execution/\(id)/runner")
                    let intent = try RuntimeStoragePolicy.read(WorkflowE2EIntent.self, at: WorkflowE2EIntent.file(merge.intent, root: root))
                    // Simulate a lost terminal record; this is not a real parent SIGKILL test.
                    var journal = try WorkflowE2EJournal.read(intent)
                    journal.finishedAt = nil; journal.targetPreserved = nil
                    journal.commands[1].terminationConfirmed = false; journal.commands[1].exitCode = nil
                    try journal.save(intent)
                    let bytes = try Data(contentsOf: intent.journalFile)
                    let e2eRecovery = try #require(try await workspace.deliveryRecoveries(merge.intent).first)
                    try await workspace.confirmDeliveryTermination(merge.intent, recovery: e2eRecovery,
                        confirmation: .init(processesStopped: true, note: "원래 E2E 종료 확인"))
                    await workspace.close()
                    workspace = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.storage, syntheticConfiguration: f.config))
                    let restored = try await workspace.e2eStatus(merge.intent)
                    #expect(restored.state == .incomplete && restored.terminationRelease != nil)
                    await #expect(throws: (any Error).self) { try await workspace.restartE2E(merge, previous: restored) }
                    let restart = try await workspace.deliveryContinuation(merge)
                    _ = try await workspace.continueDelivery(restart, reason: "종료 확인 후 새 E2E 범위 확인", durationSeconds: 900)
                    #expect(try await workspace.e2eStatus(merge.intent).state == .passed)
                    #expect(try Data(contentsOf: intent.journalFile) == bytes)
                    await workspace.close()
                    workspace = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.storage, syntheticConfiguration: f.config))
                    let completed = try await workspace.inspect(id)
                    #expect(completed.delivery?.state == .completed)
                    #expect(completed.workflow == original)
                    #expect(completed.delivery?.merge?.continuations.count == 1)
                    #expect(completed.delivery?.e2e?.continuation?.reason == "종료 확인 후 새 E2E 범위 확인")
                    #expect(try await workspace.e2eStatus(merge.intent).previousExecutionID == intent.id)
                }
                await workspace.close()
            } catch { await workspace.close(); throw error }
        }
    }
}

private struct ContinuationNoChildDriver: WorkflowObservationDriver {
    func start(_ dispatch: WorkflowDispatch) async throws -> WorkflowRecoveryEvidence { throw WorkflowError.invalidTransition }
    func interrupt(_ dispatch: WorkflowDispatch) async throws -> WorkflowRecoveryEvidence { throw WorkflowError.invalidTransition }
    func observe(_ dispatch: WorkflowDispatch) async throws -> WorkflowRecoveryEvidence { throw WorkflowError.invalidTransition }
}
