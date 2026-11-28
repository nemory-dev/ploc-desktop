import AppKit
import PlocCore
import PlocRuntime
import SwiftUI

struct ComparisonWorkspaceView: View {
    @ObservedObject var model: ComparisonWorkspaceModel
    @Environment(\.comparisonTextScale) private var textScale
    @State private var showsSidebar = true
    @FocusState private var focusedTarget: ComparisonFocus?
    @State private var returnCitation: ComparisonCitationKey?
    @State private var drawerDragStart: Double?
    @State private var viewer: ComparisonViewer?
    @State private var showsDecision = false
    @State private var showsHistory = false
    @State private var cancelSlot: ComparisonSlot?
    @State private var showsCancel = false
    @State private var discardDestination: UUID?
    @State private var showsDiscard = false
    @State private var fileSearch = ""
    @State private var citationDrawer: ComparisonCitationDisplay?
    @State private var citationSheet: ComparisonCitationDisplay?
    @State private var allowsDrawer = false

    private var selectedSlot: ComparisonSlot { model.readingState.selectedSlot }
    private var locationOrder: Bool { model.readingState.locationOrder }
    private var slotBinding: Binding<ComparisonSlot> {
        Binding(get: { selectedSlot }, set: { value in model.updateReadingState { $0.selectedSlot = value } })
    }
    private var orderBinding: Binding<Bool> {
        Binding(get: { locationOrder }, set: { value in model.updateReadingState { $0.locationOrder = value } })
    }
    private func anchor(_ pane: ComparisonReadingPane) -> Binding<String?> {
        let id = model.selectedID
        return Binding(get: { model.readingState(for: id).anchors[pane] }, set: { value in
            if let id, let value { model.updateReadingState(for: id) { $0.anchors[pane] = value } }
        })
    }
    var body: some View {
        GeometryReader { geometry in
            let narrow = geometry.size.width < 1240
            HStack(spacing: 0) {
                if !narrow && showsSidebar { sidebar.frame(width: 228); Divider() }
                VStack(spacing: 0) {
                    HStack {
                        Button { showsSidebar.toggle() } label: { Label("비교 기록", systemImage: "sidebar.left") }
                        Spacer()
                        if model.isReadOnly { Label("비교 읽기 전용", systemImage: "lock") }
                        if let active = model.activeID, active != model.selectedID {
                            Button("진행 중인 비교 보기") { navigate(active) }
                        }
                        Button("새 비교") { newComparison() }.disabled(!model.canPrepare)
                            .keyboardShortcut("n", modifiers: .command)
                    }.padding(12)
                    if narrow && showsSidebar { sidebar.frame(height: textScale > 1 ? min(360, geometry.size.height * 0.45) : 190); Divider() }
                    if let error = model.errorMessage { errorBanner(error) }
                    if model.isLoadingDetail { ProgressView("저장 근거를 읽는 중…").frame(maxWidth: .infinity, maxHeight: .infinity) }
                    else if let preview = model.preview, let input = model.previewInput { previewView(preview, input: input) }
                    else if let detail = model.detail { resultView(detail, narrow: narrow, height: geometry.size.height) }
                    else if model.isReadOnly { ContentUnavailableView("저장된 비교가 없습니다", systemImage: "doc.text", description: Text("읽기 전용 모드에서는 입력 준비와 실행을 하지 않습니다.")) }
                    else { inputForm }
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .onAppear { if narrow { showsSidebar = false }; allowsDrawer = !narrow && geometry.size.height >= 790 && textScale == 1 }
            .onChange(of: narrow) { _, value in if value { showsSidebar = false } }
            .onChange(of: geometry.size) { _, size in
                allowsDrawer = size.width >= 1240 && size.height >= 790 && textScale == 1
                if !allowsDrawer, let citationDrawer { citationSheet = citationDrawer; self.citationDrawer = nil }
            }
        }
        .frame(minWidth: 1100, minHeight: 740)
        .comparisonFont(.body)
        .sheet(item: $viewer) { value in ComparisonTextViewer(value: value) }
        .sheet(item: $citationSheet, onDismiss: restoreCitationFocus) { value in
            citationViewer(value, compact: false).id(value.id)
        }
        .background(ComparisonKeyboardShortcuts { slot in
            guard model.detail != nil else { return }
            model.updateReadingState { $0.selectedSlot = slot }
            focusedTarget = .candidate(slot)
        })
        .onChange(of: model.selectedID) { _, _ in citationDrawer = nil; citationSheet = nil; returnCitation = nil }
        .sheet(isPresented: $showsDecision) { decisionSheet }
        .sheet(isPresented: $showsHistory) { historySheet }
        .confirmationDialog("이미 발생한 사용량은 유지되며 부분 원문은 보존됩니다.", isPresented: $showsCancel, titleVisibility: .visible) {
            Button(cancelSlot.map { "\($0.title)만 중단" } ?? "두 후보 중단", role: .destructive) { Task { await model.cancel(cancelSlot) } }
        } message: { Text(cancelSlot == nil ? "종료와 저장이 확인될 때까지 앱을 유지합니다." : "다른 후보는 계속됩니다. 이 후보만 다시 실행할 수 없으며 독립 비교 미완성이 될 수 있습니다.") }
        .confirmationDialog("저장하지 않은 초안이 있습니다", isPresented: $showsDiscard, titleVisibility: .visible) {
            Button("초안 버리고 이동", role: .destructive) {
                model.discardDraftAndNavigate()
                if let id = discardDestination { Task { await model.select(id) } } else { model.beginNew() }
            }.disabled(model.hasUnconfirmedCommand || model.isBusy)
            Button("편집 계속", role: .cancel) {}
        } message: { Text(model.hasUnconfirmedCommand ? "명령 반영이 미확인입니다. 같은 ID의 기록을 먼저 확인하세요." : "저장된 원문과 판단 이력은 보존됩니다.") }
        .task {
            await model.restoreIfPresent()
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(750))
                guard !Task.isCancelled else { return }
                if model.hasActiveRun { await model.refresh() }
            }
        }
    }
    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("비교 기록").comparisonFont(.headline).padding(.horizontal, 12)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(model.records, id: \.record.id) { item in
                        Button { navigate(item.record.id) } label: {
                            VStack(alignment: .leading, spacing: 5) {
                                Text(verbatim: item.record.question).lineLimit(2)
                                Text("\(URL(fileURLWithPath: item.record.sourceRoot).lastPathComponent) · \(item.record.commitOID.prefix(7))").comparisonFont(.caption)
                                Text(verbatim: item.statusTitle).comparisonFont(.caption)
                                Text(item.record.decisions.last.map { "사람 판단: \($0.choice.title)" } ?? "판단 미작성").comparisonFont(.caption).foregroundStyle(.secondary)
                                Text(item.record.createdAt, style: .date).comparisonFont(.caption2)
                            }.frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 5).contentShape(Rectangle())
                        }.buttonStyle(.plain).padding(.horizontal, 12).background(model.selectedID == item.record.id ? Color.accentColor.opacity(0.12) : Color.clear)
                    }
                }
            }
            Button("기록 다시 읽기") { Task { await model.refresh() } }.padding(12)
        }
    }
    private func errorBanner(_ message: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label { Text(verbatim: message).textSelection(.enabled) } icon: { Image(systemName: "exclamationmark.triangle") }
            HStack {
                Button("기록 다시 읽기") { Task { await model.queryCommands(); await model.refresh() } }
                if !model.isReadOnly { Button("저장만 재시도") { Task { await model.retryStorageOnly() } }.disabled(model.isBusy) }
                Spacer()
            }
        }.comparisonFont(.callout).padding(12).frame(maxWidth: .infinity, alignment: .leading).background(.orange.opacity(0.1))
    }
    private var inputForm: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("같은 코드 범위를 두 후보가 독립 검토합니다").comparisonFont(.title2)
                Text("커밋 기준 · 미커밋 변경 제외 · 도구 0 · 후보 2 · 평가/병합 0").foregroundStyle(.secondary)
                HStack {
                    TextField("Git 프로젝트 폴더", text: $model.form.repository).textFieldStyle(.roundedBorder)
                    Button("폴더 선택…") { chooseFolder() }
                }
                HStack {
                    TextField("커밋 또는 ref", text: $model.form.ref).textFieldStyle(.roundedBorder)
                    Button("커밋 확인") { Task { await model.inspectCommit() } }.disabled(!model.canPrepare || model.form.repository.isEmpty)
                }
                if let catalog = model.catalog {
                    Text("고정 커밋: \(catalog.commitOID)").comparisonFont(.caption, design: .monospaced).textSelection(.enabled)
                    TextField("파일 경로 검색", text: $fileSearch).textFieldStyle(.roundedBorder)
                    Text("선택 \(model.form.paths.count)/32 · \(model.selectedFileBytes)/65536 bytes · 파일당 최대 16384 bytes").comparisonFont(.caption)
                    LazyVStack(alignment: .leading, spacing: 8) {
                        ForEach(catalog.files.filter { fileSearch.isEmpty || $0.path.localizedCaseInsensitiveContains(fileSearch) }) { file in
                            HStack {
                                Toggle(isOn: Binding(get: { model.form.paths.contains(file.path) }, set: { value in
                                    if value { model.form.paths.insert(file.path) } else { model.form.paths.remove(file.path); model.form.rules.remove(file.path) }
                                })) { Text(verbatim: file.path).comparisonFont(.body, design: .monospaced) }
                                Text("\(file.byteCount) B").comparisonFont(.caption)
                                if model.form.paths.contains(file.path) {
                                    Toggle("참고 규칙", isOn: Binding(get: { model.form.rules.contains(file.path) }, set: { value in
                                        if value { model.form.rules.insert(file.path) } else { model.form.rules.remove(file.path) }
                                    })).toggleStyle(.checkbox).frame(width: 110)
                                }
                            }
                        }
                    }.padding(10).background(.quaternary.opacity(0.4))
                } else { Text("폴더나 ref를 바꾸면 파일을 다시 확인해야 합니다. 참고 규칙은 자동 첨부하지 않습니다.").comparisonFont(.caption) }
                inputEditor("질문", text: $model.form.question, limit: 8192, placeholder: "검토할 질문을 작성하세요")
                inputEditor("제약", text: $model.form.constraints, limit: 8192, placeholder: "이 범위에서 지켜야 할 조건")
                inputEditor("검토 기준", text: $model.form.criteria, limit: 4096, placeholder: "예: 중복 실행·취소 경계와 정확한 인용")
                HStack(alignment: .top, spacing: 24) {
                    candidateSettings("Codex", value: $model.form.codex)
                    candidateSettings("Claude", value: $model.form.claude)
                }
                Stepper("후보별 제한 시간: \(model.form.timeoutSeconds)초", value: $model.form.timeoutSeconds, in: 60...600, step: 30)
                Text("사용량은 제공자가 보고한 범위만 기록합니다. 미제공 값은 미확인입니다.").comparisonFont(.caption)
                if model.isPreparing {
                    HStack { ProgressView().controlSize(.small); Text("커밋과 포함 파일 확인 중…"); Button("준비 중단") { model.cancelPreparation() } }
                } else {
                    Button("전송할 내용 미리보기") { Task { await model.preparePreview() } }
                        .buttonStyle(.borderedProminent).disabled(!model.canPrepare || model.inputProblem != nil)
                        .keyboardShortcut(.return, modifiers: .command)
                }
                if let problem = model.inputProblem { Text(verbatim: problem).comparisonFont(.callout).foregroundStyle(.secondary) }
            }.padding(24).frame(maxWidth: 1040, alignment: .leading).disabled(model.isPreparing || model.hasUnconfirmedCommand)
        }
        .overlay(alignment: .bottomTrailing) {
            if model.isPreparing { Button("입력 준비 중단") { model.cancelPreparation() }.buttonStyle(.bordered).padding(20).background(.regularMaterial) }
        }
    }
    private func inputEditor(_ title: String, text: Binding<String>, limit: Int, placeholder: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack { Text(title).comparisonFont(.headline); Spacer(); Text("\(text.wrappedValue.utf8.count)/\(limit) bytes").comparisonFont(.caption) }
            TextEditor(text: text).comparisonFont(.body).frame(minHeight: 60, maxHeight: 100).border(.quaternary)
                .accessibilityLabel(title).help(placeholder)
            if text.wrappedValue.isEmpty { Text(verbatim: placeholder).comparisonFont(.caption).foregroundStyle(.secondary) }
        }
    }
    private func candidateSettings(_ title: String, value: Binding<ComparisonCandidateDraft>) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).comparisonFont(.headline)
            Toggle("모델 ID 명시", isOn: value.explicitModel)
            if value.wrappedValue.explicitModel { TextField("정확한 모델 ID", text: value.model).textFieldStyle(.roundedBorder) }
            else { Text("제공자 기본 모델").comparisonFont(.caption) }
            Toggle("effort 명시", isOn: value.explicitEffort)
            if value.wrappedValue.explicitEffort { TextField("정확한 effort 값", text: value.effort).textFieldStyle(.roundedBorder) }
            else { Text("제공자 기본 effort").comparisonFont(.caption) }
            Text("실행 후 보고: 미확인 · 명시값 적용 미검증").comparisonFont(.caption).foregroundStyle(.secondary)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
    private func previewView(_ preview: ComparisonPreview, input: ComparisonInput) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack { Text("전송할 내용 확인").comparisonFont(.title2); Spacer(); Button("입력 편집으로 돌아가기") { model.editInput() } }
                Text("커밋 \(input.commitOID)").comparisonFont(.body, design: .monospaced).textSelection(.enabled)
                Text("inputID \(input.inputID)\nplanDigest \(preview.planDigest)").comparisonFont(.caption, design: .monospaced).textSelection(.enabled)
                Text("파일 \(input.files.count)개 · \(input.files.reduce(0) { $0 + $1.bytes.count }) bytes · 공통 요청문 \(preview.prompt.count)/131072 bytes")
                Text("커밋 기준 · 미커밋 변경 제외 · 선택 밖 호출자/테스트는 확인 불가").comparisonFont(.callout)
                Text("Codex: \(preview.plan.codex.model.label) / \(preview.plan.codex.effort.label)\nClaude: \(preview.plan.claude.model.label) / \(preview.plan.claude.effort.label)")
                Text("도구 0 · 독립 새 응답 2개 · 자동 재호출 0 · 평가/병합 0 · 후보별 \(preview.plan.timeoutSeconds)초 · 후보별 출력 1 MiB")
                Text("실행 후 보고: 미확인. 명시 모델/effort는 실제 보고값의 정확한 UTF-8 bytes로 비교합니다.").comparisonFont(.caption)
                Text("로컬 출처: \(input.sourceRoot)\n절대 경로는 공통 요청문에 포함하지 않습니다. vendor envelope와 system prompt의 동일성을 보장하지 않습니다.").comparisonFont(.caption).textSelection(.enabled)
                ForEach(input.files, id: \.path) { file in
                    DisclosureGroup("\(file.path) · \(file.role == .referenceRule ? "참고 규칙" : "코드") · \(file.bytes.count) B") {
                        plainFile(file.bytes)
                    }
                }
                DisclosureGroup("질문·제약·검토 기준·참고 규칙 순서") {
                    Text(verbatim: "질문\n\(input.question)\n제약\n\(input.constraints)\n기준\n\(input.criteria)\n참고 규칙\n\(input.referenceRulePaths.joined(separator: "\n"))").textSelection(.enabled)
                }
                Button("정확한 공통 요청문 전체 보기") { viewer = .init(title: "양쪽에 보내는 공통 본문", bytes: preview.prompt) }
                if !preview.canStart {
                    Label("실제 실행 차단: 도구 0·자동 지침·선택 설정·실행 위치/envelope의 사전 증거가 없습니다.", systemImage: "lock")
                        .fixedSize(horizontal: false, vertical: true)
                }
                Toggle("이 입력을 Codex와 Claude에 각각 보내는 비교 1회임을 확인했습니다.", isOn: $model.transmissionConfirmed)
                    .disabled(!preview.canStart || model.isReadOnly)
                Button("이 내용으로 두 후보 실행") { Task { await model.start() } }
                    .buttonStyle(.borderedProminent).disabled(!model.canStart)
            }.padding(24)
        }
    }
    private func resultView(_ detail: ComparisonDetail, narrow: Bool, height: Double) -> some View {
        let projection = detail.projection, record = projection.record
        return VStack(spacing: 0) {
            if !narrow && allowsDrawer && detail.errors.isEmpty {
                resultHeader(detail, narrow: false).padding(16)
                if locationOrder, let input = detail.input {
                    ComparisonReadingScroll(position: anchor(.locations)) { alignedResults(detail, input: input, narrow: false) }
                        .id("\(record.id)-locations").frame(minHeight: 200)
                } else {
                    HStack(alignment: .top, spacing: 16) {
                        candidateScroll(detail, slot: .codex)
                        Divider()
                        candidateScroll(detail, slot: .claude)
                    }.frame(minHeight: 200)
                }
            } else {
                VStack(spacing: 0) {
                    // At large text sizes the header joins the scrollable detail.
                    ComparisonReadingScroll(position: anchor(locationOrder ? .locations : .candidate(selectedSlot))) {
                        resultHeader(detail, narrow: true).id("result-header")
                        if locationOrder, let input = detail.input { alignedResults(detail, input: input, narrow: true) }
                        else { candidate(detail, slot: selectedSlot) }
                    }.id("\(record.id)-narrow-" + (locationOrder ? "locations" : selectedSlot.rawValue))
                        .focusable().focused($focusedTarget, equals: .candidate(selectedSlot))
                }
            }
            if let citationDrawer {
                let maximum = max(240, min(400, height - 520))
                VStack(spacing: 0) {
                    Capsule().fill(.secondary).frame(width: 48, height: 4).padding(5)
                        .frame(maxWidth: .infinity).contentShape(Rectangle())
                        .gesture(DragGesture().onChanged { value in
                            if drawerDragStart == nil { drawerDragStart = model.readingState.drawerHeight }
                            let next = min(maximum, max(240, (drawerDragStart ?? 240) - value.translation.height))
                            model.updateReadingState { $0.drawerHeight = next }
                        }.onEnded { _ in drawerDragStart = nil })
                        .accessibilityHidden(true)
                    citationViewer(citationDrawer, compact: true).id(citationDrawer.id)
                }.frame(height: min(maximum, model.readingState.drawerHeight))
            }
            Divider()
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(record.decisions.last.map { "사람 판단: \($0.choice.title) · 저장됨" } ?? "사람 판단: 미작성")
                    if let draft = model.decisionDraft { Text("선택 주장 \(draft.targets.count)개 · \(draft.isLocked ? "판단 반영 미확인" : "저장 안 됨")").comparisonFont(.caption) }
                    else if model.allowedChoices.isEmpty { Text(projection.blockMessage ?? "읽기 전용에서는 새 판단을 저장하지 않습니다.").comparisonFont(.caption) }
                }
                Spacer()
                Button(model.decisionDraft != nil ? "판단 초안 계속" : record.decisions.isEmpty ? "판단 작성" : "판단 변경") {
                    model.beginDecision(); showsDecision = model.decisionDraft != nil
                }.disabled(model.isReadOnly || (model.decisionDraft == nil && model.allowedChoices.isEmpty))
            }.padding(16)
        }
    }
    private func resultHeader(_ detail: ComparisonDetail, narrow: Bool) -> some View {
        let projection = detail.projection, record = projection.record
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                Text(verbatim: record.question).comparisonFont(.title3).lineLimit(2).textSelection(.enabled)
                Spacer()
                Button("전체 질문") { viewer = .init(title: "질문 전체", bytes: Data(record.question.utf8)) }.controlSize(.small)
            }
            Text("\(projection.statusTitle) · 저장 커밋 \(record.commitOID.prefix(7))").comparisonFont(.headline)
            Text(verbatim: projection.blockMessage ?? "저장된 커밋 범위의 응답입니다. 주장 타당성은 사람이 확인해야 합니다.")
            ForEach(detail.errors, id: \.self) { Text(verbatim: $0).foregroundStyle(.red) }
            DisclosureGroup("입력 식별자·현재 원본 관측: \(record.drift.label)") {
            HStack {
                Text("원본 관측: \(record.drift.label)")
                if let date = record.driftObservedAt { Text(date, style: .time) }
                Button("현재 변경 관측") { Task { await model.observeSelectedSource() } }.disabled(model.isReadOnly)
            }.comparisonFont(.caption)
            if let observation = model.observation {
                Text("HEAD: \(observation.headChanged.changeLabel) · 선택 파일: \(observation.filesChanged.changeLabel) · 선택 밖 전체 저장소 동일성은 미판정")
                    .comparisonFont(.caption).foregroundStyle(.secondary)
            }
            Group {
                Text("comparisonID \(record.id)\ncommit \(record.commitOID)\ninputID \(record.inputID)\nsnapshotID \(record.snapshotID)").comparisonFont(.caption, design: .monospaced).textSelection(.enabled)
            }
            }
            HStack {
                Toggle("인용 위치순", isOn: orderBinding).toggleStyle(.button)
                Button("입력 보기") { if let prompt = detail.prompt { viewer = .init(title: "저장된 공통 요청문 · \(record.inputID)", bytes: prompt) } }.disabled(detail.input == nil)
                Button("판단 이력 \(record.decisions.count)건") { showsHistory = true }
                Menu("새 비교 만들기") {
                    Button("보존된 동일 입력 사용") { Task { await model.newFromSelected(useStoredInput: true) } }.disabled(detail.input == nil)
                    Button("현재 지정 커밋에서 다시 준비") { Task { await model.newFromSelected(useStoredInput: false) } }
                }.disabled(!model.canPrepare || model.decisionDraft != nil)
                Spacer()
                if model.hasActiveRun && !model.isReadOnly { Button("전체 중단…") { cancelSlot = nil; showsCancel = true } }
            }.controlSize(.small)
            if narrow {
                Picker("후보 · ⌥1 Codex / ⌥2 Claude", selection: slotBinding) {
                    ForEach(ComparisonSlot.allCases, id: \.self) { slot in Text("\(slot.title) · \(record[slot].execution.label)").tag(slot) }
                }.pickerStyle(.segmented)
            }
        }
    }
    @ViewBuilder private func candidate(_ detail: ComparisonDetail, slot: ComparisonSlot) -> some View {
        let attempt = detail.projection.record[slot], response = detail.responses[slot]
        Group {
            HStack {
                Text(slot.title).comparisonFont(.headline); Text(verbatim: attempt.execution.label)
                Spacer()
                if attempt.execution.isActive && !model.isReadOnly { Button("이 후보 중단…") { cancelSlot = slot; showsCancel = true }.controlSize(.small) }
            }
            .id("header")
            DisclosureGroup("요청·실제 보고·근거 상세") {
                Text("요청 모델: \(attempt.spec.model.label) · effort: \(attempt.spec.effort.label)\n실제 모델: \(attempt.effectiveModel ?? "미확인") · effort: \(attempt.effectiveEffort ?? "미확인")\n형식: \(attempt.format.label) · 원문: \(attempt.coverage.label)\n전송 단계: \(attempt.dispatchPhase.rawValue) · 사전 근거: \(attempt.capabilityAttested ? "있음" : "미확인")\n실패 사유: \(attempt.failure?.rawValue ?? "없음")\n출력 hash: \(attempt.responseHash ?? "미확인")")
                    .comparisonFont(.caption).textSelection(.enabled)
                if let evidence = detail.outputs[slot]?.evidence {
                    Text("경과: \(evidence.durationMilliseconds.map { "\($0) ms" } ?? "미확인")\n사용량: \(evidence.usage.map { "입력 \($0.inputTokens.map(String.init) ?? "미확인") · 출력 \($0.outputTokens.map(String.init) ?? "미확인") tokens" } ?? "미확인")").comparisonFont(.caption)
                } else { Text("경과·사용량 미확인").comparisonFont(.caption) }
            }
            if !attempt.isUsable { Text("비교에 사용할 수 없는 응답 · 원문 열람만 가능").comparisonFont(.caption).foregroundStyle(.secondary) }
            if let output = detail.outputs[slot] {
                Button(output.response == nil ? "저장된 부분 원문 보기" : "저장된 최종 원문 보기") {
                    viewer = .init(title: "\(slot.title) · \(output.response == nil ? "부분 출력 · 최종 응답 미확정" : "최종 응답 원문")", bytes: output.response ?? output.chunks)
                }
                if output.hasOrphanTail { Text("참조되지 않은 원문 tail이 있습니다. 자동 채택하지 않았습니다.").comparisonFont(.caption) }
            }
            if let response {
                Text(verbatim: response.outcome.label).comparisonFont(.callout)
                DisclosureGroup("후보 요약 · 모델 작성") { Text(verbatim: response.summary).textSelection(.enabled) }.id("summary")
                ForEach(response.claims) { claim in claimView(claim, slot: slot, detail: detail).id("claim:" + claim.id) }
                if !response.unknowns.isEmpty { Text(verbatim: "판단할 수 없는 범위\n" + response.unknowns.joined(separator: "\n")).comparisonFont(.callout).foregroundStyle(.secondary) }
            } else { Text(attempt.format == .invalid ? "형식 위반 · 저장 원문을 확인하세요." : attempt.coverage == .missing ? "아직 확인된 답변이 없습니다." : "구조화 응답 미확정 · 저장 원문을 확인하세요.").comparisonFont(.callout).foregroundStyle(.secondary) }
        }
    }
    private func candidateScroll(_ detail: ComparisonDetail, slot: ComparisonSlot) -> some View {
        ComparisonReadingScroll(position: anchor(.candidate(slot))) { candidate(detail, slot: slot) }
            .id("\(detail.projection.record.id)-\(slot.rawValue)")
            .frame(maxWidth: .infinity).focusable().focused($focusedTarget, equals: .candidate(slot))
            .accessibilityLabel("\(slot.title) 응답 · ⌥\(slot == .codex ? 1 : 2)로 이동")
    }
    private func claimView(_ claim: ComparisonClaim, slot: ComparisonSlot, detail: ComparisonDetail) -> some View {
        let attempt = detail.projection.record[slot]
        return VStack(alignment: .leading, spacing: 8) {
            Divider()
            HStack {
                Text("\(slot.title) \(claim.id) · 후보 분류: \(claim.kind.label)").comparisonFont(.caption)
                Spacer()
                if let hash = attempt.responseHash {
                    let target = ComparisonClaimTarget(slot: slot, attemptID: attempt.id, outputHash: hash, claimID: claim.id)
                    Button(model.decisionDraft?.targets.contains(target) == true ? "선택됨" : "주장 선택") {
                        model.beginDecision(); model.toggleClaim(target)
                    }.disabled(!attempt.isUsable || !model.allowedChoices.contains(.partial) || model.isReadOnly || model.decisionDraft?.isLocked == true).controlSize(.small)
                }
            }
            Text(verbatim: claim.text).textSelection(.enabled)
            Text("주장 타당성 미판정").comparisonFont(.caption).foregroundStyle(.secondary)
            if claim.citations.isEmpty { Text("근거 없음").comparisonFont(.caption) }
            ForEach(Array(claim.citations.enumerated()), id: \.offset) { index, citation in
                let key = ComparisonCitationKey(slot: slot, claimID: claim.id, index: index)
                let check = detail.input.map { ComparisonCitationValidator.validate(citation, input: $0) }
                Button { openCitation(key, detail: detail) } label: {
                    Label("\(citation.path):\(citation.startLine)–\(citation.endLine) · \(check?.status.label ?? "검증 불가")", systemImage: check?.status == .matched ? "checkmark.circle" : "exclamationmark.circle")
                        .multilineTextAlignment(.leading)
                }.buttonStyle(.bordered).controlSize(.small)
                    .focusable().focused($focusedTarget, equals: .citation(key))
                    .accessibilityLabel("\(slot.title) \(claim.id), 인용 근거 보기, \(check?.status.label ?? "검증 불가")")
            }
        }.padding(.vertical, 6)
    }
    private func alignedResults(_ detail: ComparisonDetail, input: ComparisonInput, narrow: Bool) -> some View {
        let rows = ComparisonAlignment.rows(codex: detail.responses[.codex], claude: detail.responses[.claude], input: input)
        let allClaims = rows.flatMap(\.claims)
        return Group {
            Text("같은 인용 위치 · 내용의 일치는 미판정").comparisonFont(.headline)
            Text("모델이 적은 위치 기준 · 발췌 일치는 각 인용에서 확인").comparisonFont(.caption)
            ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                VStack(alignment: .leading, spacing: 8) {
                    Text(row.location.map { "\($0.path):\($0.start)–\($0.end)" } ?? "위치로 정렬할 수 없는 주장").comparisonFont(.callout, design: .monospaced)
                    HStack(alignment: .top, spacing: 16) {
                        ForEach(narrow ? [selectedSlot] : ComparisonSlot.allCases, id: \.self) { slot in
                            VStack(alignment: .leading) {
                                let ids = Set(row.claims.filter { $0.slot == slot }.map { $0.claim.id })
                                let claims = detail.responses[slot]?.claims.filter { ids.contains($0.id) } ?? []
                                if claims.isEmpty { Text("\(slot.title): 이 위치를 첫 인용으로 둔 주장 없음").comparisonFont(.caption) }
                                ForEach(claims) { value in claimView(value, slot: slot, detail: detail) }
                            }.frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    if narrow { Text("다른 후보: 이 위치 주장 \(row.claims.filter { $0.slot != selectedSlot }.count)개 · ⌥1/⌥2로 보기").comparisonFont(.caption) }
                    if let location = row.location {
                        ForEach(ComparisonSlot.allCases, id: \.self) { slot in
                            let additional = allClaims.filter { item in
                                item.slot == slot && !row.claims.contains { $0.slot == slot && $0.claim.id == item.claim.id }
                                    && item.citations.contains { $0.location == location }
                            }
                            ForEach(additional, id: \.claim.id) { item in
                                if let index = item.citations.firstIndex(where: { $0.location == location }) {
                                    Button("\(slot.title) \(item.claim.id)의 추가 인용 보기") {
                                        openCitation(.init(slot: slot, claimID: item.claim.id, index: index), detail: detail)
                                    }.comparisonFont(.caption)
                                }
                            }
                        }
                    }
                }.id("location:\(index)")
            }
        }
    }
    private var decisionSheet: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("사람 판단 기록").comparisonFont(.title2)
            Text("저장된 커밋 범위에 대한 의견입니다. 모델 결론·인용 일치와 구분해 보존합니다.")
            if let draft = model.decisionDraft {
                ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                ForEach(ComparisonChoice.allCases, id: \.self) { choice in
                    HStack {
                        Button { editDecision(choice: choice) } label: {
                            Image(systemName: draft.choice == choice ? "largecircle.fill.circle" : "circle"); Text(choice.title)
                        }.buttonStyle(.plain).disabled(!model.allowedChoices.contains(choice) || draft.isLocked)
                        if !model.allowedChoices.contains(choice) { Text(choice == .partial ? "사용 가능한 주장 없음 또는 상태 제한" : "현재 상태에서 저장 불가").comparisonFont(.caption).foregroundStyle(.secondary) }
                    }
                }
                Text("선택 주장 \(draft.targets.count)개 · \(draft.reason.utf8.count)/4096 bytes").comparisonFont(.caption)
                TextEditor(text: Binding(get: { model.decisionDraft?.reason ?? "" }, set: { editDecision(reason: $0) }))
                    .frame(minHeight: 100).border(.quaternary).disabled(draft.isLocked).accessibilityLabel("판단 이유")
                if model.requiresHistoricalAcknowledgement {
                    Toggle("현재 코드가 아닌 저장된 커밋 범위에 대한 판단임을 확인했습니다.", isOn: Binding(get: { model.decisionDraft?.acknowledged ?? false }, set: { editDecision(acknowledged: $0) })).disabled(draft.isLocked)
                }
                if draft.revision != model.detail?.projection.record.revision && !draft.isLocked {
                    Button("현재 결과·대상을 다시 확인") { model.reviewDecisionTargets() }
                    Text("작성한 이유는 보존하고 현재 revision과 사용할 수 있는 주장만 새 초안에 연결합니다.").comparisonFont(.caption)
                }
                if let error = model.errorMessage { Text(verbatim: error).comparisonFont(.callout) }
                }
                }
                HStack {
                    if draft.isLocked { Button("같은 ID로 접수 기록 확인") { Task { await model.queryDecisionReceipt() } } }
                    else { Button("판단 저장") { Task { await model.submitDecision(); if model.decisionDraft == nil { showsDecision = false } } }.disabled(!model.decisionCanSave).keyboardShortcut(.return, modifiers: .command) }
                    Spacer()
                    Button("편집 계속하기") { showsDecision = false }.keyboardShortcut(.cancelAction)
                }
            }
        }.padding(24).frame(width: 700, height: 600).interactiveDismissDisabled(model.isBusy || model.decisionDraft?.isLocked == true)
    }
    private var historySheet: some View {
        VStack(alignment: .leading) {
            HStack { Text("사람 판단 이력").comparisonFont(.title2); Spacer(); Button("닫기") { showsHistory = false }.keyboardShortcut(.cancelAction) }
            ScrollView {
                if let record = model.detail?.projection.record {
                    Text("commit \(record.commitOID)\ninputID \(record.inputID)").comparisonFont(.caption, design: .monospaced).textSelection(.enabled)
                    ForEach(record.decisions.reversed()) { decision in
                        VStack(alignment: .leading, spacing: 8) {
                            Divider(); Text("사람 판단: \(decision.choice.title) · revision \(decision.revision)").comparisonFont(.headline)
                            Text(verbatim: decision.reason).textSelection(.enabled)
                            Text("당시 원본: \(decision.drift.label) · 고정 범위 확인: \(decision.historicalSnapshotAcknowledged ? "했음" : "해당 없음")").comparisonFont(.caption)
                            Text(decision.createdAt, style: .date); Text(decision.createdAt, style: .time)
                            ForEach(decision.targets, id: \.self) { target in
                                Text("\(target.slot.title) \(target.claimID) · attempt \(target.attemptID)\n출력 \(target.outputHash)").comparisonFont(.caption, design: .monospaced).textSelection(.enabled)
                            }
                            if let previous = decision.supersedes { Text("이전 판단 \(previous)").comparisonFont(.caption) }
                        }.frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
        }.padding(24).frame(width: 760, height: 620)
    }
    private func editDecision(choice: ComparisonChoice? = nil, reason: String? = nil, acknowledged: Bool? = nil) {
        guard let draft = model.decisionDraft else { return }
        model.editDecision(choice: choice ?? draft.choice, reason: reason ?? draft.reason, targets: draft.targets, acknowledged: acknowledged ?? draft.acknowledged)
    }
    private func navigate(_ id: UUID) {
        if model.hasDraft && id != model.selectedID { discardDestination = id; showsDiscard = true }
        else { Task { await model.select(id) } }
    }
    private func newComparison() {
        if model.hasDraft { discardDestination = nil; showsDiscard = true } else { model.beginNew() }
    }
    private func chooseFolder() {
        let panel = NSOpenPanel(); panel.canChooseDirectories = true; panel.canChooseFiles = false; panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url { model.form.repository = url.path }
    }
    private func plainFile(_ bytes: Data) -> some View {
        Text(verbatim: ComparisonDisplayText.numbered(bytes)).comparisonFont(.body, design: .monospaced).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
    }
    private func openCitation(_ key: ComparisonCitationKey, detail: ComparisonDetail) {
        guard let input = detail.input, let claim = detail.responses[key.slot]?.claims.first(where: { $0.id == key.claimID }),
              claim.citations.indices.contains(key.index) else { return }
        let citation = claim.citations[key.index]
        let check = ComparisonCitationValidator.validate(citation, input: input)
        let file = input.files.first { Data($0.path.utf8) == Data(citation.path.utf8) }
        let value = ComparisonCitationDisplay(id: key, input: input, check: check, file: check.location == nil ? nil : file)
        returnCitation = key; focusedTarget = nil
        if allowsDrawer { citationDrawer = value } else { citationSheet = value }
    }
    private func citationViewer(_ value: ComparisonCitationDisplay, compact: Bool) -> some View {
        let keys = model.detail.map { detail in ComparisonSlot.allCases.flatMap { slot in
            (detail.responses[slot]?.claims ?? []).flatMap { claim in
                claim.citations.indices.map { ComparisonCitationKey(slot: slot, claimID: claim.id, index: $0) }
            }
        } } ?? []
        let position = keys.firstIndex(of: value.id) ?? 0
        return ComparisonCitationViewer(value: value, compact: compact, position: position + 1, count: keys.count,
            previous: position > 0 ? { moveCitation(keys[position - 1]) } : nil,
            next: position + 1 < keys.count ? { moveCitation(keys[position + 1]) } : nil,
            resize: compact ? { delta in model.updateReadingState { $0.drawerHeight = min(400, max(240, $0.drawerHeight + delta)) } } : nil) {
                if compact { citationDrawer = nil; restoreCitationFocus() } else { citationSheet = nil }
            }
    }
    private func moveCitation(_ key: ComparisonCitationKey) { if let detail = model.detail { openCitation(key, detail: detail) } }
    private func restoreCitationFocus() { if let returnCitation { focusedTarget = .citation(returnCitation) } }
}

/// Match the existing conversation reader: keep a local visible ID and restore it explicitly on entry.
private struct ComparisonReadingScroll<Content: View>: View {
    @Binding var position: String?
    @State private var visibleID: String?
    let content: Content
    init(position: Binding<String?>, @ViewBuilder content: () -> Content) {
        _position = position; _visibleID = State(initialValue: position.wrappedValue); self.content = content()
    }
    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) { content }.scrollTargetLayout().padding(16)
            }.scrollPosition(id: $visibleID, anchor: .top)
                .onAppear { if let position { proxy.scrollTo(position, anchor: .top) } }
                .onChange(of: visibleID) { _, value in if let value { position = value } }
        }
    }
}

