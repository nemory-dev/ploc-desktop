import Foundation
import PlocCore
import Testing
@testable import PlocRuntime

/// The complete manual lifecycle with a full source record and explicitly selected P7 input.
/// The draft covers only the selected evidence, not every preserved source body.
/// The unrun B assignments remain in the denominator.
@Suite(.serialized) struct WorkflowEndToEndTests {
    @Test func manualAuthoringFixtureCanReopenBeforeInput() async throws {
        let f = try await ManualEndToEndFixture.make()
        var exported = false
        defer { if !exported { f.remove() } }
        for _ in 0..<2 {
            let workspace = try await f.open()
            #expect(try await workspace.planningProjects().count == 2)
            let snapshot = try await workspace.snapshot(observing: false)
            #expect(snapshot.workflows.isEmpty && snapshot.commands.isEmpty)
            #expect(try await workspace.measurementStudies().isEmpty)
            #expect(try await workspace.retrospectives().isEmpty)
            #expect(try await workspace.retrospectiveCalls().isEmpty)
            for project in f.projects {
                #expect(project.reviewEnabled == true && project.e2eCommand?.id == "e2e")
                #expect(try f.draft(project).plan.steps.count == 6)
                _ = try await project.scope()
            }
            await workspace.close()
        }
        if let output = ProcessInfo.processInfo.environment["PLOC_WORKFLOW_AUTHORING_UI_EXPORT"] {
            try WorkflowDigest.encode(["configuration": f.config.path, "storage": f.storage.path,
                "project0": f.projects[0].project.repositoryIdentity, "project1": f.projects[1].project.repositoryIdentity,
                "createdAt": Date().ISO8601Format()]).write(to: URL(fileURLWithPath: output))
            exported = true
        }
    }

