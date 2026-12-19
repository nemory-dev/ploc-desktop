import Foundation
import PlocCore
import Testing
@testable import PlocRuntime

@Suite(.serialized) struct WorkflowManualPlanDecisionTests {
    @Test(arguments: [true, false])
    func explicitPlanChoiceControlsDependencyWithoutCandidateOrAutomaticDispatch(approve: Bool) async throws {
        let review = WorkflowStep(role: .review, allowedPaths: ["src"], validationIDs: ["test"])
        let code = WorkflowStep(role: .implementation, dependencies: [review.id], allowedPaths: ["src"], validationIDs: ["test"])
        let f = try await ManualResourceFixture.make(steps: [review, code]); defer { f.base.git.remove() }
        try await f.base.grant {
            do {
                let dispatch = try await submitReview(f, step: review)
                let detail = try await f.workspace.inspect(f.request.workflowID)
                let request = try #require(detail.reviews.first { $0.dispatch == dispatch }?.request)
                #expect(request.review.result.binding.candidateOID == nil && request.blockers.isEmpty)
                #expect(detail.workflow.execution?.results.isEmpty == true)
                await #expect(throws: (any Error).self) { try await reserve(f, step: code, inputs: [dispatch.attempt.id]) }
                let choiceID = UUID()
                try await f.workspace.decide(request, id: choiceID, action: approve ? .approve : .requestChanges,
                    dispositions: [], reason: "계획 근거를 확인한 사람의 결정")
                let decided = try await f.workspace.inspect(f.request.workflowID)
                let decision = try #require(decided.reviews.first { $0.dispatch == dispatch }?.recovery?.decision)
                #expect(decision.id == choiceID && decision.result.validations.isEmpty)
                #expect(decided.reviews.first?.planPreparation?.manualPrompt == "계획 의존성과 실패 복구 검토")
                #expect(decided.reviews.first?.preservedPlanReview == request.review)
                #expect(decided.workflow.attempts.last?.outcome == (approve ? .succeeded : .failed))
                #expect(try await f.workspace.snapshot(observing: false).commands.count == 1)
                if approve {
                    let artifact = try #require(decision.result.artifact)
                    let producer = try await reserve(f, step: code, inputs: [artifact.id])
                    let input = try #require(try await f.workspace.prepareManualExecutionInput(producer,
                        expectedRevision: revision(f), prompt: "승인된 계획 근거로 구현").input)
                    #expect(input.context.manifest.artifacts.contains(artifact))
                    #expect(input.context.inputs.contains { $0.id == "plan-review-\(artifact.id)" && $0.text.contains("계획 근거를 확인한 사람의 결정") })
                    #expect(try await f.workspace.snapshot(observing: false).commands.count == 2)
                    #expect(try await f.workspace.snapshot(observing: false).commands.first { $0.id == producer.attempt.id }?.submissionStarted == false)
                } else {
                    await #expect(throws: (any Error).self) { try await reserve(f, step: code, inputs: [dispatch.attempt.id]) }
                }
                await f.workspace.close()
                let reopened = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.base.storage, syntheticConfiguration: f.base.config))
                let restored = try await reopened.inspect(f.request.workflowID)
                #expect(restored.reviews.first { $0.dispatch == dispatch }?.recovery?.decision == decision)
                #expect(restored.reviews.first { $0.dispatch == dispatch }?.recovery?.applied == true)
                await reopened.close()
            } catch { await f.workspace.close(); throw error }
        }
    }

    func submitReview(_ f: ManualResourceFixture, step: WorkflowStep) async throws -> WorkflowDispatch {
        _ = try await f.workspace.prepareManualExecutionResources(f.request.workflowID, expectedRevision: f.revision, documentContracts: [])
        let dispatch = try await reserve(f, step: step)
        let input = try #require(try await f.workspace.prepareManualReviewInput(dispatch, expectedRevision: revision(f),
            prompt: "계획 의존성과 실패 복구 검토", purpose: .plan).input)
        let staged = try await f.workspace.inspect(f.request.workflowID)
        #expect(staged.reviews.first?.purpose == .plan && staged.reviews.first?.request == nil)
        #expect(staged.reviews.first?.planPreparation == input.planReviewPreparation)
        try await f.workspace.submitManualMeasurement(input)
        let deadline = ContinuousClock.now.advanced(by: .seconds(8))
        while ContinuousClock.now < deadline {
            if try await f.workspace.snapshot(observing: false).commands.first(where: { $0.id == dispatch.attempt.id })?.holdsProviderSlot == false { return dispatch }
            try await Task.sleep(for: .milliseconds(20))
        }
        throw WorkflowArtifactError.incomplete
    }
    func revision(_ f: ManualResourceFixture) async throws -> UInt64 {
        try #require(try await f.workspace.snapshot(observing: false).workflows.first { $0.id == f.request.workflowID }).revision
    }
    func reserve(_ f: ManualResourceFixture, step: WorkflowStep, inputs: [UUID] = []) async throws -> WorkflowDispatch {
        let study = try #require(try await f.workspace.measurementStudies().first)
        return try await f.workspace.reserveManualMeasurement(studyID: study.id, trialID: f.trial.id, stepID: step.id,
            inputArtifactIDs: inputs, callID: UUID(), expectedRevision: revision(f))
    }
}

