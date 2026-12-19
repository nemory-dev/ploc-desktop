import CSQLite
import Darwin
import Foundation
import Testing
import PlocCore
@testable import PlocRuntime

struct WorkflowStoreTests {
    @Test(arguments: ["empty", "duplicate", "digest", "scope", "foreign-source"])
    func workflowFailureOriginRejectsMalformedOrForeignDraft(kind: String) throws {
        let f = try WorkflowStoreFixture(); defer { f.remove() }
        let store = try f.openWithWorkflow(); defer { store.close() }
        let artifact = UUID()
        let origin = WorkflowFailureOrigin(sourceWorkflowID: kind == "foreign-source" ? UUID() : f.workflow.id,
            planID: UUID(), reviewAttemptID: UUID(), mergeID: UUID(),
            candidateOID: String(repeating: kind == "scope" ? "a" : "b", count: 40),
            artifactIDs: kind == "empty" ? [] : kind == "duplicate" ? [artifact, artifact] : [artifact],
            e2eID: UUID(), evidenceDigest: String(repeating: "b", count: 64),
            fingerprint: kind == "digest" ? "invalid" : String(repeating: "c", count: 64))
        var draft = WorkflowRecord(projectID: f.project.id, goal: "잘못된 실패 출처", failureOrigin: origin)
        draft.planning = .init(scope: planningScope())
        #expect(throws: (any Error).self) { try store.createWorkflow(draft) }
        #expect(try store.workflows().count == 1)
    }

    @Test func workflowFailureDraftConcurrentRequestsShareOneEvent() async throws {
        let f = try WorkflowStoreFixture(); defer { f.remove() }
        let store = try f.openWithWorkflow(); defer { store.close() }
        let source = f.workflow
        let origin = WorkflowFailureOrigin(sourceWorkflowID: source.id, planID: UUID(), reviewAttemptID: UUID(),
            mergeID: UUID(), candidateOID: String(repeating: "b", count: 40), artifactIDs: [UUID()],
            e2eID: UUID(), evidenceDigest: String(repeating: "b", count: 64), fingerprint: String(repeating: "c", count: 64))
        let ids = try await withThrowingTaskGroup(of: UUID.self) { group in
            for _ in 0..<8 {
                group.addTask {
                    var record = WorkflowRecord(projectID: source.projectID, goal: "동시 후속 초안", failureOrigin: origin)
                    record.planning = .init(scope: planningScope())
                    return try store.createFailureFollowUp(record, source: source).id
                }
            }
            var ids = Set<UUID>()
            for try await id in group { ids.insert(id) }
            return ids
        }
        #expect(ids.count == 1)
        #expect(try store.workflows().count == 2)
        let saved = try #require(try store.failureFollowUp(origin))
        #expect(try store.events(workflowID: saved.id).count == 1)
        var duplicate = WorkflowRecord(projectID: source.projectID, goal: "일반 생성으로 우회한 중복", failureOrigin: origin)
        duplicate.planning = .init(scope: planningScope())
        #expect(throws: WorkflowStoreError.conflict) { try store.createWorkflow(duplicate) }
        let changed = WorkflowFailureOrigin(sourceWorkflowID: source.id, planID: origin.planID, reviewAttemptID: origin.reviewAttemptID,
            mergeID: origin.mergeID, candidateOID: origin.candidateOID, artifactIDs: origin.artifactIDs,
            e2eID: origin.e2eID, evidenceDigest: origin.evidenceDigest, fingerprint: String(repeating: "d", count: 64))
        #expect(throws: WorkflowStoreError.conflict) { try store.failureFollowUp(changed) }
        #expect(try store.workflows().count == 2)
    }

