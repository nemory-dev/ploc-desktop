import PlocCore
import PlocRuntimeProtocol
import SwiftUI

struct TaskWorkspaceView: View {
    @ObservedObject var model: AgentWorkspaceModel
    var navigation: ShellNavigation?
    var allowsNewTasks = true
    var allowsHandoff = true
    var allowsExecution = true
    var executionRestriction: String?
    @State private var showBefore = false
    @State private var stopConfirmationRunID: UUID?
    @State private var showingStopConfirmation = false
    @State private var purgeRunID: UUID?
    @State private var showCLISettings = false

    var body: some View {
        Group {
            if let navigation {
                ShellSplitView(navigation: navigation) {
                    WorkspaceSidebarAction(title: "새 작업", symbol: "plus") { model.beginNewTask() }
                        .disabled(!allowsExecution || !model.canStart)
                } sidebar: {
                    taskList
                } detail: {
                    taskDetail
                }
            } else {
                // Parallel lanes keep their own task selection inside the group.
                NavigationSplitView {
                    taskList.navigationTitle("작업")
                        .navigationSplitViewColumnWidth(min: 220, ideal: 260)
                } detail: {
                    taskDetail
                }
            }
        }
        .task(id: model.workspacePath) { await model.refreshExperienceSuggestions() }
        .sheet(isPresented: Binding(get: { model.reviewPreview != nil }, set: { if !$0 { model.cancelReviewPreview() } })) {
            ReviewHandoffSheet(model: model)
        }
        .onDisappear { model.cancelReviewPreview() }
        .confirmationDialog("Claude 세션을 종료할까요?", isPresented: $showingStopConfirmation, titleVisibility: .visible) {
            Button("진행 중 작업을 중단하고 세션 종료", role: .destructive) {
                let expected = stopConfirmationRunID
                stopConfirmationRunID = nil
                Task {
                    guard model.activeRunID == expected, expected != nil else { return }
                    await model.stop()
                }
            }
            Button("계속 보기", role: .cancel) { stopConfirmationRunID = nil }
        } message: {
            Text("앱은 응답 완료 여부를 확정할 수 없습니다. 진행 중인 도구도 중단되며 파일 변경은 유지됩니다. 종료를 확인한 뒤 변경 검토와 같은 세션 재개를 할 수 있습니다.")
        }
        .confirmationDialog("터미널 원문을 삭제할까요?", isPresented: Binding(get: { purgeRunID != nil }, set: { if !$0 { purgeRunID = nil } }), titleVisibility: .visible) {
            Button("터미널 원문과 연결된 발췌 삭제", role: .destructive) {
                let id = purgeRunID; purgeRunID = nil
                if let id { Task { await model.purgeRuntimeOutput(runID: id) } }
            }
            Button("취소", role: .cancel) { purgeRunID = nil }
        } message: {
            Text("이 앱에 저장된 출력과 연결된 검토 요청문·경험 발췌를 지웁니다. 명령 영수증과 출처 해시는 남고, 해당 근거의 다음 단계는 차단됩니다. 제공자 원문·외부 사본·기존 백업은 삭제하지 않습니다.")
        }
    }

    private var taskList: some View {
        let labels = TaskProjectLabels.make(model.tasks.map(\.workspace))
        return List(selection: $model.selectedTaskID) {
            ForEach(model.tasks) { task in
                VStack(alignment: .leading, spacing: 5) {
                    Text(verbatim: task.goal).lineLimit(2)
                    Text(verbatim: labels[task.workspace] ?? task.workspace)
                        .font(.caption).foregroundStyle(.secondary).lineLimit(2)
                        .help(task.workspace)
                    if let run = task.runs.last {
                        Text("\(run.provider.title) · \(model.guidance(for: run).title)").font(.caption)
                    }
                }.padding(.vertical, 4).tag(task.id)
            }
        }
    }

