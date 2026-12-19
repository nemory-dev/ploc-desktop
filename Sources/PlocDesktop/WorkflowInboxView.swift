import PlocCore
import PlocRuntime
import PlocRuntimeProtocol
import SwiftUI

struct WorkflowInboxView: View {
    @ObservedObject var model: WorkflowAppModel
    let targets: WorkflowNavigationTargets
    @State private var sourceRequest: WorkflowProviderRequest?
    @State private var sourceOrigin: (request: WorkflowProviderRequest, entry: UUID)?
    private var requests: [WorkflowProviderRequest] { model.visibleInboxRequests }
    private var projectID: UUID? { model.inboxFilter.projectID }
    private var query: String { model.inboxFilter.query }
    private var history: Bool { model.inboxFilter.history }
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("확인할 일").font(.title2.bold()).focusable()
                .workflowNavigationTarget(.inboxHeading, targets: targets)
            if model.offersFirstTask && projectID == nil && query.isEmpty && !history {
                Button("첫 작업 작성", systemImage: "plus") { model.select(nil) }
                    .buttonStyle(.borderedProminent).disabled(model.isBusy || model.hasPendingChoice)
            }
            HStack {
                Picker(selection: $model.inboxFilter.projectID) {
                    Text("모든 프로젝트").tag(nil as UUID?)
                    ForEach(Array(Set(model.workflows.map(\.projectID))).sorted { $0.uuidString < $1.uuidString }, id: \.self) { id in
                        Text("프로젝트 \(id.uuidString.prefix(8))").tag(Optional(id))
                    }
                } label: {
                    Label("프로젝트", systemImage: "folder").labelStyle(WorkspaceRowLabelStyle())
                }
                .pickerStyle(.menu).buttonStyle(.borderless).frame(maxWidth: 320, alignment: .leading)
                Toggle("완료·기한 경과 이력", isOn: $model.inboxFilter.history)
            }
            TextField("요청·작업 검색", text: $model.inboxFilter.query)
                .workflowNavigationTarget(.inboxSearch, targets: targets)
            Text("제공자 요청 \(requests.count)개 · 도착순 · 시각이 없는 이전 기록은 마지막에 표시합니다. 답변 전달과 실행 효과를 구분합니다.")
                .font(.caption).foregroundStyle(.secondary)
            ForEach(model.pendingProviderAnswers.values.filter { pending in
                model.inboxFilter.includes(pending.request, goal: model.workflowGoal(pending.request.dispatch.workflowID), awaitingReceipt: true)
            }.sorted {
                WorkflowInboxOrder.precedes($0.request, $1.request)
            }, id: \.request.id) { pending in
                VStack(alignment: .leading) {
                    Text("\(model.workflowGoal(pending.request.dispatch.workflowID)) · 원래 응답 접수 미확인")
                    WorkflowNavigationButton(title: "원래 응답 접수 확인", target: .receipt(pending.request.id),
                                             targets: targets, disabled: model.isBusy) {
                        Task { await model.checkAnswer(pending.request.id) }
                    }
                }
            }
            ForEach(model.workflows.filter { $0.state == .awaitingPlanApproval && (projectID == nil || $0.projectID == projectID) }, id: \.id) { record in
                Button { model.openWorkflowFromInbox(record.id, at: .plan(record.id)) } label: {
                    Label("계획 검토·승인 · \(record.goal)", systemImage: "doc.text.magnifyingglass")
                }.workflowNavigationTarget(.plan(record.id), targets: targets)
            }
            ForEach(model.workflows.filter { record in
                (projectID == nil || record.projectID == projectID) && model.readyForRecovery(record)
            }, id: \.id) { record in
                Button("단계 결과·검토·복구 확인 · \(record.goal)") {
                    model.openWorkflowFromInbox(record.id, at: .recovery(record.id)); Task { await model.inspect() }
                }.workflowNavigationTarget(.recovery(record.id), targets: targets).disabled(model.isInspecting)
            }
            if requests.isEmpty {
                Text(model.availability == .ready
                    ? "현재 조건에 맞는 제공자 요청이 없습니다."
                    : "조회 오류가 있어 확인할 일이 없는지 판단할 수 없습니다.")
                    .foregroundStyle(.secondary)
                if projectID != nil || !query.isEmpty || history {
                    Button("조회 조건 초기화") { model.inboxFilter = .init() }
                }
            }
            ForEach(requests) { request in
                Divider()
                WorkflowInboxRequestView(model: model, request: request, targets: targets) {
                    sourceOrigin = (request, model.navigationGeneration)
                    sourceRequest = request
                }.id(WorkflowInboxRequestVersion(request))
            }
        }.sheet(item: $sourceRequest, onDismiss: {
            guard let origin = sourceOrigin else { return }
            sourceOrigin = nil
            Task { await model.restoreRequestSource(origin.request, entry: origin.entry) }
        }) { request in WorkflowRequestSourceView(model: model, request: request) }
    }
}

