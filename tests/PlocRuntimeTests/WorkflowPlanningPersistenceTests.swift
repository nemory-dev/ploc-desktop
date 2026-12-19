import Foundation
import PlocCore
import Testing
@testable import PlocRuntime

struct WorkflowPlanningPersistenceTests {
    @Test(arguments: [WorkflowStoreFaultPoint.beforeCommit, .afterCommit])
    func completedPlanningSurvivesAggregateWriteFailure(point: WorkflowStoreFaultPoint) async throws {
        let f = try RuntimeFixture(); defer { f.remove() }
        let project = WorkflowProject(repositoryIdentity: f.root.path, targetRef: "refs/heads/main", isSynthetic: true)
        let script = try planningScript(WorkflowPlanningRuntimeTests.codex, name: "planner.py", root: f.root)
        let registration = try WorkflowRegistration(project: project, provider: .codex, role: .planning, directory: f.root, executable: script, launcher: f.launcher)
        let armed = PlanningWriteFault(), storage = f.root.appendingPathComponent("workflow"), calls = f.root.appendingPathComponent("calls")
        let store = try WorkflowStore.open(storageDirectory: storage, fault: { if $0 == point && armed.isArmed { throw WorkflowStoreError.storageBlocked } })
        let runtime = WorkflowPlanningRuntime(directory: calls, registrations: [registration], checkpoint: { if $0 == .afterCompletion { armed.arm() } })
        let service = WorkflowPlanningService(store: store, provider: runtime)
        let record = try await service.create(project: project, goal: "저장 실패 복구", scope: planningScope())
        await f.grant([script, URL(fileURLWithPath: "/usr/bin/sandbox-exec")]) {
            await #expect(throws: (any Error).self) { try await service.generate(record.id, expectedRevision: 0) }
        }
        #expect(store.storageBlocked)
        await service.close(); store.close()
        let restoredStore = try WorkflowStore.open(storageDirectory: storage); defer { restoredStore.close() }
        let restored = WorkflowPlanningRuntime(directory: calls, registrations: [registration])
        let resumed = WorkflowPlanningService(store: restoredStore, provider: restored)
        var observed = try restoredStore.loadWorkflow(record.id)
        #expect(observed.planning?.calls.count == 1)
        if point == .beforeCommit {
            #expect(observed.plans.isEmpty && observed.planning?.activeCallID != nil)
            let recovery = try await resumed.recovery(record.id)
            try await resumed.resolve(recovery, reason: "원래 성공 결과의 aggregate 저장만 복구")
        }
        observed = try restoredStore.loadWorkflow(record.id)
        #expect(observed.plans.count == 1 && observed.planning?.activeCallID == nil && observed.execution == nil)
        #expect(try FileManager.default.contentsOfDirectory(at: calls, includingPropertiesForKeys: nil).count == 1)
        await resumed.close()
    }
}

private final class PlanningWriteFault: @unchecked Sendable {
    private let lock = NSLock()
    private var armed = false
    var isArmed: Bool { lock.withLock { armed } }
    func arm() { lock.withLock { armed = true } }
}
