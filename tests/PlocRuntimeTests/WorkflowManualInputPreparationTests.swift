import Foundation
import PlocCore
import Testing
@testable import PlocRuntime

@Suite(.serialized) struct WorkflowManualInputPreparationTests {
    @Test func legacyPreparationOmitsManualPromptAndAutomaticCallCannotAddOne() async throws {
        let f = try await ArtifactBridgeFixture.make(); defer { f.remove() }
        let runtime = try f.binding(), coordinator = try WorkflowCoordinator(store: f.store, driver: runtime)
        try await f.activate(coordinator)
        let dispatch = try f.reserve()
        await #expect(throws: (any Error).self) { try await f.bridge.prepare(dispatch, manualPrompt: "수동으로 바꿀 수 없음") }
        let preparation = try await f.bridge.prepare(dispatch), bytes = try WorkflowDigest.encode(preparation)
        #expect(preparation.manualPrompt == nil && !String(decoding: bytes, as: UTF8.self).contains("manualPrompt"))
        #expect(try WorkflowDigest.encode(JSONDecoder().decode(WorkflowArtifactPreparation.self, from: bytes)) == bytes)
        await runtime.shutdown()
    }

    @Test func selectedFinalizationLeavesOtherTerminatedProducerUnchanged() async throws {
        let steps = (0..<2).map { _ in WorkflowStep(role: .implementation, allowedPaths: ["src"], validationIDs: ["test"]) }
        let f = try await ManualResourceFixture.make(steps: steps); defer { f.base.git.remove() }
        try await f.base.grant {
            do {
                _ = try await f.workspace.prepareManualExecutionResources(f.request.workflowID, expectedRevision: f.revision, documentContracts: [])
                let study = try #require(try await f.workspace.measurementStudies().first)
                var dispatches: [WorkflowDispatch] = []
                for step in steps {
                    let dispatch = try await f.workspace.reserveManualMeasurement(studyID: study.id, trialID: f.trial.id, stepID: step.id,
                        inputArtifactIDs: [], callID: UUID(), expectedRevision: currentRevision(f))
                    let input = try #require(try await f.workspace.prepareManualExecutionInput(dispatch,
                        expectedRevision: currentRevision(f), prompt: "이 단계 산출물 작성").input)
                    try await CommandExecutionPolicy.$allowedTestExecutables.withValue(
                        CommandExecutionPolicy.allowedTestExecutables.union([input.registration.executable.path])) {
                        try await f.workspace.submitManualMeasurement(input)
                    }
                    dispatches.append(dispatch)
                }
                let deadline = ContinuousClock.now.advanced(by: .seconds(8))
                while ContinuousClock.now < deadline {
                    if try await f.workspace.snapshot(observing: false).commands.allSatisfy({ !$0.holdsProviderSlot }) { break }
                    try await Task.sleep(for: .milliseconds(20))
                }
                let before = try #require(try await f.workspace.snapshot(observing: false).workflows.first { $0.id == f.request.workflowID })
                await #expect(throws: (any Error).self) {
                    try await f.workspace.finalizeManualExecutionInput(dispatches[0], expectedRevision: before.revision - 1)
                }
                let result = try await f.workspace.finalizeManualExecutionInput(dispatches[0], expectedRevision: before.revision)
                let after = try #require(try await f.workspace.snapshot(observing: false).workflows.first { $0.id == f.request.workflowID })
                #expect(after.execution?.results == [result])
                #expect(after.attempts.first { $0.id == dispatches[1].attempt.id } == before.attempts.first { $0.id == dispatches[1].attempt.id })
                #expect(try await f.workspace.snapshot(observing: false).commands.count == 2)
                await f.workspace.close()
            } catch { await f.workspace.close(); throw error }
        }
    }
    @Test(arguments: [WorkflowWorkspaceCheckpoint.afterManualInputIntent, .afterManualInputArtifacts, .afterManualInputReady])
    func interruptedInputPreparationRequiresSamePromptAndExplicitContinuation(checkpoint: WorkflowWorkspaceCheckpoint) async throws {
        let f = try await ManualResourceFixture.make(checkpoint: { if $0 == checkpoint { throw WorkflowError.conflict } })
        defer { f.base.git.remove() }
        _ = try await f.workspace.prepareManualExecutionResources(f.request.workflowID, expectedRevision: f.revision, documentContracts: f.contracts)
        let dispatch = try await reserve(f), revision = try await currentRevision(f)
        await #expect(throws: WorkflowError.conflict) {
            try await f.workspace.prepareManualExecutionInput(dispatch, expectedRevision: revision, prompt: "저장한 지시")
        }
        let saved = try #require(try await f.workspace.manualInputPreparation(dispatch))
        #expect((saved.input != nil) == (checkpoint == .afterManualInputReady))
        await f.workspace.close()
        let reopened = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.base.storage, syntheticConfiguration: f.base.config))
        #expect(try await reopened.manualInputPreparation(dispatch) == saved)
        let record = try #require(try await reopened.snapshot(observing: false).workflows.first { $0.id == f.request.workflowID })
        #expect(record.execution?.control == .paused && record.revision > revision)
        await #expect(throws: (any Error).self) {
            try await reopened.prepareManualExecutionInput(dispatch, expectedRevision: record.revision, prompt: "바꾼 지시")
        }
        let continued = try await reopened.prepareManualExecutionInput(dispatch, expectedRevision: record.revision, prompt: saved.prompt)
        #expect(continued.input != nil && continued.prompt == saved.prompt)
        #expect(try await reopened.snapshot(observing: false).workflows.first { $0.id == record.id } == record)
        #expect(try await reopened.snapshot(observing: false).commands.allSatisfy { !$0.submissionStarted })
        await reopened.close()
    }

    @Test func composedPacketLimitAndChangedInputCannotBypassOriginalPreparation() async throws {
        let f = try await ManualResourceFixture.make(); defer { f.base.git.remove() }
        _ = try await f.workspace.prepareManualExecutionResources(f.request.workflowID, expectedRevision: f.revision, documentContracts: f.contracts)
        let dispatch = try await reserve(f), revision = try await currentRevision(f)
        await #expect(throws: (any Error).self) {
            try await f.workspace.prepareManualExecutionInput(dispatch, expectedRevision: revision, prompt: String(repeating: "a", count: 32_000))
        }
        #expect(try await f.workspace.manualInputPreparation(dispatch) == nil)
        let saved = try await f.workspace.prepareManualExecutionInput(dispatch, expectedRevision: revision, prompt: "원래 지시")
        let input = try #require(saved.input), preparation = try #require(input.artifactPreparation), m = input.context.manifest
        let inputs = input.context.inputs.map { $0.id == "manual-prompt" ? WorkflowContextInput(id: $0.id, projectID: $0.projectID, text: "바꾼 지시") : $0 }
        let requirements = try inputs.map { value in
            WorkflowContextRequirement(input: value, kind: try #require(m.inputs.first { $0.id == value.id }).kind, required: true)
        }
        let changed = try WorkflowContextPacket(projectID: m.projectID, workflowID: m.workflowID, attemptID: m.attemptID, role: m.role,
            planDigest: m.planDigest, goal: m.goal, instructionVersion: m.instructionVersion, testConfigurationVersion: m.testConfigurationVersion,
            instructions: m.instructions, artifacts: m.artifacts, requirements: requirements, inputs: inputs)
        let foreign = WorkflowManualExecutionInput(dispatch: dispatch, registration: input.registration, context: changed,
            artifactPreparation: .init(space: preparation.space, context: changed, allowedPaths: preparation.allowedPaths,
                documentContracts: preparation.documentContracts, manualPrompt: "바꾼 지시"))
        _ = try foreign.encoded()
        let misleading = WorkflowManualExecutionInput(dispatch: dispatch, registration: input.registration, context: changed,
            artifactPreparation: .init(space: preparation.space, context: changed, allowedPaths: preparation.allowedPaths,
                documentContracts: preparation.documentContracts, manualPrompt: saved.prompt))
        #expect(throws: (any Error).self) {
            try WorkflowManualInputPreparation(dispatch: dispatch, prompt: saved.prompt, input: misleading).validate()
        }
        await #expect(throws: (any Error).self) { try await f.workspace.submitManualMeasurement(foreign) }
        #expect(try await f.workspace.snapshot(observing: false).commands.allSatisfy { !$0.submissionStarted })
        #expect(try await f.workspace.manualInputPreparation(dispatch) == saved)
        await f.workspace.close()
    }

    @Test func humanProducerInputRunsAndChildReceivesOnlyExplicitDependency() async throws {
        let first = WorkflowStep(role: .implementation, allowedPaths: ["src"], validationIDs: ["test"])
        let second = WorkflowStep(role: .implementation, dependencies: [first.id], allowedPaths: ["src"], validationIDs: ["test"])
        let f = try await ManualResourceFixture.make(steps: [first, second]); defer { f.base.git.remove() }
        try await f.base.grant {
            var stage = "첫 입력 준비"
            do {
                _ = try await f.workspace.prepareManualExecutionResources(f.request.workflowID, expectedRevision: f.revision, documentContracts: [])
                let dispatch = try await reserve(f), revision = try await currentRevision(f)
                let prepared = try await f.workspace.prepareManualExecutionInput(dispatch, expectedRevision: revision, prompt: "첫 산출물을 작성하세요")
                let input = try #require(prepared.input)
                await #expect(throws: (any Error).self) {
                    try await f.workspace.finalizeManualExecutionInput(dispatch, expectedRevision: revision)
                }
                stage = "첫 호출 제출·종료"
                try await CommandExecutionPolicy.$allowedTestExecutables.withValue(
                    CommandExecutionPolicy.allowedTestExecutables.union([input.registration.executable.path])) {
                    try await f.workspace.submitManualMeasurement(input)
                    let deadline = ContinuousClock.now.advanced(by: .seconds(8))
                    while ContinuousClock.now < deadline {
                        let snapshot = try await f.workspace.snapshot(observing: false)
                        if snapshot.commands.first(where: { $0.id == dispatch.attempt.commandID })?.holdsProviderSlot == false { break }
                        try await Task.sleep(for: .milliseconds(20))
                    }
                }
                stage = "첫 산출물 검증·확정"
                _ = try await f.workspace.finalizeManualExecutionInput(dispatch, expectedRevision: currentRevision(f))
                let record = try #require(try await f.workspace.snapshot(observing: false).workflows.first { $0.id == f.request.workflowID })
                let artifact = try #require(record.execution?.results.first?.artifact)
                #expect(record.attempts.first?.outcome == .succeeded)
                let study = try #require(try await f.workspace.measurementStudies().first)
                stage = "의존 호출 예약"
                await #expect(throws: (any Error).self) {
                    try await f.workspace.reserveManualMeasurement(studyID: study.id, trialID: f.trial.id, stepID: second.id,
                        inputArtifactIDs: [], callID: UUID(), expectedRevision: record.revision)
                }
                let child = try await f.workspace.reserveManualMeasurement(studyID: study.id, trialID: f.trial.id, stepID: second.id,
                    inputArtifactIDs: [artifact.id], callID: UUID(), expectedRevision: record.revision)
                stage = "선택한 의존 산출물 전달 준비"
                let childInput = try #require(try await f.workspace.prepareManualExecutionInput(child,
                    expectedRevision: currentRevision(f), prompt: "선택한 산출물을 확인하세요").input)
                #expect(childInput.context.manifest.artifacts == [artifact])
                #expect(childInput.context.inputs.contains { $0.id.hasPrefix("git-diff-") && $0.text.contains("synthetic result") })
                #expect(childInput.artifactPreparation?.space.parentArtifactIDs == [artifact.id])
                let snapshot = try await f.workspace.snapshot(observing: false)
                #expect(snapshot.commands.count == 2 && snapshot.commands.filter(\.submissionStarted).count == 1)
                #expect(try await f.workspace.manualInputPreparation(dispatch) == prepared)
                await f.workspace.close()
            } catch { Issue.record("수동 입력 결합 단계: \(stage): \(error)"); await f.workspace.close(); throw error }
        }
    }
    @Test(arguments: [WorkflowRole.planning, .retrospective])
    func explicitPromptPreparationPreservesFixedInstructionsAndNeverSubmits(role: WorkflowRole) async throws {
        let f = try await ManualResourceFixture.make(steps: [.init(role: role, allowedPaths: ["src"], validationIDs: ["test"])])
        defer { f.base.git.remove() }
        let resources = try await f.workspace.prepareManualExecutionResources(f.request.workflowID,
            expectedRevision: f.revision, documentContracts: f.contracts)
        let dispatch = try await reserve(f), before = try await f.workspace.snapshot(observing: false)
        let revision = try #require(before.workflows.first { $0.id == f.request.workflowID }).revision
        let prompt = "  사람이 정한 계획을 작성하세요.\n근거가 없으면 미확인으로 남기세요.  "
        let prepared = try await f.workspace.prepareManualExecutionInput(dispatch, expectedRevision: revision, prompt: prompt)
        let input = try #require(prepared.input)
        #expect(prepared.dispatch == dispatch && prepared.prompt == prompt)
        #expect(input.dispatch == dispatch && input.context.manifest.instructions == resources.scope.instructions)
        #expect(input.context.inputs.first { $0.id == "manual-prompt" }?.text == prompt)
        #expect(input.context.manifest.inputs.first { $0.id == "manual-prompt" }?.required == true)
        #expect(input.artifactPreparation?.documentContracts == f.contracts)
        #expect(input.registration.role == role && input.context.inputs.contains { $0.id == "document-format" })
        #expect(try WorkflowManualExecutionInput.decode(input.encoded()) == input)
        #expect(!String(decoding: try input.encoded(), as: UTF8.self).contains("planReviewPreparation"))
        #expect(!String(decoding: try WorkflowDigest.encode(prepared), as: UTF8.self).contains("reviewPurpose"))
        #expect(try await f.workspace.manualInputPreparation(dispatch) == prepared)
        #expect(try await f.workspace.prepareManualExecutionInput(dispatch, expectedRevision: revision, prompt: prompt) == prepared)
        let after = try await f.workspace.snapshot(observing: false)
        #expect(after.workflows == before.workflows && after.commands == before.commands)
        #expect(after.commands.allSatisfy { !$0.submissionStarted })
        await f.workspace.close()
        let reopened = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.base.storage, syntheticConfiguration: f.base.config))
        #expect(try await reopened.manualInputPreparation(dispatch) == prepared)
        #expect(try await reopened.snapshot(observing: false).commands.allSatisfy { !$0.submissionStarted })
        await reopened.close()
    }

    @Test func preparedPromptCannotBeReboundAndMissingPreparationIsNotRecreatedByRead() async throws {
        let f = try await ManualResourceFixture.make(); defer { f.base.git.remove() }
        _ = try await f.workspace.prepareManualExecutionResources(f.request.workflowID, expectedRevision: f.revision, documentContracts: f.contracts)
        let dispatch = try await reserve(f), revision = try await currentRevision(f)
        let original = try await f.workspace.prepareManualExecutionInput(dispatch, expectedRevision: revision, prompt: "원래 지시")
        await #expect(throws: (any Error).self) {
            try await f.workspace.prepareManualExecutionInput(dispatch, expectedRevision: revision, prompt: "바꾼 지시")
        }
        #expect(try await f.workspace.manualInputPreparation(dispatch) == original)
        let file = f.base.storage.appendingPathComponent("Workflows/v1/artifacts/preparation-\(dispatch.attempt.id).json")
        let saved = file.appendingPathExtension("saved")
        try FileManager.default.moveItem(at: file, to: saved)
        await #expect(throws: (any Error).self) { try await f.workspace.manualInputPreparation(dispatch) }
        #expect(!FileManager.default.fileExists(atPath: file.path))
        try FileManager.default.moveItem(at: saved, to: file)
        await f.workspace.close()
    }

    @Test func invalidPromptAndStaleRevisionCannotSavePreparation() async throws {
        let f = try await ManualResourceFixture.make(); defer { f.base.git.remove() }
        _ = try await f.workspace.prepareManualExecutionResources(f.request.workflowID, expectedRevision: f.revision, documentContracts: f.contracts)
        let dispatch = try await reserve(f), revision = try await currentRevision(f)
        for prompt in ["", " \n", "bad\0input", String(repeating: "가", count: 11_000)] {
            await #expect(throws: (any Error).self) {
                try await f.workspace.prepareManualExecutionInput(dispatch, expectedRevision: revision, prompt: prompt)
            }
            #expect(try await f.workspace.manualInputPreparation(dispatch) == nil)
        }
        await #expect(throws: (any Error).self) {
            try await f.workspace.prepareManualExecutionInput(dispatch, expectedRevision: revision - 1, prompt: "지시")
        }
        #expect(try await f.workspace.manualInputPreparation(dispatch) == nil)
        await f.workspace.close()
    }

    private func reserve(_ f: ManualResourceFixture) async throws -> WorkflowDispatch {
        let study = try #require(try await f.workspace.measurementStudies().first)
        return try await f.workspace.reserveManualMeasurement(studyID: study.id, trialID: f.trial.id,
            stepID: f.request.plan.steps[0].id, inputArtifactIDs: [], callID: UUID(), expectedRevision: f.revision)
    }
    private func currentRevision(_ f: ManualResourceFixture) async throws -> UInt64 {
        try #require(try await f.workspace.snapshot(observing: false).workflows.first { $0.id == f.request.workflowID }).revision
    }
}
