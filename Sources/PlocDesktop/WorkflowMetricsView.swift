import AppKit
import PlocCore
import PlocRuntime
import SwiftUI

struct WorkflowMetricsView: View {
    @StateObject private var model: WorkflowMetricsModel
    @State private var comparisonTab = false
    @State private var filtersDates = false
    @State private var start = Calendar.current.startOfDay(for: Date())
    @State private var end = Date()
    @State private var showsStudyControls = false
    private let studyEngine: (any WorkflowStudyEngine)?
    let openWorkflow: (UUID?) -> Void
    init(engine: any WorkflowMetricsEngine, openWorkflow: @escaping (UUID?) -> Void) {
        _model = StateObject(wrappedValue: .init(engine: engine)); self.openWorkflow = openWorkflow
        studyEngine = engine as? any WorkflowStudyEngine
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("성과").font(.title2.bold())
            Picker("성과 화면", selection: $comparisonTab) {
                Text("사용 기록").tag(false); Text("비교 측정").tag(true)
            }.pickerStyle(.segmented)
            if comparisonTab { comparisonView } else { usageView }
        }.task { await model.loadUsage(); await model.loadStudies() }
            .sheet(isPresented: $showsStudyControls) {
                if let studyEngine {
                    WorkflowStudyView(engine: studyEngine, openWorkflow: { openWorkflow($0) }) { id in
                        showsStudyControls = false
                        Task { await model.loadStudies(); await model.selectStudy(id) }
                    }
                }
            }
    }

    private var usageView: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("관측된 작업 기록").font(.headline)
                Spacer()
                Button("사용 기록 새로고침") { Task { await model.loadUsage() } }.disabled(model.loadingUsage)
                if model.loadingUsage { ProgressView().controlSize(.small) }
            }
            Text("기간은 마지막으로 기록된 활동 시각으로 작업을 고릅니다. 선택한 작업의 전체 사용량이며, 그 기간에 발생한 사용량만 잘라낸 값은 아닙니다.")
                .font(.caption).foregroundStyle(.secondary)
            Picker("프로젝트", selection: $model.projectID) {
                Text("전체 프로젝트").tag(UUID?.none)
                ForEach(Array(Set(model.rows.map { $0.workflow.projectID })).sorted { $0.uuidString < $1.uuidString }, id: \.self) { id in
                    Text(String(id.uuidString.prefix(8))).tag(Optional(id))
                }
            }.frame(maxWidth: 420)
            Toggle("기간 지정", isOn: $filtersDates).onChange(of: filtersDates) { _, value in
                model.since = value ? start : nil; model.until = value ? end : nil
            }
            if filtersDates {
                HStack {
                    DatePicker("시작", selection: $start).onChange(of: start) { _, value in model.since = value }
                    DatePicker("종료", selection: $end).onChange(of: end) { _, value in model.until = value }
                }
                Toggle("활동 시각 미확인 작업 포함", isOn: $model.includesUndated)
                if start > end { Text("종료 시각을 시작 이후로 선택하세요.").foregroundStyle(.red) }
            }
            if let error = model.usageError { notice(error) }
            if model.usageLoaded {
                if model.rows.isEmpty {
                    Text("아직 작업 기록이 없습니다. 작업을 만들고 사람 시간·사용량을 기록하면 여기에 표시됩니다.")
                } else if model.filteredRows.isEmpty {
                    Text("선택한 프로젝트·기간에 해당하는 작업이 없습니다.")
                } else {
                    WorkflowUsageTotalsView(rows: model.filteredRows)
                    ForEach(model.filteredRows) { row in
                        Divider()
                        WorkflowUsageRowView(row: row, openWorkflow: openWorkflow)
                    }
                }
                if let date = model.sampledAt { Text("조회 시점: \(date.formatted())").font(.caption).foregroundStyle(.secondary) }
            }
        }
    }

    private var comparisonView: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("사전 등록한 A/B 비교").font(.headline)
                Spacer()
                if studyEngine != nil {
                    Button("측정 등록·기록…") { showsStudyControls = true }.disabled(model.exporting)
                }
                Button("측정 목록 새로고침") {
                    Task { let id = model.selectedID; await model.loadStudies(); await model.selectStudy(id) }
                }.disabled(model.loadingStudies || model.exporting)
                if model.loadingStudies || model.loadingComparison { ProgressView().controlSize(.small) }
            }
            Text("사용 기록의 프로젝트·기간 필터를 적용하지 않습니다. 실패·취소·미확인 작업을 포함한 사전 배정 전체가 분모입니다. 현재 자료는 합성 검증이며 실제 생산성이나 과금의 근거가 아닙니다.")
                .font(.callout).foregroundStyle(.secondary)
            if let error = model.studiesError { notice(error) }
            if model.studiesLoaded && model.studies.isEmpty {
                Text("사전 등록된 비교 측정이 없습니다. 실행 전 조건과 A/B 배정을 고정한 뒤 측정할 수 있습니다. 예시 수치는 표시하지 않습니다.")
            }
            if !model.studies.isEmpty {
                Picker("측정", selection: Binding(get: { model.selectedID }, set: { id in Task { await model.selectStudy(id) } })) {
                    Text("측정 선택").tag(UUID?.none)
                    ForEach(model.studies, id: \.id) { study in
                        Text("\(study.registeredAt.formatted(date: .abbreviated, time: .shortened)) · \(study.id.uuidString.prefix(8))").tag(Optional(study.id))
                    }
                }.disabled(model.loadingStudies || model.exporting)
            }
            if let error = model.error { notice(error) }
            if let study = model.selectedStudy {
                WorkflowStudyConditionsView(study: study, openWorkflow: openWorkflow)
            }
            if let result = model.comparison, let data = model.dataset, let study = model.selectedStudy {
                Text("metric-v\(result.metricVersion) · \(data.source.rawValue) · \(data.assignments.count)개 사전 배정 / \(data.blocks.count)개 block")
                    .font(.caption).foregroundStyle(.secondary)
                WorkflowComparisonSummaryView(result: result)
                DisclosureGroup("대응 block·작업별 원자료와 coverage") {
                    WorkflowTrialRowsView(study: study, data: data, result: result, openWorkflow: openWorkflow)
                }
                DisclosureGroup("실행 조건의 누락·불일치") {
                    Text("선언·요청·버전이 같아도 실효 모델·effort·전체 한도 준수를 입증하지 않습니다. 불일치가 발견되지 않은 것과 비교 가능성은 다릅니다.")
                        .font(.callout).foregroundStyle(.secondary)
                    ForEach(model.audits, id: \.trialID) { audit in
                        VStack(alignment: .leading, spacing: 4) {
                            Text("\(audit.trialID.uuidString.prefix(8)) · \(audit.hasMismatch ? "불일치 발견" : "알려진 불일치 없음 · 미확인 조건 확인 필요")").font(.headline)
                            ForEach(Array(audit.findings.enumerated()), id: \.offset) { _, finding in
                                Text("\(finding.callID.map { String($0.uuidString.prefix(8)) } ?? "전체") · \(WorkflowMetricsText.configurationIssue(finding.issue))").font(.caption)
                            }
                        }.padding(.vertical, 4)
                    }
                }
                Divider()
                Text("공개 패키지: study.json · trials.csv · metrics.csv · coverage.json · method.md · summary.md · manifest.json")
                    .font(.caption).textSelection(.enabled)
                Text("숫자·coverage와 측정 내부 가명만 저장합니다. 원문·경로·조건 본문·수기 메모·원래 ID는 포함하지 않습니다. 공개 문안은 초안이며, 로컬 근거는 패키지에 포함되지 않습니다.")
                    .font(.callout).foregroundStyle(.secondary)
                Button("근거 내보내기…", systemImage: "square.and.arrow.up") { chooseExportDirectory() }.disabled(!model.canExport)
                if model.exporting { ProgressView("원자료 재대조·로컬 저장 중") }
                if let url = model.exportedURL {
                    Text("로컬 패키지 저장 완료: \(url.path)").font(.caption).textSelection(.enabled)
                    Button("Finder에서 보기") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                }
            }
        }
    }
    private func chooseExportDirectory() {
        guard model.canExport else { return }
        let panel = NSOpenPanel()
        panel.title = "근거 패키지를 저장할 상위 폴더 선택"
        panel.prompt = "이 폴더에 새 패키지 저장"
        panel.canChooseFiles = false; panel.canChooseDirectories = true; panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let parent = panel.url else { return }
        let url = parent.resolvingSymlinksInPath().appendingPathComponent("ploc-measurement-\(UUID().uuidString)", isDirectory: true)
        Task { await model.exportSelected(toNewDirectory: url) }
    }
    private func notice(_ text: String) -> some View { Label(text, systemImage: "exclamationmark.triangle").textSelection(.enabled) }
}