private struct ManualPlanDecisionRuntimeFixture {
    let store: WorkflowStore
    let runtime: WorkflowRuntimeBinding
    let coordinator: WorkflowCoordinator
    let bridge: WorkflowArtifactBridge
    func router(_ checkpoint: @escaping @Sendable (WorkflowReviewDecisionCheckpoint) async throws -> Void = { _ in }) -> WorkflowReviewRouter {
        .init(store: store, bridge: bridge, runtime: runtime, coordinator: coordinator, checkpoint: checkpoint)
    }
    func close() async { await runtime.shutdown(); store.close() }
    static func open(_ f: ManualResourceFixture) async throws -> Self {
        let store = try WorkflowStore.open(storageDirectory: f.base.storage)
        do {
            let resources = try #require(try WorkflowManualExecutionResources.read(f.request.workflowID, store: store))
            let config = try resources.registration(project: f.base.project, store: store)
            let artifacts = try await WorkflowArtifacts.openSynthetic(project: f.base.project.project, plan: f.request.plan,
                repository: f.base.git.repo, directory: config.artifacts, lockDirectory: config.locks)
            let runner = try WorkflowValidationRunner.openSynthetic(project: f.base.project.project, plan: f.request.plan,
                commands: config.commands, launcher: config.launcher, directory: config.runner, lockDirectory: config.locks, e2eCommand: config.e2eCommand)
            let bridge = WorkflowArtifactBridge(store: store, artifacts: artifacts, runner: runner,
                allowedPaths: config.allowedPaths, instructions: config.instructions, instructionVersion: config.instructionVersion,
                testConfigurationVersion: config.testConfigurationVersion, documentContracts: config.documentContracts)
            let runtime = try WorkflowRuntimeBinding(store: store, artifacts: artifacts, candidateBridge: bridge,
                launch: { _ in throw WorkflowArtifactError.invalidBinding })
            return try .init(store: store, runtime: runtime, coordinator: WorkflowCoordinator(store: store, driver: runtime), bridge: bridge)
        } catch { store.close(); throw error }
    }
}

