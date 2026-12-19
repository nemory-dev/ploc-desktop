import PlocCore
import SwiftUI

struct WorkflowArchiveView: View {
    @ObservedObject var model: WorkflowArchiveModel
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("세션 보관").font(.headline)
                Spacer()
                if model.busy { ProgressView().controlSize(.small) }
                Button("보관 기록 조회") { Task { await model.load() } }.disabled(model.busy)
            }
            if let saved = model.saved {
                Label("\(saved.archivedAt.formatted()) 보관됨", systemImage: "archivebox")
                Text("활성 목록에서 보관 목록으로 옮겼습니다. 원래 결과·회고·사용량·원문·worktree는 유지됩니다.").font(.callout)
            } else {
                Text("완료 회고 저장 뒤 조건을 확인해 자동 보관합니다. 보관되지 않았다면 반영·E2E 완료와 모든 자식의 종료 근거를 확인한 뒤 다시 보관할 수 있습니다.")
                    .font(.callout).foregroundStyle(.secondary)
                HStack {
                    Button("보관 조건 확인") { Task { await model.inspect() } }
                    if model.preview != nil { Button("세션 보관") { Task { await model.archive() } } }
                }.disabled(model.busy || model.pending != nil)
                if let preview = model.preview {
                    Text("반영 후보 \(preview.merge.candidate.commitOID.prefix(12)) · E2E 통과 · 회고 저장 · 모든 자식 종료 확인")
                        .font(.caption).textSelection(.enabled)
                }
            }
            if let error = model.error { Label(error, systemImage: "exclamationmark.triangle").textSelection(.enabled) }
        }.task { await model.load() }
    }
}