private struct ComparisonCitationKey: Hashable { let slot: ComparisonSlot; let claimID: String; let index: Int }
private enum ComparisonFocus: Hashable { case candidate(ComparisonSlot), citation(ComparisonCitationKey) }

private struct ComparisonCitationDisplay: Identifiable {
    let id: ComparisonCitationKey
    var slot: ComparisonSlot { id.slot }
    var claimID: String { id.claimID }
    let input: ComparisonInput
    let check: ComparisonCitationCheck
    let file: ComparisonInputFile?
}
private struct ComparisonCitationViewer: View {
    let value: ComparisonCitationDisplay
    let compact: Bool
    let position: Int
    let count: Int
    let previous: (() -> Void)?
    let next: (() -> Void)?
    let resize: ((Double) -> Void)?
    let close: () -> Void
    @FocusState private var titleFocused: Bool
    @State private var fullFile = false
    @State private var whitespace = false
    @State private var wrapsLines = true
    @State private var showsFileSearch = false
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("\(value.slot.title) \(value.claimID) · \(value.check.status.label)").comparisonFont(.headline)
                    .focusable().focused($titleFocused)
                Spacer()
                Button("닫기", action: close).keyboardShortcut(.cancelAction)
            }
            HStack {
                Text("\(position)/\(count)").comparisonFont(.caption)
                Button("이전 인용") { previous?() }.disabled(previous == nil)
                Button("다음 인용") { next?() }.disabled(next == nil)
                if let resize {
                    Button("높이 줄이기") { resize(-40) }.help("근거 영역 40pt 줄이기")
                    Button("높이 늘리기") { resize(40) }.help("근거 영역 40pt 늘리기")
                }
            }.controlSize(.small)
            DisclosureGroup("저장된 입력 · \(value.check.citation.path):\(value.check.citation.startLine)–\(value.check.citation.endLine) · 커밋 \(value.input.commitOID.prefix(7))") {
                Text("commit \(value.input.commitOID)\nsnapshot \(value.input.snapshotID)").comparisonFont(.caption, design: .monospaced).textSelection(.enabled)
            }.comparisonFont(.caption)
            ViewThatFits(in: .horizontal) {
                HStack { displayControls; copyControls }
                VStack(alignment: .leading, spacing: 8) { displayControls; copyControls }
            }
            HStack {
                Text(value.check.reason?.label ?? "파일·줄·발췌가 일치합니다. 주장의 타당성은 미판정입니다.")
                if let offset = ComparisonDisplayText.firstDifference(Data(value.check.citation.quote.utf8), value.check.actual) {
                    Text("첫 차이: byte offset \(offset) (0부터)")
                }
            }.comparisonFont(.caption)
            HStack(alignment: .top, spacing: 16) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("모델 요청 · \(value.check.citation.path):\(value.check.citation.startLine)–\(value.check.citation.endLine)").comparisonFont(.caption)
                    ScrollView(wrapsLines ? .vertical : [.horizontal, .vertical]) {
                        Text(verbatim: ComparisonDisplayText.safe(value.check.citation.quote, whitespace: whitespace))
                            .comparisonFont(.body, design: .monospaced).textSelection(.enabled)
                            .fixedSize(horizontal: !wrapsLines, vertical: false).frame(maxWidth: .infinity, alignment: .leading)
                    }
                }.frame(maxWidth: .infinity)
                Divider()
                VStack(alignment: .leading, spacing: 6) {
                    Text(fullFile ? "저장 파일 전체 · 원래 줄 번호" : "저장 파일 · 인용 전후 5줄").comparisonFont(.caption)
                    if let file = value.file {
                        let index = ComparisonLineIndex(bytes: file.bytes)
                        let start = fullFile ? 1 : max(1, value.check.citation.startLine - 5)
                        let end = fullFile ? index.lineCount : min(index.lineCount, value.check.citation.endLine + 5)
                        ScrollViewReader { scroll in
                            ScrollView(wrapsLines ? .vertical : [.horizontal, .vertical]) {
                                VStack(alignment: .leading, spacing: 2) {
                                    if start <= end {
                                        ForEach(start...end, id: \.self) { line in
                                            Text(verbatim: "\(line)  " + ComparisonDisplayText.safe(String(decoding: index.excerpt(start: line, end: line) ?? Data(), as: UTF8.self), whitespace: whitespace))
                                                .comparisonFont(.body, design: .monospaced).textSelection(.enabled)
                                                .fixedSize(horizontal: !wrapsLines, vertical: false)
                                                .frame(maxWidth: .infinity, alignment: .leading)
                                                .background((value.check.citation.startLine...value.check.citation.endLine).contains(line) ? Color.accentColor.opacity(0.12) : .clear).id(line)
                                        }
                                    }
                                }
                            }.onAppear { scroll.scrollTo(value.check.citation.startLine, anchor: .top) }
                                .onChange(of: fullFile) { _, _ in scroll.scrollTo(value.check.citation.startLine, anchor: .top) }
                        }
                    } else { Text("snapshot·경로·범위가 유효하지 않아 실제 파일로 자동 교정하지 않았습니다.") }
                }.frame(maxWidth: .infinity)
            }
        }.padding(12).frame(minWidth: compact ? 0 : 900, minHeight: compact ? 0 : 560)
            .onAppear { titleFocused = true }
            .sheet(isPresented: $showsFileSearch) {
                if let file = value.file {
                    ComparisonTextViewer(value: .init(title: "저장 파일 전체 · " + file.path, bytes: file.bytes, findInitially: true))
                }
            }
    }
    private var displayControls: some View {
        HStack {
            Toggle("공백 문자 표시", isOn: $whitespace)
            Toggle("줄바꿈", isOn: $wrapsLines)
            Toggle("파일 전체 보기", isOn: $fullFile).disabled(value.file == nil)
        }.controlSize(.small)
    }
    private var copyControls: some View {
        HStack {
            Button("파일 내 찾기") { showsFileSearch = true }.disabled(value.file == nil).keyboardShortcut("f", modifiers: .command)
            Button("발췌 복사") { copy(value.check.citation.quote) }
            Button("근거 위치 복사") {
                copy("commit \(value.input.commitOID)\nsnapshot \(value.input.snapshotID)\n\(value.check.citation.path):\(value.check.citation.startLine)–\(value.check.citation.endLine)")
            }
        }.controlSize(.small)
    }
    private func copy(_ text: String) { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(text, forType: .string) }
}

