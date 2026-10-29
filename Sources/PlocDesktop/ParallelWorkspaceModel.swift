import Combine
import Foundation
import PlocCore
import PlocRuntime
import PlocRuntimeProtocol

enum ParallelLane: String, CaseIterable, Identifiable {
    case codex, claude, integration
    var id: String { rawValue }
    var title: String { switch self { case .codex: "Codex 작업"; case .claude: "Claude 작업"; case .integration: "통합 검토" } }
}

@MainActor final class ParallelWorkspaceModel: ObservableObject {
    @Published private(set) var groups: [ParallelWorktreeGroup] = []
    @Published var selectedGroupID: UUID?
    @Published var selectedLane: ParallelLane = .codex
    @Published var repositoryPath = ""
    @Published var codexGoal = ""
    @Published var claudeGoal = ""
    @Published var reviewProvider: AgentProvider = .codex
    @Published var cliPaths: [AgentProvider: String] = [:]
    @Published private(set) var isBusy = false
    @Published private(set) var errorMessage: String?
    var selectedGroup: ParallelWorktreeGroup? { groups.first { $0.id == selectedGroupID } }
    private let executionDisabledReason: String?
    private let directory: URL
    private let lockDirectory: URL
    private let runtimeConfiguration: RuntimeSyntheticWorkspace?
    private var runtimeEngine: RuntimeParallelEngine?
    private var runtimeFacade: RuntimeOperationsHost?
    private var runtimeClient: RuntimeWorkspaceClient?
    @Published private(set) var runtimeReceiptCommandID: UUID?
    private let manager: ParallelWorktreeManager
    private var loaded = false
    private var healthy = false
    private var quitRequested = false
    private var runtimes: [UUID: LaneRuntime] = [:]
    private var confirmations: [UUID: [ParallelLane: ParallelWorktreeSource]] = [:]
    private var subscriptions: [AnyCancellable] = []
    @Published private var validations: [UUID: Task<ParallelWorktreeGroup, Error>] = [:]
    private var integrationOperation: Task<ParallelWorktreeGroup, Error>?
    var canStopIntegration: Bool { integrationOperation != nil }
    func stopIntegration() { integrationOperation?.cancel() }
    private static let scopeInstruction = "\n\n작업 범위: 현재 격리 worktree 안에서만 작업하세요. 형제 작업과 원본 checkout을 변경하거나 Git commit·branch·worktree 공통 metadata를 변경하지 마세요. 통합과 다른 작업의 결과는 앱에서 별도로 처리합니다."

    private struct LaneRuntime {
        var models: [ParallelLane: AgentWorkspaceModel]
        var integrationPath: String?
    }

