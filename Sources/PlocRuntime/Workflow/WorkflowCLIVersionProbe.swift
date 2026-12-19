import Darwin
import Foundation
import PlocCore
import PlocRuntimeProtocol

/// A local synthetic CLI banner, backed by the original journal, response and terminated child.
/// A version command says nothing about the effective model, effort or ambient configuration.
public struct WorkflowCLIVersionEvidence: Codable, Equatable, Sendable {
    public let probeID: UUID
    public let provider: WorkflowProvider
    public let version: String
    public let executableDigest: String
    public let bindingDigest: String
    public let responseDigest: String
    fileprivate let root: RuntimeFileIdentity

    func validate(projectID: UUID, provider: WorkflowProvider, executableDigest: String) throws {
        let observation = try WorkflowCLIVersionProbe.read(parent: URL(fileURLWithPath: root.path), id: probeID)
        guard observation.evidence == self, self.provider == provider, self.executableDigest == executableDigest,
              observation.projectID == projectID else { throw WorkflowAdapterError.invalidBinding }
    }
}

public enum WorkflowCLIVersionStatus: String, Sendable { case completed, failed, unknown }
public struct WorkflowCLIVersionObservation: Equatable, Sendable {
    public let status: WorkflowCLIVersionStatus
    public let evidence: WorkflowCLIVersionEvidence?
    /// Process termination is independent of whether a valid version response exists.
    public let terminationConfirmed: Bool
    fileprivate let projectID: UUID?
}

