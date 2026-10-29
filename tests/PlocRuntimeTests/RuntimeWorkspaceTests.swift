import CSQLite
import Foundation
import PlocCore
import PlocRuntimeProtocol
import Testing
@testable import PlocRuntime

@Suite(.serialized) struct RuntimeWorkspaceTests {
    @Test func quotaDuringFinalizationStillAllowsExplicitOutputPurge() async throws {
        let fixture = try WorkspaceEngineFixture(body: "printf 'synthetic output'\n")
        defer { fixture.runtime.remove() }
        _ = try await BoundedCommand.run(executable: URL(fileURLWithPath: "/usr/bin/git"), arguments: ["init", "-q"], directory: fixture.repo)
        // Exercise finalization pressure, independently of one-time schema migration WAL.
        let initialized = try RuntimeJournal(directory: fixture.store)
        initialized.close()
        try await fixture.runtime.grant([fixture.script]) {
            let host = try InProcessRuntimeHost(syntheticDirectory: fixture.store,
                execution: SyntheticRuntimeExecution(launcher: fixture.runtime.launcher, executable: fixture.script, directory: fixture.repo),
                outputBudget: .init(storageBytes: 1024 * 1024, controlReserveBytes: 768 * 1024))
            let engine = RuntimeWorkspaceEngine(host: host, workspace: fixture.repo.path, legacyDirectory: fixture.legacy,
                lockDirectory: fixture.locks, executionFactory: { _, _, _ in
                    SyntheticRuntimeExecution(launcher: fixture.runtime.launcher, executable: fixture.script, directory: fixture.repo)
                }, validateSource: {})
            let id = try await engine.start(workspace: fixture.repo.path, goal: "synthetic quota", provider: .codex)
            var state = try await engine.state()
            for _ in 0..<500 {
                if state.error != nil && state.activeRunID == nil { break }
                try await Task.sleep(for: .milliseconds(10)); state = try await engine.state()
            }
            #expect(state.error != nil)
            #expect(state.activeRunID == nil)
            #expect(state.error?.contains("실행 기록 확정 실패") == true)
            do {
                _ = try await engine.purgeOutput(runID: id)
                #expect(try await engine.state().activeRunID == nil)
                #expect(try await engine.state().error == nil)
            } catch { _ = await engine.shutdown(); throw error }
            #expect(await engine.shutdown())
        }
    }
    @Test func workspaceDocumentsHaveAnIndependentVersionedJournal() throws {
        let fixture = try RuntimeFixture(); defer { fixture.remove() }
        let journal = try RuntimeJournal(directory: fixture.root); defer { journal.close() }
        var db: OpaquePointer?
        #expect(sqlite3_open(fixture.root.appendingPathComponent("runtime.sqlite").path, &db) == SQLITE_OK)
        defer { sqlite3_close(db) }
        var statement: OpaquePointer?
        #expect(sqlite3_prepare_v2(db, "SELECT count(*) FROM sqlite_master WHERE name IN ('workspace_tasks','parallel_manifest','parallel_import','parallel_events')", -1, &statement, nil) == SQLITE_OK)
        defer { sqlite3_finalize(statement) }
        #expect(sqlite3_step(statement) == SQLITE_ROW)
        #expect(sqlite3_column_int(statement, 0) == 4)
    }
    @Test func legacyImportIsImmutableAndExecutionFinalizesWithoutAnyUI() async throws {
        let fixture = try WorkspaceEngineFixture(); defer { fixture.runtime.remove() }
        var original = AgentTask(workspace: fixture.repo.path, goal: "imported", provider: .codex)
        original.runs[0].state = .needsReview
        try await AgentTaskStore(directory: fixture.legacy).save([original])
        let bytes = try Data(contentsOf: fixture.legacy.appendingPathComponent("tasks.json"))
        try await fixture.runtime.grant([fixture.script]) {
            let engine = try await fixture.open()
            #expect(try await engine.state().tasks.map(\.id) == [original.id])
            #expect(throws: (any Error).self) { try WorkspaceLease(directory: fixture.legacy, lockDirectory: fixture.locks) }
            let id = try await engine.start(workspace: fixture.repo.path, goal: "합성 실행", provider: .codex)
            let state = try await fixture.finished(engine)
            let run = try #require(state.tasks.flatMap(\.runs).first(where: { $0.id == id }))
            #expect(run.state == .needsReview)
            #expect(run.after != nil)
            #expect(run.output.contains("한글 synthetic"))
            #expect(run.processID == nil)
            #expect(try Data(contentsOf: fixture.legacy.appendingPathComponent("tasks.json")) == bytes)
            let receipt = try #require(state.snapshot.runs.first(where: { $0.id == id }))
            #expect(try await engine.host.queryReceipt(receipt.commandID).delivery == .observed)
            let exported = fixture.runtime.root.appendingPathComponent("export")
            try await engine.exportLegacy(to: exported)
            #expect(try await AgentTaskStore(directory: exported).load().count == 2)
            #expect(try await AgentTaskStore(directory: exported).load().flatMap(\.runs).allSatisfy { $0.output.isEmpty })
            #expect(await engine.shutdown())
            let reopened = try await fixture.open()
            #expect(try await reopened.state().tasks.count == 2)
            #expect(try String(contentsOf: fixture.repo.appendingPathComponent("effect"), encoding: .utf8) == "x")
            #expect(await reopened.shutdown())
        }
    }

