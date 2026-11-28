import Foundation
import PlocCore
import PlocRuntime
import PlocRuntimeProtocol
import Testing
@testable import PlocDesktop

@Suite(.timeLimit(.minutes(1))) struct RuntimeProjectionOutputTests {
    @Test @MainActor func approvalIsPublishedWithItsOutputAfterOverlappingRefreshes() async throws {
        let host = ProjectionOutputHost()
        let model = model(host)
        let first = Task { try await model.refreshRuntime() }
        await host.waitForOutputRead()
        // The durable approval is already in the snapshot, but its preceding bytes are in flight.
        #expect(model.runtimeApprovals.isEmpty)
        await host.changeNotice("new snapshot")
        let second = Task {
            try await model.refreshRuntime()
            #expect(model.runtimeApprovals.count == 1)
            #expect(model.selectedRun?.output == "BEFORE_APPROVAL")
            #expect(model.selectedRun?.notice == "new snapshot")
        }
        await host.releaseOutput()
        try await first.value
        try await second.value
        #expect(model.selectedRun?.state == .awaitingApproval)
        #expect(model.selectedRun?.output == "BEFORE_APPROVAL")
        try await model.refreshRuntime()
        #expect(model.selectedRun?.output == "BEFORE_APPROVAL") // No duplicate replay.
    }

    @Test @MainActor func failedOutputReadDoesNotPublishPartialApprovalAndCanRefreshAgain() async throws {
        let host = ProjectionOutputHost()
        let model = model(host)
        let first = Task { try await model.refreshRuntime() }
        await host.waitForOutputRead()
        await host.releaseOutput(failure: .connectionLost)
        await #expect(throws: RuntimeFailure.connectionLost) { try await first.value }
        #expect(model.runtimeApprovals.isEmpty)
        #expect(model.tasks.isEmpty)
        try await model.refreshRuntime()
        #expect(model.runtimeApprovals.count == 1)
        #expect(model.selectedRun?.output == "BEFORE_APPROVAL")
    }

    @Test @MainActor func olderSnapshotDoesNotConsumeNewRunsApprovalOutput() async throws {
        let host = ProjectionOutputHost(startIdle: true)
        let model = model(host)
        let first = Task { try await model.refreshRuntime() }
        await host.waitForOutputRead()
        await host.activateRun()
        await host.releaseOutput()
        try await first.value
        #expect(model.runtimeApprovals.isEmpty)
        try await model.refreshRuntime()
        #expect(model.runtimeApprovals.count == 1)
        #expect(model.selectedRun?.output == "BEFORE_APPROVAL")
    }

    @Test @MainActor func approvalWaitsForPrecedingOutputAcrossBoundedPages() async throws {
        let host = ProjectionOutputHost(paginated: true)
        let model = model(host)
        let first = Task { try await model.refreshRuntime() }
        await host.waitForOutputRead()
        await host.releaseOutput()
        try await first.value
        #expect(model.runtimeApprovals.isEmpty)
        try await model.refreshRuntime()
        #expect(model.runtimeApprovals.count == 1)
        #expect(model.selectedRun?.output == "BEFORE_APPROVAL")
    }

    @Test(arguments: [false, true]) @MainActor func cancelledRefreshDoesNotPublishOrBlockLaterRefresh(cancelReader: Bool) async throws {
        let host = ProjectionOutputHost()
        let model = model(host)
        let reader = Task { try await model.refreshRuntime() }
        await host.waitForOutputRead()
        let cancelled: Task<Void, Error>
        if cancelReader { cancelled = reader }
        else { cancelled = Task { try await model.refreshRuntime() } }
        cancelled.cancel()
        #expect(model.runtimeApprovals.isEmpty)
        await host.releaseOutput()
        await #expect(throws: CancellationError.self) { try await cancelled.value }
        if cancelReader {
            #expect(model.runtimeApprovals.isEmpty)
            #expect(model.tasks.isEmpty)
        } else { try await reader.value }
        try await model.refreshRuntime()
        #expect(model.runtimeApprovals.count == 1)
        #expect(model.selectedRun?.output == "BEFORE_APPROVAL")
    }

    @Test @MainActor func knownPurgeRedactsDisplayedOutputEvenWhenEventReadFails() async throws {
        let host = ProjectionOutputHost()
        let model = model(host)
        let first = Task { try await model.refreshRuntime() }
        await host.waitForOutputRead()
        await host.releaseOutput()
        try await first.value
        #expect(model.selectedRun?.output == "BEFORE_APPROVAL")
        var purged: [UUID] = []
        model.onRuntimeOutputPurged = { purged.append($0) }
        await host.purgeAndFailNextEventRead()
        await #expect(throws: RuntimeFailure.connectionLost) { try await model.refreshRuntime() }
        #expect(model.selectedRun?.output.isEmpty == true)
        #expect(model.selectedRun?.outputContentUnavailable == true)
        #expect(model.runtimeOutputStatuses[host.task.runs[0].id]?.coverage == .purged)
        #expect(purged == [host.task.runs[0].id])
        try await model.refreshRuntime()
        #expect(model.selectedRun?.output.isEmpty == true)
        #expect(purged == [host.task.runs[0].id])
    }

    @MainActor private func model(_ host: ProjectionOutputHost) -> AgentWorkspaceModel {
        let model = AgentWorkspaceModel(directory: FileManager.default.temporaryDirectory.appendingPathComponent("ploc-projection-\(UUID())"),
            runtimeClient: RuntimeWorkspaceClient(host: host))
        model.selectedTaskID = host.task.id
        model.selectedRunID = host.task.runs[0].id
        return model
    }
}

