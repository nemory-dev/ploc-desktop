import AppKit
import PlocCore
import PlocRuntime
import PlocRuntimeProtocol
import SwiftUI

struct NewTaskProjectChoice: Equatable {
    let draft: String
    let viewed: String
}

/// Compare distinct paths, so several tasks in one repository share the same short label.
enum TaskProjectLabels {
    static func make(_ paths: [String]) -> [String: String] {
        let components = Dictionary(uniqueKeysWithValues: Set(paths).map { ($0, ($0 as NSString).pathComponents) })
        var labels = [String: String]()
        var remaining = Array(components.keys)
        var depth = 1
        while !remaining.isEmpty {
            let groups = Dictionary(grouping: remaining) { path in
                guard let parts = components[path], depth < parts.count else { return path }
                return parts.suffix(depth).joined(separator: "/")
            }
            remaining = []
            for (label, group) in groups {
                if group.count == 1 { labels[group[0]] = label }
                else { remaining.append(contentsOf: group) }
            }
            depth += 1
        }
        return labels
    }
}

struct ReviewHandoffPreview {
    let id = UUID()
    let taskID: UUID
    let workspace: String
    let goal: String
    let sourceProvider: AgentProvider
    let sourceSessionID: String?
    let recipient: AgentProvider
    let context: ContextRecord
    let runIDs: [UUID]
    let runStates: [AgentRunState]

    func matches(_ other: Self) -> Bool {
        taskID == other.taskID && sourceSessionID == other.sourceSessionID && recipient == other.recipient &&
            runIDs == other.runIDs && runStates == other.runStates &&
            context.sourceRunID == other.context.sourceRunID &&
            context.sourceOutputHash == other.context.sourceOutputHash && context.sourceResponseHash == other.context.sourceResponseHash &&
            context.workspaceFingerprint == other.context.workspaceFingerprint && context.prompt.utf8.elementsEqual(other.context.prompt.utf8)
    }
}

@MainActor
final class AgentWorkspaceModel: ObservableObject {
    @Published private(set) var tasks: [AgentTask] = []
    @Published var selectedTaskID: UUID? {
        didSet {
            guard selectedTaskID != oldValue else { return }
            if selectedTaskID == nil, experienceReturnDestination == nil {
                inheritedProject = tasks.first { $0.id == oldValue }.map {
                    NewTaskProjectChoice(draft: workspacePath, viewed: $0.workspace)
                }
            }
            resetSelectionInput()
            if selectedTask?.runs.contains(where: { $0.id == selectedRunID }) != true { selectedRunID = nil }
        }
    }
    @Published var selectedRunID: UUID? {
        didSet { if selectedRunID != oldValue { resetSelectionInput() } }
    }
    @Published var showExperience = false
    @Published var workspacePath = "" {
        didSet {
            guard workspacePath != oldValue else { return }
            rootLookupID = UUID()
            experienceRoot = nil
            folderCheckFailure = nil
            if inputError == .folder { errorMessage = nil }
        }
    }
    @Published private var inheritedProject: NewTaskProjectChoice?
    @Published var goal = ""
    @Published var provider: AgentProvider = .codex {
        didSet { if oldValue != provider { refreshDraftCLI() } }
    }
    @Published private(set) var reviewPreview: ReviewHandoffPreview?
    @Published private(set) var reviewPreviewChanged = false
    @Published private(set) var checkingReview = false
    private var reviewGeneration = UUID()
    @Published var followUp = ""
    @Published var reviewFeedback = ""
    @Published var reviewResponseConfirmed = false
    @Published var excludedExperienceIDs: Set<UUID> = []
    @Published private var experienceReturnDestination: ExperienceReturnDestination?
    @Published private var experienceRoot: (input: String, root: String)?
    @Published private var folderCheckFailure: String?
    private var rootLookupID = UUID()
    private enum InputError { case folder, cli }
    private var inputError: InputError?
    @Published private(set) var errorMessage: String? {
        didSet { inputError = nil }
    }
    @Published private(set) var storageIssue: WorkspaceStorageIssue?
    private var storageWriteErrorMessage: String?
    private var storageWriteFailureDescription: String?
    @Published private(set) var isPreparing = false
    @Published private(set) var isFinishing = false
    @Published private(set) var isRefreshingReview = false
    @Published private(set) var activeRunID: UUID?
    @Published private(set) var codex: CodexSession?
    @Published private(set) var terminal: ClaudeTerminalSession?
    @Published private(set) var terminalRunID: UUID?
    @Published var cliPaths: [AgentProvider: String] = [:] {
        didSet { refreshDraftCLI() }
    }
    @Published private(set) var draftCLIPath: String?
    var workspaceValidator: ((URL) async throws -> Void)?
    let supportedActions: Set<WorkspaceAction>
    let pinnedWorkspace: String?
    var isConnectedWorkspace: Bool { pinnedWorkspace != nil }
    let runtimeConfiguration: RuntimeSyntheticWorkspace?
    private let runtimeLaunchError: String?
    private var runtimeEngine: RuntimeWorkspaceEngine?
    private var runtimeFacade: RuntimeOperationsHost?
    private var runtimeClient: RuntimeWorkspaceClient?
    private var runtimeRepositoryID: UUID?
    @Published private(set) var runtimeReceiptCommandID: UUID?
    var usesRuntime: Bool { runtimeConfiguration != nil || runtimeClient != nil }
    private var runtimeObservation: Task<Void, Never>?
    @Published private(set) var runtimeApprovals: [RuntimeApproval] = []
    @Published private(set) var runtimeOutputStatuses: [UUID: RuntimeOutputStatus] = [:]
    var onRuntimeOutputPurged: ((UUID) -> Void)?
    @Published private(set) var runtimeTerminal: RuntimeTerminalProjection?
    private var runtimeTerminalLease: RuntimeTerminalLease?
    private var runtimeInputSequence: UInt64 = 0
    private var runtimeInputPendingLease: UUID?
    private var runtimeAttachmentGeneration = UUID()
    private var runtimeEventCursor: UInt64 = 0
    private var runtimeOutputCursor: UInt64 = 0
    private var runtimeOutputBytes: [UUID: Data] = [:]
    private var runtimeRefreshTask: Task<Void, Error>?
    private let store: AgentTaskStore
    let recordFileURL: URL
    private let lockDirectory: URL
    private var storageLease: WorkspaceLease?
    private var lease: WorkspaceLease?
    private var loaded = false
    private var storageHealthy = false
    private var saveTask: Task<Void, Never>?
    private var stopping = false

