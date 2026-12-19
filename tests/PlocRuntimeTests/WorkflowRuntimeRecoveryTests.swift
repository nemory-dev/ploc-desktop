import Foundation
import PlocCore
import PlocRuntimeProtocol
import Testing
@testable import PlocRuntime

@Suite(.serialized) struct WorkflowRuntimeRecoveryTests {
    @Test func workflowCompletePredispatchHistorySurvivesRecoveryUnknown() throws {
        let f = WorkflowObservationFixture()
        var run = f.run; run.state = .unknown
        var receipt = try f.receipt(); receipt.delivery = .unknown
        var recovery = RuntimeEvent(kind: .recovery, runID: run.id, state: .unknown); recovery.sequence = 2
        let snapshot = RuntimeSnapshot(eventSequence: 2, storageID: f.storageID, workspaceID: f.workspaceID,
            revision: 2, runs: [run])
        let evidence = WorkflowRuntimeRecovery.evidence(command: f.command, snapshot: snapshot, receipt: receipt,
            events: f.events() + [recovery], historyComplete: true, child: f.child(terminated: true), submissionStarted: true)
        #expect(evidence.decision == .acceptedNotDispatched && !evidence.holdsProviderSlot)
        let partial = WorkflowRuntimeRecovery.evidence(command: f.command, snapshot: f.snapshot(run), receipt: receipt,
            events: [], historyComplete: false, child: f.child(terminated: true), submissionStarted: true)
        #expect(partial.decision == .undecidable && partial.holdsProviderSlot)
    }

    @Test func workflowOwnedStopSurvivesRuntimeRootReplacement() async throws {
        let f = try WorkflowBindingFixture(body: "while :; do /bin/sleep 1; done\n"); defer { f.remove() }
        try await f.runtime.grant([f.script]) {
            let binding = try f.binding(), dispatch = try await f.reserve()
            _ = try await binding.start(dispatch)
            let root = f.scheduling.store.directory.appendingPathComponent("runtimes")
            let childURL = root.appendingPathComponent("\(dispatch.attempt.id)/child.json")
            let deadline = ContinuousClock.now.advanced(by: .seconds(3))
            while try await binding.observe(dispatch).decision != .acceptedRunning && ContinuousClock.now < deadline {
                try await Task.sleep(for: .milliseconds(10))
            }
            let child = try RuntimeStoragePolicy.read(WorkflowRuntimeChildRecord.self, at: childURL)
            try FileManager.default.moveItem(at: root, to: root.appendingPathExtension("preserved"))
            try RuntimeStoragePolicy.privateDirectory(root)
            await #expect(throws: RuntimeFailure.storageBlocked) { try await binding.interrupt(dispatch) }
            let observed = WorkflowRuntimeProcessProbe.observe(child.process)
            await binding.shutdown()
            #expect(observed == .exited)
        }
    }