    private var taskDetail: some View {
        VStack(spacing: 0) {
            if let title = model.experienceReturnTitle {
                HStack {
                    Button { model.returnFromExperienceSource() } label: {
                        Label(title, systemImage: "arrow.uturn.backward")
                    }.disabled(model.hasActiveRun)
                    Spacer()
                }.padding(12)
                Divider()
            }
            if let error = model.workspaceBannerError {
                HStack(alignment: .top) {
                    Image(systemName: "exclamationmark.triangle").foregroundStyle(.orange)
                    Text(verbatim: error).textSelection(.enabled)
                    Spacer()
                    if model.runtimeReceiptCommandID != nil {
                        Button("명령 접수 확인") { Task { await model.queryRuntimeReceipt() } }
                    }
                    if let issue = model.storageIssue {
                        Button(issue == .read ? "기록 다시 읽기" : "저장만 재시도") { Task { await model.saveReportingError() } }
                            .disabled(model.isPreparing || model.isFinishing)
                    }
                }.font(.callout).padding(12).background(.quaternary)
                if model.storageIssue != nil {
                    Text(model.executionBlockReason ?? "기록을 확인하세요.")
                        .font(.caption).foregroundStyle(.secondary).padding([.horizontal, .bottom], 12)
                    Text(verbatim: model.recordFileURL.path)
                        .font(.caption).textSelection(.enabled).padding([.horizontal, .bottom], 12)
                }
                Divider()
            }
            if let task = model.selectedTask, let run = model.selectedRun {
                ScrollView {
                    VStack(spacing: 0) {
                        taskHeader(task, run: run)
                        Divider()
                        HSplitView {
                            execution(run).frame(minWidth: 390)
                            VStack(alignment: .leading, spacing: 10) {
                                if model.supportedActions.contains(.experience) {
                                Picker("결과 보기", selection: $model.showExperience) {
                                    Text("Git 변경").tag(false)
                                    Text(task.experiences?.contains(where: { $0.evidence.runID == run.id && $0.state == .draft }) == true ? "경험 초안 · 준비됨" : "경험 초안").tag(true)
                                }.pickerStyle(.segmented).padding([.horizontal, .top], 14)
                                }
                                if model.showExperience && model.supportedActions.contains(.experience) { ExperienceResultView(model: model, task: task, run: run).padding(14) }
                                else { review(run) }
                            }.frame(minWidth: 360, idealWidth: 460)
                        }.frame(minHeight: 320)
                        if allowsHandoff && (model.supportedActions.contains(.review) || model.supportedActions.contains(.fix)) {
                            Divider()
                            if model.hasActiveRun {
                                Text(blockedReason ?? "현재 실행을 종료한 뒤 다음 단계로 이동할 수 있습니다.")
                                    .font(.caption).foregroundStyle(.secondary).padding(12)
                            } else {
                                handoffActions(run).disabled(!allowsExecution)
                            }
                        }
                        if model.supportedActions.contains(.resume) {
                            Divider()
                            followUp(run).disabled(!allowsExecution)
                        }
                    }
                }
            } else if allowsNewTasks { newTask }
            else {
                ContentUnavailableView("실행 기록이 없습니다", systemImage: "terminal",
                    description: Text("이 공간의 실행과 재시도는 병렬 작업 화면에서 시작하세요."))
            }
        }.navigationTitle(model.selectedTask == nil ? "작업 시작" : "실행과 결과 검토")
    }