private struct WorkflowUsageTotalsView: View {
    let rows: [WorkflowMetricsUsageRow]
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("\(rows.count)개 작업 · 업무 완료 \(rows.filter { $0.workflow.state == .completed }.count) / 실패 \(rows.filter { $0.workflow.state == .failed }.count) / 취소 \(rows.filter { $0.workflow.state == .cancelled }.count) / 상태 미확인 \(rows.filter { $0.workflow.state == .unknown }.count)")
            Text("그 외 진행·대기·보관 \(rows.filter { ![.completed, .failed, .cancelled, .unknown].contains($0.workflow.state) }.count) · 조회 문제 포함 \(rows.filter { !$0.issues.isEmpty }.count) · 활동 시각 미확인 \(rows.filter { $0.lastActivity == nil }.count)")
            Text("업무 상태는 고정 평가의 수용 판정과 별개입니다.").font(.caption).foregroundStyle(.secondary)
            Text("기록된 전용 작업 \(WorkflowMetricsText.number(WorkflowMetricsText.sum(rows.map(\.workMinutes))))분 (\(rows.compactMap(\.workMinutes).count)/\(rows.count)개 기록) · 초기 설정·학습 \(WorkflowMetricsText.number(WorkflowMetricsText.sum(rows.map(\.setupMinutes))))분")
            Text("사람 시간은 partial/unknown입니다. 공통 시간은 비교 측정에서 한 번 합산·배분합니다. 미기록·미확인은 0이 아닙니다.").font(.caption).foregroundStyle(.secondary)
            ForEach([WorkflowProvider.codex, .claude], id: \.self) { provider in
                let values = rows.compactMap { $0.usage?.first { $0.provider == provider } }
                Text("\(provider.rawValue): 관측 입력 \(WorkflowMetricsText.tokens(WorkflowMetricsText.tokenSum(values.map(\.inputTokens)))) / 출력 \(WorkflowMetricsText.tokens(WorkflowMetricsText.tokenSum(values.map(\.outputTokens)))) 토큰 · 원자료 조회 \(values.count)/\(rows.count)개 작업")
            }
            let ratings = rows.compactMap { $0.survey.satisfaction }
            Text("만족도 응답 \(ratings.count)/\(rows.count) · 1→5점 분포: \((1...5).map { score in String(ratings.filter { $0 == score }.count) }.joined(separator: " / "))")
        }.font(.callout)
    }
}

