import Foundation
import PlocCore
import Testing
@testable import PlocRuntime

struct WorkflowRestartDraftTests {
    @Test func restartEligibilityIncludesExpiredCurrentReviewOnly() async throws {
        let f = try WorkflowSchedulingFixture(); defer { f.remove() }
        let coordinator = try WorkflowCoordinator(store: f.store, driver: WorkflowSyntheticDriver())
        let original = try await f.activate(coordinator, steps: [f.step(role: .review)])
        let dispatch = try #require(try f.store.reserveNext(now: f.now, workflowID: original.id))
        var source = try f.store.loadWorkflow(original.id)
        let reviewExpired = dispatch.reservation.deadline.addingTimeInterval(1)
        let originalDeadline = try #require(source.execution?.deadline)
        #expect(reviewExpired < originalDeadline)
        #expect(!WorkflowRestartDraftPreview.eligible(source, now: f.now))
        #expect(WorkflowRestartDraftPreview.eligible(source, now: reviewExpired))
        source.execution?.invalidatedAttemptIDs.insert(dispatch.attempt.id)
        #expect(!WorkflowRestartDraftPreview.eligible(source, now: reviewExpired))
        source.execution?.invalidatedAttemptIDs = []
        source.execution?.retryAuthorizedAttemptIDs.insert(dispatch.attempt.id)
        #expect(!WorkflowRestartDraftPreview.eligible(source, now: reviewExpired))
    }
    @Test func restartSourceDigestSurvivesSetDecodingOrder() throws {
        var source = WorkflowRecord(projectID: UUID(), goal: "동일한 중단 근거")
        source.execution = .init(planID: UUID(), startedAt: Date(), policy: .init())
        source.execution?.timedOutAttemptIDs = Set((0..<16).map { _ in UUID() })
        let origin = try WorkflowRestartOrigin(source: source, scope: planningScope(), evidenceDigest: String(repeating: "a", count: 64))
        for _ in 0..<20 {
            let restored = try JSONDecoder().decode(WorkflowRecord.self, from: WorkflowDigest.encode(source))
            #expect(restored == source)
            #expect(try WorkflowRestartOrigin(source: restored, scope: planningScope(), evidenceDigest: origin.evidenceDigest) == origin)
        }
    }
    @Test(arguments: [WorkflowStoreFaultPoint.afterRecordWrite, .beforeCommit, .afterCommit])
    func restartDraftUncertainStorageReopensOneDraftAndEvent(point: WorkflowStoreFaultPoint) async throws {
        let f = try WorkflowSchedulingFixture(); defer { f.remove() }
        let coordinator = try WorkflowCoordinator(store: f.store, driver: WorkflowSyntheticDriver())
        let source = try await f.activate(coordinator, steps: [f.step()])
        let shown = WorkflowRestartDraftPreview(source: source, scope: planningScope(), evidenceDigest: String(repeating: "a", count: 64))
        f.store.close()
        f.store = try WorkflowStore.open(storageDirectory: f.root, fault: { if $0 == point { throw WorkflowStoreError.storageBlocked } })
        #expect(throws: WorkflowStoreError.storageBlocked) { try f.store.createRestartDraft(shown.draft(goal: "새 목표"), source: source) }
        f.store.close(); f.store = try WorkflowStore.open(storageDirectory: f.root)
        #expect(try f.store.workflows().count == (point == .afterCommit ? 2 : 1))
        let draft = try f.store.createRestartDraft(shown.draft(goal: "새 목표"), source: source)
        #expect(try f.store.createRestartDraft(shown.draft(goal: "응답 미확인"), source: source) == draft)
        #expect(try f.store.events(workflowID: draft.id).count == 1)
        #expect(try f.store.loadWorkflow(source.id) == source)
        #expect(try f.store.commands(workflowID: draft.id).isEmpty)
        try f.store.transitionWorkflow(draft.id, to: .planning, expectedRevision: 0)
        #expect(try f.store.createRestartDraft(shown.draft(goal: "기존 초안"), source: source).id == draft.id)
    }
    @Test func restartDraftConcurrentRequestsKeepOneProvenanceAndRejectStaleSource() async throws {
        let f = try WorkflowSchedulingFixture(); defer { f.remove() }
        let coordinator = try WorkflowCoordinator(store: f.store, driver: WorkflowSyntheticDriver())
        let source = try await f.activate(coordinator, steps: [f.step()])
        let shown = WorkflowRestartDraftPreview(source: source, scope: planningScope(), evidenceDigest: String(repeating: "a", count: 64))
        let ids = try await withThrowingTaskGroup(of: UUID.self) { group in
            for _ in 0..<8 { group.addTask { try f.store.createRestartDraft(shown.draft(goal: "새 목표"), source: source).id } }
            var ids = Set<UUID>()
            for try await id in group { ids.insert(id) }
            return ids
        }
        #expect(ids.count == 1)
        #expect(try f.store.workflows().count == 2)
        #expect(throws: WorkflowStoreError.conflict) { try f.store.createWorkflow(shown.draft(goal: "일반 생성 우회")) }
        let oldBytes = try WorkflowDigest.encode(source)
        #expect(!String(decoding: oldBytes, as: UTF8.self).contains("restartOrigin"))
        var changed = shown.scope; changed.reviewEnabled = true
        let different = WorkflowRestartDraftPreview(source: source, scope: changed, evidenceDigest: shown.evidenceDigest)
        #expect(throws: WorkflowError.conflict) { try f.store.createRestartDraft(different.draft(goal: "다른 범위"), source: source) }
        try f.store.updateWorkflow(source.id, expectedRevision: source.revision) { $0.execution?.control = .paused }
        #expect(throws: WorkflowError.conflict) { try f.store.createRestartDraft(shown.draft(goal: "오래된 근거"), source: source) }
    }
}