extension WorkflowManualPlanDecisionTests {
    @Test(arguments: ["intent", "decision", "before", "completed"])
    func interruptedPlanChoiceRequiresExactExplicitContinuation(boundary: String) async throws {
        let step = WorkflowStep(role: .review, allowedPaths: ["src"], validationIDs: ["test"])
        let f = try await ManualResourceFixture.make(steps: [step]); defer { f.base.git.remove() }
        try await f.base.grant {
            let dispatch: WorkflowDispatch
            do { dispatch = try await submitReview(f, step: step); await f.workspace.close() }
            catch { await f.workspace.close(); throw error }
            let runtime = try await ManualPlanDecisionRuntimeFixture.open(f)
            do {
                let request = try #require(try await runtime.router().request(dispatch)), id = UUID()
                let interrupted = runtime.router { checkpoint in
                    switch checkpoint {
                    case .intentSaved where boundary == "intent", .decisionSaved where boundary == "decision",
                         .beforeCompletion where boundary == "before", .completionSaved where boundary == "completed": throw WorkflowError.conflict
                    default: break
                    }
                }
                await #expect(throws: WorkflowError.conflict) {
                    try await interrupted.decide(request, id: id, action: .approve, dispositions: [], reason: "원래 계획 결정")
                }
                let saved = try #require(try await runtime.router().recovery(dispatch))
                #expect(saved.recorded == (boundary != "intent") && saved.applied == (boundary == "completed"))
                #expect(try runtime.store.loadWorkflow(dispatch.workflowID).execution?.results.count == (boundary == "completed" ? 1 : 0))
                await runtime.close()
                let reopened = try await ManualPlanDecisionRuntimeFixture.open(f)
                do {
                    #expect(try await reopened.router().recovery(dispatch)?.decision == saved.decision)
                    let restored = try #require(try await reopened.router().request(dispatch))
                    await #expect(throws: (any Error).self) {
                        try await reopened.router().decide(restored, id: UUID(), action: .requestChanges, dispositions: [], reason: "바뀐 결정")
                    }
                    #expect(try await reopened.router().decide(restored, id: id, action: .approve, dispositions: [], reason: "원래 계획 결정") == saved.decision)
                    #expect(try reopened.store.loadWorkflow(dispatch.workflowID).execution?.results.count == 1)
                    #expect(try reopened.store.commands(workflowID: dispatch.workflowID).count == 1)
                    await reopened.close()
                } catch { await reopened.close(); throw error }
            } catch { await runtime.close(); throw error }
        }
    }

    @Test(arguments: ["invalidate", "preparation", "response", "decision", "intent", "base"])
    func planAdmissionRechecksOriginalEvidenceAndBase(change: String) async throws {
        let step = WorkflowStep(role: .review, allowedPaths: ["src"], validationIDs: ["test"])
        let f = try await ManualResourceFixture.make(steps: [step]); defer { f.base.git.remove() }
        try await f.base.grant {
            let dispatch: WorkflowDispatch
            do { dispatch = try await submitReview(f, step: step); await f.workspace.close() }
            catch { await f.workspace.close(); throw error }
            let runtime = try await ManualPlanDecisionRuntimeFixture.open(f)
            do {
                let request = try #require(try await runtime.router().request(dispatch))
                let interrupted = runtime.router { point in
                    guard case .beforeCompletion = point else { return }
                    if change == "invalidate" {
                        let record = try runtime.store.loadWorkflow(dispatch.workflowID)
                        try runtime.store.updateWorkflow(record.id, expectedRevision: record.revision) { $0.execution?.invalidatedAttemptIDs.insert(dispatch.attempt.id) }
                    } else if change == "base" {
                        try Data("external base edit".utf8).write(to: f.base.git.repo.appendingPathComponent("src/changed.txt"))
                    } else {
                        let file: URL
                        switch change {
                        case "preparation": file = WorkflowManualPlanReviewPreparation.file(dispatch, store: runtime.store)
                        case "response": file = runtime.store.directory.appendingPathComponent("runtimes/\(request.id)/provider-response.json")
                        case "intent": file = request.snapshot.file("review-decision-intent", store: runtime.store)
                        default: file = request.snapshot.file("review-decision", store: runtime.store)
                        }
                        try Data("{}".utf8).write(to: file)
                    }
                }
                await #expect(throws: (any Error).self) {
                    try await interrupted.decide(request, id: UUID(), action: .approve, dispositions: [], reason: "마지막 경계 확인")
                }
                #expect(try runtime.store.loadWorkflow(dispatch.workflowID).execution?.results.isEmpty == true)
                #expect(try runtime.store.commands(workflowID: dispatch.workflowID).count == 1)
                await runtime.close()
            } catch { await runtime.close(); throw error }
        }
    }
}