private struct ComparisonViewer: Identifiable {
    let id = UUID()
    let title: String
    let bytes: Data
    var findInitially = false
}
private struct ComparisonTextViewer: View {
    let value: ComparisonViewer
    @Environment(\.dismiss) private var dismiss
    @Environment(\.comparisonTextScale) private var textScale
    @State private var visibleWhitespace = false
    @State private var wrapsLines = true
    @State private var findRequest = 0
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack { Text(verbatim: value.title).comparisonFont(.headline); Spacer(); Button("닫기") { dismiss() }.keyboardShortcut(.cancelAction) }
            HStack {
                Button("원문 내 찾기") { findRequest += 1 }.keyboardShortcut("f", modifiers: .command)
                Toggle("줄바꿈", isOn: $wrapsLines)
                Toggle("보이지 않는 문자 표시", isOn: $visibleWhitespace)
                Button("원래 텍스트 복사") {
                    if let original = String(data: value.bytes, encoding: .utf8) {
                        NSPasteboard.general.clearContents(); NSPasteboard.general.setString(original, forType: .string)
                    }
                }.disabled(String(data: value.bytes, encoding: .utf8) == nil)
            }
            Text("저장된 전체 원문 · \(value.bytes.count) bytes · ⌘F 검색 · 찾기 막대의 이전/다음으로 이동").comparisonFont(.caption)
            if String(data: value.bytes, encoding: .utf8) == nil {
                Text("유효하지 않은 UTF-8은 대체 문자로 표시합니다. 원래 bytes는 저장소에 보존되며 텍스트 복사는 차단됩니다.")
                    .comparisonFont(.caption).fixedSize(horizontal: false, vertical: true)
            }
            ComparisonRawTextView(text: ComparisonDisplayText.safe(String(decoding: value.bytes, as: UTF8.self), whitespace: visibleWhitespace),
                fontSize: 13 * textScale, wrapsLines: wrapsLines, findRequest: findRequest)
        }.padding(20).frame(minWidth: 800, idealWidth: 1000, minHeight: 600)
            .onAppear { if value.findInitially { findRequest += 1 } }
    }
}

