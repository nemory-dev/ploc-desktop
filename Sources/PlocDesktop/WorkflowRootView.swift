import PlocCore
import PlocRuntime
import SwiftUI

struct WorkflowRootView: View {
    @ObservedObject var model: WorkflowAppModel
    let returnToTasks: () -> Void
    @State private var showsArchived = false
    @FocusState private var keyboardFocus: WorkflowNavigationAnchor?
    @AccessibilityFocusState private var readingFocus: WorkflowNavigationAnchor?

    private var navigationTargets: WorkflowNavigationTargets {
        WorkflowNavigationTargets(keyboard: $keyboardFocus, reading: $readingFocus)
    }

    private var listedWorkflows: [WorkflowRecord] {
        model.workflows.filter { (model.snapshot?.archivedWorkflowIDs.contains($0.id) == true) == showsArchived }
    }
    var body: some View {
        Group {
            if model.snapshot != nil && model.availability != .loading {
                workspace
            } else {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Workflow").font(.title2.bold())
                    switch model.availability {
                    case .unregistered:
                        Text("이 저장 위치에는 등록된 Workflow가 없습니다.")
                        Button("작업 실행·검토로 돌아가기", action: returnToTasks)
                        DisclosureGroup("합성 실행 절차") {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("Ploc Desktop 소스 폴더에서 아래 명령으로 임시 프로젝트를 준비하세요. 앱을 종료한 뒤 같은 터미널에서 마지막 명령을 실행하세요.")
                                Text(verbatim: """
                                manifest=$(mktemp)
                                PLOC_WORKFLOW_AUTHORING_UI_EXPORT="$manifest" swift test --filter WorkflowEndToEndTests.manualAuthoringFixtureCanReopenBeforeInput
                                open .build/PlocDesktop.app --args --storage-directory "$(plutil -extract storage raw -o - "$manifest")" --workflow-synthetic-config "$(plutil -extract configuration raw -o - "$manifest")"
                                """).font(.callout.monospaced()).textSelection(.enabled)
                            }.padding(.vertical, 6)
                        }
                        Button("다시 조회") { Task { await model.reload() } }.disabled(!model.canRetryObservation)
                    case .failed:
                        if let error = model.errorMessage { WorkflowNotice(text: error) }
                        if model.canRetryObservation { Button("다시 조회") { Task { await model.reload() } } }
                    default:
                        ProgressView("Workflow를 확인하는 중")
                    }
                }.padding(24).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }.task { await model.open() }
    }
    private var workspace: some View {
        HSplitView {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Workflow").font(.title2.bold())
                    Spacer()
                    Button("새로고침", systemImage: "arrow.clockwise") { Task { await model.reload() } }
                        .disabled(!model.canRetryObservation)
                        .labelStyle(.iconOnly).help("저장된 Workflow와 실행 상태 다시 조회")
                }.padding(.horizontal)
                if model.canCompose && !(model.showsInbox && model.offersFirstTask) {
                    WorkspaceSidebarAction(title: "새 작업", symbol: "plus") { model.select(nil) }.padding(.horizontal, 8)
                        .disabled(model.isBusy || model.hasPendingChoice)
                }
                let showInbox = { model.openInbox() }
                WorkspaceSidebarAction(title: "확인할 일", symbol: "tray", selected: model.showsInbox, action: showInbox)
                    .workflowNavigationAction(.sidebar, targets: navigationTargets, action: showInbox).padding(.horizontal, 8)
                if model.retrospectiveEngine != nil {
                    WorkspaceSidebarAction(title: "회고", symbol: "doc.text.magnifyingglass", selected: model.showsRetrospectives) {
                        model.clearWorkflowNavigation()
                        model.showsRetrospectives = true; model.showsInbox = false; model.showsMetrics = false
                    }.padding(.horizontal, 8)
                }
                if model.metricsEngine != nil {
                    WorkspaceSidebarAction(title: "성과", symbol: "chart.bar", selected: model.showsMetrics) {
                        model.clearWorkflowNavigation()
                        model.showsMetrics = true; model.showsInbox = false; model.showsRetrospectives = false
                    }.padding(.horizontal, 8)
                }
                Picker("세션 목록", selection: $showsArchived) {
                    Text("활성").tag(false); Text("보관됨").tag(true)
                }.pickerStyle(.segmented).padding(.horizontal)
                List(selection: Binding(get: { model.showsInbox || model.showsRetrospectives || model.showsMetrics ? nil : model.selectedID }, set: { if let id = $0 { model.select(id) } })) {
                    ForEach(listedWorkflows, id: \.id) { workflow in
                        VStack(alignment: .leading, spacing: 5) {
                            Text(workflow.goal).lineLimit(2)
                            Text("계획·구현: \(WorkflowText.state(workflow.state))").font(.caption)
                            Text("프로젝트 \(workflow.projectID.uuidString.prefix(8))").font(.caption2).foregroundStyle(.secondary)
                        }.padding(.vertical, 4).tag(workflow.id)
                    }
                }
                if listedWorkflows.isEmpty && model.availability == .ready { Text(showsArchived ? "보관된 세션이 없습니다." : "활성 Workflow가 없습니다.").foregroundStyle(.secondary).padding() }
                Text(model.observing ? "실행 상태 관측 중" : "관측 대기").font(.caption).padding(.horizontal)
            }.padding(.vertical).frame(minWidth: 240, idealWidth: 280, maxWidth: 340)
            VStack(alignment: .leading, spacing: 0) {
                if let back = model.workflowBackLabel {
                    WorkflowNavigationButton(title: back, systemImage: "arrow.uturn.backward",
                        target: .returnLink, targets: navigationTargets,
                        disabled: !model.canReturnFromWorkflow) {
                        Task { await model.returnFromWorkflowLink() }
                    }.padding(.horizontal, 24).padding(.top, 10)
                }
                if let notice = model.navigationNotice {
                    Text(notice).font(.callout).padding(.horizontal, 24).padding(.top, 6)
                }
                ScrollViewReader { proxy in
                    ScrollView { detailContent }
                        .task(id: model.navigationFocus) {
                            guard let target = model.navigationFocus?.anchor else { return }
                            await Task.yield()
                            guard !Task.isCancelled else { return }
                            if target != .sidebar && target != .returnLink { proxy.scrollTo(target, anchor: .center) }
                            keyboardFocus = target
                            readingFocus = target
                        }
                }
            }.frame(minWidth: 600)
        }
    }

    private var detailContent: some View {
        VStack(alignment: .leading, spacing: 18) {
            if let error = model.errorMessage { WorkflowNotice(text: error) }
            if model.availability == .partial || model.availability == .failed {
                if let date = model.lastSuccessfulObservation {
                    Text("마지막 전체 조회 성공 \(date.formatted())").font(.caption)
                }
                Button("상태 다시 조회") { Task { await model.reload() } }.disabled(!model.canRetryObservation)
            }
            if let error = model.actionError { WorkflowNotice(text: error) }
            ForEach(Array((model.snapshot?.issues ?? []).enumerated()), id: \.offset) { _, issue in
                let attempt = issue.attemptID.map { " · 시도 \($0.uuidString.prefix(8))" } ?? ""
                WorkflowNotice(text: "\(issue.operation) · 작업 \(issue.workflowID.uuidString.prefix(8))\(attempt) · \(issue.message)")
            }
            if model.showsMetrics, let engine = model.metricsEngine {
                WorkflowMetricsView(engine: engine, openWorkflow: model.select)
            } else if model.showsRetrospectives, let engine = model.retrospectiveEngine {
                WorkflowRetrospectiveView(engine: engine, workflows: model.workflows, openWorkflow: model.select)
            } else if model.showsInbox {
                WorkflowInboxView(model: model, targets: navigationTargets)
            } else if let record = model.selected {
                let current = model.hasCurrentObservation(for: record.id)
                detailSummary(record)
                if !current { Text("이 작업의 현재 상태를 확인한 뒤 결정을 계속할 수 있습니다.") }
                if model.snapshot?.archivedWorkflowIDs.contains(record.id) == true {
                    Label("보관된 세션 · 원래 결과와 근거", systemImage: "archivebox").font(.headline)
                }
                if let engine = model.humanMeasurementEngine {
                    WorkflowHumanMeasurementView(workflowID: record.id, engine: engine, openWorkflow: model.select).id(record.id)
                    Divider()
                }
                if record.planning != nil && record.execution == nil {
                    WorkflowPlanView(model: model, record: record).id(record.plans.last?.id ?? record.id)
                        .disabled(!current)
                } else {
                    WorkflowProgressView(model: model, record: record).id(record.id)
                    if record.planning != nil {
                        DisclosureGroup("승인된 계획·검토 이력") {
                            WorkflowPlanView(model: model, record: record).id(record.plans.last?.id ?? record.id)
                                .disabled(!current)
                        }
                    }
                }
                Divider()
                HStack {
                    Text("검토·복구·사용량").font(.title3.bold())
                    Spacer()
                    if model.isInspecting { ProgressView().controlSize(.small) }
                    Button("원본 대조하여 조회") { Task { await model.inspect() } }
                        .disabled(model.isInspecting || model.isBusy)
                }
                if let error = model.detailError { WorkflowNotice(text: error) }
                if let detail = model.detail, detail.workflow.id == record.id {
                    Text("상세 확인: \(detail.sampledAt.formatted(date: .omitted, time: .standard)) · 상태 버전 \(detail.workflow.revision)")
                        .font(.caption).foregroundStyle(.secondary)
                    if !model.detailIsCurrent { WorkflowNotice(text: "상태가 변경되었습니다. 저장된 검토·복구 선택은 실행 직전에 다시 검증합니다.") }
                    ForEach(Array(detail.issues.enumerated()), id: \.offset) { _, issue in
                        WorkflowNotice(text: "\(issue.operation) · \(issue.attemptID?.uuidString.prefix(8) ?? "—"): \(issue.message)")
                    }
                    if record.planning?.calls.isEmpty == false {
                        Text("아래 사용량은 계획·보완·검토 호출과 승인 후 실행 단계의 시도를 포함합니다.")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                    WorkflowUsageView(summary: detail.usage)
                    ForEach(detail.recoveries, id: \.attemptID) { item in
                        Divider(); WorkflowRecoveryView(model: model, item: item).id(item.attemptID)
                            .disabled(!current)
                    }
                    ForEach(detail.reviews, id: \.dispatch.attempt.id) { item in
                        Divider(); WorkflowReviewDecisionView(model: model, item: item).id(item.dispatch.attempt.id)
                            .disabled(!current)
                    }
                    if !detail.requests.isEmpty {
                        Divider(); Text("제공자 요청 이력").font(.headline)
                        Text("복원된 요청은 당시 상태와 접수 기록을 표시합니다. 현재 소유 실행의 유효한 요청만 답변할 수 있습니다.")
                            .font(.callout).foregroundStyle(.secondary)
                        ForEach(detail.requests) { request in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(request.approval.detail).font(.headline)
                                WorkflowNavigationButton(title: "이 요청·접수 확인", target: .detailRequest(request.id), targets: navigationTargets) {
                                    model.openInbox(from: .detailRequest(request.id), request: request)
                                }
                                Text("\(request.projection.state.rawValue) · 요청 \(request.id.uuidString)").font(.caption)
                                Text(request.receipt.map { "접수 상태: \( $0.delivery.rawValue)" } ?? "접수 기록 없음 · 실행 결과 미확인").font(.caption)
                            }.textSelection(.enabled)
                        }
                    }
                    if detail.recoveries.isEmpty && detail.reviews.isEmpty {
                        Text(detail.issues.isEmpty ? "현재 조회에서 검토·복구 선택 항목이 없습니다." : "원본 조회 오류를 해결하기 전에는 확인할 일이 없다고 판단할 수 없습니다.")
                            .foregroundStyle(.secondary)
                    }
                } else {
                    Text("원본 대조하여 조회를 누르면 저장된 검토, 원래 해제 기록, 사용량을 확인할 수 있습니다.")
                        .foregroundStyle(.secondary)
                }
            } else if !model.planningProjects.isEmpty {
                WorkflowProjectView(model: model)
                    .disabled(!model.canCompose)
            } else {
                Text("확인할 일이나 목록의 작업을 선택하세요.")
            }
        }.padding(24).frame(maxWidth: .infinity, alignment: .leading)
    }

    private func detailSummary(_ record: WorkflowRecord) -> some View {
        let requests = model.providerRequests.filter { $0.dispatch.workflowID == record.id && ($0.canAnswer || model.pendingProviderAnswers[$0.id] != nil) }
            .sorted(by: WorkflowInboxOrder.precedes)
        let pending = model.pendingProviderAnswers.values.filter { $0.request.dispatch.workflowID == record.id }
            .sorted { WorkflowInboxOrder.precedes($0.request, $1.request) }
        let first = pending.first?.request ?? requests.first
        return VStack(alignment: .leading, spacing: 6) {
            WorkflowGoalView(record: record).focusable()
                .workflowNavigationTarget(.detailHeading, targets: navigationTargets)
            Text("프로젝트 \(record.projectID.uuidString.prefix(8)) · \(WorkflowText.state(record.state))")
            if let date = model.snapshot?.sampledAt {
                Text("마지막 관측 \(date.formatted())").font(.caption)
            }
            if let first {
                Text(pending.isEmpty ? "답변할 요청 \(requests.count)개 · 도착순" : "원래 응답의 접수 확인 \(pending.count)개")
                Text(first.approval.detail).lineLimit(2).textSelection(.enabled)
            }
            WorkflowNavigationButton(title: pending.isEmpty ? "확인할 일에서 요청 보기" : "확인할 일에서 원래 응답 접수 확인",
                                     target: .detailInbox, targets: navigationTargets) {
                model.openInbox(from: .detailInbox, request: first)
            }
        }
    }
}

