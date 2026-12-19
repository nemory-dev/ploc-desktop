import Foundation
import PlocCore
import Testing
@testable import PlocRuntime
@testable import PlocDesktop

@MainActor struct WorkflowStudyViewTests {
    @Test func studyRegistrationAndBlockStartUseOnlyExplicitCommands() async throws {
        let f = try StudyUIFixture(); defer { f.remove() }
        let workspace = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.root))
        let model = WorkflowStudyModel(engine: workspace)
        await model.load()
        #expect(model.loaded && model.studies.isEmpty && model.workflows.count == 2)
        await model.register(f.manifest)
        #expect(model.selected?.manifest == f.manifest)
        await model.start(blockID: f.manifest.blocks[0].id)
        #expect(model.selected?.revision == 1)
        #expect(try await workspace.snapshot(observing: false).commands.isEmpty)
        await workspace.close()
    }

    @Test func studyRegistrationRejectsAlreadyStartedWorkAndKeepsDrafts() async throws {
        let f = try StudyUIFixture(); defer { f.remove() }
        let workspace = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.root))
        let model = WorkflowStudyModel(engine: workspace)
        await model.load()
        let id = f.manifest.assignments[0].workflowID
        _ = try await workspace.recordHumanMeasurement(.init(workflowID: id, expectedRevision: 0, action: .survey(.init(satisfaction: 3))))
        await model.register(f.manifest)
        #expect(model.error != nil && model.selected == nil)
        #expect(try await workspace.measurementStudies().isEmpty)
        #expect(try await workspace.snapshot(observing: false).workflows.allSatisfy { $0.state == .draft })
        await workspace.close()
    }

    @Test func studyChangingCandidateRequiresFreshHumanAssessment() async throws {
        let f = try StudyUIFixture(); defer { f.remove() }
        let workspace = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.root))
        let model = WorkflowStudyModel(engine: workspace)
        await model.load(); await model.register(f.manifest)
        model.selectTrial(f.manifest.assignments[0].id)
        model.candidateID = UUID(); model.criteria = [true]; model.acceptsResult = true
        model.candidateID = UUID()
        #expect(model.criteria == [nil] && model.acceptsResult == nil)
        await workspace.close()
    }

    @Test(arguments: [false, true]) func studyUncertainSaveReconcilesOriginalRequestWithoutResubmission(committed: Bool) async throws {
        let f = try StudyUIFixture(); defer { f.remove() }
        let workspace = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.root))
        let engine = StudyControlledEngine(workspace: workspace), model = WorkflowStudyModel(engine: engine)
        await model.load(); await model.register(f.manifest)
        await engine.failNextWrite(afterCommit: committed)
        await model.start(blockID: f.manifest.blocks[0].id)
        let pending = try #require(model.pending)
        #expect(!model.canWrite && !model.loaded && model.error != nil)
        await model.start(blockID: f.manifest.blocks[1].id)
        model.selectStudy(nil)
        #expect(model.pending == pending && model.selectedID == f.manifest.id)
        #expect(await engine.writes == 2)
        await model.load()
        #expect(model.pending == nil && model.canWrite)
        #expect(model.selected?.revision == (committed ? 1 : 0))
        #expect(await engine.writes == 2)
        #expect(try await workspace.snapshot(observing: false).commands.isEmpty)
        await workspace.close()
    }

    @Test func studyRevisionConflictAndReadFailureCannotEnableStaleWrites() async throws {
        let f = try StudyUIFixture(); defer { f.remove() }
        let workspace = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.root))
        let engine = StudyControlledEngine(workspace: workspace), model = WorkflowStudyModel(engine: engine)
        await model.load(); await model.register(f.manifest)
        _ = try await workspace.startMeasurementBlock(studyID: f.manifest.id, blockID: f.manifest.blocks[1].id, requestID: UUID(), expectedRevision: 0)
        await model.start(blockID: f.manifest.blocks[0].id)
        #expect(model.pending != nil && !model.canWrite)
        await engine.failReads(true); await model.load()
        #expect(model.pending != nil && !model.canWrite)
        await engine.failReads(false); await model.load()
        #expect(model.pending == nil && model.selected?.revision == 1)
        #expect(model.selected?.startedBlocks[f.manifest.blocks[0].id] == nil)
        await workspace.close()
    }

    @Test func studyCancelledResponseKeepsReceiptPendingUntilFreshRead() async throws {
        let f = try StudyUIFixture(); defer { f.remove() }
        let workspace = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.root))
        let engine = StudyControlledEngine(workspace: workspace), model = WorkflowStudyModel(engine: engine)
        await model.load(); await model.register(f.manifest)
        await engine.cancelNextResponse()
        let cancelled = Task { await model.start(blockID: f.manifest.blocks[0].id) }
        await cancelled.value
        #expect(model.pending != nil && !model.canWrite)
        #expect(try await workspace.measurementStudies().first?.revision == 1)
        await model.load()
        #expect(model.pending == nil && model.canWrite && model.selected?.revision == 1)
        #expect(await engine.writes == 2)
        await workspace.close()
    }

    @Test func studyReceiptRequiresExactIdentityAndContent() async throws {
        let f = try StudyUIFixture(); defer { f.remove() }
        let workspace = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.root))
        let register = WorkflowStudyCommand(studyID: f.manifest.id, expectedRevision: 0, action: .register(f.manifest))
        _ = try await workspace.performMeasurementCommand(register)
        let start = WorkflowStudyCommand(studyID: f.manifest.id, expectedRevision: 0, action: .start(blockID: f.manifest.blocks[0].id))
        let saved = try await workspace.performMeasurementCommand(start)
        #expect(try start.isRecorded(in: saved))
        #expect(try await workspace.performMeasurementCommand(start) == saved)
        let wrong = WorkflowStudyCommand(id: start.id, studyID: f.manifest.id, expectedRevision: 0, action: .start(blockID: f.manifest.blocks[1].id))
        #expect(throws: WorkflowError.conflict) { try wrong.isRecorded(in: saved) }
        await #expect(throws: WorkflowError.conflict) { try await workspace.performMeasurementCommand(wrong) }
        let foreign = WorkflowStudyCommand(id: start.id, studyID: UUID(), expectedRevision: 0, action: start.action)
        #expect(throws: WorkflowError.invalidReference) { try foreign.isRecorded(in: saved) }
        #expect(try await workspace.measurementStudies().first?.revision == 1)
        await workspace.close()
    }

    @Test func studyDraftPreservesChosenOrderAndRejectsDuplicateOrUnbalancedAssignments() async throws {
        let f = try StudyUIFixture(); defer { f.remove() }
        let workspace = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.root))
        let workflows = try await workspace.snapshot(observing: false).workflows
        var draft = WorkflowStudyDraft()
        draft.protocolText = "직접 배정"; draft.assignmentSeed = "9"; draft.appVersion = "synthetic"
        draft.pairs[0].manualFirst = false
        for index in draft.assignments.indices {
            draft.assignments[index].workflowID = workflows[index].id
            draft.assignments[index].baseOID = f.manifest.assignments[index].baseOID
            draft.assignments[index].requirements = "첫 조건\n둘째 조건"
            draft.assignments[index].checks[0].validationID = "test"
            draft.assignments[index].checks[0].commandDigest = f.manifest.assignments[index].checks[0].commandDigest
        }
        let manifest = try draft.manifest(workflows: workflows)
        #expect(manifest.blocks.map(\.condition) == [.workflow, .manual])
        #expect(manifest.assignments.map(\.workflowID) == workflows.map(\.id))
        #expect(manifest.assignments.allSatisfy { $0.configuration == nil })
        _ = try await workspace.registerMeasurementStudy(manifest)
        draft.assignments[1].workflowID = workflows[0].id
        #expect(throws: WorkflowStudyDraftIssue.self) { try draft.manifest(workflows: workflows) }
        draft.assignments.removeLast()
        #expect(throws: WorkflowStudyDraftIssue.self) { try draft.manifest(workflows: workflows) }
        await workspace.close()
    }

    @Test func studyInvalidImportCannotWriteAndOversizedFileClearsInput() async throws {
        let f = try StudyUIFixture(); defer { f.remove() }
        let workspace = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.root))
        let engine = StudyControlledEngine(workspace: workspace), model = WorkflowStudyModel(engine: engine)
        await model.load(); await model.register(f.manifest); model.selectTrial(f.manifest.assignments[0].id)
        model.importText = "{\"source\":\"manual\",\"inputTokens\":0}"
        await model.importUsage()
        #expect(model.error != nil && model.pending == nil && model.canWrite)
        #expect(await engine.writes == 1)
        let file = f.root.appendingPathComponent("oversized.json")
        try Data(repeating: 32, count: 524_289).write(to: file)
        model.readImportFile(file)
        #expect(model.importText.isEmpty && model.error != nil)
        await workspace.close()
    }

    @Test func studyAssessmentSendsOnlyExplicitCandidateAndHumanChoices() async throws {
        let f = try StudyUIFixture(); defer { f.remove() }
        let workspace = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.root))
        let engine = StudyControlledEngine(workspace: workspace), model = WorkflowStudyModel(engine: engine)
        await model.load(); await model.register(f.manifest); await model.start(blockID: f.manifest.blocks[0].id)
        let trial = f.manifest.assignments[0]
        model.selectTrial(trial.id)
        let preview = try await engine.provideCandidate(trial)
        await model.readCandidates()
        #expect(model.candidates.count == 1 && model.candidateID == nil)
        await model.assess()
        #expect(await engine.writes == 2)
        model.candidateID = preview.dispatch.attempt.id; model.criteria = [false]
        await model.assess()
        #expect(await engine.writes == 2)
        model.acceptsResult = false
        await engine.failNextWrite(afterCommit: false)
        await model.assess()
        let request = try #require(model.pending)
        #expect(request.action == .assess(trialID: trial.id, target: preview.validations[0].artifact, criteria: [false], acceptsResult: false))
        #expect(await engine.writes == 3 && !model.canWrite)
        #expect(try await workspace.snapshot(observing: false).commands.isEmpty)
        await workspace.close()
    }

    @Test func studyLateCandidateReadCannotPopulateAnotherTrial() async throws {
        let f = try StudyUIFixture(); defer { f.remove() }
        let workspace = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.root))
        let engine = StudyControlledEngine(workspace: workspace), model = WorkflowStudyModel(engine: engine)
        await model.load(); await model.register(f.manifest); model.selectTrial(f.manifest.assignments[0].id)
        _ = try await engine.provideCandidate(f.manifest.assignments[0]); await engine.holdInspection()
        let read = Task { await model.readCandidates() }
        try await engine.waitForInspection()
        model.selectTrial(f.manifest.assignments[1].id)
        await engine.releaseInspection(); await read.value
        #expect(model.candidates.isEmpty && model.candidateID == nil && model.error == nil)
        #expect(model.criteria == [nil] && !model.reading)
        #expect(await engine.writes == 1)
        await workspace.close()
    }

    @Test func studyDeclaredConfigurationKeepsUnobservedConditions() async throws {
        let f = try StudyUIFixture(); defer { f.remove() }
        let workspace = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.root))
        let workflows = try await workspace.snapshot(observing: false).workflows
        var draft = WorkflowStudyDraft()
        draft.protocolText = "조건 선언 검증"; draft.assignmentSeed = "2"; draft.appVersion = "synthetic"
        draft.declaresConfiguration = true
        for index in draft.assignments.indices {
            draft.assignments[index].workflowID = workflows[index].id
            draft.assignments[index].baseOID = f.manifest.assignments[index].baseOID
            draft.assignments[index].requirements = "고정 조건"
            draft.assignments[index].checks[0].validationID = "test"
            draft.assignments[index].checks[0].commandDigest = f.manifest.assignments[index].checks[0].commandDigest
            draft.assignments[index].instructionsDigest = WorkflowDigest.hash(Data("instructions".utf8))
        }
        #expect(throws: WorkflowStudyDraftIssue.self) { try draft.manifest(workflows: workflows) }
        for index in draft.providers.indices {
            draft.providers[index].model = "synthetic-model"; draft.providers[index].effort = "high"
            draft.providers[index].cliVersion = "synthetic-v1"
            draft.providers[index].executableDigest = WorkflowDigest.hash(Data("executable".utf8))
        }
        let manifest = try draft.manifest(workflows: workflows)
        let saved = try await workspace.registerMeasurementStudy(manifest)
        #expect(saved.manifest == manifest)
        #expect(saved.manifest.assignments.allSatisfy { $0.configuration?.executionBounds?.retrospectiveCallTimeoutSeconds == 600 })
        #expect(try await workspace.measurementDataset(studyID: saved.id).observations.allSatisfy { !$0.isSettled && $0.usage.allSatisfy { $0.configurationDigest == nil } })
        await workspace.close()
    }
}