    private var newTask: some View {
        let displayedProject = model.draftProjectPath
        return ScrollView {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                Text("프로젝트").font(.headline)
                if model.isConnectedWorkspace {
                    Text(verbatim: model.workspacePath).textSelection(.enabled)
                } else {
                    HStack {
                        TextField("Git 프로젝트 폴더", text: $model.workspacePath)
                        Button("폴더 선택", systemImage: "folder") { model.chooseFolder() }
                            .labelStyle(WorkspaceRowLabelStyle()).buttonStyle(.accessoryBar)
                    }
                    if let hint = model.draftFolderHint {
                        HStack {
                            Text(verbatim: hint).foregroundStyle(.secondary)
                            if model.canRetryFolderCheck {
                                Button("폴더 다시 확인") { Task { await model.refreshExperienceSuggestions() } }
                            }
                        }.font(.callout)
                    }
                }
            }.disabled(!allowsExecution || model.isPreparing)
            VStack(alignment: .leading, spacing: 6) {
                Text("작업 목표").font(.headline)
                TextEditor(text: $model.goal)
                    .font(.body).padding(6).frame(minHeight: 120, maxHeight: 240)
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(.separator))
                    .accessibilityLabel("작업 목표")
                    .disabled(!allowsExecution || model.isPreparing)
            }
            if model.isConnectedWorkspace {
                Text("Codex · 등록한 CLI로 새 작업 시작").font(.callout)
                Text("목표 \(model.goal.utf8.count)/4096 bytes · 최대 64개 실행. 누적 승인·저장 상한에 먼저 도달할 수 있습니다. 새 공간에서는 경험을 재사용하지 않습니다.")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                executionTool.disabled(!allowsExecution || model.isPreparing)
                ExperienceSuggestionsView(model: model).disabled(!allowsExecution)
                if let draft = displayedProject, model.draftFolderHint == nil || model.newTaskProjectChoice != nil {
                    projectTarget(draft)
                }
            }
            HStack {
                Button("작업 시작") { Task { await model.startNewTask(displayedProjectPath: displayedProject) } }
                    .buttonStyle(.borderedProminent)
                    .disabled(!allowsExecution || !model.canStartDraft)
                    .keyboardShortcut(.return, modifiers: .command)
                    // Rebind the window shortcut when only the displayed path changes.
                    .id(displayedProject)
                if model.isPreparing {
                    ProgressView().controlSize(.small)
                    Text("작업 공간과 실행 환경 확인 중…")
                    Button("중단") { Task { await model.stop() } }
                }
            }
            if let reason = blockedReason {
                Text(reason).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
        }.padding(28).disabled(model.hasActiveRun && !model.isPreparing)
        }
    }

    private var executionTool: some View {
        VStack(alignment: .leading, spacing: 7) {
            Picker("실행할 도구", selection: $model.provider) {
                ForEach(AgentProvider.allCases, id: \.self) { Text($0.title).tag($0) }
            }.pickerStyle(.segmented).frame(maxWidth: 380)
            if model.usesRuntime {
                Text("합성 실행 환경에 등록된 CLI를 사용합니다.").foregroundStyle(.secondary)
            } else if let path = model.draftCLIPath {
                DisclosureGroup(isExpanded: $showCLISettings) {
                    Button("CLI 위치 선택…") { model.chooseCLI() }
                } label: {
                    Text("실행 파일 · \(path)").lineLimit(1).truncationMode(.middle)
                        .foregroundStyle(.secondary).help(path)
                }
            } else {
                HStack {
                    Label("\(model.provider.title) 실행 파일을 찾을 수 없습니다.", systemImage: "exclamationmark.triangle")
                    Button("CLI 위치 선택…") { model.chooseCLI() }
                    Button("CLI 다시 확인") { model.refreshDraftCLI() }
                }
            }
            if model.provider == .claude {
                Text("Claude Code 승인은 터미널에서 처리합니다. 구현·수정은 기존 CLAUDE.md·skills·MCP 설정을 사용합니다. 읽기 전용 검토에서는 hooks·MCP·쓰기 도구를 제외합니다.")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                Text("Codex 승인은 앱에서 처리합니다.").foregroundStyle(.secondary)
            }
            Text("시작할 때 기존 구독 로그인을 확인합니다. API 인증으로 전환하지 않습니다.")
                .foregroundStyle(.secondary)
        }.font(.callout)
    }

    private func projectTarget(_ draft: String) -> some View {
        let labels = TaskProjectLabels.make(model.tasks.map(\.workspace) + [draft])
        let folder = labels[draft] ?? draft
        return VStack(alignment: .leading, spacing: 6) {
            if let choice = model.newTaskProjectChoice {
                Label("방금 본 프로젝트와 작성 폴더가 다릅니다. \(model.provider.title) 실행 위치를 선택하세요.", systemImage: "folder.badge.questionmark")
                    .font(.callout.weight(.medium))
                ViewThatFits(in: .horizontal) {
                    HStack { projectOptions(choice, folder: folder, viewed: labels[choice.viewed] ?? choice.viewed) }
                    VStack(alignment: .leading) { projectOptions(choice, folder: folder, viewed: labels[choice.viewed] ?? choice.viewed) }
                }
                .disabled(!allowsExecution || !model.canStart)
            } else {
                Label("\(model.provider.title) · 실행 폴더 \(folder)", systemImage: "folder")
                    .font(.callout.weight(.medium)).help(draft)
            }
        }
    }

    @ViewBuilder private func projectOptions(_ choice: NewTaskProjectChoice, folder: String, viewed: String) -> some View {
        Button("작성 폴더 \(folder) 유지") { model.chooseNewTaskProject(choice, useViewed: false) }
            .help(choice.draft)
        Button("방금 본 \(viewed)로 변경") { model.chooseNewTaskProject(choice, useViewed: true) }
            .help(choice.viewed)
    }

    private func taskHeader(_ task: AgentTask, run: AgentRun) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top) {
                Text(verbatim: task.goal).font(.headline).lineLimit(3).textSelection(.enabled)
                Spacer()
                if model.activeRunID == run.id {
                    Button(model.isFinishing ? "종료 확인 중…" : run.provider == .claude ? "세션 종료…" : "현재 실행 중단") {
                        if run.provider == .claude { stopConfirmationRunID = run.id; showingStopConfirmation = true }
                        else { Task { if model.activeRunID == run.id { await model.stop() } } }
                    }
                        .disabled(model.isFinishing)
                } else if model.activeRunID != nil {
                    Button("진행 중인 실행 보기") { model.showActiveRun() }
                }
            }
            Text(verbatim: task.workspace).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
            HStack {
                Text("\(run.provider.title) · \(model.guidance(for: run).title)")
                if model.isPreparing || model.isFinishing { ProgressView().controlSize(.small) }
                Spacer()
                if task.runs.count > 1 {
                    Picker("실행 기록", selection: Binding(get: { run.id }, set: { model.selectedRunID = $0 })) {
                        ForEach(Array(task.runs.enumerated()), id: \.element.id) { index, item in
                            Text("\(index + 1) · \(item.provider.title) · \(item.effectivePurpose.title) · \(item.state.title)").tag(item.id)
                        }
                    }.frame(maxWidth: 270)
                }
            }.font(.callout)
            let guidance = model.guidance(for: run, executionAllowed: allowsExecution)
            HStack(alignment: .top) {
                Image(systemName: guidance.symbol)
                Text(model.isConnectedWorkspace ? "새 Codex 시작·승인/질문·중단을 지원합니다. 다음 작업은 왼쪽 새 작업에서 시작하세요." : guidance.nextStep).font(.callout)
                Spacer()
                if guidance.canInspectChanges && model.supportedActions.contains(.refresh) {
                    Button("현재 변경 확인") {
                        showBefore = false; model.showExperience = false
                        Task { await model.refreshSelectedReview() }
                    }.disabled(model.reviewRefreshBlockReason != nil || !allowsExecution)
                }
            }
            if let reason = blockedReason ?? model.reviewRefreshBlockReason {
                Text(reason).font(.caption).foregroundStyle(.secondary)
            }
            if !model.hasActiveRun, model.selectedTaskProcessBlockReason != nil {
                let pending = task.runs.filter { $0.hasUnresolvedProcess }
                Text(pending.compactMap { item in item.processID.map { "\(item.provider.title) PID \($0)" } }.joined(separator: " · "))
                    .font(.caption).textSelection(.enabled)
                if pending.contains(where: { $0.processIdentity == nil }) {
                    Text("시작 정보 없는 기존 기록은 PID가 사라진 것을 확인한 뒤 차단을 해제합니다.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Button("이전 PID 다시 확인") { model.refreshProcessStatus() }
                    .help("프로세스를 종료하거나 기록을 삭제하지 않고 현재 상태만 다시 확인합니다.")
            }
            if !run.notice.isEmpty {
                DisclosureGroup("실행 안내·상세") {
                    Text(verbatim: run.notice).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                }.font(.caption)
            }
            Text(run.effectivePurpose.title + (run.effectivePurpose == .review ? " · 프로젝트/Git 쓰기 차단 · hooks/MCP 제외" : ""))
                .font(.caption).foregroundStyle(.secondary)
            if let status = model.runtimeOutputStatuses[run.id] {
                if status.coverage == .purged {
                    Text(status.checkpoint == .complete ? "터미널 원문 삭제됨 · WAL 정리 확인" : "터미널 원문 삭제됨 · WAL 정리 미확인")
                        .font(.caption).foregroundStyle(.secondary)
                } else {
                    if status.coverage != .complete {
                        Text("출력 일부 미보존 · 새 실행과 입력이 차단됐습니다.").font(.caption).foregroundStyle(.orange)
                    }
                    if model.supportedActions.contains(.purge) {
                        Button("터미널 원문 삭제…", role: .destructive) { purgeRunID = run.id }
                            .disabled(run.state.isActive || run.state == .unknown || run.hasUnresolvedProcess || model.activeRunID == run.id)
                    }
                }
            }
        }.padding(16)
    }

    @ViewBuilder private func execution(_ run: AgentRun) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(run.provider == .claude ? "Claude CLI · 승인과 추가 입력은 이 화면에서" : "응답과 도구 실행 결과")
                .font(.headline).padding(12)
            Divider()
            if let context = run.context {
                DisclosureGroup("전달한 맥락 · \(context.truncated ? "일부 생략" : "한도 내 전달")") {
                    Text("출처 실행: \(context.sourceRunID.uuidString) · 출력 해시: \(context.sourceOutputHash.prefix(12))")
                        .font(.caption).textSelection(.enabled)
                    ScrollView {
                        Text(verbatim: context.prompt).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }.frame(maxHeight: 160)
                }.padding(10)
                Divider()
            } else if let context = run.independentReviewContext {
                DisclosureGroup("독립 통합 검토 근거") {
                    Text("최초 검토 실행: \(context.rootRunID.uuidString)\n출처 실행: \(context.sourceRunID.uuidString) · 응답 해시: \(context.sourceResponseHash.prefix(12))\n작업 공간 지문: \(context.workspaceFingerprint.prefix(12))")
                        .font(.caption).textSelection(.enabled)
                    ScrollView {
                        Text(verbatim: context.prompt).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }.frame(maxHeight: 160)
                }.padding(10)
                Divider()
            } else if run.effectivePurpose == .review, let prompt = run.initialPrompt {
                DisclosureGroup("독립 통합 검토 근거") {
                    Text("출처별 task/run·patch hash와 발췌·생략 범위는 아래 요청문에 보존됩니다.")
                        .font(.caption).foregroundStyle(.secondary)
                    ScrollView {
                        Text(verbatim: prompt).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }.frame(maxHeight: 160)
                }.padding(10)
                Divider()
            }
            if run.provider == .claude, model.usesRuntime, run.id == model.activeRunID {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("CLI 입력 · 터미널 원문").font(.caption)
                        Spacer()
                        if model.runtimeTerminal == nil {
                            Button("터미널 연결") { Task { await model.attachRuntimeTerminal() } }
                        } else {
                            Button("입력 연결 해제") { Task { await model.detachRuntimeTerminal() } }
                        }
                    }.padding(.horizontal, 12)
                    if let projection = model.runtimeTerminal {
                        RuntimeTerminalPane(projection: projection).id(run.id).frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else { Text("실행은 엔진에서 유지됩니다. CLI 입력이 필요하면 터미널을 연결하세요.").padding(12) }
                }
                .task(id: run.id.uuidString + run.state.rawValue) {
                    if run.state == .running { await model.attachRuntimeTerminal() }
                }
                .onDisappear { Task { await model.detachRuntimeTerminal() } }
            } else if run.id == model.terminalRunID, model.hasActiveRun, let terminal = model.terminal {
                ClaudeTerminalPane(session: terminal).id(run.id).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                VStack(spacing: 0) {
                    if run.id == model.activeRunID, model.usesRuntime {
                        Text("진행 중 로그 · 최근 1 MiB 미리보기").font(.caption).foregroundStyle(.secondary).padding(6)
                    }
                    RunOutputView(run: run)
                }
            }
            if run.id == model.activeRunID, let session = model.codex { CodexApprovalPanel(session: session) }
            if run.id == model.activeRunID, model.usesRuntime { RuntimeApprovalPanel(model: model) }
        }
    }

    private func handoffActions(_ run: AgentRun) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if run.effectivePurpose == .review {
                HStack {
                    Text("검토 → 원래 구현 세션에서 수정").font(.headline)
                    Spacer()
                    Button("원래 세션에서 수정") { Task { await model.startFix() } }
                        .buttonStyle(.borderedProminent)
                        .disabled(handoffBlockReason(run) != nil)
                }
                TextField("반영할 검토만 지정하려면 입력하세요. 비우면 저장된 검토 전체를 전달합니다.", text: $model.reviewFeedback, axis: .vertical)
                    .lineLimit(1...3).textFieldStyle(.roundedBorder).disabled(model.hasActiveRun)
                    .accessibilityLabel("반영할 검토")
                if run.provider == .claude && run.userConfirmedReview != true {
                    Toggle("검토 응답을 확인했습니다", isOn: $model.reviewResponseConfirmed)
                        .font(.callout).disabled(model.hasActiveRun)
                }
                Text("같은 작업의 목표·현재 Git 변경·검토 결과를 원래 제공자에 전달합니다. 검토 이후 코드가 바뀌면 재검토가 필요합니다.")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                let target = run.provider == .codex ? AgentProvider.claude : .codex
                HStack {
                    Text("구현 → 다른 에이전트 검토").font(.headline)
                    Spacer()
                    Button(model.usesRuntime ? "\(target.title)로 검토" : "\(target.title)에 보낼 검토 내용 확인") {
                        Task { await model.startReview() }
                    }
                        .buttonStyle(.borderedProminent)
                        .disabled(handoffBlockReason(run) != nil)
                }
                Text(model.usesRuntime ? "이 작업의 목표·저장된 출력·현재 Git 변경을 \(target.title)에 전달합니다." : "검토는 읽기 전용입니다. 보낼 내용을 확인한 뒤 전송하세요.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if let reason = handoffBlockReason(run) {
                Text(reason).font(.caption).foregroundStyle(.secondary)
            }
        }.padding(14)
    }

    private func review(_ run: AgentRun) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("변경 검토").font(.headline)
                Spacer()
                if model.supportedActions.contains(.refresh) {
                    Button("새로 확인") { Task { await model.refreshSelectedReview() } }
                        .disabled(model.reviewRefreshBlockReason != nil || !allowsExecution)
                }
            }
            Picker("비교 대상", selection: $showBefore) {
                Text("저장된 변경").tag(false)
                Text("시작 전 변경").tag(true)
            }.pickerStyle(.segmented)
            Text("표시된 시각의 저장된 변경입니다. 시작 전 변경과 함께 확인하세요. diff에는 기존 변경과 외부 수정도 포함될 수 있습니다. 새 파일은 최대 20개·각 64 KiB까지 미리 봅니다.")
                .font(.caption).foregroundStyle(.secondary)
            let snapshot = showBefore ? run.before : run.after
            if let snapshot {
                Text(snapshot.capturedAt.formatted(date: .omitted, time: .standard)).font(.caption).foregroundStyle(.secondary)
                if snapshot.truncated { Text("크기 제한으로 일부만 표시합니다.").font(.caption).foregroundStyle(.orange) }
                ScrollView([.horizontal, .vertical]) {
                    Text(verbatim: "기준: \(snapshot.revision)\n\n" + (snapshot.status.isEmpty ? "Git 변경 없음\n" : snapshot.status) + "\n" + snapshot.diff)
                        .font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                }
            } else {
                Text(model.reviewRefreshBlockReason ?? "현재 변경을 확인하려면 ‘새로 확인’을 누르세요. 실행 종료 후에도 자동으로 확인합니다.")
                    .font(.callout).foregroundStyle(.secondary)
                Spacer()
            }
            Text("테스트 명령·출력·종료 코드는 CLI 결과에서 확인하세요. 응답 종료는 목표 완료나 테스트 통과를 뜻하지 않습니다.")
                .font(.caption).foregroundStyle(.secondary)
        }.padding(14)
    }

    private func followUp(_ run: AgentRun) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if model.hasActiveRun {
                Text(model.guidance(for: run).usesTerminalInput
                     ? "추가 입력은 위 Claude 터미널에서 하세요. 세션 종료 후에도 같은 세션으로 재개할 수 있습니다."
                     : "같은 세션 재개 입력은 현재 실행의 종료 확인 후 사용할 수 있습니다.")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
            Text("같은 세션에서 이어가기").font(.headline)
            if let session = run.sessionID {
                Text("\(run.provider.title) · 세션 \(session.prefix(12)) · 이전 요청 자동 재전송 없음")
                    .font(.caption).foregroundStyle(.secondary)
            }
            HStack(alignment: .bottom) {
                TextField("현재 변경을 확인한 뒤 이어갈 요청을 입력하세요", text: $model.followUp, axis: .vertical)
                    .lineLimit(2...5).textFieldStyle(.roundedBorder)
                    .accessibilityLabel("재개 요청")
                Button("같은 \(run.provider.title) 세션에서 이어가기") { Task { await model.resumeSelected() } }
                    .buttonStyle(.borderedProminent)
                    .disabled(!model.canStart || blockedReason != nil || run.sessionID == nil || model.followUp.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .keyboardShortcut(.return, modifiers: .command)
                    .help("재개 요청을 입력한 뒤 ⌘Return으로 같은 세션에서 이어갑니다.")
            }.disabled(model.hasActiveRun)
            Text("⌘Return으로 같은 세션에서 이어가기").font(.caption).foregroundStyle(.secondary)
            if let reason = blockedReason {
                Text(reason).font(.caption).foregroundStyle(.secondary)
            } else if run.sessionID == nil {
                Text("제공자 세션 ID가 없어 재개할 수 없습니다. 실행 오류와 현재 변경을 확인하세요.")
                    .font(.caption).foregroundStyle(.secondary)
            } else if model.followUp.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Text("현재 변경을 확인한 뒤 새로 이어갈 요청을 입력하세요.").font(.caption).foregroundStyle(.secondary)
            }
            }
        }.padding(14)
    }

    private var blockedReason: String? {
        if !allowsExecution { return executionRestriction ?? "이 공간의 상태를 먼저 확인하세요. 추가 실행이 제한되어 있습니다." }
        return model.executionBlockReason ?? model.selectedTaskProcessBlockReason
    }

    private func handoffBlockReason(_ run: AgentRun) -> String? {
        if run.outputContentUnavailable == true { return "출처 원문이 삭제되어 이 근거로 다음 단계를 시작할 수 없습니다." }
        if let reason = blockedReason { return reason }
        if run.state == .unknown { return "결과 미확인 실행은 검토·수정으로 넘기지 않습니다. 현재 변경과 이전 실행을 먼저 확인하세요." }
        if run.state == .failed { return "실행 오류와 현재 변경을 먼저 확인하세요. 실패한 응답은 다음 단계 근거로 사용하지 않습니다." }
        if run.output.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return "다음 단계로 전달할 실행 응답이 없습니다." }
        if run.effectivePurpose == .review && run.provider == .claude && run.userConfirmedReview != true && !model.reviewResponseConfirmed {
            return "Claude 검토 응답을 직접 확인하고 위 확인란을 선택하세요."
        }
        return nil
    }
}

