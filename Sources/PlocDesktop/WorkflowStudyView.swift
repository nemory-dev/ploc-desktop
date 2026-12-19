import AppKit
import PlocCore
import PlocRuntime
import SwiftUI

struct WorkflowStudyView: View {
    @StateObject private var model: WorkflowStudyModel
    @State private var draft = WorkflowStudyDraft()
    @State private var showsDraft = false
    @State private var showsManualDraft = false
    @State private var showsManualExecution = false
    @State private var draftError: String?
    private let referenceEngine: (any WorkflowStudyReferenceEngine)?
    private let manualDraftEngine: (any WorkflowManualDraftEngine)?
    private let manualExecutionEngine: (any WorkflowManualExecutionEngine)?
    private let openWorkflow: ((UUID) -> Void)?
    let close: (UUID?) -> Void
    init(engine: any WorkflowStudyEngine, openWorkflow: ((UUID) -> Void)? = nil, close: @escaping (UUID?) -> Void) {
        _model = StateObject(wrappedValue: .init(engine: engine)); self.close = close
        referenceEngine = engine as? any WorkflowStudyReferenceEngine
        manualDraftEngine = engine as? any WorkflowManualDraftEngine
        manualExecutionEngine = engine as? any WorkflowManualExecutionEngine; self.openWorkflow = openWorkflow
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("비교 측정 등록·기록").font(.title2.bold())
                Spacer()
                Button("다시 조회") { Task { await model.load() } }.disabled(model.busy)
                Button(model.pending == nil ? "닫기" : "확인 필요 상태로 닫기") { close(model.selectedID) }.disabled(model.busy)
            }
            Text("합성 자료 전용입니다. 등록하면 조건·배정이 고정됩니다. 실행 조건 선언은 실제 관측의 대체가 아니며, 전체 사람 시간과 실효 조건은 계속 미확인입니다.")
                .font(.callout).foregroundStyle(.secondary)
            if model.busy || model.reading { ProgressView("조회·저장 확인 중") }
            if let error = model.error { Label(error, systemImage: "exclamationmark.triangle").textSelection(.enabled) }
            if let status = model.status { Text(status).font(.callout) }
            if let pending = model.pending {
                Text("확인할 원래 요청: \(pending.id) · 측정 \(pending.studyID) · revision \(pending.expectedRevision)")
                    .font(.caption).textSelection(.enabled)
                Text("다시 조회하면 재전송 없이 저장 여부를 확인합니다. 저장소를 다시 열어야 한다면 닫은 뒤 등록·시작·평가 이력을 확인하세요.").font(.caption)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if model.loaded && model.studies.isEmpty { Text("등록된 측정이 없습니다. 미실행 작업을 A/B에 배정하고 조건을 고정하세요.") }
                    if manualDraftEngine != nil {
                        Button("수동 A 작업 초안 만들기…") { showsManualDraft = true }.disabled(!model.canWrite)
                    }
                    Button(showsDraft ? "등록 초안 접기" : "새 비교 측정 등록") { showsDraft.toggle() }.disabled(!model.canWrite)
                    if showsDraft {
                        WorkflowStudyDraftView(draft: $draft, workflows: model.availableWorkflows, referenceEngine: referenceEngine)
                            .disabled(!model.canWrite || model.studies.contains { $0.id == draft.id })
                        if let draftError { Text(draftError).foregroundStyle(.red) }
                        if model.studies.contains(where: { $0.id == draft.id }) {
                            Text("이 초안은 이미 등록됐습니다. 고정한 내용을 아래에서 확인하세요.")
                            Button("다른 측정 초안 만들기") { draft = .init(); draftError = nil }.disabled(!model.canWrite)
                        } else {
                            Button("조건·A/B 배정을 사전 등록") {
                                do {
                                    let manifest = try draft.manifest(workflows: model.availableWorkflows)
                                    draftError = nil
                                    Task { await model.register(manifest) }
                                } catch { draftError = error.localizedDescription }
                            }.disabled(!model.canWrite)
                        }
                        Divider()
                    }
                    Picker("등록된 측정", selection: Binding(get: { model.selectedID }, set: { model.selectStudy($0) })) {
                        Text("선택하세요").tag(UUID?.none)
                        ForEach(model.studies, id: \.id) { study in
                            Text("\(study.id.uuidString.prefix(8)) · \(study.registeredAt.formatted())").tag(Optional(study.id))
                        }
                    }.disabled(model.busy || model.pending != nil)
                    if let study = model.selected { registered(study) }
                }.frame(maxWidth: .infinity, alignment: .leading).padding(.trailing, 8)
            }
        }.padding(20).frame(minWidth: 880, idealWidth: 960, minHeight: 650, idealHeight: 780)
            .interactiveDismissDisabled(model.busy || model.pending != nil)
            .task { await model.load() }
            .sheet(isPresented: $showsManualDraft, onDismiss: { Task { await model.load() } }) {
                if let manualDraftEngine {
                    WorkflowManualDraftView(engine: manualDraftEngine) { showsManualDraft = false }
                }
            }
            .sheet(isPresented: $showsManualExecution, onDismiss: { Task { await model.load() } }) {
                if let manualExecutionEngine, let study = model.selected, let trial = model.trial {
                    WorkflowManualExecutionView(engine: manualExecutionEngine, studyID: study.id, trialID: trial.id,
                        close: { showsManualExecution = false }, openWorkflow: { id in
                            showsManualExecution = false; close(model.selectedID); openWorkflow?(id)
                        }).id(trial.id)
                }
            }
    }
    private func registered(_ study: WorkflowMeasurementStudy) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(study.manifest.protocolText).textSelection(.enabled)
            Text("절차 v\(study.manifest.protocolVersion) · 앱 \(study.manifest.appVersion) · 배정 seed \(study.manifest.assignmentSeed) · 기록 revision \(study.revision)").font(.caption)
            Text("Block 시간 시작은 시간을 고정합니다. 작업·계획·provider 호출은 별도로 명시 실행해야 합니다.").font(.callout)
            ForEach(study.manifest.blocks, id: \.id) { block in
                HStack {
                    Text("\(WorkflowMetricsText.condition(block.condition)) · \(block.id.uuidString.prefix(8)) · \(WorkflowMetricsText.number(block.durationSeconds))초")
                    Spacer()
                    if let start = study.startedBlocks[block.id] {
                        Text("시작 \(start.formatted())\n기한 \(start.addingTimeInterval(block.durationSeconds).formatted())").font(.caption)
                    } else {
                        Button("이 block 시간 시작") { Task { await model.start(blockID: block.id) } }.disabled(!model.canWrite)
                    }
                }
            }
            Picker("기록할 배정 작업", selection: Binding(get: { model.trialID }, set: { model.selectTrial($0) })) {
                Text("작업 선택").tag(UUID?.none)
                ForEach(study.manifest.assignments, id: \.id) { trial in
                    let block = study.manifest.blocks.first { $0.id == trial.blockID }
                    Text("\(block.map { WorkflowMetricsText.condition($0.condition) } ?? "") · \(model.workflows.first { $0.id == trial.workflowID }?.goal ?? trial.workflowID.uuidString) · \(trial.id.uuidString.prefix(8))")
                        .tag(Optional(trial.id))
                }
            }.disabled(model.busy || model.pending != nil)
            if let trial = model.trial {
                Text("작업 \(trial.workflowID) · 프로젝트 \(trial.projectID)\n고정 base \(trial.baseOID)").font(.caption).textSelection(.enabled)
                if study.startedBlocks[trial.blockID] == nil { Text("이 작업의 block 시간을 먼저 시작하세요.") }
                trialControls(study, trial: trial)
                    .disabled(!model.canWrite || study.startedBlocks[trial.blockID] == nil)
            }
        }
    }
    private func trialControls(_ study: WorkflowMeasurementStudy, trial: WorkflowStudyAssignment) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if study.manifest.blocks.first(where: { $0.id == trial.blockID })?.condition == .manual {
                if manualExecutionEngine != nil {
                    Button("수동 A 실행 조작…") { showsManualExecution = true }
                }
                Text("수동 A 계측 입력").font(.headline)
                Text("사람이 정한 단계·입력·실행 순서를 그대로 계측합니다. 아래 입력은 호출 기록을 가져오며 실행이나 수용 판정을 만들지 않습니다. 수기 값은 원래 collector 근거와 구분되며 정산을 확정하지 않습니다.").font(.callout)
                HStack {
                    Button("원래 전체 호출 불러오기") { Task { await model.readOriginalUsage() } }
                    Button("계측 파일 선택…") { chooseImport() }
                    Button("수기 입력으로 표시") { model.markInputAsManual() }.disabled(model.importText.isEmpty)
                }
                TextEditor(text: $model.importText).font(.system(.caption, design: .monospaced)).frame(minHeight: 140)
                    .border(.secondary.opacity(0.3))
                Text("로컬 교환용 canonical JSON, 최대 512KiB. 수기 편집 시 source=manual로 표시하고 호출 ID·귀속은 유지하세요. 원문·경로·추가 필드는 허용하지 않습니다.").font(.caption).foregroundStyle(.secondary)
                Button("전체 호출 대조 후 계측 입력 저장") { Task { await model.importUsage() } }.disabled(model.importText.isEmpty)
                if let saved = study.recordedManualUsage(for: trial.id) {
                    Text("마지막 입력: \(saved.matchesOriginalCollector ? "원래 collector 일치" : "수기 값") · \(saved.envelope.calls.count)회 · 이후 원본 변경 시 재대조 필요").font(.caption)
                }
                Divider()
            }
            Text("고정 평가표 v\(trial.rubricVersion)").font(.headline)
            Text("Git 반영 전에 사람의 요구 평가와 고정 검증 근거를 저장하세요. 한 번 저장한 평가는 수정할 수 없습니다. 반영 후에는 저장된 평가 이력을 조회합니다. 업무 검토 승인·Git 반영과는 별개의 기록입니다.").font(.callout)
            Button("후보·원래 검증 조회") { Task { await model.readCandidates() } }
            if model.candidatesLoaded && model.candidates.isEmpty { Text("저장된 고정 평가 또는 반영 전 완료 후보가 없습니다.").font(.caption) }
            Picker("평가할 후보", selection: $model.candidateID) {
                Text("후보 선택").tag(UUID?.none)
                ForEach(model.candidates, id: \.target.attemptID) { value in
                    Text("\(value.target.candidate.commitOID) · 시도 \(value.target.attemptID.uuidString.prefix(8))").tag(Optional(value.target.attemptID))
                }
            }
            if let candidate = model.candidate {
                ForEach(candidate.validations, id: \.id) { result in
                    Text("\(result.validationID) · \((try? result.evidence.passed) == true ? "통과" : "실패/미확인") · 근거 \(result.id)").font(.caption).textSelection(.enabled)
                }
            }
            if let saved = study.recordedAssessment(for: trial.id) {
                Text("고정한 후보: \(saved.target.candidate.commitOID) · 사람 판단: \(saved.acceptsResult ? "수용" : "비수용")").textSelection(.enabled)
                ForEach(Array(trial.requirements.enumerated()), id: \.offset) { index, requirement in
                    Text("\(saved.criteria[index] ? "충족" : "미충족") · \(requirement)")
                }
                if let ids = study.recordedEvaluationIDs(for: trial.id) {
                    Text("고정 검증 근거 \(ids.count)개 저장됨 · 최종 결과는 비교 화면에서 조회").font(.caption)
                } else {
                    Button("같은 후보의 고정 검증 근거 저장") { Task { await model.evaluate() } }
                        .disabled(model.candidate?.target != saved.target)
                }
            } else {
                ForEach(Array(trial.requirements.enumerated()), id: \.offset) { index, requirement in
                    Picker(requirement, selection: Binding(get: { model.criteria.indices.contains(index) ? model.criteria[index] : nil },
                        set: { if model.criteria.indices.contains(index) { model.criteria[index] = $0 } })) {
                        Text("미선택").tag(Bool?.none); Text("충족").tag(Optional(true)); Text("미충족").tag(Optional(false))
                    }
                }
                Picker("결과 수용 판단", selection: $model.acceptsResult) {
                    Text("미선택").tag(Bool?.none); Text("수용").tag(Optional(true)); Text("비수용").tag(Optional(false))
                }
                Button("사람 평가·수용 판단 고정") { Task { await model.assess() } }
                    .disabled(model.candidate == nil || model.acceptsResult == nil || model.criteria.contains(where: { $0 == nil }))
            }
            Divider()
            Text("전체 호출 정산").font(.headline)
            Text("종료·원래 모든 호출·usage·수동 입력을 다시 대조합니다. 이후 사람 원장이나 원래 근거가 바뀌면 정산이 무효화될 수 있습니다. 조건 일치·전체 시간 포착을 확정하지 않습니다.").font(.callout)
            Picker("등록 collector 밖의 호출", selection: $model.externalCalls) {
                Text("미확인 또는 누락 있음").tag(WorkflowStudyExternalCalls.untrackedOrUnknown)
                Text("등록된 호출만 사용했음을 확인").tag(WorkflowStudyExternalCalls.registeredOnly)
            }
            Button("원래 근거 대조 후 정산") { Task { await model.settle() } }.disabled(model.externalCalls != .registeredOnly)
        }
    }
    private func chooseImport() {
        let panel = NSOpenPanel(); panel.title = "수동 A의 로컬 계측 파일 선택"
        panel.canChooseDirectories = false; panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        model.readImportFile(url)
    }
}

