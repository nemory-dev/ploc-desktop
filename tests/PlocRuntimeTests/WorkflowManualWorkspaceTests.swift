import Foundation
import PlocCore
import Testing
@testable import PlocRuntime

@Suite(.serialized) struct WorkflowManualWorkspaceTests {
    @Test(arguments: [false, true])
    func manualCandidateEvaluationRefinementRetrospectiveAndSettlement(refine: Bool) async throws {
        let f = try await ManualWorkspaceFixture.make(); defer { f.remove() }
        try await f.grant {
            let workspace = try f.workspace()
            var stage = "수동 시작"
            do {
                _ = try await workspace.performMeasurementCommand(.init(studyID: f.study.id, expectedRevision: 0, action: .start(blockID: f.trial.blockID)))
                try await workspace.beginManualMeasurement(studyID: f.study.id, trialID: f.trial.id, planID: f.git.plan.id, expectedRevision: 0)
                let first = try await f.produce(workspace, index: 0, inputs: [])
                stage = "의존 산출물"
                await #expect(throws: WorkflowError.invalidReference) { try await f.reserve(workspace, index: 1, inputs: []) }
                var second = try await f.produce(workspace, index: 1, inputs: [first.id])
                stage = "후보 검토"
                var review = try await f.review(workspace, inputs: [second.id])
                if refine {
                    stage = "명시 보완"
                    try await workspace.decide(review.request, id: UUID(), action: .requestChanges, dispositions: [], reason: "b.txt 보완")
                    let preview = try await workspace.changes(review.dispatch)
                    try await workspace.refineChanges(preview, artifactID: second.id, instruction: "선택한 b.txt를 보완")
                    try await workspace.resume(f.git.plan.workflowID, revision: f.store.loadWorkflow(f.git.plan.workflowID).revision)
                    #expect(try f.store.commands(workflowID: f.git.plan.workflowID).count == 3)
                    await #expect(throws: WorkflowError.invalidReference) { try await f.reserve(workspace, index: 1, inputs: [first.id]) }
                    second = try await f.produce(workspace, index: 1, inputs: [second.id])
                    review = try await f.review(workspace, inputs: [second.id])
                    #expect(review.preparation.candidate.commitOID != preview.candidate.commitOID)
                }
                stage = "고정 평가와 사람 수용"
                #expect(try await workspace.measurementDataset(studyID: f.study.id).observations.first { $0.trialID == f.trial.id }?.outcome != .accepted)
                let target = WorkflowCandidateValidationTarget(candidate: review.preparation.candidate,
                    stepID: review.dispatch.attempt.stepID, attemptID: review.dispatch.attempt.id)
                let assessmentCommand = WorkflowStudyCommand(studyID: f.study.id, expectedRevision: 1,
                    action: .assess(trialID: f.trial.id, target: target, criteria: [true], acceptsResult: true))
                let assessed = try await workspace.performMeasurementCommand(assessmentCommand)
                #expect(try assessmentCommand.isRecorded(in: assessed))
                #expect(assessed.recordedAssessment(for: f.trial.id)?.target == target)
                let evaluationCommand = WorkflowStudyCommand(studyID: f.study.id, expectedRevision: assessed.revision,
                    action: .evaluate(trialID: f.trial.id, resultIDs: try #require(review.preparation.candidateValidations).map(\.id)))
                let evaluated = try await workspace.performMeasurementCommand(evaluationCommand)
                #expect(try evaluationCommand.isRecorded(in: evaluated))
                #expect(try await workspace.performMeasurementCommand(evaluationCommand) == evaluated)
                try await workspace.decide(review.request, id: UUID(), action: .approve, dispositions: [], reason: "원래 후보와 고정 검증 확인")
                let before = try await workspace.measurementDataset(studyID: f.study.id)
                #expect(before.observations.first { $0.trialID == f.trial.id }?.outcome == .accepted)
                #expect(before.observations.first { $0.trialID == f.trial.id }?.isSettled == false)
                stage = "합성 반영과 E2E"
                let merged = try await workspace.applyChanges(workspace.changes(review.dispatch))
                let e2e = try await workspace.runE2E(merged)
                try #require(e2e.state == .passed)
                let evaluationCandidates = try await workspace.measurementCandidates(studyID: f.study.id, trialID: f.trial.id)
                #expect(evaluationCandidates.contains { $0.target == target && $0.validations.map(\.id) == review.preparation.candidateValidations?.map(\.id) })
                stage = "완료 회고"
                // The existing large retrospective packet limit remains separate. Keep the
                // original workflow, merge and E2E evidence, as in the automatic settlement fixture.
                let source = try f.store.retrospectiveSource(f.git.plan.workflowID), completed = source.workflow
                let record = WorkflowRetrospectiveRecord(capture: .init(workflowID: completed.id, expectedRevision: completed.revision),
                    projectID: completed.projectID, goal: completed.goal, workflowState: completed.state, capturedAt: Date(), sourceDigest: try source.digest,
                    evidence: [try .init(id: "workflow:\(completed.id)", kind: .result, sourceIDs: [completed.id.uuidString], title: "원래 결과", value: completed),
                        try .init(id: "e2e:\(merged.intent.id)", kind: .validation, sourceIDs: [completed.id.uuidString], title: "E2E", value: e2e),
                        try .init(id: "merge:\(merged.intent.id)", kind: .result, sourceIDs: [completed.id.uuidString], title: "반영", value: MergeEvidence(merged))], issues: [])
                _ = try f.store.saveRetrospective(record, source: source)
                let call = try await workspace.generateRetrospective(.init(record: record))
                try #require(call.resolution?.outcome == .completed)
                try #require(try await workspace.archives().count == 1)
                stage = "전체 호출 import와 정산"
                let envelope = try await workspace.manualMeasurementEnvelope(studyID: f.study.id, trialID: f.trial.id)
                #expect(envelope.calls.count == (refine ? 6 : 4))
                #expect(envelope.calls.filter { $0.role == .retrospective }.count == 1)
                let missing = WorkflowManualUsageEnvelope(version: envelope.version, studyID: envelope.studyID, trialID: envelope.trialID,
                    workflowID: envelope.workflowID, projectID: envelope.projectID, source: envelope.source,
                    calls: envelope.calls.filter { $0.role != .retrospective })
                await #expect(throws: WorkflowError.invalidReference) {
                    try await workspace.importManualMeasurementUsage(missing.encoded(), studyID: f.study.id, trialID: f.trial.id,
                        requestID: UUID(), expectedRevision: 3)
                }
                let inputCommand = try WorkflowStudyCommand(studyID: f.study.id, expectedRevision: 3,
                    action: .importUsage(trialID: f.trial.id, bytes: envelope.encoded()))
                let imported = try await workspace.performMeasurementCommand(inputCommand)
                #expect(try inputCommand.isRecorded(in: imported))
                #expect(imported.recordedManualUsage(for: f.trial.id)?.matchesOriginalCollector == true)
                let manual = try envelope.forManualEntry()
                #expect(manual.source == .manual && manual.calls == envelope.calls)
                let settlementCommand = WorkflowStudyCommand(studyID: f.study.id, expectedRevision: 4,
                    action: .settle(trialID: f.trial.id, externalCalls: .registeredOnly))
                let settled = try await workspace.performMeasurementCommand(settlementCommand)
                #expect(try settlementCommand.isRecorded(in: settled))
                #expect(try await workspace.performMeasurementCommand(settlementCommand) == settled)
                let data = try await workspace.measurementDataset(studyID: f.study.id)
                let observation = try #require(data.observations.first { $0.trialID == f.trial.id })
                #expect(observation.isSettled && observation.outcome == .accepted)
                #expect(observation.usage.allSatisfy { $0.ledgerComplete && $0.configurationDigest == nil })
                #expect(observation.usage.first { $0.provider == .codex }?.inputTokens == (refine ? 420 : 320))
                #expect(observation.usage.first { $0.provider == .claude }?.inputTokens == (refine ? 200 : 100))
                let package = try WorkflowMeasurementExport.make(data)
                let bytes = package.files.values.map { String(decoding: $0, as: UTF8.self) }.joined()
                #expect(!bytes.contains(f.git.root.path) && !bytes.contains(f.trial.id.uuidString))
                #expect(try f.store.loadWorkflow(completed.id) == completed)
                await workspace.close()
                stage = "재개방"
                let reopened = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.storage, syntheticConfiguration: f.config))
                do {
                    #expect(try await reopened.measurementDataset(studyID: f.study.id) == data)
                    #expect(try await reopened.manualMeasurementEnvelope(studyID: f.study.id, trialID: f.trial.id) == envelope)
                    #expect(try await reopened.snapshot(observing: false).commands.count == (refine ? 5 : 3))
                    let usage = f.storage.appendingPathComponent("Workflows/v1/retrospective-calls/\(call.id)/usage.json")
                    let saved = usage.appendingPathExtension("saved")
                    try FileManager.default.moveItem(at: usage, to: saved)
                    await #expect(throws: WorkflowError.invalidReference) {
                        try await reopened.manualMeasurementEnvelope(studyID: f.study.id, trialID: f.trial.id)
                    }
                    let incomplete = try await reopened.measurementDataset(studyID: f.study.id)
                    #expect(incomplete.observations.first { $0.trialID == f.trial.id }?.isSettled == false)
                    #expect(incomplete.observations.first { $0.trialID == f.trial.id }?.usage.first { $0.provider == .codex }?.expectedCalls == (refine ? 4 : 3))
                    try FileManager.default.moveItem(at: saved, to: usage)
                    #expect(try await reopened.measurementDataset(studyID: f.study.id) == data)
                    await reopened.close()
                } catch { await reopened.close(); throw error }
            } catch { Issue.record("수동 결합 단계: \(stage): \(error)"); await workspace.close(); throw error }
        }
    }
}