    @Test func sourceTamperingBlocksNewExecutionAndRollback() async throws {
        let fixture = try WorkspaceEngineFixture(); defer { fixture.runtime.remove() }
        try await fixture.runtime.grant([fixture.script]) {
            let engine = try await fixture.open()
            try Data("[]".utf8).write(to: fixture.legacy.appendingPathComponent("tasks.json"))
            await #expect(throws: RuntimeFailure.storageBlocked) {
                try await engine.start(workspace: fixture.repo.path, goal: "blocked", provider: .codex)
            }
            await #expect(throws: RuntimeFailure.storageBlocked) {
                try await engine.exportLegacy(to: fixture.runtime.root.appendingPathComponent("export"))
            }
            #expect(try await engine.state().snapshot.runs.isEmpty)
            #expect(!FileManager.default.fileExists(atPath: fixture.repo.appendingPathComponent("effect").path))
            #expect(await engine.shutdown())
        }
    }

    @Test func sourceChangeDuringPreparationPreventsGO() async throws {
        let fixture = try WorkspaceEngineFixture(); defer { fixture.runtime.remove() }
        try await fixture.runtime.grant([fixture.script]) {
            _ = try await BoundedCommand.run(executable: URL(fileURLWithPath: "/usr/bin/git"), arguments: ["init", "-q"], directory: fixture.repo)
            let gate = WorkspacePreparationGate(execution: .init(launcher: fixture.runtime.launcher, executable: fixture.script, directory: fixture.repo))
            let engine = try await RuntimeWorkspaceEngine(syntheticDirectory: fixture.store, legacyDirectory: fixture.legacy, lockDirectory: fixture.locks) { _, _, _ in gate }
            _ = try await engine.start(workspace: fixture.repo.path, goal: "tamper during preparation", provider: .codex)
            try await gate.ready()
            try Data("[]".utf8).write(to: fixture.legacy.appendingPathComponent("tasks.json"))
            await gate.release()
            let result = try await fixture.finished(engine)
            #expect(result.snapshot.runs.first?.state == .failed)
            #expect(!FileManager.default.fileExists(atPath: fixture.repo.appendingPathComponent("effect").path))
            let run = try #require(result.snapshot.runs.first)
            #expect(try await engine.host.queryReceipt(run.commandID).delivery == .notDispatched)
            #expect(await engine.shutdown())
        }
    }

    @Test func taskAndReceiptRollbackTogetherBeforeGOOnStorageFailure() async throws {
        let fixture = try WorkspaceEngineFixture(); defer { fixture.runtime.remove() }
        try await fixture.runtime.grant([fixture.script]) {
            let engine = try await fixture.open()
            var database: OpaquePointer?
            #expect(sqlite3_open(fixture.store.appendingPathComponent("runtime.sqlite").path, &database) == SQLITE_OK)
            defer { sqlite3_close(database) }
            #expect(sqlite3_exec(database, "CREATE TRIGGER reject_workspace_start BEFORE INSERT ON workspace_runs BEGIN SELECT RAISE(ABORT,'synthetic disk failure'); END", nil, nil, nil) == SQLITE_OK)
            await #expect(throws: RuntimeFailure.storageBlocked) {
                try await engine.start(workspace: fixture.repo.path, goal: "atomic", provider: .codex)
            }
            let state = try await engine.state()
            #expect(state.tasks.isEmpty)
            #expect(state.snapshot.runs.isEmpty)
            #expect(try await engine.host.events(after: 0).events.isEmpty)
            #expect(!FileManager.default.fileExists(atPath: fixture.repo.appendingPathComponent("effect").path))
            #expect(await engine.shutdown())
        }
    }

    @Test func databaseCommitWithoutMarkerReconcilesAndOrphanMarkerDoesNotImport() async throws {
        let fixture = try WorkspaceEngineFixture(); defer { fixture.runtime.remove() }
        let source = try RuntimeLegacySource(directory: fixture.legacy)
        let journal = try RuntimeJournal(directory: fixture.store)
        try journal.importWorkspace(source); journal.close()
        let engine = try await fixture.open()
        #expect(FileManager.default.fileExists(atPath: fixture.store.appendingPathComponent("runtime-owner.json").path))
        #expect(await engine.shutdown())
        let other = try WorkspaceEngineFixture(); defer { other.runtime.remove() }
        try RuntimeLegacySource.reconcileMarker(directory: other.store, manifest: RuntimeLegacySource(directory: other.legacy).manifest)
        await #expect(throws: RuntimeFailure.storageBlocked) { try await other.open() }
    }

    @Test func quitDrainsOwnedExecutionButReadOnlyDetachDoesNot() async throws {
        let fixture = try WorkspaceEngineFixture(body: "printf x >> effect\nexec /bin/sleep 30\n")
        defer { fixture.runtime.remove() }
        try await fixture.runtime.grant([fixture.script]) {
            let engine = try await fixture.open()
            let id = try await engine.start(workspace: fixture.repo.path, goal: "long", provider: .codex)
            for _ in 0..<200 {
                if try await engine.state().snapshot.runs.first?.state == .running { break }
                try await Task.sleep(for: .milliseconds(5))
            }
            let process = try #require(try await engine.state().snapshot.runs.first?.process)
            #expect(kill(process.pid, 0) == 0)
            // No observer, view or terminal is required to keep the execution alive.
            try await Task.sleep(for: .milliseconds(30))
            #expect(try await engine.state().activeRunID == id)
            #expect(await engine.shutdown())
            #expect(kill(-process.pgid, 0) == -1)
        }
    }

}