private struct WorkflowStudyDraftView: View {
    @Binding var draft: WorkflowStudyDraft
    let workflows: [WorkflowRecord]
    let referenceEngine: (any WorkflowStudyReferenceEngine)?
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("실행 전 조건과 A/B 배정").font(.headline)
            Text("미실행 작업을 먼저 만들어야 합니다. A/B마다 다른 작업 ID를 사용하고 대응 block의 배정 수를 맞추세요. 아래 순서는 사람이 정하며 seed가 자동 배정을 실행하지 않습니다.").font(.callout)
            TextField("측정 절차·통제·대상 설명", text: $draft.protocolText, axis: .vertical)
            HStack {
                TextField("절차 버전", text: $draft.protocolVersion)
                TextField("배정 seed (0 이상의 정수)", text: $draft.assignmentSeed)
                TextField("앱 버전", text: $draft.appVersion)
            }
            ForEach($draft.pairs) { $pair in
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("대응 쌍 \(pair.id.uuidString.prefix(8))").font(.headline)
                        Picker("실행 순서", selection: $pair.manualFirst) { Text("A → B").tag(true); Text("B → A").tag(false) }
                        TextField("각 block 제한 시간(초)", text: $pair.durationSeconds)
                        Button("쌍 제거") { draft.removePair(pair.id) }.disabled(draft.pairs.count <= 1)
                    }
                    ForEach(pair.blocks, id: \.self) { blockID in
                        Text(blockID == pair.manualID ? "A · 수동" : "B · Workflow").font(.headline)
                        ForEach($draft.assignments) { $assignment in
                            if assignment.blockID == blockID {
                                WorkflowStudyAssignmentDraftView(draft: $assignment, workflows: workflows, declaresConfiguration: draft.declaresConfiguration, referenceEngine: referenceEngine)
                                Button("이 배정 제거") { draft.assignments.removeAll { $0.id == assignment.id } }
                                Divider()
                            }
                        }
                        Button("이 block에 작업 배정 추가") { draft.assignments.append(.init(blockID: blockID)) }
                    }
                }
                Divider()
            }
            Button("대응 쌍 추가") { draft.addPair() }.disabled(draft.pairs.count >= 128)
            Toggle("모델·CLI·지침 조건 사전 선언", isOn: $draft.declaresConfiguration)
            Text("미선언은 미확인으로 남습니다. 선언해도 실효 모델·effort나 전체 예산 준수의 증명은 아닙니다. 두 조건의 정책은 선택한 작업에 저장된 값을 사용합니다.").font(.caption)
            if draft.declaresConfiguration {
                ForEach($draft.providers) { $provider in
                    Text("\(provider.role.rawValue) · \(provider.role == .review ? "Claude" : "Codex")").font(.headline)
                    HStack {
                        TextField("모델", text: $provider.model); TextField("effort", text: $provider.effort); TextField("CLI 버전", text: $provider.cliVersion)
                    }
                    TextField("실행 파일 SHA-256", text: $provider.executableDigest)
                }
                TextField("계획 호출 제한 시간(초)", text: $draft.planningTimeout)
                Text("검토 지점: 계획·후보 모두. 회고는 현재 고정 지침과 원래 600초를 선언하며 block 안에 모두 들어와야 합니다.").font(.caption)
            }
        }.textFieldStyle(.roundedBorder)
    }
}