struct WorkflowNavigationTargets {
    let keyboard: FocusState<WorkflowNavigationAnchor?>.Binding
    let reading: AccessibilityFocusState<WorkflowNavigationAnchor?>.Binding
}

struct WorkflowNavigationButton: View {
    let title: String
    var systemImage: String?
    let target: WorkflowNavigationAnchor
    let targets: WorkflowNavigationTargets
    var disabled = false
    let action: () -> Void
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: action) {
            if let systemImage { Label(title, systemImage: systemImage) }
            else { Text(title) }
        }
        .workflowNavigationAction(target, targets: targets, disabled: disabled || !isEnabled, action: action)
    }
}

extension View {
    /// Keep a destination when macOS skips buttons during Tab navigation. A pending
    /// action may be disabled without redirecting input to a text field.
    fileprivate func workflowNavigationAction(_ target: WorkflowNavigationAnchor, targets: WorkflowNavigationTargets,
                                             disabled: Bool = false, action: @escaping () -> Void) -> some View {
        self.disabled(disabled)
            .focusable()
            .onKeyPress(.space, phases: .down) { press in
                guard press.modifiers.isEmpty, !disabled else { return .ignored }
                action()
                return .handled
            }
            .workflowNavigationTarget(target, targets: targets)
    }

    func workflowNavigationTarget(_ target: WorkflowNavigationAnchor, targets: WorkflowNavigationTargets) -> some View {
        id(target).focused(targets.keyboard, equals: target)
            .accessibilityFocused(targets.reading, equals: target)
    }
}

