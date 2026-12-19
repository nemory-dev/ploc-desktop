import CryptoKit
import Darwin
import Foundation
import PlocCore
import PlocRuntimeProtocol

enum RuntimeApprovalCheckpoint: Equatable, Sendable {
    case beforeClaim, afterClaim, beforeWrite, afterWrite, afterSettlement
}

/// Owns the synchronous journal boundary independently of UI and transport.
/// Fresh local registration and synthetic imports use separate, explicit initialization paths.
public actor InProcessRuntimeHost: RuntimeHost {
    public nonisolated let serviceEpoch = UUID()
    private let writer: WorkspaceLease
    private let journal: RuntimeJournal
    private let execution: any RuntimeExecution
    private var jobs: [UUID: Task<Void, Never>] = [:]
    private var terminalLeases: [UUID: UUID] = [:]
    private var outputLeases: [UUID: UUID] = [:]
    private var workspaceOutputLeases: [UUID: UUID] = [:]
    private var handles: [UUID: any PreparedRuntimeExecution] = [:]
    private var parallelSource: RuntimeParallelManifest?
    private var workspaceSource: RuntimeLegacyManifest?
    private var localSourceCheck: (@Sendable () throws -> Void)?
    private let freshLocal: Bool
    private var workspaceDraining = false
    private var blocked = false
    private var quotaBlocked = false
    private var closing = false
    private var closed = false
    private var shutdownWaiters: [CheckedContinuation<Void, Never>] = []
    private let answerKey = SymmetricKey(size: .bits256)
    private var approvalWriters: [UUID: any RuntimeApprovalWriter] = [:]
    private var approvalScopes: [UUID: RuntimeApprovalScope] = [:]
    private var approvalDeadlines: [UUID: UInt64] = [:]
    private var activeWrites = 0
    private var observedApprovals: Set<UUID> = []
    private var writeDrainWaiters: [CheckedContinuation<Void, Never>] = []
    private let approvalCheckpoint: @Sendable (RuntimeApprovalCheckpoint) throws -> Void

    public init(syntheticDirectory: URL, execution: any RuntimeExecution, outputBudget: RuntimeOutputBudget = .init()) throws {
        let root = try OwnedProcess.validateSyntheticRoot(syntheticDirectory)
        guard syntheticDirectory.path == root.path else { throw RuntimeFailure.invalidScope }
        try self.init(directory: root, execution: execution, outputBudget: outputBudget, sourceCheck: nil)
    }
    init(localDirectory: URL, sourceCheck: @escaping @Sendable () throws -> Void,
         approvalCheckpoint: @escaping @Sendable (RuntimeApprovalCheckpoint) throws -> Void = { _ in }) throws {
        try RuntimeStoragePolicy.privateDirectory(localDirectory)
        try self.init(directory: localDirectory,
            execution: SyntheticRuntimeExecution(launcher: URL(fileURLWithPath: "/unsupported"),
                executable: URL(fileURLWithPath: "/unsupported"), directory: localDirectory),
            outputBudget: .init(), sourceCheck: sourceCheck, approvalCheckpoint: approvalCheckpoint)
    }
    private init(directory root: URL, execution: any RuntimeExecution, outputBudget: RuntimeOutputBudget,
                 sourceCheck: (@Sendable () throws -> Void)?,
                 approvalCheckpoint: @escaping @Sendable (RuntimeApprovalCheckpoint) throws -> Void = { _ in }) throws {
        localSourceCheck = sourceCheck; freshLocal = sourceCheck != nil
        self.approvalCheckpoint = approvalCheckpoint
        let lockDirectory = root.appendingPathComponent("locks")
        var lockInfo = stat()
        if lstat(lockDirectory.path, &lockInfo) == 0 {
            guard lockInfo.st_mode & S_IFMT == S_IFDIR, lockInfo.st_uid == getuid(),
                  lockInfo.st_mode & 0o077 == 0 else { throw RuntimeFailure.storageBlocked }
        } else if errno != ENOENT { throw RuntimeFailure.storageBlocked }
        writer = try WorkspaceLease(directory: root, lockDirectory: lockDirectory)
        self.execution = execution
        journal = try RuntimeJournal(directory: root, outputBudget: outputBudget)
        // Restart is reconciliation only. Retain identity/evidence and quarantine uncertain runs.
        for var run in try journal.snapshot().runs where run.state.isActive {
            run.state = .unknown
            try journal.transition(run, delivery: .unknown, recovery: true)
        }
        try journal.recoverApprovals()
        try journal.recoverTerminalInputs()
        try journal.recoverOperations()
        quotaBlocked = (try? journal.ensureInputCapacity()) == nil
    }

    public func handshake(protocolMajor: Int) throws -> RuntimeHandshake {
        guard protocolMajor == RuntimeLimits.protocolMajor else { throw RuntimeFailure.versionMismatch }
        guard !closed, !closing else { throw RuntimeFailure.notReady }
        return RuntimeHandshake(serviceEpoch: serviceEpoch, schemaMajor: 6,
                                capabilities: [.health, .syntheticExecution, .receipts, .snapshots, .events, .terminalLeases, .outputLeases])
    }
    public func health() -> RuntimeHealth {
        .init(serviceEpoch: serviceEpoch, state: closed ? .closed : closing ? .draining : blocked || quotaBlocked ? .storageBlocked : .ready)
    }
    public func snapshot() throws -> RuntimeSnapshot {
        guard !closed else { throw RuntimeFailure.notReady }
        return try read { try journal.snapshot() }
    }
    public func events(after sequence: UInt64) throws -> RuntimeEventPage {
        guard !closed else { throw RuntimeFailure.notReady }
        return try read { try journal.events(after: sequence) }
    }
    public func queryReceipt(_ commandID: UUID) throws -> RuntimeReceipt {
        guard !closed else { throw RuntimeFailure.notReady }
        return try read { try journal.receipt(commandID) }
    }

    /// Trusted local workflow read: one actor turn binds receipt, run and bounded history to one revision.
    /// It does not add a wire capability or infer missing milestones from a restored state string.
    func workflowObservation(commandID: UUID) throws -> WorkflowRuntimeJournalObservation {
        guard !closed else { throw RuntimeFailure.notReady }
        return try read {
            let snapshot = try journal.snapshot()
            let receipt: RuntimeReceipt?
            do { receipt = try journal.receipt(commandID) } catch RuntimeFailure.notFound { receipt = nil }
            // One bounded journal page (at most 64 events / 240 KiB) per observation.
            // A longer history is partial; it cannot prove that dispatch never occurred.
            let page = try journal.events(after: 0)
            return .init(snapshot: snapshot, receipt: receipt, events: page.events,
                         historyComplete: !page.hasMore && page.nextSequence == snapshot.eventSequence)
        }
    }

    /// Local-only request/receipt projection from one journal revision; never includes answer text.
    func workflowProviderRequests(commandID: UUID) throws -> WorkflowProviderRequestObservation {
        guard !closed, !closing else { throw RuntimeFailure.notReady }
        return try read {
            let snapshot = try journal.snapshot()
            let items = try journal.approvalRecords().map { record in
                WorkflowProviderRequestObservation.Item(approval: record.approval,
                    receipt: try record.commandID.map { try journal.receipt($0) }, receivedAt: record.receivedAt)
            }
            let receipt: RuntimeReceipt?
            do { receipt = try journal.receipt(commandID) } catch RuntimeFailure.notFound { receipt = nil }
            return .init(snapshot: snapshot, startReceipt: receipt, items: items)
        }
    }

    // Local trusted workspace operations. Never expose executable configuration on the wire.
    public func workspaceTasks() throws -> [AgentTask] { try read { try journal.workspaceTasks() } }
    func workspaceImport() throws -> RuntimeLegacyManifest? { try journal.workspaceImport() }
    func importWorkspace(_ source: RuntimeLegacySource) throws {
        guard !closed, !closing, !blocked else { throw RuntimeFailure.notReady }
        try mutate { try journal.importWorkspace(source) }
        workspaceSource = source.manifest
    }
    private func checkWorkspaceSource() throws {
        try localSourceCheck?()
        if let parallelSource {
            guard try RuntimeParallelSource(directory: URL(fileURLWithPath: parallelSource.root)).manifest == parallelSource else { throw RuntimeFailure.storageBlocked }
        }
        guard let workspaceSource else { return }
        let directory = URL(fileURLWithPath: workspaceSource.source).deletingLastPathComponent()
        guard try RuntimeLegacySource(directory: directory).manifest == workspaceSource else { throw RuntimeFailure.storageBlocked }
    }
    /// Bound once initialization has read back the authoritative journal IDs, before returning the engine.
    func bindLocalSourceCheck(_ check: @escaping @Sendable () throws -> Void) throws {
        guard freshLocal, !closed, !closing, jobs.isEmpty, approvalWriters.isEmpty else { throw RuntimeFailure.notReady }
        try check()
        localSourceCheck = check
    }
    func ensureSharedStartCapacity() throws { try journal.ensureSharedStartCapacity() }
    func parallelImport() throws -> RuntimeParallelManifest? { try journal.parallelImport() }
    func importParallel(_ source: RuntimeParallelSource) throws {
        guard !closed, !closing, !blocked else { throw RuntimeFailure.notReady }
        try mutate { try journal.importParallel(source) }; parallelSource = source.manifest
    }
    func parallelGroups() throws -> [ParallelWorktreeGroup] { try read { try journal.parallelGroups() } }
    func saveParallelGroups(_ groups: [ParallelWorktreeGroup]) throws {
        guard !closed, !closing, !blocked else { throw RuntimeFailure.notReady }
        try checkWorkspaceSource(); try mutate { try journal.saveParallelGroups(groups) }
    }
    public func saveWorkspaceTask(_ task: AgentTask) throws {
        guard !closed, !closing, !blocked else { throw RuntimeFailure.notReady }
        try mutate { try journal.saveWorkspaceTask(task) }
    }
    /// No suspension between final revision validation and the accepting transaction.
    func inspectOperation(_ command: RuntimeCommand) throws -> (hash: String, receipt: RuntimeReceipt?) {
        guard !workspaceDraining, !closed, !closing else { throw RuntimeFailure.notReady }
        let snapshot = try self.snapshot()
        guard command.storageID == snapshot.storageID, command.workspaceID == snapshot.workspaceID else { throw RuntimeFailure.invalidScope }
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
        let bytes = try encoder.encode(command)
        guard bytes.count <= RuntimeLimits.maxPayload else { throw RuntimeFailure.payloadTooLarge }
        let hash = SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
        do {
            let receipt = try queryReceipt(command.commandID)
            guard receipt.payloadHash == hash else { throw RuntimeFailure.conflict }
            return (hash, receipt)
        } catch RuntimeFailure.notFound {}
        guard command.serviceEpoch == serviceEpoch else { throw RuntimeFailure.staleEpoch }
        guard command.expectedRevision == snapshot.revision else { throw RuntimeFailure.staleRevision }
        guard !blocked else { throw RuntimeFailure.storageBlocked }
        try checkWorkspaceSource(); try journal.ensureInputCapacity()
        return (hash, nil)
    }
    func commitTaskOperation(_ command: RuntimeCommand, task: AgentTask) throws -> RuntimeReceipt {
        let inspected = try inspectOperation(command)
        if let receipt = inspected.receipt { return receipt }
        let target: UUID
        switch command.workspaceMutation {
        case .refresh(let taskID, let runID), .feedback(let taskID, let runID, _, _):
            guard taskID == task.id else { throw RuntimeFailure.invalidScope }
            target = runID
        case .confirm(let taskID, let experienceID, _, _, _), .dismiss(let taskID, let experienceID):
            guard taskID == task.id, let draft = task.experiences?.first(where: { $0.id == experienceID }) else { throw RuntimeFailure.invalidScope }
            target = draft.evidence.runID
        default: throw RuntimeFailure.malformed
        }
        guard task.runs.contains(where: { $0.id == target }) else { throw RuntimeFailure.invalidScope }
        return try mutate { try journal.acceptOperation(command, hash: inspected.hash, target: target, task: task) }
    }
    func beginParallelOperation(_ command: RuntimeCommand, groupID: UUID) throws -> RuntimeReceipt {
        let inspected = try inspectOperation(command)
        if let receipt = inspected.receipt { return receipt }
        return try mutate { try journal.acceptOperation(command, hash: inspected.hash, target: groupID, groupID: groupID, dispatching: true) }
    }
    func settleOperation(_ id: UUID, delivery: RuntimeReceipt.Delivery, failure: RuntimeFailure? = nil) throws -> RuntimeReceipt {
        try mutate { try journal.settleOperation(id, delivery: delivery, failure: failure) }
    }
    func parallelConfirmation(_ key: String) throws -> Data? { try read { try journal.parallelConfirmation(key) } }
    func saveParallelConfirmation(_ key: String, value: Data) throws {
        guard !closed, !closing, !blocked else { throw RuntimeFailure.notReady }
        try checkWorkspaceSource(); try mutate { try journal.saveParallelConfirmation(key, value: value) }
    }
    public func beginWorkspaceRun(task: AgentTask, runID: UUID, prompt: String,
                                  execution: any RuntimeExecution, command original: RuntimeCommand? = nil) throws -> RuntimeReceipt {
        guard !workspaceDraining, !closed, !closing, !blocked, prompt.utf8.count <= 131_072,
              !prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let agent = task.runs.first(where: { $0.id == runID }), agent.state == .preparing else { throw RuntimeFailure.notReady }
        try checkWorkspaceSource()
        try journal.ensureInputCapacity()
        if freshLocal { try journal.ensureSharedStartCapacity() }
        let snapshot = try self.snapshot()
        if parallelSource != nil {
            let ids = Set(try journal.workspaceTasks().filter { $0.workspace == task.workspace }.flatMap(\.runs).map(\.id))
            guard !snapshot.runs.contains(where: { ids.contains($0.id) && ($0.state.isActive || $0.state == .unknown) }) else { throw RuntimeFailure.workspaceBusy }
        } else {
        guard !snapshot.runs.contains(where: { $0.state.isActive || $0.state == .unknown }) else { throw RuntimeFailure.workspaceBusy }
        }
        let command = original ?? RuntimeCommand(kind: .startTask, storageID: snapshot.storageID, serviceEpoch: serviceEpoch,
            workspaceID: snapshot.workspaceID, expectedRevision: snapshot.revision, startTask: .init(goal: prompt))
        let inspected = try inspectOperation(command)
        if let receipt = inspected.receipt { return receipt }
        let run = RuntimeRunSnapshot(id: runID, commandID: command.commandID, goal: prompt)
        let receipt = try mutate { try journal.accept(command, hash: inspected.hash, run: run, isNew: true, workspaceTask: task, sharedStart: freshLocal) }
        let readerID = UUID()
        outputLeases[readerID] = run.id; workspaceOutputLeases[run.id] = readerID
        jobs[run.id] = Task { [weak self] in await self?.perform(run, execution: execution) }
        return receipt
    }

    public func execute(_ command: RuntimeCommand) async throws -> RuntimeReceipt {
        try await executeCommand(command, admission: nil, attempt: CommandAttempt())
    }
    private final class CommandAttempt {
        var absent = false
        var transactionAttempted = false
        var gateInvoked = false
    }
    /// Only this actor owns the journal proof that an ID has not reached acceptance.
    func execute(_ command: RuntimeCommand, admission: any RuntimeCommandAdmission) async throws -> RuntimeReceipt {
        let attempt = CommandAttempt()
        do {
            do { _ = try queryReceipt(command.commandID) }
            catch RuntimeFailure.notFound { attempt.absent = true }
            guard command.kind == .answerApproval || command.kind == .interruptRun else { throw RuntimeFailure.unsupported }
            return try await executeCommand(command, admission: admission, attempt: attempt)
        } catch {
            let hasAnswers = !(command.approvalAnswer?.answers.isEmpty ?? true) || command.terminalInput?.bytes != nil
            let staleSecret = hasAnswers && command.serviceEpoch != serviceEpoch
            let code = (error as? RuntimeFailure) ?? ((error as? RuntimeAdmissionDenied) != nil ? .accessChanged : .storageBlocked)
            throw RuntimeCommandFailure(code: code, commandID: command.commandID,
                acceptance: attempt.absent && !attempt.transactionAttempted && !staleSecret &&
                    (!attempt.gateInvoked || (error as? RuntimeAdmissionDenied) != nil) ? .rejectedBeforeCommit : .uncertain)
        }
    }
    private func accept(_ admission: (any RuntimeCommandAdmission)?, attempt: CommandAttempt,
                        _ body: () throws -> RuntimeReceipt) throws -> RuntimeReceipt {
        if let admission {
            attempt.gateInvoked = true
            return try admission.commit { attempt.transactionAttempted = true; return try body() }
        }
        attempt.transactionAttempted = true
        return try body()
    }
    private func executeCommand(_ command: RuntimeCommand, admission: (any RuntimeCommandAdmission)?, attempt: CommandAttempt) async throws -> RuntimeReceipt {
        guard command.workspaceMutation == nil, command.parallelMutation == nil, command.workspaceRoute == nil else { throw RuntimeFailure.unsupported }
        guard !workspaceDraining, !closed, !closing else { throw RuntimeFailure.notReady }
        let snapshot = try self.snapshot()
        guard command.storageID == snapshot.storageID, command.workspaceID == snapshot.workspaceID else { throw RuntimeFailure.invalidScope }
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
        let payload = try encoder.encode(command)
        guard payload.count <= RuntimeLimits.maxPayload else { throw RuntimeFailure.payloadTooLarge }
        let hasAnswers = !(command.approvalAnswer?.answers.isEmpty ?? true) || command.terminalInput?.bytes != nil
        // Answer digests use an epoch-only memory key. Old secret mutations are never
        // replayed after restart; clients may query the redacted receipt instead.
        if hasAnswers, command.serviceEpoch != serviceEpoch { throw RuntimeFailure.staleEpoch }
        let hash = hasAnswers ? keyedDigest(payload) : SHA256.hash(data: payload).map { String(format: "%02x", $0) }.joined()
        // Exact retries are reads, including after an epoch change. Never redispatch them.
        do {
            let receipt = try queryReceipt(command.commandID)
            guard receipt.payloadHash == hash else { throw RuntimeFailure.conflict }
            if command.kind == .purgeRunOutput {
                try mutate { try journal.checkpointPurgedOutput(receipt.runID) }
                quotaBlocked = (try? journal.ensureInputCapacity()) == nil
            }
            return receipt
        } catch RuntimeFailure.notFound {}
        guard command.serviceEpoch == serviceEpoch else { throw RuntimeFailure.staleEpoch }
        if command.kind != .interruptRun && command.kind != .purgeRunOutput {
            try journal.ensureInputCapacity()
        }
        if command.kind == .answerApproval, let answer = command.approvalAnswer {
            return try await answerApproval(command, answer: answer, hash: hash, snapshot: snapshot, admission: admission, attempt: attempt)
        }
        if command.kind == .terminalInput || command.kind == .terminalResize {
            return try await deliverTerminal(command, hash: hash)
        }
        guard command.terminalInput == nil else { throw RuntimeFailure.malformed }
        guard command.expectedRevision == snapshot.revision else { throw RuntimeFailure.staleRevision }
        switch command.kind {
        case .purgeRunOutput:
            try checkWorkspaceSource()
            guard command.startTask == nil, command.approvalAnswer == nil, let id = command.runID else { throw RuntimeFailure.malformed }
            guard jobs[id] == nil, handles[id] == nil, !outputLeases.values.contains(id), !terminalLeases.values.contains(id) else { throw RuntimeFailure.workspaceBusy }
            let run = try read { try journal.run(id) }
            if let process = run.process {
                // Conservative: even a reused PID/group or an unreadable identity blocks deletion.
                guard process.pid > 0, process.pgid > 1,
                      kill(process.pid, 0) == -1, errno == ESRCH,
                      kill(-process.pgid, 0) == -1, errno == ESRCH else { throw RuntimeFailure.workspaceBusy }
            }
            let receipt = try mutate { try journal.purgeOutput(command, hash: hash) }
            try mutate { try journal.checkpointPurgedOutput(id) }
            quotaBlocked = (try? journal.ensureInputCapacity()) == nil
            return receipt
        case .startTask:
            guard !blocked else { throw RuntimeFailure.storageBlocked }
            guard command.runID == nil, command.approvalAnswer == nil, let request = command.startTask,
                  !request.goal.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  request.goal.utf8.count <= 4096, !request.goal.utf8.contains(0) else { throw RuntimeFailure.malformed }
            guard !snapshot.runs.contains(where: { $0.state.isActive || $0.state == .unknown }) else { throw RuntimeFailure.workspaceBusy }
            let run = RuntimeRunSnapshot(commandID: command.commandID, goal: request.goal)
            let receipt = try mutate { try journal.accept(command, hash: hash, run: run, isNew: true) }
            jobs[run.id] = Task { [weak self] in await self?.perform(run) }
            return receipt
        case .interruptRun:
            guard command.startTask == nil, command.approvalAnswer == nil, let id = command.runID else { throw RuntimeFailure.malformed }
            var run = try read { try journal.run(id) }
            guard run.state.isActive, jobs[id] != nil else { throw RuntimeFailure.notReady }
            run.state = .stopping
            let receipt: RuntimeReceipt
            do { receipt = try accept(admission, attempt: attempt) { try mutate { try journal.accept(command, hash: hash, run: run, isNew: false) } } }
            catch let denial as RuntimeAdmissionDenied { throw denial }
            catch {
                // The scoped, owned stop remains available when durable recording fails.
                // Throw the storage error: never return a manufactured success receipt.
                stopOwnedRun(id)
                await revokeApprovals(run)
                throw error
            }
            await revokeApprovals(run)
            await handles[id]?.interrupt()
            return receipt
        default: throw RuntimeFailure.unsupported
        }
    }

    /// Trusted provider callback, never exposed as a wire mutation. Pending state is
    /// durable before it is visible in a snapshot. Raw response bytes stay in the writer.
    public func registerApproval(_ approval: RuntimeApproval, writer: any RuntimeApprovalWriter) throws {
        guard !closed, !closing, !blocked else { throw RuntimeFailure.notReady }
        let snapshot = try self.snapshot()
        let scope = approval.scope
        guard ["item/commandExecution/requestApproval", "item/fileChange/requestApproval", "item/permissions/requestApproval", "item/tool/requestUserInput"].contains(scope.method) else { throw RuntimeFailure.unsupported }
        guard scope.storageID == snapshot.storageID, scope.workspaceID == snapshot.workspaceID,
              scope.serviceEpoch == serviceEpoch, !scope.providerSessionID.isEmpty, !scope.turnID.isEmpty,
              scope.approvalRevision > 0, scope.targetHash.range(of: "^[0-9a-f]{64}$", options: .regularExpression) != nil,
              let run = snapshot.runs.first(where: { $0.id == scope.runID }), run.generation == scope.runGeneration,
              run.state == .running, run.providerSessionID == nil || run.providerSessionID == scope.providerSessionID else { throw RuntimeFailure.invalidScope }
        guard approval.state == .pending, approval.expiresAt > Date(),
              approval.detail.utf8.count <= 65_536, approval.questions.count <= 64,
              Set(approval.questions.map(\.id)).count == approval.questions.count,
              approval.questions.allSatisfy({ !$0.id.isEmpty && $0.text.utf8.count <= 16_384 }) else { throw RuntimeFailure.malformed }
        guard !(snapshot.approvals ?? []).contains(where: { $0.id == approval.id ||
            ($0.scope.providerConnectionGeneration == scope.providerConnectionGeneration && $0.scope.wireID == scope.wireID) }) else { throw RuntimeFailure.conflict }
        try mutate { try journal.insertApproval(approval) }
        approvalWriters[approval.id] = writer
        approvalScopes[approval.id] = approval.scope
        approvalDeadlines[approval.id] = DispatchTime.now().uptimeNanoseconds + UInt64(min(600, max(0, approval.expiresAt.timeIntervalSinceNow)) * 1_000_000_000)
    }

    private func answerApproval(_ command: RuntimeCommand, answer: RuntimeApprovalAnswer, hash: String,
                                snapshot: RuntimeSnapshot, admission: (any RuntimeCommandAdmission)?, attempt: CommandAttempt) async throws -> RuntimeReceipt {
        try checkWorkspaceSource()
        guard !blocked else { throw RuntimeFailure.storageBlocked }
        let record = try read { try journal.approvalRecord(answer.approvalID) }
        let approval = record.approval
        guard answer.scope == approval.scope, command.runID == approval.scope.runID, command.startTask == nil, command.terminalInput == nil else { throw RuntimeFailure.invalidScope }
        if record.commandID != nil { throw RuntimeFailure.alreadyDecided }
        guard let run = snapshot.runs.first(where: { $0.id == approval.scope.runID }), run.state == .running,
              run.generation == approval.scope.runGeneration else { throw RuntimeFailure.invalidScope }
        guard approval.state != .invalidated, approval.expiresAt > Date(),
              let deadline = approvalDeadlines[approval.id], deadline > DispatchTime.now().uptimeNanoseconds else { throw RuntimeFailure.notReady }
        guard !answer.allow || approval.canAllow else { throw RuntimeFailure.malformed }
        if approval.scope.method == "item/tool/requestUserInput", answer.allow {
            guard !approval.questions.isEmpty, Set(answer.answers.keys) == Set(approval.questions.map(\.id)),
                  approval.questions.allSatisfy({ !(answer.answers[$0.id] ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) else { throw RuntimeFailure.malformed }
        } else if !answer.answers.isEmpty { throw RuntimeFailure.malformed }
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
        let digest = keyedDigest(try encoder.encode(answer))
        guard command.expectedRevision == snapshot.revision else { throw RuntimeFailure.staleRevision }
        guard approval.state == .pending, let writer = approvalWriters[approval.id] else { throw RuntimeFailure.notReady }
        let claimID = UUID()
        try approvalCheckpoint(.beforeClaim)
        _ = try accept(admission, attempt: attempt) { try mutate { try journal.claimApproval(command, hash: hash, record: record, digest: digest, claimID: claimID) } }
        try approvalCheckpoint(.afterClaim)
        _ = try mutate { try journal.settleApproval(command.commandID, delivery: .dispatching) }
        try approvalCheckpoint(.beforeWrite)
        activeWrites += 1
        defer {
            activeWrites -= 1
            if activeWrites == 0 {
                let waiters = writeDrainWaiters; writeDrainWaiters.removeAll()
                for waiter in waiters { waiter.resume() }
            }
        }
        let delivery = await writer.writeIfCurrent(answer, approval: approval, claimID: claimID)
        try approvalCheckpoint(.afterWrite)
        // The writer checked its current connection/scope at the actual syscall. Its
        // result may be less certain than the durable decision and never causes retry.
        let settled = delivery == .written && observedApprovals.contains(approval.id) ? .observed : delivery
        let receipt = try mutate { try journal.settleApproval(command.commandID, delivery: settled) }
        try approvalCheckpoint(.afterSettlement)
        return receipt
    }

    private func persistSession(_ id: String, runID: UUID, generation: UUID) throws {
        guard !closed, !closing, !blocked, !id.isEmpty, id.utf8.count <= 4096 else { throw RuntimeFailure.notReady }
        var run = try read { try journal.run(runID) }
        guard run.generation == generation, run.state == .running,
              run.providerSessionID == nil || run.providerSessionID == id else { throw RuntimeFailure.invalidScope }
        run.providerSessionID = id
        try mutate { try journal.transition(run, delivery: .written) }
    }

    private func observeApproval(_ scope: RuntimeApprovalScope) throws {
        let records = try read { try journal.approvalRecords() }
        guard let record = records.first(where: { $0.approval.scope == scope }),
              let commandID = record.commandID else { throw RuntimeFailure.invalidScope }
        let receipt = try queryReceipt(commandID)
        guard receipt.delivery == .dispatching || receipt.delivery == .written else { return }
        observedApprovals.insert(record.approval.id)
        if receipt.delivery == .written { _ = try mutate { try journal.settleApproval(commandID, delivery: .observed) } }
    }
    private func publishOutput(_ bytes: Data, runID: UUID, generation: UUID) throws {
        guard !closed, !closing, !blocked else { throw RuntimeFailure.notReady }
        let run = try read { try journal.run(runID) }
        guard run.generation == generation, run.state == .running || run.state == .stopping else { throw RuntimeFailure.invalidScope }
        try mutate { try journal.appendProviderOutput(runID: runID, bytes: bytes) }
    }
    private func publishTerminal(_ bytes: Data?, size: RuntimeTerminalSize?, required: Bool, runID: UUID, generation: UUID) throws {
        guard !closed, !closing, !blocked else { throw RuntimeFailure.notReady }
        var run = try read { try journal.run(runID) }
        guard run.generation == generation, run.state == .running || run.state == .stopping else { throw RuntimeFailure.invalidScope }
        if required { run.terminalClientRequired = true }
        try mutate { try journal.appendTerminal(run: run, bytes: bytes, size: size, required: required) }
    }
    private func keyedDigest(_ bytes: Data) -> String {
        HMAC<SHA256>.authenticationCode(for: bytes, using: answerKey).map { String(format: "%02x", $0) }.joined()
    }
    private func revokeApprovals(_ run: RuntimeRunSnapshot) async {
        await revokeApprovals(runID: run.id, generation: run.generation)
    }
    private func revokeApprovals(runID: UUID, generation: UUID) async {
        // Memory owns the safety path even when the journal cannot be read.
        let scopes = approvalScopes
        for (id, scope) in scopes where scope.runID == runID && scope.runGeneration == generation {
            await approvalWriters[id]?.invalidate(runID: runID, generation: generation)
            approvalWriters.removeValue(forKey: id)
            approvalScopes.removeValue(forKey: id)
            approvalDeadlines.removeValue(forKey: id)
        }
        do { try mutate { try journal.invalidateApprovals(runID: runID) } }
        catch { blocked = true }
    }

    private func perform(_ initial: RuntimeRunSnapshot, execution override: (any RuntimeExecution)? = nil) async {
        var handle: (any PreparedRuntimeExecution)?
        var sentGO = false
        defer {
            handles.removeValue(forKey: initial.id); jobs.removeValue(forKey: initial.id)
            terminalLeases = terminalLeases.filter { $0.value != initial.id }
        }
        do {
            let snapshot = try self.snapshot()
            guard let storageID = snapshot.storageID, let workspaceID = snapshot.workspaceID else { throw RuntimeFailure.invalidScope }
            let context = RuntimeExecutionContext(run: initial, taskID: try journal.workspaceTaskID(runID: initial.id) ?? initial.commandID, storageID: storageID, workspaceID: workspaceID,
                serviceEpoch: serviceEpoch,
                persistSession: { [weak self] id in
                    guard let self else { throw RuntimeFailure.notReady }
                    try await self.persistSession(id, runID: initial.id, generation: initial.generation)
                }, registerApproval: { [weak self] approval, writer in
                    guard let self else { throw RuntimeFailure.notReady }
                    try await self.registerApproval(approval, writer: writer)
                }, invalidateApprovals: { [weak self] in await self?.revokeApprovals(initial) },
                observeApproval: { [weak self] scope in
                    guard let self else { throw RuntimeFailure.notReady }
                    try await self.observeApproval(scope)
                }, publishTerminal: { [weak self] bytes, size, required in
                    guard let self else { throw RuntimeFailure.notReady }
                    try await self.publishTerminal(bytes, size: size, required: required, runID: initial.id, generation: initial.generation)
                }, publishOutput: { [weak self] bytes in
                    guard let self else { throw RuntimeFailure.notReady }
                    try await self.publishOutput(bytes, runID: initial.id, generation: initial.generation)
                })
            let prepared = try await (override ?? execution).prepare(context: context)
            handle = prepared
            // Preparation/auth may yield. Recheck immutable legacy evidence before dispatch.
            try checkWorkspaceSource()
            try journal.ensureInputCapacity()
            var run = try journal.run(initial.id)
            guard !closed, !closing, !workspaceDraining, !blocked, !Task.isCancelled, run.generation == initial.generation, run.state == .preparing else {
                let stopped = prepared.stop()
                try finishCancelled(run, stopped: stopped, sentGO: false)
                return
            }
            handles[run.id] = prepared
            run.providerSessionID = prepared.sessionID
            run.claudeResponseCursor = prepared.responseCursor
            run.process = prepared.identity
            run.state = .running
            // No await between generation check, durable dispatch intent and GO.
            try mutate { try journal.transition(run, delivery: .dispatching) }
            sentGO = true // If GO fails/partially writes, its effect is uncertain.
            try prepared.start()
            try mutate { try journal.transition(run, delivery: .written) }
            let result = try await prepared.collect()
            await revokeApprovals(initial)
            run = try journal.run(initial.id)
            guard run.generation == initial.generation else { return }
            run.responseNotice = result.responseNotice
            if let response = result.assistantResponse {
                var preview = Data(response.utf8.prefix(4096))
                while String(data: preview, encoding: .utf8) == nil { preview.removeLast() }
                run.assistantResponse = String(decoding: preview, as: UTF8.self)
                run.assistantResponseTruncated = preview.count < response.utf8.count
                if run.assistantResponseTruncated == true {
                    run.responseNotice = "응답 미리보기 일부만 표시합니다. 전체 응답은 정확한 원문 파일과 cursor로 확인하세요."
                }
            }
            run.exitCode = result.exitCode
            run.outputTruncated = result.truncated
            run.state = result.interrupted ? .interrupted : result.exitCode == 0 && !result.truncated ? .exited : .failed
            try mutate { try journal.transition(run, delivery: .observed,
                output: [(.stdout, result.stdout), (.stderr, result.stderr)], assistantResponse: result.assistantResponse) }
        } catch {
            let stopped = handle?.stop() ?? true
            await revokeApprovals(initial)
            do {
                var run = try journal.run(initial.id)
                if Task.isCancelled || run.state == .stopping {
                    try finishCancelled(run, stopped: stopped, sentGO: sentGO)
                } else {
                    run.state = stopped && (!sentGO || (error as? RuntimeFailure) == .quotaExceeded) ? .failed : .unknown
                    run.responseNotice = error.localizedDescription
                    try mutate { try journal.transition(run, delivery: sentGO ? .unknown : .notDispatched) }
                }
            } catch { blocked = true }
        }
    }
    private func finishCancelled(_ run: RuntimeRunSnapshot, stopped: Bool, sentGO: Bool) throws {
        var run = run
        run.state = stopped ? .interrupted : .unknown
        try mutate { try journal.transition(run, delivery: sentGO ? .unknown : .notDispatched) }
    }
    private func stopOwnedRun(_ id: UUID) {
        jobs[id]?.cancel()
        if let handle = handles[id] { _ = handle.stop() }
    }

    func stopAllWorkspaceExecutions() async {
        workspaceDraining = true
        let pending = Array(jobs.values)
        // Revoke queued input before synchronous stop/reaping can delay this actor.
        // workspaceDraining also prevents preparation from sending GO while we yield.
        for scope in Array(approvalScopes.values) { await revokeApprovals(runID: scope.runID, generation: scope.runGeneration) }
        for job in pending { job.cancel() }
        for handle in handles.values { _ = handle.stop() }
        for job in pending { await job.value }
    }

    /// App process shutdown is explicit; disconnecting a view/transport never calls this.
    public func shutdown() async {
        guard !closed else { return }
        if closing {
            await withCheckedContinuation { shutdownWaiters.append($0) }
            return
        }
        closing = true
        let pending = Array(jobs.values)
        // Memory owns revocation even if the journal is unreadable. Do it before
        // cancellation/stop can wait for an owned child or its collection lock.
        for scope in Array(approvalScopes.values) { await revokeApprovals(runID: scope.runID, generation: scope.runGeneration) }
        for job in pending { job.cancel() }
        for handle in handles.values { _ = handle.stop() }
        if activeWrites > 0 { await withCheckedContinuation { writeDrainWaiters.append($0) } }
        for job in pending { await job.value }
        outputLeases.removeAll()
        journal.close()
        writer.release()
        closed = true
        closing = false
        let waiters = shutdownWaiters
        shutdownWaiters.removeAll()
        for waiter in waiters { waiter.resume() }
    }
    public func attachOutput(runID: UUID) async throws -> RuntimeOutputLease {
        guard !closed, !closing, outputLeases.count < 128 else { throw RuntimeFailure.notReady }
        let run = try read { try journal.run(runID) }
        guard run.outputStatus?.coverage != .purged else { throw RuntimeFailure.notFound }
        let lease = RuntimeOutputLease(runID: runID)
        outputLeases[lease.leaseID] = runID
        return lease
    }
    public func releaseOutput(leaseID: UUID) async throws { outputLeases.removeValue(forKey: leaseID) }
    func finishWorkspaceFinalization(runID: UUID) {
        if let id = workspaceOutputLeases.removeValue(forKey: runID) { outputLeases.removeValue(forKey: id) }
    }

    public func attachTerminal(runID: UUID) async throws -> RuntimeTerminalLease {
        guard !closed, !closing, !blocked else { throw RuntimeFailure.notReady }
        let run = try read { try journal.run(runID) }
        guard run.state == .running else { throw RuntimeFailure.notReady }
        guard let terminal = handles[runID]?.terminal else { throw RuntimeFailure.unsupported }
        let lease = try await terminal.attach()
        // An interrupt/drain may have arrived while the adapter actor was being awaited.
        do {
            guard !closed, !closing, !blocked, try read({ try journal.run(runID) }).state == .running else {
                throw RuntimeFailure.notReady
            }
            terminalLeases[lease.leaseID] = runID
            return lease
        } catch {
            try? await terminal.release(lease.leaseID)
            if (error as? RuntimeFailure) == .storageBlocked { stopOwnedRun(runID) }
            throw error
        }
    }
    public func releaseTerminal(leaseID: UUID) async throws {
        guard let id = terminalLeases.removeValue(forKey: leaseID), let terminal = handles[id]?.terminal else { throw RuntimeFailure.invalidScope }
        try await terminal.release(leaseID)
    }
    private func deliverTerminal(_ command: RuntimeCommand, hash: String) async throws -> RuntimeReceipt {
        guard !blocked else { throw RuntimeFailure.storageBlocked }
        guard let id = command.runID, command.startTask == nil, command.approvalAnswer == nil,
              let input = command.terminalInput, terminalLeases[input.leaseID] == id,
              (command.kind == .terminalInput ? input.bytes != nil && input.size == nil : input.bytes == nil && input.size != nil)
            else { throw RuntimeFailure.invalidScope }
        guard let terminal = handles[id]?.terminal else { throw RuntimeFailure.notReady }
        try await terminal.validate(input)
        let snapshot = try self.snapshot()
        guard !closing, command.expectedRevision == snapshot.revision else { throw RuntimeFailure.staleRevision }
        let run = try read { try journal.run(id) }
        guard run.state == .running else { throw RuntimeFailure.notReady }
        do { _ = try mutate { try journal.acceptTerminal(command, hash: hash, run: run) } }
        catch {
            if (error as? RuntimeFailure) == .storageBlocked { stopOwnedRun(id) }
            throw error
        }
        // No raw keys are stored. Final validation and syscall share the adapter actor.
        activeWrites += 1
        defer {
            activeWrites -= 1
            if activeWrites == 0 {
                let waiters = writeDrainWaiters; writeDrainWaiters.removeAll()
                for waiter in waiters { waiter.resume() }
            }
        }
        let delivery = await terminal.deliver(input)
        do { return try mutate { try journal.settleTerminal(command.commandID, delivery: delivery) } }
        catch { stopOwnedRun(id); throw error }
    }

    private func read<T>(_ operation: () throws -> T) throws -> T {
        do { return try operation() }
        catch { if (error as? RuntimeFailure) == .storageBlocked { blocked = true }; throw error }
    }
    private func mutate<T>(_ operation: () throws -> T) throws -> T {
        do { return try operation() }
        catch {
            if (error as? RuntimeFailure) == .storageBlocked { blocked = true }
            if (error as? RuntimeFailure) == .quotaExceeded { quotaBlocked = true }
            throw error
        }
    }
}
