import Foundation
import PlocCore
import PlocRuntimeProtocol
import Testing
@testable import PlocRuntime

struct WorkflowObservationTests {
    @Test func workflowObservationDiscardsLateEvidenceAndRejectsConcurrentPoll() async throws {
        let f = try WorkflowSchedulingFixture(); defer { f.remove() }
        let driver = WorkflowDelayedPollingDriver(), c = try WorkflowCoordinator(store: f.store, driver: driver)
        let w = try await f.activate(c, steps: [f.step()])
        let dispatch = try #require(try await c.dispatchReady(now: f.now).first)
        let poll = Task { try await c.pollRuntime(now: f.now) }
        await driver.waitForQuery()
        await #expect(throws: WorkflowError.conflict) { try await c.pollRuntime(now: f.now) }
        try await c.observe(dispatch, expectedCommandRevision: f.commandRevision(dispatch), evidence: f.terminated())
        await driver.completeQuery()
        let report = try await poll.value
        #expect(report.observedCommandIDs.isEmpty && report.failures.count == 1)
        #expect(report.failures.first?.error as? WorkflowError == .conflict)
        #expect(try f.store.commands(workflowID: w.id)[0].recovery == .terminationObserved)
        #expect(try !f.store.commands(workflowID: w.id)[0].holdsProviderSlot)
    }

    @Test func workflowObservationContinuesAfterOneProjectQueryFails() async throws {
        let f = try WorkflowSchedulingFixture(); defer { f.remove() }
        let driver = WorkflowPollingDriver(), c = try WorkflowCoordinator(store: f.store, driver: driver)
        let a = try await f.activate(c, steps: [f.step()]), b = try await f.activate(c, steps: [f.step()])
        _ = try await c.dispatchReady(now: f.now)
        await driver.fail(a.id)
        let report = try await c.pollRuntime(now: f.now)
        #expect(report.failures.count == 1 && report.failures.first?.workflowID == a.id)
        #expect(report.observedCommandIDs.count == 1)
        #expect(try f.store.commands(workflowID: a.id)[0].holdsProviderSlot)
        #expect(try !f.store.commands(workflowID: b.id)[0].holdsProviderSlot)
        #expect(await driver.starts == 2)
    }

    @Test func workflowObservationLoopCancelsAndStopsOwnedTimeoutWithoutNewDispatch() async throws {
        let f = try WorkflowSchedulingFixture(), runtime = try RuntimeFixture()
        defer { f.remove(); runtime.remove() }
        let script = try runtime.script("printf 'start\\n' >> starts\nwhile :; do /bin/sleep 1; done\n")
        try await runtime.grant([script]) {
            let binding = try WorkflowRuntimeBinding(store: f.store, launch: { dispatch in
                .init(registration: try .init(project: f.store.project(dispatch.projectID), provider: .codex,
                    role: .implementation, directory: runtime.root, executable: script, launcher: runtime.launcher),
                    capabilities: .init(provider: .codex, supported: [.implementation]), prompt: "synthetic")
            })
            let c = try WorkflowCoordinator(store: f.store, driver: binding)
            let w = try await f.activate(c, steps: [f.step(), f.step()], policy: .init(attemptTimeoutSeconds: 1, workflowTimeoutSeconds: 10))
            // Reserve only the first step so periodic observation cannot secretly dispatch the second.
            let dispatch = try #require(try f.store.reserveNext(now: f.now))
            try f.store.markSubmissionStarted(dispatch.attempt.commandID, expectedRevision: 0)
            _ = try await binding.start(dispatch)
            let readinessStarted = ContinuousClock.now
            let deadline = readinessStarted.advanced(by: .seconds(4))
            while try await binding.observe(dispatch).decision != .acceptedRunning && ContinuousClock.now < deadline {
                try await Task.sleep(for: .milliseconds(10))
            }
            let childURL = f.store.directory.appendingPathComponent("runtimes/\(dispatch.attempt.id)/child.json")
            let child = try RuntimeStoragePolicy.read(WorkflowRuntimeChildRecord.self, at: childURL)
            let observationStarted = ContinuousClock.now
            let updates = WorkflowUpdateCounter()
            let observation = Task {
                try await c.observeContinuously(every: .milliseconds(10), now: { f.now.addingTimeInterval(2) }) { report in
                    await updates.append(report)
                }
            }
            while await updates.count < 2 && ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(10)) }
            observation.cancel()
            do { try await observation.value; Issue.record("Observation loop ignored cancellation") }
            catch is CancellationError {} catch { Issue.record("Unexpected observer failure: \(error)") }
            let count = await updates.count
            try await Task.sleep(for: .milliseconds(30))
            let finalCount = await updates.count
            #expect(count >= 2 && finalCount == count, "ready/setup=\(readinessStarted.duration(to: observationStarted)), observation=\(observationStarted.duration(to: .now)), reports=\(count), finalReports=\(finalCount)")
            #expect(await updates.failures == 0)
            #expect(WorkflowRuntimeProcessProbe.observe(child.process) == .exited)
            #expect(try !f.store.commands(workflowID: w.id)[0].holdsProviderSlot)
            let record = try f.store.loadWorkflow(w.id)
            #expect(record.attempts.count == 1 && record.execution?.timedOutAttemptIDs == [dispatch.attempt.id])
            #expect(record.execution?.results.isEmpty == true)
            await binding.shutdown()
        }
    }
}

private actor WorkflowPollingDriver: WorkflowObservationDriver {
    private(set) var starts = 0
    private var failing: UUID?
    func fail(_ id: UUID) { failing = id }
    func start(_ dispatch: WorkflowDispatch) async throws -> WorkflowRecoveryEvidence { starts += 1; return .init() }
    func interrupt(_ dispatch: WorkflowDispatch) async throws -> WorkflowRecoveryEvidence { .init() }
    func observe(_ dispatch: WorkflowDispatch) async throws -> WorkflowRecoveryEvidence {
        if dispatch.workflowID == failing { throw RuntimeFailure.storageBlocked }
        var evidence = WorkflowRecoveryEvidence(); evidence.journalIdentityMatches = true; evidence.receiptMatches = true
        evidence.child = .exited; evidence.terminalResultMatches = true
        return evidence
    }
}

private actor WorkflowUpdateCounter {
    private(set) var count = 0, failures = 0
    func append(_ report: WorkflowObservationReport) { count += 1; failures += report.failures.count }
}

private actor WorkflowDelayedPollingDriver: WorkflowObservationDriver {
    private var query: CheckedContinuation<WorkflowRecoveryEvidence, Never>?
    private var waiter: CheckedContinuation<Void, Never>?
    func start(_ dispatch: WorkflowDispatch) async throws -> WorkflowRecoveryEvidence { .init() }
    func interrupt(_ dispatch: WorkflowDispatch) async throws -> WorkflowRecoveryEvidence { .init() }
    func observe(_ dispatch: WorkflowDispatch) async throws -> WorkflowRecoveryEvidence {
        await withCheckedContinuation { query = $0; waiter?.resume(); waiter = nil }
    }
    func waitForQuery() async {
        if query == nil { await withCheckedContinuation { waiter = $0 } }
    }
    func completeQuery() {
        var evidence = WorkflowRecoveryEvidence(); evidence.journalIdentityMatches = true; evidence.receiptMatches = true
        evidence.dispatch = .reached; evidence.child = .alive
        query?.resume(returning: evidence); query = nil
    }
}