    @Test func workflowConcurrentShutdownWaitsForOwnedPreparationToDrain() async throws {
        let f = try WorkflowBindingFixture(); defer { f.remove() }
        let barrier = WorkflowPreparationBarrier()
        try await f.runtime.grant([f.script]) {
            let binding = try f.binding(fault: barrier.check), dispatch = try await f.reserve()
            _ = try await binding.start(dispatch)
            let deadline = ContinuousClock.now.advanced(by: .seconds(3))
            while !barrier.prepared && ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(5)) }
            #expect(barrier.prepared)
            let first = Task { await binding.shutdown() }
            while ContinuousClock.now < deadline {
                do { _ = try await binding.observe(dispatch) }
                catch RuntimeFailure.notReady { break }
                try await Task.sleep(for: .milliseconds(5))
            }
            let second = Task { await binding.shutdown(); barrier.markReturned() }
            try await Task.sleep(for: .milliseconds(30))
            let returnedEarly = barrier.returned
            barrier.release()
            await first.value; await second.value
            #expect(!returnedEarly)
            let restored = try f.binding(); await restored.shutdown()
        }
    }

    @Test func workflowHistoryReadIsBoundedAndPartialHistoryIsExplicit() async throws {
        let f = try RuntimeFixture(); defer { f.remove() }
        let journal = try RuntimeJournal(directory: f.root)
        let snapshot = try journal.snapshot()
        let command = RuntimeCommand(kind: .startTask, storageID: snapshot.storageID, serviceEpoch: UUID(),
            workspaceID: snapshot.workspaceID, expectedRevision: snapshot.revision, startTask: .init(goal: "synthetic"))
        let run = RuntimeRunSnapshot(commandID: command.commandID, goal: "synthetic")
        _ = try journal.accept(command, hash: WorkflowRuntimeRecovery.hash(command), run: run, isNew: true)
        for _ in 0..<70 { try journal.transition(run, delivery: .notDispatched) }
        journal.close()
        let host = try InProcessRuntimeHost(syntheticDirectory: f.root,
            execution: SyntheticRuntimeExecution(launcher: f.launcher, executable: URL(fileURLWithPath: "/usr/bin/true"), directory: f.root))
        let observation = try await host.workflowObservation(commandID: command.commandID)
        #expect(observation.events.count <= 64 && !observation.historyComplete)
        let evidence = WorkflowRuntimeRecovery.evidence(command: command, snapshot: observation.snapshot,
            receipt: observation.receipt, events: observation.events, historyComplete: observation.historyComplete,
            child: nil, submissionStarted: true)
        #expect(evidence.decision == .undecidable && evidence.holdsProviderSlot)
        await host.shutdown()
    }

    @Test(arguments: [WorkflowRuntimeCheckpoint.afterChildPrepared, .beforeGO, .afterGO])
    func workflowOwnedChildFailureBoundariesNeverReplay(_ point: WorkflowRuntimeCheckpoint) async throws {
        let f = try WorkflowBindingFixture(body: "printf 'start\\n' >> starts\n/bin/sleep 10\n"); defer { f.remove() }
        let reached = WorkflowCheckpointTrace()
        try await f.runtime.grant([f.script]) {
            let binding = try f.binding(fault: {
                reached.record($0)
                if $0 == point { throw RuntimeFailure.storageBlocked }
            })
            let dispatch = try await f.reserve()
            _ = try await binding.start(dispatch)
            let deadline = ContinuousClock.now.advanced(by: .seconds(5))
            var evidence = try await binding.observe(dispatch)
            while evidence.holdsProviderSlot && ContinuousClock.now < deadline {
                try await Task.sleep(for: .milliseconds(10)); evidence = try await binding.observe(dispatch)
            }
            var groupDiagnostic = ""
            if evidence.holdsProviderSlot {
                let childURL = f.scheduling.store.directory.appendingPathComponent("runtimes/\(dispatch.attempt.id)/child.json")
                let child = try RuntimeStoragePolicy.read(WorkflowRuntimeChildRecord.self, at: childURL)
                let ps = URL(fileURLWithPath: "/bin/ps")
                do {
                    let result = try await CommandExecutionPolicy.$allowedTestExecutables.withValue([ps.path]) {
                        try await BoundedCommand.run(executable: ps,
                            arguments: ["-o", "pid,ppid,pgid,state,comm", "-g", String(child.process.pgid)],
                            directory: f.runtime.root, environment: ["PATH": "/usr/bin:/bin"], timeout: 2, limit: 4096)
                    }
                    groupDiagnostic = "group query exit=\(result.exitCode): \(result.stdout) \(result.stderr)"
                } catch { groupDiagnostic = "group query failed: \(error)" }
            }
            #expect(!evidence.holdsProviderSlot)
            #expect(evidence.decision == (point == .afterChildPrepared ? .acceptedNotDispatched : .terminationObserved),
                    "Requested \(point), reached \(reached.values); \(groupDiagnostic)")
            await binding.shutdown()
            let before = try? Data(contentsOf: f.runtime.root.appendingPathComponent("starts"))
            if point != .afterGO { #expect(before == nil) }
            let restored = try f.binding()
            _ = try await restored.start(dispatch)
            #expect((try? Data(contentsOf: f.runtime.root.appendingPathComponent("starts"))) == before)
            #expect(try f.scheduling.store.loadWorkflow(dispatch.workflowID).attempts[0].outcome == .unknown)
            await restored.shutdown()
        }
    }

    @Test func workflowTwoProjectsKeepDistinctRuntimeAndNeedArtifactValidation() async throws {
        let f = try WorkflowSchedulingFixture(), a = try RuntimeFixture(), b = try RuntimeFixture()
        defer { f.remove(); a.remove(); b.remove() }
        let aScript = try a.script("printf 'A' > result\n"), bScript = try b.script("printf 'B' > result\n")
        let aProject = f.project(), bProject = f.project()
        try await CommandExecutionPolicy.$allowedTestExecutables.withValue(Set([aScript, bScript, a.launcher].map(\.path))) {
            let binding = try WorkflowRuntimeBinding(store: f.store, launch: { dispatch in
                let runtime = dispatch.projectID == aProject.id ? a : b
                return .init(registration: try .init(project: f.store.project(dispatch.projectID), provider: .codex,
                    role: .implementation, directory: runtime.root,
                    executable: dispatch.projectID == aProject.id ? aScript : bScript, launcher: runtime.launcher),
                    capabilities: .init(provider: .codex, supported: [.implementation]), prompt: "synthetic")
            })
            let coordinator = try WorkflowCoordinator(store: f.store, driver: binding)
            let wa = try await f.activate(coordinator, steps: [f.step()], project: aProject)
            let wb = try await f.activate(coordinator, steps: [f.step()], project: bProject)
            let starts = try await coordinator.dispatchReady(now: f.now)
            #expect(starts.count == 2)
            for dispatch in starts.reversed() {
                let deadline = ContinuousClock.now.advanced(by: .seconds(5))
                var evidence = try await binding.observe(dispatch)
                while evidence.decision != .terminationObserved && ContinuousClock.now < deadline {
                    try await Task.sleep(for: .milliseconds(10)); evidence = try await binding.observe(dispatch)
                }
                #expect(evidence.decision == .terminationObserved)
                try await coordinator.observe(dispatch, expectedCommandRevision: f.commandRevision(dispatch), evidence: evidence)
            }
            let records = try [wa.id, wb.id].map { try f.store.loadWorkflow($0) }
            #expect(Set(records.compactMap { $0.attempts.first?.runtime?.workspaceID }).count == 2)
            #expect(records.allSatisfy { $0.attempts.first?.outcome != .succeeded && $0.execution?.results.isEmpty == true })
            #expect(try String(contentsOf: a.root.appendingPathComponent("result"), encoding: .utf8) == "A")
            #expect(try String(contentsOf: b.root.appendingPathComponent("result"), encoding: .utf8) == "B")
            await binding.shutdown()
        }
    }

    @Test func workflowRestoredIntentWithoutBindingNeverSpawns() async throws {
        let f = try WorkflowBindingFixture(); defer { f.remove() }
        let dispatch = try await f.reserve()
        try await f.runtime.grant([f.script]) {
            let restored = try f.binding()
            let evidence = try await restored.start(dispatch)
            #expect(evidence.decision == .undecidable && evidence.holdsProviderSlot)
            await restored.shutdown()
            #expect(!FileManager.default.fileExists(atPath: f.runtime.root.appendingPathComponent("starts").path))
            #expect(try f.scheduling.store.loadWorkflow(dispatch.workflowID).attempts.first?.runtime == nil)
        }
    }

    @Test func workflowJournalReplacementIsBlockedAfterReopen() async throws {
        let f = try WorkflowBindingFixture(); defer { f.remove() }
        try await f.runtime.grant([f.script]) {
            let binding = try f.binding(), dispatch = try await f.reserve()
            _ = try await binding.start(dispatch); _ = try await f.waitForTermination(binding, dispatch)
            await binding.shutdown()
            let database = f.scheduling.store.directory.appendingPathComponent("runtimes/\(dispatch.attempt.id)/runtime/runtime.sqlite")
            let original = database.appendingPathExtension("preserved")
            try FileManager.default.moveItem(at: database, to: original)
            try FileManager.default.copyItem(at: original, to: database)
            let restored = try f.binding()
            await #expect(throws: RuntimeFailure.storageBlocked) { try await restored.start(dispatch) }
            await restored.shutdown()
        }
    }

    @Test func workflowOwnedStopSurvivesExecutableReplacement() async throws {
        let f = try WorkflowBindingFixture(body: "while :; do /bin/sleep 1; done\n"); defer { f.remove() }
        try await f.runtime.grant([f.script]) {
            let binding = try f.binding(), dispatch = try await f.reserve()
            _ = try await binding.start(dispatch)
            let childURL = f.scheduling.store.directory.appendingPathComponent("runtimes/\(dispatch.attempt.id)/child.json")
            let deadline = ContinuousClock.now.advanced(by: .seconds(3))
            while try await binding.observe(dispatch).decision != .acceptedRunning && ContinuousClock.now < deadline {
                try await Task.sleep(for: .milliseconds(10))
            }
            let child = try RuntimeStoragePolicy.read(WorkflowRuntimeChildRecord.self, at: childURL)
            try FileManager.default.moveItem(at: f.script, to: f.runtime.root.appendingPathComponent("old.sh"))
            _ = try f.runtime.script("exit 0\n")
            await #expect(throws: RuntimeFailure.storageBlocked) { try await binding.interrupt(dispatch) }
            let observed = WorkflowRuntimeProcessProbe.observe(child.process)
            await binding.shutdown()
            #expect(observed == .exited)
        }
    }

    @Test func workflowConcurrentDuplicateSubmissionAndSecondWriterCannotSpawnAgain() async throws {
        let f = try WorkflowBindingFixture(); defer { f.remove() }
        try await f.runtime.grant([f.script]) {
            let binding = try f.binding(), dispatch = try await f.reserve()
            #expect(throws: (any Error).self) { try f.binding() }
            try await withThrowingTaskGroup(of: Void.self) { group in
                for _ in 0..<12 { group.addTask { _ = try await binding.start(dispatch) } }
                try await group.waitForAll()
            }
            _ = try await f.waitForTermination(binding, dispatch)
            #expect(try String(contentsOf: f.runtime.root.appendingPathComponent("starts"), encoding: .utf8) == "start\n")
            await binding.shutdown()
        }
    }

    @Test func workflowReceiptRecoveryDoesNotSpawnTwice() async throws {
        let f = try WorkflowBindingFixture(); defer { f.remove() }
        try await f.runtime.grant([f.script]) {
            let binding = try f.binding()
            let dispatch = try await f.reserve()
            _ = try await binding.start(dispatch)
            let ended = try await f.waitForTermination(binding, dispatch)
            #expect(ended.decision == .terminationObserved)
            _ = try await binding.start(dispatch)
            await binding.shutdown()
            let restored = try f.binding()
            _ = try await restored.start(dispatch)
            #expect(try await restored.observe(dispatch).decision == .terminationObserved)
            #expect(try String(contentsOf: f.runtime.root.appendingPathComponent("starts"), encoding: .utf8) == "start\n")
            #expect(try f.scheduling.store.loadWorkflow(dispatch.workflowID).attempts.first?.runtime != nil)
            await restored.shutdown()
        }
    }

    @Test(arguments: [WorkflowRuntimeCheckpoint.afterPrepared, .afterSubmissionStarted, .afterRuntimeAccepted])
    func workflowCrashBoundariesNeverReplay(_ point: WorkflowRuntimeCheckpoint) async throws {
        let f = try WorkflowBindingFixture(); defer { f.remove() }
        try await f.runtime.grant([f.script]) {
            let binding = try f.binding(fault: { if $0 == point { throw RuntimeFailure.storageBlocked } })
            let dispatch = try await f.reserve()
            await #expect(throws: RuntimeFailure.storageBlocked) { try await binding.start(dispatch) }
            await binding.shutdown()
            let restored = try f.binding()
            let evidence = try await restored.start(dispatch)
            if point == .afterPrepared { #expect(evidence.decision == .notSubmitted && !evidence.holdsProviderSlot) }
            if point == .afterSubmissionStarted { #expect(evidence.decision == .undecidable && evidence.holdsProviderSlot) }
            let before = try? Data(contentsOf: f.runtime.root.appendingPathComponent("starts"))
            _ = try await restored.start(dispatch)
            #expect((try? Data(contentsOf: f.runtime.root.appendingPathComponent("starts"))) == before)
            await restored.shutdown()
        }
    }

    @Test func workflowAcceptedNotDispatchedRequiresHistoryAndChildExit() throws {
        let f = WorkflowObservationFixture()
        var child = f.child(terminated: false)
        var run = f.run; run.state = .failed
        let pending = WorkflowRuntimeRecovery.evidence(command: f.command, snapshot: f.snapshot(run), receipt: try f.receipt(),
            events: f.events(), historyComplete: true, child: child, submissionStarted: true)
        #expect(pending.decision == .acceptedNotDispatched && pending.holdsProviderSlot)
        child = f.child(terminated: true)
        let stopped = WorkflowRuntimeRecovery.evidence(command: f.command, snapshot: f.snapshot(run), receipt: try f.receipt(),
            events: f.events(), historyComplete: true, child: child, submissionStarted: true)
        #expect(stopped.decision == .acceptedNotDispatched && !stopped.holdsProviderSlot)
        let partial = WorkflowRuntimeRecovery.evidence(command: f.command, snapshot: f.snapshot(run), receipt: try f.receipt(),
            events: [], historyComplete: false, child: child, submissionStarted: true)
        #expect(partial.decision == .undecidable && partial.holdsProviderSlot)
    }

    @Test func workflowRestoredUnknownWithoutMilestoneStaysUndecidable() throws {
        let f = WorkflowObservationFixture()
        var run = f.run; run.state = .unknown
        var receipt = try f.receipt(); receipt.delivery = .unknown
        let evidence = WorkflowRuntimeRecovery.evidence(command: f.command, snapshot: f.snapshot(run), receipt: receipt,
            events: f.events(), historyComplete: true, child: nil, submissionStarted: true)
        #expect(evidence.decision == .undecidable && evidence.holdsProviderSlot)
    }

    @Test func workflowWrongJournalHashGenerationOrExitProofCannotRelease() throws {
        let f = WorkflowObservationFixture()
        var run = f.run; run.state = .exited; run.exitCode = 0
        var receipt = try f.receipt(); receipt.delivery = .observed
        for child in [nil, f.child(terminated: false), f.child(terminated: true, generation: UUID())] {
            let evidence = WorkflowRuntimeRecovery.evidence(command: f.command, snapshot: f.snapshot(run), receipt: receipt,
                events: f.events(), historyComplete: true, child: child, submissionStarted: true)
            #expect(evidence.holdsProviderSlot)
        }
        var wrong = f.command; wrong.startTask = .init(goal: "different")
        let evidence = WorkflowRuntimeRecovery.evidence(command: wrong, snapshot: f.snapshot(run), receipt: receipt,
            events: f.events(), historyComplete: true, child: f.child(terminated: true), submissionStarted: true)
        #expect(evidence.holdsProviderSlot && !evidence.receiptMatches)
    }
}

private final class WorkflowPreparationBarrier: @unchecked Sendable {
    private let lock = NSLock(), gate = DispatchSemaphore(value: 0)
    private var isPrepared = false, hasReturned = false
    var prepared: Bool { lock.withLock { isPrepared } }
    var returned: Bool { lock.withLock { hasReturned } }
    func markReturned() { lock.withLock { hasReturned = true } }
    func release() { gate.signal() }
    func check(_ point: WorkflowRuntimeCheckpoint) throws {
        guard point == .afterChildPrepared else { return }
        lock.withLock { isPrepared = true }
        guard gate.wait(timeout: .now() + 5) == .success else { throw RuntimeFailure.notReady }
    }
}

private struct WorkflowObservationFixture {
    let storageID = UUID(), workspaceID = UUID(), generation = UUID(), runID = UUID(), commandID = UUID(), epoch = UUID()
    var command: RuntimeCommand { .init(commandID: commandID, kind: .startTask, storageID: storageID,
        serviceEpoch: epoch, workspaceID: workspaceID, expectedRevision: 0, startTask: .init(goal: "synthetic")) }
    var run: RuntimeRunSnapshot { .init(id: runID, generation: generation, commandID: commandID, goal: "synthetic") }
    func snapshot(_ run: RuntimeRunSnapshot) -> RuntimeSnapshot {
        .init(eventSequence: 1, storageID: storageID, workspaceID: workspaceID, revision: 1, runs: [run])
    }
    func receipt() throws -> RuntimeReceipt {
        .init(commandID: commandID, payloadHash: try WorkflowRuntimeRecovery.hash(command), acceptedRevision: 1, runID: runID,
              eventSequence: 1, payloadHashScheme: .sha256, commandKind: .startTask, acceptedServiceEpoch: epoch)
    }
    func events() -> [RuntimeEvent] {
        var event = RuntimeEvent(kind: .commandAccepted, runID: runID, state: .preparing); event.sequence = 1
        return [event]
    }
    func child(terminated: Bool, generation: UUID? = nil) -> WorkflowRuntimeChildRecord {
        .init(runID: runID, generation: generation ?? self.generation,
              process: .init(pid: 12345, pgid: 12345, uid: 501, startSeconds: 1, startMicroseconds: 0, bootID: "synthetic"),
              terminated: terminated)
    }
}

private final class WorkflowBindingFixture: @unchecked Sendable {
    let scheduling: WorkflowSchedulingFixture
    let runtime: RuntimeFixture
    let script: URL
    init(body: String = "printf 'start\\n' >> starts\nexit 0\n") throws {
        scheduling = try WorkflowSchedulingFixture(); runtime = try RuntimeFixture()
        script = try runtime.script(body)
    }
    func reserve() async throws -> WorkflowDispatch {
        let coordinator = try WorkflowCoordinator(store: scheduling.store, driver: WorkflowSyntheticDriver())
        _ = try await scheduling.activate(coordinator, steps: [scheduling.step()])
        let dispatch = try #require(try scheduling.store.reserveNext(now: scheduling.now))
        try scheduling.store.markSubmissionStarted(dispatch.attempt.commandID, expectedRevision: 0)
        return dispatch
    }
    func binding(fault: @escaping @Sendable (WorkflowRuntimeCheckpoint) throws -> Void = { _ in }) throws -> WorkflowRuntimeBinding {
        try WorkflowRuntimeBinding(store: scheduling.store, launch: { [self] dispatch in
            let registration = try WorkflowRegistration(project: scheduling.store.project(dispatch.projectID),
                provider: dispatch.attempt.provider, role: dispatch.attempt.role,
                directory: runtime.root, executable: script, launcher: runtime.launcher)
            return .init(registration: registration, capabilities: .init(provider: .codex, supported: [.implementation]),
                prompt: "synthetic")
        }, fault: fault)
    }
    func waitForTermination(_ binding: WorkflowRuntimeBinding, _ dispatch: WorkflowDispatch) async throws -> WorkflowRecoveryEvidence {
        let deadline = ContinuousClock.now.advanced(by: .seconds(5))
        while ContinuousClock.now < deadline {
            let evidence = try await binding.observe(dispatch)
            if evidence.decision == .terminationObserved { return evidence }
            try await Task.sleep(for: .milliseconds(10))
        }
        Issue.record("Synthetic child did not terminate within five seconds")
        return try await binding.observe(dispatch)
    }
    func remove() { scheduling.remove(); runtime.remove() }
}

private final class WorkflowCheckpointTrace: @unchecked Sendable {
    private let lock = NSLock()
    private let started = ContinuousClock.now
    private var checkpoints: [String] = []
    var values: [String] { lock.withLock { checkpoints } }
    func record(_ point: WorkflowRuntimeCheckpoint) {
        lock.withLock { checkpoints.append("\(point) at \(started.duration(to: .now))") }
    }
}
