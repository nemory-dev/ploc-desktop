import Foundation
import PlocCore
import PlocRuntimeProtocol
import Testing
@testable import PlocRuntime

struct WorkflowUsageMeasurementTests {
    @Test func workflowUsageProjectionRetainsKnownCoverageWithinPartialTrial() async throws {
        let f = try WorkflowSchedulingFixture(); defer { f.remove() }
        let coordinator = try WorkflowCoordinator(store: f.store, driver: WorkflowSyntheticDriver())
        let workflow = try await f.activate(coordinator, steps: [f.step(), f.step()])
        let dispatches = try await coordinator.dispatchReady(now: f.now), reader = UsageMeasurementReader()
        await reader.set(try usage(dispatches[0], input: 150), for: dispatches[0])
        let summary = try await WorkflowUsageMeasurement(store: f.store, reader: reader).summary(workflowID: workflow.id)
        let trialID = UUID(), blockID = UUID()
        let observed = try WorkflowMeasurementProjection.observation(summary: summary, trialID: trialID)
        let dataset = WorkflowMeasurementDataset(studyID: UUID(), source: .synthetic,
            blocks: [.init(id: blockID, pairID: UUID(), condition: .workflow, allocationFixedBeforeStart: true)],
            assignments: [.init(id: trialID, blockID: blockID)], observations: [observed])
        let result = try #require(try WorkflowComparison.calculate(dataset).conditions.last?.providers.first)
        #expect(result.expectedCalls == 2 && result.completeCalls == 1)
        #expect(result.callCoverage == 0.5 && result.observedInputTokens == 150 && result.inputTokensPerAccepted == nil)
        #expect(result.incompleteTrialLedgers == 1)
    }

