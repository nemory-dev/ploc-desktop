import PlocCore
import SwiftUI

struct WorkflowRetrospectiveDraftView: View {
    @StateObject private var model: WorkflowRetrospectiveDraftModel
    init(engine: any WorkflowRetrospectiveDraftEngine, record: WorkflowRetrospectiveRecord) {
        _model = StateObject(wrappedValue: WorkflowRetrospectiveDraftModel(engine: engine, record: record))
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("회고 초안").font(.headline)
            Toggle("전달할 근거 직접 선택", isOn: Binding(get: { model.selectsEvidence }, set: { model.setSelectsEvidence($0) }))
                .disabled(!model.canEditSelection)
            if model.selectsEvidence {
                Text("선택 \(model.selectedEvidenceIDs.count)/\(model.record.evidence.count)개 · 미전달 \(model.record.evidence.count - model.selectedEvidenceIDs.count)개. 전체 원기록은 보존됩니다.")
                    .font(.callout)
                DisclosureGroup("근거 선택·원문 확인") {
                    ForEach(model.record.evidence) { item in
                        VStack(alignment: .leading) {
                            Toggle("\(item.title) · \(item.body.utf8.count)바이트", isOn: Binding(
                                get: { model.selectedEvidenceIDs.contains(item.id) }, set: { model.setEvidence(item.id, selected: $0) }))
                                .disabled(!model.canEditSelection)
                            DisclosureGroup(item.id) {
                                Text("SHA-256: \(item.digest)\n\(item.body)").font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                            }
                        }
                    }
                }
            }
            if let bytes = model.inputByteCount {
                Text("전달 패킷 \(bytes)/32768바이트 · 지시문·선택·미전달 목록 포함").font(.caption).foregroundStyle(.secondary)
            }
            if let issue = model.inputIssue { Text(issue).font(.callout).foregroundStyle(.secondary) }
            HStack {
                Button("호출 기록 다시 조회") { Task { await model.load() } }.disabled(model.busy)
                Button(model.latest == nil ? "합성 Codex 초안 생성" : "실패한 회고만 재시도") {
                    Task { await model.generate() }
                }.disabled(!model.canGenerate)
                if let latest = model.latest, latest.resolution == nil {
                    Button("원래 호출 종료·응답 확인") { Task { await model.refresh() } }
                        .disabled(!model.loaded || model.busy || model.pending != nil)
                }
                if model.busy { ProgressView().controlSize(.small) }
            }
            Text("저장된 근거로 초안을 생성합니다. 인용의 출처·해시·원문 일치를 검사하며, 해석과 원인은 사람이 확인해야 합니다. 초안 저장 뒤 완료 결과와 모든 자식 종료를 확인해 자동 보관합니다.")
                .font(.callout).foregroundStyle(.secondary)
            if model.loaded && !model.supported {
                Text("이 프로젝트에 회고용 합성 Codex가 등록되지 않았습니다.").foregroundStyle(.secondary)
            }
            if let error = model.error { Label(error, systemImage: "exclamationmark.triangle").textSelection(.enabled) }
            ForEach(model.calls) { call in
                VStack(alignment: .leading, spacing: 8) {
                    Text("\(call.startedAt.formatted()) · \(call.resolution.map { $0.outcome == .completed ? "초안 저장" : "회고 실패" } ?? "처리 중 또는 종료 미확인")")
                        .font(.subheadline.bold())
                    if let ids = call.request.selectedEvidenceIDs {
                        Text("이 호출의 입력: 사람이 선택한 \(ids.count)/\(model.record.evidence.count)개 · 나머지 본문 미전달")
                            .font(.callout)
                        DisclosureGroup("이 호출의 미전달 근거 ID") {
                            Text(model.record.evidence.filter { !ids.contains($0.id) }.map(\.id).joined(separator: "\n"))
                                .font(.caption).textSelection(.enabled)
                        }
                    }
                    if let resolution = call.resolution { Text(resolution.message).font(.caption).textSelection(.enabled) }
                    if let draft = call.resolution?.draft {
                        Text("관찰").font(.subheadline.bold())
                        ForEach(draft.observations) { observation in
                            Text("\(observation.id) · \(observation.text)").textSelection(.enabled)
                            ForEach(observation.citations, id: \.evidenceID) { citation in
                                DisclosureGroup("인용 근거 열기 · \(citation.evidenceID)") {
                                    Text("인용: \(citation.quote)\nSHA-256: \(citation.digest)")
                                    if let evidence = model.evidence(citation.evidenceID) { Text(evidence.body).font(.system(.caption, design: .monospaced)) }
                                }.textSelection(.enabled)
                            }
                        }
                        if !draft.hypotheses.isEmpty {
                            Text("원인 가설 · 미확정").font(.subheadline.bold())
                            ForEach(draft.hypotheses) { hypothesis in
                                Text("\(hypothesis.text) (관찰: \(hypothesis.observationIDs.joined(separator: ", ")))").textSelection(.enabled)
                            }
                        }
                        ForEach(Array(draft.limitations.enumerated()), id: \.offset) { _, text in
                            Label(text, systemImage: "info.circle").font(.callout).textSelection(.enabled)
                        }
                    }
                }
            }
            Text("입력 한도(32KiB)를 넘으면 호출 전에 거절합니다. 선택한 근거의 원문과 모든 미전달 ID를 보내며, 선택하지 않은 본문은 인용할 수 없습니다. 실패·재시도 usage도 포함합니다. 미확인 호출은 새 호출 없이 조회합니다.")
                .font(.caption).foregroundStyle(.secondary)
            if let archive = model.archive { WorkflowArchiveView(model: archive) }
        }.task { await model.load() }
    }
}
