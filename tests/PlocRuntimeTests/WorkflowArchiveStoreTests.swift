import CSQLite
import Foundation
import PlocCore
import Testing
@testable import PlocRuntime

struct WorkflowArchiveStoreTests {
    @Test(arguments: [WorkflowStoreFaultPoint.afterRecordWrite, .beforeCommit, .afterCommit])
    func archiveWriteFailureNeverChangesOriginalResult(point: WorkflowStoreFaultPoint) throws {
        let f = try ArchiveStoreFixture(); defer { f.base.remove() }
        let store = try WorkflowStore.open(storageDirectory: f.base.root, fault: { if $0 == point { throw WorkflowStoreError.storageBlocked } })
        #expect(throws: WorkflowStoreError.storageBlocked) { try store.saveArchive(f.archive) }
        store.close()
        let reopened = try WorkflowStore.open(storageDirectory: f.base.root); defer { reopened.close() }
        #expect(try reopened.archives().count == (point == .afterCommit ? 1 : 0))
        #expect(try reopened.loadWorkflow(f.base.workflow.id) == f.base.workflow)
        #expect(try reopened.saveArchive(f.archive) == f.archive)
        #expect(try reopened.saveArchive(.init(id: UUID(), preview: f.archive.preview)) == f.archive)
        #expect(try reopened.workspaceFeed(after: nil).archivedWorkflowIDs == [f.base.workflow.id])
        let record = try #require(try reopened.retrospectives().first)
        let newCall = WorkflowRetrospectiveCall(request: try .init(record: record), workflowID: f.base.workflow.id,
            projectID: f.base.project.id, startedAt: Date())
        #expect(throws: WorkflowError.invalidTransition) { try reopened.reserveRetrospectiveCall(newCall) }
        #expect(try reopened.events(workflowID: f.base.workflow.id).filter { $0.kind == .workflowArchived }.count == 1)
        #expect(throws: WorkflowError.invalidTransition) {
            try reopened.updateWorkflow(f.base.workflow.id, expectedRevision: 0) { _ in }
        }
    }
    @Test func archiveRejectsChangedSourcePendingRetrospectiveAndNewCallsAfterArchive() throws {
        let f = try ArchiveStoreFixture(); defer { f.base.remove() }
        let store = try WorkflowStore.open(storageDirectory: f.base.root); defer { store.close() }
        let source = try store.retrospectiveSource(f.base.workflow.id)
        let other = try store.saveRetrospective(f.base.record(source), source: source)
        let pending = WorkflowRetrospectiveCall(request: try .init(record: other), workflowID: f.base.workflow.id,
            projectID: f.base.project.id, startedAt: Date())
        _ = try store.reserveRetrospectiveCall(pending)
        #expect(throws: WorkflowError.conflict) { try store.saveArchive(f.archive) }
        _ = try store.resolveRetrospectiveCall(pending, resolution: .init(outcome: .failed,
            evidenceDigest: f.archive.preview.terminationDigest, message: "합성 종료", draft: nil))
        #expect(throws: WorkflowError.conflict) { try store.saveArchive(f.archive) }
        #expect(try store.archives().isEmpty)
    }
    @Test(arguments: ["payload", "missing-event", "missing-record"])
    func corruptArchiveNeverRestoresAsActive(kind: String) throws {
        let f = try ArchiveStoreFixture(); defer { f.base.remove() }
        let store = try WorkflowStore.open(storageDirectory: f.base.root)
        _ = try store.saveArchive(f.archive); store.close()
        var db: OpaquePointer?
        try #require(sqlite3_open(f.base.root.appendingPathComponent("Workflows/v1/workflow.sqlite").path, &db) == SQLITE_OK)
        let sql = kind == "payload" ? "UPDATE metadata SET payload=x'00' WHERE key LIKE 'archive:%'" :
            kind == "missing-event" ? "DELETE FROM events WHERE source_event_id LIKE 'archive:%'" : "DELETE FROM metadata WHERE key LIKE 'archive:%'"
        let code = sqlite3_exec(db, sql, nil, nil, nil); sqlite3_close(db)
        try #require(code == SQLITE_OK)
        #expect(throws: WorkflowStoreError.corrupt) { try WorkflowStore.open(storageDirectory: f.base.root) }
    }
}