private struct ReviewHandoffSheet: View {
    @ObservedObject var model: AgentWorkspaceModel

    var body: some View {
        if let preview = model.reviewPreview {
            VStack(alignment: .leading, spacing: 14) {
                Text("\(preview.recipient.title)에 보낼 검토 요청").font(.title2.bold())
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        if model.reviewPreviewChanged {
                            Label("검토 근거가 바뀌었습니다. 갱신된 내용을 확인하고 다시 보내세요.", systemImage: "arrow.clockwise")
                        }
                        LabeledContent("프로젝트", value: preview.workspace)
                        LabeledContent("원본 실행", value: "\(preview.sourceProvider.title) · \(preview.context.sourceRunID.uuidString)")
                        Text(preview.goal).font(.headline)
                        Text(preview.context.sourceResponseHash == nil
                            ? "목표, 저장된 실행 로그, 현재 Git 상태와 변경 발췌를 전달합니다."
                            : "목표, 저장된 응답, 현재 Git 상태와 변경 발췌를 전달합니다.")
                        Text(preview.context.truncated ? "길이 제한으로 일부 내용이 생략됐습니다." : "요청문 길이 제한에 따른 생략은 없습니다.")
                        Text("Git 발췌에는 제외 목록에 있는 인증·환경 설정 파일의 본문이 빠집니다. 추가 지시와 확인된 경험 참조가 있으면 요청문에 포함됩니다.")
                            .font(.callout).foregroundStyle(.secondary)
                        DisclosureGroup("실제 요청문 전체 보기") {
                            Text(verbatim: preview.context.prompt).font(.body.monospaced())
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }.textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                }
                HStack {
                    if model.checkingReview { ProgressView("현재 근거 확인 중").controlSize(.small) }
                    Spacer()
                    Button("취소") { model.cancelReviewPreview() }.keyboardShortcut(.cancelAction)
                    Button("\(preview.recipient.title)로 검토 보내기") { Task { await model.sendReview(preview.id) } }
                        .buttonStyle(.borderedProminent).disabled(model.checkingReview)
                }
            }.padding(20).frame(minWidth: 580, idealWidth: 680, minHeight: 380, idealHeight: 520)
        }
    }
}

