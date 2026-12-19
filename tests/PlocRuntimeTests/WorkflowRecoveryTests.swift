import Foundation
import Testing
import PlocCore
@testable import PlocRuntime

struct WorkflowRecoveryTests {
    @Test func workflowReopenedStopRetainsUnknownSlotUntilOriginalExit() async throws {
        let f = try WorkflowSchedulingFixture(); defer { f.remove() }
        let driver = WorkflowSyntheticDriver(), c = try WorkflowCoordinator(store: f.store, driver: driver)
        let w = try await f.activate(c, steps: f.diamond())
        let first = try #require(try await c.dispatchReady(now: f.now).first)
        try await c.stop(w.id, expectedRevision: f.store.loadWorkflow(w.id).revision)
        let deadline = try #require(f.store.loadWorkflow(w.id).execution?.deadline)
        try f.reopen()
        let restored = try WorkflowCoordinator(store: f.store, driver: driver)
        #expect(try await restored.dispatchReady(now: deadline).isEmpty)
        #expect(try f.store.loadWorkflow(w.id).execution?.control == .stopping)
        #expect(try f.store.commands(workflowID: w.id).first?.holdsProviderSlot == true)
        #expect(throws: WorkflowArtifactError.invalidBinding) {
            try WorkflowArtifactBridge.current(first, store: f.store, now: first.reservation.deadline)
        }
        await driver.configure(interrupt: f.terminated())
        #expect(try await restored.dispatchReady(now: deadline).isEmpty)
        let record = try f.store.loadWorkflow(w.id)
        #expect(record.state == .cancelled && record.attempts.first?.outcome == .unknown)
        #expect(record.execution?.results.isEmpty == true)
        #expect(try f.store.commands(workflowID: w.id).first?.holdsProviderSlot == false)
        #expect(await driver.starts == [first])
    }

    @Test func workflowStopKeepsOnlyCommittedResultsAcrossReopen() async throws {
        let f = try WorkflowSchedulingFixture(); defer { f.remove() }
        let driver = WorkflowSyntheticDriver(), c = try WorkflowCoordinator(store: f.store, driver: driver)
        let w = try await f.activate(c, steps: f.diamond())
        let root = try #require(try await c.dispatchReady(now: f.now).first)
        try await f.finish(c, root)
        let branches = try await c.dispatchReady(now: f.now)
        try #require(branches.count == 2)
        try await c.stop(w.id, expectedRevision: f.store.loadWorkflow(w.id).revision)
        let waiting = try f.store.loadWorkflow(w.id)
        #expect(waiting.execution?.control == .stopping)
        await #expect(throws: WorkflowError.invalidTransition) { try await f.finish(c, branches[0]) }
        #expect(try f.store.loadWorkflow(w.id) == waiting)
        #expect(try f.store.commands(workflowID: w.id).filter(\.holdsProviderSlot).count == 2)
        let first = branches[0]
        #expect(throws: WorkflowExecutionStopped.self) {
            try WorkflowArtifactBridge.current(first, store: f.store, now: f.now)
        }
        let mismatched = WorkflowDispatch(workflowID: w.id, projectID: UUID(), planDigest: first.planDigest,
            attempt: first.attempt, reservation: first.reservation)
        #expect(throws: WorkflowArtifactError.invalidBinding) {
            try WorkflowArtifactBridge.current(mismatched, store: f.store, now: f.now)
        }
        for branch in branches {
            let revision = try f.commandRevision(branch)
            try await c.observe(branch, expectedCommandRevision: revision, evidence: f.terminated())
            try await c.observe(branch, expectedCommandRevision: revision, evidence: f.terminated())
            #expect(try f.commandRevision(branch) == revision + 1)
        }
        let stopped = try f.store.loadWorkflow(w.id), commands = try f.store.commands(workflowID: w.id)
        #expect(stopped.state == .cancelled && stopped.execution?.control == .stopped)
        #expect(stopped.attempts.map(\.outcome) == [.succeeded, .unknown, .unknown])
        #expect(stopped.execution?.results.map(\.attemptID) == [root.attempt.id])
        #expect(commands.count == 3 && commands.allSatisfy { $0.recovery == .terminationObserved && !$0.holdsProviderSlot })
        try await f.finish(c, root)
        await #expect(throws: WorkflowError.invalidTransition) { try await f.finish(c, branches[0]) }
        try f.reopen()
        let reopened = try WorkflowCoordinator(store: f.store, driver: driver)
        #expect(try await reopened.dispatchReady(now: f.now).isEmpty)
        #expect(try f.store.loadWorkflow(w.id) == stopped)
        #expect(try f.store.commands(workflowID: w.id) == commands)
        #expect(await driver.starts.count == 3)
        #expect(await driver.interrupts.count == 2)
    }

    @Test(arguments: [false, true])
    func workflowTimeoutRetriesFailedOwnedStop(workflowDeadline: Bool) async throws {
        let f = try WorkflowSchedulingFixture(); defer { f.remove() }
        let driver = WorkflowFailingStopDriver(), c = try WorkflowCoordinator(store: f.store, driver: driver)
        let w = try await f.activate(c, steps: [f.step()], policy: .init(attemptTimeoutSeconds: 1, workflowTimeoutSeconds: 5))
        _ = try await c.dispatchReady(now: f.now)
        let expired = f.now.addingTimeInterval(workflowDeadline ? 6 : 2)
        await #expect(throws: WorkflowError.invalidValue) { try await c.dispatchReady(now: expired) }
        #expect(try f.store.commands(workflowID: w.id)[0].holdsProviderSlot)
        #expect(try await c.dispatchReady(now: expired).isEmpty)
        #expect(await driver.stops == 2)
        #expect(try !f.store.commands(workflowID: w.id)[0].holdsProviderSlot)
        if workflowDeadline { #expect(try f.store.loadWorkflow(w.id).state == .failed) }
    }

    @Test func workflowStaleRecoveryCannotReleaseRunningSlot() async throws {
        let f = try WorkflowSchedulingFixture(); defer { f.remove() }
        let c = try WorkflowCoordinator(store: f.store, driver: WorkflowSyntheticDriver())
        let w = try await f.activate(c, steps: [f.step()])
        let start = try #require(try await c.dispatchReady(now: f.now).first)
        var stale = WorkflowRecoveryEvidence(); stale.journalIdentityMatches = true; stale.historyComplete = true
        stale.receiptMatches = true; stale.dispatch = .notReached; stale.child = .exited
        await #expect(throws: WorkflowError.conflict) { try await c.observe(start, expectedCommandRevision: 1, evidence: stale) }
        #expect(try f.store.commands(workflowID: w.id)[0].holdsProviderSlot)
    }

    @Test func workflowCannotActivateWithUnboundUnknownCommand() async throws {
        let f = try WorkflowSchedulingFixture(); defer { f.remove() }
        let c = try WorkflowCoordinator(store: f.store, driver: WorkflowSyntheticDriver())
        let project = f.project(); try f.store.saveProject(project)
        var record = WorkflowRecord(projectID: project.id, goal: "Unbound intent")
        let plan = try WorkflowPlanVersion(workflowID: record.id, version: 1, steps: [f.step()]); record.plans = [plan]
        try f.store.createWorkflow(record)
        try f.store.transitionWorkflow(record.id, to: .planning, expectedRevision: 0)
        try f.store.transitionWorkflow(record.id, to: .awaitingPlanApproval, expectedRevision: 1)
        _ = try f.store.accept(.init(workflowID: record.id, payload: Data("unresolved-runtime-command".utf8)))
        await #expect(throws: WorkflowError.invalidTransition) {
            try await c.activateSynthetic(record.id, planID: plan.id, expectedRevision: 2, now: f.now)
        }
    }

    @Test func workflowStopDuringSubmissionKeepsTerminalEvidence() async throws {
        let f = try WorkflowSchedulingFixture(); defer { f.remove() }
        let driver = WorkflowSuspendingDriver(), c = try WorkflowCoordinator(store: f.store, driver: driver)
        let w = try await f.activate(c, steps: [f.step(), f.step(), f.step()])
        let dispatch = Task { try await c.dispatchReady(now: f.now) }
        await driver.waitForStart()
        try await c.stop(w.id, expectedRevision: f.store.loadWorkflow(w.id).revision)
        await driver.release()
        #expect(try await dispatch.value.count == 1)
        #expect(try f.store.loadWorkflow(w.id).state == .cancelled)
        #expect(try f.store.commands(workflowID: w.id)[0].recovery == .terminationObserved)
    }

    @Test(arguments: [WorkflowStoreFaultPoint.afterRecordWrite, .beforeCommit, .afterCommit])
    func workflowReservationAndIntentAreAtomicAndNeverDispatchAfterWriteFailure(point: WorkflowStoreFaultPoint) async throws {
        let f = try WorkflowSchedulingFixture(); defer { f.remove() }
        let c = try WorkflowCoordinator(store: f.store, driver: WorkflowSyntheticDriver())
        let w = try await f.activate(c, steps: [f.step()])
        f.store.close()
        let failing = try WorkflowStore.open(storageDirectory: f.root, fault: { if $0 == point { throw WorkflowStoreError.storageBlocked } })
        #expect(throws: WorkflowStoreError.storageBlocked) { try failing.reserveNext(now: f.now) }
        failing.close(); f.store = try WorkflowStore.open(storageDirectory: f.root)
        let record = try f.store.loadWorkflow(w.id), commands = try f.store.commands(workflowID: w.id)
        #expect(record.attempts.count == (point == .afterCommit ? 1 : 0))
        #expect(commands.count == record.attempts.count && record.execution?.reservations.count == commands.count)
        let driver = WorkflowSyntheticDriver(), restored = try WorkflowCoordinator(store: f.store, driver: driver)
        #expect(try await restored.dispatchReady(now: f.now).isEmpty)
        try await restored.resume(w.id, expectedRevision: f.store.loadWorkflow(w.id).revision, now: f.now)
        #expect(try await restored.dispatchReady(now: f.now).count == (point == .afterCommit ? 0 : 1))
    }

    @Test func workflowSyntheticActivationCannotOpenActualGate() async throws {
        let f = try WorkflowSchedulingFixture(); defer { f.remove() }
        let driver = WorkflowSyntheticDriver(), c = try WorkflowCoordinator(store: f.store, driver: driver)
        await #expect(throws: WorkflowError.invalidValue) {
            try await f.activate(c, steps: [f.step()], project: .init(repositoryIdentity: "not-synthetic", targetRef: "refs/heads/main"))
        }
        #expect(try await c.dispatchReady(now: f.now).isEmpty)
        #expect(await driver.starts.isEmpty)
    }

    @Test func workflowExplicitRetryRequiredAfterProvenNotSubmitted() async throws {
        let f = try WorkflowSchedulingFixture(); defer { f.remove() }
        let c = try WorkflowCoordinator(store: f.store, driver: WorkflowSyntheticDriver())
        let w = try await f.activate(c, steps: [f.step()])
        let first = try #require(try f.store.reserveNext(now: f.now))
        var e = WorkflowRecoveryEvidence(); e.journalIdentityMatches = true; e.historyComplete = true
        e.submissionNeverStarted = true; e.noSubmissionInFlight = true; e.child = .neverCreated
        try await c.observe(first, expectedCommandRevision: f.commandRevision(first), evidence: e)
        #expect(try await c.dispatchReady(now: f.now).isEmpty)
        try await c.retryStep(w.id, stepID: first.attempt.stepID, expectedRevision: f.store.loadWorkflow(w.id).revision)
        let retry = try #require(try await c.dispatchReady(now: f.now).first)
        #expect(retry.attempt.commandID != first.attempt.commandID)
        #expect(try f.store.commands(workflowID: w.id).count == 2)
    }

    @Test func workflowAggregateRejectsSuccessWithoutTerminationEvidence() async throws {
        let f = try WorkflowSchedulingFixture(); defer { f.remove() }
        let c = try WorkflowCoordinator(store: f.store, driver: WorkflowSyntheticDriver())
        let w = try await f.activate(c, steps: [f.step()])
        let dispatch = try #require(try await c.dispatchReady(now: f.now).first), artifact = f.artifact(dispatch)
        let result = WorkflowStepResult(attemptID: dispatch.attempt.id, artifact: artifact,
            validations: [.init(attemptID: dispatch.attempt.id, targetDigest: artifact.digest, validationID: "unit",
                                 source: .synthetic, exitCode: 0, timedOut: false)])
        #expect(throws: WorkflowError.invalidTransition) {
            try f.store.updateWorkflow(w.id, expectedRevision: f.store.loadWorkflow(w.id).revision) {
                $0.attempts[0].outcome = .succeeded; $0.execution?.results.append(result)
            }
        }
    }

    @Test func workflowArtifactBindingsRejectUnrelatedParentAndHistoricalReuse() async throws {
        let f = try WorkflowSchedulingFixture(); defer { f.remove() }
        let c = try WorkflowCoordinator(store: f.store, driver: WorkflowSyntheticDriver())
        let w = try await f.activate(c, steps: f.diamond())
        let root = try #require(try await c.dispatchReady(now: f.now).first); try await f.finish(c, root)
        let branches = try await c.dispatchReady(now: f.now)
        var record = try f.store.loadWorkflow(w.id)
        let prior = try #require(record.execution?.reservations.last)
        let lastIndex = try #require(record.execution?.reservations.count) - 1
        record.execution?.reservations[lastIndex] = .init(attemptID: prior.attemptID,
            inputArtifactIDs: [UUID()], scheduledAt: prior.scheduledAt, deadline: prior.deadline, ordinal: prior.ordinal)
        #expect(throws: WorkflowError.invalidReference) { try record.validate(project: f.store.project(record.projectID)) }
        #expect(branches.count == 2)
    }

    @Test func workflowDoesNotReplayUnknownAttempt() async throws {
        let f = try WorkflowSchedulingFixture(); defer { f.remove() }
        let driver = WorkflowSyntheticDriver(), c = try WorkflowCoordinator(store: f.store, driver: driver)
        let w = try await f.activate(c, steps: [f.step(), f.step()])
        await driver.configure(failStart: true)
        await #expect(throws: WorkflowError.invalidValue) { try await c.dispatchReady(now: f.now) }
        let before = try f.store.loadWorkflow(w.id)
        #expect(before.attempts.count == 1 && before.attempts[0].outcome == .unknown)
        try f.reopen()
        let restoredDriver = WorkflowSyntheticDriver(), restored = try WorkflowCoordinator(store: f.store, driver: restoredDriver)
        #expect(try await restored.dispatchReady(now: f.now).isEmpty)
        try await restored.resume(w.id, expectedRevision: f.store.loadWorkflow(w.id).revision, now: f.now)
        let next = try await restored.dispatchReady(now: f.now)
        #expect(next.count == 1 && next[0].attempt.stepID != before.attempts[0].stepID)
        #expect(try f.store.commands(workflowID: w.id).allSatisfy(\.holdsProviderSlot))
        #expect(await restoredDriver.starts.count == 1)
    }

    @Test func workflowPreparedIntentAndAcceptedNotDispatchedKeepSlots() async throws {
        let f = try WorkflowSchedulingFixture(); defer { f.remove() }
        let c = try WorkflowCoordinator(store: f.store, driver: WorkflowSyntheticDriver())
        let w = try await f.activate(c, steps: [f.step(), f.step(), f.step()])
        let first = try #require(try f.store.reserveNext(now: f.now))
        let second = try #require(try f.store.reserveNext(now: f.now))
        #expect(try f.store.reserveNext(now: f.now) == nil)
        #expect(try f.store.commands(workflowID: w.id).allSatisfy { !$0.submissionStarted && $0.holdsProviderSlot })
        var e = WorkflowRecoveryEvidence(); e.journalIdentityMatches = true; e.historyComplete = true
        e.receiptMatches = true; e.dispatch = .notReached
        try await c.observe(first, expectedCommandRevision: f.commandRevision(first), evidence: e)
        #expect(try f.store.reserveNext(now: f.now) == nil)
        e.child = .exited; e.historyComplete = false
        try await c.observe(first, expectedCommandRevision: f.commandRevision(first), evidence: e)
        #expect(try f.store.reserveNext(now: f.now) == nil)
        e.historyComplete = true
        try await c.observe(first, expectedCommandRevision: f.commandRevision(first), evidence: e)
        let third = try #require(try f.store.reserveNext(now: f.now))
        #expect(third.attempt.stepID != first.attempt.stepID && third.attempt.stepID != second.attempt.stepID)
        #expect(try f.store.loadWorkflow(w.id).attempts[0].outcome == .unknown)
        #expect(try f.store.reserveNext(now: f.now) == nil)
    }

    @Test func workflowPauseDoesNotInterruptAndStopWaitsForExit() async throws {
        let f = try WorkflowSchedulingFixture(); defer { f.remove() }
        let driver = WorkflowSyntheticDriver(), c = try WorkflowCoordinator(store: f.store, driver: driver)
        let w = try await f.activate(c, steps: f.diamond())
        let first = try #require(try await c.dispatchReady(now: f.now).first)
        try await c.pause(w.id, expectedRevision: f.store.loadWorkflow(w.id).revision)
        #expect(await driver.interrupts.isEmpty)
        #expect(try await c.dispatchReady(now: f.now).isEmpty)
        try await c.stop(w.id, expectedRevision: f.store.loadWorkflow(w.id).revision)
        #expect(await driver.interrupts == [first.attempt.id])
        #expect(try f.store.loadWorkflow(w.id).execution?.control == .stopping)
        #expect(try f.store.commands(workflowID: w.id)[0].holdsProviderSlot)
        try await c.observe(first, expectedCommandRevision: f.commandRevision(first), evidence: f.terminated())
        #expect(try f.store.loadWorkflow(w.id).state == .cancelled)
        #expect(!f.store.storageBlocked)
    }

    @Test func workflowRetryBudgetSurvivesReopening() async throws {
        let f = try WorkflowSchedulingFixture(); defer { f.remove() }
        var c = try WorkflowCoordinator(store: f.store, driver: WorkflowSyntheticDriver())
        let w = try await f.activate(c, steps: [f.step()])
        for index in 0..<3 {
            let dispatch = try #require(try await c.dispatchReady(now: f.now).first)
            try await f.finish(c, dispatch, outcome: .failed)
            if index < 2 {
                try f.reopen(); c = try WorkflowCoordinator(store: f.store, driver: WorkflowSyntheticDriver())
                #expect(try await c.dispatchReady(now: f.now).isEmpty)
                try await c.resume(w.id, expectedRevision: f.store.loadWorkflow(w.id).revision, now: f.now)
            }
        }
        #expect(try await c.dispatchReady(now: f.now).isEmpty)
        let record = try f.store.loadWorkflow(w.id)
        #expect(record.attempts.count == 3)
        await #expect(throws: WorkflowError.invalidTransition) {
            try await c.retryStep(w.id, stepID: record.attempts[0].stepID, expectedRevision: record.revision)
        }
    }

    @Test func workflowReplacedParentInvalidatesRunningAndCompletedDescendants() async throws {
        let f = try WorkflowSchedulingFixture(); defer { f.remove() }
        let driver = WorkflowSyntheticDriver(), c = try WorkflowCoordinator(store: f.store, driver: driver)
        let w = try await f.activate(c, steps: f.diamond())
        let root = try #require(try await c.dispatchReady(now: f.now).first); try await f.finish(c, root)
        let branches = try await c.dispatchReady(now: f.now); try await f.finish(c, branches[0])
        let before = try f.store.loadWorkflow(w.id)
        try await c.retryStep(w.id, stepID: root.attempt.stepID, expectedRevision: before.revision)
        let invalidated = try #require(f.store.loadWorkflow(w.id).execution)
        #expect(invalidated.invalidatedAttemptIDs == Set(branches.map { $0.attempt.id }))
        #expect(invalidated.results == before.execution?.results)
        #expect(await driver.interrupts == [branches[1].attempt.id])
        #expect(try f.store.commands(workflowID: w.id).first { $0.id == branches[1].attempt.commandID }?.holdsProviderSlot == true)
        let retry = try #require(try await c.dispatchReady(now: f.now).first)
        #expect(retry.attempt.stepID == root.attempt.stepID)
        try await f.finish(c, retry)
        try await f.finish(c, branches[1]) // A late success remains stale and does not unlock the join.
        #expect(try await c.dispatchReady(now: f.now).isEmpty)
        for branch in branches {
            try await c.retryStep(w.id, stepID: branch.attempt.stepID, expectedRevision: f.store.loadWorkflow(w.id).revision)
        }
        let resumed = try await c.dispatchReady(now: f.now)
        #expect(resumed.count == 2)
        #expect(resumed.allSatisfy { $0.reservation.inputArtifactIDs == [retry.attempt.id] })
        for branch in resumed { try await f.finish(c, branch) }
        #expect(try await c.dispatchReady(now: f.now).count == 1)
    }

    @Test func workflowQueueWaitCountsTowardDeadline() async throws {
        let f = try WorkflowSchedulingFixture(); defer { f.remove() }
        let driver = WorkflowSyntheticDriver(), c = try WorkflowCoordinator(store: f.store, driver: driver)
        _ = try await f.activate(c, steps: [f.step(role: .review)])
        let occupying = try #require(try await c.dispatchReady(now: f.now).first)
        let waiting = try await f.activate(c, steps: [f.step(role: .review)],
                                           policy: .init(attemptTimeoutSeconds: 5, workflowTimeoutSeconds: 10))
        #expect(try await c.dispatchReady(now: f.now.addingTimeInterval(11)).isEmpty)
        #expect(try f.store.loadWorkflow(waiting.id).state == .failed)
        #expect(try f.store.loadWorkflow(waiting.id).attempts.isEmpty)
        try await f.finish(c, occupying)
        #expect(try await c.dispatchReady(now: f.now.addingTimeInterval(12)).isEmpty)
    }

    @Test func workflowLateRunningObservationCannotReviveTerminalSlot() async throws {
        let f = try WorkflowSchedulingFixture(); defer { f.remove() }
        let c = try WorkflowCoordinator(store: f.store, driver: WorkflowSyntheticDriver())
        let w = try await f.activate(c, steps: [f.step()])
        let start = try #require(try await c.dispatchReady(now: f.now).first)
        try await f.finish(c, start)
        var late = WorkflowRecoveryEvidence(); late.journalIdentityMatches = true; late.receiptMatches = true
        late.dispatch = .reached; late.child = .alive
        try await c.observe(start, expectedCommandRevision: f.commandRevision(start), evidence: late)
        #expect(try f.store.commands(workflowID: w.id)[0].recovery == .terminationObserved)
        #expect(try !f.store.commands(workflowID: w.id)[0].holdsProviderSlot)
    }

    @Test func workflowAggregateCannotRewriteHistoryOrUseStaleRevision() async throws {
        let f = try WorkflowSchedulingFixture(); defer { f.remove() }
        let c = try WorkflowCoordinator(store: f.store, driver: WorkflowSyntheticDriver())
        let w = try await f.activate(c, steps: [f.step()])
        let start = try #require(try await c.dispatchReady(now: f.now).first); try await f.finish(c, start)
        let record = try f.store.loadWorkflow(w.id)
        #expect(throws: WorkflowError.invalidTransition) {
            try f.store.updateWorkflow(w.id, expectedRevision: record.revision) { $0.plans = [] }
        }
        #expect(throws: WorkflowError.invalidTransition) {
            try f.store.updateWorkflow(w.id, expectedRevision: record.revision) { $0.execution?.results = [] }
        }
        #expect(throws: WorkflowError.conflict) {
            try f.store.updateWorkflow(w.id, expectedRevision: record.revision - 1) { $0.execution?.control = .paused }
        }
        #expect(try f.store.loadWorkflow(w.id) == record)
        #expect(!f.store.storageBlocked)
    }

    @Test func workflowAttemptTimeoutCannotBecomeLateSuccess() async throws {
        let f = try WorkflowSchedulingFixture(); defer { f.remove() }
        let driver = WorkflowSyntheticDriver(), c = try WorkflowCoordinator(store: f.store, driver: driver)
        let w = try await f.activate(c, steps: [f.step()], policy: .init(attemptTimeoutSeconds: 1, workflowTimeoutSeconds: 10))
        let first = try #require(try await c.dispatchReady(now: f.now).first)
        #expect(try await c.dispatchReady(now: f.now.addingTimeInterval(2)).isEmpty)
        try await f.finish(c, first)
        #expect(try f.store.loadWorkflow(w.id).attempts[0].outcome == .failed)
        #expect(try f.store.loadWorkflow(w.id).execution?.timedOutAttemptIDs == [first.attempt.id])
    }
}

