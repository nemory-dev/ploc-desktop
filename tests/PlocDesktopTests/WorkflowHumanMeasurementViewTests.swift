import Foundation
import PlocCore
import Testing
@testable import PlocRuntime
@testable import PlocDesktop

@MainActor struct WorkflowHumanMeasurementViewTests {
    @Test func commonTimerUIKeepsScopeAndP7TotalsSeparate() async throws {
        let engine = HumanMeasurementUIEngine(), workflowID = UUID()
        let model = WorkflowHumanMeasurementModel(workflowID: workflowID, engine: engine)
        await model.load()
        let scope = WorkflowHumanCommonBlock(studyID: UUID(), blockID: UUID()), id = UUID()
        await model.submit(.start(intervalID: id, kind: .work), commonBlock: scope)
        #expect(model.projection?.active?.commonBlock == scope)
        await model.submit(.stop(intervalID: id))
        #expect(model.projection?.commonMinutes(for: scope) == 0)
        #expect(model.projection?.minutes(for: workflowID, kind: .work) == nil)
        #expect(model.pending == nil && model.error == nil)
    }
    @Test func humanMeasurementUIUsesWorkspaceWithoutDispatchingOrChangingTask() async throws {
        let root = URL(fileURLWithPath: RuntimePath.canonical(FileManager.default.temporaryDirectory.appendingPathComponent("human-ui-\(UUID())")))
        defer { try? FileManager.default.removeItem(at: root) }
        let store = try WorkflowStore.open(storageDirectory: root)
        let project = WorkflowProject(repositoryIdentity: "synthetic-human-ui", targetRef: "refs/heads/main", isSynthetic: true)
        let workflow = WorkflowRecord(projectID: project.id, goal: "사람 측정 UI 합성 작업")
        try store.saveProject(project); try store.createWorkflow(workflow)
        let runtime = try WorkflowRuntimeBinding(store: store, launch: { _ in throw WorkflowError.invalidTransition })
        let workspace = WorkflowWorkspace(store: store, runtime: runtime, coordinator: try .init(store: store, driver: runtime))
        let app = WorkflowAppModel(engine: workspace, interval: .seconds(60))
        await app.open(); app.select(workflow.id)
        let model = WorkflowHumanMeasurementModel(workflowID: workflow.id, engine: try #require(app.humanMeasurementEngine))
        await model.load()
        let id = UUID()
        await model.submit(.start(intervalID: id, kind: .work))
        #expect(model.projection?.active?.id == id)
        await model.submit(.stop(intervalID: id))
        #expect(model.projection?.active == nil)
        await model.submit(.survey(.init(satisfaction: 4)))
        #expect(model.projection?.survey(for: workflow.id)?.satisfaction == 4)
        #expect(try store.loadWorkflow(workflow.id) == workflow)
        #expect(try store.commands(workflowID: workflow.id).isEmpty)
        #expect(WorkflowHumanMeasurementText.minutes(nil) == "미확인")
        #expect(WorkflowHumanMeasurementText.reuse(nil) == "미응답")
        #expect(await app.prepareToQuit())
    }
    @Test func humanMeasurementUIRequiresLoadAndPreservesMissingSurvey() async throws {
        let engine = HumanMeasurementUIEngine(), id = UUID()
        let model = WorkflowHumanMeasurementModel(workflowID: id, engine: engine)
        await model.submit(.survey(.init(satisfaction: 5)))
        #expect(await engine.writes == 0)
        await model.load()
        try #require(model.snapshot != nil)
        #expect(model.projection?.survey(for: id) == nil)
        await model.submit(.survey(.init(managementBurden: 3)))
        #expect(model.projection?.survey(for: id)?.satisfaction == nil)
        #expect(model.projection?.survey(for: id)?.managementBurden == 3)
        #expect(model.error == nil && model.pending == nil)
    }
    @Test(arguments: ["saved-error", "unsaved-error", "foreign-read", "foreign-write"])
    func humanMeasurementUIResolvesUncertainSaveByReadOnly(mode: String) async throws {
        let engine = HumanMeasurementUIEngine(mode: mode), id = UUID()
        let model = WorkflowHumanMeasurementModel(workflowID: id, engine: engine)
        await model.load()
        if mode == "foreign-read" {
            #expect(model.snapshot == nil && model.error != nil); return
        }
        await model.submit(.survey(.init(satisfaction: 4)))
        #expect(model.pending != nil && model.error != nil)
        #expect(model.snapshot == nil)
        await model.submit(.survey(.init(satisfaction: 5)))
        #expect(await engine.writes == 1)
        await model.load()
        #expect(model.pending == nil)
        #expect(model.projection?.survey(for: id)?.satisfaction == (mode == "unsaved-error" ? nil : 4))
        #expect(await engine.writes == 1)
    }
    @Test func humanMeasurementUIDiscardsCancelledReadAndBlocksDuplicateSave() async throws {
        let engine = HumanMeasurementUIEngine(mode: "delay"), id = UUID()
        let model = WorkflowHumanMeasurementModel(workflowID: id, engine: engine)
        let reading = Task { await model.load() }
        await engine.waitForRead(); reading.cancel(); await engine.release(); await reading.value
        #expect(model.snapshot == nil)
        await model.load()
        let writing = Task { await model.submit(.survey(.init(reuse: .yes))) }
        await engine.waitForWrite()
        await model.submit(.survey(.init(reuse: .no)))
        #expect(await engine.writes == 1)
        await engine.release(); await writing.value
        #expect(model.projection?.survey(for: id)?.reuse == .yes)
    }
}

private actor HumanMeasurementUIEngine: WorkflowHumanMeasurementEngine {
    var ledger = WorkflowHumanLedger()
    let mode: String, epoch = UUID()
    var writes = 0, reads = 0
    var waiting: CheckedContinuation<Void, Never>?
    init(mode: String = "normal") { self.mode = mode }
    func humanMeasurement(_ workflowID: UUID) async throws -> WorkflowHumanSnapshot {
        reads += 1
        if mode == "delay" && reads == 1 { await withCheckedContinuation { waiting = $0 } }
        return value(mode == "foreign-read" ? UUID() : workflowID)
    }
    func recordHumanMeasurement(_ command: WorkflowHumanCommand) async throws -> WorkflowHumanSnapshot {
        writes += 1
        if mode == "delay" { await withCheckedContinuation { waiting = $0 } }
        if mode != "unsaved-error" { ledger = try ledger.appending(command, at: clock) }
        if mode.hasSuffix("error") { throw WorkflowError.conflict }
        return value(mode == "foreign-write" ? UUID() : command.workflowID)
    }
    var clock: WorkflowClockSample { .init(utc: Date(timeIntervalSince1970: 100), epoch: epoch, monotonicSeconds: 100) }
    func value(_ id: UUID) -> WorkflowHumanSnapshot { .init(workflowID: id, ledger: ledger, sampledAt: clock) }
    func waitForRead() async { while waiting == nil { await Task.yield() } }
    func waitForWrite() async { while waiting == nil { await Task.yield() } }
    func release() { waiting?.resume(); waiting = nil }
}
