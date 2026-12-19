import PlocCore
import PlocRuntime
import SwiftUI

struct WorkflowProjectView: View {
    @ObservedObject var model: WorkflowAppModel
    @State private var projectID: UUID?
    @State private var goal = ""
    @State private var selectedInputConfirmed = false
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("새 작업").font(.title2.bold())
            if model.planningProjects.isEmpty {
                Text("현재는 등록한 임시 프로젝트에서 합성 Workflow를 실행할 수 있습니다. 합성 실행 설정으로 앱을 열면 프로젝트와 새 작업 입력이 표시됩니다.")
                    .foregroundStyle(.secondary)
            } else {
                Picker(selection: $projectID) {
                    Text("프로젝트 선택").tag(UUID?.none)
                    ForEach(model.planningProjects) { project in
                        Text("\(URL(fileURLWithPath: project.project.repositoryIdentity).lastPathComponent) · \(project.id.uuidString.prefix(8))").tag(Optional(project.id))
                    }
                } label: {
                    Label("프로젝트", systemImage: "folder").labelStyle(WorkspaceRowLabelStyle())
                }
                .pickerStyle(.menu).buttonStyle(.borderless).fixedSize(horizontal: false, vertical: true)
                if let project = model.planningProjects.first(where: { $0.id == projectID }) {
                    Text(project.project.repositoryIdentity).font(.caption).textSelection(.enabled)
                    Text("허용 경로: " + project.allowedPaths.joined(separator: ", ")).font(.callout)
                    Text("검증 명령").font(.headline)
                    ForEach(project.commands, id: \.id) { command in
                        Text("\(command.id) · \(command.executable.lastPathComponent) \(command.arguments.joined(separator: " ")) · \(Int(command.timeout))초")
                            .font(.caption).textSelection(.enabled)
                    }
                }
                Text("이 작업에서 달성할 결과").font(.headline)
                TextEditor(text: $goal).font(.body).frame(minHeight: 110, maxHeight: 180)
                    .border(.secondary.opacity(0.3)).accessibilityLabel("새 작업 목표")
                Button("미실행 B 초안만 저장") {
                    guard let projectID else { return }
                    Task { await model.createTask(projectID: projectID, goal: goal) }
                }.disabled(projectID == nil || goal.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || goal.utf8.count > 65_536 || model.isBusy || model.hasPendingChoice)
                Text("초안만 저장하면 provider를 호출하지 않습니다. 측정 등록에서 직접 B에 배정하고, block 시작 후 계획 작성을 선택하세요.")
                    .font(.caption).foregroundStyle(.secondary)
                Text("Codex 형식의 계획 작성 → Claude 형식의 검토 → 범위 내 최대 2회 보완. 모두 로컬 합성 provider이며 실제 모델 호출·과금은 없습니다.")
                    .font(.callout).foregroundStyle(.secondary)
                Toggle("입력한 목표·선택 지침·계획·검증 목록을 읽기 전용 합성 provider에 전달합니다.", isOn: $selectedInputConfirmed)
                    .toggleStyle(.checkbox)
                Button("계획 작성·검토") {
                    guard let projectID else { return }
                    Task { await model.createTask(projectID: projectID, goal: goal, planImmediately: true) }
                }
                .buttonStyle(.borderedProminent)
                .disabled(projectID == nil || goal.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || goal.utf8.count > 65_536 || !selectedInputConfirmed || model.isBusy || model.hasPendingChoice)
                Text("계획을 확인한 뒤 명시적으로 승인해야 구현 단계가 시작됩니다. 사용량 누락은 0으로 계산하지 않습니다.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if model.isBusy { HStack { ProgressView().controlSize(.small); Text("계획 작업 중 · 창을 닫아도 실행 승인이 되지 않습니다.") } }
        }
    }
}
