import Foundation
import PlocCore
import PlocRuntimeProtocol
import Testing
@testable import PlocRuntime
@testable import PlocDesktop

@MainActor struct WorkflowInboxTests {
    @Test func nestedRequestRoundTripRestoresFilteredRowThenOriginalWorkflowWithoutSending() async throws {
        let engine = InboxUIEngine(secret: true), model = WorkflowAppModel(engine: engine, interval: .seconds(60))
        await model.open()
        let original = try #require(model.workflows.first)
        let request = try #require(model.providerRequests.first)
        #expect(original.id != request.dispatch.workflowID)
        model.select(original.id)
        await model.inspect()
        model.openInbox(from: .detailInbox)
        let filter = WorkflowInboxFilter(projectID: request.dispatch.projectID, history: true, query: "합성")
        model.inboxFilter = filter
        model.openWorkflowFromInbox(request.dispatch.workflowID, at: .request(request.id), request: request)
        #expect(!model.showsInbox && model.selectedID == request.dispatch.workflowID)
        await model.returnFromWorkflowLink()
        #expect(model.showsInbox && model.inboxFilter == filter && model.navigationFocus?.anchor == .request(request.id))
        #expect(model.visibleInboxRequests.map(\.id) == [request.id])
        let submitted = Task { await model.answer(request, allow: true, answers: ["q": "synthetic-secret"]) }
        await engine.waitForAnswer(); await engine.releaseAnswer(); await submitted.value
        #expect(model.navigationFocus?.anchor == .receipt(request.id))
        await engine.changeRequest(.removed)
        await model.checkAnswer(request.id)
        #expect(model.navigationFocus?.anchor == .returnLink)
        #expect(!String(reflecting: model.returnLocations).contains("synthetic-secret"))
        await model.returnFromWorkflowLink()
        #expect(!model.showsInbox && model.selectedID == original.id && model.detail?.workflow.id == original.id)
        #expect(model.navigationFocus?.anchor == .detailInbox && model.workflowBackLabel == nil)
        #expect(await engine.answers == 1)
        #expect(await engine.queries == 1)
        #expect(await model.prepareToQuit())
    }

    @Test(arguments: InboxChange.allCases)
    func staleRequestOnReturnFallsBackWithoutReplayingInput(change: InboxChange) async throws {
        let engine = InboxUIEngine(secret: true), model = WorkflowAppModel(engine: engine, interval: .seconds(60))
        await model.open()
        let original = try #require(model.visibleInboxRequests.first)
        model.openWorkflowFromInbox(original.dispatch.workflowID, at: .request(original.id), request: original)
        await engine.changeRequest(change)
        await model.returnFromWorkflowLink()
        #expect(model.showsInbox && model.navigationFocus?.anchor == .inboxSearch)
        #expect(model.navigationNotice != nil && model.returnLocations.isEmpty)
        await model.answer(original, allow: true, answers: ["q": "synthetic-secret"])
        #expect(await engine.answers == 0 && model.pendingProviderAnswers.isEmpty)
        #expect(await model.prepareToQuit())
    }

    @Test func directSidebarSelectionDiscardsRequestReturnPath() async throws {
        let model = WorkflowAppModel(engine: InboxUIEngine(), interval: .seconds(60))
        await model.open()
        let request = try #require(model.visibleInboxRequests.first)
        model.openWorkflowFromInbox(request.dispatch.workflowID, at: .request(request.id), request: request)
        let other = try #require(model.workflows.first?.id)
        model.select(other)
        await model.returnFromWorkflowLink()
        #expect(!model.showsInbox && model.selectedID == other && model.workflowBackLabel == nil)
        #expect(await model.prepareToQuit())
    }

    @Test func lateInboxRefreshCannotReplaceANewlySelectedWorkflow() async throws {
        let engine = InboxUIEngine(), model = WorkflowAppModel(engine: engine, interval: .seconds(60))
        await model.open()
        let request = try #require(model.providerRequests.first), other = try #require(model.workflows.first)
        model.openWorkflowFromInbox(request.dispatch.workflowID, at: .request(request.id), request: request)
        let entered = AsyncStream<Void>.makeStream(), resume = AsyncStream<Void>.makeStream()
        await engine.beforeNextSnapshot {
            entered.continuation.yield(())
            for await _ in resume.stream { break }
        }
        let returning = Task { await model.returnFromWorkflowLink() }
        for await _ in entered.stream { break }
        model.select(other.id)
        resume.continuation.yield(())
        await returning.value
        #expect(model.selectedID == other.id && !model.showsInbox && model.returnLocations.isEmpty)
        #expect(model.navigationFocus == nil && model.navigationNotice == nil)
        #expect(await model.prepareToQuit())
    }

