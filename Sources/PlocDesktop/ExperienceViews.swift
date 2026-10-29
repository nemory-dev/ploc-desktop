import PlocCore
import SwiftUI

struct ExperienceSuggestionsView: View {
    @ObservedObject var model: AgentWorkspaceModel
    var body: some View {
        let candidates = model.experienceCandidates
        if !candidates.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text("이 작업에 참고할 판단").font(.headline)
                Text("같은 프로젝트에서 확인한 판단입니다. 조건이 다르면 이번 작업에서 제외하세요.")
                    .font(.caption).foregroundStyle(.secondary)
                ForEach(candidates) { candidate in
                    HStack(alignment: .top) {
                        Toggle(isOn: Binding(get: { !model.excludedExperienceIDs.contains(candidate.id) }, set: { included in
                            if included { model.excludedExperienceIDs.remove(candidate.id) }
                            else { model.excludedExperienceIDs.insert(candidate.id) }
                        })) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(verbatim: candidate.use.judgment).lineLimit(2)
                                Text("조건: \(candidate.use.condition)").font(.caption)
                                Text("포함 이유: \(candidate.matchedTerms.joined(separator: ", ")) 일치")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }.toggleStyle(.checkbox)
                        Spacer()
                        Button("출처") { model.openExperienceSource(candidate.use) }.font(.caption)
                    }
                }
            }
        }
    }
}

struct ExperienceResultView: View {
    @ObservedObject var model: AgentWorkspaceModel
    let task: AgentTask
    let run: AgentRun
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if let draft = task.experiences?.first(where: { $0.evidence.runID == run.id }) {
                    ExperienceEditor(model: model, draft: draft).id("\(draft.id)-\(draft.revision)-\(draft.state.rawValue)")
                } else {
                    Text("응답을 확인하고 실행을 종료하면 경험 초안을 준비합니다. 결과 미확인·실패 실행에서는 판단을 자동 추출하지 않습니다.")
                        .font(.callout).foregroundStyle(.secondary)
                }
                if let firstRun = task.runs.first, let packet = firstRun.experienceContext, !packet.uses.isEmpty {
                    Divider()
                    Text("이 작업을 시작할 때 참고한 판단").font(.headline)
                    Text("CLI 요청에 전달한 기록과 실제 도움이 됐다는 판단은 구분합니다. 피드백은 선택 사항입니다.")
                        .font(.caption).foregroundStyle(.secondary)
                    ForEach(packet.uses) { use in
                        VStack(alignment: .leading, spacing: 6) {
                            Text(verbatim: use.judgment)
                            Text("조건: \(use.condition) · 확인 버전 \(use.revision)").font(.caption).foregroundStyle(.secondary)
                            HStack {
                                ForEach(ExperienceFeedback.allCases, id: \.self) { feedback in
                                    Button((use.feedback == feedback ? "✓ " : "") + feedback.title) {
                                        Task { await model.recordExperienceFeedback(runID: firstRun.id, experienceID: use.id, feedback: feedback) }
                                    }.font(.caption).disabled(!model.canStart)
                                }
                            }
                            Button("원래 판단 보기·수정") { model.openExperienceSource(use) }
                                .font(.caption).disabled(model.hasActiveRun)
                        }
                    }
                }
            }.frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

private struct ExperienceEditor: View {
    @ObservedObject var model: AgentWorkspaceModel
    let draft: ExperienceDraft
    @State private var judgment: String
    @State private var condition: String
    @State private var reason: String

    init(model: AgentWorkspaceModel, draft: ExperienceDraft) {
        self.model = model; self.draft = draft
        _judgment = State(initialValue: draft.judgment)
        _condition = State(initialValue: draft.condition)
        _reason = State(initialValue: draft.reason)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(draft.state == .confirmed ? "다음 작업에 참고할 판단" : draft.state == .dismissed ? "재사용하지 않는 초안" : "이번 작업의 경험 초안")
                .font(.headline)
            Text(draft.state == .confirmed ? "사용자 확인 · 버전 \(draft.revision). 조건이 달라졌다면 고치거나 재사용을 중지하세요." : "아직 확인되지 않은 후보입니다. 확인 전에는 다음 작업에 전달하지 않습니다.")
                .font(.caption).foregroundStyle(.secondary)
            if draft.judgment.isEmpty {
                Text("응답에서 판단 후보를 읽지 못해 근거만 준비했습니다. 남길 판단이 없다면 넘어가도 됩니다.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if let notice = draft.evidence.notice { Text(verbatim: notice).font(.caption).foregroundStyle(.secondary) }
            TextField("다음에 참고할 판단 한 줄", text: $judgment, axis: .vertical)
                .lineLimit(2...4).textFieldStyle(.roundedBorder).accessibilityLabel("경험 판단")
            TextField("이 판단이 맞는 조건·예외", text: $condition, axis: .vertical)
                .lineLimit(1...3).textFieldStyle(.roundedBorder).accessibilityLabel("경험 적용 조건")
            DisclosureGroup("이유와 당시 근거") {
                TextField("이유 (선택)", text: $reason, axis: .vertical)
                    .lineLimit(2...4).textFieldStyle(.roundedBorder).accessibilityLabel("경험 이유")
                Text("\(draft.evidence.purpose.title) · \(draft.evidence.state.title) · 출력 해시 \(draft.evidence.outputHash.prefix(12))")
                    .font(.caption).textSelection(.enabled)
                Text("실행 결과의 발췌이며 현재 코드의 성공 증명이 아닙니다. \(draft.evidence.excerptTruncated ? "일부만 보존했습니다." : "")")
                    .font(.caption).foregroundStyle(.secondary)
                Text(verbatim: draft.evidence.excerpt).font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
            }
            HStack {
                Button(draft.state == .confirmed ? "수정한 판단 다시 확인" : "확인하고 다음에 참고") {
                    Task { await model.confirmExperience(id: draft.id, judgment: judgment, condition: condition, reason: reason) }
                }.buttonStyle(.borderedProminent)
                    .disabled(!model.canStart || judgment.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || condition.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                if draft.state != .dismissed {
                    Button(draft.state == .confirmed ? "재사용 중지" : "보류") { Task { await model.dismissExperience(id: draft.id) } }
                        .disabled(!model.canStart)
                }
            }
        }
    }
}
