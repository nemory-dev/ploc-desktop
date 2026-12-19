import Foundation
import PlocCore
import PlocRuntime
import PlocRuntimeProtocol
import SwiftUI

protocol WorkflowAppEngine: Sendable {
    func snapshot(observing: Bool) async throws -> WorkflowWorkspaceSnapshot
    func inspect(_ workflowID: UUID) async throws -> WorkflowWorkspaceDetail
    func confirm(_ recovery: WorkflowWorkspaceRecovery, confirmation: WorkflowTerminationConfirmation) async throws
    func decide(_ request: WorkflowCandidateReviewRequest, id: UUID, action: WorkflowCandidateReviewDecision.Action,
                dispositions: [WorkflowReviewDisposition], reason: String) async throws
    func pause(_ workflowID: UUID, revision: UInt64) async throws
    func stop(_ workflowID: UUID, revision: UInt64) async throws
    func close() async
}
extension WorkflowWorkspace: WorkflowAppEngine {}

protocol WorkflowChangesAppEngine: WorkflowAppEngine {
    func changes(_ dispatch: WorkflowDispatch) async throws -> WorkflowIntegrationPreview
}
extension WorkflowWorkspace: WorkflowChangesAppEngine {}

protocol WorkflowRefinementAppEngine: WorkflowChangesAppEngine {
    func refineChanges(_ preview: WorkflowIntegrationPreview, artifactID: UUID, instruction: String) async throws
}
extension WorkflowWorkspace: WorkflowRefinementAppEngine {}

protocol WorkflowMergeAppEngine: WorkflowChangesAppEngine {
    func mergeStatus(_ dispatch: WorkflowDispatch) async throws -> WorkflowMergeSnapshot?
    func applyChanges(_ preview: WorkflowIntegrationPreview) async throws -> WorkflowMergeSnapshot
    func completeMergeFiles(_ snapshot: WorkflowMergeSnapshot, reason: String) async throws -> WorkflowMergeSnapshot
}
extension WorkflowWorkspace: WorkflowMergeAppEngine {}

protocol WorkflowMergeCancellationAppEngine: WorkflowMergeAppEngine {
    func cancelMerge(_ snapshot: WorkflowMergeSnapshot, reason: String) async throws -> WorkflowMergeSnapshot
}
extension WorkflowWorkspace: WorkflowMergeCancellationAppEngine {}

protocol WorkflowE2EAppEngine: WorkflowMergeAppEngine {
    func e2eStatus(_ merge: WorkflowMergeIntent) async throws -> WorkflowE2ESnapshot
    func runE2E(_ merge: WorkflowMergeSnapshot) async throws -> WorkflowE2ESnapshot
}
extension WorkflowWorkspace: WorkflowE2EAppEngine {}

protocol WorkflowDeliveryRecoveryAppEngine: WorkflowE2EAppEngine {
    func deliveryRecoveries(_ intent: WorkflowMergeIntent) async throws -> [WorkflowDeliveryRecovery]
    func confirmDeliveryTermination(_ intent: WorkflowMergeIntent, recovery: WorkflowDeliveryRecovery,
                                      confirmation: WorkflowTerminationConfirmation) async throws
    func restartE2E(_ merge: WorkflowMergeSnapshot, previous: WorkflowE2ESnapshot) async throws -> WorkflowE2ESnapshot
}
extension WorkflowWorkspace: WorkflowDeliveryRecoveryAppEngine {}

protocol WorkflowInitialDeliveryAppEngine: WorkflowMergeAppEngine {
    func initialDelivery(_ dispatch: WorkflowDispatch) async throws -> WorkflowInitialDeliveryPreview
    func applyInitialDelivery(_ shown: WorkflowInitialDeliveryPreview, reason: String, durationSeconds: Int) async throws -> WorkflowMergeSnapshot
}
extension WorkflowWorkspace: WorkflowInitialDeliveryAppEngine {}

protocol WorkflowDeliveryContinuationAppEngine: WorkflowE2EAppEngine {
    func deliveryContinuation(_ merge: WorkflowMergeSnapshot) async throws -> WorkflowDeliveryContinuationPreview
    func continueDelivery(_ shown: WorkflowDeliveryContinuationPreview, reason: String, durationSeconds: Int) async throws -> WorkflowMergeSnapshot
}
extension WorkflowWorkspace: WorkflowDeliveryContinuationAppEngine {}

protocol WorkflowFailureFollowUpAppEngine: WorkflowE2EAppEngine {
    func createFailureFollowUp(_ merge: WorkflowMergeIntent, evidence: WorkflowE2ESnapshot) async throws -> UUID
}
extension WorkflowWorkspace: WorkflowFailureFollowUpAppEngine {}

protocol WorkflowRestartDraftAppEngine: WorkflowAppEngine {
    func restartDraftPreview(_ workflowID: UUID) async throws -> WorkflowRestartDraftPreview
    func createRestartDraft(_ shown: WorkflowRestartDraftPreview, goal: String) async throws -> UUID
}
extension WorkflowWorkspace: WorkflowRestartDraftAppEngine {}

protocol WorkflowInboxAppEngine: WorkflowAppEngine {
    func answer(_ request: WorkflowProviderRequest, commandID: UUID, allow: Bool, answers: [String: String]) async throws -> RuntimeReceipt
    func answerReceipt(_ request: WorkflowProviderRequest, commandID: UUID) async throws -> RuntimeReceipt?
}
extension WorkflowWorkspace: WorkflowInboxAppEngine {}

protocol WorkflowRequestSourceAppEngine: WorkflowAppEngine {
    func requestSource(_ request: WorkflowProviderRequest) async throws -> WorkflowProviderRequest
}
extension WorkflowWorkspace: WorkflowRequestSourceAppEngine {}

protocol WorkflowProgressAppEngine: WorkflowAppEngine {
    func updates(after sequence: UInt64?) async throws -> WorkflowWorkspaceFeed
    func resume(_ workflowID: UUID, revision: UInt64) async throws
}
extension WorkflowWorkspace: WorkflowProgressAppEngine {}

protocol WorkflowPlanningAppEngine: WorkflowAppEngine {
    func planningProjects() async throws -> [WorkflowPlanningProject]
    func createWorkflow(projectID: UUID, goal: String) async throws -> UUID
    func generatePlan(_ id: UUID, revision: UInt64) async throws
    func replacePlanSteps(_ id: UUID, revision: UInt64, steps: [WorkflowStep]) async throws
    func planApproval(_ id: UUID, dispositions: [WorkflowReviewDisposition]) async throws -> WorkflowPlanApprovalRequest
    func approvePlan(_ request: WorkflowPlanApprovalRequest) async throws
    func planApprovalReceipt(_ request: WorkflowPlanApprovalRequest) async throws -> WorkflowPlanApprovalReceipt
    func resolvePlanningRecovery(_ request: WorkflowPlanningRecovery, reason: String) async throws
    func resumeApprovedPlan(_ request: WorkflowPlanStartRecovery) async throws
    func confirmPlanningTermination(_ request: WorkflowPlanningRecovery, confirmation: WorkflowTerminationConfirmation) async throws
}
extension WorkflowWorkspace: WorkflowPlanningAppEngine {}