private struct WorkflowNotice: View {
    let text: String
    var body: some View { Label(text, systemImage: "exclamationmark.triangle").font(.callout).textSelection(.enabled) }
}

private struct WorkflowUsageView: View {
    let summary: WorkflowUsageSummary?
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("사용량").font(.headline)
            if let summary {
                Text("\(summary.source == .synthetic ? "합성 근거" : "관측 근거") · \(summary.isFinal ? "호출 정산 완료" : "예비 집계") · 계획·검토 \(summary.planningCalls.count)회 / 실행 시도 \(summary.attempts.count)회 / 회고 \(summary.retrospectiveCalls.count)회")
                    .font(.caption).foregroundStyle(.secondary)
                ForEach(summary.providers, id: \.provider) { provider in
                    Text("\(provider.provider.rawValue.capitalized): 관측 입력 \(provider.observedInputTokens.map(String.init) ?? "미확인") 토큰 · \(provider.completeAttemptCount)/\(provider.attemptCount) 시도 완전 · \(provider.coverage.rawValue)")
                }
                ForEach(summary.attempts.filter { $0.error != nil }, id: \.attempt.id) { attempt in
                    if let error = attempt.error {
                        WorkflowNotice(text: "시도 \(attempt.attempt.id.uuidString.prefix(8)) 사용량 조회 오류: \(String(describing: error))")
                    }
                }
                ForEach(summary.planningCalls, id: \.invocation.id) { call in
                    Text("\(WorkflowText.role(call.invocation.role)) · \(call.invocation.id.uuidString.prefix(8)) · \(call.report?.observedInputTokens.map(String.init) ?? "미확인") 토큰 · \(call.report?.coverage.rawValue ?? "unknown")")
                        .font(.caption)
                    if let error = call.error { WorkflowNotice(text: "계획 호출 사용량 조회 오류: \(error)") }
                }
                ForEach(summary.retrospectiveCalls, id: \.call.id) { call in
                    Text("회고 · \(call.call.id.uuidString.prefix(8)) · \(call.report?.observedInputTokens.map(String.init) ?? "미확인") 토큰 · \(call.report?.coverage.rawValue ?? "unknown")")
                        .font(.caption)
                    if let error = call.error { WorkflowNotice(text: "회고 호출 사용량 조회 오류: \(error)") }
                }
                Text("누락된 사용량은 0으로 계산하지 않습니다. 합성 수치는 실제 과금·효율 개선의 근거가 아닙니다.")
                    .font(.caption).foregroundStyle(.secondary)
            } else { Text("사용량을 확인하지 못했습니다.").foregroundStyle(.secondary) }
        }
    }
}

