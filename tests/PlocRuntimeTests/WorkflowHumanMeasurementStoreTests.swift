import CSQLite
import Foundation
import PlocCore
import Testing
@testable import PlocRuntime

struct WorkflowHumanMeasurementStoreTests {
    @Test func humanMeasurementWorkspaceReopensAndPreservesExecutionState() async throws {
        let f = try HumanMeasurementFixture(); defer { f.remove() }
        try f.open().close()
        let workspace = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.root))
        let shown = try await workspace.humanMeasurement(f.first.id), intervalID = UUID()
        #expect(shown.ledger.entries.isEmpty)
        _ = try await workspace.recordHumanMeasurement(.init(workflowID: f.first.id, expectedRevision: 0,
            action: .start(intervalID: intervalID, kind: .work)))
        await workspace.close()
        let restored = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.root))
        let beforeStop = try await restored.humanMeasurement(f.first.id)
        let active = try #require(try beforeStop.ledger.projection().active)
        #expect(active.start.epoch != beforeStop.sampledAt.epoch)
        let stopped = try await restored.recordHumanMeasurement(.init(workflowID: f.first.id, expectedRevision: 1,
            action: .stop(intervalID: intervalID)))
        #expect(try stopped.ledger.projection().minutes(for: f.first.id, kind: .work) == nil)
        _ = try await restored.recordHumanMeasurement(.init(workflowID: f.first.id, expectedRevision: 2,
            action: .correct(intervalID: intervalID, start: active.start.utc, end: active.start.utc, reason: "합성 흐름에서 실제 작업 없음")))
        let snapshot = try await restored.snapshot(observing: false)
        #expect(snapshot.workflows.first { $0.id == f.first.id } == f.first)
        #expect(snapshot.commands.isEmpty)
        await restored.close()
        let store = try WorkflowStore.open(storageDirectory: f.root); defer { store.close() }
        #expect(try store.humanMeasurements().projection().minutes(for: f.first.id, kind: .work) == 0)
    }

    @Test(arguments: ["payload", "missing-event", "missing-entry"])
    func humanMeasurementCorruptionCannotBecomeEmptyMeasurement(kind: String) throws {
        let f = try HumanMeasurementFixture(); defer { f.remove() }
        let store = try f.open()
        _ = try store.recordHumanMeasurement(.init(workflowID: f.first.id, expectedRevision: 0, action: .survey(.init(satisfaction: 4))))
        store.close()
        var db: OpaquePointer?
        try #require(sqlite3_open(f.root.appendingPathComponent("Workflows/v1/workflow.sqlite").path, &db) == SQLITE_OK)
        let sql: String
        switch kind {
        case "payload": sql = "UPDATE metadata SET payload=x'00' WHERE key LIKE 'humanMeasurement:%'"
        case "missing-event": sql = "DELETE FROM events WHERE source_event_id LIKE 'humanMeasurement:%'"
        default: sql = "DELETE FROM metadata WHERE key LIKE 'humanMeasurement:%'"
        }
        let result = sqlite3_exec(db, sql, nil, nil, nil); sqlite3_close(db)
        try #require(result == SQLITE_OK)
        #expect(throws: WorkflowStoreError.corrupt) { try WorkflowStore.open(storageDirectory: f.root) }
    }

    @Test func humanMeasurementPersistsWithoutChangingWorkflowOrCommands() throws {
        let f = try HumanMeasurementFixture(); defer { f.remove() }
        let store = try f.open(); let original = try store.loadWorkflow(f.first.id)
        let command = WorkflowHumanCommand(workflowID: f.first.id, expectedRevision: 0, action: .survey(.init(satisfaction: 4)))
        let saved = try store.recordHumanMeasurement(command)
        #expect(saved.revision == 1)
        #expect(try store.recordHumanMeasurement(command) == saved)
        #expect(try store.loadWorkflow(f.first.id) == original)
        #expect(try store.commands(workflowID: f.first.id).isEmpty)
        #expect(try store.events(workflowID: f.first.id).filter { $0.kind == .humanMeasurementRecorded }.count == 1)
        store.close()
        let reopened = try WorkflowStore.open(storageDirectory: f.root); defer { reopened.close() }
        #expect(try reopened.humanMeasurements() == saved)
        #expect(try reopened.loadWorkflow(f.first.id) == original)
    }

    @Test func humanTimersAcrossProjectsHaveOneWriterAndNoConcurrentIntervals() async throws {
        let f = try HumanMeasurementFixture(); defer { f.remove() }
        let store = try f.open(); defer { store.close() }
        let commands = [f.first.id, f.second.id].map {
            WorkflowHumanCommand(workflowID: $0, expectedRevision: 0, action: .start(intervalID: UUID(), kind: .work))
        }
        let successes = await withTaskGroup(of: Bool.self) { group in
            for command in commands { group.addTask { do { _ = try store.recordHumanMeasurement(command); return true } catch { return false } } }
            var count = 0; for await result in group { if result { count += 1 } }; return count
        }
        #expect(successes == 1)
        let ledger = try store.humanMeasurements()
        #expect(ledger.revision == 1)
        #expect(try ledger.projection().active != nil)
        #expect(throws: WorkflowError.invalidReference) {
            try store.recordHumanMeasurement(.init(workflowID: UUID(), expectedRevision: 1, action: .survey(.init())))
        }
    }

    @Test(arguments: [WorkflowStoreFaultPoint.afterRecordWrite, .beforeCommit, .afterCommit])
    func humanMeasurementAndEventReopenAtomicallyAfterUncertainSave(point: WorkflowStoreFaultPoint) throws {
        let f = try HumanMeasurementFixture(); defer { f.remove() }
        try f.open().close()
        let store = try WorkflowStore.open(storageDirectory: f.root, fault: { if $0 == point { throw WorkflowStoreError.storageBlocked } })
        let command = WorkflowHumanCommand(workflowID: f.first.id, expectedRevision: 0, action: .survey(.init(managementBurden: 2)))
        #expect(throws: WorkflowStoreError.storageBlocked) { try store.recordHumanMeasurement(command) }
        #expect(store.storageBlocked); store.close()
        let reopened = try WorkflowStore.open(storageDirectory: f.root); defer { reopened.close() }
        #expect(try reopened.humanMeasurements().revision == (point == .afterCommit ? 1 : 0))
        _ = try reopened.recordHumanMeasurement(command)
        #expect(try reopened.humanMeasurements().revision == 1)
        #expect(try reopened.events(workflowID: f.first.id).filter { $0.kind == .humanMeasurementRecorded }.count == 1)
    }

    @Test func humanMeasurementReopenDoesNotTreatAppDowntimeAsMeasuredTime() throws {
        let f = try HumanMeasurementFixture(); defer { f.remove() }
        let store = try f.open(), id = UUID()
        _ = try store.recordHumanMeasurement(.init(workflowID: f.first.id, expectedRevision: 0, action: .start(intervalID: id, kind: .work)))
        store.close()
        let reopened = try WorkflowStore.open(storageDirectory: f.root); defer { reopened.close() }
        let ledger = try reopened.recordHumanMeasurement(.init(workflowID: f.first.id, expectedRevision: 1, action: .stop(intervalID: id)))
        #expect(try ledger.projection().active == nil)
        #expect(try ledger.projection().minutes(for: f.first.id, kind: .work) == nil)
    }
}

struct HumanMeasurementFixture {
    let root: URL
    let project = WorkflowProject(repositoryIdentity: "synthetic-human", targetRef: "refs/heads/main", isSynthetic: true)
    let other = WorkflowProject(repositoryIdentity: "synthetic-human-other", targetRef: "refs/heads/main", isSynthetic: true)
    let first: WorkflowRecord, second: WorkflowRecord
    init() throws {
        root = URL(fileURLWithPath: RuntimePath.canonical(FileManager.default.temporaryDirectory.appendingPathComponent("workflow-human-\(UUID())")))
        first = .init(projectID: project.id, goal: "첫 작업"); second = .init(projectID: other.id, goal: "두 번째 프로젝트 작업")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
    }
    func open() throws -> WorkflowStore {
        let store = try WorkflowStore.open(storageDirectory: root)
        try store.saveProject(project); try store.saveProject(other)
        try store.createWorkflow(first); try store.createWorkflow(second)
        return store
    }
    func remove() { try? FileManager.default.removeItem(at: root) }
}
