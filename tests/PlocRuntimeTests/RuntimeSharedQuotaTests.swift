import Foundation
import PlocRuntimeProtocol
import Testing
@testable import PlocRuntime

@Suite(.serialized) struct RuntimeSharedQuotaTests {
    @Test func sixtyFourthRunPersistsAndSixtyFifthHasNoReceiptOrEvent() throws {
        let f = try RuntimeFixture(); defer { f.remove() }
        let journal = try RuntimeJournal(directory: f.root); defer { journal.close() }
        for index in 0..<64 {
            try journal.ensureSharedStartCapacity()
            let command = RuntimeCommand(kind: .startTask, serviceEpoch: UUID())
            var run = RuntimeRunSnapshot(commandID: command.commandID, goal: "synthetic \(index)"); run.state = .exited
            _ = try journal.accept(command, hash: "synthetic", run: run, isNew: true, sharedStart: true)
        }
        let before = try journal.snapshot()
        #expect(before.runs.count == 64)
        let command = RuntimeCommand(kind: .startTask)
        #expect(throws: RuntimeFailure.quotaExceeded) {
            try journal.accept(command, hash: "synthetic", run: .init(commandID: command.commandID, goal: "65"), isNew: true, sharedStart: true)
        }
        #expect(throws: RuntimeFailure.notFound) { try journal.receipt(command.commandID) }
        #expect(try journal.snapshot().eventSequence == before.eventSequence)
        #expect(try journal.snapshot().runs.count == 64)
    }
    @Test func cumulativeReceiptsReserveThirtyTwoResponsesAndOwnedInterrupt() throws {
        let f = try RuntimeFixture(); defer { f.remove() }
        let journal = try RuntimeJournal(directory: f.root); defer { journal.close() }
        let epoch = UUID()
        let start = RuntimeCommand(kind: .startTask, serviceEpoch: epoch)
        var run = RuntimeRunSnapshot(commandID: start.commandID, goal: "synthetic reserves"); run.state = .running
        let startReceipt = try journal.accept(start, hash: "synthetic", run: run, isNew: true)
        #expect(startReceipt.payloadHashScheme == .sha256)
        #expect(startReceipt.commandKind == .startTask)
        #expect(startReceipt.acceptedServiceEpoch == epoch)
        for _ in 1..<223 {
            _ = try journal.acceptOperation(.init(kind: .refreshDiff, serviceEpoch: epoch), hash: "synthetic", target: run.id)
        }
        try journal.ensureSharedStartCapacity() // 223 receipts: the last admission boundary before the threshold.
        _ = try journal.acceptOperation(.init(kind: .refreshDiff, serviceEpoch: epoch), hash: "synthetic", target: run.id)
        #expect(throws: RuntimeFailure.quotaExceeded) { try journal.ensureSharedStartCapacity() }
        let (base, _) = try approvalForTest()
        for index in 0..<33 {
            var scope = base.scope; scope.runID = run.id; scope.runGeneration = run.generation; scope.wireID = .integer(Int64(index))
            let approval = RuntimeApproval(scope: scope, detail: "synthetic", expiresAt: Date().addingTimeInterval(120))
            try journal.insertApproval(approval)
            let command = RuntimeCommand(kind: .answerApproval, serviceEpoch: epoch, runID: run.id,
                approvalAnswer: .init(approvalID: approval.id, scope: scope, allow: true))
            if index < 32 {
                let receipt = try journal.claimApproval(command, hash: "synthetic", record: journal.approvalRecord(approval.id), digest: "synthetic", claimID: UUID())
                #expect(receipt.commandID == command.commandID)
                #expect(receipt.commandKind == .answerApproval)
                #expect(receipt.acceptedServiceEpoch == epoch)
            } else {
                #expect(throws: RuntimeFailure.quotaExceeded) {
                    try journal.claimApproval(command, hash: "synthetic", record: journal.approvalRecord(approval.id), digest: "synthetic", claimID: UUID())
                }
            }
        }
        run.state = .stopping
        let stop = RuntimeCommand(kind: .interruptRun, serviceEpoch: epoch, runID: run.id)
        #expect(try journal.accept(stop, hash: "synthetic", run: run, isNew: false).commandID == stop.commandID)
    }
    @Test func approvalBytesThresholdBlocksOnlyNewStartsBeforeHardLimit() throws {
        let f = try RuntimeFixture(); defer { f.remove() }
        let journal = try RuntimeJournal(directory: f.root); defer { journal.close() }
        let start = RuntimeCommand(kind: .startTask)
        let run = RuntimeRunSnapshot(commandID: start.commandID, goal: "synthetic bytes")
        _ = try journal.accept(start, hash: "synthetic", run: run, isNew: true)
        let (base, _) = try approvalForTest()
        var reachedThreshold = false
        for index in 0..<20 {
            var scope = base.scope; scope.runID = run.id; scope.wireID = .integer(Int64(index))
            let approval = RuntimeApproval(scope: scope, detail: String(repeating: "x", count: 16_000), expiresAt: base.expiresAt)
            try journal.insertApproval(approval)
            do { try journal.ensureSharedStartCapacity() }
            catch RuntimeFailure.quotaExceeded { reachedThreshold = true; break }
        }
        #expect(reachedThreshold)
        try journal.ensureInputCapacity()
        let record = try #require(try journal.approvalRecords().first)
        let command = RuntimeCommand(kind: .answerApproval, runID: run.id,
            approvalAnswer: .init(approvalID: record.approval.id, scope: record.approval.scope, allow: true))
        #expect(try journal.claimApproval(command, hash: "synthetic", record: record, digest: "synthetic", claimID: UUID()).approvalID == record.approval.id)
    }
}