/// Only the transport boundary is controlled; the client decoding and UI projection are real.
private actor ProjectionOutputHost: RuntimeHost {
    nonisolated let task: AgentTask
    let epoch = UUID(), storageID = UUID(), workspaceID = UUID()
    let generation = UUID(), commandID = UUID(), approvalID = UUID(), connectionGeneration = UUID()
    private var revision: UInt64 = 2
    private var notice = ""
    private var active: Bool
    private var purged = false
    private var failNextEventRead = false
    private let paginated: Bool
    private var outputSequence: UInt64 { paginated ? 5 : 2 }
    private var latestSequence: UInt64 { purged ? outputSequence + 2 : active ? outputSequence + 1 : 1 }
    private var reading = false
    private var outputGate: CheckedContinuation<Void, any Error>?
    private var readWaiters: [CheckedContinuation<Void, Never>] = []
    init(startIdle: Bool = false, paginated: Bool = false) {
        var task = AgentTask(workspace: "/synthetic", goal: "approval output", provider: .codex)
        task.runs[0].state = .running
        self.task = task
        active = !startIdle; self.paginated = paginated
    }
    func waitForOutputRead() async {
        if reading { return }
        await withCheckedContinuation { readWaiters.append($0) }
    }
    func releaseOutput(failure: RuntimeFailure? = nil) {
        let gate = outputGate; outputGate = nil
        if let failure { gate?.resume(throwing: failure) } else { gate?.resume() }
    }
    func changeNotice(_ value: String) { notice = value; revision += 1 }
    func activateRun() { active = true; revision += 1 }
    func purgeAndFailNextEventRead() { purged = true; failNextEventRead = true; revision += 1 }
    func handshake(protocolMajor: Int) -> RuntimeHandshake { .init(serviceEpoch: epoch) }
    func health() -> RuntimeHealth { .init(serviceEpoch: epoch, state: .ready) }
    func execute(_ command: RuntimeCommand) throws -> RuntimeReceipt { throw RuntimeFailure.unsupported }
    func queryReceipt(_ commandID: UUID) throws -> RuntimeReceipt { throw RuntimeFailure.unsupported }
    func attachTerminal(runID: UUID) throws -> RuntimeTerminalLease { throw RuntimeFailure.unsupported }
    func releaseTerminal(leaseID: UUID) throws { throw RuntimeFailure.unsupported }
    func snapshot() -> RuntimeSnapshot {
        var run = RuntimeRunSnapshot(id: task.runs[0].id, generation: generation, commandID: commandID, goal: task.goal)
        run.state = purged ? .exited : .running
        if purged { run.outputStatus = .init(coverage: .purged) }
        let scope = RuntimeApprovalScope(storageID: storageID, serviceEpoch: epoch, workspaceID: workspaceID,
            taskID: task.id, runID: run.id, runGeneration: run.generation, providerConnectionGeneration: connectionGeneration,
            providerSessionID: "synthetic-session", turnID: "turn", wireID: .integer(7),
            method: "item/commandExecution/requestApproval", targetHash: String(repeating: "a", count: 64))
        let approval = RuntimeApproval(id: approvalID, scope: scope, detail: "synthetic approval", expiresAt: .distantFuture)
        return .init(eventSequence: latestSequence, storageID: storageID, workspaceID: workspaceID, revision: revision,
            runs: active ? [run] : [], approvals: active && !purged ? [approval] : [])
    }
    func workspaceScope() -> RuntimeWorkspaceScope {
        .init(storageID: storageID, workspaceID: workspaceID, serviceEpoch: epoch, revision: revision, eventSequence: latestSequence)
    }
    func workspacePage(_ route: RuntimeWorkspaceRoute, cursor: RuntimeWorkspaceCursor?) throws -> RuntimeWorkspacePage {
        let snapshot = snapshot()
        var task = task
        task.runs[0].notice = notice
        if purged {
            task.runs[0].state = .needsReview
            task.removeRuntimeOutput(runID: task.runs[0].id)
        }
        return .init(cursor: .init(storageID: storageID, workspaceID: workspaceID, serviceEpoch: epoch,
            revision: revision, eventSequence: latestSequence, route: route, digest: "synthetic"), nextCursor: nil,
            bytes: active ? try JSONEncoder().encode(task) : Data(), documentComplete: true, taskCount: active ? 1 : 0, groupCount: 0,
            activeRunID: active && !purged ? task.runs[0].id : nil, healthy: true, busy: false, notice: nil,
            status: .init(runs: snapshot.runs.map(RuntimeWorkspaceRunStatus.init), approvals: snapshot.approvals ?? []))
    }
    func events(after sequence: UInt64) async throws -> RuntimeEventPage {
        if failNextEventRead { failNextEventRead = false; throw RuntimeFailure.connectionLost }
        if !reading {
            reading = true
            try await withCheckedThrowingContinuation { continuation in
                outputGate = continuation
                let waiters = readWaiters; readWaiters.removeAll()
                for waiter in waiters { waiter.resume() }
            }
        }
        var events = (1...latestSequence).map { index -> RuntimeEvent in
            var event = RuntimeEvent(kind: index == outputSequence ? .output : .operationChanged,
                runID: task.runs[0].id, bytes: index == outputSequence ? Data("BEFORE_APPROVAL".utf8) : nil)
            event.sequence = index
            return event
        }.filter { $0.sequence > sequence }
        if paginated { events = Array(events.prefix(1)) }
        let next = events.last?.sequence ?? sequence
        return .init(nextSequence: next, events: events, hasMore: next < latestSequence)
    }
}