/// Native plain text keeps large outputs selectable and uses the system find bar for real match navigation.
private struct ComparisonRawTextView: NSViewRepresentable {
    let text: String
    let fontSize: CGFloat
    let wrapsLines: Bool
    let findRequest: Int
    func makeCoordinator() -> Coordinator { Coordinator() }
    final class Coordinator { var findRequest = 0 }
    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true; scroll.hasHorizontalScroller = true; scroll.borderType = .bezelBorder
        scroll.findBarPosition = .aboveContent
        let view = NSTextView()
        view.isEditable = false; view.isSelectable = true; view.isRichText = false
        view.isAutomaticLinkDetectionEnabled = false; view.isAutomaticDataDetectionEnabled = false
        view.usesFindBar = true; view.isIncrementalSearchingEnabled = true
        view.isVerticallyResizable = true; view.autoresizingMask = [.width]
        view.textContainerInset = NSSize(width: 8, height: 8)
        view.setAccessibilityLabel("저장된 전체 원문")
        scroll.documentView = view
        return scroll
    }
    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let view = scroll.documentView as? NSTextView else { return }
        if view.string != text { view.string = text }
        view.font = .monospacedSystemFont(ofSize: fontSize, weight: .regular)
        view.isHorizontallyResizable = !wrapsLines
        view.textContainer?.widthTracksTextView = wrapsLines
        view.textContainer?.containerSize = NSSize(width: wrapsLines ? scroll.contentSize.width : .greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        if wrapsLines { view.setFrameSize(NSSize(width: scroll.contentSize.width, height: view.frame.height)) }
        if findRequest != context.coordinator.findRequest {
            context.coordinator.findRequest = findRequest
            scroll.window?.makeFirstResponder(view)
            let item = NSMenuItem(); item.tag = NSTextFinder.Action.showFindInterface.rawValue
            view.performTextFinderAction(item)
        }
    }
}