/// An explicit non-model operation. Owns its journal and child until shutdown has drained.
/// Opening/observing never resubmits a consumed ID, including a directory without a binding.
public actor WorkflowCLIVersionProbe {
    private let directory: URL
    private let identity: RuntimeFileIdentity
    private let lease: WorkspaceLease
    private let checkpoint: @Sendable (WorkflowRuntimeCheckpoint) throws -> Void
    private let timeout: TimeInterval
    private var host: InProcessRuntimeHost?
    private var busy = false
    private var closing = false
    private var closed = false
    private var waiters: [CheckedContinuation<Void, Never>] = []
    private struct Binding: Codable {
        let id: UUID
        let registration: WorkflowRegistration
        let root: RuntimeFileIdentity
        let journal: WorkflowJournalFileIdentity
        let command: RuntimeCommand
        let task: AgentTask
    }

    public init(directory: URL) throws {
        try self.init(directory: directory, timeout: 5, checkpoint: { _ in })
    }
    init(directory: URL, timeout: TimeInterval, checkpoint: @escaping @Sendable (WorkflowRuntimeCheckpoint) throws -> Void) throws {
        guard timeout > 0, timeout <= 5 else { throw RuntimeFailure.invalidScope }
        _ = try OwnedProcess.validateSyntheticRoot(directory)
        self.directory = directory; self.timeout = timeout; self.checkpoint = checkpoint
        identity = try .capture(directory, directory: true, privateDirectory: true)
        let locks = directory.appendingPathComponent("locks")
        try RuntimeStoragePolicy.privateDirectory(locks)
        lease = try WorkspaceLease(directory: directory, lockDirectory: locks)
    }

    public func run(id: UUID, registration: WorkflowRegistration) async throws -> WorkflowCLIVersionObservation {
        guard !closed, !closing, !busy, registration.cliVersionEvidence == nil else { throw RuntimeFailure.notReady }
        try Task.checkCancellation(); try identity.validate(directory: true, privateDirectory: true); try registration.validate()
        busy = true; defer { busy = false }
        let parent = directory.appendingPathComponent(id.uuidString), runtime = parent.appendingPathComponent("runtime")
        guard try !RuntimeStoragePolicy.exists(parent) else { throw WorkflowError.conflict }
        for previous in try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) {
            guard let previousID = UUID(uuidString: previous.lastPathComponent) else { continue }
            guard try Self.read(parent: previous, id: previousID).terminationConfirmed else { throw RuntimeFailure.notReady }
        }
        try RuntimeStoragePolicy.privateDirectory(parent); try RuntimeStoragePolicy.privateDirectory(runtime)
        let root = try RuntimeFileIdentity.capture(parent, directory: true, privateDirectory: true)
        let initialCheck: @Sendable () throws -> Void = { [identity] in
            try identity.validate(directory: true, privateDirectory: true)
            try root.validate(directory: true, privateDirectory: true); try registration.validate()
        }
        let host = try InProcessRuntimeHost(localDirectory: runtime, sourceCheck: initialCheck)
        self.host = host
        do {
            let snapshot = try await host.snapshot()
            guard !closed, !closing, let storageID = snapshot.storageID, let workspaceID = snapshot.workspaceID,
                  snapshot.runs.isEmpty else { throw RuntimeFailure.notReady }
            let prompt = "CLI --version"
            let task = AgentTask(workspace: registration.directory.path, goal: prompt,
                                 provider: registration.provider == .codex ? .codex : .claude)
            let command = RuntimeCommand(commandID: id, kind: .startTask, storageID: storageID, serviceEpoch: host.serviceEpoch,
                workspaceID: workspaceID, expectedRevision: snapshot.revision, startTask: .init(goal: prompt))
            let binding = Binding(id: id, registration: registration, root: root,
                journal: try .capture(runtime.appendingPathComponent("runtime.sqlite")), command: command, task: task)
            let url = parent.appendingPathComponent("binding.json"), encoded = try WorkflowDigest.encode(binding)
            try WorkflowRuntimeRecordStorage.write(binding, at: url)
            let check: @Sendable () throws -> Void = {
                try initialCheck(); try binding.journal.validate()
                guard try WorkflowDigest.encode(WorkflowRuntimeRecordStorage.read(Binding.self, at: url)) == encoded
                else { throw RuntimeFailure.storageBlocked }
            }
            try await host.bindLocalSourceCheck(check)
            try checkpoint(.afterPrepared)
            try Task.checkCancellation()
            guard !closing, !closed else { throw RuntimeFailure.notReady }
            let base = VersionExecution(registration: registration, timeout: timeout, save: { response in
                try check()
                let url = parent.appendingPathComponent("response.json")
                guard try !RuntimeStoragePolicy.exists(url) else { throw RuntimeFailure.conflict }
                try RuntimeStoragePolicy.write(response, at: url)
            })
            let tracked = WorkflowTrackedExecution(base: base, childURL: parent.appendingPathComponent("child.json"),
                validate: check, checkpoint: checkpoint)
            _ = try await host.beginWorkspaceRun(task: task, runID: task.runs[0].id, prompt: prompt, execution: tracked, command: command)
            try checkpoint(.afterRuntimeAccepted)
            let deadline = ContinuousClock.now.advanced(by: .seconds(timeout + 3))
            while true {
                try Task.checkCancellation(); try check()
                let snapshot = try await host.snapshot()
                if let run = snapshot.runs.first, !run.state.isActive { break }
                guard !closed, !closing, ContinuousClock.now < deadline else { throw RuntimeFailure.notReady }
                try await Task.sleep(for: .milliseconds(20))
            }
            await host.shutdown(); self.host = nil
            try Task.checkCancellation()
            guard !closing, !closed else { throw RuntimeFailure.notReady }
            return try Self.read(parent: parent, id: id)
        } catch {
            await host.shutdown(); self.host = nil
            throw error
        }
    }

    public func observe(id: UUID) throws -> WorkflowCLIVersionObservation {
        guard !closed, !closing, !busy else { throw RuntimeFailure.notReady }
        try identity.validate(directory: true, privateDirectory: true)
        return try Self.read(parent: directory.appendingPathComponent(id.uuidString), id: id)
    }

    fileprivate static func read(parent: URL, id: UUID) throws -> WorkflowCLIVersionObservation {
        let bindingURL = parent.appendingPathComponent("binding.json")
        guard try RuntimeStoragePolicy.exists(bindingURL) else {
            return .init(status: .unknown, evidence: nil, terminationConfirmed: false, projectID: nil)
        }
        let binding = try WorkflowRuntimeRecordStorage.read(Binding.self, at: bindingURL)
        guard binding.id == id, parent.lastPathComponent == id.uuidString, binding.root.path == parent.path,
              binding.journal.path == parent.appendingPathComponent("runtime/runtime.sqlite").path,
              binding.command.commandID == id, binding.command.kind == .startTask, binding.task.runs.count == 1,
              binding.task.goal == "CLI --version", binding.command.startTask?.goal == binding.task.goal,
              binding.task.workspace == binding.registration.directory.path,
              binding.registration.cliVersionEvidence == nil else { throw WorkflowAdapterError.invalidBinding }
        try binding.root.validate(directory: true, privateDirectory: true)
        try binding.registration.validate(); try binding.journal.validate()
        let journal = try RuntimeJournal(directory: parent.appendingPathComponent("runtime")); defer { journal.close() }
        let snapshot = try journal.snapshot(), page = try journal.events(after: 0)
        let receipt: RuntimeReceipt?
        do { receipt = try journal.receipt(binding.command.commandID) }
        catch RuntimeFailure.notFound { receipt = nil }
        let childURL = parent.appendingPathComponent("child.json")
        let child = try RuntimeStoragePolicy.exists(childURL) ? RuntimeStoragePolicy.read(WorkflowRuntimeChildRecord.self, at: childURL) : nil
        let recovery = WorkflowRuntimeRecovery.evidence(command: binding.command, snapshot: snapshot, receipt: receipt,
            events: page.events, historyComplete: !page.hasMore, child: child, submissionStarted: true)
        func incomplete(_ status: WorkflowCLIVersionStatus = .unknown, terminated: Bool = false) -> WorkflowCLIVersionObservation {
            .init(status: status, evidence: nil, terminationConfirmed: terminated, projectID: binding.registration.projectID)
        }
        guard recovery.journalIdentityMatches, recovery.historyComplete else { throw WorkflowAdapterError.invalidBinding }
        // No accepted run means this owner could not yet have prepared a child. A missing binding
        // or an accepted run without child evidence does not grant that same conclusion.
        if receipt == nil, snapshot.runs.isEmpty, child == nil { return incomplete(terminated: true) }
        guard recovery.receiptMatches, recovery.child == .exited, let child,
              let run = snapshot.runs.first, snapshot.runs.count == 1,
              run.id == binding.task.runs.first?.id, child.runID == run.id, child.generation == run.generation,
              run.process == child.process, child.terminated else { return incomplete() }
        guard run.state == .exited, run.exitCode == 0, !run.outputTruncated, run.assistantResponseTruncated != true,
              recovery.dispatch == .reached, receipt?.delivery == .observed else {
            return incomplete(run.state == .failed || run.state == .interrupted ? .failed : .unknown, terminated: !run.state.isActive)
        }
        let response = try RuntimeStoragePolicy.read(WorkflowProviderResponse.self, at: parent.appendingPathComponent("response.json"))
        let version = try banner(response)
        guard run.assistantResponse == version else { throw WorkflowAdapterError.invalidBinding }
        let evidence = try WorkflowCLIVersionEvidence(probeID: id, provider: binding.registration.provider, version: version,
            executableDigest: binding.registration.executableDigest, bindingDigest: WorkflowDigest.hash(WorkflowDigest.encode(binding)),
            responseDigest: WorkflowDigest.hash(WorkflowDigest.encode(response)), root: binding.root)
        try binding.root.validate(directory: true, privateDirectory: true); try binding.journal.validate()
        return .init(status: .completed, evidence: evidence, terminationConfirmed: true, projectID: binding.registration.projectID)
    }

    fileprivate static func banner(_ response: WorkflowProviderResponse) throws -> String {
        guard response.exitCode == 0, !response.truncated, response.stderr.isEmpty,
              var value = String(data: response.stdout, encoding: .utf8) else { throw RuntimeFailure.malformed }
        if value.hasSuffix("\r\n") { value.removeLast(2) } else if value.hasSuffix("\n") { value.removeLast() }
        guard !value.isEmpty, value.utf8.count <= 256, value == value.trimmingCharacters(in: .whitespaces),
              value.utf8.allSatisfy({ $0 >= 32 && $0 <= 126 }) else { throw RuntimeFailure.malformed }
        return value
    }

    public func close() async {
        guard !closed else { return }
        if closing { await withCheckedContinuation { waiters.append($0) }; return }
        closing = true
        await host?.shutdown(); host = nil
        // A suspended run owns no additional process: all preparation belongs to this host.
        lease.release(); closed = true; closing = false
        let pending = waiters; waiters.removeAll(); pending.forEach { $0.resume() }
    }
}