private struct WorkflowRecoveryView: View {
    @ObservedObject var model: WorkflowAppModel
    let item: WorkflowWorkspaceRecovery
    @State private var stopped = false
    @State private var note = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("검증 제출 복구 · \(item.attemptID.uuidString.prefix(8))").font(.headline)
            Text("검증 결과: \(item.allResolved ? "종료 근거 있음" : "미확인 포함") · 제출 해제: \(item.releasesSettled ? "추가 해제 없음" : "미완료")")
            switch item {
            case .code(let snapshot, _, let released):
                ForEach(snapshot.validations, id: \.id) { validation in
                    WorkflowValidationRecoveryView(validation: validation, released: released.contains(validation.id))
                }
            case .candidate(let snapshot, _, let released):
                ForEach(snapshot.validations, id: \.id) { validation in
                    WorkflowValidationRecoveryView(validation: validation, released: released.contains(validation.id))
                }
            }
            Text("프로세스가 모두 종료되었음을 직접 확인한 뒤 제출을 해제합니다. 원래 결과는 유지하며, 성공 처리나 자동 재시도를 하지 않습니다.")
                .font(.callout).foregroundStyle(.secondary)
            if let confirmation = item.confirmation {
                Text("원래 확인: \(confirmation.note)").textSelection(.enabled)
                if !item.releasesSettled {
                    Button("원래 확인으로 해제 재개") { Task { await model.confirm(item, stopped: confirmation.processesStopped, note: confirmation.note) } }
                        .disabled(model.isBusy || model.isInspecting || !item.canConfirm)
                }
            } else if let pending = model.pendingRecovery, pending.item.attemptID == item.attemptID {
                Text("반영 확인 대기: \(pending.confirmation.note)").textSelection(.enabled)
                Button("같은 확인으로 다시 조회·반영") {
                    Task { await model.confirm(pending.item, stopped: pending.confirmation.processesStopped, note: pending.confirmation.note) }
                }.disabled(model.isBusy || model.isInspecting)
            } else {
                Toggle("이 시도의 모든 검증 프로세스가 종료된 것을 직접 확인했습니다", isOn: $stopped)
                TextField("확인한 근거와 포기 이유", text: $note, axis: .vertical).lineLimit(2...6)
                Button("확인 기록 후 제출 해제") { Task { await model.confirm(item, stopped: stopped, note: note) } }
                    .disabled(!stopped || note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || note.utf8.count > 4_096 || !item.canConfirm || model.isBusy || model.isInspecting || model.hasPendingChoice)
            }
            if !item.canConfirm { WorkflowNotice(text: "살아 있는 프로세스 또는 그룹이 관측되어 해제할 수 없습니다.") }
        }
    }
}

