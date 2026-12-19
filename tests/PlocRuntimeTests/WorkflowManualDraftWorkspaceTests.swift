import Foundation
import PlocCore
import Testing
@testable import PlocRuntime

struct WorkflowManualDraftWorkspaceTests {
    @Test func preregistrationReferenceReadsCanonicalChecksWithoutCreatingResources() async throws {
        let f = try await PlanningWorkspaceFixture.make(); defer { f.git.remove() }
        let workspace = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.storage, syntheticConfiguration: f.config))
        let request = try WorkflowManualDraftRequest(workflowID: UUID(), projectID: f.project.id, goal: "조회 전용",
            planID: UUID(), steps: [.init(role: .planning, allowedPaths: ["src"], validationIDs: ["test"])])
        let manual = try await workspace.createManualMeasurementDraft(request)
        let automatic = try await workspace.createWorkflow(projectID: f.project.id, goal: "미실행 B")
        let before = try await workspace.snapshot(observing: false)
        let scope = try await f.project.scope()
        let identity = try RuntimeFileIdentity.capture(f.project.commands[0].executable, directory: false)
        let registered = WorkflowValidationRunner.RegisteredCommand(command: f.project.commands[0], executable: identity,
            digest: try WorkflowRegistration.digest(identity))
        let expectedCheck = WorkflowStudyCheck(validationID: "test",
            commandDigest: try WorkflowDigest.hash(WorkflowDigest.encode(registered)), fixedFiles: [:])
        for id in [manual.id, automatic] {
            let reference = try await workspace.measurementRegistrationReference(id, expectedRevision: 0)
            #expect(reference.workflowID == id && reference.project == f.project.project && reference.revision == 0)
            #expect(reference.scope.baseOID == scope.baseOID)
            #expect(reference.baseWasFrozen == (id == automatic))
            #expect(reference.checks == [expectedCheck])
            #expect(reference.checks[0].commandDigest != registered.digest)
        }
        #expect(try await workspace.snapshot(observing: false).workflows == before.workflows)
        #expect(try await workspace.snapshot(observing: false).commands.isEmpty)
        #expect(try await workspace.measurementStudies().isEmpty)
        #expect(!FileManager.default.fileExists(atPath: f.storage.appendingPathComponent("Workflows/v1/execution").path))
        let runner = try WorkflowValidationRunner.openSynthetic(project: f.project.project, plan: request.plan,
            commands: f.project.commands, launcher: URL(fileURLWithPath: f.project.implementation.launcher.path),
            directory: f.git.root.appendingPathComponent("reference-runner"), lockDirectory: f.git.root.appendingPathComponent("reference-locks"))
        #expect(try await runner.measurementCheck(validationID: "test") == expectedCheck)
        await #expect(throws: (any Error).self) { try await workspace.measurementRegistrationReference(manual.id, expectedRevision: 1) }
        await #expect(throws: (any Error).self) { try await workspace.measurementRegistrationReference(UUID(), expectedRevision: 0) }
        try Data("changed\n".utf8).write(to: f.git.repo.appendingPathComponent("shared.txt"))
        await #expect(throws: (any Error).self) { try await workspace.measurementRegistrationReference(manual.id, expectedRevision: 0) }
        await workspace.close()
    }

    @Test func humanDraftCanBePreregisteredAndExplicitlyReservedWithoutAutomaticPlanning() async throws {
        let f = try await PlanningWorkspaceFixture.make(); defer { f.git.remove() }
        let workspace = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.storage, syntheticConfiguration: f.config))
        let request = try WorkflowManualDraftRequest(workflowID: UUID(), projectID: f.project.id, goal: "사람 지정 실행",
            planID: UUID(), steps: [.init(role: .planning, allowedPaths: ["src"], validationIDs: ["test"])])
        let manual = try await workspace.createManualMeasurementDraft(request)
        let automaticID = try await workspace.createWorkflow(projectID: f.project.id, goal: "자동 비교 작업")
        let pair = UUID(), a = UUID(), b = UUID(), scope = try await f.project.scope()
        let executable = try RuntimeFileIdentity.capture(f.project.commands[0].executable, directory: false)
        let registered = WorkflowValidationRunner.RegisteredCommand(command: f.project.commands[0], executable: executable,
            digest: try WorkflowRegistration.digest(executable))
        let check = WorkflowStudyCheck(validationID: "test", commandDigest: try WorkflowDigest.hash(WorkflowDigest.encode(registered)), fixedFiles: [:])
        let manifest = WorkflowStudyManifest(protocolVersion: 1, protocolText: "합성 사전 배정", assignmentSeed: 1, appVersion: "synthetic",
            blocks: [.init(id: a, pairID: pair, condition: .manual, durationSeconds: 7200),
                     .init(id: b, pairID: pair, condition: .workflow, durationSeconds: 7200)],
            assignments: [manual.id, automaticID].enumerated().map { index, id in
                .init(blockID: index == 0 ? a : b, workflowID: id, projectID: f.project.id, baseOID: scope.baseOID,
                    requirements: ["합성 조건"], rubricVersion: 1, checks: [check])
            })
        _ = try await workspace.registerMeasurementStudy(manifest)
        let trial = manifest.assignments[0]
        await #expect(throws: WorkflowError.invalidTransition) {
            try await workspace.beginManualMeasurement(studyID: manifest.id, trialID: trial.id, planID: request.plan.id, expectedRevision: 0)
        }
        _ = try await workspace.startMeasurementBlock(studyID: manifest.id, blockID: a, requestID: UUID(), expectedRevision: 0)
        try await workspace.beginManualMeasurement(studyID: manifest.id, trialID: trial.id, planID: request.plan.id, expectedRevision: 0)
        let running = try #require(try await workspace.snapshot(observing: false).workflows.first { $0.id == manual.id })
        let callID = UUID()
        let dispatch = try await workspace.reserveManualMeasurement(studyID: manifest.id, trialID: trial.id,
            stepID: request.plan.steps[0].id, inputArtifactIDs: [], callID: callID, expectedRevision: running.revision)
        #expect(dispatch.attempt.id == callID && dispatch.attempt.role == .planning && dispatch.manualMeasurement?.trialID == trial.id)
        #expect(try await workspace.snapshot(observing: false).commands.allSatisfy { !$0.submissionStarted })
        await #expect(throws: (any Error).self) { try await workspace.generatePlan(manual.id, revision: running.revision) }
        let before = try await workspace.snapshot(observing: false)
        #expect(before.commands.count == 1)
        await workspace.close()
        let reopened = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.storage, syntheticConfiguration: f.config))
        #expect(try await reopened.measurementStudies().first?.manifest == manifest)
        let after = try await reopened.snapshot(observing: false)
        #expect(after.commands.map(\.id) == [callID] && after.commands.allSatisfy { !$0.submissionStarted })
        #expect(after.workflows.first { $0.id == manual.id }?.planning == nil)
        await reopened.close()
    }

    @Test func humanDraftPersistsExactPlanWithoutPlanningOrExecution() async throws {
        let f = try await PlanningWorkspaceFixture.make(); defer { f.git.remove() }
        let workspace = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.storage, syntheticConfiguration: f.config))
        let first = WorkflowStep(role: .planning, allowedPaths: ["src"], validationIDs: ["test"])
        let review = WorkflowStep(role: .review, dependencies: [first.id], allowedPaths: ["src"], validationIDs: ["test"])
        let request = try WorkflowManualDraftRequest(workflowID: UUID(), projectID: f.project.id, goal: "사람이 고른 계획", planID: UUID(), steps: [first, review])
        #expect(try await workspace.manualMeasurementDraft(request) == nil)
        let saved = try await workspace.createManualMeasurementDraft(request)
        #expect(saved == request.record())
        #expect(saved.planning == nil && saved.execution == nil && saved.attempts.isEmpty)
        #expect(try await workspace.snapshot(observing: false).commands.isEmpty)
        #expect(try await workspace.createManualMeasurementDraft(request) == saved)
        await workspace.close()
        let reopened = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.storage, syntheticConfiguration: f.config))
        #expect(try await reopened.manualMeasurementDraft(request) == saved)
        #expect(try await reopened.snapshot(observing: false).workflows == [saved])
        await #expect(throws: (any Error).self) { try await reopened.generatePlan(saved.id, revision: 0) }
        #expect(try await reopened.snapshot(observing: false).commands.isEmpty)
        await reopened.close()
    }

    @Test func humanDraftRejectsForeignScopeAndIdentityReuse() async throws {
        let f = try await PlanningWorkspaceFixture.make(); defer { f.git.remove() }
        let workspace = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.storage, syntheticConfiguration: f.config))
        for step in [WorkflowStep(role: .implementation, allowedPaths: ["private"], validationIDs: ["test"]),
                     WorkflowStep(role: .implementation, allowedPaths: ["src"], validationIDs: ["foreign"])] {
            let request = try WorkflowManualDraftRequest(workflowID: UUID(), projectID: f.project.id, goal: "범위 밖", planID: UUID(), steps: [step])
            await #expect(throws: (any Error).self) { try await workspace.createManualMeasurementDraft(request) }
        }
        #expect(try await workspace.snapshot(observing: false).workflows.isEmpty)
        let request = try WorkflowManualDraftRequest(workflowID: UUID(), projectID: f.project.id, goal: "원래 내용", planID: UUID(),
            steps: [.init(role: .implementation, allowedPaths: ["src/a.txt"], validationIDs: ["test"])])
        let saved = try await workspace.createManualMeasurementDraft(request)
        let changed = try WorkflowManualDraftRequest(workflowID: request.workflowID, projectID: request.projectID, goal: "다른 내용",
            planID: request.plan.id, steps: request.plan.steps)
        await #expect(throws: (any Error).self) { try await workspace.createManualMeasurementDraft(changed) }
        await #expect(throws: (any Error).self) { try await workspace.manualMeasurementDraft(changed) }
        #expect(try await workspace.snapshot(observing: false).workflows == [saved])
        await workspace.close()
    }
}
