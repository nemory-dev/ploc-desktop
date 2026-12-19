import Foundation
import PlocCore
import Testing
@testable import PlocRuntime

struct WorkflowStudyPersistenceTests {
    @Test(arguments: [WorkflowStoreFaultPoint.afterRecordWrite, .beforeCommit, .afterCommit], [false, true])
    func assessmentAndEvaluationReopenAtomicallyWithoutRepeatingValidation(point: WorkflowStoreFaultPoint, evaluate: Bool) async throws {
        let f = try await CandidateValidationFixture.make("exit 0\n"); defer { f.git.remove() }
        let runner = try f.runner(), setup = try await studyCandidateSetup(f, runner: runner)
        let trial = setup.manifest.assignments[0], requestID = UUID(), original = try setup.store.loadWorkflow(trial.workflowID)
        var resultIDs: [UUID] = []
        if evaluate {
            _ = try await WorkflowStudyMeasurement(store: setup.store).assess(studyID: setup.manifest.id, trialID: trial.id,
                requestID: UUID(), expectedRevision: 1, target: f.target, criteria: [true], acceptsResult: true, artifacts: f.artifacts)
            let result = try await f.grant { try await runner.runCandidate(id: UUID(), target: f.target, validationID: "integration", artifacts: f.artifacts) }
            resultIDs = [result.id]
        }
        let revision = evaluate ? 2 : 1
        setup.store.close()
        let faulty = try WorkflowStore.open(storageDirectory: setup.directory, fault: { if $0 == point { throw WorkflowStoreError.storageBlocked } })
        func save(_ store: WorkflowStore) async throws -> WorkflowMeasurementStudy {
            let service = WorkflowStudyMeasurement(store: store)
            if evaluate {
                return try await service.evaluate(studyID: setup.manifest.id, trialID: trial.id, requestID: requestID,
                    expectedRevision: revision, resultIDs: resultIDs, runner: runner, artifacts: f.artifacts)
            }
            return try await service.assess(studyID: setup.manifest.id, trialID: trial.id, requestID: requestID,
                expectedRevision: revision, target: f.target, criteria: [true], acceptsResult: true, artifacts: f.artifacts)
        }
        await #expect(throws: WorkflowStoreError.storageBlocked) { try await save(faulty) }
        #expect(faulty.storageBlocked); faulty.close()
        let reopened = try WorkflowStore.open(storageDirectory: setup.directory); defer { reopened.close() }
        #expect(try reopened.measurementStudies().first?.revision == revision + (point == .afterCommit ? 1 : 0))
        let saved = try await save(reopened)
        #expect(saved.revision == revision + 1)
        #expect(try await save(reopened) == saved)
        #expect(try saved.dataset().observations.first?.outcome == (evaluate ? .accepted : .unknown))
        #expect(try reopened.loadWorkflow(trial.workflowID) == original)
        #expect(try reopened.events(workflowID: trial.workflowID).filter { $0.kind == .studyRecorded }.count == saved.revision + 1)
    }

    @Test(arguments: [WorkflowStoreFaultPoint.afterRecordWrite, .beforeCommit, .afterCommit])
    func settlementReopensAtomicallyAndLateUsageInvalidatesIt(point: WorkflowStoreFaultPoint) async throws {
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
        let trialID = setup.manifest.assignments[0].id, requestID = UUID()
        let termination = WorkflowDigest.hash(Data("synthetic termination oracle".utf8))
        let cancelled = Task {
            try await WorkflowStudyMeasurement(store: f.store).settle(studyID: setup.manifest.id, trialID: trialID,
                requestID: UUID(), expectedRevision: 1, externalCalls: .registeredOnly,
                measurement: .init(store: f.store, reader: reader), terminationEvidence: {
                    withUnsafeCurrentTask { $0?.cancel() }; return termination
                })
        }
        await #expect(throws: CancellationError.self) { try await cancelled.value }
        #expect(try f.store.measurementStudies().first?.revision == 1)
        let original = try f.store.loadWorkflow(workflow.id), directory = f.store.directory.deletingLastPathComponent().deletingLastPathComponent()
        f.store.close()
        let faulty = try WorkflowStore.open(storageDirectory: directory, fault: { if $0 == point { throw WorkflowStoreError.storageBlocked } })
        func save(_ store: WorkflowStore) async throws -> WorkflowMeasurementStudy {
            try await WorkflowStudyMeasurement(store: store).settle(studyID: setup.manifest.id, trialID: trialID,
                requestID: requestID, expectedRevision: 1, externalCalls: .registeredOnly,
                measurement: .init(store: store, reader: reader), terminationEvidence: { termination })
        }
        await #expect(throws: WorkflowStoreError.storageBlocked) { try await save(faulty) }
        #expect(faulty.storageBlocked); faulty.close()
        let reopened = try WorkflowStore.open(storageDirectory: directory); defer { reopened.close() }
        #expect(try reopened.measurementStudies().first?.revision == (point == .afterCommit ? 2 : 1))
        let saved = try await save(reopened)
        #expect(saved.revision == 2)
        #expect(try await save(reopened) == saved)
        let service = WorkflowStudyMeasurement(store: reopened), measurement = WorkflowUsageMeasurement(store: reopened, reader: reader)
        let data = try await service.dataset(studyID: saved.id, measurement: measurement, terminationEvidence: { _ in termination })
        #expect(data.observations.first { $0.trialID == trialID }?.isSettled == true)
        try await reader.record(dispatch, input: 150)
        let changed = try await service.dataset(studyID: saved.id, measurement: measurement, terminationEvidence: { _ in termination })
        #expect(changed.observations.first { $0.trialID == trialID }?.isSettled == false)
        #expect(changed.observations.first { $0.trialID == trialID }?.usage.first?.inputTokens == 150)
        #expect(try reopened.loadWorkflow(workflow.id) == original)
        #expect(try reopened.measurementStudies().first == saved)
    }

    @Test func cancelledAssessmentDoesNotSaveOrExecuteValidation() async throws {
        let f = try await CandidateValidationFixture.make("exit 0\n"); defer { f.git.remove() }
        let runner = try f.runner(), setup = try await studyCandidateSetup(f, runner: runner); defer { setup.store.close() }
        let service = WorkflowStudyMeasurement(store: setup.store), trial = setup.manifest.assignments[0]
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await service.assess(studyID: setup.manifest.id, trialID: trial.id, requestID: UUID(),
                expectedRevision: 1, target: f.target, criteria: [true], acceptsResult: true, artifacts: f.artifacts)
        }
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(try setup.store.measurementStudies().first?.revision == 1)
        #expect(try setup.store.commands(workflowID: trial.workflowID).isEmpty)
        _ = try await service.assess(studyID: setup.manifest.id, trialID: trial.id, requestID: UUID(),
            expectedRevision: 1, target: f.target, criteria: [true], acceptsResult: true, artifacts: f.artifacts)
        let cancelledEvaluation = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await service.evaluate(studyID: setup.manifest.id, trialID: trial.id, requestID: UUID(),
                expectedRevision: 2, resultIDs: [], runner: runner, artifacts: f.artifacts)
        }
        await #expect(throws: CancellationError.self) { try await cancelledEvaluation.value }
        #expect(try setup.store.measurementStudies().first?.revision == 2)
    }
}
