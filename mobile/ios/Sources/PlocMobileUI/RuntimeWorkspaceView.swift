import SwiftUI
import PlocMobileClient
import PlocRuntimeWire

/// A host app can embed this view without importing the desktop/XPC package.
@MainActor
public struct RuntimeWorkspaceView: View {
    @State private var model: RuntimeClientModel
    @State private var goal = ""
    @Environment(\.scenePhase) private var scenePhase
    public init(model: RuntimeClientModel) { _model = State(initialValue: model) }

    public var body: some View {
        NavigationStack {
            List {
                Section {
                    Label("합성 연결 · 실제 기기 연결 미구현", systemImage: "testtube.2")
                        .font(.subheadline.weight(.semibold))
                    Text("페어링·기기 권한·암호화 중계가 없습니다. 아래 동작은 메모리의 합성 표본만 바꿉니다.")
                        .font(.caption).foregroundStyle(.secondary)
                    HStack {
                        Text(connectionLabel)
                        Spacer()
                        if model.connection == .connected {
                            Button("연결 끊기") { Task { await model.disconnect() } }
                        } else {
                            Button("합성 재접속") { Task { await model.connect() } }
                                .disabled(model.connection != .disconnected || model.isSending)
                        }
                    }
                    .buttonStyle(.borderless)
                    Text(model.statusMessage).font(.caption).foregroundStyle(.secondary)
                    if let error = model.errorMessage { Text(error).font(.caption).foregroundStyle(.red) }
                }

                Section("작업") {
                    if let runs = model.snapshot?.runs, !runs.isEmpty {
                        ForEach(runs) { run in
                            Button { model.selectRun(run.id) } label: {
                                HStack(alignment: .top) {
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(run.goal).foregroundStyle(.primary)
                                        Text(runLabel(run.state)).font(.caption).foregroundStyle(.secondary)
                                        if run.outputTruncated { Text("출력 일부 생략됨").font(.caption).foregroundStyle(.secondary) }
                                    }
                                    Spacer()
                                    if model.selectedRunID == run.id { Image(systemName: "checkmark").accessibilityLabel("선택됨") }
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .disabled(model.connection != .connected)
                        }
                    } else {
                        Text("표시할 작업이 없습니다.").foregroundStyle(.secondary)
                    }
                    if let selected = model.selectedRunID,
                       model.snapshot?.runs.first(where: { $0.id == selected })?.state.isActive == true {
                        Button("선택한 합성 실행 중단", role: .destructive) {
                            Task { await model.interruptSelectedRun(); await model.refresh() }
                        }
                        .disabled(model.connection != .connected || model.isSending)
                    }
                    TextField("새 합성 작업의 목표", text: $goal, axis: .vertical)
                        .lineLimit(2...4)
                        .disabled(model.connection != .connected || model.isSending)
                    Button("합성 작업 시작") {
                        Task {
                            await model.startTask(goal: goal)
                            if model.lastReceipt != nil { goal = "" }
                            await model.refresh()
                        }
                    }
                    .disabled(model.connection != .connected || model.isSending ||
                              goal.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                              model.snapshot?.runs.contains(where: { $0.state.isActive }) == true)
                    if model.snapshot?.runs.contains(where: { $0.state.isActive }) == true {
                        Text("같은 작업 공간의 합성 실행을 중단한 뒤 새 작업을 시작할 수 있습니다.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }

                Section("승인·질문") {
                    if model.approvals.isEmpty { Text("현재 승인 요청이 없습니다.").foregroundStyle(.secondary) }
                    ForEach(model.approvals) { approval in
                        TimelineView(.periodic(from: .now, by: 1)) { _ in
                            approvalRow(approval)
                        }
                    }
                }

                Section("출력 · 읽기 전용") {
                    if let run = model.snapshot?.runs.first(where: { $0.id == model.selectedRunID }) ?? model.snapshot?.runs.first {
                        Text(run.goal).font(.caption).foregroundStyle(.secondary)
                        Text(model.output[run.id] ?? "이 snapshot 이후에 수신한 출력이 없습니다.")
                            .font(.system(.caption, design: .monospaced))
                            .textSelection(.enabled)
                    } else { Text("연결 후 출력을 확인하세요.").foregroundStyle(.secondary) }
                    Text("최근 64 KiB만 표시합니다. 터미널 키 입력과 비밀 입력은 제공하지 않습니다.")
                        .font(.caption).foregroundStyle(.secondary)
                }

                if let commandID = model.lastCommandID {
                    Section("접수 기록") {
                        Text(commandID.uuidString).font(.system(.caption2, design: .monospaced)).textSelection(.enabled)
                        Text(receiptLabel).font(.caption)
                        Button("동일 명령의 접수 기록 조회") { Task { await model.queryLastReceipt() } }
                            .disabled(model.connection != .connected || model.isSending)
                        Text("조회는 명령을 다시 실행하지 않습니다. UNKNOWN은 자동 재전송하지 않습니다.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle("Ploc 합성 작업")
            .toolbar {
                Button("상태 새로 고침", systemImage: "arrow.clockwise") { Task { await model.refresh() } }
                    .disabled(model.connection != .connected || model.isSending)
            }
            .refreshable { await model.refresh() }
        }
        .task { if model.connection == .disconnected { await model.connect() } }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { Task { await model.disconnect() } }
        }
    }

    @ViewBuilder
    private func approvalRow(_ approval: RuntimeApproval) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(approval.detail).font(.body)
            Text("유효 기한: \(approval.expiresAt.formatted(date: .abbreviated, time: .shortened))")
                .font(.caption).foregroundStyle(.secondary)
            if let reason = model.approvalBlockReason(approval) { Text(reason).font(.caption).foregroundStyle(.secondary) }
            if model.approvalDraft?.approvalID == approval.id {
                ForEach(approval.questions) { question in
                    if question.secret {
                        Text("\(question.text) · 비밀 입력은 Mac에서 확인하세요.").font(.caption)
                    } else if question.options.isEmpty {
                        TextField(question.text, text: answerBinding(question.id))
                    } else {
                        Picker(question.text, selection: answerBinding(question.id)) {
                            Text("답을 선택하세요").tag("")
                            ForEach(question.options, id: \.self) { Text($0).tag($0) }
                        }
                    }
                }
                HStack {
                    Button("합성 허용 결정") { Task { await model.submitApproval(allow: true); await model.refresh() } }
                        .disabled(model.approvalBlockReason(approval) != nil)
                    Button("합성 거절 결정", role: .destructive) {
                        Task { await model.submitApproval(allow: false); await model.refresh() }
                    }
                    .disabled(model.approvalBlockReason(approval, allow: false) != nil)
                }
                .buttonStyle(.borderless)
                Text("결정은 이 합성 클라이언트에서만 관찰하며, 실제 CLI에는 전달하지 않습니다.")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                Button("현재 승인 확인") { model.beginApproval(approval.id) }
                    .disabled(model.approvalBlockReason(approval, allow: false) != nil)
            }
        }
        .padding(.vertical, 4)
    }

    private func answerBinding(_ questionID: String) -> Binding<String> {
        Binding(get: { model.approvalDraft?.answers[questionID] ?? "" },
                set: { model.setAnswer(questionID: questionID, value: $0) })
    }

    private var connectionLabel: String {
        switch model.connection {
        case .disconnected: "연결 끊김"
        case .connecting: "합성 연결 확인 중"
        case .reconciling: "snapshot으로 상태 확인 중"
        case .connected: "합성 표본 연결됨"
        }
    }

    private var receiptLabel: String {
        guard let receipt = model.lastReceipt else { return "결과 미확인 · 접수 기록을 조회하세요." }
        switch receipt.delivery {
        case .notDispatched: return "합성 결정 기록 · 실제 제공자 미전달"
        case .dispatching, .unknown: return "전달 미확인 UNKNOWN · 자동 재전송 없음"
        case .written: return "transport 쓰기 관찰 · 도구 성공 미확인"
        case .observed: return "제공자 이벤트 관찰 · 목표 완료 미확인"
        }
    }

    private func runLabel(_ state: RuntimeRunSnapshot.State) -> String {
        switch state {
        case .preparing: "준비 중"
        case .running: "실행 중 · 합성"
        case .stopping: "중단 확인 중"
        case .exited: "프로세스 종료 · 결과 확인 필요"
        case .failed: "실행 실패"
        case .interrupted: "중단됨"
        case .unknown: "실행 상태 미확인 UNKNOWN"
        }
    }
}

/// Ready-to-embed synthetic screen; fixture failures remain visible in the UI.
@MainActor
public struct PlocSyntheticWorkspace: View {
    @State private var model: RuntimeClientModel?
    @State private var loadFailed = false
    public init() {}
    public var body: some View {
        Group {
            if let model { RuntimeWorkspaceView(model: model) }
            else if loadFailed {
                ContentUnavailableView("합성 fixture를 읽을 수 없습니다.", systemImage: "exclamationmark.triangle",
                                       description: Text("공유 fixture 연결과 패키지 빌드 결과를 확인하세요."))
            } else { ProgressView("합성 표본 불러오는 중") }
        }
        .task {
            guard model == nil, !loadFailed else { return }
            do { model = RuntimeClientModel(transport: SyntheticRuntimeTransport(fixture: try .bundled())) }
            catch { loadFailed = true }
        }
    }
}
