import PlocCore
import SwiftUI

struct WorkflowHumanMeasurementView: View {
    @StateObject private var model: WorkflowHumanMeasurementModel
    let openWorkflow: (UUID?) -> Void
    @State private var kind = WorkflowHumanTimeKind.work
    @State private var satisfaction = 0
    @State private var burden = 0
    @State private var reuse = ""
    init(workflowID: UUID, engine: any WorkflowHumanMeasurementEngine, openWorkflow: @escaping (UUID?) -> Void) {
        _model = StateObject(wrappedValue: .init(workflowID: workflowID, engine: engine)); self.openWorkflow = openWorkflow
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("사람 시간·선택 설문").font(.headline)
                Spacer()
                if model.busy { ProgressView().controlSize(.small) }
                Button("다시 조회") { Task { await model.load() } }.disabled(model.busy)
            }
            Text("직접 작업하는 동안 시작하고, 모델 대기·자리 비움에는 중지하세요. 앱 포커스 시간은 자동 합산하지 않습니다.")
                .font(.callout).foregroundStyle(.secondary)
            if let error = model.error { Label(error, systemImage: "exclamationmark.triangle").textSelection(.enabled) }
            if let status = model.status { Text(status).font(.callout) }
            if let projection = model.projection, let snapshot = model.snapshot {
                HStack {
                    Text("기록된 작업 시간: \(WorkflowHumanMeasurementText.minutes(projection.minutes(for: model.workflowID, kind: .work)))")
                    Text("초기 설정·학습: \(WorkflowHumanMeasurementText.minutes(projection.minutes(for: model.workflowID, kind: .setup)))")
                }.font(.callout)
                if let block = snapshot.commonBlock {
                    Text("비교 묶음 공통 조정: \(WorkflowHumanMeasurementText.minutes(projection.commonMinutes(for: block))) · 사전 배정된 작업에 동일 배분")
                        .font(.callout)
                    Text("공통 조정 시간은 위 작업 시간에 포함하지 않습니다. 기록 누락 여부는 별도 확인이 필요합니다.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                if let active = projection.active {
                    if active.workflowID == model.workflowID {
                        if active.commonBlock != nil { Text("비교 묶음의 공통 조정을 측정 중입니다.") }
                        Text(active.start.epoch == snapshot.sampledAt.epoch ? "타이머 실행 중 · \(active.start.utc.formatted())부터" : "이전 앱 실행의 타이머 · 중지 후 실제 구간을 보정하세요.")
                        Button("사람 타이머 중지", systemImage: "stop.fill") { Task { await model.submit(.stop(intervalID: active.id)) } }
                            .disabled(model.busy)
                    } else {
                        Text("다른 작업의 타이머가 실행 중입니다. 한 번에 하나의 작업만 측정합니다.")
                        Button("측정 중인 작업 열기") { openWorkflow(active.workflowID) }
                    }
                } else if let unresolved = projection.intervals.first(where: { $0.seconds == nil }) {
                    Text("종료 시간을 확인하지 못한 구간이 있습니다. 원래 작업에서 실제 구간을 보정한 뒤 시작하세요.")
                    if unresolved.workflowID != model.workflowID { Button("보정할 작업 열기") { openWorkflow(unresolved.workflowID) } }
                } else {
                    HStack {
                        Picker("시간 종류", selection: $kind) {
                            Text("작업").tag(WorkflowHumanTimeKind.work)
                            Text("초기 설정·학습").tag(WorkflowHumanTimeKind.setup)
                        }.frame(maxWidth: 260)
                        Button("사람 타이머 시작", systemImage: "play.fill") {
                            Task { await model.submit(.start(intervalID: UUID(), kind: kind)) }
                        }.disabled(model.busy)
                        if kind == .work, let block = snapshot.commonBlock {
                            Button("공통 조정 시작") {
                                Task { await model.submit(.start(intervalID: UUID(), kind: .work), commonBlock: block) }
                            }.disabled(model.busy)
                        }
                    }
                }
                DisclosureGroup("시간 구간·보정 이력") {
                    ForEach(projection.intervals.filter { $0.workflowID == model.workflowID }) { interval in
                        WorkflowHumanIntervalView(interval: interval, model: model).id("\(interval.id):\(interval.corrections.count)")
                    }
                    if projection.intervals.allSatisfy({ $0.workflowID != model.workflowID }) { Text("시간 기록 없음 · 0분으로 계산하지 않습니다.") }
                }
                DisclosureGroup("선택 설문 · 미응답이어도 작업을 종료할 수 있습니다") {
                    VStack(alignment: .leading, spacing: 8) {
                        Picker("결과 만족도", selection: $satisfaction) {
                            Text("미응답").tag(0)
                            Text("1 · 사용 불가").tag(1); Text("2 · 큰 수정 필요").tag(2)
                            Text("3 · 상당한 보완 후 사용").tag(3); Text("4 · 작은 보완 후 사용").tag(4)
                            Text("5 · 원하는 수준으로 바로 사용").tag(5)
                        }
                        Picker("관리 부담", selection: $burden) {
                            Text("미응답").tag(0); Text("1 · 매우 낮음").tag(1); Text("2 · 낮음").tag(2)
                            Text("3 · 보통").tag(3); Text("4 · 높음").tag(4); Text("5 · 매우 높음").tag(5)
                        }
                        Picker("다음 유사 작업에 다시 사용", selection: $reuse) {
                            Text("미응답").tag(""); Text("예").tag("yes"); Text("아니오").tag("no"); Text("판단 보류").tag("undecided")
                        }
                        Button("선택 설문 저장") {
                            Task { await model.submit(.survey(.init(satisfaction: satisfaction == 0 ? nil : satisfaction,
                                managementBurden: burden == 0 ? nil : burden, reuse: WorkflowReuseIntention(rawValue: reuse)))) }
                        }.disabled(model.busy)
                        Text("응답 수정도 이력으로 보존합니다. 누락값은 0점이나 만족으로 채우지 않습니다.").font(.caption)
                        ForEach(projection.surveys.filter { $0.command.workflowID == model.workflowID }, id: \.command.id) { entry in
                            if case .survey(let survey) = entry.command.action {
                                Text("\(entry.timestamp.utc.formatted()) · 만족도 \(survey.satisfaction.map(String.init) ?? "미응답") / 부담 \(survey.managementBurden.map(String.init) ?? "미응답") / 재사용 \(WorkflowHumanMeasurementText.reuse(survey.reuse))")
                                    .font(.caption).textSelection(.enabled)
                            }
                        }
                    }.frame(maxWidth: 520, alignment: .leading)
                }
                Text("기록된 구간의 합계이며 전체 투입 시간의 완전성을 확정하지 않습니다. 시간 보정 사유는 로컬에 보존됩니다.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }.task { await model.load() }
            .onChange(of: model.snapshot?.ledger.revision) { _, _ in
                let survey = model.projection?.survey(for: model.workflowID)
                satisfaction = survey?.satisfaction ?? 0; burden = survey?.managementBurden ?? 0; reuse = survey?.reuse?.rawValue ?? ""
            }
    }
}

private struct WorkflowHumanIntervalView: View {
    let interval: WorkflowHumanInterval
    @ObservedObject var model: WorkflowHumanMeasurementModel
    @State private var start: Date
    @State private var end: Date
    @State private var reason = ""
    init(interval: WorkflowHumanInterval, model: WorkflowHumanMeasurementModel) {
        self.interval = interval; self.model = model
        _start = State(initialValue: interval.effectiveStart)
        _end = State(initialValue: interval.effectiveEnd ?? interval.end?.utc ?? interval.start.utc)
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("\(interval.commonBlock != nil ? "비교 묶음 공통 조정" : interval.kind == .work ? "작업" : "초기 설정·학습") · \(WorkflowHumanMeasurementText.minutes(interval.seconds.map { $0 / 60 }))")
            Text("원기록: \(interval.start.utc.formatted()) → \(interval.end?.utc.formatted() ?? "실행 중")").font(.caption)
            Text("구간 ID: \(interval.id.uuidString)").font(.caption2).textSelection(.enabled)
            if interval.end != nil {
                DisclosureGroup("실제 구간 보정") {
                    DatePicker("시작", selection: $start)
                    DatePicker("종료", selection: $end)
                    TextField("보정 이유 (필수)", text: $reason, axis: .vertical)
                    Button("보정 이력 저장") { Task { await model.submit(.correct(intervalID: interval.id, start: start, end: end, reason: reason)) } }
                        .disabled(model.busy || start > end || reason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || reason.utf8.count > 4096)
                    Text("원기록은 유지합니다. 다른 작업과 겹치는 구간·미래 시각은 저장할 수 없습니다.").font(.caption)
                }
            }
            ForEach(interval.corrections, id: \.command.id) { entry in
                if case .correct(_, let from, let to, let reason) = entry.command.action {
                    Text("보정: \(from.formatted()) → \(to.formatted()) · \(reason)\n\(entry.timestamp.utc.formatted()) · 로컬 사용자")
                        .font(.caption).textSelection(.enabled)
                }
            }
        }.padding(.vertical, 6)
    }
}

enum WorkflowHumanMeasurementText {
    static func minutes(_ value: Double?) -> String { value.map { $0.formatted(.number.precision(.fractionLength(2))) + "분" } ?? "미확인" }
    static func reuse(_ value: WorkflowReuseIntention?) -> String {
        switch value { case .yes: "예"; case .no: "아니오"; case .undecided: "판단 보류"; case nil: "미응답" }
    }
}
