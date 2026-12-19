import PlocCore
import PlocRuntime
import SwiftUI

struct WorkflowRestartDraftView: View {
    @ObservedObject var model: WorkflowAppModel
    @State private var goal = ""
    @State private var confirmed = false
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("새 계획으로 이어가기").font(.headline)
            Text("원래 작업의 기한·실패·시도 횟수는 보존됩니다. 새 목표와 계획을 별도로 검토하고 승인합니다.")
                .font(.callout).foregroundStyle(.secondary)
            if let id = model.existingRestartDraftID {
                Button("이 작업의 새 구현 초안 열기") { model.select(id); Task { await model.inspect() } }
            } else {
                Button("원래 근거와 현재 범위 확인") { confirmed = false; Task { await model.inspectRestartDraft() } }
                if let shown = model.restartDraft {
                    LabeledContent("원래 기한", value: shown.source.execution?.deadline.formatted() ?? "미확인")
                    if let deadline = WorkflowRestartOrigin.reviewDeadline(shown.source) {
                        LabeledContent("원래 검토 기한", value: deadline.formatted())
                    }
                    Text("시도 \(shown.source.attempts.count)회 · 예약 \(shown.source.execution?.reservations.count ?? 0)회").font(.caption)
                    LabeledContent("새 계획 기준 commit", value: shown.scope.baseOID).textSelection(.enabled)
                    Text("허용 경로: \(shown.scope.allowedPaths.joined(separator: ", "))").font(.caption)
                    DisclosureGroup("원래 근거") {
                        Text("작업: \(shown.source.id.uuidString)")
                        Text("근거 digest: \(shown.evidenceDigest)")
                        Text("결과 기록 \(shown.source.execution?.results.count ?? 0)건 · 원래 계획·실행 기록은 아래에서 확인합니다.")
                    }.font(.caption).textSelection(.enabled)
                    TextField("새 작업에서 달성할 목표", text: $goal, axis: .vertical).lineLimit(2...6)
                    Toggle("원래 실행을 보존하고 별도 계획을 만들겠습니다", isOn: $confirmed).toggleStyle(.checkbox)
                    Button("출처를 보존한 새 구현 초안 만들기") { Task { await model.createRestartDraft(goal: goal, confirmed: confirmed) } }
                        .disabled(!confirmed || goal.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || goal.utf8.count > 8192)
                    Text("초안 저장 후 새 작업에서 ‘계획 작성·검토’를 선택하세요.").font(.caption).foregroundStyle(.secondary)
                }
            }
            if let error = model.restartDraftError { Text(error).font(.callout).foregroundStyle(.red).textSelection(.enabled) }
        }
        .disabled(model.isBusy || model.isInspecting || model.isLoadingChanges || model.hasPendingChoice)
        .onChange(of: model.selectedID) { confirmed = false; goal = "" }
    }
}