struct ComparisonKeyboardShortcuts: NSViewRepresentable {
    let select: (ComparisonSlot) -> Void
    static func slot(for event: NSEvent, editing: Bool) -> ComparisonSlot? {
        guard !editing, event.modifierFlags.intersection([.command, .option, .control, .shift]) == .option else { return nil }
        return switch event.charactersIgnoringModifiers { case "1": .codex; case "2": .claude; default: nil }
    }
    func makeCoordinator() -> Coordinator { Coordinator(select: select) }
    final class Coordinator {
        var select: (ComparisonSlot) -> Void
        var monitor: Any?
        init(select: @escaping (ComparisonSlot) -> Void) { self.select = select }
    }
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        let coordinator = context.coordinator
        coordinator.monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak view, weak coordinator] event in
            guard let view, view.window != nil, event.window === view.window, NSApp.keyWindow === view.window,
                  view.window?.attachedSheet == nil else { return event }
            let editing = (view.window?.firstResponder as? NSTextView)?.isEditable == true
            guard let slot = Self.slot(for: event, editing: editing) else { return event }
            coordinator?.select(slot); return nil
        }
        return view
    }
    func updateNSView(_ view: NSView, context: Context) { context.coordinator.select = select }
    static func dismantleNSView(_ view: NSView, coordinator: Coordinator) {
        if let monitor = coordinator.monitor { NSEvent.removeMonitor(monitor) }; coordinator.monitor = nil
    }
}