private struct CodexApprovalPanel: View {
    @ObservedObject var session: CodexSession
    @State private var answers: [String: String] = [:]
    @State private var error: String?

    var body: some View {
        if let request = session.requests.first {
            VStack(alignment: .leading, spacing: 8) {
                Divider()
                Text("승인·입력 대기 · \(session.requests.count)개").font(.headline)
                ScrollView {
                    Text(verbatim: request.detail).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }.frame(maxHeight: 150)
                ForEach(request.questions) { question in
                    Text(verbatim: question.text).font(.callout)
                    if question.secret {
                        SecureField("답변", text: binding(question.id))
                    } else {
                        TextField("답변", text: binding(question.id))
                    }
                    HStack {
                        ForEach(question.options, id: \.self) { option in
                            Button(option) { answers[question.id] = option }.buttonStyle(.bordered)
                        }
                    }
                }
                if let error { Text(error).font(.caption).foregroundStyle(.red) }
                HStack {
                    Button("거절") { respond(request.id, allow: false) }
                    Spacer()
                    Button(request.questions.isEmpty ? "이 요청 허용" : "답변 보내기") { respond(request.id, allow: true) }
                        .buttonStyle(.borderedProminent).disabled(!request.canAllow)
                }
            }.padding(12).background(.quaternary)
                .onChange(of: request.id) { _, _ in answers = [:]; error = nil }
        }
    }
    private func binding(_ id: String) -> Binding<String> { Binding(get: { answers[id] ?? "" }, set: { answers[id] = $0 }) }
    private func respond(_ id: String, allow: Bool) {
        do { try session.respond(id: id, allow: allow, answers: answers); answers = [:]; error = nil }
        catch { self.error = error.localizedDescription }
    }
}