    var hasActiveRun: Bool { isBusy || !validations.isEmpty || allModels.contains { $0.hasActiveRun } }
    var storageAvailable: Bool { loaded && healthy }
    var canRebuildIntegration: Bool {
        guard integrationOperationBlockReason == nil, let group = selectedGroup, group.snapshots.count == 2,
              [.needsReview, .conflicted, .attention].contains(group.state) else { return false }
        return true
    }
    var integrationOperationBlockReason: String? {
        if !storageAvailable { return "병렬 작업 기록을 먼저 복구하세요." }
        if quitRequested { return "앱 종료를 준비하고 있습니다. 새 통합 작업을 시작하지 않습니다." }
        if hasActiveRun { return "진행 중인 실행·작업 공간 확인이 끝나야 통합·검토·복구할 수 있습니다." }
        guard let group = selectedGroup else { return "병렬 작업을 먼저 선택하세요." }
        if group.snapshots.contains(where: { $0.source.contentUnavailable == true }) { return "출처 원문이 삭제되어 이 근거로 통합·검토를 계속할 수 없습니다." }
        if anyOldProcess(group.id) { return "이전 CLI 프로세스가 남아 있거나 신원을 확인할 수 없습니다. 해당 작업의 종료 여부와 현재 변경을 먼저 확인하세요." }
        return nil
    }
    var integrationReviewBlockReason: String? {
        if let reason = integrationOperationBlockReason { return reason }
        guard let group = selectedGroup, group.state == .needsReview, group.integrationPath != nil,
              let child = model(for: .integration) else { return "두 결과를 통합하고 검토 공간을 먼저 준비하세요." }
        if let reason = child.executionBlockReason { return reason }
        return nil
    }
    func executionBlockReason(for lane: ParallelLane) -> String? {
        if !storageAvailable { return "병렬 작업 기록을 확인한 뒤 실행할 수 있습니다." }
        if isBusy || !validations.isEmpty { return "작업 공간 확인·통합 처리가 끝날 때까지 기다려 주세요." }
        guard let group = selectedGroup else { return "병렬 작업을 먼저 선택하세요." }
        guard let child = model(for: lane), scopeIsValid(child, lane: lane, group: group) else {
            return "이 작업의 기록과 공간 연결을 먼저 복구하세요."
        }
        if hasOldProcess(child) { return "이 작업의 이전 CLI 프로세스가 남아 있거나 신원을 확인할 수 없습니다. 실행 상태와 종료 여부를 먼저 확인하세요." }
        if !canExecute(lane) {
            return lane == .integration ? "두 결과를 통합하고 공간 연결을 확인한 뒤 검토할 수 있습니다." : "통합 근거가 고정됐거나 공간 복구가 필요해 이 작업의 추가 실행을 차단했습니다."
        }
        return nil
    }
    var integrationBlockReason: String? {
        if !storageAvailable { return "병렬 작업 기록을 먼저 복구하세요." }
        if hasActiveRun { return "두 실행의 종료와 작업 공간 확인이 끝나야 통합할 수 있습니다." }
        guard let group = selectedGroup else { return "병렬 작업을 선택하세요." }
        if anyOldProcess(group.id) { return "이전 CLI 프로세스가 남아 있거나 신원을 확인할 수 없습니다. 종료 여부를 먼저 확인하세요." }
        let pending = [ParallelLane.codex, .claude].filter { !isLaneConfirmed($0) }.map(\.title)
        return pending.isEmpty ? nil : pending.joined(separator: ", ") + "의 응답·현재 변경을 확인하세요."
    }
    var canCreate: Bool { storageAvailable && !hasActiveRun && !quitRequested }
    private var allModels: [AgentWorkspaceModel] { runtimes.values.flatMap { Array($0.models.values) } }

    init(directory: URL? = nil, lockDirectory: URL? = nil, executionDisabledReason: String? = nil, runtimeConfiguration: RuntimeSyntheticWorkspace? = nil, runtimeEngine: RuntimeParallelEngine? = nil, runtimeClient: RuntimeWorkspaceClient? = nil, runtimeFacade: RuntimeOperationsHost? = nil) {
        self.runtimeEngine = runtimeEngine
        self.runtimeClient = runtimeClient; self.runtimeFacade = runtimeFacade
        self.runtimeConfiguration = runtimeConfiguration
        self.executionDisabledReason = executionDisabledReason
        let directory = directory ?? AgentWorkspaceModel.storageDirectory().appendingPathComponent("ParallelTasks")
        let locks = lockDirectory ?? FileManager.default.temporaryDirectory.appendingPathComponent("PlocDesktopWorkspaceLocks", isDirectory: true)
        self.directory = directory; self.lockDirectory = locks
        manager = ParallelWorktreeManager(directory: directory, lockDirectory: locks)
    }

    func model(for lane: ParallelLane) -> AgentWorkspaceModel? {
        guard let id = selectedGroupID else { return nil }
        return runtimes[id]?.models[lane]
    }

    func loadPreviousIntegrationReviews(groupID: UUID, path: String) async throws -> [AgentTask] {
        guard let group = groups.first(where: { $0.id == groupID }), group.previousIntegrationPaths.contains(path) else {
            throw failure("이 병렬 작업에 보존된 이전 통합 경로가 아닙니다.")
        }
        let storage = directory.appendingPathComponent("sessions/\(groupID.uuidString.lowercased())/reviews/")
            .appendingPathComponent(URL(fileURLWithPath: path).lastPathComponent)
        // Read saved evidence only: no workspace validation, lease, save or CLI launch.
        let tasks: [AgentTask]
        if let runtimeClient, let index = group.previousIntegrationPaths.firstIndex(of: path) {
            tasks = try await runtimeClient.scoped(.previousIntegration(groupID: groupID, index: index)).state().tasks
        }
        else { tasks = try await AgentTaskStore(directory: storage).load() }
        guard tasks.allSatisfy({ task in
            RuntimePath.canonical(URL(fileURLWithPath: task.workspace)) == path && task.runs.allSatisfy { $0.effectivePurpose == .review }
        }) else { throw failure("이전 검토 기록의 출처가 보존된 통합 공간과 다릅니다. 파일을 보존했습니다.") }
        return tasks
    }

