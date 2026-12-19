import Foundation
import PlocCore
import Testing
@testable import PlocRuntime

struct WorkflowDeliveryProgressTests {
    @Test func workflowDeliveryRequiresExactSuccessfulE2EAndKeepsOtherOutcomesDistinct() async throws {
        let f = try await E2EFixture.make(); defer { f.remove() }
        let unrun = try await f.runner.e2eStatus(f.merge.intent, store: f.store)
        #expect(WorkflowDeliveryProgress(merge: f.merge, e2e: unrun).state == .e2eNotRun)
        let result = try await f.grant {
            try await f.runner.runE2E(f.merge, artifacts: f.base.base.base.artifacts, store: f.store)
        }
        try #require(result.state == .passed)
        #expect(WorkflowDeliveryProgress(merge: f.merge, e2e: result).state == .completed)
        #expect(WorkflowDeliveryProgress(merge: f.merge, e2e: nil).state == .unknown)
        #expect(WorkflowDeliveryProgress(merge: nil, e2e: nil).state == .beforeApplication)
        #expect(WorkflowDeliveryProgress(merge: nil, e2e: result).state == .unknown)
        let states: [(WorkflowE2EState, WorkflowDeliveryState)] = [
            (.notConfigured, .e2eNotConfigured), (.notRun, .e2eNotRun), (.incomplete, .e2eIncomplete),
            (.failed, .e2eFailed), (.timedOut, .e2eTimedOut), (.cancelled, .e2eCancelled)
        ]
        for (input, expected) in states {
            let value = WorkflowE2ESnapshot(mergeID: result.mergeID, candidateOID: result.candidateOID, state: input,
                targetPreserved: result.targetPreserved, command: result.command, commands: result.commands,
                failure: result.failure, worktree: result.worktree)
            #expect(WorkflowDeliveryProgress(merge: f.merge, e2e: value).state == expected)
        }
        for mode in ["merge", "candidate", "checkout", "missing", "termination", "exit", "timeout", "cancel", "truncated", "failure", "go", "command", "worktree"] {
            var commands = result.commands
            if mode == "missing" { commands = [] }
            if mode == "termination" { commands[1].terminationConfirmed = false }
            if mode == "exit" { commands[1].exitCode = 7 }
            if mode == "timeout" { commands[1].timedOut = true }
            if mode == "cancel" { commands[1].cancelled = true }
            if mode == "truncated" { commands[1].truncated = true }
            if mode == "go" { commands[1].goRequested = false }
            let value = WorkflowE2ESnapshot(mergeID: mode == "merge" ? UUID() : result.mergeID,
                candidateOID: mode == "candidate" ? f.merge.intent.target.expectedOID : result.candidateOID, state: .passed,
                targetPreserved: mode == "checkout" ? false : true, command: mode == "command" ? nil : result.command, commands: commands,
                failure: mode == "failure" ? "unconfirmed result" : nil, worktree: mode == "worktree" ? nil : result.worktree)
            #expect(WorkflowDeliveryProgress(merge: f.merge, e2e: value).state == .unknown, "\(mode)")
        }
        let mergeStates: [(WorkflowMergeState, WorkflowDeliveryState)] = [
            (.notApplied, .notApplied), (.branchOnly, .branchOnly), (.unknown, .unknown), (.needsAttention, .needsAttention)
        ]
        for (input, expected) in mergeStates {
            let value = WorkflowMergeSnapshot(intent: f.merge.intent, state: input, journalDigest: f.merge.journalDigest, message: "fixture")
            #expect(WorkflowDeliveryProgress(merge: value, e2e: result).state == expected)
        }
        var unfinished = result.commands
        unfinished[1].terminationConfirmed = false
        for state: WorkflowE2EState in [.failed, .timedOut, .cancelled] {
            let value = WorkflowE2ESnapshot(mergeID: result.mergeID, candidateOID: result.candidateOID, state: state,
                targetPreserved: true, command: result.command, commands: unfinished, failure: nil, worktree: result.worktree)
            #expect(WorkflowDeliveryProgress(merge: f.merge, e2e: value).state == .e2eIncomplete)
        }
        await f.base.runtime.shutdown()
    }

    @Test func workflowMergeIntentBlocksOldImplementationControlsWithoutChangingHistory() async throws {
        let f = try await E2EFixture.make(); defer { f.remove() }
        let id = f.merge.intent.dispatch.workflowID, before = try f.store.loadWorkflow(id)
        let workspace = WorkflowWorkspace(store: f.store, runtime: f.base.runtime, coordinator: f.base.coordinator,
            bridges: [id: f.base.base.bridge])
        let observed = try await workspace.inspect(id)
        #expect(observed.delivery?.state == .e2eNotConfigured)
        await #expect(throws: (any Error).self) { try await workspace.pause(id, revision: before.revision) }
        #expect(try f.store.loadWorkflow(id) == before)
        await #expect(throws: (any Error).self) { try await workspace.stop(id, revision: before.revision) }
        #expect(try f.store.loadWorkflow(id) == before)
        let journal = WorkflowMergeJournal.file(f.merge.intent, store: f.store)
        let bytes = try Data(contentsOf: journal)
        try Data("corrupt synthetic journal".utf8).write(to: journal)
        let unknown = try await workspace.inspect(id)
        #expect(unknown.delivery?.state == .unknown && unknown.delivery?.merge?.journalDigest == "")
        #expect(try Data(contentsOf: journal) == Data("corrupt synthetic journal".utf8))
        #expect(try f.store.loadWorkflow(id) == before)
        try bytes.write(to: journal)
        let intent = WorkflowMergeIntent.file(id, store: f.store), intentBytes = try Data(contentsOf: intent)
        try Data("corrupt synthetic intent".utf8).write(to: intent)
        let unreadable = try await workspace.inspect(id)
        #expect(unreadable.delivery == nil && unreadable.issues.contains { $0.operation == "전체 진행 결과 조회" })
        #expect(try f.store.loadWorkflow(id) == before)
        try intentBytes.write(to: intent)
        await workspace.close()
    }
}