    private func loadRuntime() async {
        do {
            if runtimeClient == nil {
                if runtimeEngine == nil, let runtimeConfiguration { runtimeEngine = try await runtimeConfiguration.open(legacyDirectory: await store.directory, lockDirectory: lockDirectory) }
                guard let runtimeEngine else { throw RuntimeFailure.notReady }
                let facade = RuntimeOperationsHost(workspace: runtimeEngine, repositories: [:])
                runtimeFacade = facade; runtimeClient = RuntimeWorkspaceClient(host: facade)
            }
            try await refreshRuntime()
            loaded = true
            selectedTaskID = tasks.first?.id; workspacePath = pinnedWorkspace ?? tasks.first?.workspace ?? ""
            observeRuntime()
        } catch {
            storageHealthy = false; storageIssue = .read
            errorMessage = "엔진 기록을 읽지 못했습니다. 기존 원본을 보존했습니다. " + error.localizedDescription
        }
    }
    private func observeRuntime() {
        runtimeObservation?.cancel()
        runtimeObservation = Task { [weak self] in
            while !Task.isCancelled {
                guard self != nil else { return }
                do { try await self?.refreshRuntime() }
                catch { self?.storageHealthy = false; self?.errorMessage = "엔진 연결 미확인 · 명령을 재전송하지 않습니다. " + error.localizedDescription; return }
                do { try await Task.sleep(for: .milliseconds(50)) } catch { return }
            }
        }
    }
    func detachRuntimeProjection() async {
        runtimeObservation?.cancel(); runtimeObservation = nil
        await detachRuntimeTerminal()
    }
    func reconnectRuntimeProjection() async throws { try await refreshRuntime(); observeRuntime() }
    func refreshRuntime() async throws {
        // Observation and explicit actions can refresh together. Each caller needs a complete,
        // fresh projection, not an early return while another caller is still reading output.
        while let pending = runtimeRefreshTask {
            _ = await pending.result
            try Task.checkCancellation()
        }
        try Task.checkCancellation()
        guard let runtimeClient else { throw RuntimeFailure.notReady }
        let refresh = Task {
            defer { runtimeRefreshTask = nil }
            try await readRuntimeProjection(runtimeClient)
        }
        runtimeRefreshTask = refresh
        try await withTaskCancellationHandler {
            try await refresh.value
        } onCancel: {
            refresh.cancel()
        }
    }
    private func readRuntimeProjection(_ runtimeClient: RuntimeWorkspaceClient) async throws {
        let state: RuntimeClientWorkspaceState
        do { state = try await runtimeClient.state() }
        catch RuntimeFailure.staleRevision where loaded { return } // A concurrent commit invalidates the entire partial read.
        let outputStatuses = Dictionary(uniqueKeysWithValues: state.snapshot.runs.compactMap { run in run.outputStatus.map { (run.id, $0) } })
        let approvals = (state.snapshot.approvals ?? []).filter { $0.state == .pending }
        for (id, status) in outputStatuses where status.coverage == .purged { runtimeOutputBytes.removeValue(forKey: id) }
        let newlyPurged = outputStatuses.filter { $0.value.coverage == .purged && runtimeOutputStatuses[$0.key]?.coverage != .purged }
        if !newlyPurged.isEmpty {
            // A known erasure must revoke displayed copies even if subsequent event reads fail.
            tasks = state.tasks; activeRunID = state.activeRunID
            runtimeOutputStatuses = outputStatuses
            runtimeApprovals.removeAll { newlyPurged[$0.scope.runID] != nil }
            for id in newlyPurged.keys { onRuntimeOutputPurged?(id) }
        }
        try await refreshRuntimeOutput(runtimeClient.host, runID: state.activeRunID, through: state.snapshot.eventSequence)
        try Task.checkCancellation()
        // Keep the per-refresh page budget; a pending approval waits for the next read if needed.
        guard approvals.isEmpty || runtimeOutputCursor >= state.snapshot.eventSequence else { return }
        // Publish approval controls only after their preceding output has been read. No await
        // separates the task/output/approval updates. Except for erasure, failed reads keep the prior projection.
        tasks = state.tasks; activeRunID = state.activeRunID
        if let id = activeRunID, let bytes = runtimeOutputBytes[id] {
            update(id) { $0.output = String(decoding: bytes, as: UTF8.self) }
        }
        runtimeOutputBytes = runtimeOutputBytes.filter { $0.key == activeRunID }
        runtimeOutputStatuses = outputStatuses
        for approval in approvals {
            update(approval.scope.runID) { $0.state = .awaitingApproval }
        }
        runtimeApprovals = approvals
        storageHealthy = state.healthy && state.error == nil
        storageIssue = storageHealthy ? nil : .write
        if let error = state.error { errorMessage = error; storageHealthy = false }
        if let terminal = runtimeTerminal {
            var more = true
            while more {
                let page = try await runtimeClient.host.events(after: runtimeEventCursor)
                guard runtimeTerminal === terminal else { return }
                for event in page.events { try terminal.apply(event, replay: !terminal.inputEnabled) }
                runtimeEventCursor = page.nextSequence; more = page.hasMore
            }
            if runtimeTerminal === terminal, activeRunID != terminal.runID { await detachRuntimeTerminal() }
        }
    }
    private func refreshRuntimeOutput(_ engine: any RuntimeHost, runID: UUID?, through sequence: UInt64) async throws {
        // Bounded UI cache only. Raw durable bytes and the authoritative final output remain in the engine.
        for _ in 0..<4 {
            guard runtimeOutputCursor < sequence else { break }
            let page = try await engine.events(after: runtimeOutputCursor)
            for event in page.events where event.sequence <= sequence && event.runID == runID {
                if event.outputCoverage == .purged { runtimeOutputBytes.removeValue(forKey: event.runID) }
                guard let bytes = event.bytes else { continue }
                runtimeOutputBytes[event.runID, default: Data()].append(bytes)
                if let count = runtimeOutputBytes[event.runID]?.count, count > 1_048_576 {
                    runtimeOutputBytes[event.runID]?.removeFirst(count - 1_048_576)
                }
            }
            // A newer run can start while the event request is suspended. Leave its bytes unread.
            runtimeOutputCursor = min(page.nextSequence, sequence)
            if !page.hasMore { break }
        }
    }
    private func performRuntime(_ operation: (RuntimeWorkspaceClient) async throws -> RuntimeReceipt) async {
        guard let runtimeClient else { return }
        isPreparing = true; errorMessage = nil
        defer { isPreparing = false }
        do {
            if let validator = workspaceValidator { try await validator(URL(fileURLWithPath: selectedTask?.workspace ?? workspacePath)) }
            let receipt = try await operation(runtimeClient)
            let id = receipt.runID
            activeRunID = id; selectedTaskID = receipt.taskID; selectedRunID = id
            try await refreshRuntime()
            followUp = ""; reviewFeedback = ""; reviewResponseConfirmed = false
        } catch { runtimeFailed(error) }
    }
    private func runtimeFailed(_ error: Error, prefix: String = "명령 결과 미확인 · 자동 재전송하지 않습니다. ") {
        let commandFailure = error as? RuntimeWorkspaceCommandFailure
        if (commandFailure?.failure ?? error as? RuntimeFailure) == .staleRevision {
            runtimeReceiptCommandID = nil
            errorMessage = "다른 실행이 기록을 갱신해 이 명령을 접수하지 않았습니다. 최신 기록을 확인한 뒤 다시 실행하세요."
        } else {
            runtimeReceiptCommandID = commandFailure?.commandID
            errorMessage = prefix + (commandFailure?.message ?? (error as? RuntimeFailure).map { String(describing: $0) } ?? error.localizedDescription)
        }
    }
    func queryRuntimeReceipt() async {
        guard let runtimeClient, let id = runtimeReceiptCommandID else { return }
        do {
            let receipt = try await runtimeClient.host.queryReceipt(id)
            try await refreshRuntime()
            errorMessage = "명령 접수 상태: " + receipt.delivery.rawValue + " · 재전송하지 않았습니다."
        } catch { errorMessage = "명령 접수를 확인하지 못했습니다. 재전송하지 않았습니다. " + error.localizedDescription }
    }
    func purgeRuntimeOutput(runID: UUID) async {
        guard supportedActions.contains(.purge) else { return }
        guard let runtimeClient else { return }
        do {
            _ = try await runtimeClient.control(.purgeRunOutput, runID: runID)
            runtimeOutputBytes.removeValue(forKey: runID)
            if runtimeTerminal?.runID == runID { await detachRuntimeTerminal() }
            try await refreshRuntime()
            let state = try await runtimeClient.state()
            if state.healthy, state.error == nil { storageHealthy = true; storageIssue = nil; errorMessage = nil }
        } catch { runtimeFailed(error, prefix: "터미널 원문을 삭제하지 못했습니다. ") }
    }
    func answerRuntimeApproval(_ approval: RuntimeApproval, allow: Bool, answers: [String: String]) async {
        guard supportedActions.contains(.respond) else { return }
        guard let runtimeClient else { return }
        do {
            _ = try await runtimeClient.control(.answerApproval, runID: approval.scope.runID,
                answer: .init(approvalID: approval.id, scope: approval.scope, allow: allow, answers: answers))
            try await refreshRuntime()
        }
        catch { runtimeFailed(error, prefix: "승인 전달 미확인 · 자동 재전송하지 않습니다. ") }
    }
    func attachRuntimeTerminal() async {
        guard supportedActions.contains(.terminal) else { return }
        guard let runtimeClient, let run = selectedRun, run.provider == .claude, run.id == activeRunID,
              run.state == .running, runtimeTerminal == nil else { return }
        let attachment = UUID(); runtimeAttachmentGeneration = attachment
        do {
            let projection = RuntimeTerminalProjection(runID: run.id)
            runtimeTerminal = projection; runtimeEventCursor = 0
            try await refreshRuntime() // All durable bytes are replayed without sending device responses.
            let lease = try await runtimeClient.host.attachTerminal(runID: run.id)
            guard runtimeAttachmentGeneration == attachment, runtimeTerminal === projection else {
                try await runtimeClient.host.releaseTerminal(leaseID: lease.leaseID)
                return
            }
            runtimeTerminalLease = lease; runtimeInputSequence = 0
            projection.onInput = { [weak self] data in Task { await self?.sendRuntimeTerminal(expectedLeaseID: lease.leaseID, bytes: data) } }
            projection.onDeviceResponse = { [weak self] data in Task { await self?.sendRuntimeTerminal(expectedLeaseID: lease.leaseID, bytes: data) } }
            projection.onResize = { [weak self] size in Task { await self?.sendRuntimeTerminal(expectedLeaseID: lease.leaseID, size: size) } }
            projection.inputEnabled = true
        } catch {
            guard runtimeAttachmentGeneration == attachment else { return }
            await detachRuntimeTerminal(); errorMessage = "터미널 입력권을 얻지 못했습니다. " + error.localizedDescription
        }
    }
    func detachRuntimeTerminal() async {
        runtimeAttachmentGeneration = UUID()
        runtimeTerminal?.inputEnabled = false
        let lease = runtimeTerminalLease
        runtimeTerminalLease = nil; runtimeTerminal = nil; runtimeInputPendingLease = nil
        if let lease, let runtimeClient { try? await runtimeClient.host.releaseTerminal(leaseID: lease.leaseID) }
    }
    private func sendRuntimeTerminal(expectedLeaseID: UUID, bytes: Data? = nil, size: RuntimeTerminalSize? = nil) async {
        guard let lease = runtimeTerminalLease, lease.leaseID == expectedLeaseID else { return }
        guard let runtimeClient, let terminal = runtimeTerminal, terminal.inputEnabled else { return }
        guard runtimeInputPendingLease == nil else {
            await detachRuntimeTerminal()
            errorMessage = "입력 처리 중 추가 입력을 받았습니다. 터미널을 다시 연결하세요. 재전송하지 않습니다."
            return
        }
        runtimeInputPendingLease = lease.leaseID
        defer { if runtimeInputPendingLease == lease.leaseID { runtimeInputPendingLease = nil } }
        do {
            runtimeInputSequence += 1
            let receipt = try await runtimeClient.control(bytes == nil ? .terminalResize : .terminalInput, runID: terminal.runID,
                input: .init(leaseID: lease.leaseID, sequence: runtimeInputSequence, bytes: bytes, size: size))
            guard receipt.delivery == .written else { throw RuntimeFailure.connectionLost }
        } catch {
            guard runtimeTerminalLease?.leaseID == lease.leaseID else { return }
            await detachRuntimeTerminal()
            errorMessage = "터미널 입력 전달 미확인 · 재전송하지 않습니다. " + error.localizedDescription
        }
    }