    @Test(arguments: [WorkflowStoreFaultPoint.afterRecordWrite, .beforeCommit, .afterCommit])
    func workflowFailureDraftAndEventRecoverWithoutDuplication(point: WorkflowStoreFaultPoint) throws {
        let f = try WorkflowStoreFixture(); defer { f.remove() }
        let first = try f.openWithWorkflow(); first.close()
        let origin = WorkflowFailureOrigin(sourceWorkflowID: f.workflow.id, planID: UUID(), reviewAttemptID: UUID(),
            mergeID: UUID(), candidateOID: String(repeating: "b", count: 40), artifactIDs: [UUID()],
            e2eID: UUID(), evidenceDigest: String(repeating: "b", count: 64), fingerprint: String(repeating: "c", count: 64))
        func draft() -> WorkflowRecord {
            var value = WorkflowRecord(projectID: f.project.id, goal: "실패 후속 초안", failureOrigin: origin)
            value.planning = .init(scope: planningScope())
            return value
        }
        let store = try WorkflowStore.open(storageDirectory: f.root, fault: { if $0 == point { throw WorkflowStoreError.storageBlocked } })
        #expect(throws: WorkflowStoreError.storageBlocked) { try store.createFailureFollowUp(draft(), source: f.workflow) }
        #expect(store.storageBlocked)
        store.close()
        let restored = try WorkflowStore.open(storageDirectory: f.root); defer { restored.close() }
        #expect(try restored.workflows().count == (point == .afterCommit ? 2 : 1))
        let saved = try restored.createFailureFollowUp(draft(), source: f.workflow)
        #expect(try restored.createFailureFollowUp(draft(), source: f.workflow) == saved)
        #expect(try restored.events(workflowID: saved.id).count == 1)
        #expect(try restored.workflows().count == 2)
        #expect(try restored.commands(workflowID: saved.id).isEmpty)
        #expect(saved.failureOrigin == origin)
        try restored.transitionWorkflow(saved.id, to: .planning, expectedRevision: 0)
        #expect(try restored.createFailureFollowUp(draft(), source: f.workflow).id == saved.id)
    }

    @Test func workflowFailureDraftRejectsStaleSourceAndPreservesLegacyPayload() throws {
        let f = try WorkflowStoreFixture(); defer { f.remove() }
        let store = try f.openWithWorkflow(); defer { store.close() }
        let bytes = try WorkflowDigest.encode(f.workflow)
        #expect(!String(decoding: bytes, as: UTF8.self).contains("failureOrigin"))
        #expect(try JSONDecoder().decode(WorkflowRecord.self, from: bytes) == f.workflow)
        let origin = WorkflowFailureOrigin(sourceWorkflowID: f.workflow.id, planID: UUID(), reviewAttemptID: UUID(),
            mergeID: UUID(), candidateOID: String(repeating: "b", count: 40), artifactIDs: [UUID()],
            e2eID: UUID(), evidenceDigest: String(repeating: "b", count: 64), fingerprint: String(repeating: "c", count: 64))
        var draft = WorkflowRecord(projectID: f.project.id, goal: "실패 후속", failureOrigin: origin)
        draft.planning = .init(scope: planningScope())
        try store.transitionWorkflow(f.workflow.id, to: .planning, expectedRevision: 0)
        #expect(throws: WorkflowError.conflict) { try store.createFailureFollowUp(draft, source: f.workflow) }
        #expect(try store.workflows().count == 1)
    }

    @Test func workflowStoreRejectsSecondWriter() throws {
        let f = try WorkflowStoreFixture(); defer { f.remove() }
        let store = try WorkflowStore.open(storageDirectory: f.root)
        #expect(throws: WorkflowStoreError.writerBusy) { try WorkflowStore.open(storageDirectory: f.root) }
        store.close()
        let reopened = try WorkflowStore.open(storageDirectory: f.root); reopened.close()
    }

    @Test func workflowCommandDeduplicatesPayload() throws {
        let f = try WorkflowStoreFixture(); defer { f.remove() }
        let store = try f.openWithWorkflow(); defer { store.close() }
        let intent = WorkflowCommandIntent(workflowID: f.workflow.id, payload: Data("start".utf8))
        let accepted = try store.accept(intent)
        #expect(try store.accept(intent) == accepted)
        #expect(try store.events(workflowID: f.workflow.id).count == 2)
        let conflicting = WorkflowCommandIntent(id: intent.id, workflowID: f.workflow.id, payload: Data("different".utf8))
        #expect(throws: WorkflowStoreError.conflict) { try store.accept(conflicting) }
        #expect(try store.commands(workflowID: f.workflow.id).count == 1)
    }

