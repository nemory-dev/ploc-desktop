import CSQLite
import Foundation
import PlocCore
import Testing
@testable import PlocRuntime

struct WorkflowStudyTests {
    @Test func studyWorkspaceReopensEmptyMeasurementsAndExportsOnlyNumericProjection() async throws {
        let f = try HumanMeasurementFixture(); defer { f.remove() }
        try f.open().close()
        let workspace = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.root)), manifest = studyManifest(f)
        _ = try await workspace.registerMeasurementStudy(manifest)
        await workspace.close()
        let reopened = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.root))
        let dataset = try await reopened.measurementDataset(studyID: manifest.id)
        #expect(dataset.assignments.count == 2 && dataset.observations.allSatisfy { $0.outcome == .unknown && !$0.isSettled })
        let package = try WorkflowMeasurementExport.make(dataset)
        _ = try WorkflowMeasurementExport.verify(package)
        let text = package.files.values.map { String(decoding: $0, as: UTF8.self) }.joined()
        #expect(!text.contains(manifest.protocolText) && !text.contains(manifest.assignments[0].baseOID))
        #expect(!text.contains(f.first.id.uuidString) && !text.contains(f.root.path))
        #expect(try await reopened.snapshot(observing: false).commands.isEmpty)
        await reopened.close()
    }

    @Test(arguments: [WorkflowStoreFaultPoint.afterRecordWrite, .beforeCommit, .afterCommit])
    func studyBlockStartReopensAtomicallyAndDoesNotRepeat(point: WorkflowStoreFaultPoint) throws {
        let f = try HumanMeasurementFixture(); defer { f.remove() }
        let original = try f.open(), manifest = studyManifest(f), requestID = UUID()
        _ = try original.registerMeasurementStudy(manifest); original.close()
        let store = try WorkflowStore.open(storageDirectory: f.root, fault: { if $0 == point { throw WorkflowStoreError.storageBlocked } })
        #expect(throws: WorkflowStoreError.storageBlocked) {
            try store.startMeasurementBlock(studyID: manifest.id, blockID: manifest.blocks[0].id, requestID: requestID, expectedRevision: 0)
        }
        store.close()
        let reopened = try WorkflowStore.open(storageDirectory: f.root); defer { reopened.close() }
        #expect(try reopened.measurementStudies().first?.revision == (point == .afterCommit ? 1 : 0))
        let saved = try reopened.startMeasurementBlock(studyID: manifest.id, blockID: manifest.blocks[0].id, requestID: requestID, expectedRevision: 0)
        #expect(saved.revision == 1)
        #expect(try reopened.loadWorkflow(f.first.id) == f.first)
    }

    @Test func studyConcurrentStartsHaveOneRevisionWinner() async throws {
        let f = try HumanMeasurementFixture(); defer { f.remove() }
        let store = try f.open(); defer { store.close() }
        let manifest = studyManifest(f); _ = try store.registerMeasurementStudy(manifest)
        let successes = await withTaskGroup(of: Bool.self) { group in
            for block in manifest.blocks { group.addTask {
                do { _ = try store.startMeasurementBlock(studyID: manifest.id, blockID: block.id, requestID: UUID(), expectedRevision: 0); return true }
                catch { return false }
            } }
            var count = 0; for await success in group { if success { count += 1 } }; return count
        }
        let revision = try store.measurementStudies().first?.revision
        #expect(successes == 1 && revision == 1)
    }
    @Test func studyDatasetRejectsEarlierTrialChangingDuringLaterUsageRead() async throws {
        let f = try WorkflowSchedulingFixture(); defer { f.remove() }
        let setup = try studyExecutionSetup(f), coordinator = try WorkflowCoordinator(store: f.store, driver: WorkflowSyntheticDriver())
        for workflow in setup.workflows.prefix(2) {
            try f.store.transitionWorkflow(workflow.id, to: .planning, expectedRevision: 0)
            try f.store.transitionWorkflow(workflow.id, to: .awaitingPlanApproval, expectedRevision: 1)
            try await coordinator.activateSynthetic(workflow.id, planID: workflow.plans[0].id, expectedRevision: 2, now: Date())
        }
        _ = try await coordinator.dispatchReady(now: Date())
        let changedID = setup.workflows[0].id, laterID = setup.workflows[1].id
        let reader = StudyUsageReader(onRead: { dispatch in
            if dispatch.workflowID == laterID {
                try f.store.transitionWorkflow(changedID, to: .paused, expectedRevision: f.store.loadWorkflow(changedID).revision)
            }
        })
        await #expect(throws: WorkflowError.conflict) {
            try await WorkflowStudyMeasurement(store: f.store).dataset(studyID: setup.manifest.id,
                measurement: .init(store: f.store, reader: reader), terminationEvidence: { _ in WorkflowDigest.hash(Data()) })
        }
    }

    @Test func studySettlesFailedCallCostAndInvalidatesSettlementWhenHumanLedgerChanges() async throws {
        let f = try WorkflowSchedulingFixture(); defer { f.remove() }
        let setup = try studyExecutionSetup(f), workflow = setup.workflows[0]
        let coordinator = try WorkflowCoordinator(store: f.store, driver: WorkflowSyntheticDriver())
        try f.store.transitionWorkflow(workflow.id, to: .planning, expectedRevision: 0)
        try f.store.transitionWorkflow(workflow.id, to: .awaitingPlanApproval, expectedRevision: 1)
        try await coordinator.activateSynthetic(workflow.id, planID: workflow.plans[0].id, expectedRevision: 2, now: Date())
        let dispatch = try #require(try await coordinator.dispatchReady(now: Date()).first)
        try await f.finish(coordinator, dispatch, outcome: .failed)
        try await coordinator.stop(workflow.id, expectedRevision: f.store.loadWorkflow(workflow.id).revision)
        let reader = StudyUsageReader(); try await reader.record(dispatch, input: 123)
        let service = WorkflowStudyMeasurement(store: f.store), measurement = WorkflowUsageMeasurement(store: f.store, reader: reader)
        let trialID = setup.manifest.assignments[0].id, termination = WorkflowDigest.hash(Data("synthetic termination oracle".utf8))
        await #expect(throws: WorkflowError.invalidTransition) {
            try await service.settle(studyID: setup.manifest.id, trialID: trialID, requestID: UUID(), expectedRevision: 1,
                externalCalls: .untrackedOrUnknown, measurement: measurement, terminationEvidence: { termination })
        }
        let saved = try await service.settle(studyID: setup.manifest.id, trialID: trialID, requestID: UUID(), expectedRevision: 1,
            externalCalls: .registeredOnly, measurement: measurement, terminationEvidence: { termination })
        let data = try await service.dataset(studyID: saved.id, measurement: measurement, terminationEvidence: { _ in termination })
        let observed = try #require(data.observations.first { $0.trialID == trialID })
        #expect(observed.isSettled && observed.usage.first?.ledgerComplete == true)
        #expect(observed.usage.first?.inputTokens == 123 && observed.usage.first?.configurationDigest == nil)
        #expect(observed.outcome == .cancelled && observed.humanCoverage == .unknown)
        _ = try f.store.recordHumanMeasurement(.init(workflowID: workflow.id, expectedRevision: 0, action: .survey(.init(satisfaction: 3))))
        let changed = try await service.dataset(studyID: saved.id, measurement: measurement, terminationEvidence: { _ in termination })
        #expect(changed.observations.first { $0.trialID == trialID }?.isSettled == false)
        #expect(changed.observations.first { $0.trialID == trialID }?.usage.first?.inputTokens == 123)
        #expect(try service.load(saved.id) == saved)
    }

    @Test(arguments: ["payload", "missing-event", "missing-record"])
    func studyCorruptionCannotBecomeEmptyData(kind: String) throws {
        let f = try HumanMeasurementFixture(); defer { f.remove() }
        let store = try f.open(); _ = try store.registerMeasurementStudy(studyManifest(f)); store.close()
        var database: OpaquePointer?
        try #require(sqlite3_open(f.root.appendingPathComponent("Workflows/v1/workflow.sqlite").path, &database) == SQLITE_OK)
        let sql: String
        switch kind {
        case "payload": sql = "UPDATE metadata SET payload=x'00' WHERE key LIKE 'measurementStudy:%'"
        case "missing-event": sql = "DELETE FROM events WHERE source_event_id LIKE 'measurementStudy:%'"
        default: sql = "DELETE FROM metadata WHERE key LIKE 'measurementStudy:%'"
        }
        let result = sqlite3_exec(database, sql, nil, nil, nil); sqlite3_close(database)
        try #require(result == SQLITE_OK)
        #expect(throws: WorkflowStoreError.corrupt) { try WorkflowStore.open(storageDirectory: f.root) }
    }
    @Test func studyCannotSettleMissingOriginalCallLedgerAsZero() async throws {
        let f = try WorkflowSchedulingFixture(); defer { f.remove() }
        let project = f.project(); try f.store.saveProject(project)
        let first = WorkflowRecord(projectID: project.id, goal: "정산"), second = WorkflowRecord(projectID: project.id, goal: "대조")
        try f.store.createWorkflow(first); try f.store.createWorkflow(second)
        let pair = UUID(), block = UUID(), baseline = UUID(), check = WorkflowDigest.hash(Data("synthetic".utf8))
        let manifest = WorkflowStudyManifest(protocolVersion: 1, protocolText: "합성 실패 비용 포함", assignmentSeed: 9,
            appVersion: "synthetic", blocks: [.init(id: block, pairID: pair, condition: .workflow, durationSeconds: 7200),
                .init(id: baseline, pairID: pair, condition: .manual, durationSeconds: 7200)],
            assignments: [first, second].enumerated().map { index, work in
                .init(blockID: index == 0 ? block : baseline, workflowID: work.id, projectID: project.id,
                    baseOID: String(repeating: "a", count: 40), requirements: ["합성"], rubricVersion: 1,
                    checks: [.init(validationID: "test", commandDigest: check, fixedFiles: [:])])
            })
        _ = try f.store.registerMeasurementStudy(manifest)
        _ = try f.store.startMeasurementBlock(studyID: manifest.id, blockID: block, requestID: UUID(), expectedRevision: 0)
        try f.store.transitionWorkflow(first.id, to: .cancelled, expectedRevision: 0)
        let service = WorkflowStudyMeasurement(store: f.store), reader = StudyUsageReader()
        let measurement = WorkflowUsageMeasurement(store: f.store, reader: reader)
        let trialID = manifest.assignments[0].id
        // No call is not automatically a provider-confirmed zero or a settled empty ledger.
        await #expect(throws: WorkflowError.invalidTransition) {
            try await service.settle(studyID: manifest.id, trialID: trialID, requestID: UUID(), expectedRevision: 1,
                externalCalls: .registeredOnly, measurement: measurement, terminationEvidence: { check })
        }
        let projected = try await service.dataset(studyID: manifest.id, measurement: measurement, terminationEvidence: { _ in check })
        #expect(projected.observations.first?.outcome == .cancelled)
        #expect(projected.observations.first?.isSettled == false)
        #expect(projected.observations.first?.usage.allSatisfy({ !$0.ledgerComplete && !$0.isComplete }) == true)
        #expect(try WorkflowComparison.calculate(projected).conditions.last?.assigned == 1)
    }
    @Test func studyEvaluationRequiresFrozenRubricOriginalValidationAndHumanAcceptance() async throws {
        let f = try await CandidateValidationFixture.make("test \"$(cat a.txt)\" = left\n"); defer { f.git.remove() }
        let runner = try f.runner(), setup = try await studyCandidateSetup(f, runner: runner)
        defer { setup.store.close() }
        let service = WorkflowStudyMeasurement(store: setup.store)
        let trial = setup.manifest.assignments[0], original = try setup.store.loadWorkflow(trial.workflowID)
        let assessed = try await service.assess(studyID: setup.manifest.id, trialID: trial.id, requestID: UUID(),
            expectedRevision: 1, target: f.target, criteria: [true], acceptsResult: true, artifacts: f.artifacts)
        #expect(try assessed.dataset().observations.first?.outcome == .unknown)
        let result = try await f.grant { try await runner.runCandidate(id: UUID(), target: f.target,
            validationID: "integration", artifacts: f.artifacts) }
        let requestID = UUID()
        let evaluated = try await service.evaluate(studyID: setup.manifest.id, trialID: trial.id,
            requestID: requestID, expectedRevision: 2, resultIDs: [result.id], runner: runner, artifacts: f.artifacts)
        #expect(try evaluated.dataset().observations.first?.outcome == .accepted)
        #expect(try evaluated.dataset().observations.first?.isSettled == false)
        // Pure time-boundary check: recording an old result later is allowed; finishing late is not.
        let started = try #require(evaluated.startedAt(blockID: trial.blockID))
        let budget = max(result.finishedAt.timeIntervalSince(started), 0) + 1
        let timedManifest = WorkflowStudyManifest(id: setup.manifest.id, protocolVersion: setup.manifest.protocolVersion,
            protocolText: setup.manifest.protocolText, assignmentSeed: setup.manifest.assignmentSeed, appVersion: setup.manifest.appVersion,
            blocks: setup.manifest.blocks.map { .init(id: $0.id, pairID: $0.pairID, condition: $0.condition, durationSeconds: budget) },
            assignments: setup.manifest.assignments)
        var delayedEntries = evaluated.entries
        let removed = delayedEntries.popLast()
        let last = try #require(removed)
        delayedEntries.append(.init(requestID: last.requestID, expectedRevision: last.expectedRevision,
            recordedAt: started.addingTimeInterval(budget + 60), action: last.action))
        let delayed = WorkflowMeasurementStudy(manifest: timedManifest, registeredAt: evaluated.registeredAt,
            initialWorkflows: evaluated.initialWorkflows, entries: delayedEntries)
        #expect(try delayed.dataset().observations.first?.outcome == .accepted)
        let expiredManifest = WorkflowStudyManifest(id: setup.manifest.id, protocolVersion: 1, protocolText: setup.manifest.protocolText,
            assignmentSeed: setup.manifest.assignmentSeed, appVersion: setup.manifest.appVersion,
            blocks: setup.manifest.blocks.map { .init(id: $0.id, pairID: $0.pairID, condition: $0.condition, durationSeconds: 0.000001) },
            assignments: setup.manifest.assignments)
        let expired = WorkflowMeasurementStudy(manifest: expiredManifest, registeredAt: evaluated.registeredAt,
            initialWorkflows: evaluated.initialWorkflows, entries: evaluated.entries)
        #expect(try expired.dataset().observations.first?.outcome == .deadlineExceeded)
        #expect(throws: WorkflowError.conflict) { try setup.store.registerMeasurementStudy(timedManifest) }
        #expect(try setup.store.loadWorkflow(trial.workflowID) == original)
        #expect(try await service.evaluate(studyID: setup.manifest.id, trialID: trial.id,
            requestID: requestID, expectedRevision: 2, resultIDs: [result.id], runner: runner, artifacts: f.artifacts) == evaluated)
        setup.store.close()
        let reopened = try WorkflowStore.open(storageDirectory: setup.directory); defer { reopened.close() }
        #expect(try reopened.measurementStudies().first == evaluated)
        // A modified original validation cannot silently remain an accepted observation.
        let file = f.storage.appendingPathComponent("validation-\(result.id).json"), bytes = try Data(contentsOf: file)
        try Data("{}".utf8).write(to: file)
        #expect(throws: (any Error).self) { try evaluated.dataset() }
        try bytes.write(to: file)
    }

    @Test(arguments: ["human-rejected", "test-failed", "missing-test", "fixed-file-changed"])
    func studyCannotAcceptIncompleteOrFailedEvidence(reason: String) async throws {
        let f = try await CandidateValidationFixture.make(reason == "test-failed" ? "exit 7\n" : "exit 0\n")
        defer { f.git.remove() }
        let runner = try f.runner(), setup = try await studyCandidateSetup(f, runner: runner,
            fixedFiles: reason == "fixed-file-changed" ? ["a.txt": WorkflowDigest.hash(Data("original test".utf8))] : [:])
        defer { setup.store.close() }
        let service = WorkflowStudyMeasurement(store: setup.store), trial = setup.manifest.assignments[0]
        if reason == "fixed-file-changed" {
            await #expect(throws: WorkflowError.conflict) {
                try await service.assess(studyID: setup.manifest.id, trialID: trial.id, requestID: UUID(), expectedRevision: 1,
                    target: f.target, criteria: [true], acceptsResult: true, artifacts: f.artifacts)
            }
            return
        }
        _ = try await service.assess(studyID: setup.manifest.id, trialID: trial.id, requestID: UUID(), expectedRevision: 1,
            target: f.target, criteria: [true], acceptsResult: reason != "human-rejected", artifacts: f.artifacts)
        if reason == "missing-test" {
            await #expect(throws: WorkflowError.invalidReference) {
                try await service.evaluate(studyID: setup.manifest.id, trialID: trial.id, requestID: UUID(), expectedRevision: 2,
                    resultIDs: [], runner: runner, artifacts: f.artifacts)
            }
        } else {
            let result = try await f.grant { try await runner.runCandidate(id: UUID(), target: f.target,
                validationID: "integration", artifacts: f.artifacts) }
            let saved = try await service.evaluate(studyID: setup.manifest.id, trialID: trial.id, requestID: UUID(),
                expectedRevision: 2, resultIDs: [result.id], runner: runner, artifacts: f.artifacts)
            #expect(try saved.dataset().observations.first?.outcome == .failed)
        }
    }

    @Test func studyRegistrationFreezesAssignmentsBeforeAnyWorkAndRetainsMissingTrials() throws {
        let f = try HumanMeasurementFixture(); defer { f.remove() }
        let store = try f.open(); defer { store.close() }
        let manifest = studyManifest(f)
        let saved = try store.registerMeasurementStudy(manifest)
        #expect(try store.registerMeasurementStudy(manifest) == saved)
        #expect(try store.measurementStudies() == [saved])
        #expect(try store.loadWorkflow(f.first.id) == f.first)
        let dataset = try saved.dataset()
        let metrics = try WorkflowComparison.calculate(dataset)
        #expect(metrics.conditions.reduce(0) { $0 + $1.assigned } == 2)
        #expect(metrics.conditions.reduce(0) { $0 + $1.unknown } == 2)
        #expect(dataset.blocks.allSatisfy { $0.allocationFixedBeforeStart })
        #expect(dataset.observations.isEmpty)
        try store.transitionWorkflow(f.second.id, to: .planning, expectedRevision: 0)
        #expect(throws: WorkflowError.invalidTransition) {
            try store.startMeasurementBlock(studyID: manifest.id, blockID: manifest.blocks[1].id,
                requestID: UUID(), expectedRevision: 0)
        }
    }

    @Test func studyCannotRegisterAfterPlanningOrReuseAssignedWorkflow() throws {
        let f = try HumanMeasurementFixture(); defer { f.remove() }
        let store = try f.open(); defer { store.close() }
        _ = try store.registerMeasurementStudy(studyManifest(f))
        #expect(throws: WorkflowError.conflict) { try store.registerMeasurementStudy(studyManifest(f)) }
        let other = try HumanMeasurementFixture(); defer { other.remove() }
        let later = try other.open(); defer { later.close() }
        try later.transitionWorkflow(other.first.id, to: .planning, expectedRevision: 0)
        #expect(throws: WorkflowError.invalidTransition) { try later.registerMeasurementStudy(studyManifest(other)) }
    }

    @Test func studyBlockStartIsDurableIdempotentAndDoesNotStartScheduler() throws {
        let f = try HumanMeasurementFixture(); defer { f.remove() }
        let store = try f.open(), manifest = studyManifest(f), request = UUID()
        _ = try store.registerMeasurementStudy(manifest)
        let saved = try store.startMeasurementBlock(studyID: manifest.id, blockID: manifest.blocks[0].id,
            requestID: request, expectedRevision: 0)
        #expect(try store.startMeasurementBlock(studyID: manifest.id, blockID: manifest.blocks[0].id,
            requestID: request, expectedRevision: 0) == saved)
        #expect(try store.loadWorkflow(f.first.id) == f.first)
        #expect(try store.commands(workflowID: f.first.id).isEmpty)
        #expect(throws: WorkflowError.conflict) {
            try store.startMeasurementBlock(studyID: manifest.id, blockID: manifest.blocks[1].id,
                requestID: UUID(), expectedRevision: 0)
        }
        store.close()
        let reopened = try WorkflowStore.open(storageDirectory: f.root); defer { reopened.close() }
        #expect(try reopened.measurementStudies() == [saved])
    }

    @Test(arguments: [WorkflowStoreFaultPoint.afterRecordWrite, .beforeCommit, .afterCommit])
    func studyRegistrationReopensAtomically(point: WorkflowStoreFaultPoint) throws {
        let f = try HumanMeasurementFixture(); defer { f.remove() }
        try f.open().close()
        let store = try WorkflowStore.open(storageDirectory: f.root, fault: { if $0 == point { throw WorkflowStoreError.storageBlocked } })
        let manifest = studyManifest(f)
        #expect(throws: WorkflowStoreError.storageBlocked) { try store.registerMeasurementStudy(manifest) }
        store.close()
        let reopened = try WorkflowStore.open(storageDirectory: f.root); defer { reopened.close() }
        #expect(try reopened.measurementStudies().count == (point == .afterCommit ? 1 : 0))
        _ = try reopened.registerMeasurementStudy(manifest)
        #expect(try reopened.measurementStudies().count == 1)
    }
}

