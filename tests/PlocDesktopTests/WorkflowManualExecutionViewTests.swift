import Foundation
import PlocCore
import Testing
@testable import PlocRuntime
@testable import PlocDesktop

@MainActor struct WorkflowManualExecutionViewTests {
    @Test(arguments: [false, true])
    func reviewPreparationLossRetainsPurposeAndNeverUsesProducerFinalization(foreign: Bool) async throws {
        let f = try ManualExecutionUIFixture(review: true); defer { f.remove() }
        let workspace = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.root))
        let engine = ManualExecutionUIEngine(workspace: workspace), model = f.model(engine)
        await model.load(); await model.begin(planID: f.plan.id); await model.prepareResources(documentContracts: [])
        await model.reserve(stepID: f.plan.steps[0].id, inputArtifactIDs: [], callID: UUID())
        let dispatch = try #require(model.selected), input = try f.input(dispatch, prompt: "계획 검토")
        await engine.setInput(input, loseResponse: !foreign, foreignResponse: foreign)
        #expect(model.canPrepareInput)
        await model.prepareReviewInput(prompt: "계획 검토", purpose: .plan)
        #expect(model.pending && !model.canWrite)
        await model.prepareReviewInput(prompt: "후보로 변경", purpose: .candidate)
        #expect(await engine.inputPrepares == 1)
        await model.load()
        #expect(!model.pending && model.inputPreparation?.reviewPurpose == .plan && model.canSubmit(input))
        await engine.finishProvider(dispatch.attempt.id); await model.load()
        #expect(!model.canFinalizeInput)
        await model.finalizeInput(); #expect(await engine.finalizations == 0)
        #expect(await engine.submissions == 0)
        let reopened = f.model(engine); await reopened.load(); reopened.select(dispatch.attempt.id); await reopened.load()
        #expect(reopened.inputPreparation?.reviewPurpose == .plan && !reopened.canSubmit(input))
        await workspace.close()
    }
    @Test func explicitFinalizationRequiresTerminationAndLostResponseDoesNotRerunChecks() async throws {
        let f = try ManualExecutionUIFixture(); defer { f.remove() }
        let workspace = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.root))
        let engine = ManualExecutionUIEngine(workspace: workspace), model = f.model(engine)
        await model.load(); await model.begin(planID: f.plan.id); await model.prepareResources(documentContracts: [])
        await model.reserve(stepID: f.plan.steps[0].id, inputArtifactIDs: [], callID: UUID())
        let dispatch = try #require(model.selected), input = try f.input(dispatch, prompt: "검증할 지시")
        await engine.setInput(input); await model.prepareInput(prompt: "검증할 지시")
        #expect(!model.canFinalizeInput)
        await model.finalizeInput(); #expect(await engine.finalizations == 0)
        await engine.finishProvider(dispatch.attempt.id); await model.load()
        #expect(model.canFinalizeInput)
        await model.finalizeInput()
        #expect(model.pending && !model.canWrite)
        await model.finalizeInput(); #expect(await engine.finalizations == 1)
        await model.load()
        #expect(!model.pending && model.workflow?.execution?.results.first?.attemptID == dispatch.attempt.id)
        #expect(!model.canFinalizeInput)
        #expect(await engine.submissions == 0)
        await workspace.close()
    }
    @Test func promptPreparationLossRequiresOriginalReadAndDoesNotSubmit() async throws {
        let f = try ManualExecutionUIFixture(); defer { f.remove() }
        let workspace = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.root))
        let engine = ManualExecutionUIEngine(workspace: workspace), model = f.model(engine)
        await model.load(); await model.begin(planID: f.plan.id); await model.prepareResources(documentContracts: [])
        await model.reserve(stepID: f.plan.steps[0].id, inputArtifactIDs: [], callID: UUID())
        let dispatch = try #require(model.selected), input = try f.input(dispatch, prompt: "원래 지시")
        await engine.setInput(input, loseResponse: true)
        #expect(model.canPrepareInput)
        await model.prepareInput(prompt: "원래 지시")
        #expect(model.pending && !model.canWrite)
        await model.prepareInput(prompt: "다른 지시")
        #expect(await engine.inputPrepares == 1)
        await engine.failReads(true); await model.load()
        #expect(model.pending && !model.loaded)
        await engine.failReads(false); await model.load()
        #expect(!model.pending && model.inputPreparation?.input == input && model.canSubmit(input))
        #expect(await engine.submissions == 0)
        let reopened = f.model(engine); await reopened.load(); reopened.select(dispatch.attempt.id); await reopened.load()
        #expect(reopened.inputPreparation?.input == input && !reopened.canPrepareInput && !reopened.canSubmit(input))
        await workspace.close()
    }

    @Test func foreignPromptResponseRequiresOriginalReadAndSelectionClearsPreparedInput() async throws {
        let f = try ManualExecutionUIFixture(); defer { f.remove() }
        let workspace = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.root))
        let engine = ManualExecutionUIEngine(workspace: workspace), model = f.model(engine)
        await model.load(); await model.begin(planID: f.plan.id); await model.prepareResources(documentContracts: [])
        await model.reserve(stepID: f.plan.steps[0].id, inputArtifactIDs: [], callID: UUID())
        let dispatch = try #require(model.selected), input = try f.input(dispatch, prompt: "원래 지시")
        await engine.setInput(input, foreignResponse: true)
        await model.prepareInput(prompt: "원래 지시")
        #expect(model.pending && model.error != nil)
        await model.load()
        #expect(!model.pending && model.inputPreparation?.input == input)
        await model.reserve(stepID: f.plan.steps[1].id, inputArtifactIDs: [], callID: UUID())
        #expect(model.inputPreparation == nil && !model.canSubmit(input))
        #expect(await engine.submissions == 0)
        await workspace.close()
    }
    @Test func explicitBeginAndReservationPreserveHumanChoicesAndNeverSubmitOnLoad() async throws {
        let f = try ManualExecutionUIFixture(); defer { f.remove() }
        let workspace = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.root))
        let engine = ManualExecutionUIEngine(workspace: workspace), model = f.model(engine)
        await model.load()
        #expect(model.loaded && model.workflow?.id == f.record.id && model.dispatches.isEmpty)
        await model.begin(planID: f.plan.id)
        #expect(model.workflow?.execution?.planID == f.plan.id && model.workflow?.planning == nil)
        let id = UUID()
        await model.reserve(stepID: f.plan.steps[1].id, inputArtifactIDs: [], callID: id)
        #expect(model.selected?.attempt.id == id && model.selected?.attempt.stepID == f.plan.steps[1].id)
        #expect(model.commands.count == 1 && model.commands.allSatisfy { !$0.submissionStarted })
        await model.reserve(stepID: f.plan.steps[0].id, inputArtifactIDs: [], callID: id)
        await model.load()
        #expect(await engine.submissions == 0)
        #expect(await engine.reservations == 1)
        await workspace.close()
    }

    @Test func resourceResponseLossRequiresReadAndNeverReservesOrSubmits() async throws {
        let f = try ManualExecutionUIFixture(); defer { f.remove() }
        let workspace = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.root))
        let engine = ManualExecutionUIEngine(workspace: workspace), model = f.model(engine)
        await model.load(); await model.begin(planID: f.plan.id)
        await engine.loseResourceResponse()
        await model.prepareResources(documentContracts: [])
        #expect(model.pending && !model.canWrite)
        await model.prepareResources(documentContracts: [])
        #expect(await engine.resourcePrepares == 1)
        await engine.failReads(true); await model.load()
        #expect(model.pending && !model.loaded)
        await engine.failReads(false); await model.load()
        #expect(model.resources?.ready == true && !model.pending && model.canWrite)
        #expect(await engine.reservations == 0)
        #expect(await engine.submissions == 0)
        let reopened = f.model(engine); await reopened.load()
        #expect(reopened.resources == model.resources && reopened.commands.isEmpty)
        await workspace.close()
    }

    @Test func resourceForeignResponseRemainsBlockedUntilOriginalRead() async throws {
        let f = try ManualExecutionUIFixture(); defer { f.remove() }
        let workspace = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.root))
        let engine = ManualExecutionUIEngine(workspace: workspace), model = f.model(engine)
        await model.load(); await model.begin(planID: f.plan.id)
        await engine.returnForeignResource()
        await model.prepareResources(documentContracts: [])
        #expect(model.pending && model.error != nil)
        await model.load()
        #expect(!model.pending && model.resources?.workflowID == f.record.id)
        #expect(await engine.resourcePrepares == 1)
        await workspace.close()
    }

    @Test func unstartedManualBlockDoesNotActivateOrReserve() async throws {
        let f = try ManualExecutionUIFixture(started: false); defer { f.remove() }
        let workspace = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.root))
        let engine = ManualExecutionUIEngine(workspace: workspace), model = f.model(engine)
        await model.load(); await model.begin(planID: f.plan.id)
        await model.reserve(stepID: f.plan.steps[0].id, inputArtifactIDs: [], callID: UUID())
        #expect(model.loaded && !model.canWrite && model.workflow?.execution == nil)
        #expect(await engine.begins == 0)
        #expect(await engine.reservations == 0)
        await workspace.close()
    }

    @Test(arguments: [false, true])
    func lostReservationResponseRequiresReadBeforeAnyFurtherWrite(saved: Bool) async throws {
        let f = try ManualExecutionUIFixture(); defer { f.remove() }
        let workspace = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.root))
        let engine = ManualExecutionUIEngine(workspace: workspace), model = f.model(engine)
        await model.load(); await model.begin(planID: f.plan.id)
        await engine.loseReservation(afterSave: saved)
        let id = UUID()
        await model.reserve(stepID: f.plan.steps[0].id, inputArtifactIDs: [], callID: id)
        #expect(model.pending && !model.canWrite)
        await model.reserve(stepID: f.plan.steps[1].id, inputArtifactIDs: [], callID: UUID())
        #expect(await engine.reservations == 1)
        await engine.failReads(true); await model.load()
        #expect(model.pending && !model.loaded)
        await engine.failReads(false); await model.load()
        #expect(!model.pending && model.canWrite && model.dispatches.count == (saved ? 1 : 0))
        #expect(model.selected?.attempt.id == (saved ? id : nil))
        #expect(await engine.reservations == 1)
        #expect(await engine.submissions == 0)
        await workspace.close()
    }

    @Test func lostBeginResponseAndReopenedReservationsCannotLaunchAutomatically() async throws {
        let f = try ManualExecutionUIFixture(); defer { f.remove() }
        let workspace = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.root))
        let engine = ManualExecutionUIEngine(workspace: workspace), model = f.model(engine)
        await model.load(); await engine.loseBegin(); await model.begin(planID: f.plan.id)
        #expect(model.pending && !model.canWrite)
        await model.begin(planID: f.plan.id)
        #expect(await engine.begins == 1)
        await model.load()
        #expect(!model.pending && model.workflow?.execution?.planID == f.plan.id)
        await model.reserve(stepID: f.plan.steps[0].id, inputArtifactIDs: [], callID: UUID())
        let dispatch = try #require(model.selected), input = try f.input(dispatch)
        #expect(model.canSubmit(input))
        let reopened = f.model(engine); await reopened.load(); reopened.select(dispatch.attempt.id)
        #expect(reopened.selected == dispatch && !reopened.canSubmit(input))
        #expect(await engine.submissions == 0)
        await workspace.close()
    }

    @Test func foreignReservationResponseStaysBlockedUntilOriginalCommandIsRead() async throws {
        let f = try ManualExecutionUIFixture(); defer { f.remove() }
        let workspace = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.root))
        let engine = ManualExecutionUIEngine(workspace: workspace), model = f.model(engine)
        await model.load(); await model.begin(planID: f.plan.id)
        await engine.returnForeignReservation()
        let id = UUID()
        await model.reserve(stepID: f.plan.steps[0].id, inputArtifactIDs: [], callID: id)
        #expect(model.pending && model.selected == nil)
        await model.load()
        #expect(!model.pending && model.selected?.attempt.id == id)
        await workspace.close()
    }

    @Test func submissionLossDuplicateClickAndCancellationNeverReplayInput() async throws {
        let f = try ManualExecutionUIFixture(); defer { f.remove() }
        let workspace = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.root))
        let engine = ManualExecutionUIEngine(workspace: workspace), model = f.model(engine)
        await model.load(); await model.begin(planID: f.plan.id)
        await model.reserve(stepID: f.plan.steps[0].id, inputArtifactIDs: [], callID: UUID())
        let input = try f.input(#require(model.selected))
        let task = Task { await model.submit(input) }
        try await engine.waitForSubmit()
        await model.submit(input); await model.load()
        #expect(model.busy && model.pending && !model.canSubmit(input))
        task.cancel(); await engine.release(); await task.value
        #expect(model.pending && !model.canSubmit(input))
        await model.load()
        #expect(!model.pending && !model.canSubmit(input))
        await model.submit(input)
        #expect(await engine.submissions == 1)
        await workspace.close()
    }

    @Test func automaticAssignmentForeignInputAndFailedReadCannotWrite() async throws {
        let f = try ManualExecutionUIFixture(); defer { f.remove() }
        let workspace = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.root))
        let engine = ManualExecutionUIEngine(workspace: workspace)
        let automatic = WorkflowManualExecutionModel(engine: engine, studyID: f.manifest.id, trialID: f.manifest.assignments[1].id)
        await automatic.load(); await automatic.begin(planID: f.plan.id)
        #expect(!automatic.loaded && automatic.error != nil)
        #expect(await engine.begins == 0)
        let model = f.model(engine); await model.load(); await model.begin(planID: f.plan.id)
        await model.reserve(stepID: f.plan.steps[0].id, inputArtifactIDs: [], callID: UUID())
        let first = try f.input(#require(model.selected))
        await model.reserve(stepID: f.plan.steps[1].id, inputArtifactIDs: [], callID: UUID())
        #expect(!model.canSubmit(first))
        await model.submit(first)
        #expect(await engine.submissions == 0)
        await engine.failReads(true); await model.load()
        #expect(!model.loaded && !model.canWrite)
        await workspace.close()
    }
}

