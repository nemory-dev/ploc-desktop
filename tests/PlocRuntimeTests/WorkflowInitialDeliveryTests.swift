import Foundation
import PlocCore
import Testing
@testable import PlocRuntime

struct WorkflowInitialDeliveryTests {
    @Test func expiredApprovedCandidateCanStartFirstDeliveryWithoutChangingExecution() async throws {
        let f = try await ReviewDecisionFixture.make(); defer { f.remove() }
        let store = f.base.base.store, id = f.base.review.workflowID
        let workspace = WorkflowWorkspace(store: store, runtime: f.runtime, coordinator: f.coordinator, bridges: [id: f.base.bridge])
        let request = try #require(try await f.router().request(f.base.review))
        _ = try await f.router().decide(request, id: UUID(), action: .approve, dispositions: [], reason: "기한 전 검토 승인")
        let deadline = try #require(try store.loadWorkflow(id).execution?.deadline)
        _ = try await f.coordinator.pollRuntime(now: deadline.addingTimeInterval(1))
        let original = try store.loadWorkflow(id)
        await #expect(throws: (any Error).self) { try await workspace.changes(f.base.review) }
        #expect(try await workspace.mergeStatus(f.base.review) == nil)
        let shown = try await workspace.initialDelivery(f.base.review)
        let applied = try await CommandExecutionPolicy.$allowedTestExecutables.withValue([f.base.base.launcher.path]) {
            try await workspace.applyInitialDelivery(shown, reason: "기존 후보만 반영", durationSeconds: 900)
        }
        #expect(applied.state == .applied && applied.intent.supersedesIntentID == nil)
        #expect(try store.loadWorkflow(id) == original)
        await #expect(throws: (any Error).self) { try await workspace.applyInitialDelivery(shown, reason: "중복", durationSeconds: 900) }
        await workspace.close()
    }
}

