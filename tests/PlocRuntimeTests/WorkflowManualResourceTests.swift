import Foundation
import PlocCore
import Testing
@testable import PlocRuntime

@Suite(.serialized) struct WorkflowManualResourceTests {
    @Test func explicitPreparationReopensWithoutPlanningOrSubmission() async throws {
        let f = try await ManualResourceFixture.make(); defer { f.base.git.remove() }
        let workspace = f.workspace
        #expect(try await workspace.manualExecutionResources(f.request.workflowID) == nil)
        let before = try await workspace.snapshot(observing: false)
        let prepared = try await workspace.prepareManualExecutionResources(f.request.workflowID,
            expectedRevision: f.revision, documentContracts: f.contracts)
        #expect(prepared.ready && prepared.planID == f.request.plan.id && prepared.scope.baseOID == f.trial.baseOID)
        #expect(prepared.documentContracts == f.contracts)
        #expect(try await workspace.manualExecutionResources(f.request.workflowID) == prepared)
        #expect(try await workspace.prepareManualExecutionResources(f.request.workflowID,
            expectedRevision: f.revision, documentContracts: f.contracts) == prepared)
        let after = try await workspace.snapshot(observing: false)
        #expect(after.workflows == before.workflows && after.commands.isEmpty)
        await workspace.close()
        let reopened = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.base.storage, syntheticConfiguration: f.base.config))
        #expect(try await reopened.manualExecutionResources(f.request.workflowID) == prepared)
        let snapshot = try await reopened.snapshot(observing: false)
        #expect(snapshot.workflows.first { $0.id == f.request.workflowID }?.planning == nil && snapshot.commands.isEmpty)
        await reopened.close()
    }

    @Test(arguments: [WorkflowWorkspaceCheckpoint.afterManualResourceIntent, .afterManualResourceFiles, .afterManualResourceReady])
    func interruptedPreparationRequiresExplicitResume(checkpoint: WorkflowWorkspaceCheckpoint) async throws {
        let f = try await ManualResourceFixture.make(checkpoint: { if $0 == checkpoint { throw WorkflowError.conflict } })
        defer { f.base.git.remove() }
        await #expect(throws: WorkflowError.conflict) {
            try await f.workspace.prepareManualExecutionResources(f.request.workflowID, expectedRevision: f.revision, documentContracts: f.contracts)
        }
        let saved = try #require(try await f.workspace.manualExecutionResources(f.request.workflowID))
        #expect(saved.ready == (checkpoint == .afterManualResourceReady))
        let artifacts = f.base.storage.appendingPathComponent("Workflows/v1/execution/\(f.request.workflowID)/artifacts/registration.json")
        let existed = FileManager.default.fileExists(atPath: artifacts.path)
        await f.workspace.close()
        let reopened = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.base.storage, syntheticConfiguration: f.base.config))
        #expect(try await reopened.manualExecutionResources(f.request.workflowID) == saved)
        #expect(FileManager.default.fileExists(atPath: artifacts.path) == existed)
        let current = try #require(try await reopened.snapshot(observing: false).workflows.first { $0.id == f.request.workflowID })
        #expect(current.revision > f.revision)
        #expect(current.execution?.control == .paused)
        let ready = try await reopened.prepareManualExecutionResources(f.request.workflowID, expectedRevision: current.revision, documentContracts: f.contracts)
        #expect(ready.ready && ready.documentContracts == saved.documentContracts)
        #expect(try await reopened.snapshot(observing: false).workflows.first { $0.id == f.request.workflowID } == current)
        #expect(try await reopened.snapshot(observing: false).commands.isEmpty)
        await reopened.close()
    }

    @Test func changedRegisteredInstructionsCannotRebindPreparedResources() async throws {
        let f = try await ManualResourceFixture.make(); defer { f.base.git.remove() }
        _ = try await f.workspace.prepareManualExecutionResources(f.request.workflowID, expectedRevision: f.revision, documentContracts: f.contracts)
        await f.workspace.close()
        let p = f.base.project
        let changed = WorkflowPlanningProject(project: p.project, planner: p.planner, reviewer: p.reviewer, implementation: p.implementation,
            commands: p.commands, allowedPaths: p.allowedPaths, instructions: [.init(id: "changed", version: 1, text: "changed")],
            instructionVersion: p.instructionVersion, testConfigurationVersion: p.testConfigurationVersion)
        try RuntimeStoragePolicy.write(WorkflowWorkspaceLaunch(storageDirectory: f.base.storage, registrations: [], planningProjects: [changed]), at: f.base.config)
        await #expect(throws: (any Error).self) {
            try await WorkflowWorkspace.openIfPresent(storageDirectory: f.base.storage, syntheticConfiguration: f.base.config)
        }
    }

    @Test func resourcePreparationHonorsWorkflowDeadlineAndStoppedControl() async throws {
        let f = try await ManualResourceFixture.make(); defer { f.base.git.remove() }
        var record = try #require(try await f.workspace.snapshot(observing: false).workflows.first { $0.id == f.request.workflowID })
        let execution = try #require(record.execution)
        for now in [execution.startedAt.addingTimeInterval(-1), execution.deadline, execution.deadline.addingTimeInterval(1)] {
            #expect(throws: (any Error).self) {
                try WorkflowManualExecutionResources.validatePreparation(record, expectedRevision: record.revision, now: now)
            }
        }
        record.execution?.control = .stopped
        #expect(throws: (any Error).self) {
            try WorkflowManualExecutionResources.validatePreparation(record, expectedRevision: record.revision, now: Date())
        }
        await f.workspace.close()
    }

    @Test func staleRevisionMissingContractsAndChangedBaseCannotPrepare() async throws {
        let f = try await ManualResourceFixture.make(); defer { f.base.git.remove() }
        await #expect(throws: (any Error).self) {
            try await f.workspace.prepareManualExecutionResources(f.request.workflowID, expectedRevision: 0, documentContracts: f.contracts)
        }
        await #expect(throws: (any Error).self) {
            try await f.workspace.prepareManualExecutionResources(f.request.workflowID, expectedRevision: f.revision, documentContracts: [])
        }
        #expect(try await f.workspace.manualExecutionResources(f.request.workflowID) == nil)
        try await f.base.git.git(["-c", "user.name=Fixture", "-c", "user.email=fixture@example.invalid", "commit", "--allow-empty", "-qm", "changed base"])
        await #expect(throws: (any Error).self) {
            try await f.workspace.prepareManualExecutionResources(f.request.workflowID, expectedRevision: f.revision, documentContracts: f.contracts)
        }
        #expect(try await f.workspace.manualExecutionResources(f.request.workflowID) == nil)
        await f.workspace.close()
    }

    @Test func readyResourcesCannotChangeContractsOrRecreateMissingRunner() async throws {
        let f = try await ManualResourceFixture.make(); defer { f.base.git.remove() }
        _ = try await f.workspace.prepareManualExecutionResources(f.request.workflowID, expectedRevision: f.revision, documentContracts: f.contracts)
        await #expect(throws: (any Error).self) {
            try await f.workspace.prepareManualExecutionResources(f.request.workflowID, expectedRevision: f.revision,
                documentContracts: [.init(id: "test", role: .planning, requiredSections: ["changed"])])
        }
        await f.workspace.close()
        let runner = f.base.storage.appendingPathComponent("Workflows/v1/execution/\(f.request.workflowID)/runner/active.json")
        let saved = runner.appendingPathExtension("saved")
        try FileManager.default.moveItem(at: runner, to: saved)
        await #expect(throws: (any Error).self) {
            try await WorkflowWorkspace.openIfPresent(storageDirectory: f.base.storage, syntheticConfiguration: f.base.config)
        }
        #expect(!FileManager.default.fileExists(atPath: runner.path))
        try FileManager.default.moveItem(at: saved, to: runner)
    }
}

