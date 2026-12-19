import Foundation
import PlocCore
import Testing
@testable import PlocRuntime

struct WorkflowMergeCancellationTests {
    @Test func workflowExpiredApprovalCanBeCancelledButCannotBeRenewed() async throws {
        let f = try await ReviewDecisionFixture.make(); defer { f.remove() }
        let store = f.base.base.store, id = f.base.review.workflowID
        let request = try #require(try await f.router().request(f.base.review))
        _ = try await f.router().decide(request, id: UUID(), action: .approve, dispositions: [], reason: "기한 경과 시험")
        let service = WorkflowIntegration(bridge: f.base.bridge, runtime: f.runtime, checkpoint: { point in
            if case .intentSaved = point { throw WorkflowArtifactError.incomplete }
        })
        let preview = try await service.preview(f.base.review)
        await #expect(throws: (any Error).self) { try await service.apply(preview) }
        let original = try #require(try await service.mergeStatus(f.base.review))
        let deadline = try #require(try store.loadWorkflow(id).execution?.deadline)
        _ = try await f.coordinator.pollRuntime(now: deadline.addingTimeInterval(1))
        let expired = try store.loadWorkflow(id)
        #expect(expired.execution?.control == .stopped && expired.state == .failed)
        #expect(expired.execution?.deadline == deadline)
        let cancelled = try await service.cancel(original, reason: "기한 경과 후 미반영 승인 폐기")
        #expect(cancelled.cancellation != nil && cancelled.state == .notApplied)
        #expect(try store.loadWorkflow(id) == expired)
        await #expect(throws: (any Error).self) { try await service.preview(f.base.review) }
        await #expect(throws: (any Error).self) { try await service.apply(preview) }
        #expect(try await service.mergeStatus(f.base.review) == cancelled)
        #expect(try await f.base.base.git.git(["rev-parse", "HEAD"]) == preview.target.expectedOID)
        let archive = WorkflowMergeIntent.archive(original.intent, store: store)
        let bytes = try Data(contentsOf: archive)
        try Data("corrupt archive".utf8).write(to: archive)
        #expect(try await service.mergeStatus(f.base.review)?.state == .unknown)
        try bytes.write(to: archive)
        #expect(try await service.mergeStatus(f.base.review) == cancelled)
        await f.runtime.shutdown()
    }

