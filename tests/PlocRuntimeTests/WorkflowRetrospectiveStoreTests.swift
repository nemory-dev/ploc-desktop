import CSQLite
import Foundation
import PlocCore
import Testing
@testable import PlocRuntime

struct WorkflowRetrospectiveStoreTests {
    @Test func retrospectiveRetainsOriginalRuntimeManifestAndUsageAfterReopen() async throws {
        let f = try WorkflowUsageFixture(); defer { f.remove() }
        let executable = try f.python(WorkflowUsageTests.codex)
        try await f.runtime.grant([executable]) {
            let binding = try f.binding(executable), dispatch = try await f.reserve()
            _ = try await binding.start(dispatch); try await f.wait(binding, dispatch)
            let manifest = try #require(try await binding.retrospectiveManifest(dispatch))
            let file = f.scheduling.store.directory.appendingPathComponent("runtimes/\(dispatch.attempt.id)/binding.json")
            let original = try Data(contentsOf: file)
            await binding.shutdown()
            let restored = try f.binding(executable)
            #expect(try await restored.retrospectiveManifest(dispatch) == manifest)
            let store = f.scheduling.store
            let workspace = WorkflowWorkspace(store: store, runtime: restored, coordinator: try .init(store: store, driver: restored))
            let before = try store.loadWorkflow(dispatch.workflowID)
            let record = try await workspace.captureRetrospective(.init(workflowID: before.id, expectedRevision: before.revision))
            let savedContext = try #require(record.evidence.first { $0.id == "context:\(dispatch.attempt.id)" })
            #expect(try JSONDecoder().decode(WorkflowContextManifest.self, from: Data(savedContext.body.utf8)) == manifest)
            let savedUsage = try #require(record.evidence.first { $0.id == "usage-call:\(dispatch.attempt.id)" })
            let usage = try #require(try JSONSerialization.jsonObject(with: Data(savedUsage.body.utf8)) as? [String: Any])
            #expect(usage["observedInputTokens"] as? Int == 150)
            #expect(usage["coverage"] as? String == "complete")
            #expect(try Data(contentsOf: file) == original)
            #expect(try store.loadWorkflow(before.id) == before)
            await workspace.close()
        }
    }
    @Test func retrospectiveRetainsFailedAndCancelledAttemptsValidationAndMissingUsage() async throws {
        let f = try WorkflowSchedulingFixture(); defer { f.remove() }
        let coordinator = try WorkflowCoordinator(store: f.store, driver: WorkflowSyntheticDriver())
        let workflow = try await f.activate(coordinator, steps: [f.step(), f.step(), f.step(role: .review)])
        let calls = try await coordinator.dispatchReady(now: f.now)
        try #require(calls.count == 3)
        for (index, call) in calls.enumerated() {
            try await f.finish(coordinator, call, outcome: index == 0 ? .failed : index == 1 ? .succeeded : .cancelled)
        }
        let source = try f.store.retrospectiveSource(workflow.id)
        let usage = try await WorkflowUsageMeasurement(store: f.store, reader: RetrospectiveMissingUsageReader()).summary(workflowID: workflow.id)
        let detail = WorkflowWorkspaceDetail(workflow: source.workflow, usage: usage, recoveries: [], reviews: [], requests: [], issues: [], sampledAt: Date())
        let record = try WorkflowRetrospectiveService.collect(.init(workflowID: workflow.id, expectedRevision: source.workflow.revision), source: source, detail: detail)
        #expect(record.evidence.filter { $0.kind == .execution }.count == 3)
        #expect(record.evidence.filter { $0.kind == .validation }.count == 1)
        #expect(record.evidence.filter { $0.id.hasPrefix("usage-call:") }.count == 3)
        #expect(record.issues.filter { $0.sourceID.hasPrefix("usage-call:") }.count == 3)
        let storedWorkflow = try #require(record.evidence.first { $0.id == "workflow:\(workflow.id)" })
        let restored = try JSONDecoder().decode(WorkflowRecord.self, from: Data(storedWorkflow.body.utf8))
        #expect(restored.attempts.contains { $0.outcome == .failed })
        #expect(restored.attempts.contains { $0.outcome == .cancelled })
        _ = try f.store.saveRetrospective(record, source: source)
        #expect(try f.store.loadWorkflow(workflow.id) == source.workflow)
    }
    @Test func retrospectiveSourceDoesNotCopyOtherProjectsHumanRecords() throws {
        let f = try RetrospectiveFixture(); defer { f.remove() }
        let store = try f.open(); defer { store.close() }
        let other = WorkflowProject(repositoryIdentity: "other-private-project", targetRef: "refs/heads/main", isSynthetic: true)
        let workflow = WorkflowRecord(projectID: other.id, goal: "외래 개인 작업")
        try store.saveProject(other); try store.createWorkflow(workflow)
        let foreign = WorkflowHumanCommand(workflowID: workflow.id, expectedRevision: 0, action: .survey(.init(satisfaction: 2)))
        _ = try store.recordHumanMeasurement(foreign)
        let source = try store.retrospectiveSource(f.workflow.id), record = try f.record(source)
        #expect(source.humanEntries.isEmpty && source.humanRevision == 1)
        #expect(!String(decoding: try WorkflowDigest.encode(record), as: UTF8.self).contains(foreign.id.uuidString))
        #expect(!record.evidence.contains { $0.body.contains("외래 개인 작업") })
    }
    @Test func retrospectiveWorkspaceReopensHistoryWithoutLaunchingOrArchiving() async throws {
        let f = try RetrospectiveFixture(); defer { f.remove() }
        try f.open().close()
        let workspace = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.root))
        let request = WorkflowRetrospectiveCapture(workflowID: f.workflow.id, expectedRevision: f.workflow.revision)
        let record = try await workspace.captureRetrospective(request)
        #expect(try await workspace.captureRetrospective(request) == record)
        #expect(record.evidence.contains { $0.id == "delivery:\(f.workflow.id)" })
        #expect(record.evidence.contains { $0.id == "usage:\(f.workflow.id)" })
        await workspace.close()
        let restored = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.root))
        #expect(try await restored.retrospectives() == [record])
        let snapshot = try await restored.snapshot(observing: false)
        #expect(snapshot.workflows == [f.workflow])
        #expect(snapshot.commands.isEmpty)
        await restored.close()
    }
    @Test func retrospectiveCollectsSourcesAndPersistsWithoutRewritingOutcome() throws {
        let f = try RetrospectiveFixture(); defer { f.remove() }
        let store = try f.open()
        _ = try store.recordHumanMeasurement(.init(workflowID: f.workflow.id, expectedRevision: 0, action: .survey(.init())))
        let source = try store.retrospectiveSource(f.workflow.id)
        let record = try f.record(source)
        #expect(record.evidence.contains { $0.kind == .intervention })
        #expect(record.evidence.contains { $0.kind == .usage })
        #expect(record.issues.contains { $0.sourceID == "usage" })
        #expect(try store.saveRetrospective(record, source: source) == record)
        #expect(try store.saveRetrospective(record, source: source) == record)
        #expect(try store.loadWorkflow(f.workflow.id) == f.workflow)
        #expect(try store.commands(workflowID: f.workflow.id).isEmpty)
        #expect(try store.retrospectives() == [record])
        store.close()
        let reopened = try WorkflowStore.open(storageDirectory: f.root); defer { reopened.close() }
        #expect(try reopened.retrospectives() == [record])
        #expect(try reopened.retrospectiveSource(f.workflow.id) == source)
        #expect(try reopened.events(workflowID: f.workflow.id).count == source.events.count + 1)
    }
    @Test func retrospectiveRejectsStaleHumanAndWorkflowSource() throws {
        let f = try RetrospectiveFixture(); defer { f.remove() }
        let store = try f.open(); defer { store.close() }
        let before = try store.retrospectiveSource(f.workflow.id), first = try f.record(before)
        _ = try store.recordHumanMeasurement(.init(workflowID: f.workflow.id, expectedRevision: 0, action: .survey(.init(satisfaction: 5))))
        #expect(throws: WorkflowError.conflict) { try store.saveRetrospective(first, source: before) }
        let next = try store.retrospectiveSource(f.workflow.id), second = try f.record(next)
        try store.transitionWorkflow(f.workflow.id, to: .cancelled, expectedRevision: f.workflow.revision)
        #expect(throws: WorkflowError.conflict) { try store.saveRetrospective(second, source: next) }
        #expect(try store.retrospectives().isEmpty)
    }
    @Test(arguments: [WorkflowStoreFaultPoint.afterRecordWrite, .beforeCommit, .afterCommit])
    func retrospectiveUncertainSaveReopensAtomically(point: WorkflowStoreFaultPoint) throws {
        let f = try RetrospectiveFixture(); defer { f.remove() }
        try f.open().close()
        let store = try WorkflowStore.open(storageDirectory: f.root, fault: { if $0 == point { throw WorkflowStoreError.storageBlocked } })
        let source = try store.retrospectiveSource(f.workflow.id), record = try f.record(source)
        #expect(throws: WorkflowStoreError.storageBlocked) { try store.saveRetrospective(record, source: source) }
        #expect(store.storageBlocked); store.close()
        let reopened = try WorkflowStore.open(storageDirectory: f.root); defer { reopened.close() }
        #expect(try reopened.retrospectives().count == (point == .afterCommit ? 1 : 0))
        #expect(try reopened.saveRetrospective(record, source: source) == record)
        #expect(try reopened.retrospectives().count == 1)
    }
    @Test(arguments: ["payload", "missing-event", "missing-record"])
    func retrospectiveCorruptHistoryDoesNotBecomeEmpty(kind: String) throws {
        let f = try RetrospectiveFixture(); defer { f.remove() }
        let store = try f.open(), source = try store.retrospectiveSource(f.workflow.id)
        _ = try store.saveRetrospective(f.record(source), source: source); store.close()
        var db: OpaquePointer?
        try #require(sqlite3_open(f.root.appendingPathComponent("Workflows/v1/workflow.sqlite").path, &db) == SQLITE_OK)
        let sql: String
        switch kind {
        case "payload": sql = "UPDATE metadata SET payload=x'00' WHERE key LIKE 'retrospective:%'"
        case "missing-event": sql = "DELETE FROM events WHERE source_event_id LIKE 'retrospective:%'"
        default: sql = "DELETE FROM metadata WHERE key LIKE 'retrospective:%'"
        }
        let result = sqlite3_exec(db, sql, nil, nil, nil); sqlite3_close(db)
        try #require(result == SQLITE_OK)
        #expect(throws: WorkflowStoreError.corrupt) { try WorkflowStore.open(storageDirectory: f.root) }
    }
}

