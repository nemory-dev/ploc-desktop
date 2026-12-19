import Foundation
import PlocCore
import Testing
@testable import PlocRuntime

struct WorkflowStudyConfigurationAuditTests {
    @Test(arguments: [false, true])
    func auditKeepsMissingAndUnreadableCallsInPopulation(unreadable: Bool) async throws {
        let f = try WorkflowSchedulingFixture(); defer { f.remove() }
        let setup = try studyExecutionSetup(f), workflow = setup.workflows[0]
        let coordinator = try WorkflowCoordinator(store: f.store, driver: WorkflowSyntheticDriver())
        try f.store.transitionWorkflow(workflow.id, to: .planning, expectedRevision: 0)
        try f.store.transitionWorkflow(workflow.id, to: .awaitingPlanApproval, expectedRevision: 1)
        try await coordinator.activateSynthetic(workflow.id, planID: workflow.plans[0].id, expectedRevision: 2, now: Date())
        let dispatch = try #require(try await coordinator.dispatchReady(now: Date()).first)
        let reader = StudyUsageReader(onRead: { _ in if unreadable { throw WorkflowError.invalidReference } })
        let service = WorkflowStudyMeasurement(store: f.store), source = try f.store.measurementStudySource(workflow.id)
        let audits = try await service.configurationAudits(studyID: setup.manifest.id, measurement: .init(store: f.store, reader: reader))
        let audit = try #require(audits.first { $0.workflowID == workflow.id })
        #expect(audit.calls.count == 1 && audit.calls[0].callID == dispatch.attempt.id)
        #expect(audit.findings.contains { $0.issue == (unreadable ? .usageUnreadable : .usageMissing) })
        #expect(audit.findings.contains { $0.issue == .declarationMissing })
        #expect(audit.findings.contains { $0.issue == .callEvidenceMissing })
        #expect(!audit.hasMismatch)
        #expect(try f.store.measurementStudySource(workflow.id) == source)
        let data = try await service.dataset(studyID: setup.manifest.id, measurement: .init(store: f.store, reader: reader),
            terminationEvidence: { _ in Issue.record("An unsettled trial must not request termination proof"); return "" })
        #expect(data.observations.flatMap(\.usage).allSatisfy { $0.configurationDigest == nil })
    }

    @Test(arguments: ["cancel", "workflow-change", "study-change"])
    func auditDiscardsCancelledOrStaleCrossTrialSnapshot(mode: String) async throws {
        let f = try WorkflowSchedulingFixture(); defer { f.remove() }
        let setup = try studyExecutionSetup(f)
        let coordinator = try WorkflowCoordinator(store: f.store, driver: WorkflowSyntheticDriver())
        for workflow in setup.workflows.prefix(2) {
            try f.store.transitionWorkflow(workflow.id, to: .planning, expectedRevision: 0)
            try f.store.transitionWorkflow(workflow.id, to: .awaitingPlanApproval, expectedRevision: 1)
            try await coordinator.activateSynthetic(workflow.id, planID: workflow.plans[0].id, expectedRevision: 2, now: Date())
        }
        _ = try await coordinator.dispatchReady(now: Date())
        let first = setup.workflows[0].id, second = setup.workflows[1].id
        let reader = StudyUsageReader(onRead: { dispatch in
            guard dispatch.workflowID == second else { return }
            if mode == "cancel" { withUnsafeCurrentTask { $0?.cancel() } }
            else if mode == "workflow-change" {
                let current = try f.store.loadWorkflow(first)
                try f.store.transitionWorkflow(first, to: .paused, expectedRevision: current.revision)
            } else {
                _ = try f.store.startMeasurementBlock(studyID: setup.manifest.id, blockID: setup.manifest.blocks[1].id,
                    requestID: UUID(), expectedRevision: 1)
            }
        })
        let task = Task {
            try await WorkflowStudyMeasurement(store: f.store).configurationAudits(studyID: setup.manifest.id,
                measurement: .init(store: f.store, reader: reader))
        }
        if mode == "cancel" { await #expect(throws: CancellationError.self) { try await task.value } }
        else { await #expect(throws: WorkflowError.conflict) { try await task.value } }
    }
}