private struct WorkflowValidationRecoveryView<Target: Codable & Equatable & Sendable>: View {
    let validation: WorkflowValidationRecovery<Target>
    let released: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("\(validation.validationID) · \(validation.id.uuidString)").font(.caption.monospaced())
            Text("관측: \(validation.observation.rawValue) · \(validation.resolved ? "종료 결과 보존" : "결과 미확인") · \(released ? "해제 기록 있음" : "해제 기록 없음")")
                .font(.caption)
            if let process = validation.process {
                Text("원래 PID \(process.pid) / PGID \(process.pgid) · 현재 그룹 \(validation.liveGroupObserved ? "관측됨" : "관측 안 됨")")
                    .font(.caption)
                Text("저장된 PID만으로 종료를 판단하지 마세요. 이 화면은 복원된 프로세스에 종료 신호를 보내지 않습니다.")
                    .font(.caption).foregroundStyle(.secondary)
            } else { Text("저장된 자식 식별정보 없음 · 미실행의 증거는 아닙니다.").font(.caption).foregroundStyle(.secondary) }
        }.textSelection(.enabled)
    }
}

private struct WorkflowReviewDecisionView: View {
    @ObservedObject var model: WorkflowAppModel
    let item: WorkflowWorkspaceReview
    @State private var reason = ""
    @State private var rejected = Set<String>()
    @State private var findingReasons: [String: String] = [:]
    @State private var preparationError: String?
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("\(item.purpose == .plan ? "앞쪽 계획 검토" : "후보 검토") · \(item.dispatch.attempt.id.uuidString.prefix(8))").font(.headline)
            if item.purpose == .plan {
                Text("원래 계획·지시문에 대한 사람 결정입니다. 코드 검증·후보 반영 승인이 아니며, 후속 호출은 수동 실행 화면에서 선택해 준비·제출합니다.")
                    .font(.callout).foregroundStyle(.secondary)
                if let preparation = item.planPreparation {
                    DisclosureGroup("원래 계획 검토 입력") {
                        ForEach(preparation.context.inputs, id: \.id) { input in
                            Text(input.id).font(.caption.bold())
                            Text(input.text).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                        }
                    }
                }
                if let review = item.preservedPlanReview {
                    DisclosureGroup("결정에 사용한 Claude 응답") {
                        Text("의견: \(review.result.verdict.rawValue) · 입력 완전성: \(review.result.coverage.complete ? "완전" : "불완전")")
                        ForEach(review.result.findings, id: \.id) { finding in
                            Text("\(finding.severity.rawValue) · \(finding.location)\n\(finding.evidence)\n영향: \(finding.impact)\n제안: \(finding.suggestion)")
                        }
                    }.textSelection(.enabled)
                }
            } else { WorkflowChangesView(model: model, item: item) }
            if let preparationError { WorkflowNotice(text: preparationError) }
            if let recovery = item.recovery {
                Text("원래 결정: \(recovery.decision.action == .approve ? "검토 승인" : "변경 요청") · \(recovery.recorded ? "기록됨" : "기록 중단") · \(recovery.applied ? "단계 반영됨" : "단계 미반영")")
                Text(recovery.decision.reason).textSelection(.enabled)
                ForEach(recovery.decision.dispositions, id: \.findingID) { disposition in
                    Text("\(disposition.findingID) · \(disposition.action.rawValue): \(disposition.reason)").font(.callout).textSelection(.enabled)
                }
                if !recovery.applied, item.request != nil {
                    Button("원래 검토 결정 재개") {
                        Task { await model.decide(item, action: recovery.decision.action, dispositions: recovery.decision.dispositions, reason: recovery.decision.reason) }
                    }.disabled(model.isBusy || model.isInspecting)
                }
            } else if let pending = model.pendingReview, pending.request.id == item.dispatch.attempt.id {
                Text("반영 확인 대기: \(pending.reason)").textSelection(.enabled)
                Button("같은 검토 결정 재개") {
                    Task { await model.decide(item, action: pending.action, dispositions: pending.dispositions, reason: pending.reason) }
                }.disabled(model.isBusy || model.isInspecting)
            } else if let request = item.request {
                Text("Claude 의견: \(request.review.result.verdict == .accept ? "수용" : "보완") · 입력 \(request.review.result.coverage.complete ? "완전" : "불완전")")
                ForEach(request.blockers.sorted(by: { $0.rawValue < $1.rawValue }), id: \.self) { blocker in
                    WorkflowNotice(text: WorkflowText.blocker(blocker))
                }
                ForEach(request.review.result.findings, id: \.id) { finding in
                    VStack(alignment: .leading, spacing: 5) {
                        Text("\(finding.severity.rawValue) · \(finding.location)").font(.headline)
                        Text(finding.evidence); Text("영향: \(finding.impact)"); Text("제안: \(finding.suggestion)")
                        Toggle("이 지적을 사람 판단으로 기각", isOn: Binding(get: { rejected.contains(finding.id) }, set: { if $0 { rejected.insert(finding.id) } else { rejected.remove(finding.id) } }))
                        TextField("판단 이유 · 선택하지 않으면 보류", text: Binding(get: { findingReasons[finding.id] ?? "" }, set: { findingReasons[finding.id] = $0 }), axis: .vertical)
                    }.textSelection(.enabled)
                }
                TextField("검토 결정 이유", text: $reason, axis: .vertical).lineLimit(2...6)
                HStack {
                    Button("검토 승인") { submit(.approve) }.disabled(!canApprove(request))
                    Button("변경 요청") { submit(.requestChanges) }
                }.disabled(reason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || reason.utf8.count > 4_096 || model.isBusy || model.isInspecting || model.hasPendingChoice)
                Text("검토 승인은 이 단계에만 반영됩니다. 변경 요청은 실패로 기록하며 자동 수정·재시도·브랜치 반영을 시작하지 않습니다.")
                    .font(.caption).foregroundStyle(.secondary)
            } else { Text("현재 승인 가능한 검토가 없습니다.").foregroundStyle(.secondary) }
        }
    }
    private func canApprove(_ request: WorkflowCandidateReviewRequest) -> Bool {
        request.blockers.subtracting([.unresolvedFinding]).isEmpty && request.review.result.findings.allSatisfy {
            !(findingReasons[$0.id] ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
            (![.blocking, .high].contains($0.severity) || rejected.contains($0.id))
        }
    }
    private func submit(_ action: WorkflowCandidateReviewDecision.Action) {
        guard let request = item.request else { return }
        do {
            let digest = try request.review.result.digest
            let dispositions = request.review.result.findings.compactMap { finding -> WorkflowReviewDisposition? in
                guard let note = findingReasons[finding.id], !note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
                return .init(findingID: finding.id, reviewDigest: digest, action: rejected.contains(finding.id) ? .rejected : .deferred, decidedBy: .human, reason: note)
            }
            Task { await model.decide(item, action: action, dispositions: dispositions, reason: reason) }
        } catch { preparationError = "검토 원본 식별값을 만들지 못했습니다. \(error)" }
    }
}