    private struct ExperienceReturnDestination {
        let taskID: UUID?
        let runID: UUID?
        let workspacePath: String
        let goal: String
        let provider: AgentProvider
        let excludedExperienceIDs: Set<UUID>
        let followUp: String
        let reviewFeedback: String
        let reviewResponseConfirmed: Bool
    }

    var selectedTask: AgentTask? { tasks.first { $0.id == selectedTaskID } }
    var selectedRun: AgentRun? {
        selectedTask?.runs.first { $0.id == selectedRunID } ?? selectedTask?.runs.last
    }
    var hasActiveRun: Bool { activeRunID != nil || isPreparing || isFinishing || isRefreshingReview }
    var canStart: Bool { supportedActions.contains(.start) && loaded && storageHealthy && !hasActiveRun && !checkingReview }
    var goalByteLimit: Int { isConnectedWorkspace ? RuntimeSharedWorkspaceLimits.goalBytes : 131_072 }
    var goalInputIsValid: Bool { !goal.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && goal.utf8.count <= goalByteLimit && !goal.utf8.contains(0) }
    var canStartDraft: Bool {
        canStart && goalInputIsValid && newTaskProjectChoice == nil &&
            (usesRuntime || (draftFolderHint == nil && draftCLIPath != nil))
    }
    var workspaceBannerError: String? {
        // The form shows these errors beside the field with its recovery action.
        if selectedTask == nil, storageIssue == nil {
            if inputError == .folder, folderCheckFailure != nil { return nil }
            if inputError == .cli, draftCLIPath == nil { return nil }
        }
        return errorMessage
    }
    var draftFolderHint: String? {
        guard !usesRuntime else { return nil }
        if workspacePath.isEmpty { return "작업할 Git 프로젝트 폴더를 선택하세요." }
        if !workspacePath.hasPrefix("/") { return "전체 경로를 입력하거나 폴더를 선택하세요." }
        if let folderCheckFailure { return folderCheckFailure }
        return experienceRoot == nil ? "Git 프로젝트 확인 중…" : nil
    }
    var canRetryFolderCheck: Bool { folderCheckFailure != nil }