@MainActor final class WorkflowAppModel: ObservableObject {
    enum Availability { case loading, unregistered, ready, partial, failed }
    @Published private(set) var availability: Availability = .loading
    @Published private(set) var lastSuccessfulObservation: Date?
    @Published private(set) var restartDraft: WorkflowRestartDraftPreview?
    @Published private(set) var restartDraftError: String?
    @Published private(set) var snapshot: WorkflowWorkspaceSnapshot?
    @Published private(set) var selectedID: UUID?
    @Published private(set) var detail: WorkflowWorkspaceDetail?
    @Published private(set) var changes: WorkflowIntegrationPreview?
    @Published private(set) var merge: WorkflowMergeSnapshot?
    @Published private(set) var e2e: WorkflowE2ESnapshot?
    @Published private(set) var e2eError: String?
    @Published private(set) var deliveryRecoveries: [WorkflowDeliveryRecovery] = []
    @Published private(set) var deliveryRecoveryError: String?
    @Published private(set) var initialDelivery: WorkflowInitialDeliveryPreview?
    @Published private(set) var deliveryContinuation: WorkflowDeliveryContinuationPreview?
    @Published private(set) var deliveryContinuationError: String?
    @Published private(set) var changesError: String?
    @Published private(set) var changesAttemptID: UUID?
    @Published private(set) var isLoadingChanges = false
    @Published private(set) var errorMessage: String?
    @Published private(set) var detailError: String?
    @Published private(set) var actionError: String?
    @Published private(set) var isBusy = false
    @Published private(set) var isInspecting = false
    @Published private(set) var ownsEngine = false
    @Published private(set) var observing = false
    @Published private(set) var planningProjects: [WorkflowPlanningProject] = []
    @Published private(set) var pendingPlanApproval: WorkflowPlanApprovalRequest?
    @Published private(set) var planSubmissionUncertain = false
    @Published private(set) var pendingPlanningRecovery: (request: WorkflowPlanningRecovery, reason: String, stopped: Bool)?
    @Published private(set) var pendingRecovery: (item: WorkflowWorkspaceRecovery, confirmation: WorkflowTerminationConfirmation)?
    struct ReviewSubmission {
        let request: WorkflowCandidateReviewRequest
        let id: UUID
        let action: WorkflowCandidateReviewDecision.Action
        let dispositions: [WorkflowReviewDisposition]
        let reason: String
    }
    @Published private(set) var pendingReview: ReviewSubmission?
    struct ProviderSubmission {
        let request: WorkflowProviderRequest
        let commandID: UUID
    }
    // Recovery retains routing only. Answers, including secrets, never enter model history.
    @Published private(set) var pendingProviderAnswers: [UUID: ProviderSubmission] = [:]
    @Published private(set) var providerAnswerStatus: [UUID: String] = [:]
    @Published private(set) var providerAnswerReceipts: [UUID: RuntimeReceipt] = [:]
    var navigationGeneration = UUID()
    @Published var isReturningFromWorkflow = false
    @Published var inboxFilter = WorkflowInboxFilter()
    @Published var returnLocations: [WorkflowReturnLocation] = []
    @Published var navigationFocus: WorkflowNavigationFocus?
    @Published var navigationNotice: String?
    @Published var showsInbox = true
    @Published var showsRetrospectives = false
    @Published var showsMetrics = false
    private let directory: URL
    private let configuration: URL?
    private var engine: (any WorkflowAppEngine)?
    private var loop: Task<Void, Never>?
    private var selectionGeneration = UUID()
    @Published private var opening = false
    private var closing = false
    @Published private var refreshing = false
    private let interval: Duration
    private let launchError: String?