private struct ManualExecutionUIFixture {
    let root: URL
    let record: WorkflowRecord
    let manifest: WorkflowStudyManifest
    let registration: WorkflowRegistration
    var plan: WorkflowPlanVersion { record.plans[0] }
    var trial: WorkflowStudyAssignment { manifest.assignments[0] }
    init(started: Bool = true, review: Bool = false) throws {
        root = URL(fileURLWithPath: RuntimePath.canonical(FileManager.default.temporaryDirectory.appendingPathComponent("manual-execution-ui-\(UUID())")))
        let store = try WorkflowStore.open(storageDirectory: root); defer { store.close() }
        let project = WorkflowProject(repositoryIdentity: root.path, targetRef: "refs/heads/main", isSynthetic: true)
        try store.saveProject(project)
        var record = WorkflowRecord(projectID: project.id, goal: "사람 지정 호출")
        record.plans = [try .init(workflowID: record.id, version: 1, steps: (0..<2).map { _ in .init(role: review ? .review : .implementation, allowedPaths: ["a.txt"], validationIDs: ["test"]) })]
        try store.createWorkflow(record); self.record = record
        let other = WorkflowRecord(projectID: project.id, goal: "미실행 B"); try store.createWorkflow(other)
        let pair = UUID(), a = WorkflowStudyBlock(pairID: pair, condition: .manual, durationSeconds: 7200)
        let b = WorkflowStudyBlock(pairID: pair, condition: .workflow, durationSeconds: 7200)
        manifest = .init(protocolVersion: 1, protocolText: "합성 수동 입력", assignmentSeed: 1, appVersion: "fixture", blocks: [a, b],
            assignments: [record, other].enumerated().map { index, value in
                .init(blockID: index == 0 ? a.id : b.id, workflowID: value.id, projectID: project.id,
                    baseOID: String(repeating: "a", count: 40), requirements: ["합성 요구"], rubricVersion: 1,
                    checks: [.init(validationID: "test", commandDigest: WorkflowDigest.hash(Data("test".utf8)), fixedFiles: [:])])
            })
        _ = try store.registerMeasurementStudy(manifest)
        if started { _ = try store.startMeasurementBlock(studyID: manifest.id, blockID: a.id, requestID: UUID(), expectedRevision: 0) }
        let script = root.appendingPathComponent("never-executed.py")
        try Data("#!/usr/bin/python3\nraise SystemExit(1)\n".utf8).write(to: script)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: script.path)
        registration = try .init(project: project, provider: review ? .claude : .codex, role: review ? .review : .implementation, directory: root, executable: script,
            launcher: URL(fileURLWithPath: RuntimePath.canonical(URL(fileURLWithPath: ".build/debug/PlocPTYLauncher"))))
    }
    @MainActor func model(_ engine: any WorkflowManualExecutionEngine) -> WorkflowManualExecutionModel {
        .init(engine: engine, studyID: manifest.id, trialID: trial.id)
    }
    func input(_ dispatch: WorkflowDispatch, prompt: String? = nil) throws -> WorkflowManualExecutionInput {
        var inputs = prompt.map { [WorkflowContextInput(id: "manual-prompt", projectID: record.projectID, text: $0)] } ?? []
        if dispatch.attempt.role == .review {
            inputs.insert(.init(id: "plan", projectID: record.projectID, text: String(decoding: try WorkflowDigest.encode(plan), as: UTF8.self)), at: 0)
        }
        let context = try WorkflowContextPacket(projectID: record.projectID, workflowID: record.id, attemptID: dispatch.attempt.id,
            role: dispatch.attempt.role, planDigest: plan.digest, goal: record.goal, instructionVersion: 1, testConfigurationVersion: 1,
            instructions: [.init(id: "human", version: 1, text: "human")], artifacts: [],
            requirements: inputs.map { .init(input: $0, kind: $0.id == "plan" ? .plan : .evidence, required: true) }, inputs: inputs)
        if dispatch.attempt.role == .review, let prompt {
            let binding = try WorkflowReviewBinding(planHash: plan.digest, baseOID: String(repeating: "a", count: 40),
                instructionVersion: 1, testConfigurationVersion: 1, manifestDigest: context.manifest.digest)
            return .init(dispatch: dispatch, registration: registration, context: context, reviewBinding: binding,
                planReviewPreparation: .init(dispatch: dispatch, context: context, binding: binding, manualPrompt: prompt))
        }
        let preparation = prompt.map { text in
            WorkflowArtifactPreparation(space: .init(attemptID: dispatch.attempt.id, directory: root,
                inputOID: String(repeating: "a", count: 40), parentArtifactIDs: [], composition: [], dispatch: dispatch,
                identity: registration.directory, administrative: registration.directory, markerDigest: WorkflowDigest.hash(Data("marker".utf8))),
                context: context, allowedPaths: ["a.txt"], manualPrompt: text)
        }
        return .init(dispatch: dispatch, registration: registration, context: context, artifactPreparation: preparation)
    }
    func remove() { try? FileManager.default.removeItem(at: root) }
}

