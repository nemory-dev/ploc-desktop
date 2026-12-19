import Foundation
import PlocCore
import Testing
@testable import PlocRuntime
@testable import PlocDesktop

@MainActor struct WorkflowPlanningTests {
    @Test func workflowDraftCreationDoesNotCallPlanner() async throws {
        let engine = try PlanningUIEngine(), model = WorkflowAppModel(engine: engine, interval: .seconds(60))
        await model.open()
        await model.createTask(projectID: engine.projectID, goal: "미실행 B")
        #expect(model.selectedID == engine.record.id)
        #expect(await engine.creations == ["미실행 B"])
        #expect(await engine.generations == 0)
        #expect(await engine.approvals.isEmpty)
        #expect(await model.prepareToQuit())
    }
    @Test func workflowUnacceptedApprovalIsQueriedWithoutResubmission() async throws {
        let engine = try PlanningUIEngine(receipt: .notAccepted), model = WorkflowAppModel(engine: engine, interval: .seconds(60))
        await model.open(); model.select(engine.record.id); await model.preparePlanApproval(dispositions: [])
        let request = try #require(model.pendingPlanApproval)
        let first = Task { await model.startPlan() }
        await engine.waitForStart(); await engine.release(); await first.value
        await model.startPlan()
        #expect(await engine.approvals == [request])
        #expect(await engine.receiptQueries == [request])
        #expect(model.pendingPlanApproval == nil && !model.planSubmissionUncertain)
        #expect(model.actionError?.contains("접수되지 않았습니다") == true)
        #expect(await model.prepareToQuit())
    }

    @Test func workflowPlanningRecoveryKeepsOriginalChoiceAcrossDuplicateClicks() async throws {
        let engine = try PlanningUIEngine(), model = WorkflowAppModel(engine: engine, interval: .seconds(60))
        await model.open(); model.select(engine.record.id); await model.inspect()
        let request = try #require(model.detail?.planningRecovery)
        let first = Task { await model.resolvePlanning(request, reason: "원래 결과 확인") }
        await engine.waitForStart()
        await model.resolvePlanning(request, reason: "다른 이유")
        #expect(await engine.resolutions.count == 1)
        #expect(!(await model.prepareToQuit()))
        await engine.release(); await first.value
        #expect(model.pendingPlanningRecovery?.reason == "원래 결과 확인")
        await model.resolvePlanning(request, reason: "다른 이유")
        #expect(await engine.resolutions.count == 1)
        await model.resolvePlanning(request, reason: "원래 결과 확인")
        #expect(await engine.resolutions.count == 2)
        #expect(model.pendingPlanningRecovery == nil)
        #expect(await model.prepareToQuit())
    }
    @Test func workflowCreatingTaskDoesNotApproveOrStartIt() async throws {
        let engine = try PlanningUIEngine(), model = WorkflowAppModel(engine: engine, interval: .seconds(60))
        await model.open()
        await model.createTask(projectID: engine.projectID, goal: "새 작업", planImmediately: true)
        #expect(model.selectedID == engine.record.id)
        #expect(await engine.creations == ["새 작업"])
        #expect(await engine.generations == 1)
        #expect(await engine.approvals.isEmpty)
        await model.preparePlanApproval(dispositions: [])
        #expect(model.pendingPlanApproval?.planID == engine.record.plans.last?.id)
        #expect(await engine.approvals.isEmpty)
        #expect(await model.prepareToQuit())
    }
    @Test func workflowPlanDuplicateClickKeepsOriginalApprovalAndBlocksQuit() async throws {
        let engine = try PlanningUIEngine(), model = WorkflowAppModel(engine: engine, interval: .seconds(60))
        await model.open(); model.select(engine.record.id)
        await model.preparePlanApproval(dispositions: [])
        let request = try #require(model.pendingPlanApproval)
        let first = Task { await model.startPlan() }
        await engine.waitForStart()
        await model.startPlan()
        #expect(await engine.approvals == [request])
        #expect(!(await model.prepareToQuit()))
        await engine.release(); await first.value
        #expect(model.planSubmissionUncertain && model.pendingPlanApproval == request)
        #expect(model.actionError != nil)
        await model.startPlan()
        #expect(await engine.approvals == [request])
        #expect(await engine.receiptQueries == [request])
        #expect(!model.planSubmissionUncertain && model.pendingPlanApproval == nil)
        #expect(await model.prepareToQuit())
    }
}