private struct ManualWorkspaceFixture {
    let git: WorkflowArtifactFixture
    let storage: URL
    let store: WorkflowStore
    let artifacts: WorkflowArtifacts
    let runner: WorkflowValidationRunner
    let bridge: WorkflowArtifactBridge
    let runtime: WorkflowRuntimeBinding
    let coordinator: WorkflowCoordinator
    let launches: WorkflowWorkspaceLaunches
    let reviewer: WorkflowRegistration
    let retrospective: WorkflowRegistration
    let validator: URL
    let study: WorkflowStudyManifest
    var trial: WorkflowStudyAssignment { study.assignments[0] }
    var config: URL { storage.appendingPathComponent("manual-ui.json") }
    static func make() async throws -> Self {
        let original = try await WorkflowArtifactFixture.make()
        let producer = ArtifactBridgeFixture.provider
            .replacingOccurrences(of: "pathlib.Path(path).write_text('committed\\n')", with: "pathlib.Path(path).write_text('refined\\n' if pathlib.Path(path).read_text()=='committed\\n' else 'committed\\n')")
            .replacingOccurrences(of: "  send({'method':'turn/completed'", with:
                "  counts={'inputTokens':100,'cachedInputTokens':10,'outputTokens':20,'reasoningOutputTokens':0,'totalTokens':120}\n  send({'method':'thread/tokenUsage/updated','params':{'threadId':'synthetic-thread','turnId':'turn-1','tokenUsage':{'total':counts,'last':counts}}})\n  send({'method':'turn/completed'")
        _ = try planningScript(producer, name: "provider.py", root: original.repo)
        for path in ["a.txt", "b.txt"] { try Data("base\n".utf8).write(to: original.repo.appendingPathComponent(path)) }
        try await original.git(["add", "provider.py", "a.txt", "b.txt"])
        try await original.git(["-c", "user.name=Fixture", "-c", "user.email=fixture@example.invalid", "commit", "-qm", "synthetic manual provider"])
        let a = WorkflowStep(role: .implementation, allowedPaths: ["a.txt"], validationIDs: ["test"])
        let b = WorkflowStep(role: .implementation, dependencies: [a.id], allowedPaths: ["b.txt"], validationIDs: ["test"])
        let r = WorkflowStep(role: .review, dependencies: [b.id], allowedPaths: ["a.txt", "b.txt"], validationIDs: ["test"])
        let plan = try WorkflowPlanVersion(workflowID: UUID(), version: 1, steps: [a, b, r])
        let git = WorkflowArtifactFixture(root: original.root, repo: original.repo, storage: original.storage, locks: original.locks,
            project: original.project, plan: plan, base: try await original.git(["rev-parse", "HEAD"]))
        let storage = git.root.appendingPathComponent("workflow"), store = try WorkflowStore.open(storageDirectory: storage)
        try store.saveProject(git.project)
        var workflow = WorkflowRecord(id: plan.workflowID, projectID: git.project.id, goal: "manual candidate")
        workflow.plans = [plan]; try store.createWorkflow(workflow)
        let other = WorkflowRecord(projectID: git.project.id, goal: "unrun B"); try store.createWorkflow(other)
        let validator = try planningScript("import pathlib\nassert pathlib.Path('a.txt').is_file()\n", name: "check.py", root: git.root)
        let launcher = URL(fileURLWithPath: RuntimePath.canonical(URL(fileURLWithPath: ".build/debug/PlocPTYLauncher")))
        let commands = [WorkflowValidationCommand(id: "test", executable: validator, timeout: 5)]
        let e2e = WorkflowValidationCommand(id: "e2e", executable: validator, timeout: 5)
        let artifacts = try await git.manager()
        let runner = try WorkflowValidationRunner.openSynthetic(project: git.project, plan: plan, commands: commands, launcher: launcher,
            directory: git.root.appendingPathComponent("runner"), lockDirectory: git.locks, e2eCommand: e2e)
        let bridge = WorkflowArtifactBridge(store: store, artifacts: artifacts, runner: runner, allowedPaths: ["a.txt", "b.txt"], instructions: ArtifactBridgeFixture.instructions)
        let launches = WorkflowWorkspaceLaunches()
        let runtime = try WorkflowRuntimeBinding(store: store, artifacts: artifacts, launch: { try launches.get($0.attempt.id) })
        let coordinator = try WorkflowCoordinator(store: store, driver: runtime)
        let claude = try planningScript(ManualMeasurementFixture.claudeSource, name: "claude.py", root: git.root)
        let retro = try planningScript(WorkflowRetrospectiveRuntimeTests.codex, name: "retrospective.py", root: git.root)
        let reviewer = try WorkflowRegistration(project: git.project, provider: .claude, role: .review, directory: git.root, executable: claude, launcher: launcher)
        let retrospective = try WorkflowRegistration(project: git.project, provider: .codex, role: .retrospective, directory: git.root, executable: retro, launcher: launcher)
        let registered = WorkflowValidationRunner.RegisteredCommand(command: commands[0], executable: try RuntimeFileIdentity.capture(validator, directory: false),
            digest: try WorkflowRegistration.digest(RuntimeFileIdentity.capture(validator, directory: false)))
        let check = WorkflowStudyCheck(validationID: "test", commandDigest: try WorkflowDigest.hash(WorkflowDigest.encode(registered)), fixedFiles: [:])
        let pair = UUID(), manual = UUID(), automatic = UUID()
        let study = WorkflowStudyManifest(protocolVersion: 1, protocolText: "explicit manual candidate", assignmentSeed: 9, appVersion: "synthetic",
            blocks: [.init(id: manual, pairID: pair, condition: .manual, durationSeconds: 7200), .init(id: automatic, pairID: pair, condition: .workflow, durationSeconds: 7200)],
            assignments: [workflow, other].enumerated().map { index, record in
                .init(blockID: index == 0 ? manual : automatic, workflowID: record.id, projectID: record.projectID,
                    baseOID: git.base, requirements: ["a.txt와 b.txt"], rubricVersion: 1, checks: [check])
            })
        _ = try store.registerMeasurementStudy(study)
        let config = WorkflowWorkspaceRegistration(workflowID: workflow.id, planID: plan.id, artifacts: git.storage,
            runner: git.root.appendingPathComponent("runner"), locks: git.locks, launcher: launcher, commands: commands,
            allowedPaths: ["a.txt", "b.txt"], instructions: ArtifactBridgeFixture.instructions, instructionVersion: 1, testConfigurationVersion: 1,
            documentContracts: [], e2eCommand: e2e)
        try RuntimeStoragePolicy.write(WorkflowWorkspaceLaunch(storageDirectory: storage, registrations: [config], retrospectiveRegistrations: [retrospective]),
            at: storage.appendingPathComponent("manual-ui.json"))
        return .init(git: git, storage: storage, store: store, artifacts: artifacts, runner: runner, bridge: bridge, runtime: runtime,
            coordinator: coordinator, launches: launches, reviewer: reviewer, retrospective: retrospective, validator: validator, study: study)
    }
    func workspace() throws -> WorkflowWorkspace {
        let generator = WorkflowRetrospectiveGenerator(store: store,
            provider: WorkflowRetrospectiveRuntime(directory: store.directory.appendingPathComponent("retrospective-calls"), registrations: [retrospective]))
        return WorkflowWorkspace(store: store, runtime: runtime, coordinator: coordinator, bridges: [git.plan.workflowID: bridge],
            launches: launches, retrospective: generator, retrospectiveProjects: [git.project.id])
    }
    func reserve(_ workspace: WorkflowWorkspace, index: Int, inputs: [UUID]) async throws -> WorkflowDispatch {
        try await workspace.reserveManualMeasurement(studyID: study.id, trialID: trial.id, stepID: git.plan.steps[index].id,
            inputArtifactIDs: inputs, callID: UUID(), expectedRevision: store.loadWorkflow(git.plan.workflowID).revision)
    }
    func produce(_ workspace: WorkflowWorkspace, index: Int, inputs: [UUID]) async throws -> WorkflowCodeArtifact {
        let dispatch = try await reserve(workspace, index: index, inputs: inputs)
        let prepared = try await bridge.prepare(dispatch)
        #expect(prepared.context.manifest.artifacts.map(\.id) == inputs)
        let script = prepared.space.directory.appendingPathComponent("provider.py")
        let registration = try WorkflowRegistration(project: git.project, provider: .codex, role: .implementation,
            directory: prepared.space.directory, executable: script, launcher: URL(fileURLWithPath: reviewer.launcher.path))
        try await CommandExecutionPolicy.$allowedTestExecutables.withValue(CommandExecutionPolicy.allowedTestExecutables.union([script.path])) {
            let input = WorkflowManualExecutionInput(dispatch: dispatch, registration: registration, context: prepared.context,
                artifactPreparation: prepared)
            try await workspace.submitManualMeasurement(WorkflowManualExecutionInput.decode(input.encoded()))
            try await wait(dispatch)
        }
        let report = try await WorkflowArtifactOrchestrator(bridge: bridge, runtime: runtime, coordinator: coordinator).finalizePending(workflowID: git.plan.workflowID)
        try #require(report.failures.isEmpty && report.completedAttemptIDs.contains(dispatch.attempt.id))
        let completed = try store.loadWorkflow(dispatch.workflowID)
        try #require(completed.attempts.first { $0.id == dispatch.attempt.id }?.outcome == .succeeded)
        return try #require(try await artifacts.artifact(id: dispatch.attempt.id))
    }
    func review(_ workspace: WorkflowWorkspace, inputs: [UUID]) async throws
        -> (dispatch: WorkflowDispatch, preparation: WorkflowCandidateReviewPreparation, request: WorkflowCandidateReviewRequest) {
        let dispatch = try await reserve(workspace, index: 2, inputs: inputs)
        let prepared = try await WorkflowArtifactOrchestrator(bridge: bridge, runtime: runtime, coordinator: coordinator).prepareCandidateReview(dispatch)
        let input = WorkflowManualExecutionInput(dispatch: dispatch, registration: reviewer, context: prepared.context,
            reviewBinding: prepared.binding, candidatePreparation: prepared)
        try await workspace.submitManualMeasurement(WorkflowManualExecutionInput.decode(input.encoded()))
        try await wait(dispatch)
        let request = try #require(try await workspace.inspect(git.plan.workflowID).reviews.first { $0.dispatch == dispatch }?.request)
        return (dispatch, prepared, request)
    }
    func wait(_ dispatch: WorkflowDispatch) async throws {
        let deadline = ContinuousClock.now.advanced(by: .seconds(8))
        while ContinuousClock.now < deadline {
            if try store.commands(workflowID: dispatch.workflowID).first(where: { $0.id == dispatch.attempt.commandID })?.holdsProviderSlot == false { return }
            try await Task.sleep(for: .milliseconds(20))
        }
        throw WorkflowError.invalidTransition
    }
    func grant<T>(_ body: () async throws -> T) async rethrows -> T {
        try await CommandExecutionPolicy.$allowedTestExecutables.withValue([reviewer.executable.path, retrospective.executable.path,
            reviewer.launcher.path, validator.path, "/usr/bin/sandbox-exec"], operation: body)
    }
    func remove() { store.close(); git.remove() }
}