    init(directory: URL = AgentWorkspaceModel.storageDirectory(), configuration: URL? = nil,
         engine: (any WorkflowAppEngine)? = nil, interval: Duration = .seconds(1), launchError: String? = nil) {
        self.directory = directory; self.configuration = configuration; self.engine = engine; self.interval = interval
        self.launchError = launchError; errorMessage = launchError
        if launchError != nil { availability = .failed }
    }
    var canRetryObservation: Bool { launchError == nil && !opening && !refreshing && !closing }
    var canReturnFromWorkflow: Bool {
        launchError == nil && !opening && !closing && !isBusy && !isInspecting && !isLoadingChanges && !isReturningFromWorkflow
    }
    var canCompose: Bool { availability == .ready && !planningProjects.isEmpty }
    var offersFirstTask: Bool {
        canCompose && snapshot?.activeWorkflows.isEmpty == true && pendingProviderAnswers.isEmpty &&
            !providerRequests.contains { ![.resolved, .expired].contains($0.projection.state) }
    }
    func hasCurrentObservation(for workflowID: UUID) -> Bool {
        (availability == .ready || availability == .partial) &&
            snapshot?.issues.contains(where: { $0.workflowID == workflowID }) == false
    }
    var workflows: [WorkflowRecord] { snapshot?.workflows ?? [] }
    var selected: WorkflowRecord? { workflows.first { $0.id == selectedID } }
    var humanMeasurementEngine: (any WorkflowHumanMeasurementEngine)? { engine as? any WorkflowHumanMeasurementEngine }
    var metricsEngine: (any WorkflowMetricsEngine)? { engine as? any WorkflowMetricsEngine }
    var retrospectiveEngine: (any WorkflowRetrospectiveEngine)? { engine as? any WorkflowRetrospectiveEngine }
    var providerRequests: [WorkflowProviderRequest] { snapshot?.requests ?? [] }
    func requestSource(_ request: WorkflowProviderRequest) async throws -> WorkflowProviderRequest {
        guard !closing, let engine = engine as? any WorkflowRequestSourceAppEngine else { throw WorkflowError.invalidTransition }
        let source = try await engine.requestSource(request)
        try Task.checkCancellation()
        guard !closing else { throw WorkflowError.invalidTransition }
        return source
    }
    func answer(_ request: WorkflowProviderRequest, allow: Bool, answers: [String: String]) async {
        guard !closing, !isBusy, !hasPendingChoice, pendingProviderAnswers[request.id] == nil, providerAnswerReceipts[request.id] == nil,
              hasCurrentObservation(for: request.dispatch.workflowID), request.canAnswer, request.approval.expiresAt > Date(),
              !allow || request.approval.canAllow, let engine = engine as? any WorkflowInboxAppEngine,
              providerRequests.contains(where: { $0.id == request.id && $0.bindingDigest == request.bindingDigest &&
                  $0.runtimeRevision == request.runtimeRevision && $0.approval == request.approval && $0.canAnswer }) else { return }
        let entry = navigationGeneration
        let pending = ProviderSubmission(request: request, commandID: UUID())
        pendingProviderAnswers[request.id] = pending
        if showsInbox { navigationFocus = .init(anchor: .inboxHeading) }
        isBusy = true; defer { isBusy = false }
        do {
            let receipt = try await engine.answer(request, commandID: pending.commandID, allow: allow, answers: answers)
            providerAnswerReceipts[request.id] = receipt
            providerAnswerStatus[request.id] = WorkflowInboxText.delivery(receipt)
            pendingProviderAnswers[request.id] = nil
        } catch let failure as RuntimeCommandFailure where failure.acceptance == .rejectedBeforeCommit {
            pendingProviderAnswers[request.id] = nil
            providerAnswerStatus[request.id] = "접수 전 거절 · 현재 요청을 다시 확인하세요."
        } catch {
            // Do not include arbitrary provider errors: they may contain an answer.
            providerAnswerStatus[request.id] = "접수 미확인 · 원래 응답의 접수만 다시 확인할 수 있습니다."
        }
        await refresh()
        focusAfterInboxAnswer(request.id, entry: entry)
    }
    func checkAnswer(_ id: UUID) async {
        guard !closing, !isBusy, let engine = engine as? any WorkflowInboxAppEngine,
              let pending = pendingProviderAnswers[id] else { return }
        let entry = navigationGeneration
        isBusy = true; defer { isBusy = false }
        do {
            let receipt = try await engine.answerReceipt(pending.request, commandID: pending.commandID)
            if let receipt { providerAnswerReceipts[id] = receipt }
            providerAnswerStatus[id] = receipt.map { WorkflowInboxText.delivery($0) } ?? "원래 응답의 접수 기록 없음 · 최신 요청에서 다시 명시적으로 선택하세요."
            pendingProviderAnswers[id] = nil
        } catch { providerAnswerStatus[id] = "접수 조회 실패 · 원래 요청과 응답 ID를 보존합니다." }
        await refresh()
        focusAfterInboxAnswer(id, entry: entry)
    }
    var hasPendingChoice: Bool { pendingReview != nil || pendingRecovery != nil || planSubmissionUncertain || pendingPlanningRecovery != nil }
    var hasUnresolvedRuns: Bool {
        snapshot?.commands.contains(where: \.holdsProviderSlot) == true || workflows.contains { $0.planning?.activeCallID != nil }
    }
    var detailIsCurrent: Bool { detailError == nil && detail?.workflow.id == selectedID && detail?.workflow.revision == selected?.revision }
    var deliveryState: WorkflowDeliveryState? {
        guard detailIsCurrent, !isInspecting, !isLoadingChanges, errorMessage == nil else { return nil }
        guard changesError == nil, e2eError == nil else { return .unknown }
        guard merge != nil || detail?.delivery != nil else { return .unknown }
        guard merge != nil || detail?.delivery?.merge == nil else { return .unknown }
        return WorkflowDeliveryProgress(merge: merge, e2e: e2e).state
    }
    var canControlImplementation: Bool {
        merge == nil && (detail == nil || (detailIsCurrent && detail?.delivery != nil && detail?.delivery?.merge == nil)) &&
            changesError == nil && detailError == nil && errorMessage == nil
    }
    func createTask(projectID: UUID, goal: String, planImmediately: Bool = false) async {
        guard !goal.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, goal.utf8.count <= 65_536 else { return }
        await planningAction { engine in
            let id = try await engine.createWorkflow(projectID: projectID, goal: goal)
            self.select(id); await self.refresh()
            guard let record = self.selected else { throw WorkflowError.invalidReference }
            if planImmediately { try await engine.generatePlan(id, revision: record.revision) }
        }
    }
    func generatePlan() async {
        guard let record = selected else { return }
        await planningAction { try await $0.generatePlan(record.id, revision: record.revision) }
    }
    func replaceSteps(_ steps: [WorkflowStep]) async {
        guard let record = selected else { return }
        await planningAction { try await $0.replacePlanSteps(record.id, revision: record.revision, steps: steps) }
    }
    func preparePlanApproval(dispositions: [WorkflowReviewDisposition]) async {
        guard let id = selectedID else { return }
        let generation = selectionGeneration
        await planningAction { engine in
            let request = try await engine.planApproval(id, dispositions: dispositions)
            guard generation == self.selectionGeneration else { return }
            self.pendingPlanApproval = request
        }
    }
    func startPlan() async {
        guard !closing, !isBusy, !isInspecting, pendingReview == nil, pendingRecovery == nil, pendingPlanningRecovery == nil,
              let engine = engine as? any WorkflowPlanningAppEngine, let request = pendingPlanApproval,
              selectedID == request.workflowID else { return }
        let queryOnly = planSubmissionUncertain
        isBusy = true; planSubmissionUncertain = true
        defer { isBusy = false }
        do {
            if queryOnly {
                let receipt = try await engine.planApprovalReceipt(request)
                if receipt == .notAccepted {
                    pendingPlanApproval = nil; planSubmissionUncertain = false
                    actionError = "원래 승인 요청은 접수되지 않았습니다. 현재 계획·검토를 다시 확인하고 명시적으로 승인하세요."
                    await refresh(); return
                }
            } else { try await engine.approvePlan(request) }
            pendingPlanApproval = nil; planSubmissionUncertain = false; actionError = nil
        } catch { actionError = "계획 승인·실행 시작을 확인하지 못했습니다. 원래 계획의 승인으로만 다시 확인할 수 있습니다. \(error)" }
        await refresh()
    }
    func resolvePlanning(_ request: WorkflowPlanningRecovery, reason: String, stopped: Bool = false) async {
        guard !closing, !isBusy, !isInspecting, pendingReview == nil, pendingRecovery == nil, !planSubmissionUncertain,
              let engine = engine as? any WorkflowPlanningAppEngine, selectedID == request.workflowID,
              request.canResolve || (request.canConfirmTermination && stopped),
              !reason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, reason.utf8.count <= 4096 else { return }
        if let pending = pendingPlanningRecovery {
            guard pending.request == request, pending.reason == reason, pending.stopped == stopped else { return }
        } else {
            guard detailIsCurrent, detail?.planningRecovery == request else { return }
            pendingPlanningRecovery = (request, reason, stopped)
        }
        isBusy = true; defer { isBusy = false }
        do {
            if stopped { try await engine.confirmPlanningTermination(request, confirmation: .init(processesStopped: true, note: reason)) }
            else { try await engine.resolvePlanningRecovery(request, reason: reason) }
            pendingPlanningRecovery = nil; actionError = nil
        } catch { actionError = "계획 복구 반영을 확인하지 못했습니다. 같은 근거와 선택으로만 재확인할 수 있습니다. \(error)" }
        await refresh(); await inspect()
    }
    func resumePlanStart(_ request: WorkflowPlanStartRecovery) async {
        guard detailIsCurrent, detail?.planStartRecovery == request, selectedID == request.approval.workflowID else { return }
        await planningAction { try await $0.resumeApprovedPlan(request) }
        await inspect()
    }
    private func planningAction(_ body: (any WorkflowPlanningAppEngine) async throws -> Void) async {
        guard !closing, !isBusy, !isInspecting, !hasPendingChoice, let engine = engine as? any WorkflowPlanningAppEngine else { return }
        isBusy = true; pendingPlanApproval = nil; defer { isBusy = false }
        do { try await body(engine); actionError = nil }
        catch { actionError = "계획 작업을 완료하지 못했습니다. 현재 버전·검토 범위·미해결 항목을 확인하세요. \(error)" }
        await refresh()
    }