    @Test func cancelledReturnDuringPollingLeavesOriginalLinkAvailable() async throws {
        let engine = InboxUIEngine(), model = WorkflowAppModel(engine: engine, interval: .seconds(60))
        await model.open()
        let original = try #require(model.workflows.first)
        model.select(original.id)
        model.openInbox(from: .detailInbox)
        let entered = AsyncStream<Void>.makeStream(), resume = AsyncStream<Void>.makeStream()
        await engine.beforeNextSnapshot {
            entered.continuation.yield(())
            for await _ in resume.stream { break }
        }
        let poll = Task { await model.refresh() }
        for await _ in entered.stream { break }
        let returning = Task { await model.returnFromWorkflowLink() }
        for await active in model.$isReturningFromWorkflow.values where active { break }
        returning.cancel()
        await returning.value
        #expect(model.showsInbox && model.canReturnFromWorkflow && model.returnLocations.count == 1)
        resume.continuation.finish()
        await poll.value
        await model.returnFromWorkflowLink()
        #expect(model.selectedID == original.id && !model.showsInbox && model.returnLocations.isEmpty)
        #expect(await model.prepareToQuit())
    }

    @Test func lateRestoredDetailCannotOverwriteTheNextWorkflow() async throws {
        let engine = InboxUIEngine(), model = WorkflowAppModel(engine: engine, interval: .seconds(60))
        await model.open()
        let origin = try #require(model.workflows.first), other = try #require(model.workflows.last)
        model.select(origin.id)
        await model.inspect()
        model.openInbox(from: .detailInbox)
        await engine.base.delayInspection()
        let returning = Task { await model.returnFromWorkflowLink() }
        await engine.base.waitForInspection()
        model.select(other.id)
        await engine.base.releaseInspection()
        await returning.value
        #expect(model.selectedID == other.id && model.detail == nil && model.navigationFocus == nil)
        await model.inspect()
        #expect(model.detail?.workflow.id == other.id)
        #expect(await model.prepareToQuit())
    }

    @Test func sourceDismissalChecksWallClockAndObservationBeforeRestoringFocus() async throws {
        let engine = InboxUIEngine(), model = WorkflowAppModel(engine: engine, interval: .seconds(60))
        await model.open()
        let request = try #require(model.providerRequests.first)
        let entry = model.navigationGeneration
        _ = try await model.requestSource(request)
        await model.restoreRequestSource(request, entry: entry)
        #expect(model.navigationFocus?.anchor == .source(request.id))
        await engine.markRequestObservationIncomplete()
        await model.restoreRequestSource(request, entry: entry)
        #expect(model.availability == .partial && model.navigationFocus?.anchor == .inboxHeading)
        await engine.changeRequest(.expired)
        await engine.clearObservationIssues()
        await model.restoreRequestSource(request, entry: entry)
        #expect(model.availability == .ready && model.navigationFocus?.anchor == .inboxHeading)
        model.select(request.dispatch.workflowID)
        await model.restoreRequestSource(request, entry: entry)
        #expect(model.navigationFocus == nil && !model.showsInbox)
        #expect(await engine.answers == 0)
        #expect(await model.prepareToQuit())
    }

    @Test func failedObservationOnReturnKeepsFiltersAndOffersSafeFocus() async throws {
        let engine = InboxUIEngine(), model = WorkflowAppModel(engine: engine, interval: .seconds(60))
        await model.open()
        let request = try #require(model.providerRequests.first)
        model.inboxFilter.query = "합성"
        model.openWorkflowFromInbox(request.dispatch.workflowID, at: .request(request.id), request: request)
        await engine.base.failSnapshots()
        await model.returnFromWorkflowLink()
        #expect(model.availability == .failed && model.showsInbox && model.inboxFilter.query == "합성")
        #expect(model.navigationFocus?.anchor == .inboxSearch && model.navigationNotice != nil)
        await model.answer(request, allow: false, answers: [:])
        #expect(await engine.answers == 0)
        #expect(await model.prepareToQuit())
    }

    @Test func failedDetailInspectionOnReturnKeepsOnlyTheOriginalWorkflowHeading() async throws {
        let engine = InboxUIEngine(), model = WorkflowAppModel(engine: engine, interval: .seconds(60))
        await model.open()
        let original = try #require(model.workflows.first)
        model.select(original.id)
        await model.inspect()
        model.openInbox(from: .detailInbox)
        await engine.failInspection()
        await model.returnFromWorkflowLink()
        #expect(model.selectedID == original.id && model.detail == nil && model.detailError != nil)
        #expect(model.navigationFocus?.anchor == .detailHeading && model.navigationNotice != nil)
        #expect(await model.prepareToQuit())
    }