private struct WorkflowUsageRowView: View {
    let row: WorkflowMetricsUsageRow
    let openWorkflow: (UUID?) -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button(row.workflow.goal) { openWorkflow(row.id) }.font(.headline)
            Text("프로젝트 \(row.workflow.projectID.uuidString.prefix(8)) · \(WorkflowText.state(row.workflow.state)) · 마지막 활동 \(row.lastActivity?.formatted() ?? "미확인")").font(.caption)
            Text("전용 작업 \(WorkflowMetricsText.number(row.workMinutes))분 · 초기 설정 \(WorkflowMetricsText.number(row.setupMinutes))분 · 사람 시간 \(row.workMinutes == nil ? "unknown" : "partial")")
            ForEach(row.usage ?? [], id: \.provider) { value in
                Text("\(value.provider.rawValue): 입력 \(WorkflowMetricsText.tokens(value.inputTokens)) / 출력 \(WorkflowMetricsText.tokens(value.outputTokens)) 토큰 · 완전 호출 \(value.completeCalls)/\(value.expectedCalls) · \(value.source.rawValue)")
                    .font(.callout)
            }
            Text("만족도 \(row.survey.satisfaction.map(String.init) ?? "미응답") / 관리 부담 \(row.survey.managementBurden.map(String.init) ?? "미응답") · 재사용 \(WorkflowHumanMeasurementText.reuse(row.survey.reuse))")
                .font(.caption)
            ForEach(Array(row.issues.enumerated()), id: \.offset) { _, issue in
                Label(issue, systemImage: "exclamationmark.triangle").font(.caption).textSelection(.enabled)
            }
        }
    }
}

