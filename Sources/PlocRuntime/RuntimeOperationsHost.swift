import CryptoKit
import Foundation
import PlocCore
import PlocRuntimeProtocol

/// Trusted local configuration surrounds the bounded wire API; transport owns no execution state.
public actor RuntimeOperationsHost: RuntimeHost {
    let host: InProcessRuntimeHost
    let workspace: RuntimeWorkspaceEngine?
    let parallel: RuntimeParallelEngine?
    private var repositories: [UUID: URL]
    private var parallelBusy = false
    private var parallelOperation: (id: UUID, task: Task<RuntimeReceipt, Error>)?
    private var archiveSuspended = false
    private var inFlightCommands = 0
    private var inFlightCommandIDs: [UUID: Int] = [:]
    /// Local folder selection only. This method is deliberately absent from RuntimeHost/wire.
    public func registerRepository(_ directory: URL) throws -> UUID {
        let path = RuntimePath.canonical(directory)
        guard directory.path == path else { throw RuntimeFailure.invalidScope }
        if let registration = workspace?.localRegistration {
            guard path == registration.repository.path else { throw RuntimeFailure.invalidScope }
            try registration.validate()
        } else { _ = try OwnedProcess.validateSyntheticRoot(directory) }
        if let existing = repositories.first(where: { $0.value.path == path }) { return existing.key }
        let id = UUID(); repositories[id] = directory; return id
    }
    public init(workspace: RuntimeWorkspaceEngine, repositories: [UUID: URL]) {
        self.workspace = workspace; parallel = nil; host = workspace.host; self.repositories = repositories
    }
    public init(parallel: RuntimeParallelEngine, repositories: [UUID: URL]) {
        self.parallel = parallel; workspace = nil; host = parallel.host; self.repositories = repositories
    }
    public func handshake(protocolMajor: Int) async throws -> RuntimeHandshake {
        let handshake = try await host.handshake(protocolMajor: protocolMajor)
        return .init(serviceEpoch: handshake.serviceEpoch, schemaMajor: handshake.schemaMajor,
            capabilities: handshake.capabilities.filter { $0 != .syntheticExecution } + [.workspaceOperations] + (parallel == nil ? [] : [.parallelOperations]))
    }
    public func health() async throws -> RuntimeHealth { await host.health() }
    public func execute(_ command: RuntimeCommand) async throws -> RuntimeReceipt {
        try await executeCommand(command, waitForParallel: true)
    }
    public func accept(_ command: RuntimeCommand) async throws -> RuntimeReceipt {
        try await executeCommand(command, waitForParallel: false)
    }
    private func executeCommand(_ command: RuntimeCommand, waitForParallel: Bool) async throws -> RuntimeReceipt {
        guard !archiveSuspended else { throw RuntimeFailure.workspaceBusy }
        beginCommand(command.commandID); defer { endCommand(command.commandID) }
        if workspace?.localRegistration != nil {
            if case .start = command.workspaceMutation {} else {
                guard command.kind == .answerApproval || command.kind == .interruptRun else { throw RuntimeFailure.unsupported }
            }
        }
        if let mutation = command.parallelMutation {
            return try await executeParallel(command, mutation: mutation, waitForCompletion: waitForParallel)
        }
        guard let mutation = command.workspaceMutation else {
            guard command.kind != .startTask else { throw RuntimeFailure.malformed }
            return try await host.execute(command)
        }
        guard command.kind == mutation.kind, command.startTask == nil, command.runID == nil,
              command.approvalAnswer == nil, command.terminalInput == nil else { throw RuntimeFailure.malformed }
        if let receipt = try await host.inspectOperation(command).receipt { return receipt }
        let engine = try await engine(command.workspaceRoute ?? .single)
        guard !parallelBusy else { throw RuntimeFailure.workspaceBusy }
        switch mutation {
        case .start(let repositoryID, let goal, let provider, let excluding):
            guard let repository = repositories[repositoryID] else { throw RuntimeFailure.invalidScope }
            var path = repository.path
            var purpose: AgentRunPurpose = .implementation
            var context: String?
            if case .lane(let groupID, let lane) = command.workspaceRoute {
                guard let parallel, let group = try await parallel.groups().first(where: { $0.id == groupID }),
                      RuntimePath.canonical(repository) == group.repository else { throw RuntimeFailure.invalidScope }
                if lane == .integration {
                    guard group.state == .needsReview, let integration = group.integrationPath else { throw RuntimeFailure.notReady }
                    path = integration; purpose = .review
                    context = try await ParallelIntegrationReview.prompt(group: group,
                        current: WorkspaceReview.capture(directory: URL(fileURLWithPath: path)))
                } else {
                    guard provider.rawValue == lane.rawValue else { throw RuntimeFailure.invalidScope }
                    path = lane == .codex ? group.codexPath : group.claudePath
                }
            }
            _ = try await engine.start(workspace: path, goal: goal, provider: provider == .codex ? .codex : .claude,
                purpose: purpose, contextPrompt: context, excluding: Set(excluding), command: command)
        case .resume(let taskID, let runID, let request):
            _ = try await engine.next(taskID: taskID, runID: runID, step: .resume(request), command: command)
        case .review(let taskID, let runID):
            _ = try await engine.next(taskID: taskID, runID: runID, step: .review, command: command)
        case .fix(let taskID, let runID, let feedback, let confirmed):
            _ = try await engine.next(taskID: taskID, runID: runID, step: .fix(feedback, confirmed: confirmed), command: command)
        case .refresh(let taskID, let runID):
            try await engine.refresh(taskID: taskID, runID: runID, command: command)
        case .confirm(let taskID, let id, let judgment, let condition, let reason):
            try await engine.confirmExperience(taskID: taskID, id: id, judgment: judgment, condition: condition, reason: reason, command: command)
        case .dismiss(let taskID, let id):
            try await engine.dismissExperience(taskID: taskID, id: id, command: command)
        case .feedback(let taskID, let runID, let id, let value):
            try await engine.recordFeedback(taskID: taskID, runID: runID, experienceID: id,
                feedback: value == .helpful ? .helpful : .notApplicable, command: command)
        }
        return try await host.queryReceipt(command.commandID)
    }
    /// Remote admission surrounds only the final synchronous journal acceptance transaction.
    public func execute(_ command: RuntimeCommand, admission: any RuntimeCommandAdmission) async throws -> RuntimeReceipt {
        guard !archiveSuspended, inFlightCommandIDs[command.commandID] == nil else {
            throw RuntimeCommandFailure(code: .workspaceBusy, commandID: command.commandID)
        }
        beginCommand(command.commandID); defer { endCommand(command.commandID) }
        return try await host.execute(command, admission: admission)
    }
    private func beginCommand(_ id: UUID) {
        inFlightCommands += 1
        inFlightCommandIDs[id, default: 0] += 1
    }
    private func endCommand(_ id: UUID) {
        inFlightCommands -= 1
        if let count = inFlightCommandIDs[id], count > 1 { inFlightCommandIDs[id] = count - 1 }
        else { inFlightCommandIDs.removeValue(forKey: id) }
    }
    private func engine(_ route: RuntimeWorkspaceRoute) async throws -> RuntimeWorkspaceEngine {
        switch route {
        case .single:
            guard let workspace else { throw RuntimeFailure.invalidScope }; return workspace
        case .lane(let groupID, let lane):
            guard let parallel, let selected = RuntimeParallelLane(rawValue: lane.rawValue) else { throw RuntimeFailure.invalidScope }
            return try await parallel.lane(groupID: groupID, lane: selected)
        case .previousIntegration: throw RuntimeFailure.invalidScope
        }
    }
    public func workspaceState(_ route: RuntimeWorkspaceRoute) async throws -> RuntimeWorkspaceProjection {
        let projection = try await projection(route)
        var size = 0
        for data in projection.tasks + projection.groups {
            size += ((data.count + 2) / 3) * 4 + 3
            guard size <= RuntimeLimits.maxPayload else { throw RuntimeFailure.payloadTooLarge }
        }
        guard try JSONEncoder().encode(RuntimeReply(workspace: projection)).count <= RuntimeLimits.maxPayload else { throw RuntimeFailure.payloadTooLarge }
        return projection
    }
    private func projection(_ route: RuntimeWorkspaceRoute) async throws -> RuntimeWorkspaceProjection {
        if case .previousIntegration(let groupID, let index) = route {
            guard let parallel, let group = try await parallel.groups().first(where: { $0.id == groupID }),
                  group.previousIntegrationPaths.indices.contains(index) else { throw RuntimeFailure.invalidScope }
            let tasks = try await parallel.previousReviews(groupID: groupID, path: group.previousIntegrationPaths[index])
            let health = await host.health()
            return try projection(tasks: tasks, activeRunID: nil, healthy: health.state == .ready, busy: false, notice: nil)
        }
        if route == .single, let parallel {
            let tasks = try await host.workspaceTasks(); let snapshot = try await host.snapshot()
            let health = await host.health()
            return try await projection(tasks: tasks, groups: parallel.groups(),
                activeRunID: snapshot.runs.first(where: { $0.state.isActive })?.id, healthy: health.state == .ready, busy: parallelBusy, notice: nil)
        }
        let state = try await engine(route).state()
        return try projection(tasks: state.tasks, activeRunID: state.activeRunID,
            healthy: state.healthy, busy: state.busy, notice: state.error)
    }
    private func projection(tasks: [AgentTask], groups: [ParallelWorktreeGroup] = [], activeRunID: UUID?,
                                   healthy: Bool, busy: Bool, notice: String?) throws -> RuntimeWorkspaceProjection {
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
        func documents<T: Encodable>(_ values: [T]) throws -> [Data] {
            try values.map { value in
                try encoder.encode(value)
            }
        }
        let projection = try RuntimeWorkspaceProjection(tasks: documents(tasks), groups: documents(groups), activeRunID: activeRunID,
            healthy: healthy, busy: busy, notice: notice)
        return projection
    }
    public func workspacePage(_ route: RuntimeWorkspaceRoute, cursor: RuntimeWorkspaceCursor?) async throws -> RuntimeWorkspacePage {
        let before = try await host.snapshot()
        let value = try await projection(route)
        let after = try await host.snapshot()
        guard before.revision == after.revision, before.eventSequence == after.eventSequence else { throw RuntimeFailure.staleRevision }
        guard let storageID = after.storageID, let workspaceID = after.workspaceID, let revision = after.revision else { throw RuntimeFailure.notReady }
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
        // Hash every complete document with a length prefix. No snapshot cache or truncated evidence.
        let documents = value.tasks + value.groups
        var hash = SHA256()
        for data in documents {
            hash.update(data: Data("\(data.count):".utf8)); hash.update(data: data)
        }
        hash.update(data: try encoder.encode(RuntimeWorkspaceProjection(tasks: [], activeRunID: value.activeRunID,
            healthy: value.healthy, busy: value.busy, notice: value.notice)))
        var current = RuntimeWorkspaceCursor(storageID: storageID, workspaceID: workspaceID, serviceEpoch: host.serviceEpoch,
            revision: revision, eventSequence: after.eventSequence, route: route,
            digest: hash.finalize().map { String(format: "%02x", $0) }.joined())
        if let cursor {
            guard cursor.storageID == storageID, cursor.workspaceID == workspaceID, cursor.route == route else { throw RuntimeFailure.invalidScope }
            guard cursor.serviceEpoch == current.serviceEpoch else { throw RuntimeFailure.staleEpoch }
            guard cursor.revision == revision, cursor.eventSequence == current.eventSequence, cursor.digest == current.digest else { throw RuntimeFailure.staleRevision }
            current.document = cursor.document; current.offset = cursor.offset
        }
        guard current.document >= 0, current.offset >= 0,
              documents.isEmpty ? (current.document == 0 && current.offset == 0) : documents.indices.contains(current.document) else { throw RuntimeFailure.malformed }
        let bytes: Data; let complete: Bool; var next: RuntimeWorkspaceCursor?
        if documents.isEmpty { bytes = Data(); complete = true }
        else {
            let document = documents[current.document]
            guard current.offset < document.count else { throw RuntimeFailure.malformed }
            let end = min(document.count, current.offset + 262_144)
            bytes = document.subdata(in: current.offset..<end); complete = end == document.count
            if !complete || current.document + 1 < documents.count {
                var following = current
                following.document += complete ? 1 : 0; following.offset = complete ? 0 : end
                next = following
            }
        }
        let page = RuntimeWorkspacePage(cursor: current, nextCursor: next, bytes: bytes, documentComplete: complete,
            taskCount: value.tasks.count, groupCount: value.groups.count, activeRunID: value.activeRunID,
            healthy: value.healthy, busy: value.busy, notice: value.notice,
            status: current.document == 0 && current.offset == 0
                ? .init(runs: after.runs.map(RuntimeWorkspaceRunStatus.init), approvals: after.approvals ?? []) : nil)
        guard try encoder.encode(RuntimeReply(workspacePage: page)).count <= RuntimeLimits.maxPayload else { throw RuntimeFailure.payloadTooLarge }
        return page
    }
    public func workspaceScope() async throws -> RuntimeWorkspaceScope {
        let snapshot = try await host.snapshot()
        guard let storageID = snapshot.storageID, let workspaceID = snapshot.workspaceID, let revision = snapshot.revision else { throw RuntimeFailure.notReady }
        return .init(storageID: storageID, workspaceID: workspaceID, serviceEpoch: host.serviceEpoch,
            revision: revision, eventSequence: snapshot.eventSequence)
    }
    private func executeParallel(_ command: RuntimeCommand, mutation: RuntimeParallelMutation,
                                 waitForCompletion: Bool) async throws -> RuntimeReceipt {
        guard command.kind == .parallelOperation, command.workspaceMutation == nil, command.workspaceRoute == nil,
              command.startTask == nil, command.runID == nil, command.approvalAnswer == nil, command.terminalInput == nil else { throw RuntimeFailure.malformed }
        if let receipt = try await host.inspectOperation(command).receipt { return receipt }
        guard let parallel else { throw RuntimeFailure.invalidScope }
        let groupID: UUID
        switch mutation {
        case .create(let repositoryID, _, _):
            guard repositories[repositoryID] != nil else { throw RuntimeFailure.invalidScope }
            groupID = command.commandID
        case .confirm(let id, let lane, _, _):
            guard lane != .integration else { throw RuntimeFailure.invalidScope }; groupID = id
        case .integrate(let id), .rebuild(let id), .continueIntegration(let id): groupID = id
        }
        if case .create = mutation {} else {
            guard try await parallel.groups().contains(where: { $0.id == groupID }) else { throw RuntimeFailure.invalidScope }
        }
        // Recheck after group lookup: actor reentrancy must not admit two jobs.
        guard !parallelBusy else { throw RuntimeFailure.workspaceBusy }
        parallelBusy = true
        do { try await parallel.reserveCommand() }
        catch { parallelBusy = false; throw error }
        let receipt: RuntimeReceipt
        do { receipt = try await host.beginParallelOperation(command, groupID: groupID) }
        catch { await parallel.releaseCommand(); parallelBusy = false; throw error }
        // The committed intent is the IPC result. Execution belongs to this owner,
        // so a cancelled waiter or disconnected transport cannot replay or drop it.
        let operation = Task { try await completeParallel(command, mutation: mutation, parallel: parallel, groupID: groupID) }
        parallelOperation = (command.commandID, operation)
        guard waitForCompletion else { return receipt }
        // Local execution retains its completion/error/cancellation contract.
        // Only the invocation that admitted this job can cancel its Git work.
        return try await withTaskCancellationHandler {
            try await operation.value
        } onCancel: { operation.cancel() }
    }
    private func completeParallel(_ command: RuntimeCommand, mutation: RuntimeParallelMutation,
                                  parallel: RuntimeParallelEngine, groupID: UUID) async throws -> RuntimeReceipt {
        let result: Result<RuntimeReceipt, Error>
        do {
            switch mutation {
            case .create(let repositoryID, let a, let b):
                guard let repository = repositories[repositoryID] else { throw RuntimeFailure.invalidScope }
                _ = try await parallel.create(repository: repository, codexGoal: a, claudeGoal: b, id: groupID)
            case .confirm(let id, let lane, let taskID, let runID):
                guard let selected = RuntimeParallelLane(rawValue: lane.rawValue) else { throw RuntimeFailure.invalidScope }
                try await parallel.confirm(groupID: id, lane: selected, taskID: taskID, runID: runID)
            case .integrate(let id): _ = try await parallel.integrate(groupID: id)
            case .rebuild(let id): _ = try await parallel.rebuild(groupID: id)
            case .continueIntegration(let id): _ = try await parallel.continueIntegration(groupID: id)
            }
            result = .success(try await host.settleOperation(command.commandID, delivery: .observed))
        } catch {
            // A committed intent survives even if result storage failed. Exact retry is query-only.
            _ = try? await host.settleOperation(command.commandID, delivery: .unknown,
                failure: (error as? RuntimeFailure) ?? .notReady)
            // If even unknown cannot be stored, the journal's storageBlocked
            // health ends remote completion waits; the original intent survives.
            result = .failure(error)
        }
        await parallel.releaseCommand()
        parallelBusy = false; parallelOperation = nil
        return try result.get()
    }
    public func queryReceipt(_ commandID: UUID) async throws -> RuntimeReceipt {
        let receipt = try await host.queryReceipt(commandID)
        if receipt.delivery != .dispatching, let operation = parallelOperation, operation.id == commandID {
            // A final receipt also observes completion of the owner's cleanup.
            _ = await operation.task.result
            return try await host.queryReceipt(commandID)
        }
        return receipt
    }
    func suspendForArchive() throws {
        guard !archiveSuspended, inFlightCommands == 0, !parallelBusy else { throw RuntimeFailure.workspaceBusy }
        archiveSuspended = true
    }
    func resumeAfterArchive() { archiveSuspended = false }
    func archiveCheckpoint() async throws -> RuntimeSnapshot {
        guard archiveSuspended, inFlightCommands == 0, !parallelBusy else { throw RuntimeFailure.workspaceBusy }
        if let workspace {
            try await workspace.validateSource()
            let state = try await workspace.state()
            guard state.activeRunID == nil, !state.busy, state.healthy, state.error == nil else { throw RuntimeFailure.notReady }
        }
        if let parallel {
            try await parallel.validateSource()
            guard try await parallel.groups().allSatisfy({ $0.state != .creating && $0.state != .integrating }) else { throw RuntimeFailure.notReady }
        }
        let snapshot = try await host.snapshot()
        let tasks = try await host.workspaceTasks()
        guard await host.health().state == .ready,
              !snapshot.runs.contains(where: { $0.state.isActive || $0.state == .unknown }),
              !tasks.flatMap(\.runs).contains(where: { $0.state.isActive || $0.state == .unknown || $0.hasUnresolvedProcess }) else { throw RuntimeFailure.notReady }
        return snapshot
    }
    func exportCompatibility(to destination: URL) async throws {
        guard archiveSuspended else { throw RuntimeFailure.notReady }
        if let workspace { try await workspace.exportLegacy(to: destination) }
        else if let parallel { try await parallel.exportLegacy(to: destination) }
        else { throw RuntimeFailure.invalidScope }
    }
    public func snapshot() async throws -> RuntimeSnapshot { try await host.snapshot() }
    public func events(after sequence: UInt64) async throws -> RuntimeEventPage { try await host.events(after: sequence) }
    public func attachTerminal(runID: UUID) async throws -> RuntimeTerminalLease { try await host.attachTerminal(runID: runID) }
    public func releaseTerminal(leaseID: UUID) async throws { try await host.releaseTerminal(leaseID: leaseID) }
    public func attachOutput(runID: UUID) async throws -> RuntimeOutputLease { try await host.attachOutput(runID: runID) }
    public func releaseOutput(leaseID: UUID) async throws { try await host.releaseOutput(leaseID: leaseID) }
}