private actor WorkflowFailingStopDriver: WorkflowExecutionDriver {
    private(set) var stops = 0
    func start(_ dispatch: WorkflowDispatch) async throws -> WorkflowRecoveryEvidence { .init() }
    func interrupt(_ dispatch: WorkflowDispatch) async throws -> WorkflowRecoveryEvidence {
        stops += 1
        if stops == 1 { throw WorkflowError.invalidValue }
        var evidence = WorkflowRecoveryEvidence(); evidence.journalIdentityMatches = true; evidence.receiptMatches = true
        evidence.child = .exited; evidence.terminalResultMatches = true
        return evidence
    }
}

private actor WorkflowSuspendingDriver: WorkflowExecutionDriver {
    private var pending: CheckedContinuation<WorkflowRecoveryEvidence, Never>?
    private var started: CheckedContinuation<Void, Never>?
    func waitForStart() async {
        if pending != nil { return }
        await withCheckedContinuation { started = $0 }
    }
    func start(_ dispatch: WorkflowDispatch) async throws -> WorkflowRecoveryEvidence {
        await withCheckedContinuation {
            pending = $0; started?.resume(); started = nil
        }
    }
    func interrupt(_ dispatch: WorkflowDispatch) async throws -> WorkflowRecoveryEvidence {
        var e = WorkflowRecoveryEvidence(); e.journalIdentityMatches = true; e.receiptMatches = true
        e.child = .exited; e.terminalResultMatches = true; return e
    }
    func release() {
        var e = WorkflowRecoveryEvidence(); e.journalIdentityMatches = true; e.receiptMatches = true
        e.child = .alive; e.dispatch = .reached; pending?.resume(returning: e); pending = nil
    }
}