    func open() async {
        guard launchError == nil, !opening, !closing, loop == nil else { return }
        opening = true; defer { opening = false }
        availability = .loading; errorMessage = nil
        do {
            if engine == nil {
                engine = try await WorkflowWorkspace.openIfPresent(storageDirectory: directory, syntheticConfiguration: configuration)
                snapshot = nil // A reopened store needs its own initial observation and event cursor.
                planningProjects = []
            }
            guard engine != nil else {
                availability = .unregistered
                lastSuccessfulObservation = nil
                return
            }
            ownsEngine = true
            if let planner = engine as? any WorkflowPlanningAppEngine { planningProjects = try await planner.planningProjects() }
            await refresh()
            guard !closing else { return }
            observing = true
            loop = Task { [weak self, interval] in
                while !Task.isCancelled {
                    do { try await Task.sleep(for: interval) } catch { break }
                    guard let self, !Task.isCancelled else { break }
                    if !self.isBusy && !self.isInspecting { await self.refresh() }
                }
            }
        } catch {
            availability = .failed
            errorMessage = "Workflow를 열지 못했습니다. \(error)"
        }
    }
    func reload() async {
        guard canRetryObservation else { return }
        if loop == nil { await open() } else { await refresh() }
    }
    func refreshForNavigation() async {
        // Join an in-flight observation instead of losing the keystroke on each poll.
        if refreshing {
            for await active in $refreshing.values where !active { break }
        } else if canRetryObservation {
            await refresh()
        }
    }
    func refresh() async {
        guard !closing, !refreshing, let engine else { return }
        refreshing = true; defer { refreshing = false }
        do {
            let value: WorkflowWorkspaceSnapshot
            if let progress = engine as? any WorkflowProgressAppEngine {
                let update = try await progress.updates(after: snapshot?.eventSequence)
                if update.follows(snapshot?.eventSequence) {
                    value = try update.applying(to: snapshot)
                } else { value = try await engine.snapshot(observing: true) }
            } else { value = try await engine.snapshot(observing: true) }
            guard !closing, !Task.isCancelled else { return }
            snapshot = value; errorMessage = nil
            availability = value.issues.isEmpty ? .ready : .partial
            if value.issues.isEmpty { lastSuccessfulObservation = value.sampledAt }
            if !detailIsCurrent { restartDraft = nil; initialDelivery = nil; deliveryContinuation = nil; deliveryContinuationError = nil; deliveryRecoveries = []; deliveryRecoveryError = nil; changes = nil; merge = nil; e2e = nil; e2eError = nil }
        } catch is CancellationError { }
        catch {
            if !closing { availability = .failed; errorMessage = "Workflow 상태 조회 실패 · \(error)" }
        }
    }
    func select(_ id: UUID?) {
        clearWorkflowNavigation()
        showsInbox = false
        showsRetrospectives = false
        showsMetrics = false
        restartDraft = nil; restartDraftError = nil
        selectedID = id; detail = nil; detailError = nil; selectionGeneration = UUID()
        initialDelivery = nil; deliveryContinuation = nil; deliveryContinuationError = nil; deliveryRecoveries = []; deliveryRecoveryError = nil; changes = nil; merge = nil; e2e = nil; e2eError = nil; changesError = nil; changesAttemptID = nil
        if !planSubmissionUncertain { pendingPlanApproval = nil }
    }
    func refineChanges(artifactID: UUID, instruction: String) async {
        guard initialDelivery == nil, !closing, !isBusy, !isInspecting, !isLoadingChanges, !hasPendingChoice, detailIsCurrent,
              merge == nil, let preview = changes, preview.dispatch.workflowID == selectedID,
              preview.candidate.artifactIDs.contains(artifactID),
              !instruction.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              instruction.utf8.count <= 4096, !instruction.contains("\0"),
              let engine = engine as? any WorkflowRefinementAppEngine else { return }
        isBusy = true; defer { isBusy = false }
        let generation = selectionGeneration
        do {
            try await engine.refineChanges(preview, artifactID: artifactID, instruction: instruction)
            guard generation == selectionGeneration, !closing else { return }
            changes = nil; changesError = nil; actionError = nil
            await refresh(); await inspect()
        } catch {
            guard generation == selectionGeneration, !closing else { return }
            changes = nil
            await refresh(); await inspect()
            if generation == selectionGeneration, !closing {
                actionError = "보완 입력 확정 결과를 확인하세요. 저장된 입력은 자동 재제출하지 않습니다. \(error)"
            }
        }
    }