actor StudyUsageReader: WorkflowUsageReader {
    var records: [UUID: WorkflowUsageReport] = [:]
    let onRead: @Sendable (WorkflowDispatch) throws -> Void
    init(onRead: @escaping @Sendable (WorkflowDispatch) throws -> Void = { _ in }) { self.onRead = onRead }
    func usage(_ dispatch: WorkflowDispatch) async throws -> WorkflowUsageReport? { try onRead(dispatch); return records[dispatch.attempt.id] }
    func record(_ dispatch: WorkflowDispatch, input: Int64) throws {
        let collector = WorkflowUsageCollector(attribution: .init(dispatch: dispatch, storageID: UUID(), serviceEpoch: UUID(),
            runtime: .init(workspaceID: UUID(), runID: UUID(), generation: UUID()), bindingDigest: WorkflowDigest.hash(Data())), scope: .codexSessionCumulative)
        collector.openSession("synthetic-session", fresh: true, model: "synthetic-model"); collector.confirmTurn("turn")
        let values: [String: Int64] = ["inputTokens": input, "cachedInputTokens": 0, "outputTokens": 0, "reasoningOutputTokens": 0, "totalTokens": input]
        collector.codexUsage(["threadId": "synthetic-session", "turnId": "turn", "tokenUsage": ["total": values, "last": values]])
        collector.codexCompleted(status: "completed"); records[dispatch.attempt.id] = try collector.snapshot().report()
    }
}