private struct StudyUIFixture {
    let root: URL
    let manifest: WorkflowStudyManifest
    init() throws {
        root = URL(fileURLWithPath: RuntimePath.canonical(FileManager.default.temporaryDirectory.appendingPathComponent("study-ui-\(UUID())")))
        let store = try WorkflowStore.open(storageDirectory: root); defer { store.close() }
        let pair = UUID(), a = WorkflowStudyBlock(pairID: pair, condition: .manual, durationSeconds: 7200)
        let b = WorkflowStudyBlock(pairID: pair, condition: .workflow, durationSeconds: 7200)
        var assignments: [WorkflowStudyAssignment] = []
        for block in [a, b] {
            let project = WorkflowProject(repositoryIdentity: "study-synthetic-\(block.id)", targetRef: "refs/heads/main", isSynthetic: true)
            let workflow = WorkflowRecord(projectID: project.id, goal: "합성 사전 등록 작업")
            try store.saveProject(project); try store.createWorkflow(workflow)
            assignments.append(.init(blockID: block.id, workflowID: workflow.id, projectID: project.id,
                baseOID: String(repeating: "a", count: 40), requirements: ["고정 요구사항"], rubricVersion: 1,
                checks: [.init(validationID: "test", commandDigest: WorkflowDigest.hash(Data("test".utf8)), fixedFiles: [:])]))
        }
        manifest = .init(protocolVersion: 1, protocolText: "합성 사전 조건", assignmentSeed: 7,
            appVersion: "synthetic-ui", blocks: [a, b], assignments: assignments)
    }
    func remove() { try? FileManager.default.removeItem(at: root) }
}