    @Test(arguments: [false, true])
    func planAndRecoveryReturnOnlyRestoreCurrentEntries(recovery: Bool) async throws {
        let engine = InboxUIEngine(), model = WorkflowAppModel(engine: engine, interval: .seconds(60))
        try await engine.showInboxDecision(recovery: recovery)
        await model.open()
        let record = try #require(model.workflows.last)
        #expect(recovery ? model.readyForRecovery(record) : record.state == .awaitingPlanApproval)
        let anchor: WorkflowNavigationAnchor = recovery ? .recovery(record.id) : .plan(record.id)
        model.openWorkflowFromInbox(record.id, at: anchor)
        await model.returnFromWorkflowLink()
        #expect(model.showsInbox && model.navigationFocus?.anchor == anchor)
        model.openWorkflowFromInbox(record.id, at: anchor)
        try await engine.clearInboxDecision()
        await model.returnFromWorkflowLink()
        #expect(model.showsInbox && model.navigationFocus?.anchor == .inboxSearch && model.navigationNotice != nil)
        #expect(await model.prepareToQuit())
    }

    @Test func partialObservationBlocksDecisionForAffectedWorkflow() async throws {
        let engine = InboxUIEngine()
        await engine.markRequestObservationIncomplete()
        let model = WorkflowAppModel(engine: engine, interval: .seconds(60))
        await model.open()
        let request = try #require(model.providerRequests.first)
        #expect(model.availability == .partial && model.lastSuccessfulObservation == nil)
        await model.answer(request, allow: true, answers: [:])
        #expect(await engine.answers == 0)
        #expect(await model.prepareToQuit())
    }
    @Test func workflowOpeningSourceOnlyReadsOriginalRequest() async throws {
        let engine = InboxUIEngine(), model = WorkflowAppModel(engine: engine, interval: .seconds(60))
        await model.open()
        let request = try #require(model.providerRequests.first)
        let source = try await model.requestSource(request)
        #expect(source.approval == request.approval)
        #expect(await engine.sourceReads == 1)
        #expect(await engine.answers == 0)
        #expect(model.pendingProviderAnswers.isEmpty && model.providerAnswerReceipts.isEmpty)
        #expect(await model.prepareToQuit())
        await #expect(throws: WorkflowError.invalidTransition) { try await model.requestSource(request) }
        #expect(await engine.sourceReads == 1)
    }
    @Test func workflowInboxUsesArrivalTimeAndLeavesLegacyTimeUnknown() async throws {
        var first = await InboxUIEngine().request, second = await InboxUIEngine().request, legacy = await InboxUIEngine().request
        first.receivedAt = Date(timeIntervalSince1970: 200)
        second.receivedAt = Date(timeIntervalSince1970: 100)
        legacy.receivedAt = nil
        #expect([legacy, first, second].sorted(by: WorkflowInboxOrder.precedes).map(\.id) == [second.id, first.id, legacy.id])
        #expect(WorkflowInboxText.arrival(legacy).contains("미상"))
        #expect(!WorkflowInboxText.arrival(first).contains("미상"))
        #expect(!WorkflowInboxOrder.precedes(first, first))
    }

    @Test func workflowDuplicateClickWritesOnce() async throws {
        let engine = InboxUIEngine(), model = WorkflowAppModel(engine: engine, interval: .seconds(60))
        await model.open()
        let request = try #require(model.providerRequests.first)
        let first = Task { await model.answer(request, allow: true, answers: [:]) }
        await engine.waitForAnswer()
        await model.answer(request, allow: false, answers: [:])
        #expect(await engine.answers == 1)
        await engine.releaseAnswer(); await first.value
        #expect(model.pendingProviderAnswers[request.id] != nil)
        await model.answer(request, allow: false, answers: [:])
        #expect(await engine.answers == 1)
        await model.checkAnswer(request.id)
        #expect(await engine.queries == 1)
        #expect(model.pendingProviderAnswers[request.id] == nil)
        await model.answer(request, allow: true, answers: [:])
        #expect(await engine.answers == 1)
        #expect(await model.prepareToQuit())
    }