private struct WorkflowInboxRequestView: View {
    @ObservedObject var model: WorkflowAppModel
    let request: WorkflowProviderRequest
    let targets: WorkflowNavigationTargets
    let openSource: () -> Void
    @State private var answers: [String: String] = [:]
    private var enabled: Bool {
        request.canAnswer && request.approval.expiresAt > Date() && model.pendingProviderAnswers[request.id] == nil && model.providerAnswerReceipts[request.id] == nil &&
        !model.isBusy && !model.hasPendingChoice && model.hasCurrentObservation(for: request.dispatch.workflowID)
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                Text(model.workflowGoal(request.dispatch.workflowID)).font(.headline)
                Spacer()
                WorkflowNavigationButton(title: "요청 원문 열기", target: .source(request.id), targets: targets, action: openSource)
                WorkflowNavigationButton(title: "작업 진행 보기", target: .request(request.id), targets: targets) {
                    model.openWorkflowFromInbox(request.dispatch.workflowID, at: .request(request.id), request: request)
                }
            }
            Text("프로젝트 \(request.dispatch.projectID.uuidString.prefix(8)) · \(WorkflowInboxText.state(request.projection.state))")
                .font(.caption).foregroundStyle(.secondary)
            Text(request.approval.detail).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            Text(WorkflowInboxText.arrival(request)).font(.caption).foregroundStyle(.secondary)
            Text("기한 \(request.approval.expiresAt.formatted()) · \(WorkflowInboxText.delivery(request.receipt ?? model.providerAnswerReceipts[request.id]))")
                .font(.callout)
            DisclosureGroup("원래 요청·실행 식별정보") {
                Text("요청 \(request.id)\n실행 \(request.approval.scope.runID)\n세대 \(request.approval.scope.runGeneration)\n세션 \(request.approval.scope.providerSessionID)\n메서드 \(request.approval.scope.method)")
                    .font(.caption.monospaced()).textSelection(.enabled)
            }
            if let status = model.providerAnswerStatus[request.id] { Text(status).font(.callout).textSelection(.enabled) }
            if model.pendingProviderAnswers[request.id] == nil && request.canAnswer && model.providerAnswerReceipts[request.id] == nil {
                ForEach(request.approval.questions) { question in
                    Text(question.text)
                    if !question.options.isEmpty {
                        HStack {
                            ForEach(question.options, id: \.self) { option in
                                Button(option) { answers[question.id] = option }
                            }
                        }.disabled(!enabled)
                    }
                    if question.secret {
                        SecureField("비밀 답변", text: answer(question.id)).disabled(!enabled)
                    } else {
                        TextField("답변 직접 입력", text: answer(question.id), axis: .vertical).lineLimit(2...8).disabled(!enabled)
                    }
                }
                HStack {
                    Button(request.approval.questions.isEmpty ? "이번 요청 허용" : "답변 보내기") { submit(allow: true) }
                        .disabled(!enabled || !request.approval.canAllow || request.approval.questions.contains {
                            (answers[$0.id] ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        })
                    Button("거절") { submit(allow: false) }.disabled(!enabled)
                }
            }
        }.onDisappear { answers.removeAll() }
            .onChange(of: request.canAnswer) { _, canAnswer in if !canAnswer { answers.removeAll() } }
    }
    private func answer(_ id: String) -> Binding<String> {
        Binding(get: { answers[id] ?? "" }, set: { answers[id] = $0 })
    }
    private func submit(allow: Bool) {
        let value = allow ? answers : [:]
        answers.removeAll()
        Task { await model.answer(request, allow: allow, answers: value) }
    }
}

enum WorkflowInboxText {
    static func arrival(_ request: WorkflowProviderRequest) -> String {
        request.receivedAt.map { "요청 도착 \($0.formatted())" } ?? "요청 도착 시각 미상 · 이전 기록"
    }
    static func state(_ state: WorkflowRequestState) -> String {
        switch state {
        case .pending: "답변 대기"; case .sending: "전달 중"; case .resolved: "효과 관측"; case .expired: "기한 경과·응답 불가"; case .unknown: "결과 미확인"
        }
    }
    static func delivery(_ receipt: RuntimeReceipt?) -> String {
        guard let receipt else { return "응답 접수 기록 없음" }
        switch receipt.delivery {
        case .notDispatched: return "접수됨 · 전달되지 않음"
        case .dispatching: return "접수됨 · 전달 중"
        case .written: return "전달됨 · 실행 효과 미확인"
        case .observed: return "전달 후 효과 관측 · 작업 완료 여부는 별도 확인"
        case .unknown: return "접수됨 · 전달 결과 미확인"
        }
    }
}

enum WorkflowInboxOrder {
    static func precedes(_ lhs: WorkflowProviderRequest, _ rhs: WorkflowProviderRequest) -> Bool {
        switch (lhs.receivedAt, rhs.receivedAt) {
        case let (a?, b?) where a != b: return a < b
        case (_?, nil): return true
        case (nil, _?): return false
        default: return lhs.id.uuidString < rhs.id.uuidString
        }
    }
}

private struct WorkflowRequestSourceView: View {
    @ObservedObject var model: WorkflowAppModel
    let request: WorkflowProviderRequest
    @Environment(\.dismiss) private var dismiss
    @State private var source: WorkflowProviderRequest?
    @State private var failed = false
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("요청 원문").font(.title2.bold())
                Spacer()
                Button("닫기") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            if let source {
                Text("저장된 JSON 매개변수 · 요청 해시 대조 완료").font(.callout)
                Text(WorkflowInboxText.arrival(source)).font(.caption)
                Text("요청 \(source.id)\n실행 \(source.approval.scope.runID)\n메서드 \(source.approval.scope.method)")
                    .font(.caption.monospaced()).textSelection(.enabled)
                ScrollView {
                    Text(source.approval.detail).font(.system(.body, design: .monospaced))
                        .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else if failed {
                Text("원래 요청을 확인할 수 없습니다. 원본 저장 기록과 실행 상태를 다시 확인하세요.")
            } else { ProgressView("원래 요청 확인 중") }
        }.padding(20).frame(minWidth: 600, idealWidth: 760, minHeight: 420, idealHeight: 600)
            .task(id: request.id) {
                do { source = try await model.requestSource(request) }
                catch is CancellationError { }
                catch { failed = true }
            }
    }
}