private struct WorkflowComparisonSummaryView: View {
    let result: WorkflowMetricComparison
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(result.conditions, id: \.condition) { condition in
                VStack(alignment: .leading, spacing: 6) {
                    Text(WorkflowMetricsText.condition(condition.condition)).font(.headline)
                    Text("K2 수용 \(condition.accepted)/배정 \(condition.assigned) · 수용률 \(WorkflowMetricsText.number(condition.completionRate.map { $0 * 100 }))%")
                    Text("실패 \(condition.failed) / 취소 \(condition.cancelled) / 기한 초과 \(condition.deadlineExceeded) / 미확인 \(condition.unknown) · 미정산 \(condition.unsettled)")
                    Text("K1 기록된 사람 시간 \(WorkflowMetricsText.number(condition.observedHumanMinutes))분 / 수용 \(condition.accepted) · 수용당 \(WorkflowMetricsText.number(condition.humanMinutesPerAccepted))분 · 전체 포착 \(condition.humanCompleteTrials)/\(condition.assigned)")
                    Text("만족도 응답 \(condition.satisfaction.responded)/\(condition.satisfaction.eligible) · 1→5점 분포 \(condition.satisfaction.distribution.map(String.init).joined(separator: " / "))")
                    Text("품질: 7일 관찰 충족 \(condition.qualityMature) / 미노출 \(condition.qualityUnexposed) / 미확인 \(condition.qualityUnknown) · 관측 심각 결함 \(condition.observedSevereDefects.map(String.init) ?? "미확인") / 회귀 \(condition.observedRegressions.map(String.init) ?? "미확인") / 재개방 \(condition.observedReopenings.map(String.init) ?? "미확인")")
                    ForEach(condition.providers, id: \.provider) { provider in
                        Text("\(provider.provider.rawValue) K3: 입력 \(WorkflowMetricsText.tokens(provider.observedInputTokens)) / 출력 \(WorkflowMetricsText.tokens(provider.observedOutputTokens)) 토큰 · 수용당 입력 \(WorkflowMetricsText.number(provider.inputTokensPerAccepted))토큰")
                        Text("완전 호출 \(provider.completeCalls)/\(provider.expectedCalls) · 호출 전 거절 \(provider.preDispatchRejections) · 불완전 작업 원장 \(provider.incompleteTrialLedgers) · 실효 조건 \(provider.configurationDigest == nil ? "미확인" : "대조 근거 있음")")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }.font(.callout)
            }
            Divider()
            Text("B−A 차이: 사람 \(WorkflowMetricsText.number(result.humanAbsoluteDifference))분/수용 · 수용률 \(WorkflowMetricsText.number(result.completionDifferencePercentagePoints))%p")
            Text("사람 시간 개선율: \(WorkflowMetricsText.number(result.humanReductionPercent))%")
            ForEach(result.providerComparisons, id: \.provider) { value in
                Text("\(value.provider.rawValue) 입력 차이 \(WorkflowMetricsText.number(value.absoluteDifference))토큰/수용 · 감소율 \(WorkflowMetricsText.number(value.reductionPercent))%")
            }
            Text("미확인 값은 개선을 주장할 수 없습니다. 사람 시간 전체 포착·정산·실효 조건은 별도 요건이며, 0개 수용 또는 A=0인 경우 일부 비율을 계산하지 않습니다.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}

private struct WorkflowStudyConditionsView: View {
    let study: WorkflowMeasurementStudy
    let openWorkflow: (UUID?) -> Void
    var body: some View {
        DisclosureGroup("사전 조건·A/B 배정·고정 평가표") {
            VStack(alignment: .leading, spacing: 8) {
                Text("등록 \(study.registeredAt.formatted()) · protocol-v\(study.manifest.protocolVersion) · 앱 \(study.manifest.appVersion) · 배정 seed \(study.manifest.assignmentSeed)").font(.caption)
                Text(study.manifest.protocolText).textSelection(.enabled)
                ForEach(study.manifest.blocks, id: \.id) { block in
                    Text("\(WorkflowMetricsText.condition(block.condition)) · block \(block.id.uuidString.prefix(8)) / 대응 \(block.pairID.uuidString.prefix(8)) · 제한 \(WorkflowMetricsText.number(block.durationSeconds / 60))분").font(.headline)
                    ForEach(study.manifest.assignments.filter { $0.blockID == block.id }, id: \.id) { assignment in
                        DisclosureGroup("작업 \(assignment.workflowID.uuidString.prefix(8)) · 프로젝트 \(assignment.projectID.uuidString.prefix(8))") {
                            Button("작업 원자료 열기") { openWorkflow(assignment.workflowID) }
                            Text("base: \(assignment.baseOID) · 평가표 v\(assignment.rubricVersion)").font(.caption).textSelection(.enabled)
                            ForEach(Array(assignment.requirements.enumerated()), id: \.offset) { index, text in Text("\(index + 1). \(text)") }
                            ForEach(assignment.checks, id: \.validationID) { check in
                                Text("검증 \(check.validationID) · 명령 hash \(check.commandDigest) · 고정 파일 \(check.fixedFiles.count)개").font(.caption).textSelection(.enabled)
                                ForEach(check.fixedFiles.keys.sorted(), id: \.self) { path in
                                    Text("\(path): \(check.fixedFiles[path] ?? "")").font(.caption.monospaced()).textSelection(.enabled)
                                }
                            }
                            if let config = assignment.configuration {
                                Text("선언된 조건 · 실효 근거와 별개").font(.caption.bold())
                                ForEach(config.providers, id: \.role) { provider in
                                    Text("\(WorkflowText.role(provider.role)): \(provider.provider.rawValue) / \(provider.requestedModel) / effort \(provider.effort) / CLI \(provider.cliVersion)").font(.caption)
                                }
                                Text("지침 v\(config.instructionVersion) · cache \(config.cacheState.rawValue) · 계획·후보 검토 고정").font(.caption)
                                Text("동시 실행 Codex \(config.policy.codexLimit) / Claude \(config.policy.claudeLimit) · 재시도 최대 \(config.policy.maxRetries)회 · 시도 \(config.policy.attemptTimeoutSeconds)초 / 작업 \(config.policy.workflowTimeoutSeconds)초").font(.caption)
                                Text("계획 호출 \(config.executionBounds?.planningCallTimeoutSeconds.description ?? "미선언")초 · 회고 호출 \(config.executionBounds?.retrospectiveCallTimeoutSeconds.description ?? "미선언")초").font(.caption)
                                DisclosureGroup("선언된 실행 파일·지침 식별값") {
                                    ForEach(config.providers, id: \.role) { provider in
                                        Text("\(WorkflowText.role(provider.role)): \(provider.executableDigest)").font(.caption.monospaced())
                                    }
                                    Text("작업 지침: \(config.instructionsDigest)").font(.caption.monospaced())
                                    Text("회고 지침: \(config.retrospectiveInstructions?.digest ?? "미선언")").font(.caption.monospaced())
                                }.textSelection(.enabled)
                            } else { Text("조건 선언 없음 · 동일 조건으로 간주하지 않습니다.").font(.caption) }
                        }
                    }
                }
            }.padding(.vertical, 8)
        }
    }
}

private struct WorkflowTrialRowsView: View {
    let study: WorkflowMeasurementStudy
    let data: WorkflowMeasurementDataset
    let result: WorkflowMetricComparison
    let openWorkflow: (UUID?) -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(data.blocks, id: \.id) { block in
                Text("\(WorkflowMetricsText.condition(block.condition)) · 대응 \(block.pairID.uuidString.prefix(8)) · 공통 \(WorkflowMetricsText.number(block.commonHumanMinutes))분 / \(block.humanCoverage.rawValue)")
                    .font(.headline)
                ForEach(result.trials.filter { $0.blockID == block.id }, id: \.trialID) { row in
                    VStack(alignment: .leading, spacing: 4) {
                        if let assignment = study.manifest.assignments.first(where: { $0.id == row.trialID }) {
                            Button("작업 \(assignment.workflowID.uuidString.prefix(8)) · \(WorkflowMetricsText.outcome(row.outcome))") { openWorkflow(assignment.workflowID) }
                        }
                        Text("전용 \(WorkflowMetricsText.number(row.exclusiveHumanMinutes)) + 공통 배분 \(WorkflowMetricsText.number(row.allocatedCommonMinutes)) = \(WorkflowMetricsText.number(row.humanMinutes))분 · 전체 포착 \(row.humanComplete ? "충족" : "미확인") · \(row.isSettled ? "정산됨" : "미정산")").font(.caption)
                        if let observation = data.observations.first(where: { $0.trialID == row.trialID }) {
                            Text("사람 coverage \(observation.humanCoverage.rawValue) · 품질 관찰 \(observation.quality.observedDays.map(String.init) ?? "미확인")일").font(.caption)
                            ForEach(observation.usage, id: \.provider) { usage in
                                Text("\(usage.provider.rawValue): 입력 \(WorkflowMetricsText.tokens(usage.inputTokens)) / 출력 \(WorkflowMetricsText.tokens(usage.outputTokens)) 토큰 · 완전 호출 \(usage.completeCalls)/\(usage.expectedCalls) · 원장 \(usage.ledgerComplete ? "대조됨" : "미확인") · 범위 \(usage.scopeVerified ? "대조됨" : "미확인") · \(usage.source.rawValue)").font(.caption)
                            }
                        } else { Text("관찰 누락 · 배정 분모에 포함").font(.caption) }
                    }
                }
            }
        }.padding(.vertical, 8)
    }
}

extension WorkflowMetricsText {
    static func configurationIssue(_ value: WorkflowConfigurationIssue) -> String {
        switch value {
        case .declarationMissing: "사전 조건 선언 없음"
        case .roleUnobserved: "필수 역할 관측 없음"
        case .reviewCheckpointUnobserved: "검토 지점 관측 없음"
        case .usageMissing: "사용량 누락"
        case .usageUnreadable: "사용량 조회 실패"
        case .callEvidenceMissing: "원래 호출 조건 근거 없음"
        case .requestedModelUnobserved: "요청 모델 미관측"
        case .effortUnobserved: "요청 effort 미관측"
        case .cliVersionUnobserved: "CLI 버전 미관측"
        case .effectiveModelUnobserved: "실효 모델 미확인"
        case .instructionScopeUnverified: "지침 범위 미확인"
        case .executableMismatch: "실행 파일 불일치"
        case .instructionsMismatch: "지침 불일치"
        case .policyMismatch: "실행 정책 불일치"
        case .effectiveModelMismatch: "실효 모델 불일치"
        case .requestedModelMismatch: "요청 모델 불일치"
        case .effortMismatch: "요청 effort 불일치"
        case .cliVersionMismatch: "CLI 버전 불일치"
        case .effectiveEffortUnobserved: "실효 effort 미확인"
        case .executionLimitsUnverified: "준비부터 정리까지 전체 한도 준수 미확인"
        case .callBoundsUnobserved: "원래 호출 예약 미관측"
        case .callLimitDeclarationMissing: "호출 한도 선언 없음"
        case .retrospectiveInstructionDeclarationMissing: "회고 지침 선언 없음"
        case .callBoundsMismatch: "호출 기한 불일치"
        }
    }
}