    @Test func workflowUsageProjectsOnlyObservedNumbersWithoutInferringEvaluation() async throws {
        let f = try WorkflowSchedulingFixture(); defer { f.remove() }
        let coordinator = try WorkflowCoordinator(store: f.store, driver: WorkflowSyntheticDriver())
        let workflow = try await f.activate(coordinator, steps: [f.step(), f.step(), f.step(role: .review)])
        let dispatches = try await coordinator.dispatchReady(now: f.now), reader = UsageMeasurementReader()
        for (index, dispatch) in dispatches.enumerated() {
            await reader.set(try usage(dispatch, input: 100), for: dispatch)
            try await f.finish(coordinator, dispatch, outcome: index == 0 ? .failed : .cancelled)
        }
        try await coordinator.stop(workflow.id, expectedRevision: f.store.loadWorkflow(workflow.id).revision)
        let summary = try await WorkflowUsageMeasurement(store: f.store, reader: reader).summary(workflowID: workflow.id)
        let original = try f.store.loadWorkflow(workflow.id), trialID = UUID()
        let observed = try WorkflowMeasurementProjection.observation(summary: summary, trialID: trialID)
        #expect(observed.trialID == trialID && observed.outcome == .unknown)
        #expect(observed.humanMinutes == nil && observed.humanCoverage == .unknown && !observed.isSettled)
        #expect(observed.usage.first?.inputTokens == 200 && observed.usage.first?.completeCalls == 2)
        #expect(observed.usage.last?.inputTokens == 100 && observed.usage.last?.completeCalls == 1)
        #expect(observed.usage.allSatisfy { !$0.ledgerComplete && $0.configurationDigest == nil && !$0.isComplete })
        #expect(try f.store.loadWorkflow(workflow.id) == original)

        let epoch = UUID(), now = Date(), interval = UUID()
        let start = WorkflowClockSample(utc: now, epoch: epoch, monotonicSeconds: 0)
        let stop = WorkflowClockSample(utc: now.addingTimeInterval(120), epoch: epoch, monotonicSeconds: 120)
        let ledger = try WorkflowHumanLedger()
            .appending(.init(workflowID: workflow.id, expectedRevision: 0, action: .start(intervalID: interval, kind: .work)), at: start)
            .appending(.init(workflowID: workflow.id, expectedRevision: 1, action: .stop(intervalID: interval)), at: stop)
            .appending(.init(workflowID: workflow.id, expectedRevision: 2, action: .survey(.init(satisfaction: 4))), at: stop)
        let withTime = try WorkflowMeasurementProjection.observation(summary: summary, trialID: trialID, humanLedger: ledger)
        #expect(withTime.humanMinutes == 2 && withTime.humanCoverage == .partial && withTime.survey.satisfaction == 4)
        let duplicated = WorkflowUsageSummary(workflowID: summary.workflowID, projectID: summary.projectID,
            workflowRevision: summary.workflowRevision, sampledAt: summary.sampledAt, source: summary.source,
            isFinal: summary.isFinal, attempts: summary.attempts + [summary.attempts[0]], providers: summary.providers)
        #expect(throws: WorkflowAdapterError.invalidBinding) {
            try WorkflowMeasurementProjection.observation(summary: duplicated, trialID: trialID)
        }
    }

    @Test func workflowUsageIncludesPlanningCorrectionsReviewsAndMissingCalls() async throws {
        let f = try WorkflowSchedulingFixture(); defer { f.remove() }
        let provider = PlanningOracle(revise: true), service = WorkflowPlanningService(store: f.store, provider: provider)
        let w = try await service.create(project: f.project(), goal: "전체 호출 계측", scope: planningScope())
        try await service.generate(w.id, expectedRevision: 0)
        let record = try f.store.loadWorkflow(w.id), calls = try #require(record.planning?.calls)
        let reader = PlanningUsageReader()
        for (index, call) in calls.enumerated() where index != 2 {
            let dispatch = try planningUsageDispatch(call)
            await reader.set(try usage(dispatch, input: 100), for: call)
        }
        let summary = try await WorkflowUsageMeasurement(store: f.store, reader: UsageMeasurementReader(), planningReader: reader).summary(workflowID: w.id)
        #expect(summary.planningCalls.count == 6 && summary.attempts.isEmpty && !summary.isFinal)
        let codex = try #require(summary.providers.first { $0.provider == .codex })
        let claude = try #require(summary.providers.first { $0.provider == .claude })
        #expect(codex.attemptCount == 3 && codex.observedInputTokens == 200 && codex.inputTokens == nil && codex.coverage == .partial)
        #expect(claude.attemptCount == 3 && claude.inputTokens == 300)
        // Absence of a reader cannot erase calls or invent complete coverage.
        let missing = try await WorkflowUsageMeasurement(store: f.store, reader: UsageMeasurementReader()).summary(workflowID: w.id)
        #expect(missing.planningCalls.count == 6 && missing.providers.allSatisfy { $0.coverage == .unknown })
        await reader.set(try usage(planningUsageDispatch(calls[1]), input: 999), for: calls[0])
        let foreign = try await WorkflowUsageMeasurement(store: f.store, reader: UsageMeasurementReader(), planningReader: reader).summary(workflowID: w.id)
        #expect(foreign.planningCalls.first?.error != nil)
        #expect(foreign.providers.first?.observedInputTokens == 100)
    }
    @Test func workflowUsageMeasurementIncludesFailedCancelledAndReviewerEffort() async throws {
        let f = try WorkflowSchedulingFixture(); defer { f.remove() }
        let c = try WorkflowCoordinator(store: f.store, driver: WorkflowSyntheticDriver())
        let w = try await f.activate(c, steps: [f.step(), f.step(), f.step(role: .review)])
        let dispatches = try await c.dispatchReady(now: f.now)
        #expect(dispatches.count == 3)
        let reader = UsageMeasurementReader()
        for (index, dispatch) in dispatches.enumerated() {
            await reader.set(try usage(dispatch, input: 100), for: dispatch)
            try await f.finish(c, dispatch, outcome: index == 0 ? .failed : .cancelled)
        }
        try await c.stop(w.id, expectedRevision: f.store.loadWorkflow(w.id).revision)
        let measurement = WorkflowUsageMeasurement(store: f.store, reader: reader)
        let summary = try await measurement.summary(workflowID: w.id)
        #expect(summary.attempts.count == 3 && summary.isFinal && summary.source == .synthetic)
        #expect(summary.attempts.filter { $0.attempt.outcome == .failed }.count == 1)
        let codex = try #require(summary.providers.first { $0.provider == .codex })
        let claude = try #require(summary.providers.first { $0.provider == .claude })
        #expect(codex.inputTokens == 200 && codex.completeAttemptCount == 2)
        #expect(claude.inputTokens == 100 && claude.completeAttemptCount == 1)
        let trial = try summary.trial(id: UUID(), studyID: UUID(), provider: .codex, outcome: .cancelled)
        #expect(trial.inputTokens == 200 && trial.coverage == .complete && trial.source == .synthetic)
        let result = try WorkflowMeasurement.aggregate([trial])
        #expect(result.observedInputTokens == 200 && result.accepted == 0 && result.inputTokensPerAccepted == nil)
        #expect(await reader.calls == dispatches.map(\.attempt.commandID))
    }

    @Test func workflowUsageMeasurementMissingAndReadFailureRemainVisible() async throws {
        let f = try WorkflowSchedulingFixture(); defer { f.remove() }
        let c = try WorkflowCoordinator(store: f.store, driver: WorkflowSyntheticDriver())
        let w = try await f.activate(c, steps: [f.step(), f.step()])
        let ds = try await c.dispatchReady(now: f.now), reader = UsageMeasurementReader()
        await reader.fail(ds[1])
        let measurement = WorkflowUsageMeasurement(store: f.store, reader: reader)
        let missing = try await measurement.summary(workflowID: w.id)
        #expect(missing.attempts.count == 2 && missing.attempts.filter { $0.error != nil }.count == 1)
        #expect(missing.providers.first?.observedInputTokens == nil && missing.providers.first?.coverage == .unknown)
        await reader.set(try usage(ds[0], input: 75, complete: false), for: ds[0])
        let partial = try await measurement.summary(workflowID: w.id)
        #expect(partial.providers.first?.observedInputTokens == 75 && partial.providers.first?.inputTokens == nil)
        #expect(partial.providers.first?.coverage == .partial && !partial.isFinal)
        let trial = try partial.trial(id: UUID(), studyID: UUID(), provider: .codex, outcome: .unknown)
        #expect(trial.inputTokens == 75 && trial.coverage == .partial)
        #expect(try WorkflowMeasurement.aggregate([trial]).inputTokensPerAccepted == nil)
    }

    @Test func workflowUsageMeasurementRetainsPreviousRetryAndStaleEffort() async throws {
        let f = try WorkflowSchedulingFixture(); defer { f.remove() }
        let c = try WorkflowCoordinator(store: f.store, driver: WorkflowSyntheticDriver())
        let parent = f.step(), descendant = f.step(dependencies: [parent.id])
        let w = try await f.activate(c, steps: [parent, descendant])
        let first = try #require(try await c.dispatchReady(now: f.now).first)
        try await f.finish(c, first)
        let child = try #require(try await c.dispatchReady(now: f.now).first)
        try await f.finish(c, child)
        try await c.retryStep(w.id, stepID: parent.id, expectedRevision: f.store.loadWorkflow(w.id).revision)
        let retry = try #require(try await c.dispatchReady(now: f.now).first)
        try await f.finish(c, retry, outcome: .failed)
        let reader = UsageMeasurementReader()
        for dispatch in [first, child, retry] { await reader.set(try usage(dispatch, input: 100), for: dispatch) }
        let summary = try await WorkflowUsageMeasurement(store: f.store, reader: reader).summary(workflowID: w.id)
        #expect(Set(summary.attempts.map(\.attempt.id)) == Set([first, child, retry].map(\.attempt.id)))
        #expect(summary.providers.first?.observedInputTokens == 300)
        #expect(summary.attempts.contains { $0.attempt.id == child.attempt.id })
        #expect(try f.store.loadWorkflow(w.id).execution?.invalidatedAttemptIDs.contains(child.attempt.id) == true)
    }

    @Test func workflowUsageMeasurementRejectsForeignAndForgedReports() async throws {
        let f = try WorkflowSchedulingFixture(); defer { f.remove() }
        let c = try WorkflowCoordinator(store: f.store, driver: WorkflowSyntheticDriver())
        let a = try await f.activate(c, steps: [f.step()]), b = try await f.activate(c, steps: [f.step()])
        let ds = try await c.dispatchReady(now: f.now)
        let da = try #require(ds.first { $0.workflowID == a.id }), db = try #require(ds.first { $0.workflowID == b.id })
        let reader = UsageMeasurementReader(), correct = try usage(da, input: 100)
        await reader.set(try usage(db, input: 900), for: da)
        let measurement = WorkflowUsageMeasurement(store: f.store, reader: reader)
        let foreign = try await measurement.summary(workflowID: a.id)
        #expect(foreign.attempts.first?.error as? WorkflowAdapterError == .invalidBinding)
        #expect(foreign.providers.first?.observedInputTokens == nil)
        let forged = WorkflowUsageReport(record: correct.record, inputTokens: 900, observedInputTokens: 900,
            outputTokens: correct.outputTokens, cachedInputTokens: correct.cachedInputTokens,
            cacheWriteInputTokens: correct.cacheWriteInputTokens, reasoningOutputTokens: correct.reasoningOutputTokens,
            coverage: .complete, reasons: [])
        await reader.set(forged, for: da)
        let result = try await measurement.summary(workflowID: a.id)
        #expect(result.attempts.first?.error != nil && result.providers.first?.observedInputTokens == nil)
        #expect(await reader.calls.allSatisfy { $0 == da.attempt.commandID })
    }

    @Test func workflowUsageMeasurementRejectsChangedSnapshotAndPropagatesCancellation() async throws {
        let f = try WorkflowSchedulingFixture(); defer { f.remove() }
        let c = try WorkflowCoordinator(store: f.store, driver: WorkflowSyntheticDriver())
        let w = try await f.activate(c, steps: [f.step()])
        _ = try await c.dispatchReady(now: f.now)
        let changing = UsageMeasurementReader(onRead: {
            let current = try f.store.loadWorkflow(w.id)
            try f.store.updateWorkflow(w.id, expectedRevision: current.revision) { _ in }
        })
        await #expect(throws: WorkflowError.conflict) {
            try await WorkflowUsageMeasurement(store: f.store, reader: changing).summary(workflowID: w.id)
        }
        let cancelling = UsageMeasurementReader(onRead: { throw CancellationError() })
        await #expect(throws: CancellationError.self) {
            try await WorkflowUsageMeasurement(store: f.store, reader: cancelling).summary(workflowID: w.id)
        }
    }

    @Test func workflowUsageMeasurementChecksOverflowAndNeverFinalizesActiveWork() async throws {
        let f = try WorkflowSchedulingFixture(); defer { f.remove() }
        let c = try WorkflowCoordinator(store: f.store, driver: WorkflowSyntheticDriver())
        let w = try await f.activate(c, steps: [f.step(), f.step()])
        let ds = try await c.dispatchReady(now: f.now), reader = UsageMeasurementReader()
        for dispatch in ds { await reader.set(try usage(dispatch, input: 100), for: dispatch) }
        let measurement = WorkflowUsageMeasurement(store: f.store, reader: reader)
        let active = try await measurement.summary(workflowID: w.id)
        #expect(!active.isFinal && active.providers.first?.coverage == .complete)
        let trial = try active.trial(id: UUID(), studyID: UUID(), provider: .codex, outcome: .accepted)
        #expect(trial.coverage == .partial && trial.inputTokens == 200)
        #expect(try WorkflowMeasurement.aggregate([trial]).inputTokensPerAccepted == nil)
        #expect(throws: WorkflowError.invalidValue) {
            try active.trial(id: UUID(), studyID: UUID(), provider: .codex, outcome: .unknown, humanMinutes: -.infinity)
        }
        for dispatch in ds { await reader.set(try usage(dispatch, input: Int64.max - 100), for: dispatch) }
        await #expect(throws: WorkflowError.invalidValue) { try await measurement.summary(workflowID: w.id) }
    }

    @Test func workflowUsageMeasurementEmptyWorkflowDoesNotInventZero() async throws {
        let f = try WorkflowSchedulingFixture(); defer { f.remove() }
        let project = f.project(); try f.store.saveProject(project)
        let w = WorkflowRecord(projectID: project.id, goal: "Empty synthetic measurement")
        try f.store.createWorkflow(w)
        let reader = UsageMeasurementReader()
        let summary = try await WorkflowUsageMeasurement(store: f.store, reader: reader).summary(workflowID: w.id)
        #expect(summary.attempts.isEmpty && summary.providers.count == 2 && !summary.isFinal)
        #expect(summary.providers.allSatisfy { $0.attemptCount == 0 && $0.observedInputTokens == nil && $0.coverage == .unknown })
        #expect(await reader.calls.isEmpty)
    }

    @Test func workflowUsageMeasurementRejectsCommandOnlyObservationRace() async throws {
        let f = try WorkflowSchedulingFixture(); defer { f.remove() }
        let c = try WorkflowCoordinator(store: f.store, driver: WorkflowSyntheticDriver())
        let w = try await f.activate(c, steps: [f.step()])
        _ = try await c.dispatchReady(now: f.now)
        let before = try f.store.loadWorkflow(w.id)
        let reader = UsageMeasurementReader(onRead: {
            let command = try #require(f.store.commands(workflowID: w.id).first)
            try f.store.recordRecovery(command.id, payloadHash: command.payloadHash,
                expectedRevision: command.revision, evidence: f.terminated())
        })
        await #expect(throws: WorkflowError.conflict) {
            try await WorkflowUsageMeasurement(store: f.store, reader: reader).summary(workflowID: w.id)
        }
        #expect(try f.store.loadWorkflow(w.id) == before)
    }

    @Test func workflowUsageMeasurementPreservesObservedZero() async throws {
        let f = try WorkflowSchedulingFixture(); defer { f.remove() }
        let c = try WorkflowCoordinator(store: f.store, driver: WorkflowSyntheticDriver())
        let w = try await f.activate(c, steps: [f.step()])
        let dispatch = try #require(try await c.dispatchReady(now: f.now).first)
        try await f.finish(c, dispatch, outcome: .cancelled)
        try await c.stop(w.id, expectedRevision: f.store.loadWorkflow(w.id).revision)
        let reader = UsageMeasurementReader(); await reader.set(try usage(dispatch, input: 0), for: dispatch)
        let summary = try await WorkflowUsageMeasurement(store: f.store, reader: reader).summary(workflowID: w.id)
        #expect(summary.isFinal && summary.providers.first?.inputTokens == 0)
        let trial = try summary.trial(id: UUID(), studyID: UUID(), provider: .codex, outcome: .cancelled)
        #expect(trial.coverage == .complete && trial.inputTokens == 0)
        #expect(summary.providers.last?.inputTokens == nil && summary.providers.last?.coverage == .unknown)
    }

    @Test func workflowUsageMeasurementDoesNotOpenActualGate() async throws {
        let f = try WorkflowSchedulingFixture(); defer { f.remove() }
        let project = WorkflowProject(repositoryIdentity: "unregistered", targetRef: "refs/heads/main")
        try f.store.saveProject(project)
        let w = WorkflowRecord(projectID: project.id, goal: "No actual execution")
        try f.store.createWorkflow(w)
        let reader = UsageMeasurementReader()
        await #expect(throws: WorkflowAdapterError.unsupportedCapability) {
            try await WorkflowUsageMeasurement(store: f.store, reader: reader).summary(workflowID: w.id)
        }
        #expect(await reader.calls.isEmpty)
    }

    @Test func workflowUsageMeasurementReadsOriginalRuntimeAfterReopen() async throws {
        let f = try WorkflowUsageFixture(); defer { f.remove() }
        let script = try f.python(WorkflowUsageTests.codex)
        try await f.runtime.grant([script]) {
            let binding = try f.binding(script), dispatch = try await f.reserve()
            _ = try await binding.start(dispatch); try await f.wait(binding, dispatch)
            await binding.shutdown()
            let restored = try WorkflowRuntimeBinding(store: f.scheduling.store, launch: { _ in
                Issue.record("Measurement must never submit a provider")
                throw WorkflowAdapterError.invalidBinding
            })
            let before = try f.scheduling.store.loadWorkflow(dispatch.workflowID)
            let commands = try f.scheduling.store.commands(workflowID: dispatch.workflowID)
            let measurement = WorkflowUsageMeasurement(store: f.scheduling.store, reader: restored)
            let summary = try await measurement.summary(workflowID: dispatch.workflowID)
            #expect(summary.providers.first?.observedInputTokens == 150)
            #expect(summary.attempts.first?.report?.record.attribution.dispatch == dispatch)
            #expect(summary.attempts.first?.report?.record.effectiveModel == nil)
            #expect(try f.scheduling.store.loadWorkflow(dispatch.workflowID) == before)
            #expect(try f.scheduling.store.commands(workflowID: dispatch.workflowID) == commands)
            try Data("corrupt".utf8).write(to: f.usageURL(dispatch))
            let corrupt = try await measurement.summary(workflowID: dispatch.workflowID)
            #expect(corrupt.attempts.first?.error != nil && corrupt.providers.first?.observedInputTokens == nil)
            await restored.shutdown()
        }
    }

    private func usage(_ dispatch: WorkflowDispatch, input: Int64, complete: Bool = true) throws -> WorkflowUsageReport {
        let attribution = WorkflowUsageAttribution(dispatch: dispatch, storageID: UUID(), serviceEpoch: UUID(),
            runtime: .init(workspaceID: UUID(), runID: UUID(), generation: UUID()), bindingDigest: String(repeating: "a", count: 64))
        let collector = WorkflowUsageCollector(attribution: attribution,
            scope: dispatch.attempt.provider == .codex ? .codexSessionCumulative : .claudeFinal)
        if dispatch.attempt.provider == .codex {
            collector.openSession("same-thread", fresh: true, model: "synthetic-model"); collector.confirmTurn("same-turn")
            let values: [String: Int64] = ["inputTokens": input, "cachedInputTokens": 0, "outputTokens": 0, "reasoningOutputTokens": 0, "totalTokens": input]
            collector.codexUsage(["threadId": "same-thread", "turnId": "same-turn", "tokenUsage": ["total": values, "last": values]])
            if complete { collector.codexCompleted(status: "completed") }
        } else {
            let data = try JSONSerialization.data(withJSONObject: ["type": "result", "subtype": "error_max_turns", "is_error": true,
                "session_id": "same-thread", "usage": ["input_tokens": input, "cache_creation_input_tokens": 0, "cache_read_input_tokens": 0, "output_tokens": 0]])
            collector.claudeResult(data, sessionID: "same-thread", truncated: false)
        }
        return try collector.snapshot().report()
    }
}

