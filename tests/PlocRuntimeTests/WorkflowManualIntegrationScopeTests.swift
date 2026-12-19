import Foundation
import PlocCore
import Testing
@testable import PlocRuntime

@Suite(.serialized) struct WorkflowManualIntegrationScopeTests {
    @Test func manualExpiredResourcesReopenWithoutAutomaticPlanning() async throws {
        let f = try await ManualResourceFixture.make(); defer { f.base.git.remove() }
        let resources = try await f.workspace.prepareManualExecutionResources(f.request.workflowID,
            expectedRevision: f.revision, documentContracts: f.contracts)
        await f.workspace.close()
        let store = try WorkflowStore.open(storageDirectory: f.base.storage)
        let deadline = try #require(try store.loadWorkflow(f.request.workflowID).execution?.deadline)
        let coordinator = try WorkflowCoordinator(store: store, driver: ManualIntegrationNoChildDriver())
        _ = try await coordinator.pollRuntime(now: deadline.addingTimeInterval(1))
        let expired = try store.loadWorkflow(f.request.workflowID)
        store.close()
        #expect(expired.planning == nil && expired.state == .failed && expired.execution?.control == .stopped)
        let reopened = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.base.storage, syntheticConfiguration: f.base.config))
        do {
            #expect(try await reopened.manualExecutionResources(f.request.workflowID) == resources)
            #expect(try await reopened.snapshot(observing: false).workflows.first { $0.id == f.request.workflowID } == expired)
            #expect(try await reopened.snapshot(observing: false).commands.isEmpty)
            await reopened.close()
        } catch { await reopened.close(); throw error }
        try await f.base.git.git(["-c", "user.name=Fixture", "-c", "user.email=fixture@example.invalid", "commit", "--allow-empty", "-qm", "changed synthetic base"])
        let changed = try await f.base.git.git(["rev-parse", "HEAD"])
        await #expect(throws: (any Error).self) {
            try await WorkflowWorkspace.openIfPresent(storageDirectory: f.base.storage, syntheticConfiguration: f.base.config)
        }
        #expect(try await f.base.git.git(["rev-parse", "HEAD"]) == changed)
    }
    @Test(arguments: ["live", "reopened", "expired"])
    func manualDirectoryScopeSurvivesCandidatePreviewAndReopen(mode: String) async throws {
        let producer = WorkflowStep(role: .implementation, allowedPaths: ["src"], validationIDs: ["test"])
        let reviewer = WorkflowStep(role: .review, dependencies: [producer.id], allowedPaths: ["src"], validationIDs: ["test"])
        let f = try await ManualResourceFixture.make(steps: [producer, reviewer]); defer { f.base.git.remove() }
        try await f.base.grant {
            var workspace = f.workspace
            do {
                _ = try await workspace.prepareManualExecutionResources(f.request.workflowID, expectedRevision: f.revision, documentContracts: [])
                let study = try #require(try await workspace.measurementStudies().first)
                let code = try await workspace.reserveManualMeasurement(studyID: study.id, trialID: f.trial.id, stepID: producer.id,
                    inputArtifactIDs: [], callID: UUID(), expectedRevision: revision(workspace, f.request.workflowID))
                let input = try #require(try await workspace.prepareManualExecutionInput(code,
                    expectedRevision: revision(workspace, f.request.workflowID), prompt: "등록한 src 범위의 산출물").input)
                try await CommandExecutionPolicy.$allowedTestExecutables.withValue(CommandExecutionPolicy.allowedTestExecutables.union([input.registration.executable.path])) {
                    try await workspace.submitManualMeasurement(input)
                }
                try await wait(workspace, code)
                let result = try await workspace.finalizeManualExecutionInput(code, expectedRevision: revision(workspace, f.request.workflowID))
                let review = try await workspace.reserveManualMeasurement(studyID: study.id, trialID: f.trial.id, stepID: reviewer.id,
                    inputArtifactIDs: [try #require(result.artifact).id], callID: UUID(), expectedRevision: revision(workspace, f.request.workflowID))
                let prepared = try #require(try await workspace.prepareManualReviewInput(review,
                    expectedRevision: revision(workspace, f.request.workflowID), prompt: "src 후보 검토", purpose: .candidate).input)
                try await workspace.submitManualMeasurement(prepared)
                try await wait(workspace, review)
                let request = try #require(try await workspace.inspect(f.request.workflowID).reviews.first?.request)
                try await workspace.decide(request, id: UUID(), action: .approve, dispositions: [], reason: "원래 디렉터리 범위 확인")
                if mode == "reopened" {
                    await workspace.close()
                    workspace = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.base.storage, syntheticConfiguration: f.base.config))
                    try await workspace.resume(f.request.workflowID, revision: revision(workspace, f.request.workflowID))
                }
                let preview: WorkflowIntegrationPreview
                if mode == "expired" {
                    await workspace.close()
                    let store = try WorkflowStore.open(storageDirectory: f.base.storage)
                    let deadline = try #require(try store.loadWorkflow(f.request.workflowID).execution?.deadline)
                    let coordinator = try WorkflowCoordinator(store: store, driver: ManualIntegrationNoChildDriver())
                    _ = try await coordinator.pollRuntime(now: deadline.addingTimeInterval(1))
                    store.close()
                    workspace = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.base.storage, syntheticConfiguration: f.base.config))
                    preview = try await workspace.initialDelivery(review).candidate
                } else { preview = try await workspace.changes(review) }
                #expect(preview.reviewApproved && preview.changes.files.contains { $0.path == "src/result.txt" })
                #expect(preview.candidate == prepared.candidatePreparation?.candidate)
                #expect(try await workspace.snapshot(observing: false).commands.count == 2)
                #expect(try await f.base.git.git(["status", "--porcelain"]).isEmpty)
                await workspace.close()
            } catch { await workspace.close(); throw error }
        }
    }
    private func revision(_ workspace: WorkflowWorkspace, _ id: UUID) async throws -> UInt64 {
        try #require(try await workspace.snapshot(observing: false).workflows.first { $0.id == id }).revision
    }
    private func wait(_ workspace: WorkflowWorkspace, _ dispatch: WorkflowDispatch) async throws {
        let deadline = ContinuousClock.now.advanced(by: .seconds(8))
        while ContinuousClock.now < deadline {
            if try await workspace.snapshot(observing: false).commands.first(where: { $0.id == dispatch.attempt.id })?.holdsProviderSlot == false { return }
            try await Task.sleep(for: .milliseconds(20))
        }
        throw WorkflowArtifactError.incomplete
    }
}

private struct ManualIntegrationNoChildDriver: WorkflowObservationDriver {
    func start(_ dispatch: WorkflowDispatch) async throws -> WorkflowRecoveryEvidence { throw WorkflowError.invalidTransition }
    func interrupt(_ dispatch: WorkflowDispatch) async throws -> WorkflowRecoveryEvidence { throw WorkflowError.invalidTransition }
    func observe(_ dispatch: WorkflowDispatch) async throws -> WorkflowRecoveryEvidence { throw WorkflowError.invalidTransition }
}
