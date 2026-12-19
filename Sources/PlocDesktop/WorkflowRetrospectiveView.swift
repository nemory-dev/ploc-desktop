import PlocCore
import SwiftUI

struct WorkflowRetrospectiveView: View {
    @StateObject private var model: WorkflowRetrospectiveModel
    private let improvementEngine: (any WorkflowImprovementEngine)?
    private let draftEngine: (any WorkflowRetrospectiveDraftEngine)?
    let workflows: [WorkflowRecord]
    let openWorkflow: (UUID?) -> Void
    @State private var workflowID: UUID?
    @State private var period = 0

    init(engine: any WorkflowRetrospectiveEngine, workflows: [WorkflowRecord], openWorkflow: @escaping (UUID?) -> Void) {
        _model = StateObject(wrappedValue: WorkflowRetrospectiveModel(engine: engine))
        self.workflows = workflows; self.openWorkflow = openWorkflow
        draftEngine = engine as? any WorkflowRetrospectiveDraftEngine
        improvementEngine = engine as? any WorkflowImprovementEngine
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("회고").font(.title2.bold())
                Spacer()
                if model.busy { ProgressView().controlSize(.small) }
                Button("다시 조회") { Task { await model.load() } }.disabled(model.busy)
            }
            Text("작업의 결과·실패·사람 개입·검증·사용량을 수집 시점 그대로 보존합니다. 근거를 열고 등록된 합성 Codex로 회고 초안을 생성할 수 있습니다.")
                .foregroundStyle(.secondary)
            if let error = model.error { Label(error, systemImage: "exclamationmark.triangle").textSelection(.enabled) }
            if let status = model.status { Text(status).font(.callout).textSelection(.enabled) }
            HStack {
                Picker("작업", selection: $workflowID) {
                    Text("작업 선택").tag(nil as UUID?)
                    ForEach(workflows, id: \.id) { Text($0.goal).tag(Optional($0.id)) }
                }
                Button("현재 근거 수집") {
                    if let workflow = workflows.first(where: { $0.id == workflowID }) {
                        Task { await model.capture(workflow) }
                    }
                }.disabled(workflowID == nil || !model.loaded || model.busy || model.pending != nil)
            }
            Text("로컬 합성 작업만 수집합니다. 진행 중·미확인 기록도 저장할 수 있으며 저장만으로 완료나 보관을 확정하지 않습니다.")
                .font(.caption).foregroundStyle(.secondary)
            Divider()
            HStack {
                TextField("작업 이름으로 찾기", text: $model.query)
                Picker("기간", selection: $period) {
                    Text("전체").tag(0); Text("최근 7일").tag(7); Text("최근 30일").tag(30)
                }.frame(maxWidth: 180)
                Picker("수집 당시 상태", selection: $model.stateFilter) {
                    Text("전체 상태").tag(nil as WorkflowState?)
                    ForEach(Array(Set(model.records.map(\.workflowState))).sorted { $0.rawValue < $1.rawValue }, id: \.self) {
                        Text(WorkflowText.state($0)).tag(Optional($0))
                    }
                }.frame(maxWidth: 230)
            }
            Toggle("조회 오류·누락이 있는 기록만", isOn: $model.onlyIssues)
            if model.filtered.isEmpty {
                Text(model.loaded ? "조건에 맞는 회고 근거 기록이 없습니다." : "저장된 기록을 조회하세요.")
                    .foregroundStyle(.secondary)
            }
            ForEach(model.filtered) { record in
                Button { model.selectedID = record.id } label: {
                    HStack(alignment: .top) {
                        Image(systemName: model.selectedID == record.id ? "doc.text.fill" : "doc.text")
                        VStack(alignment: .leading, spacing: 3) {
                            Text(record.goal).font(.headline)
                            Text("\(record.capturedAt.formatted()) · \(WorkflowText.state(record.workflowState)) · 근거 \(record.evidence.count)개 · 조회 오류·누락 \(record.issues.count)개")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityLabel("\(record.goal) 회고 근거 열기")
            }
            if let record = model.selected {
                Divider()
                detail(record)
            }
        }
        .task { await model.load() }
        .onChange(of: period) { _, days in
            model.since = days == 0 ? nil : Calendar.current.date(byAdding: .day, value: -days, to: Date())
        }
    }
    private func detail(_ record: WorkflowRetrospectiveRecord) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(record.goal).font(.title3.bold())
                Spacer()
                Button("원래 작업 열기") { openWorkflow(record.capture.workflowID) }
            }
            Text("\(record.capturedAt.formatted())에 수집한 관측 근거 · 현재 상태와 다를 수 있습니다.")
                .foregroundStyle(.secondary)
            if let draftEngine { WorkflowRetrospectiveDraftView(engine: draftEngine, record: record).id(record.id) }
            if let improvementEngine { WorkflowImprovementView(engine: improvementEngine, record: record).id(record.id) }
            ForEach(Array(record.issues.enumerated()), id: \.offset) { _, issue in
                Label("\(issue.sourceID): \(issue.message)", systemImage: "exclamationmark.triangle")
                    .font(.callout).textSelection(.enabled)
            }
            ForEach(WorkflowRetrospectiveEvidenceKind.allCases, id: \.self) { kind in
                let items = record.evidence.filter { $0.kind == kind }
                if !items.isEmpty {
                    Text(WorkflowRetrospectiveText.kind(kind)).font(.headline)
                    ForEach(items) { item in
                        DisclosureGroup(item.title) {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("근거 ID: \(item.id)\n출처: \(item.sourceIDs.joined(separator: ", "))\nSHA-256: \(item.digest)")
                                    .font(.caption).foregroundStyle(.secondary)
                                Text(item.body).font(.system(.caption, design: .monospaced))
                            }.textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
            }
        }
    }
}

enum WorkflowRetrospectiveText {
    static func kind(_ value: WorkflowRetrospectiveEvidenceKind) -> String {
        switch value {
        case .result: "결과·실패"
        case .execution: "실행·종료 관측"
        case .intervention: "사람 개입·측정"
        case .validation: "검증·검토"
        case .usage: "사용량"
        case .context: "전달 지침·맥락"
        case .history: "이벤트 이력"
        }
    }
}
