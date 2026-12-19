import Foundation
import PlocCore
import Testing
@testable import PlocRuntime

@Suite(.serialized) struct WorkflowManualReviewInputTests {
    @Test func preparedPlanReviewRejectsChangedBaseBeforeReuseOrProviderGO() async throws {
        let step = WorkflowStep(role: .review, allowedPaths: ["src"], validationIDs: ["test"])
        let f = try await ManualResourceFixture.make(steps: [step]); defer { f.base.git.remove() }
        try await f.base.grant {
            do {
                _ = try await f.workspace.prepareManualExecutionResources(f.request.workflowID, expectedRevision: f.revision, documentContracts: [])
                let dispatch = try await reserve(f, step: step)
                let prepared = try await f.workspace.prepareManualReviewInput(dispatch, expectedRevision: revision(f), prompt: "원래 base의 계획 검토", purpose: .plan)
                try await f.base.git.git(["-c", "user.name=Fixture", "-c", "user.email=fixture@example.invalid", "commit", "--allow-empty", "-qm", "changed review base"])
                await #expect(throws: (any Error).self) {
                    try await f.workspace.prepareManualReviewInput(dispatch, expectedRevision: revision(f), prompt: prepared.prompt, purpose: .plan)
                }
                await #expect(throws: (any Error).self) { try await f.workspace.submitManualMeasurement(#require(prepared.input)) }
                let child = f.base.storage.appendingPathComponent("Workflows/v1/runtimes/\(dispatch.attempt.id)/child.json")
                #expect(!FileManager.default.fileExists(atPath: child.path))
                await f.workspace.close()
            } catch { await f.workspace.close(); throw error }
        }
    }
    @Test(arguments: [false, true])
    func cancelledCandidatePreparationPreservesOriginalSelectionWithoutSubmittingReview(close: Bool) async throws {
        let code = WorkflowStep(role: .implementation, allowedPaths: ["src"], validationIDs: ["test"])
        let review = WorkflowStep(role: .review, dependencies: [code.id], allowedPaths: ["src"], validationIDs: ["test"])
        let f = try await ManualResourceFixture.make(steps: [code, review], gatedCandidateValidation: true)
        defer { f.base.git.remove() }
        try await f.base.grant {
            do {
                let dispatch = try await produceAndReserveReview(f, code: code, review: review)
                let originalRevision = try await revision(f)
                let task = Task { try await f.workspace.prepareManualReviewInput(dispatch, expectedRevision: originalRevision, prompt: "취소될 검토 준비", purpose: .candidate) }
                let marker = try #require(f.base.project.commands.first).executable.deletingLastPathComponent().appendingPathComponent("candidate-started")
                let limit = ContinuousClock.now.advanced(by: .seconds(8))
                while !FileManager.default.fileExists(atPath: marker.path) && ContinuousClock.now < limit {
                    try await Task.sleep(for: .milliseconds(20))
                }
                #expect(FileManager.default.fileExists(atPath: marker.path))
                if close { await f.workspace.close() } else { task.cancel() }
                if case .success = await task.result { Issue.record("취소한 후보 준비가 성공으로 반환됨") }
                if !close { await f.workspace.close() }
                let reopened = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.base.storage, syntheticConfiguration: f.base.config))
                let saved = try #require(try await reopened.manualInputPreparation(dispatch))
                #expect(saved.input == nil && saved.reviewPurpose == .candidate && saved.prompt == "취소될 검토 준비")
                #expect(try await reopened.snapshot(observing: false).commands.first { $0.id == dispatch.attempt.id }?.submissionStarted == false)
                let root = f.base.storage.appendingPathComponent("Workflows/v1")
                let selection = try RuntimeStoragePolicy.read(WorkflowCandidateValidationSelection.self,
                    at: root.appendingPathComponent("artifacts/candidate-selection-\(dispatch.attempt.id).json"))
                let progress = try RuntimeStoragePolicy.read(WorkflowCandidateValidationSelection.self,
                    at: root.appendingPathComponent("finalization/candidate-\(dispatch.attempt.id).json"))
                #expect(selection == progress.selection && progress.validations.count == 1 && progress.validations[0].submissionStarted)
                #expect(selection.preparation.manualPrompt == saved.prompt)
                await reopened.close()
            } catch { await f.workspace.close(); throw error }
        }
    }

    @Test func candidateReadyResponseLossContinuesOriginalChecksWithoutReplacingSelection() async throws {
        let code = WorkflowStep(role: .implementation, allowedPaths: ["src"], validationIDs: ["test"])
        let review = WorkflowStep(role: .review, dependencies: [code.id], allowedPaths: ["src"], validationIDs: ["test"])
        let fault = ManualReviewInputFault()
        let f = try await ManualResourceFixture.make(steps: [code, review], checkpoint: {
            if $0 == .afterManualInputArtifacts && fault.shouldFail { throw WorkflowError.conflict }
        })
        defer { f.base.git.remove() }
        try await f.base.grant {
            do {
                let dispatch = try await produceAndReserveReview(f, code: code, review: review)
                fault.arm()
                await #expect(throws: WorkflowError.conflict) {
                    try await f.workspace.prepareManualReviewInput(dispatch, expectedRevision: revision(f), prompt: "저장된 후보 지시", purpose: .candidate)
                }
                let saved = try #require(try await f.workspace.manualInputPreparation(dispatch))
                #expect(saved.input == nil && saved.reviewPurpose == .candidate)
                let root = f.base.storage.appendingPathComponent("Workflows/v1")
                let selectionFile = root.appendingPathComponent("artifacts/candidate-selection-\(dispatch.attempt.id).json")
                let progressFile = root.appendingPathComponent("finalization/candidate-\(dispatch.attempt.id).json")
                let selection = try Data(contentsOf: selectionFile), progress = try Data(contentsOf: progressFile)
                await f.workspace.close()
                let reopened = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.base.storage, syntheticConfiguration: f.base.config))
                let record = try #require(try await reopened.snapshot(observing: false).workflows.first { $0.id == f.request.workflowID })
                let continued = try await reopened.prepareManualReviewInput(dispatch, expectedRevision: record.revision, prompt: saved.prompt, purpose: .candidate)
                #expect(continued.input?.candidatePreparation?.candidateSelection != nil)
                #expect(try Data(contentsOf: selectionFile) == selection && Data(contentsOf: progressFile) == progress)
                #expect(try await reopened.snapshot(observing: false).commands.first { $0.id == dispatch.attempt.id }?.submissionStarted == false)
                await reopened.close()
            } catch { await f.workspace.close(); throw error }
        }
    }
    @Test(arguments: [WorkflowWorkspaceCheckpoint.afterManualInputIntent, .afterManualInputArtifacts, .afterManualInputReady])
    func planReviewInterruptionRetainsPurposeAndDoesNotRegenerateOnRead(checkpoint: WorkflowWorkspaceCheckpoint) async throws {
        let step = WorkflowStep(role: .review, allowedPaths: ["src"], validationIDs: ["test"])
        let f = try await ManualResourceFixture.make(steps: [step], checkpoint: { if $0 == checkpoint { throw WorkflowError.conflict } })
        defer { f.base.git.remove() }
        _ = try await f.workspace.prepareManualExecutionResources(f.request.workflowID, expectedRevision: f.revision, documentContracts: [])
        let dispatch = try await reserve(f, step: step)
        await #expect(throws: WorkflowError.conflict) {
            try await f.workspace.prepareManualReviewInput(dispatch, expectedRevision: revision(f), prompt: "원래 계획 검토", purpose: .plan)
        }
        let saved = try #require(try await f.workspace.manualInputPreparation(dispatch))
        #expect(saved.reviewPurpose == .plan && (saved.input != nil) == (checkpoint == .afterManualInputReady))
        await f.workspace.close()
        let reopened = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.base.storage, syntheticConfiguration: f.base.config))
        do {
            #expect(try await reopened.manualInputPreparation(dispatch) == saved)
            let record = try #require(try await reopened.snapshot(observing: false).workflows.first { $0.id == f.request.workflowID })
            await #expect(throws: (any Error).self) {
                try await reopened.prepareManualReviewInput(dispatch, expectedRevision: record.revision, prompt: saved.prompt, purpose: .candidate)
            }
            let continued = try await reopened.prepareManualReviewInput(dispatch, expectedRevision: record.revision, prompt: saved.prompt, purpose: .plan)
            #expect(continued.input != nil && continued.reviewPurpose == .plan)
            await #expect(throws: (any Error).self) { try await reopened.submitManualMeasurement(#require(continued.input)) }
            #expect(try await reopened.snapshot(observing: false).commands.allSatisfy { !$0.submissionStarted })
            let file = f.base.storage.appendingPathComponent("Workflows/v1/artifacts/plan-review-preparation-\(dispatch.attempt.id).json")
            let moved = file.appendingPathExtension("saved")
            try FileManager.default.moveItem(at: file, to: moved)
            await #expect(throws: (any Error).self) { try await reopened.manualInputPreparation(dispatch) }
            #expect(!FileManager.default.fileExists(atPath: file.path))
            try FileManager.default.moveItem(at: moved, to: file)
            await reopened.close()
        } catch { await reopened.close(); throw error }
    }

    @Test func planReviewSubmissionIsReadOnlyAndDoesNotGrantProducerFinalizationOrAdvance() async throws {
        let step = WorkflowStep(role: .review, allowedPaths: ["src"], validationIDs: ["test"])
        let code = WorkflowStep(role: .implementation, dependencies: [step.id], allowedPaths: ["src"], validationIDs: ["test"])
        let f = try await ManualResourceFixture.make(steps: [step, code]); defer { f.base.git.remove() }
        try await f.base.grant {
            do {
                _ = try await f.workspace.prepareManualExecutionResources(f.request.workflowID, expectedRevision: f.revision, documentContracts: [])
                let dispatch = try await reserve(f, step: step)
                let prepared = try await f.workspace.prepareManualReviewInput(dispatch, expectedRevision: revision(f), prompt: "계획 검토만 수행", purpose: .plan)
                let input = try #require(prepared.input)
                try await f.workspace.submitManualMeasurement(input)
                try await wait(f, dispatch: dispatch)
                await #expect(throws: (any Error).self) {
                    try await f.workspace.finalizeManualExecutionInput(dispatch, expectedRevision: revision(f))
                }
                await #expect(throws: (any Error).self) { try await f.workspace.submitManualMeasurement(input) }
                let snapshot = try await f.workspace.snapshot(observing: false)
                #expect(snapshot.commands.count == 1 && snapshot.commands[0].evidence?.decision == .terminationObserved)
                #expect(snapshot.workflows.first { $0.id == f.request.workflowID }?.execution?.results.isEmpty == true)
                let envelope = try await f.workspace.manualMeasurementEnvelope(studyID: #require(dispatch.manualMeasurement).studyID, trialID: f.trial.id)
                #expect(envelope.calls.count == 1 && envelope.calls[0].startConfirmed && envelope.calls[0].provider == .claude)
                #expect(!envelope.calls[0].finalBoundary && envelope.calls[0].reasons.contains(.missingUsage))
                let response = try RuntimeStoragePolicy.read(WorkflowProviderResponse.self,
                    at: f.base.storage.appendingPathComponent("Workflows/v1/runtimes/\(dispatch.attempt.id)/provider-response.json"))
                let review = try WorkflowClaudeReviewer.decodeSynthetic(response.stdout, expected: #require(input.reviewBinding),
                    expectedSessionID: dispatch.attempt.id.uuidString)
                #expect(response.exitCode == 0 && review.result.verdict == .accept)
                #expect(try await f.base.git.git(["status", "--porcelain"]).isEmpty)
                await f.workspace.close()
                let reopened = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.base.storage, syntheticConfiguration: f.base.config))
                #expect(try await reopened.manualInputPreparation(dispatch) == prepared)
                #expect(try await reopened.manualMeasurementEnvelope(studyID: #require(dispatch.manualMeasurement).studyID, trialID: f.trial.id) == envelope)
                await reopened.close()
            } catch { await f.workspace.close(); throw error }
        }
    }

    @Test func missingProducerAndOversizePlanInputFailBeforeSavingIntent() async throws {
        let step = WorkflowStep(role: .review, allowedPaths: ["src"], validationIDs: ["test"])
        let code = WorkflowStep(role: .implementation, dependencies: [step.id], allowedPaths: ["src"], validationIDs: ["test"])
        let f = try await ManualResourceFixture.make(steps: [step, code]); defer { f.base.git.remove() }
        do {
            _ = try await f.workspace.prepareManualExecutionResources(f.request.workflowID, expectedRevision: f.revision, documentContracts: [])
            let dispatch = try await reserve(f, step: step)
            for purpose in [WorkflowManualReviewPurpose.plan, .candidate] {
                await #expect(throws: (any Error).self) {
                    try await f.workspace.prepareManualReviewInput(dispatch, expectedRevision: revision(f),
                        prompt: purpose == .plan ? String(repeating: "a", count: 32_000) : "전체 후보", purpose: purpose)
                }
                #expect(try await f.workspace.manualInputPreparation(dispatch) == nil)
            }
            await #expect(throws: (any Error).self) {
                try await f.workspace.prepareManualExecutionInput(dispatch, expectedRevision: revision(f), prompt: "종류 없는 검토")
            }
            await f.workspace.close()
        } catch { await f.workspace.close(); throw error }
    }
    @Test func frontPlanReviewDoesNotRequireFutureProducersOrCreateCandidate() async throws {
        let review = WorkflowStep(role: .review, allowedPaths: ["src"], validationIDs: ["test"])
        let code = WorkflowStep(role: .implementation, dependencies: [review.id], allowedPaths: ["src"], validationIDs: ["test"])
        let f = try await ManualResourceFixture.make(steps: [review, code]); defer { f.base.git.remove() }
        do {
            let resources = try await f.workspace.prepareManualExecutionResources(f.request.workflowID, expectedRevision: f.revision, documentContracts: [])
            let dispatch = try await reserve(f, step: review), before = try await f.workspace.snapshot(observing: false)
            let prompt = "  계획의 의존성과 실패 복구를 검토하세요.\n근거 없는 완성을 추정하지 마세요.  "
            let saved = try await f.workspace.prepareManualReviewInput(dispatch, expectedRevision: revision(f), prompt: prompt, purpose: .plan)
            let input = try #require(saved.input), binding = try #require(input.reviewBinding)
            #expect(binding.candidateOID == nil && binding.targetExpectedOID == nil && binding.baseOID == resources.scope.baseOID)
            #expect(input.candidatePreparation == nil && input.artifactPreparation == nil)
            #expect(input.context.manifest.instructions == resources.scope.instructions)
            #expect(input.context.inputs.first { $0.id == "manual-prompt" }?.text == prompt)
            #expect(try WorkflowManualExecutionInput.decode(input.encoded()) == input)
            #expect(try await f.workspace.manualInputPreparation(dispatch) == saved)
            #expect(try await f.workspace.snapshot(observing: false).commands == before.commands)
            let root = f.base.storage.appendingPathComponent("Workflows/v1/artifacts")
            #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("candidate-selection-\(dispatch.attempt.id).json").path))
            await #expect(throws: (any Error).self) {
                try await f.workspace.prepareManualReviewInput(dispatch, expectedRevision: revision(f), prompt: prompt, purpose: .candidate)
            }
            await f.workspace.close()
            let reopened = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.base.storage, syntheticConfiguration: f.base.config))
            #expect(try await reopened.manualInputPreparation(dispatch) == saved)
            await reopened.close()
        } catch { await f.workspace.close(); throw error }
    }

    @Test func candidatePromptPreservesSelectionAndDirectoryScopeThroughSubmission() async throws {
        let code = WorkflowStep(role: .implementation, allowedPaths: ["src"], validationIDs: ["test"])
        let review = WorkflowStep(role: .review, dependencies: [code.id], allowedPaths: ["src"], validationIDs: ["test"])
        let f = try await ManualResourceFixture.make(steps: [code, review]); defer { f.base.git.remove() }
        try await f.base.grant {
            do {
                _ = try await f.workspace.prepareManualExecutionResources(f.request.workflowID, expectedRevision: f.revision, documentContracts: [])
                let producer = try await reserve(f, step: code)
                let produced = try #require(try await f.workspace.prepareManualExecutionInput(producer, expectedRevision: revision(f), prompt: "합성 결과 작성").input)
                try await CommandExecutionPolicy.$allowedTestExecutables.withValue(CommandExecutionPolicy.allowedTestExecutables.union([produced.registration.executable.path])) {
                    try await f.workspace.submitManualMeasurement(produced)
                }
                try await wait(f, dispatch: producer)
                let result = try await f.workspace.finalizeManualExecutionInput(producer, expectedRevision: revision(f))
                let dispatch = try await reserve(f, step: review, inputs: [#require(result.artifact).id])
                await #expect(throws: (any Error).self) {
                    try await f.workspace.prepareManualReviewInput(dispatch, expectedRevision: revision(f), prompt: "구현을 계획으로", purpose: .plan)
                }
                #expect(try await f.workspace.manualInputPreparation(dispatch) == nil)
                let saved = try await f.workspace.prepareManualReviewInput(dispatch, expectedRevision: revision(f), prompt: "전체 후보 검토", purpose: .candidate)
                let input = try #require(saved.input), candidate = try #require(input.candidatePreparation)
                #expect(candidate.candidateValidations?.count == 1 && candidate.candidateSelection != nil)
                #expect(input.context.inputs.contains { $0.id.hasPrefix("git-diff-") && $0.text.contains("synthetic result") })
                #expect(input.context.inputs.first { $0.id == "manual-prompt" }?.text == saved.prompt)
                #expect(try await f.workspace.prepareManualReviewInput(dispatch, expectedRevision: revision(f), prompt: saved.prompt, purpose: .candidate) == saved)
                let progress = f.base.storage.appendingPathComponent("Workflows/v1/finalization/candidate-\(dispatch.attempt.id).json")
                let moved = progress.appendingPathExtension("saved")
                try FileManager.default.moveItem(at: progress, to: moved)
                await #expect(throws: (any Error).self) { try await f.workspace.manualInputPreparation(dispatch) }
                await #expect(throws: (any Error).self) { try await f.workspace.submitManualMeasurement(input) }
                #expect(!FileManager.default.fileExists(atPath: progress.path))
                try FileManager.default.moveItem(at: moved, to: progress)
                try await f.workspace.submitManualMeasurement(input)
                try await wait(f, dispatch: dispatch)
                let detail = try await f.workspace.inspect(f.request.workflowID)
                #expect(detail.reviews.contains { $0.dispatch == dispatch && $0.request?.review.result.binding == input.reviewBinding })
                #expect(detail.workflow.execution?.results.count == 1)
                let request = try #require(detail.reviews.first { $0.dispatch == dispatch }?.request)
                try await f.workspace.decide(request, id: UUID(), action: .approve, dispositions: [], reason: "원래 후보와 검증을 확인")
                #expect(try await f.workspace.snapshot(observing: false).commands.count == 2)
                #expect(try await f.workspace.snapshot(observing: false).workflows.first { $0.id == f.request.workflowID }?.execution?.results.count == 2)
                await f.workspace.close()
            } catch { await f.workspace.close(); throw error }
        }
    }

    private func revision(_ f: ManualResourceFixture) async throws -> UInt64 {
        try #require(try await f.workspace.snapshot(observing: false).workflows.first { $0.id == f.request.workflowID }).revision
    }
    private func produceAndReserveReview(_ f: ManualResourceFixture, code: WorkflowStep, review: WorkflowStep) async throws -> WorkflowDispatch {
        _ = try await f.workspace.prepareManualExecutionResources(f.request.workflowID, expectedRevision: f.revision, documentContracts: [])
        let producer = try await reserve(f, step: code)
        let input = try #require(try await f.workspace.prepareManualExecutionInput(producer, expectedRevision: revision(f), prompt: "검토할 합성 산출물 작성").input)
        try await CommandExecutionPolicy.$allowedTestExecutables.withValue(CommandExecutionPolicy.allowedTestExecutables.union([input.registration.executable.path])) {
            try await f.workspace.submitManualMeasurement(input)
        }
        try await wait(f, dispatch: producer)
        let result = try await f.workspace.finalizeManualExecutionInput(producer, expectedRevision: revision(f))
        return try await reserve(f, step: review, inputs: [#require(result.artifact).id])
    }
    private func reserve(_ f: ManualResourceFixture, step: WorkflowStep, inputs: [UUID] = []) async throws -> WorkflowDispatch {
        let study = try #require(try await f.workspace.measurementStudies().first)
        return try await f.workspace.reserveManualMeasurement(studyID: study.id, trialID: f.trial.id, stepID: step.id,
            inputArtifactIDs: inputs, callID: UUID(), expectedRevision: revision(f))
    }
    private func wait(_ f: ManualResourceFixture, dispatch: WorkflowDispatch) async throws {
        let deadline = ContinuousClock.now.advanced(by: .seconds(8))
        while ContinuousClock.now < deadline {
            if try await f.workspace.snapshot(observing: false).commands.first(where: { $0.id == dispatch.attempt.id })?.holdsProviderSlot == false { return }
            try await Task.sleep(for: .milliseconds(20))
        }
        throw WorkflowArtifactError.incomplete
    }
}

private final class ManualReviewInputFault: @unchecked Sendable {
    private let lock = NSLock()
    private var armed = false
    var shouldFail: Bool { lock.withLock { armed } }
    func arm() { lock.withLock { armed = true } }
}
