import AppKit
import PlocCore
import PlocRuntime
import SwiftUI

struct WorkflowManualExecutionView: View {
    @StateObject private var model: WorkflowManualExecutionModel
    @State private var planID: UUID?
    @State private var stepID: UUID?
    @State private var inputIDs = Set<UUID>()
    @State private var callID = UUID().uuidString
    @State private var inputText = ""
    @State private var checkedInput: WorkflowManualExecutionInput?
    @State private var inputError: String?
    let close: () -> Void
    let openWorkflow: (UUID) -> Void

    init(engine: any WorkflowManualExecutionEngine, studyID: UUID, trialID: UUID,
         close: @escaping () -> Void, openWorkflow: @escaping (UUID) -> Void) {
        _model = StateObject(wrappedValue: .init(engine: engine, studyID: studyID, trialID: trialID))
        self.close = close; self.openWorkflow = openWorkflow
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("수동 A 실행").font(.title2.bold())
                Spacer()
                Button("원래 기록 다시 조회") { Task { await model.load() } }.disabled(model.busy)
                Button(model.pending ? "확인 필요 상태로 닫기" : "닫기", action: close).disabled(model.busy)
            }
            Text("합성 실행 전용입니다. 계획·단계·의존 입력·호출 순서는 사람이 정합니다. 예약만으로 실행하지 않으며 다음 단계를 자동으로 시작하지 않습니다.")
                .font(.callout).foregroundStyle(.secondary)
            if model.busy { ProgressView("원래 기록 확인 중") }
            if let error = model.error { Label(error, systemImage: "exclamationmark.triangle").textSelection(.enabled) }
            if let status = model.status { Text(status).font(.callout).textSelection(.enabled) }
            if let id = model.pendingID { Text("확인할 원래 계획·호출 ID: \(id)").font(.caption).textSelection(.enabled) }
            ScrollView {
                if let record = model.workflow {
                    VStack(alignment: .leading, spacing: 14) {
                        Text(record.goal).font(.headline)
                        Text("작업 \(record.id) · revision \(record.revision)").font(.caption).textSelection(.enabled)
                        if let deadline = model.deadline { Text("Block 기한 \(deadline.formatted())").font(.caption) }
                        else { Text("측정 등록 화면에서 이 작업의 block 시간을 먼저 시작하세요.") }
                        if record.execution == nil { beginControls(record) }
                        else {
                            if let plan = record.plans.first(where: { $0.id == record.execution?.planID }) {
                                WorkflowManualResourcesView(model: model, plan: plan)
                                Divider()
                            }
                            reservationControls(record)
                        }
                        Divider()
                        submissionControls
                        Divider()
                        Button("작업 상세에서 질문·승인·복구·보완·회고 확인") { openWorkflow(record.id) }.disabled(model.busy)
                        Text("질문·승인은 ‘확인할 일’, 종료 확인·보완은 작업 상세의 원래 검토·복구, 완료 회고는 기존 회고 화면에서 직접 실행합니다. 반영 전에 비교 측정의 고정 평가·검증을 저장하세요. 완료 회고는 원래 600초 전체가 block 기한 안에 들어와야 합니다.")
                            .font(.caption).foregroundStyle(.secondary)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }.padding(20).frame(minWidth: 850, idealWidth: 930, minHeight: 650, idealHeight: 780)
            .task { await model.load() }
            .interactiveDismissDisabled(model.busy || model.pending)
            .onChange(of: inputText) { _, _ in checkedInput = nil; inputError = nil }
            .onChange(of: model.selected?.attempt.id) { _, _ in inputText = ""; checkedInput = nil; inputError = nil }
    }
    private func beginControls(_ record: WorkflowRecord) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker("시작할 사람 지정 계획", selection: $planID) {
                Text("계획 선택").tag(UUID?.none)
                ForEach(record.plans, id: \.id) { Text("계획 \($0.version) · \($0.id)").tag(Optional($0.id)) }
            }
            if let plan = record.plans.first(where: { $0.id == planID }) {
                ForEach(plan.steps, id: \.id) { step in
                    Text("\(WorkflowText.role(step.role)) · \(step.id) · 의존 \(step.dependencies.count)개").font(.caption).textSelection(.enabled)
                }
            }
            Button("선택한 계획으로 수동 실행 시작") { if let planID { Task { await model.begin(planID: planID) } } }
                .disabled(!model.canWrite || planID == nil)
        }.disabled(!model.canWrite)
    }
    private func reservationControls(_ record: WorkflowRecord) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("다음 호출 직접 예약").font(.headline)
            Picker("실행할 단계", selection: $stepID) {
                Text("단계 선택").tag(UUID?.none)
                ForEach(record.plans.first(where: { $0.id == record.execution?.planID })?.steps ?? [], id: \.id) { step in
                    Text("\(WorkflowText.role(step.role)) · \(step.id)").tag(Optional(step.id))
                }
            }
            TextField("호출 ID (UUID)", text: $callID).textFieldStyle(.roundedBorder)
            Button("새 호출 ID 만들기") { callID = UUID().uuidString }
            Text("전달할 산출물을 직접 선택하세요. 의존 누락·잘못된 보완 입력·현재성이 맞지 않으면 기존 검증에서 예약을 거절합니다.").font(.caption)
            ForEach(record.execution?.results.compactMap(\.artifact) ?? [], id: \.id) { artifact in
                Toggle("\(artifact.id) · \(artifact.digest.prefix(12))", isOn: Binding(
                    get: { inputIDs.contains(artifact.id) },
                    set: { if $0 { inputIDs.insert(artifact.id) } else { inputIDs.remove(artifact.id) } }))
                    .font(.caption).textSelection(.enabled)
            }
            Button("선택한 단계·의존 입력으로 호출 예약") {
                if let stepID, let id = UUID(uuidString: callID) {
                    let inputs = inputIDs.sorted { $0.uuidString < $1.uuidString }
                    Task { await model.reserve(stepID: stepID, inputArtifactIDs: inputs, callID: id) }
                }
            }.disabled(stepID == nil || UUID(uuidString: callID) == nil || model.commands.contains { $0.id == UUID(uuidString: callID) })
        }.disabled(!model.canWrite || record.execution?.control != .running)
    }
    private var submissionControls: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("예약한 호출에 실행 입력 제출").font(.headline)
            Picker("호출 기록", selection: Binding(get: { model.selected?.attempt.id }, set: { id in
                model.select(id); Task { await model.load() }
            })) {
                Text("호출 선택").tag(UUID?.none)
                ForEach(model.dispatches, id: \.attempt.id) { dispatch in
                    let started = model.commands.first { $0.id == dispatch.attempt.commandID }?.submissionStarted == true
                    Text("\(WorkflowText.role(dispatch.attempt.role)) · \(dispatch.attempt.id) · \(started ? "제출 시작 기록 있음" : "제출 시작 기록 없음")")
                        .tag(Optional(dispatch.attempt.id))
                }
            }.disabled(!model.loaded || model.busy || model.pending)
            if let dispatch = model.selected {
                Text("호출 기한 \(dispatch.reservation.deadline.formatted()) · 의존 산출물 \(dispatch.reservation.inputArtifactIDs.count)개").font(.caption)
                DisclosureGroup("현재 예약의 전체 내용") {
                    Text((try? String(decoding: WorkflowDigest.encode(dispatch), as: UTF8.self)) ?? "예약 읽기 실패")
                        .font(.caption.monospaced()).textSelection(.enabled)
                }
                WorkflowManualInputView(model: model).id(dispatch.attempt.id)
            }
            DisclosureGroup("별도로 준비한 실행 입력 파일 사용") {
                Text("사람이 준비한 실행 입력 파일을 선택하거나 붙여넣으세요. prompt·의존 근거·합성 실행 등록을 그대로 대조합니다. 계측 기록 파일과 다릅니다.").font(.callout)
                Button("실행 입력 파일 선택…", action: chooseInput).disabled(!model.canWrite || model.selected == nil)
                TextEditor(text: $inputText).font(.system(.caption, design: .monospaced)).frame(minHeight: 130)
                    .border(.secondary.opacity(0.3)).disabled(!model.canWrite || model.selected == nil)
                Text("WorkflowManualExecutionInput의 canonical JSON, 최대 512KiB. ContextPacket과 원래 준비 근거를 포함해야 합니다. 이미 작성한 호출은 저장된 입력과 정확히 같아야 합니다.").font(.caption).foregroundStyle(.secondary)
                Button("선택한 호출과 입력 대조") {
                    do {
                        let input = try WorkflowManualExecutionInput.decode(Data(inputText.utf8))
                        guard input.dispatch == model.selected else { throw WorkflowError.invalidReference }
                        checkedInput = input; inputError = nil
                    } catch { checkedInput = nil; inputError = "실행 입력 확인 실패: \(error)" }
                }.disabled(!model.canWrite || inputText.isEmpty || model.selected == nil)
                if let inputError { Text(inputError).foregroundStyle(.red).textSelection(.enabled) }
                if let input = checkedInput {
                    DisclosureGroup("전달할 prompt 원문 확인") {
                        Text((try? input.context.validatedPrompt()) ?? "입력 읽기 실패").font(.caption.monospaced()).textSelection(.enabled)
                    }
                    Button("확인한 입력으로 이 호출 한 번 제출") { Task { await model.submit(input) } }.disabled(!model.canSubmit(input))
                }
            }
            Text("재개방한 예약은 다시 제출할 수 없습니다. 응답 유실·취소 후에는 원래 요청·종료·복구 기록을 확인하세요. 종료가 확인된 산출물의 명시 검증은 제출과 별개입니다.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
    private func chooseInput() {
        let panel = NSOpenPanel(); panel.title = "사람이 준비한 합성 실행 입력 선택"
        panel.canChooseDirectories = false; panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let info = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
            guard info.isRegularFile == true, let size = info.fileSize, size > 0, size <= 524_288 else { throw WorkflowError.invalidValue }
            let handle = try FileHandle(forReadingFrom: url); defer { try? handle.close() }
            let bytes = try handle.read(upToCount: 524_289) ?? Data()
            _ = try WorkflowManualExecutionInput.decode(bytes)
            guard let text = String(data: bytes, encoding: .utf8) else { throw WorkflowError.invalidValue }
            inputText = text; checkedInput = nil; inputError = nil
        } catch { inputText = ""; checkedInput = nil; inputError = "실행 입력 파일 읽기 실패: \(error)" }
    }
}
