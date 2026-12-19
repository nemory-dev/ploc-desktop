import Foundation
import PlocCore
import Testing
@testable import PlocRuntime

@Suite(.serialized) struct WorkflowManualObservationTests {
    @Test func closeDuringManualRunCancelsObserverAndTerminatesOwnedChild() async throws {
        let source = WorkflowUsageTests.codex.replacingOccurrences(of: "  send({'method':'turn/completed'",
            with: "  import time; time.sleep(20)\n  send({'method':'turn/completed'")
        let f = try ManualMeasurementFixture(codexSource: source); defer { f.remove() }
        try await f.runtime.grant([f.codex]) {
            let workspace = try f.workspace(); try await f.begin(workspace)
            let dispatch = try await f.reserve(workspace)
            try await workspace.submitManualMeasurement(dispatch, launch: f.launch(dispatch))
            let file = f.scheduling.store.directory.appendingPathComponent("runtimes/\(dispatch.attempt.id)/child.json")
            let deadline = ContinuousClock.now.advanced(by: .seconds(8))
            while !FileManager.default.fileExists(atPath: file.path) && ContinuousClock.now < deadline {
                try await Task.sleep(for: .milliseconds(20))
            }
            let child = try RuntimeStoragePolicy.read(WorkflowRuntimeChildRecord.self, at: file)
            await workspace.close()
            #expect(WorkflowRuntimeProcessProbe.observe(child.process) == .exited)
            let reopened = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.scheduling.root))
            let snapshot = try await reopened.snapshot()
            #expect(snapshot.commands.count == 1 && snapshot.commands.allSatisfy { !$0.holdsProviderSlot })
            #expect(snapshot.workflows.first?.execution?.control == .paused)
            await reopened.close()
        }
    }

    @Test func cancelledSubmitStillObservesOwnedCallAndScreenQueriesSharePoll() async throws {
        let f = try ManualMeasurementFixture(); defer { f.remove() }
        try await f.runtime.grant([f.codex]) {
            let workspace = try f.workspace { point in if point == .afterRuntimeAccepted { throw CancellationError() } }
            try await f.begin(workspace)
            let dispatch = try await f.reserve(workspace)
            await #expect(throws: CancellationError.self) { try await workspace.submitManualMeasurement(dispatch, launch: f.launch(dispatch)) }
            try await withThrowingTaskGroup(of: Void.self) { group in
                for _ in 0..<3 {
                    group.addTask {
                        for _ in 0..<3 {
                            let snapshot = try await workspace.snapshot()
                            #expect(snapshot.commands.count == 1)
                            #expect(!snapshot.issues.contains { $0.operation == "수동 실행 관측" || $0.operation == "실행 관측" })
                        }
                    }
                }
                try await group.waitForAll()
            }
            try await Self.waitForRelease(f)
            try await workspace.stop(f.workflow.id, revision: f.scheduling.store.loadWorkflow(f.workflow.id).revision)
            #expect(try f.scheduling.store.loadWorkflow(f.workflow.id).state == .cancelled)
            await workspace.close()
        }
    }

    @Test func ownedDeadlineEndsManualChildWithoutScreenPolling() async throws {
        let source = WorkflowUsageTests.codex.replacingOccurrences(of: "  send({'method':'turn/completed'",
            with: "  import time; time.sleep(20)\n  send({'method':'turn/completed'")
        let f = try ManualMeasurementFixture(codexSource: source, policy: .init(attemptTimeoutSeconds: 2, workflowTimeoutSeconds: 30))
        defer { f.remove() }
        try await f.runtime.grant([f.codex]) {
            let workspace = try f.workspace(); try await f.begin(workspace)
            let dispatch = try await f.reserve(workspace)
            try await workspace.submitManualMeasurement(dispatch, launch: f.launch(dispatch))
            try await Self.waitForRelease(f)
            #expect(try f.scheduling.store.loadWorkflow(f.workflow.id).execution?.timedOutAttemptIDs == [dispatch.attempt.id])
            #expect(try f.scheduling.store.commands(workflowID: f.workflow.id).count == 1)
            await workspace.close()
        }
    }

    @Test func closeAndReopenNeverRestartManualObservationOrCall() async throws {
        let f = try ManualMeasurementFixture(); defer { f.remove() }
        try await f.runtime.grant([f.codex]) {
            let workspace = try f.workspace(); try await f.begin(workspace)
            let dispatch = try await f.reserve(workspace)
            try await workspace.submitManualMeasurement(dispatch, launch: f.launch(dispatch))
            try await Self.waitForRelease(f)
            try await workspace.pause(f.workflow.id, revision: f.scheduling.store.loadWorkflow(f.workflow.id).revision)
            try await workspace.resume(f.workflow.id, revision: f.scheduling.store.loadWorkflow(f.workflow.id).revision)
            #expect(try f.scheduling.store.commands(workflowID: f.workflow.id).count == 1)
            await workspace.close()
            let reopened = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.scheduling.root))
            let before = try await reopened.snapshot(observing: false)
            try await Task.sleep(for: .milliseconds(600))
            let after = try await reopened.snapshot(observing: false)
            #expect(before.commands == after.commands && before.workflows == after.workflows)
            await #expect(throws: (any Error).self) { try await reopened.submitManualMeasurement(dispatch, launch: f.launch(dispatch)) }
            await reopened.close()
        }
    }

    private static func waitForRelease(_ f: ManualMeasurementFixture) async throws {
        let deadline = ContinuousClock.now.advanced(by: .seconds(8))
        while ContinuousClock.now < deadline {
            if try f.scheduling.store.commands(workflowID: f.workflow.id).allSatisfy({ !$0.holdsProviderSlot }) { return }
            try await Task.sleep(for: .milliseconds(20))
        }
        Issue.record("Manual observer did not release the original call")
        throw WorkflowError.invalidTransition
    }

    @Test func submittedManualCallIsObservedWithoutScreenPollingOrNextDispatch() async throws {
        let f = try ManualMeasurementFixture(); defer { f.remove() }
        try await f.runtime.grant([f.codex]) {
            let workspace = try f.workspace(); try await f.begin(workspace)
            let dispatch = try await f.reserve(workspace)
            try await workspace.submitManualMeasurement(dispatch, launch: f.launch(dispatch))
            let deadline = ContinuousClock.now.advanced(by: .seconds(8))
            while ContinuousClock.now < deadline {
                if try !f.scheduling.store.commands(workflowID: f.workflow.id)[0].holdsProviderSlot { break }
                try await Task.sleep(for: .milliseconds(20))
            }
            let commands = try f.scheduling.store.commands(workflowID: f.workflow.id)
            #expect(commands.count == 1 && !commands[0].holdsProviderSlot)
            #expect(try f.scheduling.store.loadWorkflow(f.workflow.id).execution?.results.isEmpty == true)
            await workspace.close()
        }
    }
}