func studyExecutionSetup(_ f: WorkflowSchedulingFixture) throws -> (manifest: WorkflowStudyManifest, workflows: [WorkflowRecord]) {
    let pair = UUID(), block = UUID(), baseline = UUID(), digest = WorkflowDigest.hash(Data("synthetic protocol".utf8))
    let workflows = try (0..<4).map { index -> WorkflowRecord in
        let project = f.project(); try f.store.saveProject(project)
        var workflow = WorkflowRecord(projectID: project.id, goal: "합성 \(index)")
        workflow.plans = [try .init(workflowID: workflow.id, version: 1, steps: [f.step()])]
        try f.store.createWorkflow(workflow); return workflow
    }
    let manifest = WorkflowStudyManifest(protocolVersion: 1, protocolText: "합성 대응 묶음", assignmentSeed: 7, appVersion: "synthetic-v1",
        blocks: [.init(id: block, pairID: pair, condition: .workflow, durationSeconds: 7200),
            .init(id: baseline, pairID: pair, condition: .manual, durationSeconds: 7200)],
        assignments: workflows.enumerated().map { index, workflow in
            .init(blockID: index < 2 ? block : baseline, workflowID: workflow.id, projectID: workflow.projectID,
                baseOID: String(repeating: "a", count: 40), requirements: ["고정 요구"], rubricVersion: 1,
                checks: [.init(validationID: "unit", commandDigest: digest, fixedFiles: [:])])
        })
    _ = try f.store.registerMeasurementStudy(manifest)
    _ = try f.store.startMeasurementBlock(studyID: manifest.id, blockID: block, requestID: UUID(), expectedRevision: 0)
    return (manifest, workflows)
}

