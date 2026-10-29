import Foundation
import PlocCore
import PlocRuntimeProtocol

public typealias RuntimeWorkspaceExecutionFactory = @Sendable (String, AgentRun, Bool) async throws -> any RuntimeExecution

public struct RuntimeWorkspaceState: Sendable {
    public let tasks: [AgentTask]
    public let snapshot: RuntimeSnapshot
    public let activeRunID: UUID?
    public let healthy: Bool
    public let busy: Bool
    public let error: String?
}

/// Owns execution, workspace leases, durable task records and finalization across UI detaches.
/// Supports immutable synthetic imports, shared lanes, or a separately registered fresh local journal.
public actor RuntimeWorkspaceEngine {
    let host: InProcessRuntimeHost
    nonisolated let localRegistration: RuntimeLocalRegistration?
    private let legacyDirectory: URL
    private let journalDirectory: URL
    private let lockDirectory: URL
    private let legacyLease: WorkspaceLease?
    private let factory: RuntimeWorkspaceExecutionFactory
    private let source: RuntimeLegacyManifest?
    private let sharedWorkspace: String?
    private let sourceCheck: (@Sendable () throws -> Void)?
    private var workspaceLease: WorkspaceLease?
    private var activeRunID: UUID?
    private var busy = false
    private var closing = false
    private var errorMessage: String?
    private var finalizer: Task<Void, Never>?

    public init(syntheticDirectory: URL, legacyDirectory: URL, lockDirectory: URL,
                executionFactory: @escaping RuntimeWorkspaceExecutionFactory) async throws {
        sharedWorkspace = nil; sourceCheck = nil; localRegistration = nil
        _ = try OwnedProcess.validateSyntheticRoot(legacyDirectory)
        self.legacyDirectory = legacyDirectory; journalDirectory = syntheticDirectory
        self.lockDirectory = lockDirectory; factory = executionFactory
        legacyLease = try WorkspaceLease(directory: legacyDirectory, lockDirectory: lockDirectory)
        let original = try RuntimeLegacySource(directory: legacyDirectory)
        source = original.manifest
        host = try InProcessRuntimeHost(syntheticDirectory: syntheticDirectory,
            execution: SyntheticRuntimeExecution(launcher: URL(fileURLWithPath: "/unsupported"),
                executable: URL(fileURLWithPath: "/unsupported"), directory: syntheticDirectory))
        do {
            if FileManager.default.fileExists(atPath: syntheticDirectory.appendingPathComponent("runtime-owner.json").path),
               try await host.workspaceImport() == nil { throw RuntimeFailure.storageBlocked }
            try await host.importWorkspace(original)
            guard try RuntimeLegacySource(directory: legacyDirectory).manifest == original.manifest else { throw RuntimeFailure.storageBlocked }
            try RuntimeLegacySource.reconcileMarker(directory: syntheticDirectory, manifest: original.manifest)
        } catch { await host.shutdown(); throw error }
    }

    init(host: InProcessRuntimeHost, workspace: String, legacyDirectory: URL, lockDirectory: URL,
         executionFactory: @escaping RuntimeWorkspaceExecutionFactory, validateSource: @escaping @Sendable () throws -> Void) {
        localRegistration = nil
        self.host = host; sharedWorkspace = workspace; self.legacyDirectory = legacyDirectory
        journalDirectory = legacyDirectory; self.lockDirectory = lockDirectory; factory = executionFactory
        legacyLease = nil; source = nil; sourceCheck = validateSource
    }
    init(localHost: InProcessRuntimeHost, registration: RuntimeLocalRegistration, storageDirectory: URL,
         lockDirectory: URL, executionFactory: @escaping RuntimeWorkspaceExecutionFactory,
         sourceCheck: @escaping @Sendable () throws -> Void) {
        host = localHost; localRegistration = registration; sharedWorkspace = nil
        legacyDirectory = storageDirectory; journalDirectory = storageDirectory.appendingPathComponent("runtime")
        self.lockDirectory = lockDirectory; factory = executionFactory; legacyLease = nil; source = nil
        self.sourceCheck = sourceCheck
    }
    private func tasks() async throws -> [AgentTask] {
        let tasks = try await host.workspaceTasks()
        return sharedWorkspace.map { path in tasks.filter { $0.workspace == path } } ?? tasks
    }
    public func events(after sequence: UInt64) async throws -> RuntimeEventPage {
        let page = try await host.events(after: sequence)
        guard sharedWorkspace != nil else { return page }
        let ids = Set(try await tasks().flatMap(\.runs).map(\.id))
        // Preserve the shared sequence without exposing another lane's bytes or approval content.
        // Terminal replay checks every cursor, including events belonging to other runs.
        let events = page.events.map { event in
            if ids.contains(event.runID) { return event }
            var cursor = RuntimeEvent(kind: event.kind, runID: event.runID)
            cursor.sequence = event.sequence
            return cursor
        }
        return .init(nextSequence: page.nextSequence, events: events, hasMore: page.hasMore)
    }
    public func attachTerminal(runID: UUID) async throws -> RuntimeTerminalLease {
        guard localRegistration == nil else { throw RuntimeFailure.unsupported }
        try validateSource(); return try await host.attachTerminal(runID: runID)
    }
    public func releaseTerminal(leaseID: UUID) async throws { try await host.releaseTerminal(leaseID: leaseID) }
    public func purgeOutput(runID: UUID) async throws -> RuntimeReceipt {
        guard localRegistration == nil else { throw RuntimeFailure.unsupported }
        guard !closing, activeRunID != runID,
              try await tasks().contains(where: { $0.runs.contains(where: { $0.id == runID }) }) else { throw RuntimeFailure.workspaceBusy }
        try validateSource()
        let snapshot = try await host.snapshot()
        let receipt = try await host.execute(.init(kind: .purgeRunOutput, storageID: snapshot.storageID,
            serviceEpoch: host.serviceEpoch, workspaceID: snapshot.workspaceID, expectedRevision: snapshot.revision, runID: runID))
        if await host.health().state == .ready { errorMessage = nil }
        return receipt
    }
    public func terminal(runID: UUID, input: RuntimeTerminalInput) async throws -> RuntimeReceipt {
        guard localRegistration == nil else { throw RuntimeFailure.unsupported }
        guard !closing else { throw RuntimeFailure.notReady }
        try validateSource()
        let snapshot = try await host.snapshot()
        return try await host.execute(.init(kind: input.bytes == nil ? .terminalResize : .terminalInput,
            storageID: snapshot.storageID, serviceEpoch: host.serviceEpoch, workspaceID: snapshot.workspaceID,
            expectedRevision: snapshot.revision, runID: runID, terminalInput: input))
    }
    public func state() async throws -> RuntimeWorkspaceState {
        let health = await host.health()
        let tasks = try await tasks()
        let snapshot = try await host.snapshot()
        let ids = Set(tasks.flatMap(\.runs).map(\.id))
        let scoped = RuntimeSnapshot(eventSequence: snapshot.eventSequence, storageID: snapshot.storageID!, workspaceID: snapshot.workspaceID!,
            revision: snapshot.revision!, runs: snapshot.runs.filter { sharedWorkspace == nil || ids.contains($0.id) },
            approvals: snapshot.approvals?.filter { sharedWorkspace == nil || ids.contains($0.scope.runID) })
        return .init(tasks: tasks, snapshot: scoped,
            activeRunID: activeRunID, healthy: health.state == .ready, busy: busy,
            error: errorMessage ?? (health.state == .storageBlocked ? "엔진 저장 오류 · 새 실행과 입력을 차단했습니다." : nil))
    }
    func validateSource() throws {
        if let sourceCheck { try sourceCheck(); return }
        guard let source else { throw RuntimeFailure.storageBlocked }
        guard try RuntimeLegacySource(directory: legacyDirectory).manifest == source else { throw RuntimeFailure.storageBlocked }
        try RuntimeLegacySource.reconcileMarker(directory: journalDirectory, manifest: source)
    }
    private func beginOperation() throws {
        guard !closing, !busy, activeRunID == nil else { throw RuntimeFailure.workspaceBusy }
        try validateSource()
        busy = true; errorMessage = nil
    }
    private func capture(_ path: String) async throws -> WorkspaceReview {
        guard path.hasPrefix("/") else { throw RuntimeFailure.invalidScope }
        if let sharedWorkspace, RuntimePath.canonical(URL(fileURLWithPath: path)) != sharedWorkspace { throw RuntimeFailure.invalidScope }
        let directory = URL(fileURLWithPath: RuntimePath.canonical(URL(fileURLWithPath: path)))
        if localRegistration == nil { _ = try OwnedProcess.validateSyntheticRoot(directory) }
        else { guard directory.path == localRegistration?.repository.path else { throw RuntimeFailure.invalidScope }; try localRegistration?.validate() }
        let before = try await WorkspaceReview.capture(directory: directory)
        guard !closing else { throw CancellationError() }
        let root = URL(fileURLWithPath: before.rootPath)
        if localRegistration == nil { _ = try OwnedProcess.validateSyntheticRoot(root) }
        else { guard root.path == localRegistration?.repository.path else { throw RuntimeFailure.invalidScope }; try localRegistration?.validate() }
        workspaceLease = try WorkspaceLease(directory: root, lockDirectory: lockDirectory)
        let current = try await WorkspaceReview.capture(directory: root)
        guard !closing, current.rootPath == before.rootPath else { throw RuntimeFailure.invalidScope }
        return current
    }
    private func releaseIfIdle() { if activeRunID == nil { workspaceLease?.release(); workspaceLease = nil } }

    public func start(workspace: String, goal: String, provider: AgentProvider, purpose: AgentRunPurpose = .implementation,
                      contextPrompt: String? = nil, excluding: Set<UUID> = [], command: RuntimeCommand? = nil) async throws -> UUID {
        try beginOperation(); defer { busy = false; releaseIfIdle() }
        guard purpose != .fix, contextPrompt == nil || purpose == .review,
              !goal.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, goal.utf8.count <= 131_072 else { throw RuntimeFailure.malformed }
        if localRegistration != nil {
            guard provider == .codex, purpose == .implementation, contextPrompt == nil, excluding.isEmpty else { throw RuntimeFailure.unsupported }
            guard goal.utf8.count <= RuntimeSharedWorkspaceLimits.goalBytes, !goal.utf8.contains(0) else { throw RuntimeFailure.malformed }
            try await host.ensureSharedStartCapacity()
        }
        let current = try await capture(workspace)
        var task = AgentTask(workspace: current.rootPath, goal: goal, provider: provider)
        task.runs[0].purpose = purpose; task.runs[0].before = current
        let tasks = try await tasks()
        let candidates = purpose == .review || localRegistration != nil ? [] : ExperienceReuse.candidates(tasks: tasks, workspace: current.rootPath, goal: goal)
        let packet = try ExperienceReuse.packet(candidates: Array(candidates.prefix(3)), excluding: excluding)
        task.runs[0].experienceContext = packet
        let prompt = (contextPrompt ?? goal) + (packet.prompt.isEmpty ? "" : "\n\n" + packet.prompt) + "\n\n" + ExperienceLearning.responseInstruction
        task.runs[0].initialPrompt = prompt
        return try await launch(task, run: task.runs[0], prompt: prompt, resuming: false, command: command)
    }

    public enum NextStep: Sendable { case resume(String), review, fix(String, confirmed: Bool) }
    public func next(taskID: UUID, runID: UUID, step: NextStep, command: RuntimeCommand? = nil) async throws -> UUID {
        try beginOperation(); defer { busy = false; releaseIfIdle() }
        guard localRegistration == nil else { throw RuntimeFailure.unsupported }
        guard var task = try await tasks().first(where: { $0.id == taskID }),
              var previous = task.runs.first(where: { $0.id == runID }), !previous.state.isActive, previous.outputContentUnavailable != true,
              !task.runs.contains(where: \.hasUnresolvedProcess) else { throw RuntimeFailure.workspaceBusy }
        let current = try await capture(task.workspace)
        guard current.rootPath == task.workspace else { throw RuntimeFailure.invalidScope }
        let run: AgentRun
        let prompt: String
        let resuming: Bool
        switch step {
        case .resume(let request):
            guard let sessionID = previous.sessionID, !request.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  request.utf8.count <= 131_072 else { throw RuntimeFailure.malformed }
            var continued = AgentRun(provider: previous.provider)
            continued.sessionID = sessionID; continued.purpose = previous.purpose; continued.before = current
            if previous.effectivePurpose == .review, previous.context == nil {
                continued.independentReviewContext = try AgentHandoff.independentReviewContinuation(task: task, source: previous, current: current, request: request)
            } else { continued.context = try AgentHandoff.continuation(task: task, source: previous, current: current, request: request) }
            run = continued
            prompt = continued.context?.prompt ?? continued.independentReviewContext!.prompt; resuming = true
        case .review:
            run = try AgentHandoff.review(task: task, source: previous, current: current)
            prompt = run.context!.prompt; resuming = false
        case .fix(let feedback, let confirmed):
            if previous.provider == .claude {
                guard confirmed || previous.userConfirmedReview == true else { throw RuntimeFailure.notReady }
                previous.userConfirmedReview = true
                if let index = task.runs.firstIndex(where: { $0.id == runID }) { task.runs[index] = previous }
            }
            run = try AgentHandoff.fix(task: task, review: previous, current: current, feedback: feedback)
            prompt = run.context!.prompt; resuming = true
        }
        task.runs.append(run)
        return try await launch(task, run: run, prompt: prompt, resuming: resuming, command: command)
    }

    private func launch(_ task: AgentTask, run: AgentRun, prompt: String, resuming: Bool, command: RuntimeCommand? = nil) async throws -> UUID {
        guard !closing else { throw CancellationError() }
        let execution = try await factory(task.workspace, run, resuming)
        guard !closing else { throw CancellationError() }
        try validateSource()
        let receipt = try await host.beginWorkspaceRun(task: task, runID: run.id, prompt: prompt, execution: execution, command: command)
        guard receipt.runID == run.id else { return receipt.runID }
        activeRunID = run.id
        finalizer = Task { [self] in
            do {
                while true {
                    let snapshot = try await host.snapshot()
                    guard let state = snapshot.runs.first(where: { $0.id == run.id })?.state else { throw RuntimeFailure.notFound }
                    if !state.isActive { break }
                    try await Task.sleep(for: .milliseconds(20))
                }
                try await finalize(run.id)
            } catch {
                finalizationFailed(error)
                if (error as? RuntimeFailure) == .quotaExceeded,
                   let ended = try? await host.snapshot().runs.first(where: { $0.id == run.id }),
                   !ended.state.isActive, ended.state != .unknown {
                    workspaceLease?.release(); workspaceLease = nil; activeRunID = nil
                }
            }
            await host.finishWorkspaceFinalization(runID: run.id)
        }
        return run.id
    }
    private func finalize(_ id: UUID) async throws {
        guard var task = try await tasks().first(where: { $0.runs.contains { $0.id == id } }),
              let index = task.runs.firstIndex(where: { $0.id == id }) else { throw RuntimeFailure.notFound }
        // Decode raw bytes only after concatenation: UTF-8 and ANSI may span event boundaries.
        var cursor: UInt64 = 0; var output = Data()
        while true {
            let page = try await host.events(after: cursor)
            for event in page.events where event.runID == id { output.append(event.bytes ?? Data()) }
            guard output.count <= 64 * 1024 * 1024 else { throw RuntimeFailure.quotaExceeded }
            cursor = page.nextSequence
            if !page.hasMore { break }
        }
        task.runs[index].appendOutput(String(decoding: output, as: UTF8.self))
        do {
            try validateSource()
            task.runs[index].after = try await WorkspaceReview.capture(directory: URL(fileURLWithPath: task.workspace))
        }
        catch { task.runs[index].notice += "\n현재 Git 변경을 읽지 못했습니다. " + error.localizedDescription }
        ExperienceLearning.prepare(task: &task, runID: id)
        try await host.saveWorkspaceTask(task)
        if task.runs[index].state != .unknown {
            workspaceLease?.release(); workspaceLease = nil; activeRunID = nil
        }
    }
    private func finalizationFailed(_ error: Error) { errorMessage = "실행 기록 확정 실패 · 새 실행을 차단했습니다. " + error.localizedDescription }

    public func stop() async throws {
        guard let id = activeRunID else { return }
        let snapshot = try await host.snapshot()
        guard snapshot.runs.first(where: { $0.id == id })?.state.isActive == true else { return }
        _ = try await host.execute(.init(kind: .interruptRun, storageID: snapshot.storageID, serviceEpoch: host.serviceEpoch,
            workspaceID: snapshot.workspaceID, expectedRevision: snapshot.revision, runID: id))
    }
    public func refresh(taskID: UUID, runID: UUID, command: RuntimeCommand? = nil) async throws {
        guard localRegistration == nil else { throw RuntimeFailure.unsupported }
        try beginOperation(); defer { busy = false }
        guard var task = try await tasks().first(where: { $0.id == taskID }), task.runs.last?.id == runID,
              let index = task.runs.firstIndex(where: { $0.id == runID }) else { throw RuntimeFailure.invalidScope }
        task.runs[index].after = try await WorkspaceReview.capture(directory: URL(fileURLWithPath: task.workspace))
        if let command { _ = try await host.commitTaskOperation(command, task: task) }
        else { try await host.saveWorkspaceTask(task) }
    }
    private func editExperience(taskID: UUID, command: RuntimeCommand? = nil, change: @Sendable (inout AgentTask) throws -> Void) async throws {
        try beginOperation(); defer { busy = false }
        guard var task = try await tasks().first(where: { $0.id == taskID }) else { throw RuntimeFailure.notFound }
        try change(&task)
        if let command { _ = try await host.commitTaskOperation(command, task: task) }
        else { try await host.saveWorkspaceTask(task) }
    }
    public func confirmExperience(taskID: UUID, id: UUID, judgment: String, condition: String, reason: String, command: RuntimeCommand? = nil) async throws {
        guard localRegistration == nil else { throw RuntimeFailure.unsupported }
        try await editExperience(taskID: taskID, command: command) { task in
            guard let index = task.experiences?.firstIndex(where: { $0.id == id }),
                  let run = task.runs.first(where: { $0.id == task.experiences?[index].evidence.runID }) else { throw RuntimeFailure.notFound }
            try task.experiences?[index].confirm(judgment: judgment, condition: condition, reason: reason, source: run)
        }
    }
    public func dismissExperience(taskID: UUID, id: UUID, command: RuntimeCommand? = nil) async throws {
        guard localRegistration == nil else { throw RuntimeFailure.unsupported }
        try await editExperience(taskID: taskID, command: command) { task in
            guard let index = task.experiences?.firstIndex(where: { $0.id == id }) else { throw RuntimeFailure.notFound }
            task.experiences?[index].dismiss()
        }
    }
    public func recordFeedback(taskID: UUID, runID: UUID, experienceID: UUID, feedback: ExperienceFeedback, command: RuntimeCommand? = nil) async throws {
        guard localRegistration == nil else { throw RuntimeFailure.unsupported }
        try await editExperience(taskID: taskID, command: command) { task in
            guard let index = task.runs.firstIndex(where: { $0.id == runID }),
                  let use = task.runs[index].experienceContext?.uses.firstIndex(where: { $0.id == experienceID }) else { throw RuntimeFailure.notFound }
            task.runs[index].experienceContext?.uses[use].feedback = feedback
        }
    }
    public func answer(_ approval: RuntimeApproval, allow: Bool, answers: [String: String]) async throws -> RuntimeReceipt {
        try validateSource()
        let snapshot = try await host.snapshot()
        return try await host.execute(.init(kind: .answerApproval, storageID: snapshot.storageID, serviceEpoch: host.serviceEpoch,
            workspaceID: snapshot.workspaceID, expectedRevision: snapshot.revision, runID: approval.scope.runID,
            approvalAnswer: .init(approvalID: approval.id, scope: approval.scope, allow: allow, answers: answers)))
    }
    public func exportLegacy(to directory: URL) async throws {
        guard localRegistration == nil else { throw RuntimeFailure.unsupported }
        guard sharedWorkspace == nil else { throw RuntimeFailure.unsupported }
        try beginOperation(); defer { busy = false }
        let snapshot = try await host.snapshot()
        let tasks = try await tasks()
        guard !snapshot.runs.contains(where: { $0.state.isActive || $0.state == .unknown }),
              !tasks.flatMap(\.runs).contains(where: { $0.state.isActive || $0.state == .unknown || $0.hasUnresolvedProcess }),
              directory.path == RuntimePath.canonical(directory), directory.path != legacyDirectory.path, !FileManager.default.fileExists(atPath: directory.path) else { throw RuntimeFailure.notReady }
        _ = try OwnedProcess.validateSyntheticRoot(directory.deletingLastPathComponent())
        // Export intentionally omits raw output. Original and durable command receipts stay intact.
        let redacted = tasks.map { task in
            var result = task
            for index in result.runs.indices { result.runs[index].output = "" }
            return result
        }
        let store = AgentTaskStore(directory: directory)
        try await store.save(redacted)
        let readback = try await store.load()
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
        guard try encoder.encode(readback) == encoder.encode(redacted) else { throw RuntimeFailure.storageBlocked }
        try validateSource()
    }
    public func shutdown() async -> Bool {
        closing = true
        if sharedWorkspace == nil { await host.stopAllWorkspaceExecutions() }
        else { do { try await stop() } catch { errorMessage = error.localizedDescription } }
        await finalizer?.value
        let safe = activeRunID == nil && errorMessage == nil && !busy
        if safe, sharedWorkspace == nil { await host.shutdown(); legacyLease?.release() }
        return safe
    }
}
