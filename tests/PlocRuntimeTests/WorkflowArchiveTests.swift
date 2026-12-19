import Foundation
import PlocCore
import Testing
@testable import PlocRuntime

struct WorkflowArchiveTests {
    @Test(arguments: ["automatic", "explicit", "storage-fault"])
    func archiveChecksActualSyntheticChildrenAndReopensWithoutChangingResults(mode: String) async throws {
        let automatic = mode == "automatic"
        let f = try await PlanningWorkspaceFixture.make(reviewStep: true); defer { f.git.remove() }
        var project = f.project
        project.e2eCommand = .init(id: "e2e", executable: project.commands[0].executable, timeout: 5)
        try RuntimeStoragePolicy.write(WorkflowWorkspaceLaunch(storageDirectory: f.storage, registrations: [], planningProjects: [project],
            retrospectiveRegistrations: [f.retrospective]), at: f.config)
        try await f.grant {
            var workspace = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.storage, syntheticConfiguration: f.config))
            var stage = "계획 생성"
            do {
                let id = try await workspace.createWorkflow(projectID: project.id, goal: "완료 결과와 회고 보관")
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
                    stage = "검토 조회"
                    let detail = try await workspace.inspect(id)
                    let review = try #require(detail.reviews.first?.request)
                    try await workspace.decide(review, id: UUID(), action: .approve, dispositions: [], reason: "합성 보관 검증")
                    stage = "반영"
                    let merge = try await workspace.applyChanges(workspace.changes(review.dispatch))
                    stage = "E2E"
                    let e2e = try await workspace.runE2E(merge)
                    try #require(e2e.state == .passed)
                    await workspace.close()
                    workspace = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.storage, syntheticConfiguration: f.config))
                    await workspace.close()
                    // Capture the actual post-recovery state; prior running-state evidence is stale.
                    // Focused, complete result evidence keeps this archive fixture below the
                    // existing 32 KiB generator limit. It is not the full collector output.
                    stage = "근거 저장"
                    let store = try WorkflowStore.open(storageDirectory: f.storage)
                    let source = try store.retrospectiveSource(id), original = source.workflow
                    let record = WorkflowRetrospectiveRecord(capture: .init(workflowID: id, expectedRevision: original.revision),
                        projectID: project.id, goal: original.goal, workflowState: original.state, capturedAt: Date(), sourceDigest: try source.digest,
                        evidence: [try .init(id: "workflow:\(id)", kind: .result, sourceIDs: [id.uuidString], title: "저장된 전체 결과", value: original),
                            try .init(id: "e2e:\(merge.intent.id)", kind: .validation, sourceIDs: [id.uuidString], title: "E2E", value: e2e),
                            try .init(id: "merge:\(merge.intent.id)", kind: .result, sourceIDs: [id.uuidString], title: "반영", value: MergeEvidence(merge))], issues: [])
                    _ = try store.saveRetrospective(record, source: source); store.close()
                    workspace = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.storage, syntheticConfiguration: f.config))
                    await #expect(throws: (any Error).self) { try await workspace.archivePreview(record.id) }
                    stage = "회고 생성"
                    // A missing original merge journal must block automatic archival too.
                    let mergeJournalFile = f.storage.appendingPathComponent("Workflows/v1/artifacts/merge-journal-\(merge.intent.id).json")
                    let hiddenJournal = mergeJournalFile.appendingPathExtension("hidden-for-test")
                    if !automatic { try FileManager.default.moveItem(at: mergeJournalFile, to: hiddenJournal) }
                    let call = try await workspace.generateRetrospective(.init(record: record))
                    try #require(call.resolution?.outcome == .completed)
                    if automatic {
                        let saved = try #require(try await workspace.archives().first)
                        #expect(saved.preview.callID == call.id)
                        #expect(try await workspace.snapshot(observing: false).activeWorkflows.isEmpty)
                        #expect(try await workspace.generateRetrospective(call.request) == call)
                        #expect(try await workspace.refreshRetrospective(call.id) == call)
                        #expect(try await workspace.archives() == [saved])
                        await workspace.close()
                        workspace = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.storage, syntheticConfiguration: f.config))
                        #expect(try await workspace.snapshot(observing: false).workflows == [original])
                        #expect(try await workspace.snapshot(observing: false).activeWorkflows.isEmpty)
                        #expect(try await workspace.retrospectiveCalls() == [call])
                        return
                    }
                    #expect(try await workspace.archives().isEmpty)
                    #expect(try await workspace.snapshot(observing: false).issues.contains { $0.operation == "회고 저장 후 자동 보관" })
                    try FileManager.default.moveItem(at: hiddenJournal, to: mergeJournalFile)
                    stage = "보관 대조"
                    let preview = try await workspace.archivePreview(record.id)
                    let root = f.storage.appendingPathComponent("Workflows/v1")
                    let entries = try #require(FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil))
                    let files = entries.compactMap { $0 as? URL }
                    let planningCall = try #require(original.planning?.calls.first)
                    let validation = try #require(files.first { $0.lastPathComponent.hasPrefix("validation-") && $0.pathExtension == "json" })
                    let e2eFile = try #require(files.first { $0.lastPathComponent == "e2e-intent-\(merge.intent.id).json" })
                    let e2eIntent = try RuntimeStoragePolicy.read(WorkflowE2EIntent.self, at: e2eFile)
                    let mergeJournal = try #require(files.first { $0.lastPathComponent == "merge-journal-\(merge.intent.id).json" })
                    let required = [root.appendingPathComponent("planning-calls/\(planningCall.id)/child.json"),
                        root.appendingPathComponent("runtimes/\(dispatch.attempt.id)/child.json"),
                        root.appendingPathComponent("retrospective-calls/\(call.id)/child.json"),
                        validation, e2eIntent.journalFile, mergeJournal]
                    for file in required {
                        stage = "종료 근거 누락 차단: \(file.lastPathComponent)"
                        let moved = file.appendingPathExtension("hidden-for-test")
                        try FileManager.default.moveItem(at: file, to: moved)
                        do {
                            await #expect(throws: (any Error).self) { try await workspace.archive(preview, requestID: UUID()) }
                            #expect(try await workspace.archives().isEmpty)
                            #expect(try await workspace.refreshRetrospective(call.id) == call)
                            #expect(try await workspace.archives().isEmpty)
                            #expect(try await workspace.snapshot(observing: false).issues.contains { $0.operation == "회고 저장 후 자동 보관" })
                        }
                        try FileManager.default.moveItem(at: moved, to: file)
                    }
                    if mode == "storage-fault" {
                        for point in [WorkflowStoreFaultPoint.afterRecordWrite, .beforeCommit, .afterCommit] {
                            stage = "자동 보관 저장 장애: \(point)"
                            await workspace.close()
                            let fault = AutomaticArchiveWriteFault(point)
                            workspace = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.storage,
                                syntheticConfiguration: f.config, checkpoint: { _ in }, storeFault: { try fault.check($0) }))
                            fault.arm()
                            // The completed call must still be returned even when archive persistence throws.
                            #expect(try await workspace.refreshRetrospective(call.id) == call)
                            #expect(fault.triggered)
                            await #expect(throws: WorkflowStoreError.storageBlocked) { try await workspace.archives() }
                            await workspace.close()
                            workspace = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.storage, syntheticConfiguration: f.config))
                            #expect(try await workspace.retrospectiveCalls() == [call])
                            #expect(try await workspace.snapshot(observing: false).workflows == [original])
                            #expect(try await workspace.archives().count == (point == .afterCommit ? 1 : 0))
                        }
                    }
                    stage = "보관 저장"
                    let saved = try await workspace.archive(preview, requestID: UUID())
                    #expect(try await workspace.archive(preview, requestID: UUID()) == saved)
                    let snapshot = try await workspace.snapshot(observing: false)
                    #expect(snapshot.workflows == [original] && snapshot.activeWorkflows.isEmpty)
                    #expect(!snapshot.issues.contains { $0.operation == "회고 저장 후 자동 보관" })
                    #expect(try await workspace.retrospectiveCalls() == [call])
                    await workspace.close()
                    workspace = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.storage, syntheticConfiguration: f.config))
                    #expect(try await workspace.archives() == [saved])
                    #expect(try await workspace.snapshot(observing: false).activeWorkflows.isEmpty)
                    #expect(try await workspace.inspect(id).delivery?.state == .completed)
                }
                await workspace.close()
            } catch { await workspace.close(); Issue.record("보관 합성 시험 실패 단계: \(stage) · \(error)"); throw error }
        }
    }
    @Test func archiveRequiresSavedResultAndRetrospective() async throws {
        let f = try RetrospectiveFixture(); defer { f.remove() }
        let store = try f.open()
        let runtime = try WorkflowRuntimeBinding(store: store, launch: { _ in throw WorkflowError.invalidTransition })
        let workspace = WorkflowWorkspace(store: store, runtime: runtime, coordinator: try .init(store: store, driver: runtime))
        let source = try store.retrospectiveSource(f.workflow.id)
        let record = try store.saveRetrospective(f.record(source), source: source)
        await #expect(throws: (any Error).self) { try await workspace.archivePreview(record.id) }
        #expect(try await workspace.archives().isEmpty)
        #expect(try await workspace.snapshot(observing: false).workflows == [f.workflow])
        await workspace.close()
    }

    @Test func archivedFeedHidesActiveSessionButPreservesHistory() throws {
        let workflow = WorkflowRecord(projectID: UUID(), goal: "보존할 원래 결과")
        let prior = WorkflowWorkspaceSnapshot(workflows: [workflow], commands: [], issues: [], sampledAt: Date())
        var feed = WorkflowWorkspaceFeed(after: nil, sequence: 0, replacesAll: true, workflows: [workflow], commands: [], events: [])
        feed.archivedWorkflowIDs = [workflow.id]
        let snapshot = try feed.applying(to: prior)
        #expect(snapshot.workflows == [workflow])
        #expect(snapshot.archivedWorkflowIDs == [workflow.id])
        #expect(snapshot.activeWorkflows.isEmpty)
    }
}

private final class AutomaticArchiveWriteFault: @unchecked Sendable {
    private let lock = NSLock()
    private let point: WorkflowStoreFaultPoint
    private var armed = false, didTrigger = false
    init(_ point: WorkflowStoreFaultPoint) { self.point = point }
    var triggered: Bool { lock.withLock { didTrigger } }
    func arm() { lock.withLock { armed = true } }
    func check(_ value: WorkflowStoreFaultPoint) throws {
        try lock.withLock {
            if armed && value == point { didTrigger = true; throw WorkflowStoreError.storageBlocked }
        }
    }
}