    @Test func workflowRestoredUIShowsUnknown() async throws {
        let engine = InboxUIEngine(unknown: true), model = WorkflowAppModel(engine: engine, interval: .seconds(60))
        await model.open()
        let request = try #require(model.providerRequests.first)
        #expect(request.projection.state == .unknown && !request.canAnswer)
        await model.answer(request, allow: true, answers: [:])
        #expect(await engine.answers == 0)
        #expect(WorkflowInboxText.delivery(request.receipt).contains("미확인"))
        #expect(await model.prepareToQuit())
    }

    @Test func workflowUncertainSecretAnswerKeepsOnlyOriginalReceiptTarget() async throws {
        let engine = InboxUIEngine(secret: true), model = WorkflowAppModel(engine: engine, interval: .seconds(60))
        await model.open()
        let request = try #require(model.providerRequests.first)
        let submitted = Task { await model.answer(request, allow: true, answers: ["q": "synthetic-secret"]) }
        await engine.waitForAnswer(); await engine.releaseAnswer(); await submitted.value
        let pending = try #require(model.pendingProviderAnswers[request.id])
        #expect(pending.request.approval.scope == request.approval.scope)
        #expect(!String(reflecting: pending).contains("synthetic-secret"))
        model.select(model.workflows.last?.id)
        await model.checkAnswer(request.id)
        #expect(await engine.lastQuery == pending.commandID)
        #expect(await engine.answers == 1)
        #expect(await model.prepareToQuit())
    }
}

enum InboxChange: CaseIterable { case revised, expired, removed }