enum WorkflowText {
    static func state(_ value: WorkflowState) -> String {
        switch value {
        case .draft: "초안"; case .planning: "계획 작성 중"; case .awaitingPlanApproval: "계획 승인 대기"
        case .running: "진행 중"; case .paused: "일시정지"; case .needsAttention: "확인 필요"; case .integrating: "통합 중"
        case .awaitingMergeApproval: "반영 승인 대기"; case .validating: "검증 중"; case .completed: "완료"
        case .failed: "실패"; case .cancelled: "취소"; case .unknown: "미확인"; case .archived: "보관됨"
        }
    }
    static func role(_ value: WorkflowRole) -> String {
        switch value { case .planning: "계획"; case .implementation: "구현"; case .review: "검토"; case .retrospective: "회고" }
    }
    static func outcome(_ value: WorkflowAttemptOutcome) -> String {
        switch value { case .unknown: "미확인"; case .running: "실행 중"; case .succeeded: "성공"; case .failed: "실패"; case .cancelled: "취소"; case .stale: "무효화됨" }
    }
    static func recovery(_ value: WorkflowRecoveryDecision) -> String {
        switch value { case .undecidable: "판정 불가"; case .notSubmitted: "미제출 확인"; case .acceptedNotDispatched: "접수·실행 전"; case .acceptedRunning: "실행 관측"; case .terminationObserved: "종료 관측" }
    }
    static func blocker(_ value: WorkflowReviewBlocker) -> String {
        switch value { case .bindingMismatch: "검토 대상 불일치"; case .incompleteInput: "필수 입력 불완전"; case .readOnlyUnverified: "읽기 전용 근거 미확인"; case .validationFailed: "필수 검증 실패·누락"; case .unresolvedFinding: "각 지적에 사람 판단 필요" }
    }
}
