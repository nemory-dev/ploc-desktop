import PlocCore
import SwiftUI

struct WorkflowImprovementView: View {
    @StateObject private var model: WorkflowImprovementModel
    init(engine: any WorkflowImprovementEngine, record: WorkflowRetrospectiveRecord) {
        _model = StateObject(wrappedValue: WorkflowImprovementModel(engine: engine, record: record))
    }
    init(model: WorkflowImprovementModel) { _model = StateObject(wrappedValue: model) }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("다음 작업을 위한 개선").font(.headline)
                Spacer()
                Button("개선 이력 다시 조회") { Task { await model.load() } }.disabled(model.busy)
                if model.busy { ProgressView().controlSize(.small) }
            }
            Text("근거를 보고 추가할 작업 절차를 작성하세요. 필수 지침·권한은 유지하며, 적용 시 이 프로젝트의 새 작업부터 사용합니다. 기존 작업·계획·결과는 바뀌지 않습니다.")
                .font(.callout).foregroundStyle(.secondary)
            if model.loaded && !model.supported {
                Text("현재 등록되지 않은 프로젝트입니다. 저장된 개선 이력만 조회할 수 있습니다.").foregroundStyle(.secondary)
            }
            if let error = model.error { Label(error, systemImage: "exclamationmark.triangle").textSelection(.enabled) }
            if let status = model.status { Text(status).font(.callout) }
            DisclosureGroup("개선안 작성") {
                VStack(alignment: .leading, spacing: 8) {
                    Picker("근거", selection: $model.evidenceID) {
                        Text("근거 선택").tag(nil as String?)
                        ForEach(model.record.evidence) { Text($0.title).tag(Optional($0.id)) }
                    }
                    if let evidence = model.record.evidence.first(where: { $0.id == model.evidenceID }) {
                        DisclosureGroup("선택 근거 열기 · \(evidence.id)") {
                            Text(evidence.body).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                            Text("SHA-256: \(evidence.digest)").font(.caption).textSelection(.enabled)
                        }
                    }
                    Text("추가할 절차 (최대 4KiB)").font(.subheadline)
                    TextEditor(text: $model.text).frame(minHeight: 80).accessibilityLabel("추가할 작업 절차")
                    TextField("제안 이유", text: $model.reason, axis: .vertical)
                    Button("개선안 저장") { Task { await model.propose() } }.disabled(!model.canPropose)
                }
            }
            if model.proposals.isEmpty { Text("이 회고에 저장된 개선안이 없습니다.").foregroundStyle(.secondary) }
            ForEach(model.proposals) { proposal in
                Button { model.select(proposal.id) } label: {
                    HStack(alignment: .top) {
                        Image(systemName: model.selectedID == proposal.id ? "checkmark.circle.fill" : "circle")
                        Text(proposal.text).lineLimit(2)
                        Spacer()
                        Text(label(model.history?.dispositions[proposal.id]))
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
            if let selected = model.selected {
                Text("근거: \(selected.evidenceID) · 제안 이유: \(selected.reason)").font(.callout).textSelection(.enabled)
                if let version = model.history?.applied.firstIndex(where: { $0.id == selected.id }) {
                    Text("적용됨 · 프로젝트 추가 절차 v\(version + 1)").font(.subheadline.bold())
                    Text(selected.text).textSelection(.enabled)
                } else {
                    Text("추가 절차 diff · v\(model.history?.applied.count ?? 0) → v\((model.history?.applied.count ?? 0) + 1)").font(.subheadline.bold())
                    Text(model.diff).font(.system(.callout, design: .monospaced)).textSelection(.enabled)
                }
                if model.canDecide {
                    Toggle("diff를 확인했으며 이후 새 작업에 적용합니다", isOn: $model.confirmed)
                    HStack {
                        Button("새 버전으로 적용") { Task { await model.decide(.applied) } }.disabled(!model.confirmed)
                        Button("보류") { Task { await model.decide(.deferred) } }
                            .disabled(model.history?.dispositions[selected.id] == .deferred)
                        Button("제외") { Task { await model.decide(.excluded) } }
                    }
                }
                ForEach(model.history?.entries.filter {
                    if case .decide(let id, _) = $0.command.action { return id == selected.id }; return false
                } ?? []) { entry in
                    if case .decide(_, let disposition) = entry.command.action {
                        Text("\(entry.recordedAt.formatted()) · \(label(disposition))").font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }.task { await model.load() }
    }
    private func label(_ disposition: WorkflowImprovementDisposition?) -> String {
        switch disposition { case .applied: "적용"; case .deferred: "보류"; case .excluded: "제외"; case nil: "검토 대기" }
    }
}
