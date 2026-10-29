import Foundation
import Testing
import PlocRuntimeProtocol
@testable import PlocRuntime

@Suite(.serialized) struct RuntimeApprovalJournalTests {
    @Test func restartQuarantinesDispatchIntentAndInvalidatesPendingWithoutWriting() async throws {
        let fixture = try RuntimeFixture(); defer { fixture.remove() }
        let journal = try RuntimeJournal(directory: fixture.root)
        let snapshot = try journal.snapshot()
        let command = RuntimeCommand(kind: .startTask)
        var run = RuntimeRunSnapshot(commandID: command.commandID, goal: "crash boundary")
        _ = try journal.accept(command, hash: "start", run: run, isNew: true)
        run.state = .running
        try journal.transition(run, delivery: .written)
        let (base, _) = try approvalForTest()
        var scope = base.scope
        scope.storageID = try #require(snapshot.storageID); scope.workspaceID = try #require(snapshot.workspaceID)
        scope.runID = run.id; scope.runGeneration = run.generation
        let approval = RuntimeApproval(scope: scope, detail: base.detail, expiresAt: base.expiresAt)
        try journal.insertApproval(approval)
        var pendingScope = scope; pendingScope.wireID = .integer(1)
        let pending = RuntimeApproval(scope: pendingScope, detail: "pending", expiresAt: base.expiresAt)
        try journal.insertApproval(pending)
        let decision = RuntimeCommand(kind: .answerApproval, runID: run.id,
            approvalAnswer: .init(approvalID: approval.id, scope: scope, allow: true))
        _ = try journal.claimApproval(decision, hash: "redacted", record: journal.approvalRecord(approval.id), digest: "epoch-hmac", claimID: UUID())
        _ = try journal.settleApproval(decision.commandID, delivery: .dispatching)
        let cursor = try journal.snapshot().eventSequence
        journal.close()
        let host = try InProcessRuntimeHost(syntheticDirectory: fixture.root,
            execution: SyntheticRuntimeExecution(launcher: fixture.launcher, executable: URL(fileURLWithPath: "/usr/bin/true"), directory: fixture.root))
        let recovered = try await host.snapshot()
        #expect(recovered.runs.first?.state == .unknown)
        #expect(recovered.approvals?.first(where: { $0.id == pending.id })?.state == .invalidated)
        #expect(try await host.queryReceipt(decision.commandID).delivery == .unknown)
        #expect(recovered.eventSequence > cursor)
        await #expect(throws: RuntimeFailure.invalidScope) { try await host.execute(decision) }
        #expect(!fixture.markerExists)
        await host.shutdown()
    }

    @Test func runCompletionDoesNotUpgradeAnApprovalWriteToObserved() throws {
        let fixture = try RuntimeFixture(); defer { fixture.remove() }
        let journal = try RuntimeJournal(directory: fixture.root); defer { journal.close() }
        let command = RuntimeCommand(kind: .startTask)
        var run = RuntimeRunSnapshot(commandID: command.commandID, goal: "delivery is separate")
        _ = try journal.accept(command, hash: "start", run: run, isNew: true)
        let (base, _) = try approvalForTest()
        var scope = base.scope; scope.runID = run.id; scope.runGeneration = run.generation
        let approval = RuntimeApproval(scope: scope, detail: base.detail, expiresAt: base.expiresAt)
        try journal.insertApproval(approval)
        let decision = RuntimeCommand(kind: .answerApproval, runID: run.id)
        _ = try journal.claimApproval(decision, hash: "hash", record: journal.approvalRecord(approval.id), digest: "digest", claimID: UUID())
        _ = try journal.settleApproval(decision.commandID, delivery: .written)
        run.state = .exited
        try journal.transition(run, delivery: .observed)
        #expect(try journal.receipt(decision.commandID).delivery == .written)
        #expect(try journal.receipt(command.commandID).delivery == .observed)
    }

    @Test func aggregateApprovalBudgetKeepsSnapshotWithinWireLimit() throws {
        let fixture = try RuntimeFixture(); defer { fixture.remove() }
        let journal = try RuntimeJournal(directory: fixture.root); defer { journal.close() }
        let command = RuntimeCommand(kind: .startTask)
        let run = RuntimeRunSnapshot(commandID: command.commandID, goal: "bounded snapshot")
        _ = try journal.accept(command, hash: "start", run: run, isNew: true)
        let (base, _) = try approvalForTest()
        var scope = base.scope; scope.runID = run.id
        for id in 0..<4 {
            scope.wireID = .integer(Int64(id))
            try journal.insertApproval(.init(scope: scope, detail: String(repeating: "x", count: 60_000), expiresAt: base.expiresAt))
        }
        scope.wireID = .integer(5)
        #expect(throws: RuntimeFailure.quotaExceeded) {
            try journal.insertApproval(.init(scope: scope, detail: String(repeating: "x", count: 60_000), expiresAt: base.expiresAt))
        }
        #expect(try JSONEncoder().encode(journal.snapshot()).count < RuntimeLimits.maxPayload)
    }
}