private struct WorkspaceEngineFixture {
    let runtime: RuntimeFixture
    let repo: URL
    let legacy: URL
    let store: URL
    let locks: URL
    let script: URL
    init(body: String = "printf x >> effect\nprintf '한글 synthetic\\n'\n") throws {
        runtime = try RuntimeFixture()
        repo = runtime.root.appendingPathComponent("repo")
        legacy = runtime.root.appendingPathComponent("legacy")
        store = runtime.root.appendingPathComponent("store")
        locks = runtime.root.appendingPathComponent("shared-locks")
        for directory in [repo, legacy, store] {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        }
        script = repo.appendingPathComponent("fixture.sh")
        try Data(("#!/bin/sh\n" + body).utf8).write(to: script)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: script.path)
    }
    func open() async throws -> RuntimeWorkspaceEngine {
        let initialized = try await BoundedCommand.run(executable: URL(fileURLWithPath: "/usr/bin/git"), arguments: ["init"], directory: repo)
        guard initialized.exitCode == 0 else { throw RuntimeFailure.invalidScope }
        let launcher = runtime.launcher; let executable = script
        return try await RuntimeWorkspaceEngine(syntheticDirectory: store, legacyDirectory: legacy, lockDirectory: locks) { path, _, _ in
            SyntheticRuntimeExecution(launcher: launcher, executable: executable, directory: URL(fileURLWithPath: path))
        }
    }
    func finished(_ engine: RuntimeWorkspaceEngine) async throws -> RuntimeWorkspaceState {
        for _ in 0..<500 {
            let state = try await engine.state()
            if state.activeRunID == nil, !state.busy { return state }
            if let error = state.error { throw AgentRuntimeError.message(error) }
            try await Task.sleep(for: .milliseconds(10))
        }
        throw RuntimeFailure.notReady
    }
}

private actor WorkspacePreparationGate: RuntimeExecution {
    let execution: SyntheticRuntimeExecution
    var prepared = false
    var continuation: CheckedContinuation<Void, Never>?
    init(execution: SyntheticRuntimeExecution) { self.execution = execution }
    func prepare(runID: UUID, generation: UUID) async throws -> any PreparedRuntimeExecution {
        let process = try await execution.prepare(runID: runID, generation: generation)
        prepared = true
        await withCheckedContinuation { continuation = $0 }
        return process
    }
    func ready() async throws {
        for _ in 0..<500 {
            if prepared && continuation != nil { return }
            try await Task.sleep(for: .milliseconds(5))
        }
        throw RuntimeFailure.notReady
    }
    func release() { continuation?.resume(); continuation = nil }
}
