import Foundation
import PlocCore

/// Narrow scheduling boundary. P2 only activates explicit synthetic projects.
/// A P3 implementation must validate journal/run identity and ownership before returning observations or interrupting.
public protocol WorkflowExecutionDriver: Sendable {
    func start(_ dispatch: WorkflowDispatch) async throws -> WorkflowRecoveryEvidence
    func interrupt(_ dispatch: WorkflowDispatch) async throws -> WorkflowRecoveryEvidence
}

public protocol WorkflowObservationDriver: WorkflowExecutionDriver {
    func observe(_ dispatch: WorkflowDispatch) async throws -> WorkflowRecoveryEvidence
}

public struct WorkflowObservationReport: Sendable {
    public struct Failure: Sendable {
        public let workflowID: UUID
        public let commandID: UUID?
        public let error: any Error
    }
    public var observedCommandIDs: [UUID] = []
    public var failures: [Failure] = []
}

public actor WorkflowCoordinator {
    private let store: WorkflowStore
    private let driver: any WorkflowExecutionDriver
    private var polling = false
    private var observingContinuously = false

    /// Reconcile existing commands and owned deadlines only. Never reserves or replays work.
    public func pollRuntime(now: Date) async throws -> WorkflowObservationReport {
        guard now.timeIntervalSince1970.isFinite else { throw WorkflowError.invalidValue }
        guard let observer = driver as? any WorkflowObservationDriver else { throw WorkflowAdapterError.unsupportedCapability }
        guard !polling else { throw WorkflowError.conflict }
        polling = true; defer { polling = false }
        var report = WorkflowObservationReport()
        let archived = Set(try store.archives().map(\.workflowID))
        for workflow in try store.workflows() where !archived.contains(workflow.id) {
            try Task.checkCancellation()
            // Mark elapsed deadlines before an exit observation can release the attempt's slot.
            do { try await expire(workflow.id, now: now) }
            catch is CancellationError { throw CancellationError() }
            catch { report.failures.append(.init(workflowID: workflow.id, commandID: nil, error: error)) }
            let commands: [WorkflowCommandIntent]
            do { commands = try store.commands(workflowID: workflow.id).filter(\.holdsProviderSlot) }
            catch { report.failures.append(.init(workflowID: workflow.id, commandID: nil, error: error)); continue }
            for command in commands {
                try Task.checkCancellation()
                do {
                    let dispatch = try JSONDecoder().decode(WorkflowDispatch.self, from: command.payload)
                    _ = try binding(dispatch)
                    let evidence = try await observer.observe(dispatch)
                    try Task.checkCancellation()
                    try observe(dispatch, expectedCommandRevision: command.revision, evidence: evidence)
                    report.observedCommandIDs.append(command.id)
                } catch is CancellationError { throw CancellationError() }
                catch { report.failures.append(.init(workflowID: workflow.id, commandID: command.id, error: error)) }
            }
        }
        return report
    }

    /// The caller owns and cancels this structured task; there is no detached background owner.
    public func observeContinuously(every interval: Duration = .seconds(1),
                                    now: @escaping @Sendable () -> Date = { Date() },
                                    onUpdate: @escaping @Sendable (WorkflowObservationReport) async -> Void) async throws {
        guard interval > .zero, interval <= .seconds(60) else { throw WorkflowError.invalidValue }
        guard !observingContinuously else { throw WorkflowError.conflict }
        observingContinuously = true; defer { observingContinuously = false }
        while true {
            try Task.checkCancellation()
            await onUpdate(try await pollRuntime(now: now()))
            try await Task.sleep(for: interval)
        }
    }

    public init(store: WorkflowStore, driver: any WorkflowExecutionDriver) throws {
        self.store = store; self.driver = driver
        // Reopening never implies permission to submit new work. Existing intents retain all evidence/slots.
        let archived = Set(try store.archives().map(\.workflowID))
        for record in try store.workflows() where record.execution?.control == .running && !archived.contains(record.id) {
            try store.updateWorkflow(record.id, expectedRevision: record.revision) {
                $0.execution?.control = .paused
                if $0.state == .running { try $0.transition(to: .paused, expectedRevision: record.revision) }
            }
        }
    }
    public func activateSynthetic(_ id: UUID, planID: UUID, expectedRevision: UInt64, now: Date) throws {
        try store.activateSynthetic(id, planID: planID, expectedRevision: expectedRevision, now: now)
    }

    /// Persist an unknown submission before awaiting the driver. Reentrant callers see its occupied slot.
    public func dispatchReady(now: Date) async throws -> [WorkflowDispatch] {
        try await expire(now: now)
        var dispatched: [WorkflowDispatch] = []
        while let dispatch = try store.reserveNext(now: now) {
            try store.markSubmissionStarted(dispatch.attempt.commandID, expectedRevision: 0)
            let evidence = try await driver.start(dispatch)
            try observeIfCurrent(dispatch, expectedCommandRevision: 1, evidence: evidence)
            dispatched.append(dispatch)
        }
        return dispatched
    }

    public func observe(_ dispatch: WorkflowDispatch, expectedCommandRevision: UInt64, evidence: WorkflowRecoveryEvidence) throws {
        let (record, command) = try binding(dispatch)
        if command.evidence == evidence { try settleStop(record.id); return }
        guard command.revision == expectedCommandRevision else { throw WorkflowError.conflict }
        // A delayed start callback cannot undo proof that this exact command can no longer run.
        if !command.holdsProviderSlot && evidence.holdsProviderSlot { return }
        guard !(command.evidence?.dispatch == .reached && evidence.decision == .acceptedNotDispatched)
        else { throw WorkflowError.conflict }
        try store.recordRecovery(command.id, payloadHash: command.payloadHash, expectedRevision: command.revision, evidence: evidence)
        if evidence.decision == .acceptedRunning,
           record.attempts.first(where: { $0.id == dispatch.attempt.id })?.outcome == .unknown {
            try store.updateWorkflow(record.id, expectedRevision: record.revision) { record in
                guard let index = record.attempts.firstIndex(where: { $0.id == dispatch.attempt.id }) else { throw WorkflowError.invalidReference }
                record.attempts[index].outcome = .running
            }
        }
        try settleStop(record.id)
    }
    private func observeIfCurrent(_ dispatch: WorkflowDispatch, expectedCommandRevision: UInt64, evidence: WorkflowRecoveryEvidence) throws {
        // Another observation may win while the driver is awaited. Preserve it and require a fresh query.
        let (_, command) = try binding(dispatch)
        guard command.revision == expectedCommandRevision else { return }
        try observe(dispatch, expectedCommandRevision: expectedCommandRevision, evidence: evidence)
    }

    public func finish(_ dispatch: WorkflowDispatch, expectedRevision: UInt64, evidence: WorkflowRecoveryEvidence,
                       outcome: WorkflowAttemptOutcome, result: WorkflowStepResult) throws {
        let (record, command) = try binding(dispatch)
        guard let execution = record.execution, let step = record.plans.first(where: { $0.id == execution.planID })?.steps.first(where: { $0.id == dispatch.attempt.stepID }),
              [.succeeded, .failed, .cancelled].contains(outcome), evidence.decision == .terminationObserved,
              result.attemptID == dispatch.attempt.id,
              result.artifact?.source != .runtime, result.artifact?.source != .manual,
              result.validations.allSatisfy({ $0.source == .synthetic }),
              outcome != .succeeded || result.satisfies(step, reservation: dispatch.reservation)
        else { throw WorkflowError.invalidValue }
        let recordedOutcome: WorkflowAttemptOutcome = execution.timedOutAttemptIDs.contains(dispatch.attempt.id) ? .failed : outcome
        if let prior = execution.results.first(where: { $0.attemptID == result.attemptID }) {
            guard prior == result, record.attempts.first(where: { $0.id == result.attemptID })?.outcome == recordedOutcome else { throw WorkflowError.conflict }
            return
        }
        // A stop closes result admission. The original command can still be observed independently.
        guard [.running, .paused].contains(execution.control) else { throw WorkflowError.invalidTransition }
        guard record.revision == expectedRevision else { throw WorkflowError.conflict }
        // A crash between observation and aggregate update leaves a released but unfinished attempt; it cannot replay.
        try store.recordRecovery(command.id, payloadHash: command.payloadHash, expectedRevision: command.revision, evidence: evidence)
        try store.updateWorkflow(record.id, expectedRevision: expectedRevision) { record in
            guard let index = record.attempts.firstIndex(where: { $0.id == result.attemptID }) else { throw WorkflowError.invalidReference }
            record.attempts[index].outcome = recordedOutcome; record.execution?.results.append(result)
        }
        try settleStop(record.id)
    }

    /// Recheck freshness on this actor after the bridge's awaits, before the aggregate CAS.
    func finishArtifact(_ dispatch: WorkflowDispatch, expectedRevision: UInt64, evidence: WorkflowRecoveryEvidence,
                        outcome: WorkflowAttemptOutcome, result: WorkflowStepResult) throws {
        _ = try WorkflowArtifactBridge.current(dispatch, store: store)
        try finish(dispatch, expectedRevision: expectedRevision, evidence: evidence, outcome: outcome, result: result)
    }

    func finishReview(_ dispatch: WorkflowDispatch, expectedRevision: UInt64, evidence: WorkflowRecoveryEvidence,
                      outcome: WorkflowAttemptOutcome, result: WorkflowStepResult,
                      validating: @Sendable () throws -> Void) throws {
        try store.withReviewDecisionAdmission(dispatch) {
            try validating()
            try finish(dispatch, expectedRevision: expectedRevision, evidence: evidence, outcome: outcome, result: result)
        }
    }

    public func pause(_ id: UUID, expectedRevision: UInt64) throws {
        try store.updateWorkflow(id, expectedRevision: expectedRevision) {
            guard $0.execution?.control == .running else { throw WorkflowError.invalidTransition }
            $0.execution?.control = .paused
            try $0.transition(to: .paused, expectedRevision: expectedRevision)
        }
    }
    public func resume(_ id: UUID, expectedRevision: UInt64, now: Date) throws {
        try store.updateWorkflow(id, expectedRevision: expectedRevision) {
            guard let execution = $0.execution, execution.control == .paused, now >= execution.startedAt, now < execution.deadline
            else { throw WorkflowError.invalidTransition }
            $0.execution?.control = .running
            try $0.transition(to: .running, expectedRevision: expectedRevision)
        }
    }
    public func stop(_ id: UUID, expectedRevision: UInt64) async throws {
        try store.updateWorkflow(id, expectedRevision: expectedRevision) {
            guard let execution = $0.execution, [.running, .paused].contains(execution.control) else { throw WorkflowError.invalidTransition }
            $0.execution?.control = .stopping
            if $0.state == .running { try $0.transition(to: .paused, expectedRevision: expectedRevision) }
        }
        try await interruptHeld(id)
        try settleStop(id)
    }

    /// Explicit retry/revision authorization. Count comes from durable attempts, never a resettable counter.
    public func retryStep(_ id: UUID, stepID: UUID, expectedRevision: UInt64) async throws {
        let record = try store.loadWorkflow(id)
        guard record.revision == expectedRevision, let execution = record.execution,
              [.running, .paused].contains(execution.control),
              let plan = record.plans.first(where: { $0.id == execution.planID }) else { throw WorkflowError.conflict }
        let graph = try WorkflowGraph(plan: plan), commands = try store.commands(workflowID: id)
        guard let latest = graph.latestAttempt(for: stepID, in: record),
              commands.first(where: { $0.id == latest.commandID })?.holdsProviderSlot == false,
              record.attempts.filter({ $0.stepID == stepID && $0.planID == plan.id }).count < 1 + record.policy.maxRetries
        else { throw WorkflowError.invalidTransition }
        let descendants = graph.descendants(of: stepID)
        let stale = Set(record.attempts.filter { descendants.contains($0.stepID) && $0.planID == plan.id }.map(\.id))
        try store.updateWorkflow(id, expectedRevision: expectedRevision) {
            $0.execution?.retryAuthorizedAttemptIDs.insert(latest.id)
            $0.execution?.invalidatedAttemptIDs.formUnion(stale)
        }
        try await interruptHeld(id, only: stale)
    }

    private func binding(_ dispatch: WorkflowDispatch) throws -> (WorkflowRecord, WorkflowCommandIntent) {
        let record = try store.loadWorkflow(dispatch.workflowID)
        guard record.projectID == dispatch.projectID, try store.project(record.projectID).isSynthetic,
              record.attempts.contains(where: { $0.id == dispatch.attempt.id && $0.commandID == dispatch.attempt.commandID }),
              let command = try store.commands(workflowID: record.id).first(where: { $0.id == dispatch.attempt.commandID }),
              try JSONDecoder().decode(WorkflowDispatch.self, from: command.payload) == dispatch
        else { throw WorkflowError.invalidReference }
        return (record, command)
    }
    private func heldDispatches(_ id: UUID) throws -> [WorkflowDispatch] {
        let record = try store.loadWorkflow(id), commands = try store.commands(workflowID: id)
        return try record.attempts.compactMap { attempt in
            guard let command = commands.first(where: { $0.id == attempt.commandID }) else { throw WorkflowError.invalidReference }
            guard command.holdsProviderSlot else { return nil }
            let dispatch = try JSONDecoder().decode(WorkflowDispatch.self, from: command.payload)
            _ = try binding(dispatch); return dispatch
        }
    }
    private func interruptHeld(_ id: UUID, only: Set<UUID>? = nil) async throws {
        for dispatch in try heldDispatches(id) where only?.contains(dispatch.attempt.id) != false {
            // No PID guessing here: the driver may only act on its exact durable command/run binding.
            let (_, command) = try binding(dispatch)
            let evidence = try await driver.interrupt(dispatch)
            try observeIfCurrent(dispatch, expectedCommandRevision: command.revision, evidence: evidence)
        }
    }
    private func settleStop(_ id: UUID) throws {
        let record = try store.loadWorkflow(id)
        guard let control = record.execution?.control, [.stopping, .deadlineExceeded].contains(control),
              try heldDispatches(id).isEmpty, ![.failed, .cancelled].contains(record.state) else { return }
        let finalized = Set(record.execution?.results.map(\.attemptID) ?? [])
        try store.updateWorkflow(id, expectedRevision: record.revision) {
            // All provider slots are resolved. Exit alone proves no step outcome.
            for index in $0.attempts.indices where $0.attempts[index].outcome == .running &&
                !finalized.contains($0.attempts[index].id) {
                $0.attempts[index].outcome = .unknown
            }
            $0.execution?.control = .stopped
            try $0.transition(to: control == .deadlineExceeded ? .failed : .cancelled, expectedRevision: record.revision)
        }
    }
    private func expire(now: Date) async throws {
        guard now.timeIntervalSince1970.isFinite else { throw WorkflowError.invalidValue }
        for record in try store.workflows() { try await expire(record.id, now: now) }
    }
    private func expire(_ id: UUID, now: Date) async throws {
        let record = try store.loadWorkflow(id)
        guard let execution = record.execution else { return }
        if [.stopping, .deadlineExceeded].contains(execution.control) {
            try await interruptHeld(record.id); try settleStop(record.id)
        } else if ![.running, .paused].contains(execution.control) { return }
        else if now >= execution.deadline {
            try store.updateWorkflow(record.id, expectedRevision: record.revision) { $0.execution?.control = .deadlineExceeded }
            try await interruptHeld(record.id); try settleStop(record.id)
        } else {
            let expired = execution.reservations.filter { now >= $0.deadline }
            let held = try heldDispatches(record.id)
            let ids = Set(expired.map(\.attemptID)).intersection(Set(held.map { $0.attempt.id }))
            if !ids.isEmpty {
                if !ids.isSubset(of: execution.timedOutAttemptIDs) {
                    try store.updateWorkflow(record.id, expectedRevision: record.revision) { $0.execution?.timedOutAttemptIDs.formUnion(ids) }
                }
                try await interruptHeld(record.id, only: ids)
            }
        }
    }
}
