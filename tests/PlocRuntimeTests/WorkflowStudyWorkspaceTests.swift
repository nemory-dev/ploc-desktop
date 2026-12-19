import Foundation
import PlocCore
import Testing
@testable import PlocRuntime

struct WorkflowStudyWorkspaceTests {
    @Test(arguments: [false, true])
    func workspaceSettlementUsesOriginalPlanningExecutionReviewRetrospectiveAndTermination(pinned: Bool) async throws {
        let request = pinned ? WorkflowModelRequest(model: "synthetic-model", effort: "high") : nil
        let f = try await PlanningWorkspaceFixture.make(reviewStep: true, completeUsage: true, modelRequest: request, observeCLIVersion: pinned); defer { f.git.remove() }
        var project = f.project
        project.e2eCommand = .init(id: "e2e", executable: project.commands[0].executable, timeout: 5)
        try RuntimeStoragePolicy.write(WorkflowWorkspaceLaunch(storageDirectory: f.storage, registrations: [], planningProjects: [project],
            retrospectiveRegistrations: [f.retrospective]), at: f.config)
        try await f.grant {
            var workspace = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.storage, syntheticConfiguration: f.config))
            var stage = "사전 등록"
            do {
                let id = try await workspace.createWorkflow(projectID: project.id, goal: "합성 전체 정산")
                let baseline = try await workspace.createWorkflow(projectID: project.id, goal: "미실행 수동 대조군")
                let original = try await workspace.inspect(id).workflow
                let scope = try #require(original.planning?.scope), pair = UUID(), block = UUID(), manual = UUID()
                let executable = try RuntimeFileIdentity.capture(project.commands[0].executable, directory: false)
                let registered = WorkflowValidationRunner.RegisteredCommand(command: project.commands[0], executable: executable,
                    digest: try WorkflowRegistration.digest(executable))
                let check = WorkflowStudyCheck(validationID: "test", commandDigest: try WorkflowDigest.hash(WorkflowDigest.encode(registered)), fixedFiles: [:])
                let configuration = try WorkflowStudyConfiguration(providers: [project.planner, project.implementation, project.reviewer, f.retrospective].map {
                    .init(role: $0.role, provider: $0.provider, requestedModel: "synthetic-model", effort: "high", cliVersion: "synthetic-v1",
                        executableDigest: $0.executableDigest)
                }, policy: original.policy, instructionVersion: scope.instructionVersion,
                    instructionsDigest: WorkflowDigest.hash(try WorkflowDigest.encode(scope.instructions)),
                    reviewCheckpoints: [.plan, .candidate], cacheState: .unobserved,
                    executionBounds: pinned ? .init(planningCallTimeoutSeconds: 600, retrospectiveCallTimeoutSeconds: 600) : nil,
                    retrospectiveInstructions: pinned ? .retrospective() : nil)
                let manifest = WorkflowStudyManifest(protocolVersion: 1, protocolText: "합성 동일 절차; 관측 완전성만 검증", assignmentSeed: 3,
                    appVersion: "synthetic-v1", blocks: [.init(id: block, pairID: pair, condition: .workflow, durationSeconds: 7200),
                        .init(id: manual, pairID: pair, condition: .manual, durationSeconds: 7200)],
                    assignments: [id, baseline].enumerated().map { index, workflowID in
                        .init(blockID: index == 0 ? block : manual, workflowID: workflowID, projectID: project.id,
                            baseOID: scope.baseOID, requirements: ["합성 요구"], rubricVersion: 1, checks: [check], configuration: configuration)
                    })
                _ = try await workspace.registerMeasurementStudy(manifest)
                _ = try await workspace.startMeasurementBlock(studyID: manifest.id, blockID: block, requestID: UUID(), expectedRevision: 0)
                stage = "계획과 실행"
                try await workspace.generatePlan(id, revision: 0)
                let approval = try await workspace.planApproval(id, dispositions: [])
                let dispatch = try #require(try await workspace.prepareApprovedPlan(approval).first)
                let preparation = try RuntimeStoragePolicy.read(WorkflowArtifactPreparation.self,
                    at: f.storage.appendingPathComponent("Workflows/v1/artifacts/preparation-\(dispatch.attempt.id).json"))
                try await CommandExecutionPolicy.$allowedTestExecutables.withValue(CommandExecutionPolicy.allowedTestExecutables.union([preparation.space.directory.appendingPathComponent("provider.py").path])) {
                    try await workspace.submitPrepared(dispatch)
                    let deadline = ContinuousClock.now.advanced(by: .seconds(90))
                    while ContinuousClock.now < deadline {
                        let snapshot = try await workspace.snapshot()
                        if snapshot.commands.count == 2 && snapshot.commands.allSatisfy({ $0.submissionStarted && !$0.holdsProviderSlot }) { break }
                        try await Task.sleep(for: .milliseconds(100))
                    }
                    stage = "후보 검토와 E2E"
                    let review = try #require(try await workspace.inspect(id).reviews.first?.request)
                    try await workspace.decide(review, id: UUID(), action: .approve, dispositions: [], reason: "합성 정산 검증")
                    let merge = try await workspace.applyChanges(workspace.changes(review.dispatch))
                    let e2e = try await workspace.runE2E(merge)
                    try #require(e2e.state == .passed)
                    await workspace.close()
                    workspace = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.storage, syntheticConfiguration: f.config))
                    await workspace.close()
                    stage = "회고"
                    // Match the existing archive fixture's bounded evidence; full large-packet support is separate.
                    let store = try WorkflowStore.open(storageDirectory: f.storage)
                    let source = try store.retrospectiveSource(id), completed = source.workflow
                    let record = WorkflowRetrospectiveRecord(capture: .init(workflowID: id, expectedRevision: completed.revision),
                        projectID: project.id, goal: completed.goal, workflowState: completed.state, capturedAt: Date(), sourceDigest: try source.digest,
                        evidence: [try .init(id: "workflow:\(id)", kind: .result, sourceIDs: [id.uuidString], title: "원래 결과", value: completed),
                            try .init(id: "e2e:\(merge.intent.id)", kind: .validation, sourceIDs: [id.uuidString], title: "E2E", value: e2e),
                            try .init(id: "merge:\(merge.intent.id)", kind: .result, sourceIDs: [id.uuidString], title: "반영", value: MergeEvidence(merge))], issues: [])
                    _ = try store.saveRetrospective(record, source: source); store.close()
                    workspace = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.storage, syntheticConfiguration: f.config))
                    let call = try await workspace.generateRetrospective(.init(record: record))
                    try #require(call.resolution?.outcome == .completed)
                    try #require(try await workspace.archives().count == 1)
                    #expect(completed.state == .paused)
                    stage = "정산"
                    let trial = manifest.assignments[0]
                    var saved = try await workspace.settleMeasurementTrial(studyID: manifest.id, trialID: trial.id, requestID: UUID(),
                        expectedRevision: 1, externalCalls: .registeredOnly)
                    let data = try await workspace.measurementDataset(studyID: manifest.id)
                    let observation = try #require(data.observations.first { $0.trialID == trial.id })
                    #expect(observation.isSettled && observation.outcome == .unknown)
                    #expect(observation.usage.first { $0.provider == .codex }?.inputTokens == 360)
                    #expect(observation.usage.first { $0.provider == .claude }?.inputTokens == 260)
                    #expect(observation.usage.allSatisfy { $0.ledgerComplete && $0.configurationDigest == nil })
                    #expect(data.observations.first { $0.trialID == manifest.assignments[1].id }?.isSettled == false)
                    let audit = try #require(try await workspace.measurementConfigurationAudits(studyID: manifest.id).first { $0.trialID == trial.id })
                    #expect(audit.calls.count == 5 && audit.calls.allSatisfy { $0.evidence != nil })
                    #expect(audit.calls.allSatisfy { $0.modelRequest == request })
                    #expect(audit.calls.allSatisfy { $0.evidence?.cliVersionEvidence?.version == (pinned ? "synthetic-v1" : nil) })
                    #expect(audit.findings.filter { $0.issue == .cliVersionUnobserved }.count == (pinned ? 0 : 5))
                    #expect(audit.findings.filter { $0.issue == .requestedModelUnobserved }.count == (pinned ? 0 : 5))
                    #expect(audit.findings.filter { $0.issue == .effortUnobserved }.count == (pinned ? 0 : 5))
                    #expect(!audit.hasMismatch)
                    #expect(Set(audit.calls.compactMap { $0.evidence?.reviewCheckpoint }) == Set([.plan, .candidate]))
                    #expect(audit.findings.contains { $0.role == .retrospective && $0.issue == .instructionScopeUnverified } == !pinned)
                    #expect(audit.calls.allSatisfy { $0.evidence?.callBounds != nil })
                    #expect(audit.findings.filter { $0.issue == .effectiveEffortUnobserved }.count == 5)
                    #expect(audit.findings.contains { $0.issue == .executionLimitsUnverified })
                    #expect(audit.findings.filter { $0.issue == .callLimitDeclarationMissing }.count == (pinned ? 0 : 3))
                    let package = try WorkflowMeasurementExport.make(data)
                    let exported = package.files.values.map { String(decoding: $0, as: UTF8.self) }.joined()
                    for call in audit.calls {
                        let evidence = try #require(call.evidence)
                        #expect(!exported.contains(evidence.executableDigest) && !exported.contains(evidence.contextManifestDigest))
                        #expect(!exported.contains(evidence.instructionsDigest))
                    }
                    #expect(!exported.contains("synthetic-model") && !exported.contains("synthetic-v1"))
                    #expect(!exported.contains("modelRequest"))
                    #expect(!exported.contains("cliVersionEvidence"))
                    #expect(!exported.contains("callBounds") && !exported.contains("executionBounds") && !exported.contains("retrospectiveInstructions"))
                    await workspace.close()
                    workspace = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.storage, syntheticConfiguration: f.config))
                    #expect(try await workspace.measurementStudies() == [saved])
                    #expect(try await workspace.measurementDataset(studyID: manifest.id).observations.first { $0.trialID == trial.id }?.isSettled == true)
                    #expect(try await workspace.inspect(id).workflow == completed)
                    #expect(try await workspace.measurementConfigurationAudits(studyID: manifest.id).first { $0.trialID == trial.id } == audit)
                    stage = "Workspace 정산 저장 장애"
                    for point in [WorkflowStoreFaultPoint.afterRecordWrite, .beforeCommit, .afterCommit] {
                        await workspace.close()
                        let fault = StudySettlementWriteFault(point)
                        workspace = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.storage,
                            syntheticConfiguration: f.config, checkpoint: { _ in }, storeFault: { try fault.check($0) }))
                        let revision = saved.revision, requestID = UUID()
                        fault.arm()
                        await #expect(throws: WorkflowStoreError.storageBlocked) {
                            try await workspace.settleMeasurementTrial(studyID: manifest.id, trialID: trial.id,
                                requestID: requestID, expectedRevision: revision, externalCalls: .registeredOnly)
                        }
                        #expect(fault.triggered)
                        await workspace.close()
                        workspace = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.storage, syntheticConfiguration: f.config))
                        #expect(try await workspace.measurementStudies().first?.revision == revision + (point == .afterCommit ? 1 : 0))
                        saved = try await workspace.settleMeasurementTrial(studyID: manifest.id, trialID: trial.id,
                            requestID: requestID, expectedRevision: revision, externalCalls: .registeredOnly)
                        #expect(saved.revision == revision + 1)
                        #expect(try await workspace.inspect(id).workflow == completed)
                    }
                    stage = "종료 근거 누락"
                    let root = f.storage.appendingPathComponent("Workflows/v1")
                    let planningCall = try #require(completed.planning?.calls.first)
                    let files = try #require(FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil))
                        .compactMap { $0 as? URL }
                    let e2eFile = try #require(files.first { $0.lastPathComponent == "e2e-intent-\(merge.intent.id).json" })
                    let e2eIntent = try RuntimeStoragePolicy.read(WorkflowE2EIntent.self, at: e2eFile)
                    let validation = try #require(files.first { $0.lastPathComponent.hasPrefix("validation-") && $0.pathExtension == "json" })
                    for file in [root.appendingPathComponent("planning-calls/\(planningCall.id)/child.json"),
                        root.appendingPathComponent("runtimes/\(dispatch.attempt.id)/child.json"),
                        root.appendingPathComponent("retrospective-calls/\(call.id)/child.json"), validation,
                        e2eIntent.journalFile, root.appendingPathComponent("artifacts/merge-journal-\(merge.intent.id).json")] {
                        stage = "종료 근거 누락: \(file.path.replacingOccurrences(of: root.path, with: ""))"
                        let moved = file.appendingPathExtension("hidden-for-test")
                        try FileManager.default.moveItem(at: file, to: moved)
                        await #expect(throws: (any Error).self) {
                            try await workspace.settleMeasurementTrial(studyID: manifest.id, trialID: trial.id,
                                requestID: UUID(), expectedRevision: saved.revision, externalCalls: .registeredOnly)
                        }
                        await #expect(throws: (any Error).self) { try await workspace.measurementDataset(studyID: manifest.id) }
                        try FileManager.default.moveItem(at: moved, to: file)
                        #expect(try await workspace.measurementStudies() == [saved])
                    }
                    stage = "지연 usage"
                    let usageFile = root.appendingPathComponent("runtimes/\(dispatch.attempt.id)/usage.json")
                    let bytes = try Data(contentsOf: usageFile)
                    var late = try WorkflowUsageCollector.read(at: usageFile)
                    late.finalBoundary = false; late.reasons.append(.finalScopeUnverified)
                    struct Envelope: Codable { let record: WorkflowUsageRecord; let digest: String }
                    try RuntimeStoragePolicy.write(Envelope(record: late, digest: WorkflowDigest.hash(WorkflowDigest.encode(late))), at: usageFile)
                    let incomplete = try await workspace.measurementDataset(studyID: manifest.id)
                    #expect(incomplete.observations.first { $0.trialID == trial.id }?.isSettled == false)
                    #expect(incomplete.observations.first { $0.trialID == trial.id }?.usage.first { $0.provider == .codex }?.inputTokens == 360)
                    await #expect(throws: (any Error).self) {
                        try await workspace.settleMeasurementTrial(studyID: manifest.id, trialID: trial.id,
                            requestID: UUID(), expectedRevision: saved.revision, externalCalls: .registeredOnly)
                    }
                    try bytes.write(to: usageFile)
                    #expect(try await workspace.measurementDataset(studyID: manifest.id).observations.first { $0.trialID == trial.id }?.isSettled == true)
                }
                await workspace.close()
            } catch { await workspace.close(); Issue.record("study Workspace 실패 단계: \(stage) · \(error)"); throw error }
        }
    }
}

private final class StudySettlementWriteFault: @unchecked Sendable {
    private let lock = NSLock()
    private let point: WorkflowStoreFaultPoint
    private var armed = false, fired = false
    init(_ point: WorkflowStoreFaultPoint) { self.point = point }
    var triggered: Bool { lock.withLock { fired } }
    func arm() { lock.withLock { armed = true } }
    func check(_ value: WorkflowStoreFaultPoint) throws {
        try lock.withLock {
            if armed && value == point { fired = true; armed = false; throw WorkflowStoreError.storageBlocked }
        }
    }
}
