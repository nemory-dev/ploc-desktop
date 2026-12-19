import AppKit
import SwiftUI
import Foundation
import PlocCore
import Testing
@testable import PlocRuntime
@testable import PlocDesktop

@MainActor struct WorkflowArchiveViewTests {
    @Test func archiveViewRendersSavedReceiptAndAppRefreshesActiveList() async throws {
        let engine = try ArchiveUIEngine(mode: "automatic")
        let model = WorkflowRetrospectiveDraftModel(engine: engine, record: engine.record)
        let app = WorkflowAppModel(engine: engine, interval: .seconds(60))
        await app.open(); await model.load()
        #expect(app.snapshot?.activeWorkflows.count == 1)
        let archive = try #require(model.archive)
        let renderer = ImageRenderer(content: WorkflowArchiveView(model: archive)
            .padding(20).frame(width: 760).background(Color(nsColor: .windowBackgroundColor))
            .environment(\.locale, Locale(identifier: "ko_KR")))
        renderer.scale = 2
        func rendered() throws -> Data {
            let image = try #require(renderer.cgImage)
            return try #require(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
        }
        let before = try rendered()
        await model.generate(); await app.refresh()
        let after = try rendered()
        #expect(before != after && archive.saved != nil)
        #expect(app.snapshot?.activeWorkflows.isEmpty == true && app.workflows.count == 1)
        #expect(app.snapshot?.archivedWorkflowIDs == [engine.record.capture.workflowID])
        if let path = ProcessInfo.processInfo.environment["PLOC_WORKFLOW_ARCHIVE_RENDER_DIRECTORY"] {
            let directory = URL(fileURLWithPath: path)
            try before.write(to: directory.appendingPathComponent("archive-before.png"))
            try after.write(to: directory.appendingPathComponent("archive-after.png"))
        }
        #expect(await app.prepareToQuit())
    }
    @Test(arguments: ["automatic", "automatic-pending", "automatic-read-error"])
    func completedRetrospectiveRefreshesSharedArchiveModel(mode: String) async throws {
        let engine = try ArchiveUIEngine(mode: mode)
        let model = WorkflowRetrospectiveDraftModel(engine: engine, record: engine.record)
        await model.load(); await model.generate()
        if mode == "automatic-pending" { await model.refresh() }
        let archive = try #require(model.archive)
        #expect(model.latest?.resolution?.outcome == .completed && model.loaded && model.error == nil)
        if mode == "automatic-read-error" { #expect(archive.saved == nil && archive.error != nil) }
        else { #expect(archive.saved?.workflowID == engine.record.capture.workflowID && archive.error == nil) }
        #expect(await engine.generations == 1)
    }
    @Test func completionDuringOldArchiveReadQueuesFreshRead() async throws {
        let engine = try ArchiveUIEngine(mode: "automatic")
        let model = WorkflowRetrospectiveDraftModel(engine: engine, record: engine.record)
        await model.load()
        let archive = try #require(model.archive)
        await engine.delayNextRead()
        let reading = Task { await archive.load() }
        await engine.waitForRead()
        await model.generate()
        await engine.releaseRead()
        await reading.value
        #expect(model.latest?.resolution?.outcome == .completed && model.error == nil)
        #expect(archive.saved?.workflowID == engine.record.capture.workflowID)
        #expect(await engine.generations == 1)
    }
    @Test func archiveUIReadsEvidenceThenArchivesAndKeepsHistory() async throws {
        let engine = try ArchiveUIEngine(), model = WorkflowArchiveModel(engine: engine, record: engine.record)
        await model.load(); await model.inspect()
        #expect(model.preview != nil && model.saved == nil)
        await model.archive()
        #expect(model.saved != nil && model.pending == nil)
        await model.load(); await model.archive()
        #expect(model.saved != nil && model.error == nil)
        #expect(await engine.writes == 1)
    }
    @Test(arguments: ["saved-error", "unsaved-error", "foreign", "foreign-workflow", "cancelled"])
    func archiveUIUncertainWriteOnlyReadsOriginalResult(mode: String) async throws {
        let engine = try ArchiveUIEngine(mode: mode), model = WorkflowArchiveModel(engine: engine, record: engine.record)
        await model.inspect(); await model.archive()
        #expect(model.pending != nil && model.error != nil && model.saved == nil)
        await model.archive(); await model.inspect()
        #expect(await engine.writes == 1)
        await model.load()
        if mode.hasPrefix("foreign") { #expect(model.pending != nil && model.saved == nil && model.error != nil) }
        else {
            #expect(model.pending == nil && model.error == nil)
            #expect((model.saved != nil) == (mode != "unsaved-error"))
        }
        #expect(await engine.writes == 1)
    }
}

/// UI transport fixture only; runtime/termination authorization is tested separately.
private actor ArchiveUIEngine: WorkflowArchiveEngine, WorkflowRetrospectiveDraftEngine, WorkflowAppEngine {
    let record: WorkflowRetrospectiveRecord
    let preview: WorkflowArchivePreview
    let mode: String
    var values: [WorkflowArchiveRecord] = []
    func snapshot(observing: Bool) async throws -> WorkflowWorkspaceSnapshot {
        .init(workflows: [preview.workflow], commands: [], issues: [], sampledAt: Date(), archivedWorkflowIDs: Set(values.map(\.workflowID)))
    }
    func inspect(_ workflowID: UUID) async throws -> WorkflowWorkspaceDetail { throw WorkflowError.invalidTransition }
    func confirm(_ recovery: WorkflowWorkspaceRecovery, confirmation: WorkflowTerminationConfirmation) async throws { throw WorkflowError.invalidTransition }
    func decide(_ request: WorkflowCandidateReviewRequest, id: UUID, action: WorkflowCandidateReviewDecision.Action,
                dispositions: [WorkflowReviewDisposition], reason: String) async throws { throw WorkflowError.invalidTransition }
    func pause(_ workflowID: UUID, revision: UInt64) async throws { throw WorkflowError.invalidTransition }
    func stop(_ workflowID: UUID, revision: UInt64) async throws { throw WorkflowError.invalidTransition }
    func close() async {}
    var writes = 0, generations = 0
    var calls: [WorkflowRetrospectiveCall] = []
    private var delay = false
    private var waiting: CheckedContinuation<Void, Never>?
    private var reader: CheckedContinuation<Void, Never>?
    func delayNextRead() { delay = true }
    func waitForRead() async {
        if reader != nil { return }
        await withCheckedContinuation { waiting = $0 }
    }
    func releaseRead() { reader?.resume(); reader = nil }
    func retrospectiveCalls() async throws -> [WorkflowRetrospectiveCall] { calls }
    func retrospectiveProjectIDs() async throws -> Set<UUID> { [record.projectID] }
    func generateRetrospective(_ request: WorkflowRetrospectiveDraftRequest) async throws -> WorkflowRetrospectiveCall {
        generations += 1
        calls = [.init(request: request, workflowID: record.capture.workflowID, projectID: record.projectID, startedAt: Date())]
        if mode != "automatic-pending" { completeDraft() }
        return calls[0]
    }
    func refreshRetrospective(_ id: UUID) async throws -> WorkflowRetrospectiveCall {
        completeDraft(); return calls[0]
    }
    private func completeDraft() {
        let item = record.evidence[0], request = calls[0].request
        calls[0].resolution = .init(outcome: .completed, evidenceDigest: item.digest, message: "저장된 회고",
            draft: .init(requestID: request.id, recordDigest: request.recordDigest,
                observations: [.init(id: "o1", text: "관찰", citations: [.init(evidenceID: item.id, digest: item.digest, quote: "result")])],
                hypotheses: [], limitations: []))
        values = [.init(id: request.id, preview: preview)]
    }
    init(mode: String = "normal") throws {
        self.mode = mode
        let workflow = WorkflowRecord(projectID: UUID(), goal: "합성 보관 화면")
        let digest = WorkflowDigest.hash(Data())
        let attempt = WorkflowAttempt(stepID: UUID(), planID: UUID(), provider: .claude, role: .review)
        let dispatch = WorkflowDispatch(workflowID: workflow.id, projectID: workflow.projectID, planDigest: digest, attempt: attempt,
            reservation: .init(attemptID: attempt.id, inputArtifactIDs: [], scheduledAt: Date(), deadline: Date().addingTimeInterval(60), ordinal: 1))
        let merge = archiveUIMerge(dispatch)
        record = try .init(capture: .init(workflowID: workflow.id, expectedRevision: 0), projectID: workflow.projectID,
            goal: workflow.goal, workflowState: .draft, capturedAt: Date(), sourceDigest: digest,
            evidence: [.init(id: "unit", kind: .result, sourceIDs: ["unit"], title: "합성 결과", value: "result")], issues: [])
        preview = try .init(workflow: workflow, recordID: record.id, recordDigest: record.digest, callID: UUID(), callDigest: digest,
            sourceDigest: digest, terminationDigest: digest, merge: merge.intent, mergeJournalDigest: digest,
            e2e: .init(mergeID: merge.intent.id, candidateOID: merge.intent.candidate.commitOID, state: .passed, targetPreserved: true,
                command: nil, commands: [], failure: nil, worktree: nil))
    }
    func archives() async throws -> [WorkflowArchiveRecord] {
        let snapshot = values
        if delay {
            delay = false
            await withCheckedContinuation { reader = $0; waiting?.resume(); waiting = nil }
        }
        if mode == "automatic-read-error", generations > 0 { throw WorkflowStoreError.storageBlocked }
        return snapshot
    }
    func archivePreview(_ recordID: UUID) async throws -> WorkflowArchivePreview { preview }
    func archive(_ shown: WorkflowArchivePreview, requestID: UUID) async throws -> WorkflowArchiveRecord {
        writes += 1
        var value = WorkflowArchiveRecord(id: requestID, preview: shown)
        if mode.hasPrefix("foreign") {
            var object = try #require(JSONSerialization.jsonObject(with: WorkflowDigest.encode(value)) as? [String: Any])
            var fields = try #require(object["preview"] as? [String: Any])
            if mode == "foreign-workflow" {
                var workflow = try #require(fields["workflow"] as? [String: Any]); workflow["id"] = UUID().uuidString
                fields["workflow"] = workflow
            } else { fields["recordID"] = UUID().uuidString }
            object["preview"] = fields
            value = try JSONDecoder().decode(WorkflowArchiveRecord.self, from: JSONSerialization.data(withJSONObject: object))
        }
        if mode != "unsaved-error" { values = [value] }
        if mode.hasSuffix("error") { throw WorkflowError.conflict }
        if mode == "cancelled" { throw CancellationError() }
        return value
    }
}

private func archiveUIMerge(_ dispatch: WorkflowDispatch) -> WorkflowMergeSnapshot {
        let identity = RuntimeFileIdentity(path: "/private/tmp/synthetic-ui-only", device: 0, inode: 0)
        let digest = String(repeating: "a", count: 64), oid = String(repeating: "b", count: 40)
        let candidate = WorkflowGitCandidate(projectID: dispatch.projectID, workflowID: dispatch.workflowID, planDigest: dispatch.planDigest,
            baseOID: oid, commitOID: oid, treeOID: oid, artifactIDs: [], sinkArtifactIDs: [], composition: [], ref: "refs/ploc/test")
        let snapshot = WorkflowReviewRequestSnapshot(dispatch: dispatch, runtime: .init(workspaceID: UUID(), runID: UUID(), generation: UUID()),
            preparationDigest: digest, reviewDigest: digest, directory: identity,
            source: .init(root: identity, parent: identity, bindingDigest: digest, responseDigest: digest))
        let decision = WorkflowCandidateReviewDecision(id: UUID(), action: .approve, dispositions: [], reason: "UI fixture", decidedAt: Date(),
            result: .init(attemptID: dispatch.attempt.id, artifact: nil, validations: []), snapshot: snapshot)
        let intent = WorkflowMergeIntent(id: UUID(), dispatch: dispatch, candidate: candidate,
            target: .init(checkout: identity.path, targetRef: "refs/heads/main", expectedOID: oid, indexTreeOID: oid,
                repository: identity, administrative: identity, common: identity, registrationDigest: digest, indexDigest: digest),
            decision: decision, approvedAt: Date(), launcher: identity, launcherDigest: digest, gitExecutable: identity, gitDigest: digest)
        return .init(intent: intent, state: .applied, journalDigest: digest, message: "합성 UI 반영됨")
    }