private actor PlanningUIEngine: WorkflowPlanningAppEngine {
    nonisolated let record: WorkflowRecord
    nonisolated let projectID = UUID()
    var creations: [String] = [], approvals: [WorkflowPlanApprovalRequest] = []
    var generations = 0
    var receiptQueries: [WorkflowPlanApprovalRequest] = []
    var resolutions: [WorkflowPlanningRecovery] = []
    let receipt: WorkflowPlanApprovalReceipt
    let recovery: WorkflowPlanningRecovery
    private var started: CheckedContinuation<Void, Never>?, pending: CheckedContinuation<Void, Never>?
    private var entered = false
    init(receipt: WorkflowPlanApprovalReceipt = .accepted) throws {
        var value = WorkflowRecord(projectID: projectID, goal: "합성 UI")
        value.plans = [try .init(workflowID: value.id, version: 1, steps: [.init(role: .implementation, allowedPaths: ["src"], validationIDs: ["test"])])]
        try value.transition(to: .planning, expectedRevision: 0)
        try value.transition(to: .awaitingPlanApproval, expectedRevision: 1)
        record = value
        self.receipt = receipt
        recovery = .init(workflowID: value.id, workflowRevision: value.revision, callID: UUID(), status: .completed,
            evidenceDigest: String(repeating: "a", count: 64), message: "원래 결과 확인")
    }
    func snapshot(observing: Bool) throws -> WorkflowWorkspaceSnapshot { .init(workflows: [record], commands: [], issues: [], sampledAt: Date()) }
    func inspect(_ workflowID: UUID) throws -> WorkflowWorkspaceDetail {
        .init(workflow: record, usage: nil, recoveries: [], reviews: [], requests: [], issues: [], sampledAt: Date(), planningRecovery: recovery)
    }
    func confirm(_ recovery: WorkflowWorkspaceRecovery, confirmation: WorkflowTerminationConfirmation) throws { throw WorkflowError.invalidValue }
    func decide(_ request: WorkflowCandidateReviewRequest, id: UUID, action: WorkflowCandidateReviewDecision.Action, dispositions: [WorkflowReviewDisposition], reason: String) throws { throw WorkflowError.invalidValue }
    func pause(_ workflowID: UUID, revision: UInt64) throws { throw WorkflowError.invalidValue }
    func stop(_ workflowID: UUID, revision: UInt64) throws { throw WorkflowError.invalidValue }
    func close() {}
    func planningProjects() -> [WorkflowPlanningProject] { [] }
    func createWorkflow(projectID: UUID, goal: String) -> UUID { creations.append(goal); return record.id }
    func generatePlan(_ id: UUID, revision: UInt64) { generations += 1 }
    func replacePlanSteps(_ id: UUID, revision: UInt64, steps: [WorkflowStep]) {}
    func planApproval(_ id: UUID, dispositions: [WorkflowReviewDisposition]) throws -> WorkflowPlanApprovalRequest {
        let plan = record.plans[0], hash = String(repeating: "a", count: 64)
        let binding = WorkflowReviewBinding(planHash: plan.digest, baseOID: String(repeating: "b", count: 40), instructionVersion: 1, testConfigurationVersion: 1, manifestDigest: hash)
        return try WorkflowPlanGate(plan: plan, binding: binding,
            review: .init(schemaVersion: 1, binding: binding, coverage: .init(complete: true, omissions: []), findings: [], verdict: .accept),
            scopeDigest: hash, readOnlyVerified: true, inputComplete: true, dispositions: dispositions).approval(workflowRevision: record.revision)
    }
    func approvePlan(_ request: WorkflowPlanApprovalRequest) async throws {
        approvals.append(request)
        if approvals.count == 1 {
            entered = true; started?.resume(); started = nil
            await withCheckedContinuation { pending = $0 }
            throw WorkflowError.conflict
        }
    }
    func planApprovalReceipt(_ request: WorkflowPlanApprovalRequest) async throws -> WorkflowPlanApprovalReceipt {
        receiptQueries.append(request); return receipt
    }
    func resolvePlanningRecovery(_ request: WorkflowPlanningRecovery, reason: String) async throws {
        resolutions.append(request)
        if resolutions.count == 1 {
            entered = true; started?.resume(); started = nil
            await withCheckedContinuation { pending = $0 }
            throw WorkflowError.conflict
        }
    }
    func resumeApprovedPlan(_ request: WorkflowPlanStartRecovery) async throws { throw WorkflowError.invalidValue }
    func confirmPlanningTermination(_ request: WorkflowPlanningRecovery, confirmation: WorkflowTerminationConfirmation) async throws { throw WorkflowError.invalidValue }
    func waitForStart() async { if !entered { await withCheckedContinuation { started = $0 } } }
    func release() { pending?.resume(); pending = nil }
}