func studyCandidateSetup(_ f: CandidateValidationFixture, runner: WorkflowValidationRunner,
                         fixedFiles: [String: String] = [:]) async throws
    -> (store: WorkflowStore, manifest: WorkflowStudyManifest, directory: URL) {
    let directory = f.git.root.appendingPathComponent("study"), store = try WorkflowStore.open(storageDirectory: directory)
    try store.saveProject(f.git.project)
    let first = WorkflowRecord(id: f.git.plan.workflowID, projectID: f.git.project.id, goal: "합성 후보 평가")
    let other = WorkflowRecord(projectID: f.git.project.id, goal: "누락 분모")
    try store.createWorkflow(first); try store.createWorkflow(other)
    let block = UUID(), pair = UUID(), baseline = UUID()
    let check = try await runner.measurementCheck(validationID: "integration", fixedFiles: fixedFiles)
    let manifest = WorkflowStudyManifest(protocolVersion: 1, protocolText: "고정 합성 평가; 자기 평가; 성과 추론 없음",
        assignmentSeed: 1, appVersion: "synthetic-v1", blocks: [
            .init(id: block, pairID: pair, condition: .workflow, durationSeconds: 7200),
            .init(id: baseline, pairID: pair, condition: .manual, durationSeconds: 7200)
        ], assignments: [first, other].enumerated().map { index, workflow in
            .init(blockID: index == 0 ? block : baseline, workflowID: workflow.id, projectID: workflow.projectID,
                baseOID: f.git.base, requirements: ["고정 요구"], rubricVersion: 1, checks: [check])
        })
    _ = try store.registerMeasurementStudy(manifest)
    _ = try store.startMeasurementBlock(studyID: manifest.id, blockID: block, requestID: UUID(), expectedRevision: 0)
    return (store, manifest, directory)
}

func studyManifest(_ f: HumanMeasurementFixture) -> WorkflowStudyManifest {
    let pair = UUID(), a = UUID(), b = UUID(), digest = WorkflowDigest.hash(Data("fixed synthetic protocol".utf8))
    return .init(id: UUID(), protocolVersion: 1, protocolText: "합성 대응 비교; 동일 절차, 모델, 한도; 외부 호출 없음",
        assignmentSeed: 42, appVersion: "synthetic-v1", blocks: [
            .init(id: a, pairID: pair, condition: .manual, durationSeconds: 7200),
            .init(id: b, pairID: pair, condition: .workflow, durationSeconds: 7200)
        ], assignments: [f.first, f.second].enumerated().map { index, workflow in
            .init(id: UUID(), blockID: index == 0 ? a : b, workflowID: workflow.id, projectID: workflow.projectID,
                baseOID: String(repeating: "a", count: 40), requirements: ["요구 충족"], rubricVersion: 1,
                checks: [.init(validationID: "fixed", commandDigest: digest, fixedFiles: [:])])
        })
}