    @Test func workflowRestorePreservesUnknownIntent() throws {
        let f = try WorkflowStoreFixture(); defer { f.remove() }
        let store = try f.openWithWorkflow()
        let intent = try store.accept(.init(workflowID: f.workflow.id, payload: Data("start".utf8)))
        try store.markSubmissionStarted(intent.id, expectedRevision: 0)
        store.close()
        let restored = try WorkflowStore.open(storageDirectory: f.root); defer { restored.close() }
        let command = try #require(restored.commands(workflowID: f.workflow.id).first)
        #expect(command.submissionStarted && command.recovery == .undecidable)
        #expect(command.holdsProviderSlot)
        #expect(try restored.accept(intent).id == intent.id)
        #expect(try restored.events(workflowID: f.workflow.id).map(\.sequence) == [1, 2, 3])
        #expect(try restored.loadWorkflow(f.workflow.id).goal == f.workflow.goal)
    }

    @Test func workflowStateAndEventCommitTogetherWithRevisionCheck() throws {
        let f = try WorkflowStoreFixture(); defer { f.remove() }
        let store = try f.openWithWorkflow(); defer { store.close() }
        try store.transitionWorkflow(f.workflow.id, to: .planning, expectedRevision: 0)
        #expect(throws: WorkflowError.conflict) { try store.transitionWorkflow(f.workflow.id, to: .failed, expectedRevision: 0) }
        #expect(try store.loadWorkflow(f.workflow.id).revision == 1)
        #expect(try store.events(workflowID: f.workflow.id).count == 2)
    }

    @Test(arguments: [WorkflowStoreFaultPoint.afterRecordWrite, .beforeCommit, .afterCommit])
    func workflowPartialTransactionAndUncertainCommitFailClosed(point: WorkflowStoreFaultPoint) throws {
        let f = try WorkflowStoreFixture(); defer { f.remove() }
        let first = try f.openWithWorkflow(); first.close()
        let store = try WorkflowStore.open(storageDirectory: f.root, fault: { if $0 == point { throw WorkflowStoreError.storageBlocked } })
        let intent = WorkflowCommandIntent(workflowID: f.workflow.id, payload: Data("start".utf8))
        #expect(throws: WorkflowStoreError.storageBlocked) { try store.accept(intent) }
        #expect(store.storageBlocked)
        #expect(throws: WorkflowStoreError.storageBlocked) { try store.accept(intent) }
        store.close()
        let restored = try WorkflowStore.open(storageDirectory: f.root); defer { restored.close() }
        let commands = try restored.commands(workflowID: f.workflow.id)
        #expect(commands.count == (point == .afterCommit ? 1 : 0))
        #expect(try restored.events(workflowID: f.workflow.id).count == commands.count + 1)
        _ = try restored.accept(intent)
        #expect(try restored.commands(workflowID: f.workflow.id).count == 1)
    }

    @Test func workflowUnknownRequestEventAndMissingMetricsRoundTrip() throws {
        let f = try WorkflowStoreFixture(); defer { f.remove() }
        let store = try f.openWithWorkflow()
        let request = WorkflowRequest(workflowID: f.workflow.id, kind: .planApproval, targetDigest: WorkflowDigest.hash(Data()), state: .unknown)
        try store.saveRequest(request)
        let study = WorkflowStudy(protocolDigest: WorkflowDigest.hash(Data()))
        try store.saveStudy(study)
        let trial = WorkflowTrial(studyID: study.id, workflowID: f.workflow.id)
        try store.saveTrial(trial)
        store.close()
        let restored = try WorkflowStore.open(storageDirectory: f.root); defer { restored.close() }
        #expect(try restored.requests(workflowID: f.workflow.id).first?.state == .unknown)
        #expect(try restored.events(workflowID: f.workflow.id).contains { $0.kind == .requestUnknown && $0.coverage == .unknown })
        let result = try WorkflowMeasurement.aggregate(restored.trials(studyID: study.id))
        #expect(result.coverage == 0 && result.inputTokensPerAccepted == nil)
        #expect(try restored.events(workflowID: f.workflow.id).first(where: { $0.kind == .evaluationRecorded })?.source == .manual)
        #expect(try restored.migrationBoundary() != nil)
    }

