import Foundation
import PlocCore
import Testing
@testable import PlocRuntime

struct WorkflowDeliveryContinuationTests {
    @Test(arguments: [false, true]) func expiredMergeContinuationKeepsOriginalHistory(branchOnly: Bool) async throws {
        let f = try await ReviewDecisionFixture.make(); defer { f.remove() }
        let store = f.base.base.store, id = f.base.review.workflowID
        let workspace = WorkflowWorkspace(store: store, runtime: f.runtime, coordinator: f.coordinator, bridges: [id: f.base.bridge])
        let request = try #require(try await f.router().request(f.base.review))
        _ = try await f.router().decide(request, id: UUID(), action: .approve, dispositions: [], reason: "새 실행 전 검토")
        let preview = try await workspace.changes(f.base.review)
        await CommandExecutionPolicy.$allowedTestExecutables.withValue([f.base.base.launcher.path]) {
            await #expect(throws: (any Error).self) {
                try await workspace.applyChanges(preview, checkpoint: { point in
                    switch point {
                    case .intentSaved where !branchOnly, .afterCAS where branchOnly: throw WorkflowArtifactError.incomplete
                    default: break
                    }
                })
            }
        }
        var original = try #require(try await workspace.mergeStatus(f.base.review))
        if !branchOnly { original = try await workspace.cancelMerge(original, reason: "미반영 폐기") }
        let originalIntent = try Data(contentsOf: WorkflowMergeIntent.file(id, store: store))
        let originalJournal = try WorkflowMergeJournal.read(original.intent, store: store)
        let deadline = try #require(try store.loadWorkflow(id).execution?.deadline)
        _ = try await f.coordinator.pollRuntime(now: deadline.addingTimeInterval(1))
        let record = try store.loadWorkflow(id)
        let shown = try await workspace.deliveryContinuation(original)
        #expect(shown.action == (branchOnly ? .completeFiles : .apply))
        let applied = try await CommandExecutionPolicy.$allowedTestExecutables.withValue([f.base.base.launcher.path]) {
            try await workspace.continueDelivery(shown, reason: "원래 후보와 새 실행 범위 확인", durationSeconds: 900)
        }
        #expect(applied.state == .applied && applied.continuations.count == 1)
        #expect(try store.loadWorkflow(id) == record)
        if branchOnly {
            #expect(try Data(contentsOf: WorkflowMergeIntent.file(id, store: store)) == originalIntent)
            #expect(try WorkflowMergeJournal.read(original.intent, store: store).commands.prefix(originalJournal.commands.count) == originalJournal.commands[...])
        } else {
            #expect(applied.intent.id != original.intent.id && applied.intent.supersedesIntentID == original.intent.id)
            #expect(try Data(contentsOf: WorkflowMergeIntent.archive(original.intent, store: store)) == originalIntent)
            #expect(try WorkflowMergeJournal.read(original.intent, store: store) == originalJournal)
        }
        await #expect(throws: (any Error).self) { try await workspace.continueDelivery(shown, reason: "중복 방지", durationSeconds: 900) }
        await #expect(throws: (any Error).self) { try await workspace.changes(f.base.review) }
        await workspace.close()
    }

    @Test func expiredDeliveryRequiresFreshBoundedApprovalAndPreservesExecution() async throws {
        let f = try await E2EFixture.make(); defer { f.remove() }
        let old = f.base.base.bridge
        let bridge = await WorkflowArtifactBridge(store: f.store, artifacts: old.artifacts, runner: f.runner,
            allowedPaths: old.allowedPaths, instructions: old.instructions, instructionVersion: old.instructionVersion,
            testConfigurationVersion: old.testConfigurationVersion, documentContracts: old.documentContracts)
        let id = f.merge.intent.dispatch.workflowID
        let workspace = WorkflowWorkspace(store: f.store, runtime: f.base.runtime, coordinator: f.base.coordinator, bridges: [id: bridge])
        await #expect(throws: (any Error).self) { try await workspace.deliveryContinuation(f.merge) }
        let deadline = try #require(try f.store.loadWorkflow(id).execution?.deadline)
        _ = try await f.base.coordinator.pollRuntime(now: deadline.addingTimeInterval(1))
        let original = try f.store.loadWorkflow(id)
        let journal = try Data(contentsOf: WorkflowMergeJournal.file(f.merge.intent, store: f.store))
        await #expect(throws: (any Error).self) { try await workspace.runE2E(f.merge) }
        let shown = try await workspace.deliveryContinuation(f.merge)
        #expect(shown.action == .e2e && shown.originalDeadline == deadline)
        #expect(!FileManager.default.fileExists(atPath: f.marker.path))
        let checkout = f.repo.appendingPathComponent("a.txt"), originalBytes = try Data(contentsOf: checkout)
        try Data("external edit".utf8).write(to: checkout)
        await #expect(throws: (any Error).self) { try await workspace.continueDelivery(shown, reason: "바뀐 대상", durationSeconds: 900) }
        #expect(try Data(contentsOf: checkout) == Data("external edit".utf8))
        try originalBytes.write(to: checkout)
        let reviewFile = f.merge.intent.decision.snapshot.file("review-request", store: f.store)
        let reviewBytes = try Data(contentsOf: reviewFile)
        try Data("corrupt".utf8).write(to: reviewFile)
        await #expect(throws: (any Error).self) { try await workspace.continueDelivery(shown, reason: "손상된 검토", durationSeconds: 900) }
        try reviewBytes.write(to: reviewFile)
        await #expect(throws: (any Error).self) { try await workspace.continueDelivery(shown, reason: "", durationSeconds: 900) }
        await #expect(throws: (any Error).self) { try await workspace.continueDelivery(shown, reason: "기한 확인", durationSeconds: 0) }
        await #expect(throws: (any Error).self) { try await workspace.continueDelivery(shown, reason: "기한 확인", durationSeconds: 3601) }
        let result = try await f.grant { try await workspace.continueDelivery(shown, reason: "후보·검토·대상 재확인", durationSeconds: 900) }
        #expect(result == f.merge)
        #expect(try await workspace.e2eStatus(f.merge.intent).state == .passed)
        let approval = try #require(try await workspace.e2eStatus(f.merge.intent).continuation)
        #expect(approval.action == .e2e && approval.reason == "후보·검토·대상 재확인")
        #expect(throws: (any Error).self) {
            try approval.validate(f.merge.intent, store: f.store, action: .e2e, executionID: approval.executionID, now: approval.expiresAt)
        }
        try approval.validate(f.merge.intent, store: f.store, action: .e2e, executionID: approval.executionID, active: false, now: approval.expiresAt)
        #expect(throws: (any Error).self) {
            try approval.validate(f.merge.intent, store: f.store, action: .completeFiles, executionID: approval.executionID)
        }
        #expect(throws: (any Error).self) {
            try approval.validate(f.merge.intent, store: f.store, action: .e2e, executionID: UUID())
        }
        let approvalFile = approval.file(f.store), approvalBytes = try Data(contentsOf: approvalFile)
        try Data("corrupt approval".utf8).write(to: approvalFile)
        await #expect(throws: (any Error).self) { try await workspace.e2eStatus(f.merge.intent) }
        try approvalBytes.write(to: approvalFile)
        #expect(try f.store.loadWorkflow(id) == original)
        #expect(try Data(contentsOf: WorkflowMergeJournal.file(f.merge.intent, store: f.store)) == journal)
        await #expect(throws: (any Error).self) { try await workspace.continueDelivery(shown, reason: "중복", durationSeconds: 900) }
        #expect(try String(contentsOf: f.marker, encoding: .utf8) == "ran\n")
        await workspace.close()
    }

    @Test(arguments: [false, true]) func continuationRechecksDeadlineAndStoredApprovalBeforeGO(corrupt: Bool) async throws {
        let f = try await E2EFixture.make(); defer { f.remove() }
        let id = f.merge.intent.dispatch.workflowID
        let deadline = try #require(try f.store.loadWorkflow(id).execution?.deadline)
        _ = try await f.base.coordinator.pollRuntime(now: deadline.addingTimeInterval(1))
        let original = try f.store.loadWorkflow(id)
        let status = try await f.runner.e2eStatus(f.merge.intent, store: f.store)
        let shown = try await f.base.base.base.artifacts.deliveryContinuation(f.merge, e2e: status, store: f.store)
        let approval = try WorkflowDeliveryContinuation(shown, reason: "GO 직전 경계", durationSeconds: corrupt ? 900 : 30, store: f.store)
        let result = try await f.grant {
            try await f.runner.runE2E(f.merge, artifacts: f.base.base.base.artifacts, store: f.store, continuation: approval) { point in
                if case .beforeGO = point {
                    if corrupt { try Data("corrupt".utf8).write(to: approval.file(f.store)) }
                    else { try await Task.sleep(for: .seconds(max(0, approval.expiresAt.timeIntervalSinceNow) + 0.05)) }
                }
            }
        }
        #expect(result.state == .failed && result.commands.count == 1)
        #expect(result.commands.first?.goRequested == true && result.commands.first?.exitCode == nil)
        #expect(result.commands.first?.terminationConfirmed == true)
        #expect(!FileManager.default.fileExists(atPath: f.marker.path))
        #expect(try f.store.loadWorkflow(id) == original)
        await f.base.runtime.shutdown()
    }
}
