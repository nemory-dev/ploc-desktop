import Foundation
import PlocCore
import Testing
@testable import PlocRuntime
@testable import PlocDesktop

@MainActor struct WorkflowRetrospectiveViewTests {
    @Test func retrospectiveUIOpensStoredEvidenceAndFiltersWithoutExecution() async throws {
        let root = URL(fileURLWithPath: RuntimePath.canonical(FileManager.default.temporaryDirectory.appendingPathComponent("retrospective-ui-\(UUID())")))
        defer { try? FileManager.default.removeItem(at: root) }
        let store = try WorkflowStore.open(storageDirectory: root)
        let project = WorkflowProject(repositoryIdentity: "synthetic-retrospective-ui", targetRef: "refs/heads/main", isSynthetic: true)
        let workflow = WorkflowRecord(projectID: project.id, goal: "회고 목록과 근거 열기")
        try store.saveProject(project); try store.createWorkflow(workflow)
        let runtime = try WorkflowRuntimeBinding(store: store, launch: { _ in throw WorkflowError.invalidTransition })
        let workspace = WorkflowWorkspace(store: store, runtime: runtime, coordinator: try .init(store: store, driver: runtime))
        let model = WorkflowRetrospectiveModel(engine: workspace)
        await model.load(); await model.capture(workflow)
        let saved = try #require(model.selected)
        #expect(saved.capture.workflowID == workflow.id && saved.evidence.count >= 3)
        #expect(model.pending == nil && model.error == nil)
        model.query = "다른 작업"; #expect(model.filtered.isEmpty)
        model.query = "근거"; #expect(model.filtered.count == 1)
        #expect(try store.loadWorkflow(workflow.id) == workflow)
        #expect(try store.commands(workflowID: workflow.id).isEmpty)
        await workspace.close()
        let reopened = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: root))
        let restored = WorkflowRetrospectiveModel(engine: reopened)
        await restored.load(); restored.selectedID = saved.id
        #expect(restored.selected == saved)
        await reopened.close()
    }
    @Test(arguments: ["saved-error", "unsaved-error", "foreign-write"])
    func retrospectiveUIResolvesUncertainSaveByReadOnly(mode: String) async throws {
        let engine = RetrospectiveUIEngine(mode: mode)
        let workflow = engine.workflow
        let model = WorkflowRetrospectiveModel(engine: engine)
        await model.load(); await model.capture(workflow)
        #expect(model.pending != nil && model.error != nil)
        await model.capture(workflow)
        #expect(await engine.writes == 1)
        await model.load()
        #expect(model.pending == nil && model.error == nil)
        #expect(model.records.count == (mode == "unsaved-error" ? 0 : 1))
        #expect(await engine.writes == 1)
    }
    @Test func retrospectiveUIBlocksDuplicatesAndDiscardsCancelledRead() async throws {
        let engine = RetrospectiveUIEngine(mode: "delay"), model = WorkflowRetrospectiveModel(engine: RetrospectiveUIEngine())
        await model.capture(.init(projectID: UUID(), goal: "조회 전"))
        #expect(model.records.isEmpty)
        let delayed = WorkflowRetrospectiveModel(engine: engine)
        let read = Task { await delayed.load() }
        await engine.wait(); read.cancel(); await engine.release(); await read.value
        #expect(!delayed.loaded)
        await delayed.load()
        let workflow = engine.workflow
        let write = Task { await delayed.capture(workflow) }
        await engine.wait(); await delayed.capture(workflow)
        #expect(await engine.writes == 1)
        await engine.release(); await write.value
        #expect(delayed.records.count == 1)
    }
    @Test func retrospectiveUIRejectsForeignProjectDuringPendingRead() async throws {
        let engine = RetrospectiveUIEngine(mode: "foreign-read")
        let pending = WorkflowRetrospectiveModel(engine: engine)
        await pending.load(); await pending.capture(engine.workflow)
        #expect(pending.pending != nil)
        await pending.load()
        #expect(pending.pending != nil && pending.error != nil && !pending.loaded)
        #expect(pending.records.isEmpty)
        #expect(await engine.writes == 1)
    }
}

private actor RetrospectiveUIEngine: WorkflowRetrospectiveEngine {
    let mode: String
    let workflow = WorkflowRecord(projectID: UUID(), goal: "합성 작업")
    var records: [WorkflowRetrospectiveRecord] = []
    var writes = 0, reads = 0
    var waiting: CheckedContinuation<Void, Never>?
    init(mode: String = "normal") { self.mode = mode }
    func retrospectives() async throws -> [WorkflowRetrospectiveRecord] {
        reads += 1
        if mode == "delay" && reads == 1 { await withCheckedContinuation { waiting = $0 } }
        return records
    }
    func captureRetrospective(_ capture: WorkflowRetrospectiveCapture) async throws -> WorkflowRetrospectiveRecord {
        writes += 1
        if mode == "delay" { await withCheckedContinuation { waiting = $0 } }
        let item = try WorkflowRetrospectiveEvidence(id: "workflow:\(capture.workflowID)", kind: .result,
            sourceIDs: [capture.workflowID.uuidString], title: "작업 결과", value: ["state": "failed"])
        func value(_ request: WorkflowRetrospectiveCapture) -> WorkflowRetrospectiveRecord {
            .init(capture: request, projectID: mode == "foreign-read" ? UUID() : workflow.projectID, goal: workflow.goal, workflowState: workflow.state,
                capturedAt: Date(), sourceDigest: WorkflowDigest.hash(Data()), evidence: [item], issues: [])
        }
        let saved = value(capture)
        if mode != "unsaved-error" { records.append(saved) }
        if mode.hasSuffix("error") { throw WorkflowError.conflict }
        return mode == "foreign-write" ? value(.init(workflowID: UUID(), expectedRevision: 0)) : saved
    }
    func wait() async { while waiting == nil { await Task.yield() } }
    func release() { waiting?.resume(); waiting = nil }
}