private func planningUsageDispatch(_ call: WorkflowPlanningInvocation) throws -> WorkflowDispatch {
    let attempt = WorkflowAttempt(id: call.id, stepID: call.id, planID: call.plan?.id ?? call.id,
        commandID: call.id, provider: call.role == .review ? .claude : .codex, role: call.role)
    return try .init(workflowID: call.workflowID, projectID: call.projectID, planDigest: call.context().manifest.planDigest,
        attempt: attempt, reservation: .init(attemptID: call.id, inputArtifactIDs: [], scheduledAt: Date(), deadline: Date().addingTimeInterval(600), ordinal: 1))
}

private actor PlanningUsageReader: WorkflowPlanningUsageReader {
    var values: [UUID: WorkflowUsageReport] = [:]
    func set(_ report: WorkflowUsageReport, for call: WorkflowPlanningInvocation) { values[call.id] = report }
    func planningUsage(_ invocation: WorkflowPlanningInvocation) async throws -> WorkflowUsageReport? { values[invocation.id] }
}

private actor UsageMeasurementReader: WorkflowUsageReader {
    private var reports: [UUID: WorkflowUsageReport] = [:]
    private var failures: Set<UUID> = []
    private let onRead: @Sendable () throws -> Void
    private(set) var calls: [UUID] = []
    init(onRead: @escaping @Sendable () throws -> Void = {}) { self.onRead = onRead }
    func set(_ report: WorkflowUsageReport, for dispatch: WorkflowDispatch) { reports[dispatch.attempt.commandID] = report }
    func fail(_ dispatch: WorkflowDispatch) { failures.insert(dispatch.attempt.commandID) }
    func usage(_ dispatch: WorkflowDispatch) async throws -> WorkflowUsageReport? {
        calls.append(dispatch.attempt.commandID); try onRead()
        if failures.contains(dispatch.attempt.commandID) { throw RuntimeFailure.storageBlocked }
        return reports[dispatch.attempt.commandID]
    }
}