private struct VersionExecution: RuntimeExecution {
    let registration: WorkflowRegistration
    let timeout: TimeInterval
    let save: @Sendable (WorkflowProviderResponse) throws -> Void
    func prepare(runID: UUID, generation: UUID) async throws -> any PreparedRuntimeExecution { throw RuntimeFailure.invalidScope }
    func prepare(context: RuntimeExecutionContext) async throws -> any PreparedRuntimeExecution {
        try Task.checkCancellation()
        let launch = try WorkflowReadOnlySandbox.wrap(registration, arguments: ["--version"])
        let process = try OwnedProcess.prepareSynthetic(launcher: URL(fileURLWithPath: registration.launcher.path),
            executable: launch.executable, arguments: launch.arguments, directory: URL(fileURLWithPath: registration.directory.path), mode: .stdio)
        return VersionPrepared(process: process, timeout: timeout, save: save)
    }
}
private struct VersionPrepared: PreparedRuntimeExecution {
    let process: OwnedProcess
    let timeout: TimeInterval
    let save: @Sendable (WorkflowProviderResponse) throws -> Void
    var identity: RuntimeProcessRecord { process.workflowIdentity }
    func start() throws { try process.sendGO() }
    func collect() async throws -> RuntimeExecutionResult {
        try process.finishProviderInput()
        let output = try await process.collect(timeout: timeout)
        guard output.stdout.count <= 4096, output.stderr.count <= 4096, !output.truncated else { throw RuntimeFailure.malformed }
        let response = WorkflowProviderResponse(stdout: output.stdout, stderr: output.stderr, exitCode: output.exitCode, truncated: output.truncated)
        try save(response)
        let version = try? WorkflowCLIVersionProbe.banner(response)
        return .init(stdout: Data(), stderr: Data(), exitCode: version == nil ? 1 : 0, truncated: false, assistantResponse: version)
    }
    func stop() -> Bool { process.close() && kill(-process.identity.pgid, 0) == -1 && errno == ESRCH }
}