private actor ManualExecutionUIEngine: WorkflowManualExecutionEngine {
    func prepareManualReviewInput(_ dispatch: WorkflowDispatch, expectedRevision: UInt64, prompt: String,
                                 purpose: WorkflowManualReviewPurpose) async throws -> WorkflowManualInputPreparation {
        inputPrepares += 1
        preparation = .init(dispatch: dispatch, prompt: prompt, input: try #require(input), reviewPurpose: purpose)
        if loseInput { throw WorkflowError.conflict }
        if foreignInput { return .init(dispatch: dispatch, prompt: prompt, input: input, reviewPurpose: .candidate) }
        return try #require(preparation)
    }
    var finalizations = 0
    private var terminalIDs = Set<UUID>()
    private var finalized: [UUID: WorkflowStepResult] = [:]
    func finishProvider(_ id: UUID) { terminalIDs.insert(id) }
    func finalizeManualExecutionInput(_ dispatch: WorkflowDispatch, expectedRevision: UInt64) async throws -> WorkflowStepResult {
        finalizations += 1
        finalized[dispatch.attempt.id] = .init(attemptID: dispatch.attempt.id, artifact: nil, validations: [])
        throw WorkflowError.conflict
    }
    var inputPrepares = 0
    private var input: WorkflowManualExecutionInput?
    private var preparation: WorkflowManualInputPreparation?
    private var loseInput = false, foreignInput = false
    func setInput(_ input: WorkflowManualExecutionInput, loseResponse: Bool = false, foreignResponse: Bool = false) {
        self.input = input; loseInput = loseResponse; foreignInput = foreignResponse
    }
    func manualInputPreparation(_ dispatch: WorkflowDispatch) async throws -> WorkflowManualInputPreparation? {
        preparation?.dispatch == dispatch ? preparation : nil
    }
    func prepareManualExecutionInput(_ dispatch: WorkflowDispatch, expectedRevision: UInt64, prompt: String) async throws -> WorkflowManualInputPreparation {
        inputPrepares += 1
        preparation = .init(dispatch: dispatch, prompt: prompt, input: try #require(input))
        if loseInput { throw WorkflowError.conflict }
        if foreignInput { return .init(dispatch: dispatch, prompt: "외래 지시", input: input) }
        return try #require(preparation)
    }
    let workspace: WorkflowWorkspace
    var begins = 0, reservations = 0, submissions = 0
    private var lostReservation: Bool?, lostBegin = false, foreign = false, failedRead = false
    private var entered = false
    private var continuation: CheckedContinuation<Void, Never>?
    init(workspace: WorkflowWorkspace) { self.workspace = workspace }
    var resourcePrepares = 0
    private var resource: WorkflowManualExecutionResources?
    private var loseResource = false, foreignResource = false
    func loseResourceResponse() { loseResource = true }
    func returnForeignResource() { foreignResource = true }
    func manualExecutionResources(_ workflowID: UUID) async throws -> WorkflowManualExecutionResources? { resource }
    func prepareManualExecutionResources(_ workflowID: UUID, expectedRevision: UInt64,
                                         documentContracts: [WorkflowDocumentContract]) async throws -> WorkflowManualExecutionResources {
        resourcePrepares += 1
        let snapshot = try await workspace.snapshot(observing: false)
        let record = try #require(snapshot.workflows.first { $0.id == workflowID }), plan = record.plans[0]
        let study = try #require(try await workspace.measurementStudies().first)
        let trial = try #require(study.manifest.assignments.first { $0.workflowID == workflowID })
        func value(_ id: UUID) throws -> WorkflowManualExecutionResources {
            try .init(workflowID: id, projectID: record.projectID, planID: plan.id, planDigest: plan.digest,
                studyID: study.id, trialID: trial.id, manifestDigest: study.manifest.digest,
                scope: .init(baseOID: trial.baseOID, configurationDigest: WorkflowDigest.hash(Data("registered".utf8)),
                    instructionVersion: 1, testConfigurationVersion: 1, instructions: [.init(id: "human", version: 1, text: "human")],
                    allowedPaths: ["a.txt"], validationIDs: ["test"]), documentContracts: documentContracts, ready: true)
        }
        resource = try value(workflowID)
        if loseResource { throw WorkflowError.conflict }
        if foreignResource { return try value(UUID()) }
        return try #require(resource)
    }
    func measurementStudies() async throws -> [WorkflowMeasurementStudy] {
        if failedRead { throw WorkflowError.conflict }; return try await workspace.measurementStudies()
    }
    func snapshot(observing: Bool) async throws -> WorkflowWorkspaceSnapshot {
        let snapshot = try await workspace.snapshot(observing: observing)
        let commands = snapshot.commands.map { original in
            var command = original
            if terminalIDs.contains(command.id) {
                var evidence = WorkflowRecoveryEvidence(); evidence.journalIdentityMatches = true
                evidence.receiptMatches = true; evidence.child = .exited; evidence.terminalResultMatches = true
                command.submissionStarted = true; command.evidence = evidence; command.revision += 1
            }
            return command
        }
        let records = snapshot.workflows.map { original in
            var record = original
            record.execution?.results += record.attempts.compactMap { finalized[$0.id] }
            return record
        }
        return .init(workflows: records, commands: commands, issues: snapshot.issues, sampledAt: snapshot.sampledAt)
    }
    func beginManualMeasurement(studyID: UUID, trialID: UUID, planID: UUID, expectedRevision: UInt64) async throws {
        begins += 1
        try await workspace.beginManualMeasurement(studyID: studyID, trialID: trialID, planID: planID, expectedRevision: expectedRevision)
        if lostBegin { lostBegin = false; throw WorkflowError.conflict }
    }
    func reserveManualMeasurement(studyID: UUID, trialID: UUID, stepID: UUID, inputArtifactIDs: [UUID], callID: UUID, expectedRevision: UInt64) async throws -> WorkflowDispatch {
        reservations += 1; let lost = lostReservation; lostReservation = nil
        if lost == false { throw WorkflowError.conflict }
        let value = try await workspace.reserveManualMeasurement(studyID: studyID, trialID: trialID, stepID: stepID,
            inputArtifactIDs: inputArtifactIDs, callID: callID, expectedRevision: expectedRevision)
        if lost == true { throw WorkflowError.conflict }
        if foreign { return .init(workflowID: UUID(), projectID: value.projectID, planDigest: value.planDigest,
            attempt: value.attempt, reservation: value.reservation, manualMeasurement: value.manualMeasurement) }
        return value
    }
    func submitManualMeasurement(_ input: WorkflowManualExecutionInput) async throws {
        submissions += 1; entered = true
        await withCheckedContinuation { continuation = $0 }
        throw CancellationError()
    }
    func loseReservation(afterSave: Bool) { lostReservation = afterSave }
    func loseBegin() { lostBegin = true }
    func returnForeignReservation() { foreign = true }
    func failReads(_ value: Bool) { failedRead = value }
    func waitForSubmit() async throws {
        let deadline = ContinuousClock.now.advanced(by: .seconds(8))
        while !entered && ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(20)) }
        guard entered else { throw WorkflowError.invalidTransition }
    }
    func release() { continuation?.resume(); continuation = nil }
}