    func canExecute(_ lane: ParallelLane) -> Bool {
        guard storageAvailable, let group = selectedGroup, let child = model(for: lane), scopeIsValid(child, lane: lane, group: group) else { return false }
        return lane == .integration ? group.state == .needsReview : group.state == .ready
    }

    func load() async {
        if let executionDisabledReason { errorMessage = executionDisabledReason; healthy = false; return }
        guard !hasActiveRun else { return }
        isBusy = true
        defer { isBusy = false }
        do {
            if let runtimeConfiguration, runtimeEngine == nil, runtimeClient == nil {
                runtimeEngine = try await runtimeConfiguration.openParallel(legacyDirectory: directory, lockDirectory: lockDirectory)
            }
            if runtimeClient == nil, let runtimeEngine {
                let facade = RuntimeOperationsHost(parallel: runtimeEngine, repositories: [:])
                runtimeFacade = facade; runtimeClient = RuntimeWorkspaceClient(host: facade)
            }
            let restored = try await loadGroups()
            groups = restored
            for group in restored { try await install(group) }
            if !restored.contains(where: { $0.id == selectedGroupID }) { selectedGroupID = restored.last?.id }
            repositoryPath = selectedGroup?.repository ?? repositoryPath
            loaded = true; healthy = true; errorMessage = nil
        } catch {
            healthy = false
            errorMessage = "병렬 작업 기록을 읽지 못했습니다. 파일을 보존하고 새 실행을 차단했습니다. " + error.localizedDescription
        }
    }

    func beginNewGroup() {
        guard !hasActiveRun else { return }
        if let group = selectedGroup {
            repositoryPath = group.repository
            codexGoal = group.state == .attention ? group.codexGoal : ""
            claudeGoal = group.state == .attention ? group.claudeGoal : ""
        }
        selectedGroupID = nil; selectedLane = .codex; errorMessage = nil
    }

    func createAndStart() async {
        guard canCreate else { return }
        isBusy = true; errorMessage = nil
        defer { isBusy = false }
        do {
            guard repositoryPath.hasPrefix("/") else { throw failure("Git 프로젝트의 절대 경로를 선택하세요.") }
            guard [codexGoal, claudeGoal].allSatisfy({ ($0 + Self.scopeInstruction).utf8.count <= 16_384 }) else {
                throw failure("각 목표와 앱의 격리 범위 지시는 합쳐서 16 KiB 이내여야 합니다. 목표를 줄여 주세요.")
            }
            let group: ParallelWorktreeGroup
            if let runtimeFacade {
                let id = try await runtimeFacade.registerRepository(URL(fileURLWithPath: repositoryPath))
                group = try await runtimeMutation(.create(repositoryID: id, codexGoal: codexGoal, claudeGoal: claudeGoal))
            }
            else { group = try await manager.create(repository: URL(fileURLWithPath: repositoryPath), codexGoal: codexGoal, claudeGoal: claudeGoal) }
            replace(group); selectedGroupID = group.id; selectedLane = .codex
            try await install(group)
            guard !quitRequested else { return }
            guard let codex = model(for: .codex), let claude = model(for: .claude) else { throw failure("격리 실행 모델을 준비하지 못했습니다.") }
            configure(codex, group: group, lane: .codex)
            configure(claude, group: group, lane: .claude)
            if runtimeClient != nil {
                // Each explicit start takes a fresh scope. A stale command is shown for manual retry.
                await codex.startNewTask(); await claude.startNewTask()
                errorMessage = [codex.errorMessage, claude.errorMessage].compactMap { $0 }.joined(separator: "\n")
                if errorMessage?.isEmpty == true { errorMessage = nil }
            } else {
                let first = Task { @MainActor in await codex.startNewTask() }
                let second = Task { @MainActor in await claude.startNewTask() }
                await first.value; await second.value
            }
        } catch { await operationFailed(error) }
    }

    func retryLane(_ lane: ParallelLane) async {
        guard !isBusy, !quitRequested, lane != .integration, let group = selectedGroup, canExecute(lane), let child = model(for: lane) else { return }
        guard !child.hasActiveRun, !hasOldProcess(child) else { errorMessage = "이 작업의 기존 CLI 상태를 먼저 확인하세요."; return }
        isBusy = true; defer { isBusy = false }
        confirmations[group.id]?[lane] = nil
        await child.saveReportingError()
        configure(child, group: group, lane: lane)
        if child.canStart { await child.startNewTask() }
    }