    private func folderIssue(at path: String) -> String? {
        var isDirectory: ObjCBool = false
        guard path.hasPrefix("/"), !path.utf8.contains(0),
              FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory), isDirectory.boolValue else {
            return "존재하는 Git 프로젝트 폴더를 선택하세요."
        }
        guard access(path, R_OK | X_OK) == 0 else {
            return "폴더 접근 권한을 확인하거나 다른 Git 프로젝트를 선택하세요."
        }
        return nil
    }

    func refreshDraftCLI() {
        guard !usesRuntime, runtimeLaunchError == nil else { return }
        if inputError == .cli { errorMessage = nil }
        // Inspect the executable only. The provider checks the subscription at launch.
        if let file = try? CLIConfiguration.executable(provider, override: cliPaths[provider]),
           (try? file.resolvingSymlinksInPath().resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true {
            draftCLIPath = file.path
        } else {
            draftCLIPath = nil
        }
    }
    var draftProjectPath: String? {
        guard workspacePath.hasPrefix("/") else { return nil }
        let input = RuntimePath.canonical(URL(fileURLWithPath: workspacePath))
        return experienceRoot?.input == input ? experienceRoot?.root : input
    }
    var newTaskProjectChoice: NewTaskProjectChoice? {
        guard !isConnectedWorkspace, selectedTaskID == nil, let inheritedProject,
              workspacePath == inheritedProject.draft, let draft = draftProjectPath,
              inheritedProject.viewed.hasPrefix("/"),
              draft != RuntimePath.canonical(URL(fileURLWithPath: inheritedProject.viewed)) else { return nil }
        return inheritedProject
    }
    func chooseNewTaskProject(_ choice: NewTaskProjectChoice, useViewed: Bool) {
        guard canStart, newTaskProjectChoice == choice else { return }
        if useViewed { workspacePath = choice.viewed }
        inheritedProject = nil
    }
    var executionBlockReason: String? {
        if storageIssue == .read { return "기록을 읽지 못해 실행을 차단했습니다. 기존 파일을 보존하고 기록 읽기만 재시도하세요." }
        if storageIssue == .write { return "기록 저장 실패로 실행을 차단했습니다. 저장만 재시도하며 CLI를 다시 실행하지 않습니다." }
        if !loaded { return "작업 기록을 준비하고 있습니다." }
        if checkingReview { return "검토 요청에 포함할 현재 Git 변경을 확인하고 있습니다." }
        if isPreparing { return "실행 준비가 끝날 때까지 기다리거나 중단하세요." }
        if isFinishing { return "프로세스 종료와 기록 저장을 확인하고 있습니다." }
        if isRefreshingReview { return "현재 Git 변경과 기록 저장을 확인하고 있습니다." }
        if hasActiveRun { return "진행 중인 실행을 종료한 뒤 검토·재개할 수 있습니다." }
        return nil
    }
    var selectedTaskProcessBlockReason: String? {
        guard selectedTask?.runs.contains(where: { $0.hasUnresolvedProcess && !($0.id == activeRunID && $0.state.isActive) }) == true else { return nil }
        return "이 작업의 이전 CLI 프로세스가 남아 있거나 신원을 확인할 수 없습니다. 실행 상태와 종료 여부를 먼저 확인하세요."
    }
    func refreshProcessStatus() { objectWillChange.send() }
    var reviewRefreshBlockReason: String? {
        if let reason = executionBlockReason { return reason }
        guard let task = selectedTask, let run = selectedRun else { return "변경을 확인할 실행을 선택하세요." }
        if task.runs.last?.id != run.id { return "과거 실행의 변경 근거를 보존합니다. 최신 실행에서 현재 변경을 확인하세요." }
        return nil
    }
    func guidance(for run: AgentRun, executionAllowed: Bool = true) -> WorkspaceGuidance {
        var observed = run
        if run.id == activeRunID {
            if isFinishing { observed.state = .stopping }
            else if isPreparing { observed.state = .preparing }
        }
        return WorkspaceGuidance(run: observed, connected: run.id == activeRunID,
                                 executionAllowed: executionAllowed && executionBlockReason == nil && selectedTaskProcessBlockReason == nil)
    }
    func showActiveRun() {
        guard let id = activeRunID, let task = tasks.first(where: { $0.runs.contains { $0.id == id } }) else { return }
        selectedTaskID = task.id; selectedRunID = id
    }
    var experienceReturnTitle: String? {
        guard let destination = experienceReturnDestination else { return nil }
        return destination.taskID == nil ? "입력으로 돌아가기" : "이전 작업으로 돌아가기"
    }
    var experienceCandidates: [ExperienceCandidate] {
        guard supportedActions.contains(.experience) else { return [] }
        guard let root = draftProjectPath else { return [] }
        return Array(ExperienceReuse.candidates(tasks: tasks, workspace: root, goal: goal).prefix(3))
    }

    func refreshExperienceSuggestions() async {
        guard !usesRuntime || supportedActions.contains(.experience) else { return }
        let id = UUID(); rootLookupID = id
        let path = workspacePath
        experienceRoot = nil
        folderCheckFailure = nil
        guard path.hasPrefix("/") else { return }
        if let issue = folderIssue(at: path) { folderCheckFailure = issue; return }
        let input = RuntimePath.canonical(URL(fileURLWithPath: path))
        do {
            let result = try await BoundedCommand.run(executable: URL(fileURLWithPath: "/usr/bin/git"),
                arguments: ["--no-optional-locks", "rev-parse", "--show-toplevel"], directory: URL(fileURLWithPath: input), timeout: 3, limit: 16_384)
            guard rootLookupID == id, !Task.isCancelled else { return }
            let root = result.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
            guard result.exitCode == 0, !result.truncated, root.hasPrefix("/") else {
                folderCheckFailure = "Git 저장소를 확인할 수 없습니다. 프로젝트 폴더와 접근 권한을 확인하세요."
                return
            }
            experienceRoot = (input, RuntimePath.canonical(URL(fileURLWithPath: root)))
            if inputError == .folder { errorMessage = nil }
        } catch {
            guard rootLookupID == id, !Task.isCancelled else { return }
            folderCheckFailure = "Git 프로젝트를 다시 확인하세요. " + error.localizedDescription
        }
    }

    init(directory: URL? = nil, lockDirectory: URL? = nil, runtimeConfiguration: RuntimeSyntheticWorkspace? = nil, runtimeLaunchError: String? = nil, runtimeEngine: RuntimeWorkspaceEngine? = nil,
         runtimeClient: RuntimeWorkspaceClient? = nil, runtimeRepositoryID: UUID? = nil,
         supportedActions: Set<WorkspaceAction> = WorkspaceAction.all, pinnedWorkspace: String? = nil) {
        self.supportedActions = supportedActions; self.pinnedWorkspace = pinnedWorkspace
        self.runtimeEngine = runtimeEngine
        self.runtimeClient = runtimeClient; self.runtimeRepositoryID = runtimeRepositoryID
        self.runtimeConfiguration = runtimeConfiguration
        self.runtimeLaunchError = runtimeLaunchError
        let storage = directory ?? Self.storageDirectory().appendingPathComponent("AgentTasks", isDirectory: true)
        store = AgentTaskStore(directory: storage)
        recordFileURL = storage.appendingPathComponent("tasks.json")
        self.lockDirectory = lockDirectory ?? FileManager.default.temporaryDirectory.appendingPathComponent("PlocDesktopWorkspaceLocks", isDirectory: true)
        for provider in AgentProvider.allCases where !CommandExecutionPolicy.isTesting {
            if let path = UserDefaults.standard.string(forKey: "m1.cli.\(provider.rawValue)") { cliPaths[provider] = path }
        }
    }

    static func storageDirectory() -> URL {
        let args = ProcessInfo.processInfo.arguments
        if let index = args.firstIndex(of: "--storage-directory"), index + 1 < args.count {
            return URL(fileURLWithPath: args[index + 1], isDirectory: true)
        }
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("PlocDesktop", isDirectory: true)
    }

    func load() async {
        guard !loaded else { return }
        if let runtimeLaunchError { storageIssue = .read; errorMessage = runtimeLaunchError; return }
        if usesRuntime { await loadRuntime(); return }
        refreshDraftCLI()
        do {
            if storageLease == nil {
                storageLease = try WorkspaceLease(directory: await store.directory, lockDirectory: lockDirectory)
            }
            tasks = try await store.load()
            loaded = true
            storageHealthy = true
            storageIssue = nil
            selectedTaskID = tasks.first?.id
            workspacePath = tasks.first?.workspace ?? ""
            errorMessage = nil
        } catch {
            storageHealthy = false
            storageIssue = .read
            errorMessage = "작업 기록을 읽지 못했습니다. 파일을 보존했으며 새 실행을 차단했습니다. " + error.localizedDescription
        }
    }

    func chooseFolder() {
        guard !isConnectedWorkspace else { return }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.message = "에이전트가 작업할 Git 프로젝트를 선택하세요."
        if panel.runModal() == .OK, let url = panel.url {
            let samePath = workspacePath == url.path
            workspacePath = url.path
            inheritedProject = nil
            if samePath { Task { await refreshExperienceSuggestions() } }
        }
    }

    func chooseCLI() {
        guard !isConnectedWorkspace else { return }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.message = "설치하고 로그인한 \(provider.title) 실행 파일을 선택하세요."
        if panel.runModal() == .OK, let url = panel.url {
            guard FileManager.default.isExecutableFile(atPath: url.path) else {
                errorMessage = "실행 가능한 CLI 파일을 선택하세요."
                inputError = .cli
                return
            }
            cliPaths[provider] = url.path
            UserDefaults.standard.set(url.path, forKey: "m1.cli.\(provider.rawValue)")
        }
    }

    func startNewTask(purpose: AgentRunPurpose = .implementation, contextPrompt: String? = nil,
                      displayedProjectPath: String? = nil) async {
        guard canStart, newTaskProjectChoice == nil else { return }
        if isConnectedWorkspace {
            guard provider == .codex, purpose == .implementation, contextPrompt == nil,
                  workspacePath == pinnedWorkspace, goalInputIsValid else {
                errorMessage = "연결 작업은 등록한 프로젝트의 새 Codex 실행만 지원합니다. 목표는 4 KiB 이내로 입력하세요."
                return
            }
        }
        if usesRuntime {
            await performRuntime { client in
                if purpose != .implementation {
                    guard purpose == .review, case .lane(_, .integration) = client.route else { throw RuntimeFailure.unsupported }
                }
                let repositoryID: UUID
                if let registered = self.runtimeRepositoryID { repositoryID = registered }
                else if let facade = self.runtimeFacade {
                    repositoryID = try await facade.registerRepository(URL(fileURLWithPath: self.workspacePath))
                } else { throw RuntimeFailure.invalidScope }
                return try await client.perform(.start(repositoryID: repositoryID, goal: self.goal,
                    provider: self.provider == .codex ? .codex : .claude, excluding: Array(self.excludedExperienceIDs).sorted { $0.uuidString < $1.uuidString }))
            }
            return
        }
        guard purpose != .fix, contextPrompt == nil || purpose == .review else {
            errorMessage = "수정은 원래 세션에서 시작하세요. 별도 맥락 요청은 읽기 전용 검토에서만 지원합니다."
            return
        }
        let prompt = goal.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !prompt.isEmpty, prompt.utf8.count <= 128 * 1_024 else { errorMessage = "작업 목표를 128 KiB 이내로 입력하세요."; return }
        if let issue = folderIssue(at: workspacePath) {
            folderCheckFailure = issue
            errorMessage = issue
            inputError = .folder
            return
        }
        isPreparing = true
        stopping = false
        errorMessage = nil
        let previewedCandidates = purpose == .review ? [] : experienceCandidates
        let excluded = excludedExperienceIDs
        let input = workspacePath, selectedProvider = provider
        let displayedCLI = draftCLIPath
        var checkingInput: InputError? = .folder
        do {
            let selected = URL(fileURLWithPath: RuntimePath.canonical(URL(fileURLWithPath: workspacePath)))
            let displayedRoot = displayedProjectPath ?? (experienceRoot?.input == selected.path ? experienceRoot?.root : nil)
            let preliminary = try await captureWorkspace(selected)
            if let displayedRoot, displayedRoot != preliminary.rootPath {
                // A late Git lookup or a moved repository must not silently redirect the visible target.
                if workspacePath == input {
                    rootLookupID = UUID()
                    experienceRoot = (selected.path, preliminary.rootPath)
                }
                throw AgentRuntimeError.message("표시한 폴더와 실제 Git 프로젝트가 다릅니다. 실행 폴더를 확인한 뒤 다시 시작하세요.")
            }
            let root = URL(fileURLWithPath: preliminary.rootPath)
            let acquired = try WorkspaceLease(directory: root, lockDirectory: lockDirectory)
            lease = acquired
            let before = try await captureWorkspace(root)
            guard !stopping else { throw CancellationError() }
            guard input == workspacePath, selectedProvider == provider, preliminary.rootPath == before.rootPath else {
                throw AgentRuntimeError.message("실행 대상이 변경되었습니다. 프로젝트와 CLI를 확인한 뒤 다시 시작하세요.")
            }
            checkingInput = .cli
            // A CLI may have moved since the form was displayed. Do not persist a phantom run.
            refreshDraftCLI()
            guard let draftCLIPath else {
                throw AgentRuntimeError.message("\(provider.title) 실행 파일을 찾을 수 없습니다. CLI 위치를 선택하세요.")
            }
            guard displayedCLI == nil || displayedCLI == draftCLIPath else {
                throw AgentRuntimeError.message("실행 파일 위치가 변경되었습니다. 경로를 확인한 뒤 다시 시작하세요.")
            }
            checkingInput = nil
            var task = AgentTask(workspace: before.rootPath, goal: prompt, provider: selectedProvider)
            task.runs[0].purpose = purpose
            task.runs[0].before = before
            let candidates = previewedCandidates.filter { candidate in
                tasks.contains { $0.id == candidate.use.sourceTaskID && RuntimePath.canonical(URL(fileURLWithPath: $0.workspace)) == before.rootPath }
            }
            let packet = try ExperienceReuse.packet(candidates: candidates, excluding: excluded)
            task.runs[0].experienceContext = packet
            let initialPrompt = (contextPrompt ?? prompt) + (packet.prompt.isEmpty ? "" : "\n\n" + packet.prompt) + "\n\n" + ExperienceLearning.responseInstruction
            guard initialPrompt.utf8.count <= 131_072 else { throw AgentRuntimeError.message("목표와 참고 경험이 128 KiB를 초과했습니다. 목표를 줄여 주세요.") }
            task.runs[0].initialPrompt = initialPrompt
            tasks.insert(task, at: 0)
            selectedTaskID = task.id
            selectedRunID = task.runs[0].id
            activeRunID = task.runs[0].id
            workspacePath = before.rootPath
            stopping = false
            try await persist()
            try await launch(taskID: task.id, runID: task.runs[0].id, resuming: false, prompt: initialPrompt,
                             executablePath: draftCLIPath)
        } catch {
            await launchFailed(error)
            if !(error is CancellationError) { inputError = checkingInput }
        }
        isPreparing = false
    }

    func resumeSelected() async {
        guard supportedActions.contains(.resume) else { return }
        if usesRuntime {
            guard canStart, let task = selectedTask, let run = selectedRun else { return }
            await performRuntime { try await $0.perform(.resume(taskID: task.id, runID: run.id, request: self.followUp)) }
            return
        }
        guard canStart, let task = selectedTask, let previous = selectedRun, let sessionID = previous.sessionID else { return }
        let prompt = followUp.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !prompt.isEmpty, prompt.utf8.count <= 128 * 1_024 else { errorMessage = "재개할 요청을 128 KiB 이내로 입력하세요. 이전 요청은 자동 재전송하지 않습니다."; return }
        if let reason = selectedTaskProcessBlockReason {
            errorMessage = reason
            return
        }
        isPreparing = true
        stopping = false
        errorMessage = nil
        do {
            let directory = URL(fileURLWithPath: RuntimePath.canonical(URL(fileURLWithPath: task.workspace)))
            lease = try WorkspaceLease(directory: directory, lockDirectory: lockDirectory)
            let before = try await captureWorkspace(directory)
            guard !stopping else { throw CancellationError() }
            guard before.rootPath == RuntimePath.canonical(URL(fileURLWithPath: task.workspace)) else {
                throw AgentRuntimeError.message("작업의 Git 프로젝트 경로가 변경되었습니다. 새 작업으로 시작하세요.")
            }
            var run = AgentRun(provider: previous.provider)
            run.sessionID = sessionID
            run.purpose = previous.purpose
            run.before = before
            if previous.effectivePurpose == .review, previous.context == nil {
                run.independentReviewContext = try AgentHandoff.independentReviewContinuation(task: task, source: previous, current: before, request: prompt)
            } else {
                run.context = try AgentHandoff.continuation(task: task, source: previous, current: before, request: prompt)
            }
            guard let index = tasks.firstIndex(where: { $0.id == task.id }) else { return }
            tasks[index].runs.append(run)
            selectedRunID = run.id
            activeRunID = run.id
            stopping = false
            try await persist()
            try await launch(taskID: task.id, runID: run.id, resuming: true, prompt: run.context?.prompt ?? run.independentReviewContext!.prompt)
            followUp = ""
        } catch { await launchFailed(error) }
        isPreparing = false
    }

    private func launch(taskID: UUID, runID: UUID, resuming: Bool, prompt: String, executablePath: String? = nil) async throws {
        guard let task = tasks.first(where: { $0.id == taskID }), let run = task.runs.first(where: { $0.id == runID }) else { return }
        let directory = URL(fileURLWithPath: task.workspace)
        let executable = try CLIConfiguration.executable(run.provider, override: executablePath ?? cliPaths[run.provider])
        var environment = CLIConfiguration.environment(directory: directory.path)
        // GUI launches have a narrow PATH. Keep the chosen CLI's runtime directory available.
        environment["PATH"] = executable.deletingLastPathComponent().path + ":" + (environment["PATH"] ?? "/usr/bin:/bin")
        if run.provider == .codex {
            terminal = nil
            terminalRunID = nil
            let session = CodexSession()
            codex = session
            session.onSession = { [weak self, weak session] id in
                guard let self, let session, self.activeRunID == runID, !self.stopping else { throw CancellationError() }
                self.update(runID) {
                    $0.sessionID = id; $0.processID = session.processID
                    $0.processIdentity = ProcessIdentity.capture(session.processID)
                }
                // Durable provider ID before sending a prompt: crash recovery never guesses --last.
                try await self.persist()
            }
            session.onOutput = { [weak self] text in self?.update(runID) { $0.appendOutput(text) }; self?.scheduleSave() }
            session.onAssistantText = { [weak self] text in self?.update(runID) { $0.appendAssistantResponse(text) } }
            session.onAssistantReset = { [weak self] in self?.update(runID) { $0.assistantResponse = "" } }
            session.onRequestsChanged = { [weak self] pending in
                guard let self, self.activeRunID == runID, !self.stopping, !self.isFinishing else { return }
                self.update(runID) { $0.state = pending ? .awaitingApproval : .running }
                self.scheduleSave()
            }
            session.onFinish = { [weak self] outcome in
                self?.update(runID) { $0.finish(outcome) }
                Task { await self?.finish(runID, outcome: nil) }
            }
            session.onFailure = { [weak self] message in
                guard let self, self.activeRunID == runID, !self.isFinishing else { return }
                self.update(runID) { $0.notice = message; $0.state = .unknown }
                Task { await self.finish(runID, outcome: nil) }
            }
            update(runID) { $0.state = .running }
            try await session.start(executable: executable, directory: directory, environment: environment,
                                    sessionID: resuming ? run.sessionID : nil, prompt: prompt, reviewing: run.effectivePurpose == .review)
        } else {
            codex = nil
            let auth = try await BoundedCommand.run(executable: executable, arguments: ["--settings", CLIConfiguration.claudeSettings(reviewing: true), "auth", "status", "--json"],
                                                    directory: directory, environment: environment, timeout: 15, limit: 16_384)
            guard auth.exitCode == 0, !auth.truncated else { throw AgentRuntimeError.message("Claude 구독 로그인 상태를 확인하지 못했습니다. 기존 터미널에서 claude auth status를 확인하세요.") }
            try CLIConfiguration.validateAuthentication(.claude, output: auth.stdout)
            guard activeRunID == runID, !stopping else { throw CancellationError() }
            let session = ClaudeTerminalSession()
            terminal = session
            terminalRunID = runID
            session.onExit = { [weak self] code in
                guard let self, self.activeRunID == runID, !self.isFinishing else { return }
                self.update(runID) { $0.notice = "CLI 종료 코드: \(code.map(String.init) ?? "확인 불가"). 목표 완료와 테스트 통과는 별도 확인이 필요합니다." }
                Task { await self.finish(runID, outcome: self.stopping ? .interrupted : code == 0 ? .completed : .failed) }
            }
            let arguments = CLIConfiguration.claudeArguments(sessionID: run.sessionID!, resuming: resuming, prompt: prompt, reviewing: run.effectivePurpose == .review)
            do {
                let file = try ClaudeResponseReader.file(workspace: directory.path, sessionID: run.sessionID!)
                let cursor = try ClaudeResponseReader.cursor(file: file, sessionID: run.sessionID!)
                update(runID) { $0.claudeResponseCursor = cursor }
            } catch { update(runID) { $0.experienceNotice = "경험 응답 수집 준비 실패: " + error.localizedDescription } }
            try await persist()
            let launch = run.effectivePurpose == .review
                ? try await ReviewSandbox.wrap(executable: executable, arguments: arguments, directory: directory)
                : RuntimeLaunch(executable: executable, arguments: arguments)
            try await session.start(executable: launch.executable, arguments: launch.arguments,
                              directory: directory, environment: environment)
            update(runID) {
                $0.state = .running; $0.processID = session.processID
                $0.processIdentity = session.processID.flatMap { ProcessIdentity.capture($0) }
                $0.notice = "CLI 안에서 승인·거절·추가 입력을 처리하세요. 작업 완료 여부는 결과를 검토해 확인합니다."
            }
            try await persist()
        }
    }

    func startReview() async {
        if usesRuntime { await runtimeHandoff(fixing: false); return }
        await prepareReview(confirming: nil)
    }

    func cancelReviewPreview() {
        reviewGeneration = UUID()
        reviewPreview = nil
        reviewPreviewChanged = false
    }

    func sendReview(_ previewID: UUID) async {
        guard !usesRuntime, reviewPreview?.id == previewID else { return }
        await prepareReview(confirming: previewID)
    }

    private func prepareReview(confirming previewID: UUID?) async {
        guard supportedActions.contains(.review), canStart, let task = selectedTask, let source = selectedRun else { return }
        if let reason = selectedTaskProcessBlockReason { cancelReviewPreview(); errorMessage = reason; return }
        let generation = reviewGeneration
        checkingReview = true; stopping = false; errorMessage = nil
        defer { checkingReview = false }
        do {
            let directory = URL(fileURLWithPath: RuntimePath.canonical(URL(fileURLWithPath: task.workspace)))
            let heldLease = try previewID.map { _ in try WorkspaceLease(directory: directory, lockDirectory: lockDirectory) }
            let current = try await captureWorkspace(directory)
            try Task.checkCancellation()
            guard generation == reviewGeneration, !stopping, let latest = selectedTask, latest.id == task.id,
                  let selected = selectedRun, selected.id == source.id else { return }
            guard selected.state != .failed else { throw AgentRuntimeError.message("실패한 실행의 결과를 먼저 확인하세요.") }
            let run = try AgentHandoff.review(task: latest, source: selected, current: current)
            guard let context = run.context else { throw AgentRuntimeError.message("검토 요청문을 구성하지 못했습니다.") }
            let fresh = ReviewHandoffPreview(taskID: latest.id, workspace: latest.workspace, goal: latest.goal,
                sourceProvider: selected.provider, sourceSessionID: selected.sessionID, recipient: run.provider,
                context: context, runIDs: latest.runs.map(\.id), runStates: latest.runs.map(\.state))
            guard let previewID, let shown = reviewPreview, shown.id == previewID, shown.matches(fresh) else {
                reviewPreviewChanged = previewID != nil
                reviewPreview = fresh
                return
            }
            cancelReviewPreview()
            lease = heldLease
            checkingReview = false
            isPreparing = true
            defer { isPreparing = false }
            do { try await launchHandoff(run, task: latest, resuming: false) }
            catch { await launchFailed(error) }
        } catch {
            guard generation == reviewGeneration else { return }
            cancelReviewPreview()
            errorMessage = error.localizedDescription
        }
    }

    private func runtimeHandoff(fixing: Bool) async {
        guard supportedActions.contains(fixing ? .fix : .review), canStart, let task = selectedTask, let run = selectedRun else { return }
        await performRuntime { try await $0.perform(fixing
            ? .fix(taskID: task.id, runID: run.id, feedback: self.reviewFeedback, confirmed: self.reviewResponseConfirmed)
            : .review(taskID: task.id, runID: run.id)) }
    }

    func startFix() async {
        if usesRuntime { await runtimeHandoff(fixing: true); return }
        guard supportedActions.contains(.fix), canStart, var task = selectedTask, var source = selectedRun else { return }
        if let reason = selectedTaskProcessBlockReason { errorMessage = reason; return }
        isPreparing = true; stopping = false; errorMessage = nil
        defer { isPreparing = false }
        do {
            let directory = URL(fileURLWithPath: RuntimePath.canonical(URL(fileURLWithPath: task.workspace)))
            lease = try WorkspaceLease(directory: directory, lockDirectory: lockDirectory)
            let current = try await captureWorkspace(directory)
            guard !stopping else { throw CancellationError() }
            if source.provider == .claude {
                guard reviewResponseConfirmed || source.userConfirmedReview == true else {
                    throw AgentRuntimeError.message("Claude의 검토 응답을 직접 확인한 뒤 ‘검토 응답을 확인했습니다’를 선택하세요. 신뢰/준비 화면만으로 수정하지 않습니다.")
                }
                source.userConfirmedReview = true
                if let sourceIndex = task.runs.firstIndex(where: { $0.id == source.id }) { task.runs[sourceIndex] = source }
            }
            let run = try AgentHandoff.fix(task: task, review: source, current: current, feedback: reviewFeedback)
            try await launchHandoff(run, task: task, resuming: true)
        } catch { await launchFailed(error) }
    }

    private func launchHandoff(_ run: AgentRun, task: AgentTask, resuming: Bool) async throws {
        guard let index = tasks.firstIndex(where: { $0.id == task.id }), let context = run.context else {
            throw AgentRuntimeError.message("작업 연결을 확인하지 못했습니다.")
        }
        var updated = task
        updated.runs.append(run)
        tasks[index] = updated
        selectedRunID = run.id
        activeRunID = run.id
        try await persist()
        try await launch(taskID: task.id, runID: run.id, resuming: resuming, prompt: context.prompt)
        reviewFeedback = ""
        reviewResponseConfirmed = false
    }

    func stop() async {
        guard supportedActions.contains(.interrupt) else { return }
        if let runtimeClient {
            guard let activeRunID else { return }
            do { _ = try await runtimeClient.control(.interruptRun, runID: activeRunID); try await refreshRuntime() }
            catch { runtimeFailed(error) }
            return
        }
        guard !isFinishing else { return }
        stopping = true
        guard let id = activeRunID else { return }
        update(id) { $0.requestStop() }
        scheduleSave()
        if let codex {
            do { try await codex.interrupt() }
            catch { update(id) { $0.notice = "중단 응답을 확인하지 못해 연결을 종료합니다. " + error.localizedDescription } }
            // turn completion may have already started finalization; otherwise close the host.
            if !isFinishing {
                update(id) { if $0.state == .stopping { $0.state = .unknown; $0.notice += "\n중단 완료 이벤트를 확인하지 못했습니다. 현재 변경을 먼저 검토하세요." } }
                await finish(id, outcome: nil)
            }
        } else { await finish(id, outcome: .interrupted) }
    }

    private func launchFailed(_ error: Error) async {
        if let id = activeRunID, !isFinishing {
            update(id) {
                $0.notice = error.localizedDescription
                if $0.state != .unknown { $0.state = error is CancellationError ? .interrupted : .failed }
            }
            await finish(id, outcome: nil)
        } else if activeRunID == nil { lease?.release(); lease = nil }
        errorMessage = error.localizedDescription
    }

    private func finish(_ id: UUID, outcome: AgentTurnOutcome?) async {
        guard activeRunID == id, !isFinishing else { return }
        isFinishing = true
        defer { isFinishing = false }
        let closed: Bool
        if let codex { closed = await codex.close() }
        else if let terminal { closed = await terminal.stop(); update(id) { $0.output = terminal.transcript } }
        else { closed = true }
        if let outcome { update(id) { $0.finish(outcome) } }
        if !closed {
            update(id) { $0.state = .unknown; $0.notice = "CLI 종료를 확인하지 못했습니다. 중단을 재시도하세요. 작업 공간 잠금을 유지합니다." }
            errorMessage = "CLI 종료 미확인 · 새 실행을 차단했습니다."
            await saveReportingError()
            return
        }
        update(id) { $0.processID = nil }
        if let run = tasks.flatMap(\.runs).first(where: { $0.id == id }), let cursor = run.claudeResponseCursor {
            let result = await Task.detached { Result { try ClaudeResponseReader.read(cursor) } }.value
            switch result {
            case .success(let response): update(id) { $0.assistantResponse = response }
            case .failure(let error): update(id) { $0.experienceNotice = error.localizedDescription }
            }
        }
        await refreshReview(runID: id)
        if let index = tasks.firstIndex(where: { $0.runs.contains(where: { $0.id == id }) }) {
            ExperienceLearning.prepare(task: &tasks[index], runID: id)
        }
        await saveReportingError()
        lease?.release()
        lease = nil
        activeRunID = nil
        stopping = false
    }

    func refreshSelectedReview() async {
        guard supportedActions.contains(.refresh) else { return }
        guard reviewRefreshBlockReason == nil, let id = selectedRun?.id else { return }
        if let runtimeClient, let taskID = selectedTaskID {
            isRefreshingReview = true
            defer { isRefreshingReview = false }
            do { _ = try await runtimeClient.perform(.refresh(taskID: taskID, runID: id)); try await refreshRuntime() }
            catch { runtimeFailed(error) }
            return
        }
        isRefreshingReview = true
        defer { isRefreshingReview = false }
        await refreshReview(runID: id)
        await saveReportingError()
    }

    private func refreshReview(runID: UUID) async {
        guard let task = tasks.first(where: { $0.runs.contains { $0.id == runID } }) else { return }
        do {
            let review = try await captureWorkspace(URL(fileURLWithPath: task.workspace))
            update(runID) { $0.after = review }
        } catch { update(runID) { $0.notice += "\n현재 Git 변경을 읽지 못했습니다. " + error.localizedDescription } }
    }

    private func update(_ id: UUID, _ body: (inout AgentRun) -> Void) {
        guard let i = tasks.firstIndex(where: { $0.runs.contains { $0.id == id } }),
              let j = tasks[i].runs.firstIndex(where: { $0.id == id }) else { return }
        body(&tasks[i].runs[j])
    }

    private func captureWorkspace(_ directory: URL) async throws -> WorkspaceReview {
        try await workspaceValidator?(directory)
        return try await WorkspaceReview.capture(directory: directory)
    }

    func confirmExperience(id: UUID, judgment: String, condition: String, reason: String) async {
        guard supportedActions.contains(.experience) else { return }
        guard canStart, let taskID = selectedTaskID else { return }
        if let runtimeClient {
            do { _ = try await runtimeClient.perform(.confirm(taskID: taskID, experienceID: id, judgment: judgment, condition: condition, reason: reason)); try await refreshRuntime() }
            catch { runtimeFailed(error) }
            return
        }
        var changed = tasks
        guard let i = changed.firstIndex(where: { $0.id == taskID }),
              let j = changed[i].experiences?.firstIndex(where: { $0.id == id }),
              let run = changed[i].runs.first(where: { $0.id == changed[i].experiences?[j].evidence.runID }) else { return }
        do {
            try changed[i].experiences?[j].confirm(judgment: judgment, condition: condition, reason: reason, source: run)
            await saveExperienceChange(changed)
        } catch { errorMessage = error.localizedDescription }
    }

    func dismissExperience(id: UUID) async {
        guard supportedActions.contains(.experience) else { return }
        if let runtimeClient, canStart, let taskID = selectedTaskID {
            do { _ = try await runtimeClient.perform(.dismiss(taskID: taskID, experienceID: id)); try await refreshRuntime() }
            catch { runtimeFailed(error) }
            return
        }
        guard canStart, let i = tasks.firstIndex(where: { $0.id == selectedTaskID }),
              let j = tasks[i].experiences?.firstIndex(where: { $0.id == id }) else { return }
        var changed = tasks
        changed[i].experiences?[j].dismiss()
        await saveExperienceChange(changed)
    }

    func recordExperienceFeedback(runID: UUID, experienceID: UUID, feedback: ExperienceFeedback) async {
        guard supportedActions.contains(.experience) else { return }
        if let runtimeClient, canStart, let taskID = selectedTaskID {
            do { _ = try await runtimeClient.perform(.feedback(taskID: taskID, runID: runID, experienceID: experienceID, value: feedback == .helpful ? .helpful : .notApplicable)); try await refreshRuntime() }
            catch { runtimeFailed(error) }
            return
        }
        guard canStart, let i = tasks.firstIndex(where: { $0.id == selectedTaskID }),
              let j = tasks[i].runs.firstIndex(where: { $0.id == runID }),
              let k = tasks[i].runs[j].experienceContext?.uses.firstIndex(where: { $0.id == experienceID }) else { return }
        var changed = tasks
        changed[i].runs[j].experienceContext?.uses[k].feedback = feedback
        await saveExperienceChange(changed)
    }

    func openExperienceSource(_ use: ExperienceUse) {
        guard supportedActions.contains(.experience) else { return }
        guard !hasActiveRun,
              tasks.contains(where: { $0.id == use.sourceTaskID && $0.runs.contains(where: { $0.id == use.sourceRunID }) }) else { return }
        if experienceReturnDestination == nil {
            experienceReturnDestination = ExperienceReturnDestination(taskID: selectedTaskID, runID: selectedRunID,
                workspacePath: workspacePath, goal: goal, provider: provider, excludedExperienceIDs: excludedExperienceIDs,
                followUp: followUp, reviewFeedback: reviewFeedback, reviewResponseConfirmed: reviewResponseConfirmed)
        }
        selectedTaskID = use.sourceTaskID; selectedRunID = use.sourceRunID
        showExperience = true
    }

    func returnFromExperienceSource() {
        guard !hasActiveRun, let destination = experienceReturnDestination else { return }
        selectedTaskID = destination.taskID
        selectedRunID = destination.runID
        workspacePath = destination.workspacePath
        goal = destination.goal
        provider = destination.provider
        excludedExperienceIDs = destination.excludedExperienceIDs
        followUp = destination.followUp
        reviewFeedback = destination.reviewFeedback
        reviewResponseConfirmed = destination.reviewResponseConfirmed
        showExperience = false
        experienceReturnDestination = nil
    }

    func beginNewTask() {
        guard canStart else { return }
        experienceReturnDestination = nil
        selectedTaskID = nil
        selectedRunID = nil
        goal = ""
        excludedExperienceIDs = []
        resetSelectionInput()
    }

    private func resetSelectionInput() {
        cancelReviewPreview()
        showExperience = false
        followUp = ""
        reviewFeedback = ""
        reviewResponseConfirmed = false
    }

    private func saveExperienceChange(_ changed: [AgentTask]) async {
        isPreparing = true
        defer { isPreparing = false }
        saveTask?.cancel(); saveTask = nil
        do {
            try await store.save(changed)
            tasks = changed; storageHealthy = true; storageIssue = nil; errorMessage = nil
        } catch {
            storageHealthy = false
            storageIssue = .write
            storageWriteFailureDescription = error.localizedDescription
            errorMessage = "판단을 저장하지 못했습니다. 이전 상태를 유지하며 새 실행을 차단했습니다. " + error.localizedDescription
            storageWriteErrorMessage = errorMessage
        }
    }

    private func persist() async throws {
        saveTask?.cancel()
        saveTask = nil
        do {
            try await store.save(tasks)
            storageHealthy = true
            if storageIssue == .write, errorMessage == storageWriteErrorMessage || errorMessage == storageWriteFailureDescription { errorMessage = nil }
            storageWriteErrorMessage = nil
            storageWriteFailureDescription = nil
            storageIssue = nil
        } catch {
            storageHealthy = false; storageIssue = .write
            storageWriteFailureDescription = error.localizedDescription
            throw error
        }
    }
    private func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
            await self?.saveReportingError()
        }
    }
    func saveReportingError() async {
        if usesRuntime {
            do { try await refreshRuntime() } catch { errorMessage = error.localizedDescription; storageHealthy = false }
            return
        }
        guard loaded else { await load(); return }
        do { try await persist() }
        catch {
            errorMessage = "작업 기록 저장 실패 · 새 실행을 차단했습니다. " + error.localizedDescription
            storageWriteErrorMessage = errorMessage
        }
    }

    func prepareToQuit() async -> Bool {
        cancelReviewPreview()
        if let runtimeEngine {
            await detachRuntimeTerminal()
            runtimeObservation?.cancel(); runtimeObservation = nil
            return await runtimeEngine.shutdown()
        }
        if usesRuntime {
            await detachRuntimeProjection()
            // An injected client owns no process. Its local parent (or service) owns drain.
            return !isPreparing
        }
        if !loaded && !hasActiveRun { return true }
        await stop()
        // Another terminal exit callback may be finishing review capture.
        for _ in 0..<250 where isFinishing || isRefreshingReview { try? await Task.sleep(for: .milliseconds(20)) }
        await saveReportingError()
        return !hasActiveRun && storageHealthy
    }
}