private actor StudyControlledEngine: WorkflowStudyEngine {
    let workspace: WorkflowWorkspace
    var writes = 0
    var failWrite: Bool?
    var failingReads = false
    var cancelResponse = false
    var candidatePreview: WorkflowIntegrationPreview?
    var hold = false
    var held: CheckedContinuation<Void, Never>?
    init(workspace: WorkflowWorkspace) { self.workspace = workspace }
    func failNextWrite(afterCommit: Bool) { failWrite = afterCommit }
    func failReads(_ value: Bool) { failingReads = value }
    func cancelNextResponse() { cancelResponse = true }
    func snapshot(observing: Bool) async throws -> WorkflowWorkspaceSnapshot { try await workspace.snapshot(observing: observing) }
    func measurementStudies() async throws -> [WorkflowMeasurementStudy] {
        if failingReads { throw WorkflowError.conflict }
        return try await workspace.measurementStudies()
    }
    func performMeasurementCommand(_ command: WorkflowStudyCommand) async throws -> WorkflowMeasurementStudy {
        writes += 1
        let fault = failWrite; failWrite = nil
        if fault == false { throw WorkflowStoreError.storageBlocked }
        let value = try await workspace.performMeasurementCommand(command)
        if cancelResponse { cancelResponse = false; withUnsafeCurrentTask { $0?.cancel() } }
        if fault == true { throw WorkflowStoreError.storageBlocked }
        return value
    }
    func holdInspection() { hold = true }
    func waitForInspection() async throws {
        let deadline = ContinuousClock.now.advanced(by: .seconds(5))
        while held == nil && ContinuousClock.now < deadline { await Task.yield() }
        try #require(held != nil)
    }
    func releaseInspection() { held?.resume(); held = nil }
    func measurementCandidates(studyID: UUID, trialID: UUID) async throws -> [WorkflowStudyCandidate] {
        if hold { hold = false; await withCheckedContinuation { held = $0 } }
        if let preview = candidatePreview {
            return [.init(target: .init(candidate: preview.candidate, stepID: preview.dispatch.attempt.stepID,
                attemptID: preview.dispatch.attempt.id), validations: preview.validations)]
        }
        return try await workspace.measurementCandidates(studyID: studyID, trialID: trialID)
    }
    func manualMeasurementEnvelope(studyID: UUID, trialID: UUID) async throws -> WorkflowManualUsageEnvelope {
        try await workspace.manualMeasurementEnvelope(studyID: studyID, trialID: trialID)
    }
    func provideCandidate(_ trial: WorkflowStudyAssignment) throws -> WorkflowIntegrationPreview {
        let digest = WorkflowDigest.hash(Data("synthetic UI evidence".utf8)), identity = RuntimeFileIdentity(path: "/private/tmp/study-ui-only", device: 0, inode: 0)
        let attempt = WorkflowAttempt(stepID: UUID(), planID: UUID(), provider: .claude, role: .review)
        let dispatch = WorkflowDispatch(workflowID: trial.workflowID, projectID: trial.projectID, planDigest: digest, attempt: attempt,
            reservation: .init(attemptID: attempt.id, inputArtifactIDs: [], scheduledAt: Date(), deadline: Date().addingTimeInterval(600), ordinal: 1))
        let candidate = WorkflowGitCandidate(projectID: trial.projectID, workflowID: trial.workflowID, planDigest: digest,
            baseOID: trial.baseOID, commitOID: String(repeating: "b", count: 40), treeOID: String(repeating: "c", count: 40),
            artifactIDs: [], sinkArtifactIDs: [], composition: [], ref: "refs/ploc/test")
        let target = WorkflowCandidateValidationTarget(candidate: candidate, stepID: attempt.stepID, attemptID: attempt.id)
        let review = WorkflowClaudeReview(result: .init(schemaVersion: 1, binding: .init(planHash: digest, baseOID: trial.baseOID,
            instructionVersion: 1, testConfigurationVersion: 1, manifestDigest: digest), coverage: .init(complete: true, omissions: []),
            findings: [], verdict: .accept), sessionID: "synthetic", effectiveModel: nil, rawDigest: digest, source: .synthetic)
        let result = WorkflowCandidateValidationResult(id: UUID(), artifact: target, validationID: "test", commandDigest: trial.checks[0].commandDigest,
            executable: URL(fileURLWithPath: identity.path), arguments: [], directory: URL(fileURLWithPath: identity.path), environment: [:],
            timeout: 1, startedAt: Date(), finishedAt: Date(), process: nil, outcome: .passed, timedOut: false, cancelled: false,
            exitCode: 0, terminationConfirmed: true, stdout: Data(), stderr: Data(), truncated: false, failure: nil)
        let value = WorkflowIntegrationPreview(dispatch: dispatch, candidate: candidate,
            changes: .init(projectID: trial.projectID, artifact: nil, artifactIDs: [], baseOID: trial.baseOID,
                candidateOID: candidate.commitOID, targetOID: trial.baseOID, diff: "synthetic", files: []), review: review, validations: [result], decision: nil,
            target: .init(checkout: identity.path, targetRef: "refs/heads/main", expectedOID: trial.baseOID, indexTreeOID: trial.baseOID,
                repository: identity, administrative: identity, common: identity, registrationDigest: digest, indexDigest: digest), sampledAt: Date())
        candidatePreview = value; return value
    }
}