actor InboxUIEngine: WorkflowInboxAppEngine, WorkflowRequestSourceAppEngine {
    let base = WorkflowUIEngine()
    private(set) var request: WorkflowProviderRequest
    private var includesRequest = true
    private var snapshotHook: (@Sendable () async -> Void)?
    private var decisionWorkflow: WorkflowRecord?
    private var decisionCommands: [WorkflowCommandIntent] = []
    private var inspectionFailed = false
    func failInspection() { inspectionFailed = true }
    func showInboxDecision(recovery: Bool) throws {
        var record = base.records[1]
        try record.transition(to: .planning, expectedRevision: record.revision)
        try record.transition(to: .awaitingPlanApproval, expectedRevision: record.revision)
        if recovery {
            try record.transition(to: .running, expectedRevision: record.revision)
            let attempt = request.dispatch.attempt
            record.attempts = [attempt]
            decisionCommands = [.init(id: attempt.commandID, workflowID: record.id, payload: Data())]
        }
        decisionWorkflow = record
    }
    func clearInboxDecision() throws {
        guard var record = decisionWorkflow else { throw WorkflowError.invalidReference }
        try record.transition(to: record.state == .running ? .paused : .running, expectedRevision: record.revision)
        decisionWorkflow = record
        decisionCommands = []
    }
    func beforeNextSnapshot(_ hook: @escaping @Sendable () async -> Void) { snapshotHook = hook }
    func clearObservationIssues() { issues = [] }
    var answers = 0, queries = 0, sourceReads = 0
    var commandID: UUID?, lastQuery: UUID?
    private var issues: [WorkflowWorkspaceIssue] = []
    func markRequestObservationIncomplete() {
        issues = [.init(workflowID: request.dispatch.workflowID, attemptID: nil, operation: "제공자 요청 조회", message: "합성 관측 실패")]
    }
    private var entered = false
    private var started: CheckedContinuation<Void, Never>?
    private var waiting: CheckedContinuation<Void, Never>?
    private let acceptsOption: Bool
    init(unknown: Bool = false, secret: Bool = false, acceptsOption: Bool = false) {
        self.acceptsOption = acceptsOption
        let attempt = WorkflowAttempt(stepID: UUID(), planID: UUID(), provider: .codex, role: .implementation)
        let owner = base.records[1]
        let dispatch = WorkflowDispatch(workflowID: owner.id, projectID: owner.projectID, planDigest: String(repeating: "a", count: 64),
            attempt: attempt, reservation: .init(attemptID: attempt.id, inputArtifactIDs: [], scheduledAt: Date(), deadline: Date().addingTimeInterval(60), ordinal: 1))
        let scope = RuntimeApprovalScope(storageID: UUID(), serviceEpoch: UUID(), workspaceID: UUID(), taskID: UUID(), runID: UUID(),
            runGeneration: UUID(), providerConnectionGeneration: UUID(), providerSessionID: "synthetic", turnID: "turn", wireID: .integer(1),
            method: secret || acceptsOption ? "item/tool/requestUserInput" : "item/commandExecution/requestApproval", targetHash: String(repeating: "b", count: 64))
        let approval = RuntimeApproval(scope: scope, detail: "합성 요청", questions: secret || acceptsOption ?
            [.init(id: "q", text: "합성 질문", options: acceptsOption ? ["합성 선택지"] : [], secret: secret)] : [],
            expiresAt: Date().addingTimeInterval(60), state: unknown ? .decided : .pending)
        let receipt: RuntimeReceipt? = unknown ? .init(commandID: UUID(), payloadHash: String(repeating: "c", count: 64), acceptedRevision: 2,
            runID: scope.runID, delivery: .unknown, approvalID: approval.id) : nil
        request = .init(dispatch: dispatch, bindingDigest: String(repeating: "d", count: 64), runtimeRevision: 1, approval: approval,
            receipt: receipt, canAnswer: !unknown, projection: .init(id: approval.id, workflowID: dispatch.workflowID,
                kind: secret || acceptsOption ? .question : .providerApproval, targetDigest: String(repeating: "e", count: 64), state: unknown ? .unknown : .pending))
    }
    func snapshot(observing: Bool) async throws -> WorkflowWorkspaceSnapshot {
        let hook = snapshotHook
        snapshotHook = nil
        await hook?()
        let value = try await base.snapshot(observing: observing)
        let workflows = value.workflows.map { record in
            if let decisionWorkflow, record.id == decisionWorkflow.id { return decisionWorkflow }
            return record
        }
        return .init(workflows: workflows, commands: decisionCommands, issues: issues, sampledAt: Date(), requests: includesRequest ? [request] : [])
    }
    func changeRequest(_ change: InboxChange) {
        if change == .removed { includesRequest = false; return }
        var approval = request.approval
        if change == .expired {
            approval = RuntimeApproval(id: approval.id, scope: approval.scope, detail: approval.detail,
                questions: approval.questions, expiresAt: Date.distantPast, state: approval.state)
        }
        request = .init(dispatch: request.dispatch, bindingDigest: request.bindingDigest,
            runtimeRevision: change == .revised ? request.runtimeRevision + 1 : request.runtimeRevision,
            approval: approval, receipt: nil, canAnswer: true, projection: request.projection)
    }
    func requestSource(_ request: WorkflowProviderRequest) throws -> WorkflowProviderRequest {
        guard request.id == self.request.id else { throw WorkflowError.invalidReference }
        sourceReads += 1
        return self.request
    }
    func answer(_ request: WorkflowProviderRequest, commandID: UUID, allow: Bool, answers: [String: String]) async throws -> RuntimeReceipt {
        self.answers += 1; self.commandID = commandID
        if !issues.isEmpty { throw WorkflowError.conflict }
        if self.answers > 1 { throw WorkflowError.conflict }
        if acceptsOption {
            guard allow, answers == ["q": "합성 선택지"] else { throw WorkflowError.invalidValue }
            return .init(commandID: commandID, payloadHash: String(repeating: "f", count: 64), acceptedRevision: 2,
                         runID: request.approval.scope.runID, delivery: .written, approvalID: request.id)
        }
        entered = true; started?.resume(); started = nil
        await withCheckedContinuation { waiting = $0 }
        throw WorkflowError.conflict
    }
    func answerReceipt(_ request: WorkflowProviderRequest, commandID: UUID) -> RuntimeReceipt? {
        queries += 1; lastQuery = commandID
        return .init(commandID: commandID, payloadHash: String(repeating: "f", count: 64), acceptedRevision: 2,
            runID: request.approval.scope.runID, delivery: .written, approvalID: request.id)
    }
    func waitForAnswer() async { if !entered { await withCheckedContinuation { started = $0 } } }
    func releaseAnswer() { waiting?.resume(); waiting = nil }
    func inspect(_ id: UUID) async throws -> WorkflowWorkspaceDetail {
        if inspectionFailed { throw WorkflowError.conflict }
        return try await base.inspect(id)
    }
    func confirm(_ recovery: WorkflowWorkspaceRecovery, confirmation: WorkflowTerminationConfirmation) throws { throw WorkflowError.invalidValue }
    func decide(_ request: WorkflowCandidateReviewRequest, id: UUID, action: WorkflowCandidateReviewDecision.Action,
                dispositions: [WorkflowReviewDisposition], reason: String) throws { throw WorkflowError.invalidValue }
    func pause(_ id: UUID, revision: UInt64) throws { throw WorkflowError.invalidValue }
    func stop(_ id: UUID, revision: UInt64) throws { throw WorkflowError.invalidValue }
    func close() async { await base.close() }
}
