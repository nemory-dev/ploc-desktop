import PlocCore
import PlocRuntime
import SwiftUI

struct WorkflowStudyReferenceView: View {
    @StateObject private var model: WorkflowStudyReferenceModel
    @State private var selectionError: String?
    let record: WorkflowRecord
    @Binding var draft: WorkflowStudyAssignmentDraft
    init(engine: any WorkflowStudyReferenceEngine, record: WorkflowRecord, draft: Binding<WorkflowStudyAssignmentDraft>) {
        _model = StateObject(wrappedValue: .init(engine: engine)); self.record = record; _draft = draft
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button("원래 프로젝트·검증 기준 조회") { Task { await model.load(record) } }.disabled(model.reading)
            if model.reading { ProgressView("선택 작업과 원래 등록 대조 중") }
            if let error = model.error { Text(error).foregroundStyle(.red).textSelection(.enabled) }
            if let selectionError { Text(selectionError).foregroundStyle(.red) }
            if let value = model.reference, value.workflowID == draft.workflowID {
                Text("프로젝트 \(value.project.repositoryIdentity)\n작업 \(value.workflowID) · revision \(value.revision)")
                    .font(.caption).textSelection(.enabled)
                Text(value.baseWasFrozen ? "원래 초안의 고정 base · 현재 원본과 일치" : "수동 초안은 base 미고정 · 아래는 등록 프로젝트의 현재 clean base이며 사전 등록 시 고정됩니다.")
                    .font(.caption)
                Text(value.scope.baseOID).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                Button("조회한 base·지침 사용") {
                    do {
                        let digest = try WorkflowDigest.hash(WorkflowDigest.encode(value.scope.instructions))
                        draft.baseOID = value.scope.baseOID
                        draft.instructionVersion = String(value.scope.instructionVersion)
                        draft.instructionsDigest = digest; selectionError = nil
                    } catch { selectionError = "지침 해시 확인 실패 · 입력을 바꾸지 않았습니다. \(error)" }
                }
                Text("검증은 아래 항목에서 직접 채택하세요. 명령 SHA-256은 실행 파일만의 해시가 아닌 등록 명령 전체의 canonical 해시입니다. 조회만으로 평가·검증이 고정되지 않습니다.")
                    .font(.caption).foregroundStyle(.secondary)
                ForEach(value.checks, id: \.validationID) { check in
                    if let command = value.commands.first(where: { $0.id == check.validationID }) {
                        Text("\(command.id) · \(command.executable.path) \(command.arguments.joined(separator: " ")) · \(Int(command.timeout))초")
                            .font(.caption).textSelection(.enabled)
                    }
                    Text(check.commandDigest).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                    Button("\(check.validationID) 검증 채택") {
                        if let index = draft.checks.firstIndex(where: { $0.validationID == check.validationID }) ?? draft.checks.firstIndex(where: { $0.validationID.isEmpty && $0.commandDigest.isEmpty }) {
                            draft.checks[index].validationID = check.validationID
                            draft.checks[index].commandDigest = check.commandDigest
                        } else if draft.checks.count < 64 {
                            var next = WorkflowStudyCheckDraft(); next.validationID = check.validationID; next.commandDigest = check.commandDigest
                            draft.checks.append(next)
                        }
                    }.disabled(draft.checks.count >= 64 && !draft.checks.contains { $0.validationID == check.validationID || ($0.validationID.isEmpty && $0.commandDigest.isEmpty) })
                }
            }
        }.onDisappear { model.clear() }
    }
}
