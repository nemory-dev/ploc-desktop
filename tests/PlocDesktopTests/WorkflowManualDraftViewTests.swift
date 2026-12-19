import Foundation
import PlocCore
import Testing
@testable import PlocRuntime
@testable import PlocDesktop

@MainActor struct WorkflowManualDraftViewTests {
    @Test func humanDraftFormPreservesChosenIDsRolesAndDiamondDependencies() throws {
        let form = manualForm(), projectID = UUID()
        let request = try form.request(projectID: projectID, allowedPaths: ["src"], validationIDs: ["test"])
        #expect(request.workflowID.uuidString == form.workflowID && request.plan.id.uuidString == form.planID)
        #expect(request.projectID == projectID && request.goal == form.goal)
        #expect(request.plan.steps.map(\.role) == [.planning, .implementation, .implementation, .review])
        #expect(request.plan.steps[3].dependencies == [request.plan.steps[1].id, request.plan.steps[2].id])
        #expect(request.plan.steps.map(\.id) == form.steps.compactMap { UUID(uuidString: $0.stepID) })
    }

    @Test func humanDraftFormRejectsCyclesMissingSelectionsAndForeignScope() throws {
        for change in 0..<8 {
            var form = manualForm()
            switch change {
            case 0: form.steps[0].dependencies = [form.steps[3].id]
            case 1: form.steps[0].role = nil
            case 2: form.steps[0].stepID = form.steps[1].stepID
            case 3: form.steps[0].paths = "private"
            case 4: form.steps[0].validationIDs = ["foreign"]
            case 5: form.steps[0].dependencies = [UUID()]
            case 6: form.goal = " \n "
            default: form.workflowID = "잘못된 ID"
            }
            #expect(throws: (any Error).self) { try form.request(projectID: UUID(), allowedPaths: ["src"], validationIDs: ["test"]) }
        }
    }
    @Test func lostDraftResponseBlocksNewWriteAndQueriesOriginalIdentity() async throws {
        let request = try draftRequest(), engine = ManualDraftUIEngine(mode: .lostAfterSave)
        let model = WorkflowManualDraftModel(engine: engine)
        await model.load(); await model.save(request)
        #expect(model.pending == request && !model.canSave && model.saved == nil)
        await model.save(try draftRequest())
        #expect(await engine.creations == [request])
        await model.load()
        #expect(model.pending == nil && model.saved == request.record())
        #expect(await engine.queries == [request])
        #expect(await engine.creations == [request])
    }

    @Test func absentDraftResponseRequiresExplicitRetryAndDoesNotInventSavedRecord() async throws {
        let request = try draftRequest(), engine = ManualDraftUIEngine(mode: .lostBeforeSave)
        let model = WorkflowManualDraftModel(engine: engine)
        await model.load(); await model.save(request); await model.load()
        #expect(model.pending == nil && model.saved == nil && model.canSave)
        #expect(await engine.creations == [request])
    }

    @Test func foreignSavedResponseCannotUnlockDraftCreation() async throws {
        let request = try draftRequest(), engine = ManualDraftUIEngine(mode: .foreign)
        let model = WorkflowManualDraftModel(engine: engine)
        await model.load(); await model.save(request)
        #expect(model.pending == request && model.saved == nil && model.error != nil)
        await model.load()
        #expect(model.pending == request && !model.canSave && !model.loaded)
    }

    @Test func duplicateClickAndCancellationAfterSaveKeepOriginalRequestUntilReload() async throws {
        let request = try draftRequest(), engine = ManualDraftUIEngine(mode: .suspended)
        let model = WorkflowManualDraftModel(engine: engine)
        await model.load()
        let task = Task { await model.save(request) }
        await engine.waitForSave()
        await model.save(try draftRequest()); await model.load()
        #expect(await engine.creations == [request])
        #expect(model.busy && model.pending == request)
        task.cancel(); await engine.release(); await task.value
        #expect(model.pending == request && model.saved == nil && !model.canSave)
        await engine.failReads(true); await model.load()
        #expect(model.pending == request && !model.loaded)
        await engine.failReads(false); await model.load()
        #expect(model.pending == nil && model.saved == request.record())
        #expect(await engine.creations == [request])
    }
}

private func manualForm() -> WorkflowManualDraftForm {
    var form = WorkflowManualDraftForm(); form.goal = "사람 지정 diamond"
    form.steps = [WorkflowRole.planning, .implementation, .implementation, .review].map { role in
        var step = WorkflowManualDraftStep(); step.role = role; step.paths = "src/a.txt"; step.validationIDs = ["test"]; return step
    }
    form.steps[1].dependencies = [form.steps[0].id]; form.steps[2].dependencies = [form.steps[0].id]
    form.steps[3].dependencies = [form.steps[1].id, form.steps[2].id]
    return form
}

private func draftRequest() throws -> WorkflowManualDraftRequest {
    try .init(workflowID: UUID(), projectID: UUID(), goal: "수동 초안", planID: UUID(),
        steps: [.init(role: .implementation, allowedPaths: ["src"], validationIDs: ["test"])])
}

private actor ManualDraftUIEngine: WorkflowManualDraftEngine {
    enum Mode { case saved, lostAfterSave, lostBeforeSave, foreign, suspended }
    let mode: Mode
    var creations: [WorkflowManualDraftRequest] = [], queries: [WorkflowManualDraftRequest] = []
    var stored: WorkflowRecord?
    var readFailure = false
    private var entered = false
    private var waiter: CheckedContinuation<Void, Never>?
    private var continuation: CheckedContinuation<Void, Never>?
    init(mode: Mode) { self.mode = mode }
    func planningProjects() -> [WorkflowPlanningProject] { [] }
    func snapshot(observing: Bool) -> WorkflowWorkspaceSnapshot {
        .init(workflows: [stored].compactMap { $0 }, commands: [], issues: [], sampledAt: Date())
    }
    func manualMeasurementDraft(_ request: WorkflowManualDraftRequest) throws -> WorkflowRecord? {
        queries.append(request)
        if readFailure { throw WorkflowError.conflict }
        return stored
    }
    func createManualMeasurementDraft(_ request: WorkflowManualDraftRequest) async throws -> WorkflowRecord {
        creations.append(request)
        if mode == .lostBeforeSave { throw WorkflowError.conflict }
        stored = request.record()
        if mode == .suspended {
            entered = true; waiter?.resume(); waiter = nil
            await withCheckedContinuation { continuation = $0 }
        }
        if mode == .foreign { stored = try draftRequest().record() }
        if mode == .lostAfterSave { throw WorkflowError.conflict }
        return stored!
    }
    func waitForSave() async { if !entered { await withCheckedContinuation { waiter = $0 } } }
    func release() { continuation?.resume(); continuation = nil }
    func failReads(_ value: Bool) { readFailure = value }
}
