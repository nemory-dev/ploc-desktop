import AppKit
import PlocCore
import SwiftUI

struct ParallelWorkspaceView: View {
    @ObservedObject var model: ParallelWorkspaceModel
    @State private var previousReview: PreviousIntegrationReviewRequest?

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Picker("병렬 작업 기록", selection: $model.selectedGroupID) {
                    Text("새 병렬 작업").tag(nil as UUID?)
                    ForEach(model.groups) { group in
                        Text("\(URL(fileURLWithPath: group.repository).lastPathComponent) · \(group.codexGoal)")
                            .lineLimit(1).tag(Optional(group.id))
                    }
                }.frame(maxWidth: 620).disabled(model.isBusy || model.hasActiveRun)
                Spacer()
                if model.isBusy { ProgressView().controlSize(.small) }
                if model.canStopIntegration {
                    Button("통합 중단") { model.stopIntegration() }
                }
                Button("새 병렬 작업") { model.beginNewGroup() }
                    .disabled(model.isBusy || model.hasActiveRun)
            }.padding(12)
            if let error = model.errorMessage {
                HStack(alignment: .top) {
                    Image(systemName: "exclamationmark.triangle").foregroundStyle(.orange)
                    Text(verbatim: error).textSelection(.enabled)
                    Spacer()
                    if model.runtimeReceiptCommandID != nil {
                        Button("명령 접수 확인") { Task { await model.queryRuntimeReceipt() } }
                    }
                    if !model.storageAvailable {
                        Button("기록 다시 읽기") { Task { await model.load() } }
                            .disabled(model.isBusy || model.hasActiveRun)
                    }
                }.font(.callout).padding(12).background(.quaternary)
            }
            Divider()
            if let group = model.selectedGroup {
                groupWorkspace(group)
            } else {
                newGroup
            }
        }.frame(minWidth: 1100, minHeight: 740)
            .sheet(item: $previousReview) { request in
                PreviousIntegrationReviewView(model: model, request: request)
            }
    }

    private var newGroup: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("같은 기준에서 두 작업을 나누세요").font(.title2)
                Text("미커밋 변경이 없는 Git 프로젝트에서 Codex와 Claude의 격리 공간을 만듭니다. 각 목표는 해당 CLI에 전달됩니다.")
                    .foregroundStyle(.secondary)
                Text("서로 다른 목표 두 개를 나누세요. 같은 목표의 대안 중 승자를 고르는 기능은 아닙니다.")
                    .font(.callout).foregroundStyle(.secondary)
                HStack {
                    TextField("Git 프로젝트 폴더", text: $model.repositoryPath)
                        .textFieldStyle(.roundedBorder)
                    Button("폴더 선택") { chooseRepository() }
                }
                HStack(alignment: .top, spacing: 20) {
                    goalEditor("Codex 목표", text: $model.codexGoal)
                    goalEditor("Claude Code 목표", text: $model.claudeGoal)
                }
                Text("각 CLI의 승인·입력·중단은 해당 작업 화면에서 처리합니다. worktree는 파일 작업 공간을 나누며 Git 공통 정보와 OS 권한은 공유합니다.")
                    .font(.callout).foregroundStyle(.secondary)
                Button("격리하고 병렬 시작") { Task { await model.createAndStart() } }
                    .buttonStyle(.borderedProminent)
                    .disabled(!model.canCreate || model.repositoryPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        || model.codexGoal.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        || model.claudeGoal.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .keyboardShortcut(.return, modifiers: .command)
                Text("결과는 각 작업에서 확인한 뒤 새 통합 공간에 적용합니다. 원본 프로젝트에 자동 merge하거나 commit하지 않습니다.")
                    .font(.caption).foregroundStyle(.secondary)
            }.padding(28).disabled(model.isBusy || model.hasActiveRun)
        }
    }

    private func goalEditor(_ title: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.headline)
            TextEditor(text: text).padding(6).frame(minHeight: 140, maxHeight: 240)
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(.separator))
                .accessibilityLabel(title)
        }
    }

    private func groupWorkspace(_ group: ParallelWorktreeGroup) -> some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 9) {
                HStack {
                    Text(URL(fileURLWithPath: group.repository).lastPathComponent).font(.headline)
                    Text(group.state.title).font(.callout).foregroundStyle(.secondary)
                    Spacer()
                }
                DisclosureGroup("기준 커밋과 작업 공간") {
                    VStack(alignment: .leading, spacing: 4) {
                        pathLine("원본", group.repository)
                        pathLine("기준", group.baseRevision)
                        pathLine("Codex", group.codexPath)
                        pathLine("Claude", group.claudePath)
                        if let path = group.integrationPath { pathLine("통합", path) }
                        ForEach(group.previousIntegrationPaths, id: \.self) { path in
                            HStack {
                                pathLine("이전 통합 공간 · 보존됨", path)
                                Button("검토 기록 보기") { previousReview = PreviousIntegrationReviewRequest(groupID: group.id, path: path) }
                            }
                        }
                    }.padding(.top, 4)
                }.font(.caption)
                if !group.notice.isEmpty {
                    Text(verbatim: group.notice).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                }
                integrationActions(group)
                HStack(spacing: 8) {
                    ForEach(ParallelLane.allCases) { lane in
                        if let child = model.model(for: lane) {
                            ParallelLaneButton(model: child, lane: lane, selected: model.selectedLane == lane) {
                                model.selectedLane = lane
                            }
                        } else {
                            Button { model.selectedLane = lane } label: {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(lane.title).font(.headline)
                                    Text("실행 기록 없음").font(.caption).foregroundStyle(.secondary)
                                }.frame(maxWidth: .infinity, alignment: .leading).padding(5)
                            }.buttonStyle(.bordered).tint(model.selectedLane == lane ? .accentColor : .secondary)
                        }
                    }
                }
            }.padding(12)
            Divider()
            if let child = model.model(for: model.selectedLane) {
                ParallelLaneWorkspace(model: child, coordinator: model, lane: model.selectedLane)
                    .id("\(group.id.uuidString)-\(model.selectedLane.rawValue)")
            } else {
                missingLane
            }
        }
    }

    private func pathLine(_ title: String, _ value: String) -> some View {
        Text(verbatim: "\(title): \(value)").textSelection(.enabled)
    }

    @ViewBuilder private func integrationActions(_ group: ParallelWorktreeGroup) -> some View {
        if group.state == .conflicted {
            VStack(alignment: .leading, spacing: 6) {
                Text("통합 공간의 충돌 파일을 편집하고 git add로 표시한 뒤 계속하세요.").font(.callout)
                if let path = group.integrationPath { pathLine("충돌 해결 위치", path).font(.caption) }
                ScrollView {
                    VStack(alignment: .leading, spacing: 3) {
                        ForEach(group.conflicts, id: \.self) { file in
                            Text(verbatim: file).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }.frame(maxHeight: 80)
                HStack {
                    Button("해결 확인 후 계속") { Task { await model.continueIntegration() } }
                        .disabled(model.integrationOperationBlockReason != nil)
                    if group.snapshots.count == 2 {
                        Button("새 통합 공간으로 다시 구성") { Task { await model.rebuildIntegration() } }
                            .disabled(!model.canRebuildIntegration)
                    }
                }.disabled(!model.storageAvailable || model.isBusy || model.hasActiveRun)
                if let reason = model.integrationOperationBlockReason {
                    Text(reason).font(.caption).foregroundStyle(.secondary)
                }
            }
        } else if group.state == .needsReview {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Picker("통합 검토 CLI", selection: $model.reviewProvider) {
                        ForEach(AgentProvider.allCases, id: \.self) { Text($0.title).tag($0) }
                    }.frame(maxWidth: 260)
                    Button("통합 결과 읽기 전용 검토") { Task { await model.startIntegrationReview() } }
                        .buttonStyle(.borderedProminent)
                        .disabled(model.integrationReviewBlockReason != nil)
                    Button("이전 결과 보존하고 다시 구성") { Task { await model.rebuildIntegration() } }
                        .disabled(!model.canRebuildIntegration)
                    Spacer()
                }.disabled(!model.storageAvailable || model.isBusy || model.hasActiveRun)
                Text("통합 변경 생성됨 · 테스트는 별도 확인. 다시 구성하면 원래 두 patch를 새 공간에 적용합니다. 이전 수정본과 검토 기록은 보존하며 ‘기준 커밋과 작업 공간’에서 다시 볼 수 있습니다.")
                    .font(.caption).foregroundStyle(.secondary)
                if let reason = model.integrationReviewBlockReason {
                    Text(reason).font(.caption).foregroundStyle(.secondary)
                }
            }
        } else if group.state == .attention, group.snapshots.count == 2 {
            HStack {
                Button("새 통합 공간으로 다시 구성") { Task { await model.rebuildIntegration() } }
                    .disabled(!model.canRebuildIntegration)
                Text("이전 통합 공간과 저장된 patch를 보존합니다.").font(.caption).foregroundStyle(.secondary)
            }
            if let reason = model.integrationOperationBlockReason {
                Text(reason).font(.caption).foregroundStyle(.secondary)
            }
        } else if group.state == .attention {
            VStack(alignment: .leading, spacing: 6) {
                Text("격리 준비 또는 통합 근거가 완전하지 않습니다. 기존 공간을 보존하고 같은 원본·목표로 새 병렬 작업을 만드세요.")
                    .font(.caption).foregroundStyle(.secondary)
                Button("원본과 목표를 복원해 새 병렬 작업") { model.beginNewGroup() }
                    .disabled(!model.storageAvailable || model.isBusy || model.hasActiveRun)
            }
        } else if group.state == .ready {
            HStack {
                Text("각 작업의 현재 결과를 확인하면 통합할 수 있습니다.").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("확인한 두 작업의 변경 합치기") { Task { await model.integrate() } }
                    .buttonStyle(.borderedProminent)
                    .disabled(!model.storageAvailable || model.isBusy || model.hasActiveRun || !model.isLaneConfirmed(.codex) || !model.isLaneConfirmed(.claude))
            }
            if let reason = model.integrationBlockReason {
                Text(reason).font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private var missingLane: some View {
        VStack(spacing: 12) {
            ContentUnavailableView(model.selectedLane == .integration ? "통합 검토 기록이 없습니다" : "실행 공간을 불러오지 못했습니다",
                systemImage: "terminal", description: Text(model.selectedLane == .integration
                    ? "두 결과를 확인하고 통합한 뒤 위에서 검토 CLI를 선택하세요."
                    : "오류와 작업 공간 경로를 확인한 뒤 이 작업만 재시도하세요."))
            if model.selectedLane != .integration {
                Button("이 작업 시작 재시도") { Task { await model.retryLane(model.selectedLane) } }
                    .disabled(!model.canExecute(model.selectedLane) || model.isBusy || model.hasActiveRun)
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func chooseRepository() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.message = "병렬 작업의 기준이 될 Git 프로젝트를 선택하세요."
        if panel.runModal() == .OK, let url = panel.url { model.repositoryPath = url.path }
    }
}

private struct PreviousIntegrationReviewRequest: Identifiable {
    let groupID: UUID
    let path: String
    var id: String { groupID.uuidString + path }
}

private struct PreviousIntegrationReviewView: View {
    @ObservedObject var model: ParallelWorkspaceModel
    let request: PreviousIntegrationReviewRequest
    @Environment(\.dismiss) private var dismiss
    @State private var tasks: [AgentTask] = []
    @State private var selectedRunID: UUID?
    @State private var loaded = false
    @State private var errorMessage: String?
    private var runs: [AgentRun] { tasks.flatMap(\.runs) }
    private var selectedRun: AgentRun? { runs.first { $0.id == selectedRunID } ?? runs.last }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("이전 통합 검토 · 읽기 전용").font(.title2)
                Spacer()
                Button("닫기") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            Text(verbatim: request.path).font(.caption).textSelection(.enabled)
            Text("재구성 전의 응답과 저장된 변경입니다. 현재 통합 검토와 분리해 보존하며 여기서 CLI를 실행하거나 기록을 수정하지 않습니다.")
                .font(.callout).foregroundStyle(.secondary)
            if let errorMessage {
                Text(verbatim: "이전 검토 기록을 읽지 못했습니다. 파일을 보존했습니다. " + errorMessage)
                    .foregroundStyle(.orange).textSelection(.enabled)
            } else if !loaded {
                ProgressView("이전 검토 기록 읽는 중")
            } else if let run = selectedRun {
                Picker("이전 검토 실행", selection: Binding(get: { run.id }, set: { selectedRunID = $0 })) {
                    ForEach(runs) { item in
                        Text("\(item.provider.title) · \(item.startedAt.formatted()) · \(item.state.title)").tag(item.id)
                    }
                }
                RunOutputView(run: run)
                DisclosureGroup("당시 저장된 Git 변경") {
                    if let snapshot = run.after {
                        Text(snapshot.capturedAt.formatted()).font(.caption)
                        ScrollView([.horizontal, .vertical]) {
                            Text(verbatim: snapshot.status + "\n" + snapshot.diff)
                                .font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                        }.frame(maxHeight: 180)
                    } else { Text("저장된 종료 시점 변경이 없습니다.").font(.caption) }
                }
            } else { Text("이 공간에 저장된 검토 실행이 없습니다.").foregroundStyle(.secondary) }
            Spacer(minLength: 0)
        }.padding(20).frame(minWidth: 720, idealWidth: 900, minHeight: 560, idealHeight: 680)
            .task(id: request.id) {
                loaded = false; tasks = []; selectedRunID = nil; errorMessage = nil
                do {
                    tasks = try await model.loadPreviousIntegrationReviews(groupID: request.groupID, path: request.path)
                } catch { errorMessage = error.localizedDescription }
                loaded = true
            }
    }
}

private struct ParallelLaneButton: View {
    @ObservedObject var model: AgentWorkspaceModel
    let lane: ParallelLane
    let selected: Bool
    let select: () -> Void

    var body: some View {
        Button(action: select) {
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text(lane.title).font(.headline)
                    if model.hasActiveRun { ProgressView().controlSize(.mini) }
                }
                Text(status)
                    .font(.caption).foregroundStyle(.secondary)
            }.frame(maxWidth: .infinity, alignment: .leading).padding(5)
        }.buttonStyle(.bordered).tint(selected ? .accentColor : .secondary)
    }

    private var status: String {
        let active = model.tasks.lazy.flatMap(\.runs).first { $0.id == model.activeRunID }
        if model.storageIssue != nil { return "기록 복구 필요" }
        return (active ?? model.selectedRun).map { model.guidance(for: $0).title } ?? (model.errorMessage == nil ? "실행 기록 없음" : "오류 확인 필요")
    }
}