    @Test func workflowFirstNonSyntheticOrStudyWritePinsMigrationBoundary() throws {
        let f = try WorkflowStoreFixture(); defer { f.remove() }
        let store = try f.openWithWorkflow(); defer { store.close() }
        #expect(try store.migrationBoundary() == nil)
        let real = WorkflowProject(repositoryIdentity: "explicit-test-registration", targetRef: "refs/heads/main", isSynthetic: false)
        try store.saveProject(real)
        let marker = try #require(try store.migrationBoundary())
        try store.saveStudy(.init(protocolDigest: WorkflowDigest.hash(Data())))
        #expect(try store.migrationBoundary() == marker)
        #expect(marker.entityID == real.id)
    }

    @Test func workflowStoreRejectsUnknownSchemaAndCorruptionWithoutReset() throws {
        for corrupt in [false, true] {
            let f = try WorkflowStoreFixture(); defer { f.remove() }
            let first = try f.openWithWorkflow(); first.close()
            if corrupt { try Data("not sqlite".utf8).write(to: f.database) }
            else { try f.sql("PRAGMA user_version=99") }
            let before = try Data(contentsOf: f.database)
            #expect(throws: (any Error).self) { try WorkflowStore.open(storageDirectory: f.root) }
            #expect(try Data(contentsOf: f.database) == before)
        }
    }

    @Test func workflowStoreRejectsSymlinksAndReplacedDatabase() throws {
        let f = try WorkflowStoreFixture(); defer { f.remove() }
        let store = try f.openWithWorkflow(); defer { store.close() }
        let moved = f.database.appendingPathExtension("saved")
        try FileManager.default.moveItem(at: f.database, to: moved)
        try Data("replacement".utf8).write(to: f.database)
        #expect(throws: WorkflowStoreError.storageBlocked) { try store.loadWorkflow(f.workflow.id) }
        #expect(store.storageBlocked)
        let other = try WorkflowStoreFixture(); defer { other.remove() }
        try FileManager.default.createSymbolicLink(at: other.root.appendingPathComponent("Workflows"), withDestinationURL: f.root)
        #expect(throws: (any Error).self) { try WorkflowStore.open(storageDirectory: other.root) }
    }