extension WorkflowInitialDeliveryTests {
    @Test(arguments: [false, true]) func initialDeliveryCannotApproveUnreviewedOrRejectedCandidate(rejected: Bool) async throws {
        let f = try await ReviewDecisionFixture.make(); defer { f.remove() }
        let store = f.base.base.store, id = f.base.review.workflowID
        let workspace = WorkflowWorkspace(store: store, runtime: f.runtime, coordinator: f.coordinator, bridges: [id: f.base.bridge])
        let request = try #require(try await f.router().request(f.base.review))
        if rejected { _ = try await f.router().decide(request, id: UUID(), action: .requestChanges, dispositions: [], reason: "보완 필요") }
        let deadline = try #require(try store.loadWorkflow(id).execution?.deadline)
        _ = try await f.coordinator.pollRuntime(now: deadline.addingTimeInterval(1))
        let original = try store.loadWorkflow(id)
        await #expect(throws: (any Error).self) { try await workspace.initialDelivery(f.base.review) }
        #expect(try !RuntimeStoragePolicy.exists(WorkflowMergeIntent.file(id, store: store)))
        #expect(try store.loadWorkflow(id) == original)
        await workspace.close()
    }
    @Test func initialDeliveryRejectsUnapprovedStaleAndChangedEvidence() async throws {
        let f = try await ReviewDecisionFixture.make(); defer { f.remove() }
        let store = f.base.base.store, id = f.base.review.workflowID
        let workspace = WorkflowWorkspace(store: store, runtime: f.runtime, coordinator: f.coordinator, bridges: [id: f.base.bridge])
        let request = try #require(try await f.router().request(f.base.review))
        await #expect(throws: (any Error).self) { try await workspace.initialDelivery(f.base.review) }
        _ = try await f.router().decide(request, id: UUID(), action: .approve, dispositions: [], reason: "검토 승인")
        await #expect(throws: (any Error).self) { try await workspace.initialDelivery(f.base.review) }
        let deadline = try #require(try store.loadWorkflow(id).execution?.deadline)
        _ = try await f.coordinator.pollRuntime(now: deadline.addingTimeInterval(1))
        let original = try store.loadWorkflow(id)
        let shown = try await workspace.initialDelivery(f.base.review)
        await #expect(throws: (any Error).self) { try await workspace.applyInitialDelivery(shown, reason: "", durationSeconds: 900) }
        await #expect(throws: (any Error).self) { try await workspace.applyInitialDelivery(shown, reason: "확인", durationSeconds: 3601) }
        let stale = WorkflowInitialDeliveryPreview(candidate: shown.candidate, workflowDigest: String(repeating: "0", count: 64), originalDeadline: shown.originalDeadline)
        await #expect(throws: (any Error).self) { try await workspace.applyInitialDelivery(stale, reason: "오래된 근거", durationSeconds: 900) }
        let checkout = f.base.base.git.repo.appendingPathComponent("shared.txt"), bytes = try Data(contentsOf: checkout)
        try Data("external change".utf8).write(to: checkout)
        await #expect(throws: (any Error).self) { try await workspace.applyInitialDelivery(shown, reason: "외부 파일", durationSeconds: 900) }
        #expect(try Data(contentsOf: checkout) == Data("external change".utf8))
        try bytes.write(to: checkout)
        let file = request.snapshot.file("review-decision", store: store), decisionBytes = try Data(contentsOf: file)
        try Data("corrupt".utf8).write(to: file)
        await #expect(throws: (any Error).self) { try await workspace.applyInitialDelivery(shown, reason: "손상 검토", durationSeconds: 900) }
        try decisionBytes.write(to: file)
        #expect(try store.loadWorkflow(id) == original)
        #expect(try !RuntimeStoragePolicy.exists(WorkflowMergeIntent.file(id, store: store)))
        await workspace.close()
    }
    @Test(arguments: [false, true]) func initialDeliveryRechecksStoredApprovalAtGO(corrupt: Bool) async throws {
        let f = try await ReviewDecisionFixture.make(); defer { f.remove() }
        let store = f.base.base.store, id = f.base.review.workflowID
        let workspace = WorkflowWorkspace(store: store, runtime: f.runtime, coordinator: f.coordinator, bridges: [id: f.base.bridge])
        let request = try #require(try await f.router().request(f.base.review))
        _ = try await f.router().decide(request, id: UUID(), action: .approve, dispositions: [], reason: "검토 승인")
        let deadline = try #require(try store.loadWorkflow(id).execution?.deadline)
        _ = try await f.coordinator.pollRuntime(now: deadline.addingTimeInterval(1))
        let original = try store.loadWorkflow(id)
        let head = try await f.base.base.git.git(["rev-parse", "HEAD"])
        let index = try Data(contentsOf: f.base.base.git.repo.appendingPathComponent(".git/index"))
        let shown = try await workspace.initialDelivery(f.base.review)
        await CommandExecutionPolicy.$allowedTestExecutables.withValue([f.base.base.launcher.path]) {
            await #expect(throws: (any Error).self) {
                try await workspace.applyInitialDelivery(shown, reason: "GO 경계", durationSeconds: corrupt ? 900 : 30) { point in
                    if case .beforeGO = point {
                        let intent = try RuntimeStoragePolicy.read(WorkflowMergeIntent.self, at: WorkflowMergeIntent.file(id, store: store))
                        let approval = try #require(intent.initialApproval)
                        if corrupt { try Data("corrupt".utf8).write(to: approval.file(store)) }
                        else { try await Task.sleep(for: .seconds(max(0, approval.expiresAt.timeIntervalSinceNow) + 0.05)) }
                    }
                }
            }
        }
        let intent = try RuntimeStoragePolicy.read(WorkflowMergeIntent.self, at: WorkflowMergeIntent.file(id, store: store))
        let approval = try #require(intent.initialApproval)
        if corrupt { try RuntimeStoragePolicy.write(approval, at: approval.file(store)) }
        try approval.validate(intent, store: store, active: false, now: approval.expiresAt)
        #expect(throws: (any Error).self) { try approval.validate(intent, store: store, now: approval.expiresAt) }
        let journal = try WorkflowMergeJournal.read(intent, store: store)
        #expect(journal.commands.count == 1 && journal.commands[0].goRequested && journal.commands[0].exitCode == nil)
        #expect(try await f.base.base.git.git(["rev-parse", "HEAD"]) == head)
        #expect(try Data(contentsOf: f.base.base.git.repo.appendingPathComponent(".git/index")) == index)
        #expect(try store.loadWorkflow(id) == original)
        await #expect(throws: (any Error).self) { try await workspace.applyInitialDelivery(shown, reason: "중복", durationSeconds: 900) }
        await workspace.close()
    }
}