    func inspectChanges(_ item: WorkflowWorkspaceReview) async {
        guard item.purpose == .candidate, !closing, !isLoadingChanges, !isBusy, !isInspecting, detailIsCurrent,
              item.dispatch.workflowID == selectedID,
              detail?.reviews.contains(where: { $0.dispatch == item.dispatch }) == true,
              let engine = engine as? any WorkflowChangesAppEngine else { return }
        let generation = selectionGeneration, revision = selected?.revision
        isLoadingChanges = true; initialDelivery = nil; deliveryContinuation = nil; deliveryContinuationError = nil; deliveryRecoveries = []; deliveryRecoveryError = nil; changes = nil; merge = nil; e2e = nil; e2eError = nil; changesError = nil; changesAttemptID = item.dispatch.attempt.id
        defer { isLoadingChanges = false }
        do {
            if let integration = engine as? any WorkflowMergeAppEngine {
                let value = try await integration.mergeStatus(item.dispatch)
                guard !closing, generation == selectionGeneration, revision == selected?.revision, detailIsCurrent else { return }
                guard value == nil || value?.intent.dispatch == item.dispatch else { throw WorkflowError.invalidReference }
                merge = value
                if let value, value.state != .notApplied || value.cancellation == nil {
                    await loadE2E(value, generation: generation); return
                }
            }
            let value = try await engine.changes(item.dispatch)
            try Task.checkCancellation()
            guard !closing, generation == selectionGeneration, revision == selected?.revision, detailIsCurrent else { return }
            guard value.dispatch == item.dispatch else { throw WorkflowError.invalidReference }
            changes = value
        } catch is CancellationError { }
        catch {
            if !closing, generation == selectionGeneration {
                changesError = "후보 원본 대조 실패 · 현재 후보와 대상 상태를 확인하지 못했습니다. \(error)"
            }
        }
    }
    func applyChanges() async {
        guard !closing, !isBusy, !isInspecting, !isLoadingChanges, detailIsCurrent,
              merge == nil || (merge?.state == .notApplied && merge?.cancellation != nil),
              initialDelivery == nil, let preview = changes, preview.reviewApproved, preview.dispatch.workflowID == selectedID,
              let engine = engine as? any WorkflowMergeAppEngine else { return }
        if let merge {
            guard merge.intent.dispatch == preview.dispatch, merge.intent.candidate == preview.candidate,
                  merge.intent.target == preview.target, merge.intent.decision == preview.decision else { return }
        }
        isBusy = true; defer { isBusy = false }
        let generation = selectionGeneration
        do {
            let result = try await engine.applyChanges(preview)
            if generation == selectionGeneration, !closing {
                guard result.intent.dispatch == preview.dispatch, result.intent.candidate == preview.candidate,
                      result.intent.target == preview.target else { throw WorkflowError.invalidReference }
                merge = result; changes = nil; changesError = nil
                await loadE2E(result, generation: generation)
            }
        } catch {
            if generation == selectionGeneration, !closing {
                changes = nil; changesError = "반영 결과를 확인하지 못했습니다. 상태를 다시 조회하세요. \(error)"
                // A thrown write is not evidence of no mutation. Observe the saved intent.
                do {
                    let value = try await engine.mergeStatus(preview.dispatch)
                    if generation == selectionGeneration, !closing { merge = value }
                } catch {
                    if generation == selectionGeneration, !closing { changesError = "반영 상태 관측 실패 · 자동 재실행하지 않습니다. \(error)" }
                }
            }
        }
    }
    func cancelMerge(reason: String) async {
        guard !closing, !isBusy, !isInspecting, !isLoadingChanges, detailIsCurrent,
              let original = merge, original.state == .notApplied, original.cancellation == nil,
              original.intent.dispatch.workflowID == selectedID,
              !reason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              reason.utf8.count <= 4096, !reason.contains("\0"),
              let engine = engine as? any WorkflowMergeCancellationAppEngine else { return }
        isBusy = true; defer { isBusy = false }
        let generation = selectionGeneration
        do {
            let result = try await engine.cancelMerge(original, reason: reason)
            guard generation == selectionGeneration, !closing else { return }
            guard result.intent == original.intent, result.state == .notApplied,
                  result.journalDigest == original.journalDigest, result.cancellation?.intent == original.intent,
                  result.cancellation?.journalDigest == original.journalDigest, result.cancellation?.reason == reason
            else { throw WorkflowError.invalidReference }
            merge = result; changes = nil; e2e = nil; e2eError = nil; changesError = nil
        } catch {
            if generation == selectionGeneration, !closing {
                changes = nil; merge = nil; e2e = nil
                changesError = "취소 결과 확인 필요 · 원래 반영 상태를 다시 조회하세요. \(error)"
            }
        }
    }
    func completeMergeFiles(reason: String) async {
        guard !closing, !isBusy, !isInspecting, !isLoadingChanges, detailIsCurrent, let original = merge,
              original.state == .branchOnly, original.intent.dispatch.workflowID == selectedID,
              let engine = engine as? any WorkflowMergeAppEngine else { return }
        isBusy = true; defer { isBusy = false }
        let generation = selectionGeneration
        do {
            let result = try await engine.completeMergeFiles(original, reason: reason)
            if generation == selectionGeneration, !closing {
                merge = result; changesError = nil
                await loadE2E(result, generation: generation)
            }
        } catch {
            if generation == selectionGeneration, !closing {
                changesError = "파일 갱신 결과 확인 필요 · 다시 상태를 조회하세요. \(error)"
                merge = nil
            }
        }
    }
    private func loadE2E(_ merge: WorkflowMergeSnapshot, generation: UUID) async {
        guard let engine = engine as? any WorkflowE2EAppEngine else { return }
        do {
            let result = try await engine.e2eStatus(merge.intent)
            guard generation == selectionGeneration, !closing else { return }
            guard result.mergeID == merge.intent.id, result.candidateOID == merge.intent.candidate.commitOID else { throw WorkflowError.invalidReference }
            e2e = result; e2eError = nil
        } catch {
            if generation == selectionGeneration, !closing { e2e = nil; e2eError = "E2E 기록 조회 실패 · 자동 재실행하지 않습니다. \(error)" }
        }
        await loadDeliveryRecoveries(merge.intent, generation: generation)
    }
    private func loadDeliveryRecoveries(_ intent: WorkflowMergeIntent, generation: UUID) async {
        guard generation == selectionGeneration, !closing, let engine = engine as? any WorkflowDeliveryRecoveryAppEngine else { return }
        do {
            let result = try await engine.deliveryRecoveries(intent)
            guard generation == selectionGeneration, !closing else { return }
            guard result.allSatisfy({ $0.mergeID == intent.id }), Set(result.map(\.id)).count == result.count
            else { throw WorkflowError.invalidReference }
            deliveryRecoveries = result; deliveryRecoveryError = nil
        } catch {
            if generation == selectionGeneration, !closing {
                deliveryRecoveries = []; deliveryRecoveryError = "종료 확인 근거 조회 실패 · 기록을 다시 확인하세요. \(error)"
            }
        }
    }
    func confirmDeliveryTermination(_ recovery: WorkflowDeliveryRecovery, processesStopped: Bool, note: String) async {
        guard !closing, !isBusy, !isInspecting, !isLoadingChanges, detailIsCurrent, processesStopped,
              !note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, note.utf8.count <= 2048, !note.contains("\0"),
              let original = merge, original.intent.dispatch.workflowID == selectedID, recovery.mergeID == original.intent.id,
              recovery.canConfirm, deliveryRecoveries.contains(recovery),
              let engine = engine as? any WorkflowDeliveryRecoveryAppEngine else { return }
        isBusy = true; defer { isBusy = false }
        let generation = selectionGeneration
        do {
            try await engine.confirmDeliveryTermination(original.intent, recovery: recovery,
                confirmation: .init(processesStopped: processesStopped, note: note))
            guard generation == selectionGeneration, !closing else { return }
            guard let observed = try await engine.mergeStatus(original.intent.dispatch), observed.intent == original.intent
            else { throw WorkflowError.invalidReference }
            guard generation == selectionGeneration, !closing else { return }
            merge = observed; changes = nil
            await loadE2E(observed, generation: generation)
        } catch {
            if generation == selectionGeneration, !closing {
                deliveryRecoveries = []; merge = nil; e2e = nil; changes = nil
                deliveryRecoveryError = "종료 확인 저장·대조 실패 · 원래 상태를 다시 조회하세요. \(error)"
            }
        }
    }
    func needsInitialDelivery(_ item: WorkflowWorkspaceReview) -> Bool {
        guard item.purpose == .candidate, merge == nil, let execution = detail?.workflow.execution,
              item.dispatch.workflowID == selectedID else { return false }
        return (execution.control == .stopped && detail?.workflow.state == .failed) ||
            ([.running, .paused].contains(execution.control) && Date() >= min(execution.deadline, item.dispatch.reservation.deadline))
    }
    func inspectInitialDelivery(_ item: WorkflowWorkspaceReview) async {
        guard item.purpose == .candidate, !closing, !isBusy, !isInspecting, !isLoadingChanges, !hasPendingChoice, detailIsCurrent,
              merge == nil, item.dispatch.workflowID == selectedID,
              detail?.reviews.contains(where: { $0.dispatch == item.dispatch }) == true,
              let engine = engine as? any WorkflowInitialDeliveryAppEngine else { return }
        let generation = selectionGeneration, revision = selected?.revision
        isLoadingChanges = true; defer { isLoadingChanges = false }
        initialDelivery = nil; changes = nil; changesError = nil; changesAttemptID = item.dispatch.attempt.id
        do {
            let shown = try await engine.initialDelivery(item.dispatch)
            try Task.checkCancellation()
            guard generation == selectionGeneration, revision == selected?.revision, !closing, detailIsCurrent else { return }
            guard shown.candidate.dispatch == item.dispatch, shown.candidate.reviewApproved else { throw WorkflowError.invalidReference }
            initialDelivery = shown; changes = shown.candidate
        } catch {
            if generation == selectionGeneration, !closing {
                changesError = "기한 경과 후보 대조 실패 · 승인된 현재 후보·검토·대상이 필요합니다. \(error)"
            }
        }
    }
    func applyInitialDelivery(confirmed: Bool, reason: String, durationSeconds: Int) async {
        guard !closing, !isBusy, !isInspecting, !isLoadingChanges, !hasPendingChoice, detailIsCurrent, confirmed,
              !reason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, reason.utf8.count <= 4096, !reason.contains("\0"),
              (1...3600).contains(durationSeconds), let shown = initialDelivery, merge == nil,
              shown.candidate.dispatch.workflowID == selectedID,
              let engine = engine as? any WorkflowInitialDeliveryAppEngine else { return }
        let generation = selectionGeneration
        isBusy = true; defer { isBusy = false }
        initialDelivery = nil; changes = nil; changesError = nil
        do {
            let result = try await engine.applyInitialDelivery(shown, reason: reason, durationSeconds: durationSeconds)
            guard generation == selectionGeneration, !closing else { return }
            guard result.intent.dispatch == shown.candidate.dispatch, result.intent.candidate == shown.candidate.candidate,
                  result.intent.target == shown.candidate.target, result.intent.decision == shown.candidate.decision,
                  result.intent.initialApproval?.workflowDigest == shown.workflowDigest,
                  result.intent.initialApproval?.executionID == result.intent.id,
                  result.intent.supersedesIntentID == nil, result.intent.continuation == nil
            else { throw WorkflowError.invalidReference }
            merge = result; await loadE2E(result, generation: generation)
        } catch {
            if generation == selectionGeneration, !closing {
                merge = nil; e2e = nil
                changesError = "최초 반영 결과 확인 필요 · 근거를 다시 조회하세요. 자동 재실행하지 않습니다. \(error)"
            }
        }
    }
    var needsDeliveryContinuation: Bool {
        guard let merge, let execution = detail?.workflow.execution else { return false }
        guard execution.control == .stopped || Date() >= min(execution.deadline, merge.intent.dispatch.reservation.deadline) else { return false }
        switch merge.state {
        case .notApplied: return merge.cancellation != nil
        case .branchOnly: return true
        case .applied: return e2e?.state == .notRun || (e2e?.state == .incomplete && e2e?.terminationRelease != nil)
        case .needsAttention, .unknown: return false
        }
    }
    func inspectDeliveryContinuation() async {
        guard !closing, !isBusy, !isInspecting, !isLoadingChanges, detailIsCurrent, !hasPendingChoice,
              let original = merge, original.intent.dispatch.workflowID == selectedID,
              let engine = engine as? any WorkflowDeliveryContinuationAppEngine else { return }
        isLoadingChanges = true; defer { isLoadingChanges = false }
        initialDelivery = nil; deliveryContinuation = nil; deliveryContinuationError = nil
        let generation = selectionGeneration
        do {
            let result = try await engine.deliveryContinuation(original)
            guard generation == selectionGeneration, !closing else { return }
            guard result.merge == original, result.e2e == (original.state == .applied ? e2e : nil)
            else { throw WorkflowError.invalidReference }
            deliveryContinuation = result
        } catch {
            if generation == selectionGeneration, !closing { deliveryContinuationError = "새 승인 근거 조회 실패 · 현재 상태를 다시 확인하세요. \(error)" }
        }
    }
    func continueDelivery(confirmed: Bool, reason: String, durationSeconds: Int) async {
        guard !closing, !isBusy, !isInspecting, !isLoadingChanges, !hasPendingChoice, detailIsCurrent, confirmed,
              !reason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, reason.utf8.count <= 4096, !reason.contains("\0"),
              (1...3600).contains(durationSeconds), let shown = deliveryContinuation, shown.merge == merge,
              shown.merge.intent.dispatch.workflowID == selectedID,
              let engine = engine as? any WorkflowDeliveryContinuationAppEngine else { return }
        isBusy = true; defer { isBusy = false }
        let generation = selectionGeneration
        restartDraft = nil; restartDraftError = nil
        initialDelivery = nil; deliveryContinuation = nil; deliveryContinuationError = nil
        do {
            let result = try await engine.continueDelivery(shown, reason: reason, durationSeconds: durationSeconds)
            guard generation == selectionGeneration, !closing else { return }
            guard result.intent.dispatch == shown.merge.intent.dispatch,
                  result.intent.candidate == shown.merge.intent.candidate,
                  result.intent.target == shown.merge.intent.target,
                  result.intent.decision == shown.merge.intent.decision,
                  shown.action == .apply ? result.intent.supersedesIntentID == shown.merge.intent.id : result.intent == shown.merge.intent
            else { throw WorkflowError.invalidReference }
            merge = result; changes = nil
            await loadE2E(result, generation: generation)
        } catch {
            if generation == selectionGeneration, !closing {
                merge = nil; e2e = nil; changes = nil; deliveryRecoveries = []
                deliveryContinuationError = "새 실행 결과 확인 필요 · 현재 상태를 다시 조회하세요. 자동 재실행하지 않습니다. \(error)"
            }
        }
    }
    func restartE2E() async {
        guard !closing, !isBusy, !isInspecting, !isLoadingChanges, detailIsCurrent,
              let merge, merge.state == .applied, merge.intent.dispatch.workflowID == selectedID,
              let previous = e2e, previous.mergeID == merge.intent.id, previous.state == .incomplete,
              previous.terminationRelease?.recovery.mergeID == merge.intent.id,
              let engine = engine as? any WorkflowDeliveryRecoveryAppEngine else { return }
        isBusy = true; defer { isBusy = false }
        let generation = selectionGeneration
        do {
            let result = try await engine.restartE2E(merge, previous: previous)
            guard generation == selectionGeneration, !closing else { return }
            guard result.mergeID == merge.intent.id, result.candidateOID == merge.intent.candidate.commitOID,
                  result.terminationRelease == nil else { throw WorkflowError.invalidReference }
            e2e = result; e2eError = nil; deliveryRecoveries = []; deliveryRecoveryError = nil
        } catch {
            if generation == selectionGeneration, !closing {
                await loadE2E(merge, generation: generation)
                if generation == selectionGeneration, !closing { e2eError = "새 E2E 결과 확인 필요 · 자동 재실행하지 않습니다. \(error)" }
            }
        }
    }
    func runE2E() async {
        guard !closing, !isBusy, !isInspecting, !isLoadingChanges, detailIsCurrent,
              let merge, merge.state == .applied, merge.intent.dispatch.workflowID == selectedID,
              e2e?.state == .notRun, e2e?.mergeID == merge.intent.id,
              let engine = engine as? any WorkflowE2EAppEngine else { return }
        isBusy = true; defer { isBusy = false }
        let generation = selectionGeneration
        do {
            let result = try await engine.runE2E(merge)
            guard generation == selectionGeneration, !closing else { return }
            guard result.mergeID == merge.intent.id, result.candidateOID == merge.intent.candidate.commitOID else { throw WorkflowError.invalidReference }
            e2e = result; e2eError = nil
        } catch {
            if generation == selectionGeneration, !closing {
                await loadE2E(merge, generation: generation)
                if generation == selectionGeneration, !closing { e2eError = "E2E 실행/결과 확인 필요 · 상태 조회만 수행했습니다. \(error)" }
            }
        }
    }
    var offersRestartDraft: Bool {
        guard detailIsCurrent, detail?.delivery != nil, merge == nil, let record = selected else { return false }
        return WorkflowRestartDraftPreview.eligible(record)
    }
    var existingRestartDraftID: UUID? {
        workflows.first { $0.restartOrigin?.sourceWorkflowID == selectedID }?.id
    }
    func inspectRestartDraft() async {
        guard !closing, !isBusy, !isInspecting, !isLoadingChanges, !hasPendingChoice, offersRestartDraft,
              let source = selected, let engine = engine as? any WorkflowRestartDraftAppEngine else { return }
        let generation = selectionGeneration
        isLoadingChanges = true; defer { isLoadingChanges = false }
        restartDraft = nil; restartDraftError = nil
        do {
            let shown = try await engine.restartDraftPreview(source.id)
            try Task.checkCancellation()
            guard generation == selectionGeneration, !closing, detailIsCurrent, selected == source else { return }
            guard shown.source == source else { throw WorkflowError.invalidReference }
            _ = try shown.origin
            restartDraft = shown
        } catch {
            if generation == selectionGeneration, !closing {
                restartDraftError = "새 초안 근거 대조 실패 · 원래 실행/검증 종료와 현재 프로젝트 범위를 확인하세요. \(error)"
            }
        }
    }
    func createRestartDraft(goal: String, confirmed: Bool) async {
        guard !closing, !isBusy, !isInspecting, !isLoadingChanges, !hasPendingChoice, offersRestartDraft,
              confirmed, !goal.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              goal.utf8.count <= 8192, !goal.contains("\0"), let shown = restartDraft, shown.source == selected,
              let engine = engine as? any WorkflowRestartDraftAppEngine else { return }
        let generation = selectionGeneration
        isBusy = true; restartDraftError = nil
        do {
            let id = try await engine.createRestartDraft(shown, goal: goal)
            try Task.checkCancellation()
            guard generation == selectionGeneration, !closing else { isBusy = false; return }
            await refresh()
            guard generation == selectionGeneration, !closing else { isBusy = false; return }
            guard errorMessage == nil, let saved = workflows.first(where: { $0.id == id }),
                  saved.projectID == shown.source.projectID, try saved.restartOrigin == shown.origin
            else { throw WorkflowError.conflict }
            select(id); isBusy = false
            await inspect()
        } catch {
            isBusy = false
            if generation == selectionGeneration, !closing {
                restartDraftError = "후속 초안 저장 확인 필요 · 같은 원래 작업으로 다시 요청하면 저장된 초안을 확인합니다. \(error)"
            }
        }
    }
    func createFailureFollowUp() async {
        guard !closing, !isBusy, !isInspecting, !isLoadingChanges, !hasPendingChoice, detailIsCurrent,
              let merge, merge.intent.dispatch.workflowID == selectedID,
              let evidence = e2e, evidence.canCreateFailureFollowUp,
              evidence.mergeID == merge.intent.id, evidence.candidateOID == merge.intent.candidate.commitOID,
              let engine = engine as? any WorkflowFailureFollowUpAppEngine else { return }
        let generation = selectionGeneration
        isBusy = true; actionError = nil
        do {
            let id = try await engine.createFailureFollowUp(merge.intent, evidence: evidence)
            try Task.checkCancellation()
            guard generation == selectionGeneration, !closing else { isBusy = false; return }
            await refresh()
            guard generation == selectionGeneration, !closing else { isBusy = false; return }
            guard errorMessage == nil, snapshot?.workflows.contains(where: { $0.id == id }) == true
            else { throw WorkflowError.conflict }
            select(id)
            isBusy = false
            await inspect()
        } catch {
            isBusy = false
            if generation == selectionGeneration, !closing {
                actionError = "후속 초안 저장 확인 필요 · 같은 실패로 다시 요청하면 저장된 초안을 확인합니다. \(error)"
            }
        }
    }
    func inspect() async {
        guard !closing, !isInspecting, !isLoadingChanges, let engine, let id = selectedID else { return }
        let generation = selectionGeneration
        restartDraft = nil; restartDraftError = nil
        initialDelivery = nil; deliveryContinuation = nil; deliveryContinuationError = nil; deliveryRecoveries = []; deliveryRecoveryError = nil; changes = nil; merge = nil; e2e = nil; e2eError = nil; changesError = nil; changesAttemptID = nil
        detail = nil
        isInspecting = true; defer { isInspecting = false }
        do {
            let value = try await engine.inspect(id)
            guard generation == selectionGeneration, !closing else { return }
            guard value.workflow.id == id else { throw WorkflowError.invalidReference }
            if let observed = value.delivery?.merge {
                guard observed.intent.dispatch.workflowID == id, observed.intent.dispatch.projectID == value.workflow.projectID
                else { throw WorkflowError.invalidReference }
            }
            if let observed = value.delivery?.e2e {
                guard observed.mergeID == value.delivery?.merge?.intent.id,
                      observed.candidateOID == value.delivery?.merge?.intent.candidate.commitOID
                else { throw WorkflowError.invalidReference }
            }
            detail = value; detailError = nil
            if let delivery = value.delivery, detailIsCurrent {
                merge = delivery.merge; e2e = delivery.e2e
                if let merge { await loadDeliveryRecoveries(merge.intent, generation: generation) }
                guard generation == selectionGeneration, !closing else { return }
                changesAttemptID = delivery.merge?.intent.dispatch.attempt.id
                if delivery.merge != nil && delivery.e2e == nil { e2eError = "E2E 기록을 확인하지 못했습니다. 전체 진행 결과를 다시 조회하세요." }
            }
            if let pending = pendingRecovery,
               value.recoveries.contains(where: { $0.attemptID == pending.item.attemptID && $0.confirmation == pending.confirmation && $0.releasesSettled }) {
                pendingRecovery = nil
            }
            if let pending = pendingReview,
               value.reviews.contains(where: { $0.recovery?.decision.id == pending.id && $0.recovery?.applied == true }) { pendingReview = nil }
        } catch is CancellationError { }
        catch { if generation == selectionGeneration { detailError = "상세 조회 실패 · 이전 조회는 현재 승인 근거가 아닙니다. \(error)" } }
    }
    func confirm(_ item: WorkflowWorkspaceRecovery, stopped: Bool, note: String) async {
        guard !closing, !isBusy, !isInspecting, pendingReview == nil, let engine else { return }
        let submitted = WorkflowTerminationConfirmation(processesStopped: stopped, note: note)
        guard stopped, !note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, note.utf8.count <= 4_096, item.canConfirm,
              item.confirmation == nil || item.confirmation == submitted else { return }
        if let prior = pendingRecovery {
            guard prior.item.attemptID == item.attemptID, prior.confirmation == submitted else { return }
        } else { pendingRecovery = (item, submitted) }
        guard let pending = pendingRecovery else { return }
        isBusy = true; defer { isBusy = false }
        do {
            try await engine.confirm(pending.item, confirmation: pending.confirmation)
            pendingRecovery = nil; actionError = nil
        } catch { actionError = "해제 반영을 확인하지 못했습니다. 같은 선택으로만 다시 확인할 수 있습니다. \(error)" }
        await inspect(); await refresh()
    }
    func decide(_ item: WorkflowWorkspaceReview, action: WorkflowCandidateReviewDecision.Action,
                dispositions: [WorkflowReviewDisposition], reason: String) async {
        guard !closing, !isBusy, !isInspecting, pendingRecovery == nil, let engine, let request = item.request,
              !reason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, reason.utf8.count <= 4_096 else { return }
        let original = item.recovery?.decision
        if let pending = pendingReview {
            guard pending.request.id == request.id, pending.action == action, pending.dispositions == dispositions, pending.reason == reason else { return }
        } else {
            guard original == nil || (original?.action == action && original?.dispositions == dispositions && original?.reason == reason) else { return }
            pendingReview = .init(request: request, id: original?.id ?? UUID(), action: action, dispositions: dispositions, reason: reason)
        }
        guard let pending = pendingReview else { return }
        isBusy = true; defer { isBusy = false }
        do {
            try await engine.decide(pending.request, id: pending.id, action: pending.action, dispositions: pending.dispositions, reason: pending.reason)
            pendingReview = nil; actionError = nil
        } catch { actionError = "검토 결정 반영을 확인하지 못했습니다. 원래 선택을 유지합니다. \(error)" }
        await inspect(); await refresh()
    }
    func pause() async { await control(stopping: false) }
    func stop() async { await control(stopping: true) }
    func resume() async {
        guard !closing, !isBusy, !isInspecting, !isLoadingChanges, !hasPendingChoice, canControlImplementation,
              let engine = engine as? any WorkflowProgressAppEngine, let record = selected else { return }
        isBusy = true; defer { isBusy = false }
        do { try await engine.resume(record.id, revision: record.revision); actionError = nil }
        catch { actionError = "후속 단계 재개를 확인하지 못했습니다. 원래 승인·기한·준비물을 확인하세요. \(error)" }
        await refresh()
    }
    private func control(stopping: Bool) async {
        guard !closing, !isBusy, !isInspecting, !isLoadingChanges, !hasPendingChoice, canControlImplementation, let engine, let record = selected else { return }
        isBusy = true; defer { isBusy = false }
        do {
            if stopping { try await engine.stop(record.id, revision: record.revision) }
            else { try await engine.pause(record.id, revision: record.revision) }
            actionError = nil
        } catch { actionError = "제어 결과를 확인하지 못했습니다. 상태를 다시 조회하세요. \(error)" }
        await refresh()
    }
    func prepareToQuit() async -> Bool {
        guard !opening, !isBusy, !isInspecting, !isLoadingChanges, !refreshing else { return false }
        closing = true
        let task = loop; loop = nil; task?.cancel(); await task?.value
        observing = false
        await engine?.close(); engine = nil; ownsEngine = false
        return true
    }
    func resumeAfterCancelledQuit() async { closing = false; await open() }
}