    @Test func workflowSQLiteFullRollsBackAndBlocksFurtherCommands() throws {
        let f = try WorkflowStoreFixture(); defer { f.remove() }
        let first = try f.openWithWorkflow(); first.close()
        let store = try WorkflowStore.open(storageDirectory: f.root, maximumDatabasePages: 32)
        #expect(throws: WorkflowStoreError.storageBlocked) {
            try store.accept(.init(workflowID: f.workflow.id, payload: Data(repeating: 65, count: 300_000)))
        }
        #expect(store.storageBlocked)
        store.close()
        let restored = try WorkflowStore.open(storageDirectory: f.root); defer { restored.close() }
        #expect(try restored.commands(workflowID: f.workflow.id).isEmpty)
        #expect(try restored.events(workflowID: f.workflow.id).count == 1)
    }

    @Test func workflowSidecarLeavesLegacyFilesUntouched() throws {
        let f = try WorkflowStoreFixture(); defer { f.remove() }
        let names = ["runtime.sqlite", "source.sqlite", "tasks.json"]
        for name in names { try Data("legacy sentinel".utf8).write(to: f.root.appendingPathComponent(name)) }
        let store = try f.openWithWorkflow(); store.close()
        for name in names { #expect(try Data(contentsOf: f.root.appendingPathComponent(name)) == Data("legacy sentinel".utf8)) }
        #expect(FileManager.default.fileExists(atPath: f.root.appendingPathComponent("Workflows/v1/artifacts").path))
    }

    @Test func workflowRestoresSendingRequestAsUnknown() throws {
        let f = try WorkflowStoreFixture(); defer { f.remove() }
        let store = try f.openWithWorkflow()
        let request = WorkflowRequest(workflowID: f.workflow.id, kind: .question, targetDigest: WorkflowDigest.hash(Data()), state: .sending)
        try store.saveRequest(request); store.close()
        let restored = try WorkflowStore.open(storageDirectory: f.root); defer { restored.close() }
        let recovered = try #require(try restored.requests(workflowID: f.workflow.id).first)
        #expect(recovered.state == .unknown && recovered.revision == 1)
        #expect(try restored.events(workflowID: f.workflow.id).count == 3)
    }

    @Test func workflowRejectsDeletedEventTailAndChangedCommandPayload() throws {
        for tamper in ["event", "command"] {
            let f = try WorkflowStoreFixture(); defer { f.remove() }
            let store = try f.openWithWorkflow()
            _ = try store.accept(.init(workflowID: f.workflow.id, payload: Data("original".utf8)))
            store.close()
            if tamper == "event" { try f.sql("DELETE FROM events WHERE sequence=2") }
            else {
                let original = Data("original".utf8).base64EncodedString(), changed = Data("modified".utf8).base64EncodedString()
                try f.sql("UPDATE commands SET payload=CAST(replace(CAST(payload AS TEXT),'\(original)','\(changed)') AS BLOB)")
            }
            #expect(throws: WorkflowStoreError.corrupt) { try WorkflowStore.open(storageDirectory: f.root) }
        }
    }

    @Test func workflowRejectsDatabaseReplacementAcrossReopen() throws {
        let f = try WorkflowStoreFixture(); defer { f.remove() }
        let store = try f.openWithWorkflow(); store.close()
        let replacement = f.database.appendingPathExtension("copy")
        try FileManager.default.copyItem(at: f.database, to: replacement)
        try FileManager.default.removeItem(at: f.database)
        try FileManager.default.moveItem(at: replacement, to: f.database)
        #expect(throws: WorkflowStoreError.storageBlocked) { try WorkflowStore.open(storageDirectory: f.root) }
    }

    @Test func workflowStoreProtectsPermissionsBackupAndDirectoryIdentity() throws {
        let f = try WorkflowStoreFixture(); defer { f.remove() }
        let store = try f.openWithWorkflow(); defer { store.close() }
        for name in ["", "artifacts", "workflow.sqlite", "workflow.sqlite-wal", "workflow.sqlite-shm"] {
            let url = name.isEmpty ? store.directory : store.directory.appendingPathComponent(name)
            let attrs = try FileManager.default.attributesOfItem(atPath: url.path)
            let mode = try #require(attrs[.posixPermissions] as? NSNumber)
            #expect(mode.intValue & 0o077 == 0)
            #expect(try url.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
        }
        try FileManager.default.moveItem(at: store.directory, to: store.directory.appendingPathExtension("moved"))
        try FileManager.default.createDirectory(at: store.directory, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        #expect(throws: WorkflowStoreError.storageBlocked) { try store.accept(.init(workflowID: f.workflow.id, payload: Data("blocked".utf8))) }
        #expect(store.storageBlocked)
    }

    @Test func workflowRejectedReferencesLeaveNoPartialState() throws {
        let f = try WorkflowStoreFixture(); defer { f.remove() }
        let store = try f.openWithWorkflow(); defer { store.close() }
        #expect(throws: WorkflowStoreError.missing) { try store.createWorkflow(.init(projectID: UUID(), goal: "invalid")) }
        #expect(throws: WorkflowStoreError.missing) { try store.accept(.init(workflowID: UUID(), payload: Data("invalid".utf8))) }
        #expect(throws: WorkflowError.invalidReference) {
            try store.saveRequest(.init(workflowID: f.workflow.id, kind: .providerApproval, targetDigest: WorkflowDigest.hash(Data())))
        }
        #expect(try store.events(workflowID: f.workflow.id).count == 1)
        #expect(!store.storageBlocked)
    }

    @Test func workflowRecoveryKeepsUnconfirmedChildSlotAcrossRestart() throws {
        let f = try WorkflowStoreFixture(); defer { f.remove() }
        let store = try f.openWithWorkflow()
        let command = try store.accept(.init(workflowID: f.workflow.id, payload: Data("owned attempt".utf8)))
        try store.markSubmissionStarted(command.id, expectedRevision: 0)
        var observation = WorkflowRecoveryEvidence()
        observation.journalIdentityMatches = true; observation.historyComplete = true
        observation.receiptMatches = true; observation.dispatch = .notReached
        try store.recordRecovery(command.id, payloadHash: command.payloadHash, expectedRevision: 1, evidence: observation)
        store.close()
        let restored = try WorkflowStore.open(storageDirectory: f.root); defer { restored.close() }
        let recovered = try #require(try restored.commands(workflowID: f.workflow.id).first)
        #expect(recovered.recovery == .acceptedNotDispatched && recovered.holdsProviderSlot)
        observation.child = .exited
        #expect(throws: WorkflowStoreError.conflict) { try restored.recordRecovery(command.id, payloadHash: "wrong", expectedRevision: 2, evidence: observation) }
        try restored.recordRecovery(command.id, payloadHash: command.payloadHash, expectedRevision: 2, evidence: observation)
        #expect(try restored.commands(workflowID: f.workflow.id).first?.holdsProviderSlot == false)
        let count = try restored.events(workflowID: f.workflow.id).count
        try restored.recordRecovery(command.id, payloadHash: command.payloadHash, expectedRevision: 2, evidence: observation)
        #expect(try restored.events(workflowID: f.workflow.id).count == count)
        var stale = observation; stale.child = .alive
        #expect(throws: WorkflowError.conflict) {
            try restored.recordRecovery(command.id, payloadHash: command.payloadHash, expectedRevision: 2, evidence: stale)
        }
        observation.submissionNeverStarted = true
        #expect(throws: WorkflowError.invalidValue) { try restored.recordRecovery(command.id, payloadHash: command.payloadHash, expectedRevision: 3, evidence: observation) }
    }

    @Test func workflowRestoredStudyVersionAndEventBindingsAreValidated() throws {
        for table in ["studies", "events"] {
            let f = try WorkflowStoreFixture(); defer { f.remove() }
            let store = try f.openWithWorkflow()
            try store.saveStudy(.init(protocolDigest: WorkflowDigest.hash(Data())))
            store.close()
            if table == "studies" {
                try f.sql("UPDATE studies SET payload=CAST(replace(CAST(payload AS TEXT),'\"metricVersion\":1','\"metricVersion\":99') AS BLOB)")
            } else { try f.sql("UPDATE events SET source_event_id='unrelated'") }
            #expect(throws: WorkflowStoreError.corrupt) { try WorkflowStore.open(storageDirectory: f.root) }
        }
    }
}

private struct WorkflowStoreFixture {
    let root: URL
    let project = WorkflowProject(repositoryIdentity: "synthetic", targetRef: "refs/heads/main", isSynthetic: true)
    var workflow: WorkflowRecord { WorkflowRecord(id: workflowID, projectID: project.id, goal: "Synthetic workflow") }
    private let workflowID = UUID()
    var database: URL { root.appendingPathComponent("Workflows/v1/workflow.sqlite") }
    init() throws {
        root = URL(fileURLWithPath: RuntimePath.canonical(FileManager.default.temporaryDirectory.appendingPathComponent("workflow-\(UUID())")))
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
    }
    func openWithWorkflow() throws -> WorkflowStore {
        let store = try WorkflowStore.open(storageDirectory: root)
        try store.saveProject(project)
        try store.createWorkflow(workflow)
        return store
    }
    func sql(_ sql: String) throws {
        var db: OpaquePointer?
        try #require(sqlite3_open(database.path, &db) == SQLITE_OK)
        defer { sqlite3_close(db) }
        try #require(sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK)
    }
    func remove() { try? FileManager.default.removeItem(at: root) }
}