struct ManualResourceFixture {
    let base: PlanningWorkspaceFixture
    let workspace: WorkflowWorkspace
    let request: WorkflowManualDraftRequest
    let trial: WorkflowStudyAssignment
    let revision: UInt64
    var contracts: [WorkflowDocumentContract] {
        request.plan.steps.filter { [.planning, .retrospective].contains($0.role) }
            .map { .init(id: "test", role: $0.role, requiredSections: ["approach", "checks"]) }
    }
    static func make(steps: [WorkflowStep]? = nil, gatedCandidateValidation: Bool = false,
                     checkpoint: @escaping @Sendable (WorkflowWorkspaceCheckpoint) throws -> Void = { _ in }) async throws -> Self {
        let base = try await PlanningWorkspaceFixture.make(reviewStep: steps?.contains { $0.role == .review } == true,
            gatedCandidateValidation: gatedCandidateValidation)
        let workspace = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: base.storage, syntheticConfiguration: base.config, checkpoint: checkpoint))
        let request = try WorkflowManualDraftRequest(workflowID: UUID(), projectID: base.project.id, goal: "사람 지정 자원",
            planID: UUID(), steps: steps ?? [.init(role: .planning, allowedPaths: ["src"], validationIDs: ["test"])])
        let record = try await workspace.createManualMeasurementDraft(request)
        let other = try await workspace.createWorkflow(projectID: base.project.id, goal: "비교 B")
        let scope = try await base.project.scope(), command = base.project.commands[0]
        let identity = try RuntimeFileIdentity.capture(command.executable, directory: false)
        let check = try WorkflowStudyCheck(validationID: command.id,
            commandDigest: WorkflowDigest.hash(WorkflowDigest.encode(WorkflowValidationRunner.RegisteredCommand(command: command,
                executable: identity, digest: WorkflowRegistration.digest(identity)))), fixedFiles: [:])
        let pair = UUID(), a = UUID(), b = UUID()
        let manifest = WorkflowStudyManifest(protocolVersion: 1, protocolText: "manual resources", assignmentSeed: 1, appVersion: "synthetic",
            blocks: [.init(id: a, pairID: pair, condition: .manual, durationSeconds: 7200), .init(id: b, pairID: pair, condition: .workflow, durationSeconds: 7200)],
            assignments: [record.id, other].enumerated().map { index, id in
                .init(blockID: index == 0 ? a : b, workflowID: id, projectID: base.project.id,
                    baseOID: scope.baseOID, requirements: ["합성"], rubricVersion: 1, checks: [check])
            })
        _ = try await workspace.registerMeasurementStudy(manifest)
        _ = try await workspace.startMeasurementBlock(studyID: manifest.id, blockID: a, requestID: UUID(), expectedRevision: 0)
        let trial = manifest.assignments[0]
        try await workspace.beginManualMeasurement(studyID: manifest.id, trialID: trial.id, planID: request.plan.id, expectedRevision: 0)
        let current = try #require(try await workspace.snapshot(observing: false).workflows.first { $0.id == record.id })
        return .init(base: base, workspace: workspace, request: request, trial: trial, revision: current.revision)
    }
}