private struct RetrospectiveMissingUsageReader: WorkflowUsageReader {
    func usage(_ dispatch: WorkflowDispatch) async throws -> WorkflowUsageReport? { nil }
}

struct RetrospectiveFixture {
    let root: URL
    let project = WorkflowProject(repositoryIdentity: "synthetic-retrospective", targetRef: "refs/heads/main", isSynthetic: true)
    let workflow: WorkflowRecord
    init() throws {
        root = URL(fileURLWithPath: RuntimePath.canonical(FileManager.default.temporaryDirectory.appendingPathComponent("workflow-retrospective-\(UUID())")))
        workflow = .init(projectID: project.id, goal: "합성 회고 근거")
    }
    func open() throws -> WorkflowStore {
        let store = try WorkflowStore.open(storageDirectory: root)
        try store.saveProject(project); try store.createWorkflow(workflow); return store
    }
    func record(_ source: WorkflowRetrospectiveSource, id: UUID = UUID()) throws -> WorkflowRetrospectiveRecord {
        try WorkflowRetrospectiveService.collect(.init(id: id, workflowID: workflow.id, expectedRevision: source.workflow.revision), source: source,
            detail: .init(workflow: source.workflow, usage: nil, recoveries: [], reviews: [], requests: [], issues: [], sampledAt: Date()))
    }
    func remove() { try? FileManager.default.removeItem(at: root) }
}