    @Test func workflowCancelledApprovalRestoresThroughRegisteredWorkspace() async throws {
        let f = try await PlanningWorkspaceFixture.make(reviewStep: true); defer { f.git.remove() }
        var project = f.project
        project.e2eCommand = .init(id: "e2e", executable: project.commands[0].executable, timeout: 5)
        try RuntimeStoragePolicy.write(WorkflowWorkspaceLaunch(storageDirectory: f.storage, registrations: [], planningProjects: [project]), at: f.config)
        try await f.grant {
            var workspace = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.storage, syntheticConfiguration: f.config))
            do {
                let id = try await workspace.createWorkflow(projectID: f.project.id, goal: "취소된 승인을 재시작 후 새 승인")
                try await workspace.generatePlan(id, revision: 0)
                let approval = try await workspace.planApproval(id, dispositions: [])
                let dispatch = try #require(try await workspace.prepareApprovedPlan(approval).first)
                let preparation = try RuntimeStoragePolicy.read(WorkflowArtifactPreparation.self,
                    at: f.storage.appendingPathComponent("Workflows/v1/artifacts/preparation-\(dispatch.attempt.id).json"))
                let allowed = CommandExecutionPolicy.allowedTestExecutables.union([preparation.space.directory.appendingPathComponent("provider.py").path])
                try await CommandExecutionPolicy.$allowedTestExecutables.withValue(allowed) {
                    try await workspace.submitPrepared(dispatch)
                    let end = ContinuousClock.now.advanced(by: .seconds(30))
                    while ContinuousClock.now < end {
                        let snapshot = try await workspace.snapshot()
                        if snapshot.commands.count == 2 && snapshot.commands.allSatisfy({ $0.submissionStarted && !$0.holdsProviderSlot }) { break }
                        try await Task.sleep(for: .milliseconds(25))
                    }
                    let detail = try await workspace.inspect(id)
                    let request = try #require(detail.reviews.first?.request)
                    try await workspace.decide(request, id: UUID(), action: .approve, dispositions: [], reason: "후보 검토")
                    let preview = try await workspace.changes(request.dispatch)
                    await #expect(throws: (any Error).self) {
                        try await workspace.applyChanges(preview, checkpoint: { point in
                            if case .intentSaved = point { throw WorkflowArtifactError.incomplete }
                        })
                    }
                    let original = try #require(try await workspace.mergeStatus(request.dispatch))
                    let cancelled = try await workspace.cancelMerge(original, reason: "재시작 후 새 승인 예정")
                    await workspace.close()
                    workspace = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.storage, syntheticConfiguration: f.config))
                    let restored = try await workspace.inspect(id)
                    #expect(restored.delivery?.merge == cancelled)
                    #expect(restored.delivery?.state == .applicationCancelled)
                    #expect(restored.issues.isEmpty)
                    let fresh = try await workspace.changes(request.dispatch)
                    let applied = try await workspace.applyChanges(fresh)
                    #expect(applied.state == .applied && applied.intent.supersedesIntentID == original.intent.id)
                    await workspace.close()
                    workspace = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.storage, syntheticConfiguration: f.config))
                    #expect(try await workspace.mergeStatus(request.dispatch) == applied)
                    #expect(try await workspace.e2eStatus(applied.intent).state == .notRun)
                    #expect(try await workspace.runE2E(applied).state == .passed)
                    #expect(try await workspace.inspect(id).delivery?.state == .completed)
                    #expect(try await workspace.snapshot().commands.count == 2)
                }
                await workspace.close()
            } catch { await workspace.close(); throw error }
        }
    }

    @Test func workflowCancelUnappliedIntentPreservesEvidenceAndRequiresFreshApproval() async throws {
        let f = try await ReviewDecisionFixture.make(); defer { f.remove() }
        let store = f.base.base.store, id = f.base.review.workflowID
        let workspace = WorkflowWorkspace(store: store, runtime: f.runtime, coordinator: f.coordinator,
            bridges: [id: f.base.bridge])
        let request = try #require(try await f.router().request(f.base.review))
        _ = try await f.router().decide(request, id: UUID(), action: .approve, dispositions: [], reason: "취소 후 새 승인 시험")
        let preview = try await workspace.changes(f.base.review)
        try await CommandExecutionPolicy.$allowedTestExecutables.withValue([f.base.base.launcher.path]) {
            await #expect(throws: (any Error).self) {
                try await workspace.applyChanges(preview, checkpoint: { point in
                    if case .intentSaved = point { throw WorkflowArtifactError.incomplete }
                })
            }
            let original = try #require(try await workspace.mergeStatus(f.base.review))
            #expect(original.state == .notApplied)
            let record = try store.loadWorkflow(id)
            let journal = try Data(contentsOf: WorkflowMergeJournal.file(original.intent, store: store))
            let intent = try Data(contentsOf: WorkflowMergeIntent.file(id, store: store))
            await #expect(throws: (any Error).self) { try await workspace.applyChanges(preview) }
            let cancelled = try await workspace.cancelMerge(original, reason: "미반영 확인 후 승인 취소")
            #expect(cancelled.cancellation?.intent == original.intent)
            #expect(cancelled.state == .notApplied)
            #expect(try Data(contentsOf: WorkflowMergeIntent.file(id, store: store)) == intent)
            #expect(try Data(contentsOf: WorkflowMergeJournal.file(original.intent, store: store)) == journal)
            #expect(try store.loadWorkflow(id) == record)
            await #expect(throws: (any Error).self) { try await workspace.pause(id, revision: record.revision) }
            let refreshed = try await workspace.changes(f.base.review)
            let applied = try await workspace.applyChanges(refreshed)
            #expect(applied.state == .applied && applied.intent.id != original.intent.id)
            #expect(applied.intent.supersedesIntentID == original.intent.id)
            #expect(try WorkflowMergeCancellation.read(original.intent, store: store) == cancelled.cancellation)
            #expect(try Data(contentsOf: WorkflowMergeIntent.archive(original.intent, store: store)) == intent)
            #expect(try Data(contentsOf: WorkflowMergeJournal.file(original.intent, store: store)) == journal)
            #expect(try store.loadWorkflow(id) == record)
            await #expect(throws: (any Error).self) { try await workspace.cancelMerge(original, reason: "오래된 화면") }
            await #expect(throws: (any Error).self) { try await workspace.cancelMerge(applied, reason: "이미 반영됨") }
            #expect(try await f.base.base.git.git(["rev-parse", "HEAD"]) == applied.intent.candidate.commitOID)
        }
        await workspace.close()
    }

    @Test(arguments: ["dirty", "journal", "reason", "partial"])
    func workflowCancellationRejectsChangedOrPartialEvidence(mode: String) async throws {
        let f = try await ReviewDecisionFixture.make(); defer { f.remove() }
        let store = f.base.base.store
        let request = try #require(try await f.router().request(f.base.review))
        _ = try await f.router().decide(request, id: UUID(), action: .approve, dispositions: [], reason: "취소 경계 시험")
        let service = WorkflowIntegration(bridge: f.base.bridge, runtime: f.runtime, checkpoint: { point in
            if mode == "partial" { if case .afterCAS = point { throw WorkflowArtifactError.incomplete } }
            else if case .intentSaved = point { throw WorkflowArtifactError.incomplete }
        })
        let preview = try await service.preview(f.base.review)
        await CommandExecutionPolicy.$allowedTestExecutables.withValue([f.base.base.launcher.path]) {
            await #expect(throws: (any Error).self) { try await service.apply(preview) }
        }
        let shown = try #require(try await service.mergeStatus(f.base.review))
        if mode == "dirty" { try Data("user edit\n".utf8).write(to: f.base.base.git.repo.appendingPathComponent("a.txt")) }
        if mode == "journal" {
            var value = try WorkflowMergeJournal.read(shown.intent, store: store)
            value.commands.append(.init(id: UUID(), operation: .compareAndSwap,
                arguments: WorkflowMergeCommand.arguments(.compareAndSwap, intent: shown.intent), approvedRecovery: nil))
            try RuntimeStoragePolicy.write(value, at: WorkflowMergeJournal.file(shown.intent, store: store))
        }
        await #expect(throws: (any Error).self) { try await service.cancel(shown, reason: mode == "reason" ? " " : "취소") }
        #expect(try WorkflowMergeCancellation.read(shown.intent, store: store) == nil)
        #expect(try RuntimeStoragePolicy.read(WorkflowMergeIntent.self, at: WorkflowMergeIntent.file(shown.intent.dispatch.workflowID, store: store)) == shown.intent)
        await f.runtime.shutdown()
    }
}