extension WorkflowManualPlanDecisionTests {
    @Test func missingApprovedExportCannotBeRegeneratedByRepeatingDecision() async throws {
        let step = WorkflowStep(role: .review, allowedPaths: ["src"], validationIDs: ["test"])
        let code = WorkflowStep(role: .implementation, dependencies: [step.id], allowedPaths: ["src"], validationIDs: ["test"])
        let f = try await ManualResourceFixture.make(steps: [step, code]); defer { f.base.git.remove() }
        try await f.base.grant {
            do {
                let dispatch = try await submitReview(f, step: step)
                let request = try #require(try await f.workspace.inspect(f.request.workflowID).reviews.first?.request)
                let id = UUID(), reason = "보존된 승인"
                try await f.workspace.decide(request, id: id, action: .approve, dispositions: [], reason: reason)
                let file = f.base.storage.appendingPathComponent("Workflows/v1/execution/\(f.request.workflowID)/artifacts/plan-review-\(dispatch.attempt.id).json")
                try FileManager.default.moveItem(at: file, to: file.appendingPathExtension("saved"))
                await #expect(throws: (any Error).self) {
                    try await f.workspace.decide(request, id: id, action: .approve, dispositions: [], reason: reason)
                }
                #expect(!FileManager.default.fileExists(atPath: file.path))
                let producer = try await reserve(f, step: code, inputs: [dispatch.attempt.id])
                await #expect(throws: (any Error).self) {
                    try await f.workspace.prepareManualExecutionInput(producer, expectedRevision: revision(f), prompt: "누락된 근거")
                }
                #expect(try await f.workspace.snapshot(observing: false).commands.first { $0.id == producer.attempt.id }?.submissionStarted == false)
                await f.workspace.close()
            } catch { await f.workspace.close(); throw error }
        }
    }
}

