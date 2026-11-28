import CSQLite
import Foundation
import Testing
import PlocRuntimeProtocol
@testable import PlocCore
@testable import PlocRuntime

@Suite(.serialized)
struct RuntimeOutputTests {
    @Test func outputEventsAreInsertedOnceWithTheirFinalCursors() throws {
        let fixture = try RuntimeFixture(); defer { fixture.remove() }
        let journal = try RuntimeJournal(directory: fixture.root); defer { journal.close() }
        let command = RuntimeCommand(kind: .startTask)
        let run = RuntimeRunSnapshot(commandID: command.commandID, goal: "synthetic output writes")
        _ = try journal.accept(command, hash: "start", run: run, isNew: true)
        let cursor = try journal.snapshot().eventSequence
        var database: OpaquePointer?
        try #require(sqlite3_open(fixture.root.appendingPathComponent("runtime.sqlite").path, &database) == SQLITE_OK)
        defer { sqlite3_close(database) }
        // Count actual event-table writes, including the payload at INSERT time.
        // This guards write amplification without a wall-clock or scheduler assumption.
        try #require(sqlite3_exec(database, """
            CREATE TABLE event_write_audit(sequence INTEGER NOT NULL, payload BLOB NOT NULL, kind TEXT NOT NULL);
            CREATE TRIGGER audit_event_insert AFTER INSERT ON events BEGIN
                INSERT INTO event_write_audit VALUES(new.sequence, new.payload, 'insert');
            END;
            CREATE TRIGGER audit_event_update AFTER UPDATE ON events BEGIN
                INSERT INTO event_write_audit VALUES(new.sequence, new.payload, 'update');
            END;
            """, nil, nil, nil) == SQLITE_OK)
        let bytes = Data(repeating: 65, count: 256 * 1024)
        try journal.appendProviderOutput(runID: run.id, bytes: bytes)
        var statement: OpaquePointer?
        try #require(sqlite3_prepare_v2(database, "SELECT sequence,payload,kind FROM event_write_audit ORDER BY rowid", -1, &statement, nil) == SQLITE_OK)
        defer { sqlite3_finalize(statement) }
        var inserts: [RuntimeEvent] = []
        var updates = 0
        while true {
            let result = sqlite3_step(statement)
            if result == SQLITE_DONE { break }
            try #require(result == SQLITE_ROW)
            let payload = try #require(sqlite3_column_blob(statement, 1))
            let event = try JSONDecoder().decode(RuntimeEvent.self,
                from: Data(bytes: payload, count: Int(sqlite3_column_bytes(statement, 1))))
            let kind = try #require(sqlite3_column_text(statement, 2))
            if String(cString: kind) == "insert" {
                #expect(event.sequence == UInt64(sqlite3_column_int64(statement, 0)))
                inserts.append(event)
            } else { updates += 1 }
        }
        #expect(updates == 0)
        #expect(inserts.map(\.sequence) == Array((cursor + 1)...(cursor + 8)))
        #expect(inserts.compactMap(\.bytes).reduce(into: Data()) { $0.append($1) } == bytes)
        #expect(try journal.outputStatus(run.id).retainedBytes == UInt64(bytes.count))
    }

    @Test func finalEventCursorCommitsOnceAndExhaustionRollsBackApproval() throws {
        let fixture = try RuntimeFixture(); defer { fixture.remove() }
        let journal = try RuntimeJournal(directory: fixture.root); defer { journal.close() }
        let command = RuntimeCommand(kind: .startTask)
        let run = RuntimeRunSnapshot(commandID: command.commandID, goal: "synthetic cursor boundary")
        _ = try journal.accept(command, hash: "start", run: run, isNew: true)
        var database: OpaquePointer?
        try #require(sqlite3_open(fixture.root.appendingPathComponent("runtime.sqlite").path, &database) == SQLITE_OK)
        defer { sqlite3_close(database) }
        try #require(sqlite3_exec(database, "UPDATE sqlite_sequence SET seq=9223372036854775806 WHERE name='events'", nil, nil, nil) == SQLITE_OK)
        let bytes = Data("last cursor".utf8)
        try journal.appendProviderOutput(runID: run.id, bytes: bytes)
        let page = try journal.events(after: UInt64(Int64.max) - 1)
        #expect(page.events.count == 1)
        #expect(page.events.first?.sequence == UInt64(Int64.max))
        #expect(page.events.first?.bytes == bytes)
        let revision = try journal.snapshot().revision
        let (base, _) = try approvalForTest()
        var scope = base.scope; scope.runID = run.id; scope.runGeneration = run.generation
        let approval = RuntimeApproval(scope: scope, detail: "cursor exhausted", expiresAt: base.expiresAt)
        #expect(throws: RuntimeFailure.storageBlocked) { try journal.insertApproval(approval) }
        #expect(try journal.approvalRecords().isEmpty)
        #expect(try journal.snapshot().revision == revision)
        #expect(try journal.receipt(command.commandID).payloadHash == "start")
        #expect(try journal.outputStatus(run.id).retainedBytes == UInt64(bytes.count))
    }

    @Test func commandQuotaReservesReceiptCapacityForExplicitPurge() throws {
        let fixture = try RuntimeFixture(); defer { fixture.remove() }
        let journal = try RuntimeJournal(directory: fixture.root); defer { journal.close() }
        let start = RuntimeCommand(kind: .startTask)
        var run = RuntimeRunSnapshot(commandID: start.commandID, goal: "synthetic")
        _ = try journal.accept(start, hash: "start", run: run, isNew: true)
        for sequence in 1...255 {
            _ = try journal.acceptTerminal(.init(kind: .terminalResize, runID: run.id,
                terminalInput: .init(leaseID: UUID(), sequence: UInt64(sequence), size: .init(columns: 80, rows: 24))), hash: "redacted", run: run)
        }
        run.state = .exited
        try journal.transition(run, delivery: .observed)
        let purge = RuntimeCommand(kind: .purgeRunOutput, runID: run.id)
        #expect(try journal.purgeOutput(purge, hash: "purge").delivery == .observed)
        #expect(try journal.receipt(start.commandID).payloadHash == "start")
    }
    @Test func schemaFourMigrationPreservesRawBytesAndContinuesCounter() throws {
        let fixture = try RuntimeFixture(); defer { fixture.remove() }
        var journal = try RuntimeJournal(directory: fixture.root)
        let start = RuntimeCommand(kind: .startTask)
        let run = RuntimeRunSnapshot(commandID: start.commandID, goal: "synthetic")
        _ = try journal.accept(start, hash: "start", run: run, isNew: true)
        try journal.appendProviderOutput(runID: run.id, bytes: Data("한글".utf8))
        journal.close()
        var db: OpaquePointer?
        #expect(sqlite3_open(fixture.root.appendingPathComponent("runtime.sqlite").path, &db) == SQLITE_OK)
        #expect(sqlite3_exec(db, "DROP TABLE output_status; DROP INDEX events_run; DROP TABLE operation_receipts; DROP TABLE parallel_confirmations; PRAGMA user_version=4", nil, nil, nil) == SQLITE_OK)
        sqlite3_close(db)
        journal = try RuntimeJournal(directory: fixture.root); defer { journal.close() }
        #expect(try journal.outputStatus(run.id).retainedBytes == 6)
        try journal.appendProviderOutput(runID: run.id, bytes: Data([0x1b, 0x5b, 0x30, 0x6d]))
        #expect(try journal.outputStatus(run.id).retainedBytes == 10)
        let bytes = try journal.events(after: 0).events.compactMap(\.bytes).reduce(into: Data()) { $0.append($1) }
        #expect(bytes == Data("한글\u{1b}[0m".utf8))
    }

    @Test func activeSQLiteReaderReportsCheckpointBlockedThenExplicitRetryCompletes() async throws {
        let fixture = try RuntimeFixture(); defer { fixture.remove() }
        let journal = try RuntimeJournal(directory: fixture.root)
        let start = RuntimeCommand(kind: .startTask)
        var run = RuntimeRunSnapshot(commandID: start.commandID, goal: "synthetic")
        _ = try journal.accept(start, hash: "start", run: run, isNew: true)
        run.state = .exited
        try journal.transition(run, delivery: .observed, output: [(.stdout, Data("SYNTHETIC_SECRET".utf8))])
        journal.close()
        let host = try InProcessRuntimeHost(syntheticDirectory: fixture.root,
            execution: SyntheticRuntimeExecution(launcher: fixture.launcher, executable: URL(fileURLWithPath: "/unsupported"), directory: fixture.root))
        var db: OpaquePointer?
        #expect(sqlite3_open(fixture.root.appendingPathComponent("runtime.sqlite").path, &db) == SQLITE_OK)
        defer { sqlite3_close(db) }
        #expect(sqlite3_exec(db, "BEGIN; SELECT * FROM events", nil, nil, nil) == SQLITE_OK)
        let snapshot = try await host.snapshot()
        let command = RuntimeCommand(kind: .purgeRunOutput, storageID: snapshot.storageID, serviceEpoch: host.serviceEpoch,
            workspaceID: snapshot.workspaceID, expectedRevision: snapshot.revision, runID: run.id)
        let first = try await host.execute(command)
        #expect(try await host.snapshot().runs.first?.outputStatus?.checkpoint == .blocked)
        #expect(sqlite3_exec(db, "ROLLBACK", nil, nil, nil) == SQLITE_OK)
        let retry = try await host.execute(command)
        #expect(retry.acceptedRevision == first.acceptedRevision)
        #expect(try await host.snapshot().runs.first?.outputStatus?.checkpoint == .complete)
        await host.shutdown()
    }
    @Test func purgeRemovesFrozenParallelResponseAndRejectsItsStaleManifest() throws {
        let fixture = try RuntimeFixture(); defer { fixture.remove() }
        let journal = try RuntimeJournal(directory: fixture.root); defer { journal.close() }
        let command = RuntimeCommand(kind: .startTask)
        var run = RuntimeRunSnapshot(commandID: command.commandID, goal: "synthetic")
        _ = try journal.accept(command, hash: "start", run: run, isNew: true)
        run.state = .exited; try journal.transition(run, delivery: .observed)
        let source = ParallelWorktreeSource(taskID: UUID(), runID: run.id, provider: .codex,
            response: "SYNTHETIC_FROZEN_RESPONSE", expectedFingerprint: "fingerprint")
        let snapshot = ParallelWorktreeSnapshot(id: UUID(), source: source, patch: Data(), patchHash: "patch-hash", workspacePath: "/synthetic/a", baseRevision: "HEAD")
        let group = ParallelWorktreeGroup(id: UUID(), repository: "/synthetic", baseRevision: "HEAD",
            codexPath: "/synthetic/a", claudePath: "/synthetic/b", codexGoal: "a", claudeGoal: "b",
            state: .needsReview, snapshots: [snapshot], conflicts: [], notice: "", previousIntegrationPaths: [])
        try journal.saveParallelGroups([group])
        _ = try journal.purgeOutput(.init(kind: .purgeRunOutput, runID: run.id), hash: "purge")
        let redacted = try journal.parallelGroups()
        #expect(!String(decoding: try JSONEncoder().encode(redacted), as: UTF8.self).contains("SYNTHETIC_FROZEN_RESPONSE"))
        #expect(redacted[0].snapshots[0].patchHash == "patch-hash")
        #expect(throws: RuntimeFailure.conflict) { try journal.saveParallelGroups([group]) }
    }
    @Test func realSyntheticProducerStopsAtQuotaAndCanPurgeAfterConfirmedExit() async throws {
        let fixture = try RuntimeFixture(); defer { fixture.remove() }
        let script = try fixture.script("printf 'SYNTHETIC_OVERSIZED_OUTPUT'\n")
        try await fixture.grant([script]) {
            let host = try InProcessRuntimeHost(syntheticDirectory: fixture.root,
                execution: SyntheticRuntimeExecution(launcher: fixture.launcher, executable: script, directory: fixture.root),
                outputBudget: .init(perRunBytes: 8))
            let initial = try await host.snapshot()
            _ = try await host.execute(.init(kind: .startTask, storageID: initial.storageID, serviceEpoch: host.serviceEpoch,
                workspaceID: initial.workspaceID, expectedRevision: initial.revision, startTask: .init(goal: "synthetic")))
            var snapshot = try await host.snapshot()
            for _ in 0..<500 {
                if snapshot.runs.first?.state.isActive == false { break }
                try await Task.sleep(for: .milliseconds(10)); snapshot = try await host.snapshot()
            }
            let run = try #require(snapshot.runs.first)
            #expect(run.state == .failed)
            #expect(run.outputStatus?.coverage == .partial)
            #expect(run.outputStatus?.discardedBytes == 26)
            await #expect(throws: RuntimeFailure.quotaExceeded) {
                try await host.execute(.init(kind: .startTask, storageID: snapshot.storageID, serviceEpoch: host.serviceEpoch,
                    workspaceID: snapshot.workspaceID, expectedRevision: snapshot.revision, startTask: .init(goal: "blocked")))
            }
            do {
                _ = try await host.execute(.init(kind: .purgeRunOutput, storageID: snapshot.storageID, serviceEpoch: host.serviceEpoch,
                    workspaceID: snapshot.workspaceID, expectedRevision: snapshot.revision, runID: run.id))
                #expect(await host.health().state == .ready)
            } catch { await host.shutdown(); throw error }
            await host.shutdown()
        }
    }

    @Test func storageSoftLimitLeavesRoomForStopAndLossEvidence() throws {
        let fixture = try RuntimeFixture(); defer { fixture.remove() }
        let journal = try RuntimeJournal(directory: fixture.root,
            outputBudget: .init(perRunBytes: 8 * 1024 * 1024, storageBytes: 2 * 1024 * 1024, controlReserveBytes: 512 * 1024))
        defer { journal.close() }
        let start = RuntimeCommand(kind: .startTask)
        var run = RuntimeRunSnapshot(commandID: start.commandID, goal: "synthetic")
        _ = try journal.accept(start, hash: "start", run: run, isNew: true)
        var rejected = false
        for _ in 0..<32 {
            do { try journal.appendProviderOutput(runID: run.id, bytes: Data(repeating: 65, count: 64 * 1024)) }
            catch RuntimeFailure.quotaExceeded { rejected = true; break }
        }
        #expect(rejected)
        #expect(try journal.storageFootprint() <= 2 * 1024 * 1024)
        #expect(throws: RuntimeFailure.quotaExceeded) { try journal.ensureInputCapacity() }
        run.state = .interrupted
        try journal.transition(run, delivery: .unknown)
        #expect(try journal.run(run.id).outputStatus?.coverage == .partial)
        #expect(try journal.receipt(start.commandID).delivery == .unknown)
    }

    @Test func failedPurgeRollsBackOutputReceiptRevisionAndTombstone() throws {
        let fixture = try RuntimeFixture(); defer { fixture.remove() }
        let journal = try RuntimeJournal(directory: fixture.root); defer { journal.close() }
        let start = RuntimeCommand(kind: .startTask)
        var run = RuntimeRunSnapshot(commandID: start.commandID, goal: "synthetic")
        _ = try journal.accept(start, hash: "start", run: run, isNew: true)
        run.state = .exited
        try journal.transition(run, delivery: .observed, output: [(.stdout, Data("KEEP_SYNTHETIC".utf8))])
        let before = try journal.snapshot()
        var db: OpaquePointer?
        #expect(sqlite3_open(fixture.root.appendingPathComponent("runtime.sqlite").path, &db) == SQLITE_OK)
        defer { sqlite3_close(db) }
        #expect(sqlite3_exec(db, "CREATE TRIGGER reject_purge BEFORE INSERT ON receipts BEGIN SELECT RAISE(ABORT,'synthetic disk error'); END", nil, nil, nil) == SQLITE_OK)
        let purge = RuntimeCommand(kind: .purgeRunOutput, runID: run.id)
        #expect(throws: RuntimeFailure.storageBlocked) { try journal.purgeOutput(purge, hash: "purge") }
        #expect(try journal.snapshot().revision == before.revision)
        #expect(try journal.snapshot().eventSequence == before.eventSequence)
        #expect(try journal.outputStatus(run.id).coverage == .complete)
        #expect(try journal.events(after: 0).events.contains(where: { $0.bytes == Data("KEEP_SYNTHETIC".utf8) }))
        #expect(throws: RuntimeFailure.notFound) { try journal.receipt(purge.commandID) }
    }

    @Test func activeUnknownAndLiveProcessCannotBePurged() async throws {
        for state: RuntimeRunSnapshot.State in [.running, .unknown, .exited] {
            let fixture = try RuntimeFixture(); defer { fixture.remove() }
            let journal = try RuntimeJournal(directory: fixture.root)
            let start = RuntimeCommand(kind: .startTask)
            var run = RuntimeRunSnapshot(commandID: start.commandID, goal: "synthetic")
            _ = try journal.accept(start, hash: "start", run: run, isNew: true)
            run.state = state
            if state == .exited { run.process = .init(pid: getpid(), pgid: getpgrp(), uid: getuid(), startSeconds: 1, startMicroseconds: 0, bootID: "synthetic") }
            try journal.transition(run, delivery: .unknown)
            journal.close()
            let host = try InProcessRuntimeHost(syntheticDirectory: fixture.root,
                execution: SyntheticRuntimeExecution(launcher: fixture.launcher, executable: URL(fileURLWithPath: "/unsupported"), directory: fixture.root))
            let snapshot = try await host.snapshot()
            await #expect(throws: RuntimeFailure.workspaceBusy) {
                try await host.execute(.init(kind: .purgeRunOutput, storageID: snapshot.storageID, serviceEpoch: host.serviceEpoch,
                    workspaceID: snapshot.workspaceID, expectedRevision: snapshot.revision, runID: run.id))
            }
            await host.shutdown()
        }
    }

    @Test func purgeRedactsTaskCopiesAndRejectsStaleProjection() throws {
        let fixture = try RuntimeFixture()
        defer { fixture.remove() }
        let journal = try RuntimeJournal(directory: fixture.root)
        defer { journal.close() }
        var task = AgentTask(workspace: "/synthetic", goal: "synthetic", provider: .codex)
        task.runs[0].sessionID = "synthetic-session"
        let id = task.runs[0].id
        let command = RuntimeCommand(kind: .startTask)
        var run = RuntimeRunSnapshot(id: id, commandID: command.commandID, goal: "synthetic")
        _ = try journal.accept(command, hash: "start", run: run, isNew: true, workspaceTask: task)
        run.state = .exited
        try journal.transition(run, delivery: .observed)
        task = try #require(journal.workspaceTasks().first)
        task.runs[0].output = "SYNTHETIC_SENSITIVE_OUTPUT"
        task.runs[0].assistantResponse = "SYNTHETIC_SENSITIVE_OUTPUT"
        let current = WorkspaceReview(capturedAt: Date(), rootPath: "/synthetic", revision: "HEAD", status: "", diff: "", truncated: false)
        var review = try AgentHandoff.review(task: task, source: task.runs[0], current: current)
        review.state = .needsReview; review.initialPrompt = review.context?.prompt
        task.runs.append(review)
        ExperienceLearning.prepare(task: &task, runID: id)
        try journal.saveWorkspaceTask(task)
        let purge = RuntimeCommand(kind: .purgeRunOutput, runID: id)
        _ = try journal.purgeOutput(purge, hash: "purge")
        let redacted = try #require(journal.workspaceTasks().first)
        #expect(!String(decoding: try JSONEncoder().encode(redacted), as: UTF8.self).contains("SYNTHETIC_SENSITIVE_OUTPUT"))
        #expect(redacted.runs[1].context?.sourceOutputHash == review.context?.sourceOutputHash)
        #expect(throws: (any Error).self) { try AgentHandoff.continuation(task: redacted, source: redacted.runs[1], current: current, request: "continue") }
        #expect(throws: RuntimeFailure.conflict) { try journal.saveWorkspaceTask(task) }
    }

    @Test func readerLeasePreventsPurgeUntilDisconnect() async throws {
        let fixture = try RuntimeFixture()
        defer { fixture.remove() }
        let journal = try RuntimeJournal(directory: fixture.root)
        let start = RuntimeCommand(kind: .startTask)
        var run = RuntimeRunSnapshot(commandID: start.commandID, goal: "synthetic")
        _ = try journal.accept(start, hash: "start", run: run, isNew: true)
        run.state = .exited
        try journal.transition(run, delivery: .observed)
        journal.close()
        let host = try InProcessRuntimeHost(syntheticDirectory: fixture.root,
            execution: SyntheticRuntimeExecution(launcher: fixture.launcher, executable: URL(fileURLWithPath: "/unsupported"), directory: fixture.root))
        let reader = RuntimeWireSession(host: host)
        let other = RuntimeWireSession(host: host)
        _ = await reader.respond(try JSONEncoder().encode(RuntimeRequest(operation: .handshake)))
        _ = await other.respond(try JSONEncoder().encode(RuntimeRequest(operation: .handshake)))
        let attached = try JSONDecoder().decode(RuntimeReply.self, from: await reader.respond(
            JSONEncoder().encode(RuntimeRequest(operation: .attachOutput, identifier: run.id))))
        let lease = try #require(attached.outputLease)
        let stolen = try JSONDecoder().decode(RuntimeReply.self, from: await other.respond(
            JSONEncoder().encode(RuntimeRequest(operation: .releaseOutput, identifier: lease.leaseID))))
        #expect(stolen.failure == .invalidScope)
        let snapshot = try await host.snapshot()
        let purge = RuntimeCommand(kind: .purgeRunOutput, storageID: snapshot.storageID,
            serviceEpoch: host.serviceEpoch, workspaceID: snapshot.workspaceID, expectedRevision: snapshot.revision, runID: run.id)
        await #expect(throws: RuntimeFailure.workspaceBusy) { try await host.execute(purge) }
        await reader.disconnect()
        _ = try await host.execute(purge)
        #expect(try await host.snapshot().runs.first?.outputStatus?.coverage == .purged)
        #expect(try await host.snapshot().runs.first?.outputStatus?.checkpoint == .complete)
        await host.shutdown()
    }

    @Test func perRunQuotaRejectsWholeChunkAndKeepsControlReserve() throws {
        let fixture = try RuntimeFixture()
        defer { fixture.remove() }
        let journal = try RuntimeJournal(directory: fixture.root,
            outputBudget: .init(perRunBytes: 100, storageBytes: 2 * 1024 * 1024, controlReserveBytes: 128 * 1024))
        defer { journal.close() }
        let command = RuntimeCommand(kind: .startTask)
        var run = RuntimeRunSnapshot(commandID: command.commandID, goal: "synthetic")
        _ = try journal.accept(command, hash: "synthetic", run: run, isNew: true)
        try journal.appendProviderOutput(runID: run.id, bytes: Data(repeating: 65, count: 80))
        #expect(throws: RuntimeFailure.quotaExceeded) {
            try journal.appendProviderOutput(runID: run.id, bytes: Data(repeating: 66, count: 21))
        }
        #expect(try journal.outputStatus(run.id).retainedBytes == 80)
        #expect(try journal.outputStatus(run.id).discardedBytes == 21)
        #expect(try journal.outputStatus(run.id).coverage == .partial)
        run.state = .interrupted
        try journal.transition(run, delivery: .unknown)
        #expect(try journal.run(run.id).state == .interrupted)
        #expect(try journal.events(after: 0).events.compactMap(\.bytes).reduce(0) { $0 + $1.count } == 80)
    }

    @Test func explicitPurgeRemovesOutputButPreservesReceiptsAndCursors() async throws {
        let fixture = try RuntimeFixture()
        defer { fixture.remove() }
        let journal = try RuntimeJournal(directory: fixture.root)
        let command = RuntimeCommand(kind: .startTask)
        var run = RuntimeRunSnapshot(commandID: command.commandID, goal: "synthetic")
        _ = try journal.accept(command, hash: "synthetic", run: run, isNew: true)
        run.state = .exited
        run.assistantResponse = "SYNTHETIC_SENSITIVE_OUTPUT"
        try journal.transition(run, delivery: .observed, output: [(.stdout, Data("SYNTHETIC_SENSITIVE_OUTPUT".utf8))])
        let before = try journal.snapshot()
        journal.close()
        let host = try InProcessRuntimeHost(syntheticDirectory: fixture.root,
            execution: SyntheticRuntimeExecution(launcher: fixture.launcher,
                executable: URL(fileURLWithPath: "/unsupported"), directory: fixture.root))
        do {
            let snapshot = try await host.snapshot()
            let purge = RuntimeCommand(kind: .purgeRunOutput, storageID: snapshot.storageID,
                serviceEpoch: host.serviceEpoch, workspaceID: snapshot.workspaceID,
                expectedRevision: snapshot.revision, runID: run.id)
            _ = try await host.execute(purge)
            #expect(try await host.snapshot().runs.first?.assistantResponse == nil)
            #expect(try await host.queryReceipt(command.commandID).payloadHash == "synthetic")
            let page = try await host.events(after: 0)
            #expect(page.events.allSatisfy { $0.bytes == nil })
            #expect(page.nextSequence > before.eventSequence)
            #expect(page.events.map(\.sequence) == Array(1...page.nextSequence))
        } catch {
            await host.shutdown()
            throw error
        }
        await host.shutdown()
    }
}