private struct RuntimeApprovalPanel: View {
    @ObservedObject var model: AgentWorkspaceModel
    @State private var answers: [String: String] = [:]
    @State private var sending = false
    var body: some View {
        if let approval = model.runtimeApprovals.first {
            VStack(alignment: .leading, spacing: 8) {
                Divider()
                Text("승인·입력 대기 · \(model.runtimeApprovals.count)개").font(.headline)
                ScrollView { Text(verbatim: approval.detail).font(.system(.caption, design: .monospaced)).textSelection(.enabled) }.frame(maxHeight: 150)
                ForEach(approval.questions) { question in
                    Text(verbatim: question.text)
                    let binding = Binding(get: { answers[question.id] ?? "" }, set: { answers[question.id] = $0 })
                    if question.secret { SecureField("답변", text: binding) } else { TextField("답변", text: binding) }
                    HStack { ForEach(question.options, id: \.self) { option in Button(option) { answers[question.id] = option } } }
                }
                HStack {
                    Button("거절") { respond(approval, allow: false) }
                    Spacer()
                    Button(approval.questions.isEmpty ? "이 요청 허용" : "답변 보내기") { respond(approval, allow: true) }.disabled(!approval.canAllow)
                }.disabled(sending)
            }.padding(12).background(.quaternary)
                .onChange(of: approval.id) { _, _ in answers = [:] }
        }
    }
    private func respond(_ approval: RuntimeApproval, allow: Bool) {
        sending = true
        let submitted = allow ? answers : [:]; answers = [:]
        Task { await model.answerRuntimeApproval(approval, allow: allow, answers: submitted); sending = false }
    }
}