private struct ComparisonTextScaleKey: EnvironmentKey { static let defaultValue: CGFloat = 1 }
extension EnvironmentValues {
    var comparisonTextScale: CGFloat {
        get { self[ComparisonTextScaleKey.self] }
        set { self[ComparisonTextScaleKey.self] = newValue }
    }
}
private struct ComparisonFont: ViewModifier {
    let style: Font.TextStyle
    let design: Font.Design
    @Environment(\.comparisonTextScale) private var scale
    func body(content: Content) -> some View {
        let size: CGFloat = switch style { case .title2: 20; case .title3: 17; case .caption: 12; case .caption2: 11; case .callout: 13; default: 14 }
        content.font(.system(size: (style == .body && design == .monospaced ? 13 : size) * scale, weight: style == .headline ? .semibold : .regular, design: design))
    }
}
private extension View {
    func comparisonFont(_ style: Font.TextStyle, design: Font.Design = .default) -> some View { modifier(ComparisonFont(style: style, design: design)) }
}

enum ComparisonDisplayText {
    static func firstDifference(_ requested: Data, _ actual: Data?) -> Int? {
        guard let actual, requested != actual else { return nil }
        return zip(requested, actual).enumerated().first { $0.element.0 != $0.element.1 }?.offset ?? min(requested.count, actual.count)
    }
    static func safe(_ text: String, whitespace: Bool = false) -> String {
        text.unicodeScalars.map { scalar in
            if (0x202A...0x202E).contains(scalar.value) || (0x2066...0x2069).contains(scalar.value) { return String(format: "<U+%04X>", scalar.value) }
            if whitespace { switch scalar.value { case 9: return "⇥"; case 13: return "␍"; case 10: return "␊\n"; case 0xA0: return "⍽"; case 0x200B: return "<ZWSP>"; default: break } }
            return String(scalar)
        }.joined()
    }
    static func numbered(_ bytes: Data) -> String {
        let index = ComparisonLineIndex(bytes: bytes)
        return index.starts.indices.map { line in "\(line + 1)  " + safe(String(decoding: index.excerpt(start: line + 1, end: line + 1) ?? Data(), as: UTF8.self)) }.joined(separator: "\n")
    }
}
private extension ComparisonSelection { var label: String { switch self { case .providerDefault: "제공자 기본값"; case .explicit(let text): text } } }
private extension Optional where Wrapped == Bool { var changeLabel: String { switch self { case .some(true): "다름"; case .some(false): "동일"; case .none: "관측 불가" } } }
private extension ComparisonDrift { var label: String { switch self { case .notChecked: "미확인"; case .unchanged: "동일"; case .changed: "현재 코드와 다름"; case .unavailable: "관측 불가" } } }
private extension ComparisonExecutionState { var label: String { switch self { case .queued: "실행 대기"; case .preparing: "후보 준비 중"; case .running: "응답 중"; case .stopping: "중단 요청 접수 · 종료 확인 중"; case .exited: "종료 관측"; case .failed: "실행 실패"; case .cancelled: "중단 확인"; case .unknown: "UNKNOWN · 결과 미확인" } } }
private extension ComparisonFormatState { var label: String { switch self { case .pending: "확인 대기"; case .valid: "JSON 유효"; case .invalid: "형식 위반"; case .responseUnconfirmed: "최종 응답 미확정" } } }
private extension ComparisonCoverage { var label: String { switch self { case .missing: "없음"; case .partial: "부분 원문"; case .complete: "완전한 원문" } } }
private extension ComparisonOutcome { var label: String { switch self { case .findings: "주장을 제시했습니다"; case .noFindings: "이 범위에서 지적을 제시하지 않았습니다"; case .abstain: "이 범위로는 판단을 보류했습니다" } } }
private extension ComparisonClaimKind { var label: String { switch self { case .fact: "사실"; case .inference: "추론"; case .recommendation: "제안" } } }
private extension ComparisonCitationStatus { var label: String { switch self { case .matched: "파일·줄·발췌 일치"; case .mismatched: "인용 불일치"; case .unverifiable: "검증 불가" } } }
private extension ComparisonCitationReason {
    var label: String {
        switch self { case .snapshot: "요청한 snapshot이 저장 입력과 다릅니다."; case .path: "요청한 정확 경로가 저장 입력에 없습니다."; case .range: "요청한 줄 범위가 유효하지 않습니다."; case .quote: "발췌가 저장 파일의 전체 줄과 다릅니다."; case .inputUnavailable: "저장 입력을 검증할 수 없습니다." }
    }
}
private extension ComparisonProjection {
    var statusTitle: String {
        if blockReason == .storage || blockReason == .inputMissing || blockReason == .evidenceCorrupt { return "저장 근거 확인 필요 · 새 판단 차단" }
        return switch availability { case .preparing: "후보 준비 중"; case .running: "응답 진행 중 · 판단은 종료 후 가능"; case .comparable: "비교 가능 2/2개 · 주장 타당성 미판정"; case .degraded: "결과 1/2개 · 독립 비교 미완성"; case .unavailable: "사용 가능한 응답 없음"; case .cancelled: "두 후보 중단 확인"; case .unknown: "UNKNOWN · 결과 미확인 · 비교 가능 \(usableCount)/2개" }
    }
    var blockMessage: String? {
        switch blockReason { case .storage: "저장 실패 또는 기록 손상 · 모든 새 판단 차단"; case .inputMissing: "저장 입력 없음 · 모든 새 판단 차단"; case .evidenceCorrupt: "저장 근거 손상 · 모든 새 판단 차단"; case .active: "후보 종료와 저장을 확인한 뒤 판단할 수 있습니다."; case .unresolvedProcess: "이전 프로세스 미해소 · 새 실행과 모든 판단 차단"; case nil: availability == .unknown ? "프로세스 부재를 확인했지만 응답 결과는 UNKNOWN입니다. 보류만 기록할 수 있습니다." : nil }
    }
}