    func confirmLane(_ lane: ParallelLane) async {
        guard !isBusy, lane != .integration, canExecute(lane), let group = selectedGroup, let child = model(for: lane) else { return }
        isBusy = true; defer { isBusy = false }
        do {
            let validated = try await validatedGroup(group.id)
            guard validated.state == .ready else { throw failure("격리 공간의 연결을 먼저 복구하세요.") }
            let pair = try sourceRun(child)
            let current = try await WorkspaceReview.capture(directory: URL(fileURLWithPath: path(for: lane, in: validated)!))
            guard !current.truncated else { throw failure("현재 변경 수집이 잘렸습니다. 범위를 줄인 뒤 확인하세요.") }
            let response = pair.run.assistantResponse.flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0 } ?? pair.run.output
            guard !response.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw failure("참고할 실행 응답이 없습니다. CLI와 현재 변경을 먼저 확인하세요.") }
            if let runtimeClient {
                _ = try await runtimeClient.performParallel(.confirm(groupID: group.id, lane: lane == .codex ? .codex : .claude, taskID: pair.task.id, runID: pair.run.id))
            }
            confirmations[group.id, default: [:]][lane] = ParallelWorktreeSource(taskID: pair.task.id, runID: pair.run.id,
                provider: lane == .codex ? .codex : .claude, response: runtimeClient == nil ? response : "",
                expectedFingerprint: current.fingerprint, responseHash: AgentHandoff.hash(response))
            errorMessage = nil
        } catch {
            runtimeReceiptCommandID = (error as? RuntimeWorkspaceCommandFailure)?.commandID
            errorMessage = error.localizedDescription
        }
    }

    func isLaneConfirmed(_ lane: ParallelLane) -> Bool {
        guard let group = selectedGroup, let child = model(for: lane), !child.hasActiveRun,
              let source = confirmations[group.id]?[lane], let pair = try? sourceRun(child) else { return false }
        return pair.run.outputContentUnavailable != true && source.taskID == pair.task.id && source.runID == pair.run.id
    }

    func integrate() async {
        guard storageAvailable, !hasActiveRun, let group = selectedGroup else { return }
        guard isLaneConfirmed(.codex), isLaneConfirmed(.claude), let sources = confirmations[group.id] else {
            errorMessage = "두 작업의 현재 응답과 Git 변경을 먼저 확인하세요."; return
        }
        await mutate {
            if self.runtimeClient != nil { return try await self.runtimeMutation(.integrate(groupID: group.id)) }
            return try await self.manager.integrate(groupID: group.id, sources: [sources[.codex]!, sources[.claude]!])
        }
    }

    func rebuildIntegration() async {
        guard canRebuildIntegration, let group = selectedGroup else { return }
        await mutate {
            if self.runtimeClient != nil { return try await self.runtimeMutation(.rebuild(groupID: group.id)) }
            return try await self.manager.rebuildIntegration(groupID: group.id)
        }
    }

    func continueIntegration() async {
        guard storageAvailable, !hasActiveRun, let group = selectedGroup, !anyOldProcess(group.id) else { return }
        await mutate {
            if self.runtimeClient != nil { return try await self.runtimeMutation(.continueIntegration(groupID: group.id)) }
            return try await self.manager.continueIntegration(groupID: group.id)
        }
    }

    func startIntegrationReview() async {
        if let reason = integrationReviewBlockReason { errorMessage = reason; return }
        guard let group = selectedGroup, let path = group.integrationPath, let child = model(for: .integration) else { return }
        isBusy = true; defer { isBusy = false }
        do {
            let validated = try await validatedGroup(group.id)
            guard validated.state == .needsReview else { throw failure("통합 공간의 연결을 먼저 복구하세요.") }
            guard scopeIsValid(child, lane: .integration, group: group) else { throw failure("통합 검토 기록의 작업 공간이 다릅니다.") }
            let current = try await WorkspaceReview.capture(directory: URL(fileURLWithPath: path))
            guard !current.truncated, let expected = group.integrationFingerprint, expected == current.fingerprint else {
                throw failure("통합 후 변경되었거나 결과 수집이 불완전합니다. 보존된 스냅샷으로 새 통합 공간을 만든 뒤 검토하세요.")
            }
            let prompt = try integrationPrompt(group, current: current)
            guard !quitRequested else { return }
            child.workspacePath = path; child.provider = reviewProvider
            child.goal = "두 격리 작업의 통합 변경을 읽기 전용으로 검토"
            applyCLIPaths(child)
            selectedLane = .integration
            await child.startNewTask(purpose: .review, contextPrompt: prompt)
            errorMessage = child.errorMessage
        } catch { errorMessage = error.localizedDescription }
    }

    private func mutate(_ operation: @escaping @MainActor () async throws -> ParallelWorktreeGroup) async {
        isBusy = true; errorMessage = nil
        let task = Task { @MainActor in try await operation() }
        integrationOperation = task
        defer { integrationOperation = nil; isBusy = false }
        do {
            let group = try await task.value
            replace(group); try await install(group)
        // Recovery runs outside the cancelled operation so healthy groups are not marked uncertain.
        } catch { await operationFailed(error) }
    }

    private func operationFailed(_ error: Error) async {
        errorMessage = error.localizedDescription
        do {
            groups = try await loadGroups()
            for group in groups { try await install(group) }
            if selectedGroupID == nil { selectedGroupID = groups.last?.id }
        } catch {
            healthy = false
            errorMessage = (errorMessage ?? "") + "\n복구 기록을 읽지 못했습니다. 새 실행을 차단했습니다. " + error.localizedDescription
        }
    }

    private func replace(_ group: ParallelWorktreeGroup) {
        if let i = groups.firstIndex(where: { $0.id == group.id }) { groups[i] = group }
        else { groups.append(group) }
    }

    private func install(_ group: ParallelWorktreeGroup) async throws {
        var runtime = runtimes[group.id] ?? LaneRuntime(models: [:], integrationPath: nil)
        for lane in ParallelLane.allCases {
            guard let path = path(for: lane, in: group) else { continue }
            if lane == .integration, runtime.integrationPath != path { runtime.models[.integration] = nil }
            if runtime.models[lane] == nil {
                let suffix = lane == .integration ? "reviews/" + URL(fileURLWithPath: path).lastPathComponent : lane.rawValue
                let storage = directory.appendingPathComponent("sessions/\(group.id.uuidString.lowercased())/" + suffix)
                let route = RuntimeWorkspaceRoute.lane(groupID: group.id, lane: lane == .codex ? .codex : lane == .claude ? .claude : .integration)
                let client = await runtimeClient?.scoped(route)
                let repositoryID = try await runtimeFacade?.registerRepository(URL(fileURLWithPath: group.repository))
                let child = AgentWorkspaceModel(directory: storage, lockDirectory: lockDirectory, runtimeConfiguration: runtimeConfiguration,
                    runtimeClient: client, runtimeRepositoryID: repositoryID)
                await child.load()
                child.workspacePath = path; child.provider = lane == .claude ? .claude : .codex
                applyCLIPaths(child)
                child.workspaceValidator = { [weak self] directory in
                    guard let self else { throw CancellationError() }
                    let current = try await self.validatedGroup(group.id)
                    guard current.state == (lane == .integration ? .needsReview : .ready),
                          let expected = self.path(for: lane, in: current), RuntimePath.canonical(directory) == expected else {
                        throw self.failure("격리 공간의 상태·Git 연결이 바뀌었습니다. 이전 경로를 보존했으며 새 실행을 차단했습니다.")
                    }
                }
                subscriptions.append(child.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() })
                child.onRuntimeOutputPurged = { [weak self] id in
                    guard let self else { return }
                    for index in self.groups.indices { self.groups[index].removeRuntimeOutput(runID: id) }
                    self.confirmations = self.confirmations.mapValues { $0.filter { $0.value.runID != id } }
                }
                runtime.models[lane] = child
            }
            if lane == .integration { runtime.integrationPath = path }
        }
        runtimes[group.id] = runtime
    }

    private func configure(_ child: AgentWorkspaceModel, group: ParallelWorktreeGroup, lane: ParallelLane) {
        child.workspacePath = path(for: lane, in: group)!
        child.provider = lane == .codex ? .codex : .claude
        child.goal = (lane == .codex ? group.codexGoal : group.claudeGoal) + Self.scopeInstruction
        applyCLIPaths(child)
    }

    private func applyCLIPaths(_ child: AgentWorkspaceModel) {
        for (provider, path) in cliPaths { child.cliPaths[provider] = path }
    }

    private func runtimeMutation(_ mutation: RuntimeParallelMutation) async throws -> ParallelWorktreeGroup {
        guard let runtimeClient else { throw RuntimeFailure.notReady }
        var acceptedCommandID: UUID?
        do {
            let receipt = try await runtimeClient.performParallel(mutation)
            acceptedCommandID = receipt.commandID
            guard let group = try await runtimeClient.state().groups.first(where: { $0.id == receipt.groupID }) else { throw RuntimeFailure.notFound }
            return group
        } catch {
            runtimeReceiptCommandID = (error as? RuntimeWorkspaceCommandFailure)?.commandID ?? acceptedCommandID
            throw error
        }
    }
    func queryRuntimeReceipt() async {
        guard let runtimeClient, let id = runtimeReceiptCommandID else { return }
        do {
            let receipt = try await runtimeClient.host.queryReceipt(id)
            groups = try await loadGroups()
            errorMessage = "명령 접수 상태: " + receipt.delivery.rawValue + " · 재전송하지 않았습니다."
        } catch { errorMessage = "명령 접수를 확인하지 못했습니다. 재전송하지 않았습니다. " + error.localizedDescription }
    }
    private func loadGroups() async throws -> [ParallelWorktreeGroup] {
        if let runtimeClient {
            let state = try await runtimeClient.state()
            guard state.healthy, state.error == nil else { healthy = false; throw RuntimeFailure.storageBlocked }
            return state.groups
        }
        return try await manager.load()
    }
    private func validatedGroup(_ id: UUID) async throws -> ParallelWorktreeGroup {
        guard integrationOperation == nil else { throw failure("통합 변경을 적용하고 있습니다. 완료 또는 중단 후 현재 변경을 확인하세요.") }
        if let pending = validations[id] { return try await pending.value }
        let task = Task { @MainActor in
            let refreshed: [ParallelWorktreeGroup]
            do { refreshed = try await self.loadGroups() }
            catch { self.healthy = false; throw error }
            self.groups = refreshed
            guard let group = refreshed.first(where: { $0.id == id }) else { throw self.failure("병렬 작업의 관리 기록이 없습니다.") }
            return group
        }
        validations[id] = task
        defer { validations[id] = nil }
        return try await task.value
    }

    private func path(for lane: ParallelLane, in group: ParallelWorktreeGroup) -> String? {
        switch lane { case .codex: group.codexPath; case .claude: group.claudePath; case .integration: group.integrationPath }
    }

    private func scopeIsValid(_ child: AgentWorkspaceModel, lane: ParallelLane, group: ParallelWorktreeGroup) -> Bool {
        guard let expected = path(for: lane, in: group) else { return false }
        return child.tasks.allSatisfy { RuntimePath.canonical(URL(fileURLWithPath: $0.workspace)) == expected }
    }

    private func sourceRun(_ child: AgentWorkspaceModel) throws -> (task: AgentTask, run: AgentRun) {
        guard !child.hasActiveRun, !hasOldProcess(child), child.canStart,
              let task = child.tasks.first, child.selectedTaskID == task.id,
              let run = task.runs.last(where: { $0.effectivePurpose != .review }), !run.state.isActive, run.state != .unknown else {
            throw failure("최근 구현 실행의 응답과 현재 변경을 먼저 확인하세요. 실행 중·결과 미확인·이전 PID가 있는 작업은 통합하지 않습니다.")
        }
        return (task, run)
    }

    private func hasOldProcess(_ child: AgentWorkspaceModel) -> Bool {
        child.tasks.flatMap(\.runs).contains { $0.hasUnresolvedProcess }
    }

    private func anyOldProcess(_ id: UUID) -> Bool {
        runtimes[id]?.models.values.contains { hasOldProcess($0) } ?? false
    }

    private func integrationPrompt(_ group: ParallelWorktreeGroup, current: WorkspaceReview) throws -> String {
        try ParallelIntegrationReview.prompt(group: group, current: current)
    }

    func prepareToQuit() async -> Bool {
        quitRequested = true
        stopIntegration()
        var safe = true
        for child in allModels { if !(await child.prepareToQuit()) { safe = false } }
        for _ in 0..<500 where isBusy || !validations.isEmpty { try? await Task.sleep(for: .milliseconds(20)) }
        // Creation may have installed children while the first pass was awaiting.
        for child in allModels { if !(await child.prepareToQuit()) { safe = false } }
        if let runtimeEngine {
            let drained = await runtimeEngine.shutdown()
            if !isBusy && validations.isEmpty { quitRequested = false }
            // Children are detached projections; their cached active IDs are not drain evidence.
            return safe && drained && !isBusy && validations.isEmpty && (healthy || !loaded)
        }
        if !isBusy && validations.isEmpty { quitRequested = false }
        return safe && !hasActiveRun && (healthy || !loaded)
    }

    private func failure(_ text: String) -> AgentRuntimeError { .message(text) }
}
