import Foundation
import PlocCore
import PlocRuntimeProtocol

public enum RuntimeParallelLane: String, Sendable { case codex, claude, integration }
public typealias RuntimeParallelExecutionFactory = @Sendable (ParallelWorktreeGroup, String, AgentRun, Bool) async throws -> any RuntimeExecution

private struct RuntimeParallelManifestStore: ParallelManifestStore {
    let host: InProcessRuntimeHost
    func load() async throws -> [ParallelWorktreeGroup] { try await host.parallelGroups() }
    func save(_ groups: [ParallelWorktreeGroup]) async throws { try await host.saveParallelGroups(groups) }
}

/// Trusted in-process owner of group mutations, lane engines and their shared journal.
public actor RuntimeParallelEngine {
    let host: InProcessRuntimeHost
    private let manager: ParallelWorktreeManager
    private let syntheticRoot: URL
    private let directory: URL
    private let journalDirectory: URL
    private let locks: URL
    private let original: RuntimeParallelManifest
    private let factory: RuntimeParallelExecutionFactory
    private var leases: [String: WorkspaceLease] = [:]
    private var lanes: [String: RuntimeWorkspaceEngine] = [:]
    private struct Confirmation: Codable {
        let taskID: UUID; let runID: UUID; let provider: AgentProvider
        let responseHash: String; let expectedFingerprint: String
    }
    private var validation: Task<[ParallelWorktreeGroup], Error>?
    private var busy = false
    private var closing = false
    private var commandPending = false

    /// Covers durable admission, queued execution and receipt settlement, including
    /// the intervals in which no manager method has acquired `busy` yet.
    func reserveCommand() throws {
        guard !closing, !commandPending else { throw RuntimeFailure.workspaceBusy }
        commandPending = true
    }
    func releaseCommand() { commandPending = false }

    public init(syntheticRoot: URL, syntheticDirectory: URL, legacyDirectory: URL, lockDirectory: URL,
                executionFactory: @escaping RuntimeParallelExecutionFactory) async throws {
        let boundary = try OwnedProcess.validateSyntheticRoot(syntheticRoot)
        guard syntheticRoot.path == boundary.path, legacyDirectory.path.hasPrefix(boundary.path + "/"),
              syntheticDirectory.path.hasPrefix(boundary.path + "/") else { throw RuntimeFailure.invalidScope }
        self.syntheticRoot = boundary
        _ = try OwnedProcess.validateSyntheticRoot(legacyDirectory)
        directory = legacyDirectory; journalDirectory = syntheticDirectory; locks = lockDirectory; factory = executionFactory
        let source = try RuntimeParallelSource(directory: legacyDirectory)
        guard source.groups.allSatisfy({ $0.repository.hasPrefix(boundary.path + "/") }) else { throw RuntimeFailure.invalidScope }
        original = source.manifest
        var acquired: [String: WorkspaceLease] = [:]
        do {
            for path in source.storagePaths { acquired[path] = try WorkspaceLease(directory: URL(fileURLWithPath: path), lockDirectory: lockDirectory) }
            guard try RuntimeParallelSource(directory: legacyDirectory).manifest == source.manifest else { throw RuntimeFailure.storageBlocked }
        } catch { acquired.values.forEach { $0.release() }; throw error }
        leases = acquired
        do {
            host = try InProcessRuntimeHost(syntheticDirectory: syntheticDirectory,
                execution: SyntheticRuntimeExecution(launcher: URL(fileURLWithPath: "/unsupported"), executable: URL(fileURLWithPath: "/unsupported"), directory: syntheticDirectory))
        } catch { acquired.values.forEach { $0.release() }; throw error }
        manager = ParallelWorktreeManager(directory: legacyDirectory, lockDirectory: lockDirectory, manifestStore: RuntimeParallelManifestStore(host: host))
        do {
            if FileManager.default.fileExists(atPath: syntheticDirectory.appendingPathComponent("parallel-owner.json").path),
               try await host.parallelImport() == nil { throw RuntimeFailure.storageBlocked }
            try await host.importParallel(source)
            try validateSource()
            // Reconcile interrupted creating/apply stages before exposing this owner to a client.
            // Validation preserves paths and patches and never resumes Git application.
            _ = try await manager.load()
        } catch { await host.shutdown(); acquired.values.forEach { $0.release() }; throw error }
    }
    func validateSource() throws {
        guard try RuntimeParallelSource(directory: directory).manifest == original else { throw RuntimeFailure.storageBlocked }
        try RuntimeLegacySource.reconcileMarker(directory: journalDirectory, manifest: original, name: "parallel-owner.json")
    }
    private func begin() async throws {
        guard !busy, !closing, validation == nil else { throw RuntimeFailure.workspaceBusy }
        busy = true
        do {
            try validateSource()
            let tasks = try await host.workspaceTasks()
            guard !tasks.flatMap(\.runs).contains(where: { $0.state.isActive || $0.state == .unknown || $0.hasUnresolvedProcess }) else { throw RuntimeFailure.workspaceBusy }
            for engine in lanes.values {
                let state = try await engine.state()
                guard state.activeRunID == nil, !state.busy, state.error == nil else { throw RuntimeFailure.workspaceBusy }
            }
        } catch { busy = false; throw error }
    }
    public func groups() async throws -> [ParallelWorktreeGroup] { try await host.parallelGroups() }
    public func load() async throws -> [ParallelWorktreeGroup] {
        guard !busy, !closing else { throw RuntimeFailure.workspaceBusy }
        try validateSource(); return try await validatedGroups()
    }
    private func validatedGroups() async throws -> [ParallelWorktreeGroup] {
        if let validation { return try await validation.value }
        let pending = Task { try await manager.load() }; validation = pending
        defer { validation = nil }
        return try await pending.value
    }
    public func create(repository: URL, codexGoal: String, claudeGoal: String, id: UUID = UUID()) async throws -> ParallelWorktreeGroup {
        try await begin(); defer { busy = false }
        guard repository.path == RuntimePath.canonical(repository), repository.path.hasPrefix(syntheticRoot.path + "/") else { throw RuntimeFailure.invalidScope }
        _ = try OwnedProcess.validateSyntheticRoot(repository)
        return try await manager.create(repository: repository, codexGoal: codexGoal, claudeGoal: claudeGoal, id: id)
    }
    public func lane(groupID: UUID, lane: RuntimeParallelLane) async throws -> RuntimeWorkspaceEngine {
        guard !closing, let group = try await host.parallelGroups().first(where: { $0.id == groupID }) else { throw RuntimeFailure.notFound }
        let path: String
        let suffix: String
        switch lane {
        case .codex: path = group.codexPath; suffix = "codex"
        case .claude: path = group.claudePath; suffix = "claude"
        case .integration:
            guard let integration = group.integrationPath else { throw RuntimeFailure.notReady }
            path = integration; suffix = "reviews/" + URL(fileURLWithPath: path).lastPathComponent
        }
        if let existing = lanes[path] { return existing }
        let storage = directory.appendingPathComponent("sessions/\(groupID.uuidString.lowercased())/" + suffix)
        if leases[storage.path] == nil { leases[storage.path] = try WorkspaceLease(directory: storage, lockDirectory: locks) }
        let original = original; let directory = directory; let journal = journalDirectory
        let engine = RuntimeWorkspaceEngine(host: host, workspace: path, legacyDirectory: storage, lockDirectory: locks,
            executionFactory: { [weak self] path, run, resume in
                guard let self else { throw RuntimeFailure.notReady }
                return try await self.execution(groupID: groupID, lane: lane, path: path, run: run, resume: resume)
            }, validateSource: {
                guard try RuntimeParallelSource(directory: directory).manifest == original else { throw RuntimeFailure.storageBlocked }
                try RuntimeLegacySource.reconcileMarker(directory: journal, manifest: original, name: "parallel-owner.json")
            })
        lanes[path] = engine; return engine
    }
    private func execution(groupID: UUID, lane: RuntimeParallelLane, path: String, run: AgentRun, resume: Bool) async throws -> any RuntimeExecution {
        guard !busy, !closing else { throw RuntimeFailure.workspaceBusy }
        try validateSource()
        guard let group = try await validatedGroups().first(where: { $0.id == groupID }),
              group.state == (lane == .integration ? .needsReview : .ready) else { throw RuntimeFailure.notReady }
        let expected = lane == .codex ? group.codexPath : lane == .claude ? group.claudePath : group.integrationPath
        guard path == expected else { throw RuntimeFailure.invalidScope }
        if lane == .integration {
            try await requireAvailableSources(groupID)
            guard run.effectivePurpose == .review, let fingerprint = group.integrationFingerprint,
                  try await WorkspaceReview.capture(directory: URL(fileURLWithPath: path)).fingerprint == fingerprint else { throw RuntimeFailure.invalidScope }
        }
        return try await factory(group, path, run, resume)
    }
    public func confirm(groupID: UUID, lane: RuntimeParallelLane, taskID: UUID, runID: UUID) async throws {
        try await begin(); defer { busy = false }
        guard lane != .integration, let group = try await validatedGroups().first(where: { $0.id == groupID }), group.state == .ready,
              let task = try await host.workspaceTasks().first(where: { $0.id == taskID }), task.runs.last?.id == runID,
              let run = task.runs.last, run.effectivePurpose != .review, !run.state.isActive, run.state != .unknown,
              run.outputContentUnavailable != true else { throw RuntimeFailure.invalidScope }
        let path = lane == .codex ? group.codexPath : group.claudePath
        guard task.workspace == path, run.provider == (lane == .codex ? .codex : .claude) else { throw RuntimeFailure.invalidScope }
        let current = try await WorkspaceReview.capture(directory: URL(fileURLWithPath: path))
        let response = run.assistantResponse.flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0 } ?? run.output
        guard !current.truncated, !response.isEmpty else { throw RuntimeFailure.notReady }
        let confirmation = Confirmation(taskID: taskID, runID: runID, provider: run.provider,
            responseHash: AgentHandoff.hash(response), expectedFingerprint: current.fingerprint)
        try await host.saveParallelConfirmation(groupID.uuidString + "/" + lane.rawValue, value: JSONEncoder().encode(confirmation))
    }
    public func integrate(groupID: UUID) async throws -> ParallelWorktreeGroup {
        try await begin(); defer { busy = false }
        guard let first = try await host.parallelConfirmation(groupID.uuidString + "/codex"),
              let second = try await host.parallelConfirmation(groupID.uuidString + "/claude") else { throw RuntimeFailure.notReady }
        let a = try JSONDecoder().decode(Confirmation.self, from: first)
        let b = try JSONDecoder().decode(Confirmation.self, from: second)
        let tasks = try await host.workspaceTasks()
        var sources: [ParallelWorktreeSource] = []
        var readers: [RuntimeOutputLease] = []
        for source in [a, b] {
            guard let run = tasks.first(where: { $0.id == source.taskID })?.runs.last, run.id == source.runID,
                  run.outputContentUnavailable != true else {
                throw RuntimeFailure.invalidScope
            }
            let response = run.assistantResponse.flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0 } ?? run.output
            guard AgentHandoff.hash(response) == source.responseHash else { throw RuntimeFailure.conflict }
            sources.append(.init(taskID: source.taskID, runID: source.runID, provider: source.provider,
                response: response, expectedFingerprint: source.expectedFingerprint))
        }
        do {
            let recorded = Set(try await host.snapshot().runs.map(\.id))
            for source in sources where recorded.contains(source.runID) { readers.append(try await host.attachOutput(runID: source.runID)) }
            let group = try await manager.integrate(groupID: groupID, sources: sources)
            for reader in readers { try await host.releaseOutput(leaseID: reader.leaseID) }
            return group
        } catch {
            for reader in readers { try? await host.releaseOutput(leaseID: reader.leaseID) }
            throw error
        }
    }
    public func rebuild(groupID: UUID) async throws -> ParallelWorktreeGroup {
        try await begin(); defer { busy = false }
        try await requireAvailableSources(groupID)
        return try await manager.rebuildIntegration(groupID: groupID)
    }
    public func continueIntegration(groupID: UUID) async throws -> ParallelWorktreeGroup {
        try await begin(); defer { busy = false }
        try await requireAvailableSources(groupID)
        return try await manager.continueIntegration(groupID: groupID)
    }
    private func requireAvailableSources(_ groupID: UUID) async throws {
        guard let group = try await host.parallelGroups().first(where: { $0.id == groupID }),
              group.snapshots.allSatisfy({ $0.source.contentUnavailable != true }) else { throw RuntimeFailure.notReady }
    }
    public func previousReviews(groupID: UUID, path: String) async throws -> [AgentTask] {
        guard let group = try await host.parallelGroups().first(where: { $0.id == groupID }), group.previousIntegrationPaths.contains(path) else { throw RuntimeFailure.invalidScope }
        let tasks = try await host.workspaceTasks().filter { $0.workspace == path }
        guard tasks.flatMap(\.runs).allSatisfy({ $0.effectivePurpose == .review }) else { throw RuntimeFailure.invalidScope }; return tasks
    }
    /// Compatibility archive only. Worktree paths remain their original absolute evidence paths.
    /// A partial archive keeps its incomplete marker; it never activates a legacy writer.
    public func exportLegacy(to destination: URL) async throws {
        try await begin(); defer { busy = false }
        guard destination.path == RuntimePath.canonical(destination), !FileManager.default.fileExists(atPath: destination.path),
              !destination.path.hasPrefix(directory.path + "/") else { throw RuntimeFailure.invalidScope }
        _ = try OwnedProcess.validateSyntheticRoot(destination.deletingLastPathComponent())
        let groups = try await host.parallelGroups()
        guard !groups.contains(where: { $0.state == .creating || $0.state == .integrating }) else { throw RuntimeFailure.notReady }
        let tasks = try await host.workspaceTasks()
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        let incomplete = destination.appendingPathComponent("export-incomplete")
        try Data("unverified".utf8).write(to: incomplete, options: .atomic)
        let manifest = destination.appendingPathComponent("parallel-worktrees.json")
        let data = try ParallelWorktreeManager.encodeManifest(groups)
        try data.write(to: manifest, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: manifest.path)
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
        guard try encoder.encode(ParallelWorktreeManager.decodeManifest(Data(contentsOf: manifest))) == encoder.encode(groups) else { throw RuntimeFailure.storageBlocked }
        var exported: Set<UUID> = []
        for group in groups {
            let paths = [group.codexPath, group.claudePath] + group.previousIntegrationPaths + (group.integrationPath.map { [$0] } ?? [])
            for path in paths {
                let suffix = path == group.codexPath ? "codex" : path == group.claudePath ? "claude" : "reviews/" + URL(fileURLWithPath: path).lastPathComponent
                let store = AgentTaskStore(directory: destination.appendingPathComponent("sessions/\(group.id.uuidString.lowercased())/" + suffix))
                let records = tasks.filter { $0.workspace == path }.map { task in
                    var result = task
                    for index in result.runs.indices { result.runs[index].output = "" }
                    return result
                }
                exported.formUnion(records.map(\.id))
                try await store.save(records)
                guard try encoder.encode(await store.load()) == encoder.encode(records) else { throw RuntimeFailure.storageBlocked }
            }
        }
        guard exported == Set(tasks.map(\.id)) else { throw RuntimeFailure.storageBlocked }
        try validateSource()
        try FileManager.default.removeItem(at: incomplete)
    }
    public func shutdown() async -> Bool {
        closing = true
        await host.stopAllWorkspaceExecutions()
        var safe = !busy && validation == nil && !commandPending
        for engine in lanes.values { if !(await engine.shutdown()) { safe = false } }
        if safe { await host.shutdown(); leases.values.forEach { $0.release() }; leases = [:] }
        return safe
    }
}