/// Persistence-only typed evidence. Actual runtime authorization is covered by WorkflowArchiveTests.
struct ArchiveStoreFixture {
    let base: RetrospectiveFixture
    let archive: WorkflowArchiveRecord
    init() throws {
        base = try RetrospectiveFixture()
        let store = try base.open(); defer { store.close() }
        let workflow = base.workflow, d = WorkflowDigest.hash(Data()), oid = String(repeating: "a", count: 40)
        let identity = RuntimeFileIdentity(path: "/private/tmp/synthetic-archive-unit", device: 0, inode: 0)
        let attempt = WorkflowAttempt(stepID: UUID(), planID: UUID(), provider: .claude, role: .review)
        let dispatch = WorkflowDispatch(workflowID: workflow.id, projectID: workflow.projectID, planDigest: d, attempt: attempt,
            reservation: .init(attemptID: attempt.id, inputArtifactIDs: [], scheduledAt: Date(), deadline: Date().addingTimeInterval(60), ordinal: 1))
        let candidate = WorkflowGitCandidate(projectID: workflow.projectID, workflowID: workflow.id, planDigest: d,
            baseOID: oid, commitOID: oid, treeOID: oid, artifactIDs: [], sinkArtifactIDs: [], composition: [], ref: "refs/ploc/unit")
        let snapshot = WorkflowReviewRequestSnapshot(dispatch: dispatch, runtime: .init(workspaceID: UUID(), runID: UUID(), generation: UUID()),
            preparationDigest: d, reviewDigest: d, directory: identity, source: .init(root: identity, parent: identity, bindingDigest: d, responseDigest: d))
        let decision = WorkflowCandidateReviewDecision(id: UUID(), action: .approve, dispositions: [], reason: "합성 저장 시험", decidedAt: Date(),
            result: .init(attemptID: attempt.id, artifact: nil, validations: []), snapshot: snapshot)
        let intent = WorkflowMergeIntent(id: UUID(), dispatch: dispatch, candidate: candidate,
            target: .init(checkout: identity.path, targetRef: "refs/heads/main", expectedOID: oid, indexTreeOID: oid,
                repository: identity, administrative: identity, common: identity, registrationDigest: d, indexDigest: d),
            decision: decision, approvedAt: Date(), launcher: identity, launcherDigest: d, gitExecutable: identity, gitDigest: d)
        let merge = WorkflowMergeSnapshot(intent: intent, state: .applied, journalDigest: d, message: "합성")
        let process = try JSONDecoder().decode(WorkflowValidationProcess.self, from:
            Data(#"{"pid":1,"pgid":1,"uid":0,"startSeconds":0,"startMicroseconds":0,"bootID":"synthetic"}"#.utf8))
        let kinds: [WorkflowE2ECommand.Kind] = [.worktree, .validation]
        let commands = kinds.map { kind -> WorkflowE2ECommand in
            var command = WorkflowE2ECommand(kind: kind, executable: URL(fileURLWithPath: identity.path), arguments: [],
                directory: URL(fileURLWithPath: identity.path), environment: [:], timeout: 1)
            command.process = process
            command.goRequested = true; command.terminationConfirmed = true; command.exitCode = 0
            return command
        }
        let e2e = WorkflowE2ESnapshot(mergeID: intent.id, candidateOID: oid, state: .passed, targetPreserved: true,
            command: .init(id: "e2e", executable: URL(fileURLWithPath: identity.path), timeout: 1), commands: commands,
            failure: nil, worktree: URL(fileURLWithPath: identity.path))
        let source = try store.retrospectiveSource(workflow.id)
        let record = WorkflowRetrospectiveRecord(capture: .init(workflowID: workflow.id, expectedRevision: workflow.revision), projectID: workflow.projectID,
            goal: workflow.goal, workflowState: workflow.state, capturedAt: Date(), sourceDigest: try source.digest,
            evidence: [try .init(id: "workflow:\(workflow.id)", kind: .result, sourceIDs: ["unit"], title: "결과", value: workflow),
                try .init(id: "merge:\(intent.id)", kind: .result, sourceIDs: ["unit"], title: "반영", value: MergeEvidence(merge)),
                try .init(id: "e2e:\(intent.id)", kind: .validation, sourceIDs: ["unit"], title: "E2E", value: e2e)], issues: [])
        _ = try store.saveRetrospective(record, source: source)
        let request = try WorkflowRetrospectiveDraftRequest(record: record)
        let pending = try store.reserveRetrospectiveCall(.init(request: request, workflowID: workflow.id, projectID: workflow.projectID, startedAt: Date()))
        let item = record.evidence[0]
        let draft = WorkflowRetrospectiveDraft(requestID: pending.id, recordDigest: try record.digest,
            observations: [.init(id: "o1", text: "합성 관찰", citations: [.init(evidenceID: item.id, digest: item.digest, quote: String(item.body.prefix(20)))])], hypotheses: [], limitations: [])
        let call = try store.resolveRetrospectiveCall(pending, resolution: .init(outcome: .completed, evidenceDigest: d, message: "합성 종료", draft: draft))
        let preview = try WorkflowArchivePreview(workflow: workflow, recordID: record.id, recordDigest: record.digest,
            callID: call.id, callDigest: WorkflowDigest.hash(WorkflowDigest.encode(call)), sourceDigest: store.retrospectiveSource(workflow.id).digest,
            terminationDigest: d, merge: intent, mergeJournalDigest: d, e2e: e2e)
        archive = .init(id: UUID(), preview: preview)
    }
}