private struct ParallelLaneWorkspace: View {
    @ObservedObject var model: AgentWorkspaceModel
    @ObservedObject var coordinator: ParallelWorkspaceModel
    let lane: ParallelLane

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(lane.title).font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("CLI 위치 선택…") { model.chooseCLI() }
                    .disabled(coordinator.isBusy || model.hasActiveRun)
            }.padding(.horizontal, 12).padding(.vertical, 6)
            if lane != .integration {
                HStack {
                    Text(coordinator.isLaneConfirmed(lane) ? "현재 결과 확인됨 · 변경되면 다시 확인하세요" : "응답과 Git 변경을 검토한 뒤 현재 결과를 확인하세요")
                        .font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    if model.selectedTask == nil {
                        Button("이 작업 시작 재시도") { Task { await coordinator.retryLane(lane) } }
                            .disabled(!coordinator.canExecute(lane) || coordinator.isBusy || model.hasActiveRun)
                    } else if model.selectedRun?.state == .failed {
                        Button("새 실행으로 다시 시도") { Task { await coordinator.retryLane(lane) } }
                            .disabled(!coordinator.canExecute(lane) || coordinator.isBusy || model.hasActiveRun)
                    } else {
                        Button("현재 결과 확인") { Task { await coordinator.confirmLane(lane) } }
                            .disabled(!coordinator.canExecute(lane) || coordinator.isBusy || !model.canStart || model.selectedRun == nil || model.selectedRun?.state == .unknown)
                    }
                }.padding(.horizontal, 12).padding(.vertical, 8)
                Divider()
            }
            TaskWorkspaceView(model: model, allowsNewTasks: false, allowsHandoff: lane != .integration,
                allowsExecution: coordinator.executionBlockReason(for: lane) == nil,
                executionRestriction: coordinator.executionBlockReason(for: lane))
        }
    }
}
