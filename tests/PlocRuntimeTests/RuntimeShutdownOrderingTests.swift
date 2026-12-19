import Darwin
import Foundation
import PlocCore
import PlocRuntimeProtocol
import Testing
@testable import PlocRuntime

struct RuntimeShutdownOrderingTests {
    @Test(arguments: [false, true])
    func approvalRevocationPrecedesOwnedStopEvenWithUnreadableJournal(workspaceDrain: Bool) async throws {
        let f = try RuntimeFixture(); defer { f.remove() }
        let order = ShutdownOrder()
        let host = try InProcessRuntimeHost(syntheticDirectory: f.root, execution: ShutdownOrderExecution(order: order))
        do {
            let initial = try await host.snapshot()
            _ = try await host.execute(.init(kind: .startTask, storageID: initial.storageID, serviceEpoch: host.serviceEpoch,
                workspaceID: initial.workspaceID, expectedRevision: initial.revision, startTask: .init(goal: "shutdown order")))
            let deadline = ContinuousClock.now.advanced(by: .seconds(3))
            var snapshot = try await host.snapshot()
            while snapshot.runs.first?.state != .running && ContinuousClock.now < deadline {
                try await Task.sleep(for: .milliseconds(5)); snapshot = try await host.snapshot()
            }
            let run = try #require(snapshot.runs.first)
            try #require(run.state == .running)
            let (base, params) = try approvalForTest()
            var scope = base.scope
            scope.storageID = try #require(snapshot.storageID); scope.workspaceID = try #require(snapshot.workspaceID)
            scope.serviceEpoch = host.serviceEpoch; scope.runID = run.id; scope.runGeneration = run.generation
            let approval = RuntimeApproval(scope: scope, detail: base.detail, expiresAt: base.expiresAt)
            let sink = ApprovalTestSink(); sink.limit(0)
            let writer = CodexApprovalWriter(sink: sink)
            try await writer.register(approval, canonicalParams: params)
            try await host.registerApproval(approval, writer: ShutdownOrderWriter(base: writer, order: order))
            let revision = try await host.snapshot().revision
            let answerDeadline = ContinuousClock.now.advanced(by: .seconds(3))
            let answer = Task { try await host.execute(.init(kind: .answerApproval,
                storageID: snapshot.storageID, serviceEpoch: host.serviceEpoch, workspaceID: snapshot.workspaceID,
                expectedRevision: revision, runID: run.id,
                approvalAnswer: .init(approvalID: approval.id, scope: scope, allow: true))) }
            while await writer.pendingCount == 0 && ContinuousClock.now < answerDeadline { await Task.yield() }
            try #require(await writer.pendingCount == 1)
            try executeSQL(f.root.appendingPathComponent("runtime.sqlite"), "DROP TABLE approvals")
            if workspaceDrain { await host.stopAllWorkspaceExecutions() }
            else { await host.shutdown() }
            _ = try? await answer.value
            #expect(order.values.first == "revoked", "The first owned stop must not delay approval revocation: \(order.values)")
            #expect(order.values.contains("stop"))
            #expect(await writer.pendingCount == 0)
            sink.limit(10000); await writer.flush()
            #expect(sink.output.isEmpty)
            await host.shutdown()
            #expect(await host.health().state == .closed)
        } catch {
            await host.shutdown()
            throw error
        }
    }
}

private final class ShutdownOrder: @unchecked Sendable {
    private let lock = NSLock()
    private var events: [String] = []
    var values: [String] { lock.withLock { events } }
    func record(_ value: String) { lock.withLock { events.append(value) } }
}
private struct ShutdownOrderWriter: RuntimeApprovalWriter {
    let base: CodexApprovalWriter
    let order: ShutdownOrder
    func writeIfCurrent(_ answer: RuntimeApprovalAnswer, approval: RuntimeApproval, claimID: UUID) async -> RuntimeReceipt.Delivery {
        await base.writeIfCurrent(answer, approval: approval, claimID: claimID)
    }
    func invalidate(runID: UUID, generation: UUID) async {
        await base.invalidate(runID: runID, generation: generation)
        order.record("revoked")
    }
}
private final class ShutdownOrderExecution: RuntimeExecution, PreparedRuntimeExecution, @unchecked Sendable {
    let order: ShutdownOrder
    init(order: ShutdownOrder) { self.order = order }
    var identity: RuntimeProcessRecord { .init(pid: 0, pgid: 0, uid: getuid(), startSeconds: 1, startMicroseconds: 0, bootID: "synthetic") }
    func prepare(runID: UUID, generation: UUID) async throws -> any PreparedRuntimeExecution { self }
    func start() throws {}
    func collect() async throws -> RuntimeExecutionResult {
        while true { try await Task.sleep(for: .seconds(1)) }
    }
    func stop() -> Bool { order.record("stop"); return true }
}
