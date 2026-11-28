import Foundation
import PlocCore
import PlocRuntimeProtocol

public struct RuntimeWorkspaceCommandFailure: LocalizedError, Sendable {
    public let commandID: UUID
    public let failure: RuntimeFailure?
    public let message: String
    public var errorDescription: String? { message }
    public init(commandID: UUID, failure: RuntimeFailure?, message: String) {
        self.commandID = commandID; self.failure = failure; self.message = message
    }
}

public struct RuntimeClientWorkspaceState: Sendable {
    public let tasks: [AgentTask]
    public let groups: [ParallelWorktreeGroup]
    /// Status-only snapshot. Exact goals, responses and evidence are in tasks.
    public let snapshot: RuntimeSnapshot
    public let activeRunID: UUID?
    public let healthy: Bool
    public let busy: Bool
    public let error: String?
}

/// UI state stays in the app. This client owns neither providers nor a receipt cache.
public actor RuntimeWorkspaceClient {
    public nonisolated let host: any RuntimeHost
    public nonisolated let route: RuntimeWorkspaceRoute
    public private(set) var lastCommandID: UUID?
    private var connection: Task<RuntimeHandshake, Error>?
    private let connectionOwner: RuntimeWorkspaceClient?
    public init(host: any RuntimeHost, route: RuntimeWorkspaceRoute = .single) {
        self.host = host; self.route = route; connectionOwner = nil
    }
    private init(host: any RuntimeHost, route: RuntimeWorkspaceRoute, owner: RuntimeWorkspaceClient) {
        self.host = host; self.route = route; connectionOwner = owner
    }
    public func scoped(_ route: RuntimeWorkspaceRoute) -> RuntimeWorkspaceClient {
        .init(host: host, route: route, owner: connectionOwner ?? self)
    }
    private func connect() async throws -> RuntimeHandshake {
        if let connectionOwner { return try await connectionOwner.connect() }
        if connection == nil {
            let host = host
            connection = Task { try await host.handshake(protocolMajor: RuntimeLimits.protocolMajor) }
        }
        do { return try await connection!.value }
        catch { connection = nil; throw error }
    }
    public func state() async throws -> RuntimeClientWorkspaceState {
        _ = try await connect()
        // Read retries discard all partial documents. Mutations are never retried here.
        for attempt in 0..<3 {
            do { return try await readState() }
            catch RuntimeFailure.staleRevision where attempt < 2 { try Task.checkCancellation() }
        }
        throw RuntimeFailure.staleRevision
    }
    private func readState() async throws -> RuntimeClientWorkspaceState {
        var page = try await host.workspacePage(route, cursor: nil)
        let first = page
        guard first.cursor.route == route, first.cursor.document == 0, first.cursor.offset == 0,
              first.taskCount >= 0, first.groupCount >= 0, first.taskCount <= 4096,
              first.groupCount <= 4096 - first.taskCount else { throw RuntimeFailure.malformed }
        let count = first.taskCount + first.groupCount
        var tasks: [AgentTask] = []; var groups: [ParallelWorktreeGroup] = []
        var document = Data(); var totalBytes = 0
        while true {
            try Task.checkCancellation()
            guard page.taskCount == first.taskCount, page.groupCount == first.groupCount,
                  page.bytes.count <= 262_144 else { throw RuntimeFailure.malformed }
            totalBytes += page.bytes.count
            guard totalBytes <= 128 * 1024 * 1024, document.count + page.bytes.count <= 64 * 1024 * 1024 else { throw RuntimeFailure.payloadTooLarge }
            document.append(page.bytes)
            if page.documentComplete, count > 0 {
                if page.cursor.document < first.taskCount { tasks.append(try JSONDecoder().decode(AgentTask.self, from: document)) }
                else { groups.append(try JSONDecoder().decode(ParallelWorktreeGroup.self, from: document)) }
                document = Data()
            }
            var expected = page.cursor
            expected.document += page.documentComplete ? 1 : 0
            expected.offset = page.documentComplete ? 0 : page.cursor.offset + page.bytes.count
            guard let next = page.nextCursor else {
                guard page.documentComplete, tasks.count == first.taskCount, groups.count == first.groupCount else { throw RuntimeFailure.malformed }
                break
            }
            guard !page.bytes.isEmpty, next == expected, next.document < count else { throw RuntimeFailure.malformed }
            page = try await host.workspacePage(route, cursor: next)
            guard page.cursor == next else { throw RuntimeFailure.malformed }
        }
        let scope = try await host.workspaceScope()
        guard scope.serviceEpoch == first.cursor.serviceEpoch else { throw RuntimeFailure.staleEpoch }
        guard scope.storageID == first.cursor.storageID, scope.workspaceID == first.cursor.workspaceID,
              scope.revision == first.cursor.revision, scope.eventSequence == first.cursor.eventSequence else { throw RuntimeFailure.staleRevision }
        guard let status = first.status else { throw RuntimeFailure.malformed }
        let ids = Set(tasks.flatMap(\.runs).map(\.id))
        let runs = status.runs.filter { route == .single || ids.contains($0.id) }.map { status in
            var run = RuntimeRunSnapshot(id: status.id, generation: status.generation, commandID: status.commandID, goal: "")
            run.state = status.state; run.process = status.process; run.outputStatus = status.outputStatus
            return run
        }
        let scoped = RuntimeSnapshot(eventSequence: scope.eventSequence, storageID: first.cursor.storageID,
            workspaceID: first.cursor.workspaceID, revision: first.cursor.revision,
            runs: runs, approvals: status.approvals.filter { route == .single || ids.contains($0.scope.runID) })
        return .init(tasks: tasks, groups: groups, snapshot: scoped, activeRunID: first.activeRunID,
            healthy: first.healthy, busy: first.busy, error: first.notice)
    }
    private func command(kind: RuntimeCommand.Kind) async throws -> RuntimeCommand {
        let handshake = try await connect(); let scope = try await host.workspaceScope()
        guard scope.serviceEpoch == handshake.serviceEpoch else { throw RuntimeFailure.staleEpoch }
        return .init(kind: kind, storageID: scope.storageID, serviceEpoch: handshake.serviceEpoch,
            workspaceID: scope.workspaceID, expectedRevision: scope.revision)
    }
    private func submit(_ command: RuntimeCommand) async throws -> RuntimeReceipt {
        lastCommandID = command.commandID
        do {
            let receipt = try await host.execute(command)
            return command.parallelMutation == nil ? receipt : try await completedParallel(receipt, commandID: command.commandID)
        }
        catch {
            // This belongs to this invocation even when another explicit call has since run.
            // It carries the original ID, never a replacement command or its payload.
            if let failure = error as? RuntimeWorkspaceCommandFailure { throw failure }
            throw RuntimeWorkspaceCommandFailure(commandID: command.commandID, failure: error as? RuntimeFailure,
                message: (error as? RuntimeFailure).map { String(describing: $0) } ?? error.localizedDescription)
        }
    }
    private func completedParallel(_ accepted: RuntimeReceipt, commandID: UUID) async throws -> RuntimeReceipt {
        var receipt = accepted
        while true {
            try Task.checkCancellation()
            guard receipt.commandID == commandID, receipt.payloadHash == accepted.payloadHash,
                  receipt.acceptedRevision == accepted.acceptedRevision, receipt.runID == accepted.runID,
                  receipt.groupID == accepted.groupID, receipt.eventSequence >= accepted.eventSequence else { throw RuntimeFailure.malformed }
            if let failure = receipt.failure { throw failure }
            switch receipt.delivery {
            case .observed: return receipt
            case .dispatching:
                let health = try await host.health()
                guard health.state == .ready else {
                    throw health.state == .storageBlocked ? RuntimeFailure.storageBlocked : .notReady
                }
                try await Task.sleep(for: .milliseconds(100))
                receipt = try await host.queryReceipt(commandID)
            case .unknown:
                throw RuntimeWorkspaceCommandFailure(commandID: commandID, failure: nil,
                    message: "명령 처리 결과가 불확실합니다. 접수 기록을 조회하세요. 재전송하지 않았습니다.")
            case .notDispatched, .written: throw RuntimeFailure.malformed
            }
        }
    }
    public func perform(_ mutation: RuntimeWorkspaceMutation) async throws -> RuntimeReceipt {
        var command = try await command(kind: mutation.kind)
        command.workspaceRoute = route; command.workspaceMutation = mutation
        return try await submit(command)
    }
    public func performParallel(_ mutation: RuntimeParallelMutation) async throws -> RuntimeReceipt {
        var command = try await command(kind: .parallelOperation); command.parallelMutation = mutation
        return try await submit(command)
    }
    public func control(_ kind: RuntimeCommand.Kind, runID: UUID, answer: RuntimeApprovalAnswer? = nil,
                        input: RuntimeTerminalInput? = nil) async throws -> RuntimeReceipt {
        var command = try await command(kind: kind); command.runID = runID
        command.approvalAnswer = answer; command.terminalInput = input
        return try await submit(command)
    }
    public func queryLastReceipt() async throws -> RuntimeReceipt {
        guard let id = lastCommandID else { throw RuntimeFailure.notFound }
        return try await host.queryReceipt(id)
    }
}