private struct WorkflowStudyAssignmentDraftView: View {
    @Binding var draft: WorkflowStudyAssignmentDraft
    let workflows: [WorkflowRecord]
    let declaresConfiguration: Bool
    let referenceEngine: (any WorkflowStudyReferenceEngine)?
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker("미실행 작업", selection: $draft.workflowID) {
                Text("작업 선택").tag(UUID?.none)
                ForEach(workflows, id: \.id) { workflow in
                    Text("\(workflow.goal) · \(workflow.projectID.uuidString.prefix(8)) / \(workflow.id.uuidString.prefix(8))").tag(Optional(workflow.id))
                }
            }.onChange(of: draft.workflowID) { _, id in
                draft.baseOID = ""; draft.instructionVersion = "1"; draft.instructionsDigest = ""
                draft.checks = [.init()]
            }
            if let referenceEngine, let record = workflows.first(where: { $0.id == draft.workflowID }) {
                WorkflowStudyReferenceView(engine: referenceEngine, record: record, draft: $draft).id(record.id)
            }
            TextField("고정 base commit OID", text: $draft.baseOID)
            TextField("평가표 버전", text: $draft.rubricVersion)
            TextField("요구사항 · 한 줄에 하나", text: $draft.requirements, axis: .vertical)
            ForEach($draft.checks) { $check in
                HStack { TextField("고정 검증 ID", text: $check.validationID); TextField("등록된 검증 명령 SHA-256", text: $check.commandDigest) }
                TextField("고정 검증 파일 · 한 줄에 상대 경로=SHA-256 (없으면 빈칸)", text: $check.fixedFiles, axis: .vertical)
                Button("검증 제거") { draft.checks.removeAll { $0.id == check.id } }.disabled(draft.checks.count <= 1)
            }
            Button("고정 검증 추가") { draft.checks.append(.init()) }.disabled(draft.checks.count >= 64)
            if declaresConfiguration {
                HStack { TextField("지침 버전", text: $draft.instructionVersion); TextField("지침 SHA-256", text: $draft.instructionsDigest) }
                Picker("캐시 사전 상태", selection: $draft.cacheState) {
                    Text("미관측").tag(WorkflowStudyCacheState.unobserved); Text("cold").tag(WorkflowStudyCacheState.cold)
                    Text("warm").tag(WorkflowStudyCacheState.warm); Text("mixed").tag(WorkflowStudyCacheState.mixed)
                }
                if let policy = workflows.first(where: { $0.id == draft.workflowID })?.policy {
                    Text("저장된 정책: Codex \(policy.codexLimit) / Claude \(policy.claudeLimit) 동시 · 재시도 \(policy.maxRetries) · 시도 \(policy.attemptTimeoutSeconds)초 / 실행 \(policy.workflowTimeoutSeconds)초").font(.caption)
                }
            }
        }
    }
}
