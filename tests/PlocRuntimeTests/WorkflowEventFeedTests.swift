import Foundation
import PlocCore
import Testing
@testable import PlocRuntime

struct WorkflowEventFeedTests {
    @Test func workflowOwnerSelectionKeepsOtherProjectsInSlotAccounting() async throws {
        let f = try WorkflowSchedulingFixture(); defer { f.remove() }
        let coordinator = try WorkflowCoordinator(store: f.store, driver: WorkflowSyntheticDriver())
        let a = try await f.activate(coordinator, steps: [f.step()])
        let b = try await f.activate(coordinator, steps: [f.step(), f.step()])
        _ = try #require(try f.store.reserveNext(now: f.now, workflowID: a.id))
        let next = try #require(try f.store.reserveNext(now: f.now, eligibleWorkflowIDs: [b.id]))
        #expect(next.workflowID == b.id)
        #expect(try f.store.reserveNext(now: f.now, eligibleWorkflowIDs: [b.id]) == nil)
    }
    @Test func workflowFeedUsesGlobalSequenceAcrossProjects() async throws {
        let f = try WorkflowSchedulingFixture(); defer { f.remove() }
        let coordinator = try WorkflowCoordinator(store: f.store, driver: WorkflowSyntheticDriver())
        let a = try await f.activate(coordinator, steps: [f.step()])
        let b = try await f.activate(coordinator, steps: [f.step()])
        let initial = try f.store.workspaceFeed(after: nil)
        #expect(initial.replacesAll && initial.workflows.count == 2)
        try await coordinator.pause(a.id, expectedRevision: a.revision)
        let changed = try f.store.workspaceFeed(after: initial.sequence)
        #expect(!changed.replacesAll && changed.workflows.map(\.id) == [a.id])
        #expect(changed.events.map(\.sequence) == Array((initial.sequence + 1)...changed.sequence))
        #expect(!changed.workflows.contains { $0.id == b.id })
        let unchanged = try f.store.workspaceFeed(after: changed.sequence)
        #expect(unchanged.workflows.isEmpty && unchanged.events.isEmpty)
    }

    @Test func workflowFeedFutureCursorRestoresSnapshotWithoutReplaying() async throws {
        let f = try WorkflowSchedulingFixture(); defer { f.remove() }
        let coordinator = try WorkflowCoordinator(store: f.store, driver: WorkflowSyntheticDriver())
        _ = try await f.activate(coordinator, steps: [f.step()])
        let current = try f.store.workspaceFeed(after: nil)
        let restored = try f.store.workspaceFeed(after: current.sequence + 5)
        #expect(restored.replacesAll && restored.sequence == current.sequence)
        #expect(restored.workflows == current.workflows && restored.commands.isEmpty)
    }
}
