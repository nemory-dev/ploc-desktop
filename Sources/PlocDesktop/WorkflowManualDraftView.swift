import PlocCore
import PlocRuntime
import SwiftUI

struct WorkflowManualDraftView: View {
    @StateObject private var model: WorkflowManualDraftModel
    @State private var form = WorkflowManualDraftForm()
    @State private var projectID: UUID?
    @State private var inputError: String?
    let close: () -> Void
    init(engine: any WorkflowManualDraftEngine, close: @escaping () -> Void) {
        _model = StateObject(wrappedValue: .init(engine: engine)); self.close = close
    }
    private var project: WorkflowPlanningProject? { model.projects.first { $0.id == projectID } }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("수동 A 작업 초안").font(.title2.bold())
                Spacer()
                Button("다시 조회") { Task { await model.load() } }.disabled(model.busy)
                Button(model.pending == nil ? "닫기" : "확인 필요 상태로 닫기", action: close).disabled(model.busy)
            }
            Text("사전 등록 전에 사람이 계획과 단계를 정합니다. 저장하면 미실행 초안이 생깁니다. 등록 화면에서 수동 A에 배정한 뒤 block을 시작하세요.").font(.callout)
            Text("이 창에서는 초안만 저장하며 provider를 호출하지 않습니다. 측정 등록·기록에서 A에 배정하고 block을 시작한 뒤, 해당 작업의 ‘수동 A 실행 조작…’을 여세요.")
                .font(.caption).foregroundStyle(.secondary)
            if model.busy { ProgressView("초안 저장·조회 확인 중") }
            if let error = model.error { Text(error).foregroundStyle(.red).textSelection(.enabled) }
            if let status = model.status { Text(status) }
            if let pending = model.pending {
                Text("확인할 작업 ID: \(pending.workflowID) · 계획 ID: \(pending.plan.id)").font(.caption).textSelection(.enabled)
                Text("재조회는 재전송하지 않습니다. 창을 다시 열었다면 기존 초안 목록에서 ID·단계를 먼저 확인하세요.").font(.caption)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if let saved = model.saved {
                        savedRecord(saved)
                    } else {
                        editor.disabled(!model.canSave)
                        if let inputError { Text(inputError).foregroundStyle(.red) }
                        Button("사람 지정 계획을 미실행 초안으로 저장") { save() }
                            .disabled(!model.canSave || project == nil)
                    }
                    Divider()
                    DisclosureGroup("기존 사람 지정 계획 확인 · \(model.records.count)개") {
                        ForEach(model.records, id: \.id) { savedRecord($0) }
                    }
                }.frame(maxWidth: .infinity, alignment: .leading).padding(.trailing, 8)
            }
        }.padding(20).frame(minWidth: 820, idealWidth: 900, minHeight: 620, idealHeight: 760)
            .interactiveDismissDisabled(model.busy || model.pending != nil)
            .task { await model.load() }
    }
    private var editor: some View {
        VStack(alignment: .leading, spacing: 12) {
            if model.loaded && model.projects.isEmpty { Text("등록된 합성 프로젝트가 없습니다. 현재 저장소에서는 초안을 만들 수 없습니다.") }
            Picker("합성 프로젝트", selection: $projectID) {
                Text("프로젝트 선택").tag(UUID?.none)
                ForEach(model.projects) { project in
                    Text(project.project.repositoryIdentity).tag(Optional(project.id))
                }
            }.onChange(of: projectID) { _, _ in
                form = .init(); inputError = nil
            }
            if let project {
                TextField("작업 목표", text: $form.goal, axis: .vertical).lineLimit(2...5)
                TextField("작업 UUID", text: $form.workflowID)
                TextField("계획 UUID", text: $form.planID)
                Text("새 ID는 미리 채우며 직접 바꿀 수 있습니다. 저장된 초안은 여기서 덮어쓰지 않습니다.").font(.caption)
                ForEach($form.steps) { $step in
                    Divider()
                    HStack {
                        Text("단계 \((form.steps.firstIndex { $0.id == step.id } ?? 0) + 1)").font(.headline)
                        Spacer()
                        Button("단계 삭제") { form.steps.removeAll { $0.id == step.id } }
                            .disabled(form.steps.contains { $0.dependencies.contains(step.id) })
                    }
                    TextField("단계 UUID", text: $step.stepID)
                    Picker("역할", selection: $step.role) {
                        Text("역할 선택").tag(WorkflowRole?.none)
                        Text("계획 · Codex").tag(Optional(WorkflowRole.planning))
                        Text("구현 · Codex").tag(Optional(WorkflowRole.implementation))
                        Text("검토 · Claude").tag(Optional(WorkflowRole.review))
                        Text("회고 · Codex").tag(Optional(WorkflowRole.retrospective))
                    }
                    Text("선행 단계 · 필요 없으면 선택하지 않음").font(.caption)
                    ForEach(Array(form.steps.enumerated()).filter { $0.element.id != step.id }, id: \.element.id) { index, other in
                        Toggle("\(index + 1)단계 · \(other.stepID)", isOn: selection(other.id, in: $step.dependencies)).toggleStyle(.checkbox)
                    }
                    Text("허용 범위: \(project.allowedPaths.joined(separator: ", "))").font(.caption).textSelection(.enabled)
                    TextField("이 단계의 경로 · 한 줄에 하나", text: $step.paths, axis: .vertical).lineLimit(2...5)
                    Text("사용할 검증 항목").font(.caption)
                    ForEach(project.commands, id: \.id) { command in
                        Toggle(command.id, isOn: selection(command.id, in: $step.validationIDs)).toggleStyle(.checkbox)
                    }
                }
                Button("단계 추가") { form.steps.append(.init()) }.disabled(form.steps.count >= 256)
                Text("순환 의존 관계는 저장할 수 없습니다. 선행 단계 삭제 전 해당 의존 선택을 먼저 해제하세요.").font(.caption)
            }
        }.textFieldStyle(.roundedBorder)
    }
    private func savedRecord(_ record: WorkflowRecord) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(record.goal).font(.headline)
            Text("작업 \(record.id) · 상태 \(record.state.rawValue)").font(.caption)
            ForEach(record.plans, id: \.id) { plan in
                Text("계획 \(plan.id) · v\(plan.version)").font(.caption)
                ForEach(Array(plan.steps.enumerated()), id: \.element.id) { index, step in
                    Text("\(index + 1). \(step.role.rawValue) · \(step.id)\n경로 \(step.allowedPaths.joined(separator: ", ")) · 검증 \(step.validationIDs.joined(separator: ", "))\n선행 ID \(step.dependencies.map(\.uuidString).joined(separator: ", "))").font(.caption)
                }
            }
        }.textSelection(.enabled).padding(.vertical, 6)
    }
    private func selection<T: Hashable>(_ value: T, in values: Binding<Set<T>>) -> Binding<Bool> {
        .init(get: { values.wrappedValue.contains(value) }, set: {
            if $0 { values.wrappedValue.insert(value) } else { values.wrappedValue.remove(value) }
        })
    }
    private func save() {
        guard let project else { return }
        do {
            let request = try form.request(projectID: project.id, allowedPaths: project.allowedPaths, validationIDs: project.commands.map(\.id))
            inputError = nil; Task { await model.save(request) }
        } catch {
            inputError = "목표·UUID·역할·경로·검증 항목을 확인하세요. 단계 ID 중복과 순환·없는 선행 단계는 허용하지 않습니다. \(error)"
        }
    }
}