extension WorkflowManualPlanDecisionTests {
    @Test func planApprovalFeedsOneProducerThenIndependentWholeCandidateGate() async throws {
        let front = WorkflowStep(role: .review, allowedPaths: ["src"], validationIDs: ["test"])
        let code = WorkflowStep(role: .implementation, dependencies: [front.id], allowedPaths: ["src"], validationIDs: ["test"])
        let final = WorkflowStep(role: .review, dependencies: [code.id], allowedPaths: ["src"], validationIDs: ["test"])
        let f = try await ManualResourceFixture.make(steps: [front, code, final]); defer { f.base.git.remove() }
        try await f.base.grant {
            do {
                let frontDispatch = try await submitReview(f, step: front)
                let request = try #require(try await f.workspace.inspect(f.request.workflowID).reviews.first?.request)
                #expect(request.purpose == .plan)
                await #expect(throws: (any Error).self) { try await f.workspace.changes(frontDispatch) }
                try await f.workspace.decide(request, id: UUID(), action: .approve, dispositions: [], reason: "앞쪽 계획만 승인")
                let producer = try await reserve(f, step: code, inputs: [frontDispatch.attempt.id])
                let input = try #require(try await f.workspace.prepareManualExecutionInput(producer, expectedRevision: revision(f), prompt: "계획에 따라 구현").input)
                let selected = try #require(input.context.inputs.first { $0.id == "plan-review-\(frontDispatch.attempt.id)" })
                #expect(selected.text.contains("앞쪽 계획만 승인") && !selected.text.contains("provider-response.json"))
                try await CommandExecutionPolicy.$allowedTestExecutables.withValue(CommandExecutionPolicy.allowedTestExecutables.union([input.registration.executable.path])) {
                    try await f.workspace.submitManualMeasurement(input)
                }
                try await waitForTermination(f, dispatch: producer)
                let result = try await f.workspace.finalizeManualExecutionInput(producer, expectedRevision: revision(f))
                #expect(result.planReview == nil && result.validations.count == 1)
                let candidate = try await reserve(f, step: final, inputs: [#require(result.artifact).id])
                let prepared = try #require(try await f.workspace.prepareManualReviewInput(candidate, expectedRevision: revision(f), prompt: "전체 후보 검토", purpose: .candidate).input)
                #expect(prepared.candidatePreparation?.candidate.artifactIDs == [producer.attempt.id])
                #expect(prepared.candidatePreparation?.candidateValidations?.count == 1 && prepared.planReviewPreparation == nil)
                try await f.workspace.submitManualMeasurement(prepared)
                try await waitForTermination(f, dispatch: candidate)
                let review = try #require(try await f.workspace.inspect(f.request.workflowID).reviews.first { $0.dispatch == candidate }?.request)
                #expect(review.purpose == .candidate && review.blockers.isEmpty)
                try await f.workspace.decide(review, id: UUID(), action: .approve, dispositions: [], reason: "후보 검증 확인")
                let snapshot = try await f.workspace.snapshot(observing: false)
                #expect(snapshot.commands.count == 3)
                let record = try #require(snapshot.workflows.first { $0.id == f.request.workflowID })
                #expect(record.execution?.results.count == 3)
                #expect(record.execution?.results.first { $0.attemptID == candidate.attempt.id }?.planReview == nil)
                #expect(try await f.base.git.git(["status", "--porcelain"]).isEmpty)
                await f.workspace.close()
            } catch { await f.workspace.close(); throw error }
        }
    }
    private func waitForTermination(_ f: ManualResourceFixture, dispatch: WorkflowDispatch) async throws {
        let deadline = ContinuousClock.now.advanced(by: .seconds(8))
        while ContinuousClock.now < deadline {
            if try await f.workspace.snapshot(observing: false).commands.first(where: { $0.id == dispatch.attempt.id })?.holdsProviderSlot == false { return }
            try await Task.sleep(for: .milliseconds(20))
        }
        throw WorkflowArtifactError.incomplete
    }
}

extension WorkflowManualPlanDecisionTests {
    @Test func twoApprovedPlanDependenciesKeepDistinctRequiredExports() async throws {
        let a = WorkflowStep(role: .review, allowedPaths: ["src"], validationIDs: ["test"])
        let b = WorkflowStep(role: .review, allowedPaths: ["src"], validationIDs: ["test"])
        let code = WorkflowStep(role: .implementation, dependencies: [a.id, b.id], allowedPaths: ["src"], validationIDs: ["test"])
        let f = try await ManualResourceFixture.make(steps: [a, b, code]); defer { f.base.git.remove() }
        try await f.base.grant {
            do {
                let first = try await submitReview(f, step: a)
                let request = try #require(try await f.workspace.inspect(f.request.workflowID).reviews.first?.request)
                try await f.workspace.decide(request, id: UUID(), action: .approve, dispositions: [], reason: "첫 계획 확인")
                let second = try await reserve(f, step: b)
                let input = try #require(try await f.workspace.prepareManualReviewInput(second, expectedRevision: revision(f), prompt: "두 번째 계획 확인", purpose: .plan).input)
                try await f.workspace.submitManualMeasurement(input)
                try await waitForTermination(f, dispatch: second)
                let next = try #require(try await f.workspace.inspect(f.request.workflowID).reviews.first { $0.dispatch == second }?.request)
                try await f.workspace.decide(next, id: UUID(), action: .approve, dispositions: [], reason: "두 번째 계획 승인")
                let producer = try await reserve(f, step: code, inputs: [first.attempt.id, second.attempt.id].sorted { $0.uuidString < $1.uuidString })
                let prepared = try #require(try await f.workspace.prepareManualExecutionInput(producer, expectedRevision: revision(f), prompt: "두 계획을 반영").input)
                #expect(prepared.context.manifest.artifacts.count == 2)
                #expect(prepared.context.inputs.filter { $0.id.hasPrefix("plan-review-") && !$0.id.hasPrefix("plan-review-code-") }.count == 2)
                #expect(Set(prepared.context.inputs.map(\.id)).count == prepared.context.inputs.count)
                await f.workspace.close()
            } catch { await f.workspace.close(); throw error }
        }
    }

    @Test func forgedPlanResponseAndCancellationCannotCompleteDecision() async throws {
        let step = WorkflowStep(role: .review, allowedPaths: ["src"], validationIDs: ["test"])
        let f = try await ManualResourceFixture.make(steps: [step]); defer { f.base.git.remove() }
        try await f.base.grant {
            let dispatch: WorkflowDispatch
            do { dispatch = try await submitReview(f, step: step); await f.workspace.close() }
            catch { await f.workspace.close(); throw error }
            let runtime = try await ManualPlanDecisionRuntimeFixture.open(f)
            do {
                let request = try #require(try await runtime.router().request(dispatch))
                let forged = WorkflowCandidateReviewRequest(review: .init(result: request.review.result, sessionID: "foreign",
                    effectiveModel: nil, rawDigest: request.review.rawDigest, source: .synthetic), blockers: [], snapshot: request.snapshot)
                await #expect(throws: (any Error).self) {
                    try await runtime.router().decide(forged, id: UUID(), action: .approve, dispositions: [], reason: "다른 응답")
                }
                let cancelled = runtime.router { point in
                    if case .beforeCompletion = point { withUnsafeCurrentTask { $0?.cancel() } }
                }
                let task = Task { try await cancelled.decide(request, id: UUID(), action: .approve, dispositions: [], reason: "취소할 결정") }
                await #expect(throws: CancellationError.self) { try await task.value }
                #expect(try runtime.store.loadWorkflow(dispatch.workflowID).execution?.results.isEmpty == true)
                #expect(try await runtime.router().recovery(dispatch)?.applied == false)
                await runtime.close()
            } catch { await runtime.close(); throw error }
        }
    }
}

extension WorkflowManualPlanDecisionTests {
    @Test func approvedPlanRetainsCodeInputAndMissingRefBlocksExport() async throws {
        let step = WorkflowStep(role: .review, allowedPaths: ["src"], validationIDs: ["test"])
        let code = WorkflowStep(role: .implementation, dependencies: [step.id], allowedPaths: ["src"], validationIDs: ["test"])
        let f = try await ManualResourceFixture.make(steps: [step, code]); defer { f.base.git.remove() }
        try await f.base.grant {
            do {
                let dispatch = try await submitReview(f, step: step)
                let request = try #require(try await f.workspace.inspect(f.request.workflowID).reviews.first?.request)
                try await f.workspace.decide(request, id: UUID(), action: .approve, dispositions: [], reason: "원래 코드 입력 보존")
                let ref = "refs/ploc/workflow/\(dispatch.workflowID)/plan-reviews/\(dispatch.attempt.id)"
                #expect(try await f.base.git.git(["rev-parse", "--verify", ref]) == f.trial.baseOID)
                try await f.base.git.git(["update-ref", "-d", ref])
                let producer = try await reserve(f, step: code, inputs: [dispatch.attempt.id])
                await #expect(throws: (any Error).self) {
                    try await f.workspace.prepareManualExecutionInput(producer, expectedRevision: revision(f), prompt: "누락된 입력 참조")
                }
                #expect(try await f.base.git.git(["for-each-ref", "--format=%(refname)", ref]).isEmpty)
                #expect(try await f.workspace.snapshot(observing: false).commands.first { $0.id == producer.attempt.id }?.submissionStarted == false)
                await f.workspace.close()
            } catch { await f.workspace.close(); throw error }
        }
    }
}