    @Test func manualTwoProjectDiamondPreservesGatesAndSettlesExplicitRetrospectiveSelection() async throws {
        let f = try await ManualEndToEndFixture.make(); defer { f.remove() }
        try await f.grant {
            var workspace = try await f.open()
            var stage = "사전 등록"
            do {
                var drafts: [WorkflowManualDraftRequest] = [], assignments: [WorkflowStudyAssignment] = []
                let pair = UUID(), manual = UUID(), automatic = UUID()
                for project in f.projects {
                    let request = try f.draft(project)
                    let record = try await workspace.createManualMeasurementDraft(request)
                    let other = try await workspace.createWorkflow(projectID: project.id, goal: "미실행 비교 조건")
                    let scope = try await project.scope(), command = project.commands[0]
                    let identity = try RuntimeFileIdentity.capture(command.executable, directory: false)
                    let check = try WorkflowStudyCheck(validationID: command.id,
                        commandDigest: WorkflowDigest.hash(WorkflowDigest.encode(WorkflowValidationRunner.RegisteredCommand(
                            command: command, executable: identity, digest: WorkflowRegistration.digest(identity)))), fixedFiles: [:])
                    for (id, block) in [(record.id, manual), (other, automatic)] {
                        assignments.append(.init(blockID: block, workflowID: id, projectID: project.id,
                            baseOID: scope.baseOID, requirements: ["두 분기와 합류 결과"], rubricVersion: 1, checks: [check]))
                    }
                    drafts.append(request)
                }
                let manifest = WorkflowStudyManifest(protocolVersion: 1, protocolText: "두 프로젝트 수동 diamond 합성 검증",
                    assignmentSeed: 18, appVersion: "synthetic", blocks: [
                        .init(id: manual, pairID: pair, condition: .manual, durationSeconds: 7200),
                        .init(id: automatic, pairID: pair, condition: .workflow, durationSeconds: 7200)], assignments: assignments)
                _ = try await workspace.registerMeasurementStudy(manifest)
                let started = try await workspace.startMeasurementBlock(studyID: manifest.id, blockID: manual, requestID: UUID(), expectedRevision: 0)
                let blockStart = try #require(started.startedAt(blockID: manual))
                let trials = try drafts.map { draft in try #require(assignments.first { $0.workflowID == draft.workflowID }) }
                for (draft, trial) in zip(drafts, trials) {
                    try await workspace.beginManualMeasurement(studyID: manifest.id, trialID: trial.id, planID: draft.plan.id, expectedRevision: 0)
                    _ = try await workspace.prepareManualExecutionResources(draft.workflowID,
                        expectedRevision: f.revision(workspace, draft.workflowID), documentContracts: [f.contract])
                }
                var candidates: [(WorkflowDispatch, WorkflowCandidateReviewPreparation)] = []
                var completedRetrospectives: [WorkflowRetrospectiveCall] = []
                for (index, draft) in drafts.enumerated() {
                    let trial = trials[index], steps = draft.plan.steps
                    stage = "프로젝트 \(index): 계획 문서"
                    let document = try await f.produce(workspace, manifest: manifest, trial: trial, step: steps[0], inputs: [], prompt: "계획 문서 작성")
                    stage = "프로젝트 \(index): 앞쪽 검토"
                    let front = try await f.review(workspace, manifest: manifest, trial: trial, step: steps[1], inputs: [document.id], purpose: .plan)
                    #expect(front.planReviewPreparation != nil && front.candidatePreparation == nil)
                    #expect(front.context.inputs.contains { $0.text.contains("합성 계획의 원문") })
                    let request = try #require(try await workspace.inspect(draft.workflowID).reviews.first { $0.dispatch == front.dispatch }?.request)
                    #expect(request.purpose == .plan && request.blockers.isEmpty)
                    await #expect(throws: (any Error).self) {
                        try await f.reserve(workspace, manifest: manifest, trial: trial, step: steps[2], inputs: [front.dispatch.attempt.id])
                    }
                    try await workspace.decide(request, id: UUID(), action: .approve, dispositions: [], reason: "계획 문서를 확인했다")
                    let approved = try await f.record(workspace, draft.workflowID)
                    #expect(approved.execution?.results.last?.validations.isEmpty == true)
                    #expect(approved.execution?.results.last?.planReview != nil)
                    stage = "프로젝트 \(index): 두 분기와 명시 합류"
                    let left = try await f.produce(workspace, manifest: manifest, trial: trial, step: steps[2],
                        inputs: [front.dispatch.attempt.id], prompt: "src/left.txt")
                    await #expect(throws: (any Error).self) {
                        try await f.reserve(workspace, manifest: manifest, trial: trial, step: steps[4], inputs: [left.id])
                    }
                    let right = try await f.produce(workspace, manifest: manifest, trial: trial, step: steps[3],
                        inputs: [front.dispatch.attempt.id], prompt: "src/right.txt")
                    let join = try await f.produce(workspace, manifest: manifest, trial: trial, step: steps[4],
                        inputs: [left.id, right.id], prompt: "src/join.txt")
                    stage = "프로젝트 \(index): 전체 후보"
                    let candidate = try await f.review(workspace, manifest: manifest, trial: trial, step: steps[5], inputs: [join.id], purpose: .candidate)
                    let preparation = try #require(candidate.candidatePreparation)
                    #expect(Set(preparation.candidate.artifactIDs) == Set([document.id, left.id, right.id, join.id]))
                    #expect(preparation.candidateValidations?.count == 1 && candidate.planReviewPreparation == nil)
                    let candidateRequest = try #require(try await workspace.inspect(draft.workflowID).reviews.first { $0.dispatch == candidate.dispatch }?.request)
                    #expect(candidateRequest.blockers.isEmpty && candidateRequest.purpose == .candidate)
                    stage = "프로젝트 \(index): 반영 전 고정 평가"
                    var study = try #require(try await workspace.measurementStudies().first)
                    let target = WorkflowCandidateValidationTarget(candidate: preparation.candidate,
                        stepID: candidate.dispatch.attempt.stepID, attemptID: candidate.dispatch.attempt.id)
                    study = try await workspace.assessMeasurementTrial(studyID: manifest.id, trialID: trial.id, requestID: UUID(),
                        expectedRevision: study.revision, target: target, criteria: [true], acceptsResult: true)
                    _ = try await workspace.evaluateMeasurementTrial(studyID: manifest.id, trialID: trial.id, requestID: UUID(),
                        expectedRevision: study.revision, resultIDs: try #require(preparation.candidateValidations).map(\.id))
                    try await workspace.decide(candidateRequest, id: UUID(), action: .approve, dispositions: [], reason: "전체 후보와 고정 검증 확인")
                    candidates.append((candidate.dispatch, preparation))
                    #expect(try await f.record(workspace, draft.workflowID).planning == nil)
                    #expect(try await f.record(workspace, draft.workflowID).execution?.results.count == 6)
                }
                stage = "반영 전 재개방"
                let before = try await workspace.snapshot(observing: false)
                #expect(before.commands.count == 12 && before.requests.count == 4)
                #expect(before.requests.allSatisfy { !$0.canAnswer && $0.receivedAt != nil })
                let studyBefore = try await workspace.measurementStudies()
                await workspace.close(); workspace = try await f.open()
                let restored = try await workspace.snapshot(observing: false)
                #expect(restored.commands.map(\.id) == before.commands.map(\.id))
                #expect(restored.commands.allSatisfy { $0.submissionStarted && !$0.holdsProviderSlot })
                #expect(try await workspace.measurementStudies() == studyBefore)
                for (index, draft) in drafts.enumerated() {
                    stage = "프로젝트 \(index): 명시 반영·E2E"
                    let dispatch = candidates[index].0
                    try await workspace.resume(draft.workflowID, revision: f.revision(workspace, draft.workflowID))
                    #expect(try await workspace.snapshot(observing: false).commands.count == 12)
                    stage = "프로젝트 \(index): 후보 변경 조회"
                    let preview = try await workspace.changes(dispatch)
                    stage = "프로젝트 \(index): 합성 반영"
                    let merged = try await workspace.applyChanges(preview)
                    #expect(merged.state == .applied)
                    stage = "프로젝트 \(index): E2E 실행"
                    let e2e = try await workspace.runE2E(merged)
                    #expect(e2e.state == (index == 0 ? .passed : .failed) && e2e.targetPreserved == true)
                    if index == 1 {
                        let followUp = try await workspace.createFailureFollowUp(merged.intent, evidence: e2e)
                        #expect(try await workspace.createFailureFollowUp(merged.intent, evidence: e2e) == followUp)
                        #expect(try await f.record(workspace, followUp).attempts.isEmpty)
                        #expect(try await f.record(workspace, followUp).failureOrigin?.sourceWorkflowID == draft.workflowID)
                    }
                    #expect(try await workspace.snapshot(observing: false).commands.count == 12)
                    stage = "프로젝트 \(index): 전체 회고 근거"
                    let captured = try await workspace.captureRetrospective(.init(workflowID: draft.workflowID,
                        expectedRevision: f.revision(workspace, draft.workflowID)))
                    #expect(captured.evidence.contains { $0.id == "e2e:\(merged.intent.id)" })
                    stage = "프로젝트 \(index): 전체 회고 호출 (\(try WorkflowDigest.encode(captured).count) bytes, 근거 \(captured.evidence.count)개)"
                    let request = try WorkflowRetrospectiveDraftRequest(record: captured)
                    #expect(try WorkflowDigest.encode(captured).count > 32_768)
                    // Full input still fails before reservation. Never replace the captured record.
                    await #expect(throws: WorkflowError.invalidValue) { try await workspace.generateRetrospective(request) }
                    #expect(try await workspace.retrospectiveCalls().count == index)
                    #expect(try await workspace.retrospectives().contains(captured))
                    // The scripted human explicitly chooses delivery, E2E, usage, the candidate
                    // result and the two answered requests. This is not size-based auto selection.
                    let selectedIDs = (["delivery:\(draft.workflowID)", "e2e:\(merged.intent.id)",
                        "usage:\(draft.workflowID)", "result:\(dispatch.attempt.id)"] +
                        before.requests.filter { $0.dispatch.workflowID == draft.workflowID }.map { "request:\($0.projection.id)" }).sorted()
                    let selected = try WorkflowRetrospectiveDraftRequest(record: captured, selectedEvidenceIDs: selectedIDs)
                    let retrospectivePreview = WorkflowRetrospectiveCall(request: selected, workflowID: draft.workflowID,
                        projectID: draft.projectID, startedAt: Date())
                    let packet = try retrospectivePreview.context(record: captured)
                    #expect(try packet.validatedPrompt().utf8.count <= 32_768)
                    let call = try await workspace.generateRetrospective(selected)
                    completedRetrospectives.append(call)
                    #expect(call.resolution?.outcome == .completed)
                    #expect(call.deadline == call.startedAt.addingTimeInterval(600))
                    #expect(call.startedAt >= blockStart && call.deadline <= blockStart.addingTimeInterval(7200))
                    #expect(Date() <= call.deadline)
                    #expect(try await workspace.generateRetrospective(selected) == call)
                    #expect(try await workspace.retrospectives().contains(captured))
                    #expect(try await workspace.archives().map(\.workflowID) == [drafts[0].workflowID])
                    if index == 1 {
                        await #expect(throws: (any Error).self) { try await workspace.archivePreview(captured.id) }
                    }
                    let usage = try #require(try await workspace.inspect(draft.workflowID).usage?.retrospectiveCalls.first)
                    #expect(usage.report?.coverage == .complete && usage.report?.inputTokens == 120)
                    #expect(usage.report?.record.configurationEvidence?.instructionVersion == 2)
                    let trial = trials[index]
                    let envelope = try await workspace.manualMeasurementEnvelope(studyID: manifest.id, trialID: trial.id)
                    #expect(envelope.calls.count == 7 && envelope.calls.filter { $0.role == .retrospective }.count == 1)
                    var study = try #require(try await workspace.measurementStudies().first)
                    study = try await workspace.importManualMeasurementUsage(envelope.encoded(), studyID: manifest.id, trialID: trial.id,
                        requestID: UUID(), expectedRevision: study.revision)
                    if index == 0 {
                        _ = try await workspace.settleMeasurementTrial(studyID: manifest.id, trialID: trial.id,
                            requestID: UUID(), expectedRevision: study.revision, externalCalls: .registeredOnly)
                    } else {
                        await #expect(throws: WorkflowError.invalidTransition) {
                            try await workspace.settleMeasurementTrial(studyID: manifest.id, trialID: trial.id,
                                requestID: UUID(), expectedRevision: study.revision, externalCalls: .registeredOnly)
                        }
                    }
                }
                stage = "내보내기와 재개방"
                let dataset = try await workspace.measurementDataset(studyID: manifest.id)
                #expect(dataset.observations.count == 4)
                #expect(dataset.observations.filter(\.isSettled).map(\.trialID) == [trials[0].id])
                #expect(dataset.observations.flatMap(\.usage).allSatisfy { $0.configurationDigest == nil })
                let package = try WorkflowMeasurementExport.make(dataset)
                let exported = f.bases[0].git.root.appendingPathComponent("public-measurement")
                try WorkflowMeasurementExport.write(package, toNewDirectory: exported)
                var savedFiles: [String: Data] = [:]
                for name in package.files.keys { savedFiles[name] = try Data(contentsOf: exported.appendingPathComponent(name)) }
                #expect(savedFiles == package.files)
                let publicData = try WorkflowMeasurementExport.verify(.init(files: savedFiles))
                #expect(publicData.observations.count == 4 && publicData.observations.filter(\.isSettled).count == 1)
                let text = package.files.values.map { String(decoding: $0, as: UTF8.self) }.joined()
                for base in f.bases { #expect(!text.contains(base.git.root.path)) }
                for trial in trials { #expect(!text.contains(trial.id.uuidString)) }
                await workspace.close(); workspace = try await f.open()
                #expect(try await workspace.measurementDataset(studyID: manifest.id) == dataset)
                #expect(try await workspace.snapshot(observing: false).commands.count == 12)
                #expect(try await workspace.retrospectives().count == 2)
                #expect(try await workspace.retrospectiveCalls() == completedRetrospectives)
                #expect(try await workspace.archives().map(\.workflowID) == [drafts[0].workflowID])
                for call in completedRetrospectives {
                    #expect(try await workspace.generateRetrospective(call.request) == call)
                }
                await workspace.close()
            } catch { Issue.record("전체 합성 fixture 단계: \(stage): \(error)"); await workspace.close(); throw error }
        }
    }
}

private struct ManualEndToEndFixture {
    let bases: [PlanningWorkspaceFixture]
    let projects: [WorkflowPlanningProject]
    var storage: URL { bases[0].storage }
    var config: URL { storage.appendingPathComponent("end-to-end.json") }
    var contract: WorkflowDocumentContract { .init(id: "test", role: .planning, requiredSections: ["approach", "checks"]) }
    static func make() async throws -> Self {
        var bases: [PlanningWorkspaceFixture] = [], projects: [WorkflowPlanningProject] = []
        for index in 0..<2 {
            let base = try await PlanningWorkspaceFixture.make(reviewStep: true, completeUsage: true)
            bases.append(base)
            let source = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
                .appendingPathComponent("fixtures/workflow/manual-e2e-provider.py")
            let executable = try planningScript(String(contentsOf: source, encoding: .utf8), name: "provider.py", root: base.git.repo)
            try await base.git.git(["add", "provider.py"])
            try await base.git.git(["-c", "user.name=Fixture", "-c", "user.email=fixture@example.invalid", "commit", "-qm", "synthetic diamond provider"])
            let implementation = try WorkflowRegistration(project: base.project.project, provider: .codex, role: .implementation,
                directory: base.git.repo, executable: executable, launcher: URL(fileURLWithPath: base.project.implementation.launcher.path))
            let check = try planningScript("""
            import pathlib,sys
            files=list(pathlib.Path('src').glob('*.txt'))
            assert files and all(p.read_text() for p in files)
            if sys.argv[1:] == ['e2e']:
                assert all(pathlib.Path('src', p+'.txt').is_file() for p in ['left','right','join'])
                sys.exit(\(index == 1 ? 7 : 0))
            """, name: "full-check.py", root: base.git.root)
            var project = WorkflowPlanningProject(project: base.project.project, planner: base.project.planner,
                reviewer: base.project.reviewer, implementation: implementation,
                commands: [.init(id: "test", executable: check, timeout: 5)], allowedPaths: base.project.allowedPaths,
                instructions: base.project.instructions, instructionVersion: 1, testConfigurationVersion: 1)
            project.reviewEnabled = true
            project.e2eCommand = .init(id: "e2e", executable: check, arguments: ["e2e"], timeout: 5)
            projects.append(project)
        }
        let fixture = Self(bases: bases, projects: projects)
        try RuntimeStoragePolicy.write(WorkflowWorkspaceLaunch(storageDirectory: fixture.storage, registrations: [], planningProjects: projects,
            retrospectiveRegistrations: bases.map(\.retrospective)), at: fixture.config)
        return fixture
    }
    func draft(_ project: WorkflowPlanningProject) throws -> WorkflowManualDraftRequest {
        let document = WorkflowStep(role: .planning, allowedPaths: ["src"], validationIDs: ["test"])
        let front = WorkflowStep(role: .review, dependencies: [document.id], allowedPaths: ["src"], validationIDs: ["test"])
        let left = WorkflowStep(role: .implementation, dependencies: [front.id], allowedPaths: ["src/left.txt"], validationIDs: ["test"])
        let right = WorkflowStep(role: .implementation, dependencies: [front.id], allowedPaths: ["src/right.txt"], validationIDs: ["test"])
        let join = WorkflowStep(role: .implementation, dependencies: [left.id, right.id], allowedPaths: ["src/join.txt"], validationIDs: ["test"])
        let candidate = WorkflowStep(role: .review, dependencies: [join.id], allowedPaths: ["src"], validationIDs: ["test"])
        return try .init(workflowID: UUID(), projectID: project.id, goal: "두 프로젝트 diamond", planID: UUID(),
            steps: [document, front, left, right, join, candidate])
    }
    func open() async throws -> WorkflowWorkspace {
        try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: storage, syntheticConfiguration: config))
    }
    func record(_ workspace: WorkflowWorkspace, _ id: UUID) async throws -> WorkflowRecord {
        try #require(try await workspace.snapshot(observing: false).workflows.first { $0.id == id })
    }
    func revision(_ workspace: WorkflowWorkspace, _ id: UUID) async throws -> UInt64 { try await record(workspace, id).revision }
    func reserve(_ workspace: WorkflowWorkspace, manifest: WorkflowStudyManifest, trial: WorkflowStudyAssignment,
                 step: WorkflowStep, inputs: [UUID]) async throws -> WorkflowDispatch {
        try await workspace.reserveManualMeasurement(studyID: manifest.id, trialID: trial.id, stepID: step.id,
            inputArtifactIDs: inputs.sorted { $0.uuidString < $1.uuidString }, callID: UUID(), expectedRevision: revision(workspace, trial.workflowID))
    }
    func produce(_ workspace: WorkflowWorkspace, manifest: WorkflowStudyManifest, trial: WorkflowStudyAssignment,
                 step: WorkflowStep, inputs: [UUID], prompt: String) async throws -> WorkflowArtifactReference {
        let dispatch = try await reserve(workspace, manifest: manifest, trial: trial, step: step, inputs: inputs)
        let input = try #require(try await workspace.prepareManualExecutionInput(dispatch,
            expectedRevision: revision(workspace, trial.workflowID), prompt: prompt).input)
        #expect(Set(input.context.manifest.artifacts.map(\.id)) == Set(inputs))
        if prompt == "src/left.txt" || prompt == "src/right.txt" {
            #expect(input.context.inputs.contains { $0.text.contains("합성 계획의 원문") })
            #expect(input.context.inputs.contains { $0.text.contains("계획 문서를 확인했다") })
        }
        let before = try await workspace.snapshot(observing: false).commands.count
        try await submit(workspace, input)
        let result = try await workspace.finalizeManualExecutionInput(dispatch, expectedRevision: revision(workspace, trial.workflowID))
        #expect(try await workspace.snapshot(observing: false).commands.count == before)
        try #require(try await record(workspace, trial.workflowID).attempts.first { $0.id == dispatch.attempt.id }?.outcome == .succeeded)
        return try #require(result.artifact)
    }
    func review(_ workspace: WorkflowWorkspace, manifest: WorkflowStudyManifest, trial: WorkflowStudyAssignment,
                step: WorkflowStep, inputs: [UUID], purpose: WorkflowManualReviewPurpose) async throws -> WorkflowManualExecutionInput {
        let dispatch = try await reserve(workspace, manifest: manifest, trial: trial, step: step, inputs: inputs)
        let input = try #require(try await workspace.prepareManualReviewInput(dispatch,
            expectedRevision: revision(workspace, trial.workflowID), prompt: "선택한 \(purpose.rawValue) 근거 검토", purpose: purpose).input)
        try await submit(workspace, input)
        return input
    }
    func submit(_ workspace: WorkflowWorkspace, _ input: WorkflowManualExecutionInput) async throws {
        try await CommandExecutionPolicy.$allowedTestExecutables.withValue(CommandExecutionPolicy.allowedTestExecutables.union([input.registration.executable.path])) {
            try await workspace.submitManualMeasurement(input)
            let deadline = ContinuousClock.now.advanced(by: .seconds(15))
            var answered = Set<UUID>()
            while ContinuousClock.now < deadline {
                let snapshot = try await workspace.snapshot(observing: false)
                for request in snapshot.requests where request.canAnswer && !answered.contains(request.id) {
                    #expect(request.dispatch == input.dispatch)
                    let original = try await workspace.requestSource(request)
                    #expect(original.receivedAt != nil && original.approval.scope == request.approval.scope)
                    _ = try await workspace.answer(request, commandID: UUID(), allow: true,
                        answers: request.approval.questions.isEmpty ? [:] : ["q": "fixture-answer"])
                    answered.insert(request.id)
                }
                if snapshot.commands.first(where: { $0.id == input.dispatch.attempt.id })?.holdsProviderSlot == false { return }
                try await Task.sleep(for: .milliseconds(20))
            }
            throw WorkflowArtifactError.incomplete
        }
    }
    func grant<T>(_ body: () async throws -> T) async rethrows -> T {
        let paths = projects.flatMap { [$0.planner.executable.path, $0.reviewer.executable.path, $0.implementation.launcher.path] + $0.commands.map { $0.executable.path } }
        return try await CommandExecutionPolicy.$allowedTestExecutables.withValue(Set(paths + bases.map { $0.retrospective.executable.path } + ["/usr/bin/sandbox-exec"]), operation: body)
    }
    func remove() { bases.forEach { $0.git.remove() } }
}
