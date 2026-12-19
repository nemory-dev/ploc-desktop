import CSQLite
import Darwin
import Foundation
import Testing
import PlocCore
import PlocRuntimeProtocol
@testable import PlocRuntime

@Suite(.serialized)
struct InProcessRuntimeTests {
    @Test func duplicateCommandAndReconnectNeverSpawnAgain() async throws {
        let fixture = try RuntimeFixture()
        defer { fixture.remove() }
        let script = try fixture.script("printf x >> marker\nprintf '한글 synthetic\\n'\n")
        try await fixture.grant([script]) {
            let host = try makeHost(fixture, script)
            let command = try await startCommand(host)
            let first = try await host.execute(command)
            let run = try await finished(host)
            #expect(run.state == .exited)
            #expect(run.exitCode == 0)
            let replay = try await host.execute(command)
            #expect(first.commandID == replay.commandID)
            #expect(first.acceptedRevision == replay.acceptedRevision)
            #expect(replay.delivery == .observed)
            let wire = RuntimeWireSession(host: host)
            _ = await wire.respond(try JSONEncoder().encode(RuntimeRequest(operation: .handshake)))
            let reply = try JSONDecoder().decode(RuntimeReply.self, from: await wire.respond(
                JSONEncoder().encode(RuntimeRequest(operation: .snapshot))))
            #expect(reply.snapshot?.runs.count == 1)
            #expect(try String(contentsOf: fixture.root.appendingPathComponent("marker"), encoding: .utf8) == "x")
            let events = try await host.events(after: 0)
            let stdout = events.events.filter { $0.stream == .stdout }.reduce(into: Data()) { $0.append($1.bytes ?? Data()) }
            #expect(String(decoding: stdout, as: UTF8.self) == "한글 synthetic\n")
            #expect(try await host.events(after: events.nextSequence).events.isEmpty)
            await host.shutdown()
        }
    }

    @Test func scopeConflictsAndUnsupportedCommandsHaveNoEffect() async throws {
        let fixture = try RuntimeFixture()
        defer { fixture.remove() }
        let script = try fixture.script("printf x >> marker\n")
        try await fixture.grant([script]) {
            let host = try makeHost(fixture, script)
            let original = try await startCommand(host)
            var wrong = original
            wrong.storageID = UUID()
            await #expect(throws: RuntimeFailure.invalidScope) { try await host.execute(wrong) }
            wrong = original; wrong.serviceEpoch = UUID()
            await #expect(throws: RuntimeFailure.staleEpoch) { try await host.execute(wrong) }
            wrong = original; wrong.workspaceID = UUID()
            await #expect(throws: RuntimeFailure.invalidScope) { try await host.execute(wrong) }
            wrong = original; wrong.expectedRevision = 99
            await #expect(throws: RuntimeFailure.staleRevision) { try await host.execute(wrong) }
            wrong = original; wrong.kind = .answerApproval
            await #expect(throws: RuntimeFailure.unsupported) { try await host.execute(wrong) }
            wrong = original; wrong.startTask = .init(goal: "   ")
            await #expect(throws: RuntimeFailure.malformed) { try await host.execute(wrong) }
            #expect(try await host.snapshot().runs.isEmpty)
            #expect(!fixture.markerExists)
            _ = try await host.execute(original)
            _ = try await finished(host)
            wrong = original; wrong.startTask = .init(goal: "changed")
            await #expect(throws: RuntimeFailure.conflict) { try await host.execute(wrong) }
            #expect(try await host.queryReceipt(original.commandID).delivery == .observed)
            await host.shutdown()
        }
    }

    @Test func concurrentStartsUseOneRevisionAndOneWorkspace() async throws {
        let fixture = try RuntimeFixture()
        defer { fixture.remove() }
        let script = try fixture.script("printf x >> marker\nexec /bin/sleep 30\n")
        try await fixture.grant([script]) {
            let host = try makeHost(fixture, script)
            let first = try await startCommand(host)
            var second = first; second.commandID = UUID()
            async let a = result(host, first)
            async let b = result(host, second)
            let results = await [a, b]
            #expect(results.filter { $0 }.count == 1)
            #expect(try await host.snapshot().runs.count == 1)
            // READY/GO transitions advance revision after execute() returns. Inspect
            // workspaceBusy only after those transitions; the fixture then sleeps
            // without emitting output or changing revision until interrupted.
            for _ in 0..<500 {
                if try await host.snapshot().runs.first?.state == .running { break }
                try await Task.sleep(for: .milliseconds(10))
            }
            #expect(try await host.snapshot().runs.first?.state == .running)
            let busy = try await startCommand(host)
            await #expect(throws: RuntimeFailure.workspaceBusy) { try await host.execute(busy) }
            let snapshot = try await host.snapshot()
            let interrupt = RuntimeCommand(kind: .interruptRun, storageID: snapshot.storageID,
                serviceEpoch: host.serviceEpoch, workspaceID: snapshot.workspaceID,
                expectedRevision: snapshot.revision, runID: snapshot.runs[0].id)
            _ = try await host.execute(interrupt)
            #expect(try await finished(host).state == .interrupted)
            await host.shutdown()
        }
    }

    @Test func receiptsSurviveReopenButOldEpochCannotStartNewWork() async throws {
        let fixture = try RuntimeFixture()
        defer { fixture.remove() }
        let script = try fixture.script("printf x >> marker\n")
        try await fixture.grant([script]) {
            let host = try makeHost(fixture, script)
            let command = try await startCommand(host)
            _ = try await host.execute(command)
            _ = try await finished(host)
            let cursor = try await host.snapshot().eventSequence
            await host.shutdown()
            let reopened = try makeHost(fixture, script)
            #expect(reopened.serviceEpoch != host.serviceEpoch)
            #expect(try await reopened.queryReceipt(command.commandID).delivery == .observed)
            #expect(try await reopened.execute(command).delivery == .observed)
            #expect(try await reopened.snapshot().eventSequence == cursor)
            var stale = command; stale.commandID = UUID()
            await #expect(throws: RuntimeFailure.staleEpoch) { try await reopened.execute(stale) }
            #expect(try String(contentsOf: fixture.root.appendingPathComponent("marker"), encoding: .utf8) == "x")
            await reopened.shutdown()
        }
    }

    @Test func secondWriterAndSymlinkOrCorruptDatabaseAreRejected() async throws {
        let fixture = try RuntimeFixture()
        defer { fixture.remove() }
        let host = try makeHost(fixture, URL(fileURLWithPath: "/usr/bin/true"))
        #expect(throws: (any Error).self) { try makeHost(fixture, URL(fileURLWithPath: "/usr/bin/true")) }
        await host.shutdown()
        let database = fixture.root.appendingPathComponent("runtime.sqlite")
        let original = fixture.root.appendingPathComponent("original.sqlite")
        try FileManager.default.moveItem(at: database, to: original)
        try FileManager.default.createSymbolicLink(at: database, withDestinationURL: original)
        #expect(throws: RuntimeFailure.storageBlocked) { try makeHost(fixture, URL(fileURLWithPath: "/usr/bin/true")) }
        try FileManager.default.removeItem(at: database)
        try Data("corrupt fixture".utf8).write(to: database)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: database.path)
        #expect(throws: RuntimeFailure.storageBlocked) { try makeHost(fixture, URL(fileURLWithPath: "/usr/bin/true")) }
        #expect(try Data(contentsOf: database) == Data("corrupt fixture".utf8))
    }

    @Test func failedTransactionPublishesNoReceiptRunOrEvent() async throws {
        let fixture = try RuntimeFixture()
        defer { fixture.remove() }
        let script = try fixture.script("printf x >> marker\n")
        try await fixture.grant([script]) {
            let host = try makeHost(fixture, script)
            let command = try await startCommand(host)
            try database(fixture, "CREATE TRIGGER fail_receipt BEFORE INSERT ON receipts BEGIN SELECT RAISE(ABORT, 'synthetic'); END")
            await #expect(throws: RuntimeFailure.storageBlocked) { try await host.execute(command) }
            await #expect(throws: RuntimeFailure.notFound) { try await host.queryReceipt(command.commandID) }
            let state = try await host.snapshot()
            #expect(state.runs.isEmpty)
            #expect(state.revision == 0)
            #expect(state.eventSequence == 0)
            #expect(await host.health().state == .storageBlocked)
            #expect(!fixture.markerExists)
            await host.shutdown()
        }
    }

    @Test func restartQuarantinesUnfinishedDispatchWithoutSpawning() async throws {
        let fixture = try RuntimeFixture()
        defer { fixture.remove() }
        let script = try fixture.script("printf forbidden >> marker\n")
        // Seed the persisted crash boundary rather than pretending an orderly stop is a crash.
        let command = RuntimeCommand(kind: .startTask)
        let run = RuntimeRunSnapshot(commandID: command.commandID, goal: "synthetic crash boundary")
        let journal = try RuntimeJournal(directory: fixture.root)
        _ = try journal.accept(command, hash: "seeded synthetic hash", run: run, isNew: true)
        var running = run; running.state = .running
        try journal.transition(running, delivery: .dispatching)
        let before = try journal.snapshot().eventSequence
        journal.close()
        let host = try makeHost(fixture, script)
        let recovered = try await host.snapshot()
        #expect(recovered.runs.first?.state == .unknown)
        #expect(recovered.eventSequence == before + 1)
        #expect(try await host.queryReceipt(command.commandID).delivery == .unknown)
        let denied = try await startCommand(host)
        await #expect(throws: RuntimeFailure.workspaceBusy) { try await host.execute(denied) }
        #expect(!fixture.markerExists)
        await host.shutdown()
        let reopened = try makeHost(fixture, script)
        #expect(try await reopened.snapshot().eventSequence == recovered.eventSequence)
        #expect(!fixture.markerExists)
        await reopened.shutdown()
    }

    @Test func cancellingWhilePreparationIsSuspendedNeverSendsGO() async throws {
        let fixture = try RuntimeFixture()
        defer { fixture.remove() }
        let script = try fixture.script("printf forbidden >> marker\n")
        try await fixture.grant([script]) {
            let gate = PreparationGate(execution: SyntheticRuntimeExecution(launcher: fixture.launcher, executable: script, directory: fixture.root))
            let host = try InProcessRuntimeHost(syntheticDirectory: fixture.root, execution: gate)
            let command = try await startCommand(host)
            do {
                _ = try await host.execute(command)
                let identity = try await gate.waitUntilPrepared()
                let snapshot = try await host.snapshot()
                let stop = RuntimeCommand(kind: .interruptRun, storageID: snapshot.storageID, serviceEpoch: host.serviceEpoch,
                    workspaceID: snapshot.workspaceID, expectedRevision: snapshot.revision, runID: snapshot.runs[0].id)
                _ = try await host.execute(stop)
                await gate.release()
                #expect(try await finished(host).state == .interrupted)
                #expect(try await host.queryReceipt(command.commandID).delivery == .notDispatched)
                #expect(try await host.queryReceipt(stop.commandID).delivery == .observed)
                #expect(!fixture.markerExists)
                #expect(kill(identity.pid, 0) == -1 && errno == ESRCH)
            } catch {
                await gate.release()
                await host.shutdown()
                throw error
            }
            await host.shutdown()
        }
    }

    @Test(arguments: [900_000, 1_100_000])
    func outputPagesAreBoundedAndTruncationIsExplicit(byteCount: Int) async throws {
        let fixture = try RuntimeFixture()
        defer { fixture.remove() }
        let script = try fixture.script("/usr/bin/head -c \(byteCount) /dev/zero\n")
        try await fixture.grant([script]) {
            let host = try makeHost(fixture, script)
            _ = try await host.execute(startCommand(host))
            let run = try await finished(host)
            #expect(run.outputTruncated == (byteCount > 1_048_576))
            #expect(run.state == (byteCount > 1_048_576 ? .failed : .exited), "exit=\(String(describing: run.exitCode)), notice=\(run.responseNotice ?? "none")")
            var cursor: UInt64 = 0
            var retained = Data()
            var pages = 0
            while true {
                let page = try await host.events(after: cursor)
                #expect(try JSONEncoder().encode(page).count <= 256 * 1024)
                #expect(page.nextSequence > cursor)
                for event in page.events where event.stream == .stdout { retained.append(event.bytes ?? Data()) }
                pages += 1
                cursor = page.nextSequence
                if !page.hasMore { break }
            }
            #expect(pages > 1)
            #expect(retained.count == min(byteCount, 1_048_576))
            #expect(retained.allSatisfy { $0 == 0 })
            #expect(try await host.events(after: cursor).events.isEmpty)
            await #expect(throws: RuntimeFailure.malformed) { try await host.events(after: cursor + 1) }
            await host.shutdown()
        }
    }

    @Test func diskFailureStillAllowsShutdownToReapOwnedProcess() async throws {
        let fixture = try RuntimeFixture()
        defer { fixture.remove() }
        let script = try fixture.script("printf x >> marker\nexec /bin/sleep 30\n")
        try await fixture.grant([script]) {
            let host = try makeHost(fixture, script)
            _ = try await host.execute(startCommand(host))
            let process = try await runningProcess(host)
            try database(fixture, "CREATE TRIGGER fail_event BEFORE INSERT ON events BEGIN SELECT RAISE(ABORT, 'synthetic'); END")
            let snapshot = try await host.snapshot()
            let stop = RuntimeCommand(kind: .interruptRun, storageID: snapshot.storageID, serviceEpoch: host.serviceEpoch,
                workspaceID: snapshot.workspaceID, expectedRevision: snapshot.revision, runID: snapshot.runs[0].id)
            await #expect(throws: RuntimeFailure.storageBlocked) { try await host.execute(stop) }
            await #expect(throws: RuntimeFailure.notFound) { try await host.queryReceipt(stop.commandID) }
            for _ in 0..<50 {
                if kill(process.pid, 0) == -1 && errno == ESRCH { break }
                try await Task.sleep(for: .milliseconds(10))
            }
            // Storage failure must not prevent the explicit, already-scoped stop.
            #expect(kill(process.pid, 0) == -1 && errno == ESRCH)
            await host.shutdown()
            #expect(kill(process.pid, 0) == -1 && errno == ESRCH)
            #expect(await host.health().state == .closed)
            try database(fixture, "DROP TRIGGER fail_event")
            let recovered = try makeHost(fixture, script)
            #expect(try await recovered.snapshot().runs.first?.state == .unknown)
            await recovered.shutdown()
        }
    }

    @Test func storagePermissionsBackupAndUnknownSchemaAreChecked() async throws {
        let fixture = try RuntimeFixture()
        defer { fixture.remove() }
        let host = try makeHost(fixture, URL(fileURLWithPath: "/usr/bin/true"))
        for name in ["", "runtime.sqlite", "runtime.sqlite-wal", "runtime.sqlite-shm"] {
            let url = name.isEmpty ? fixture.root : fixture.root.appendingPathComponent(name)
            let values = try url.resourceValues(forKeys: [.isExcludedFromBackupKey])
            #expect(values.isExcludedFromBackup == true)
            var info = stat()
            #expect(lstat(url.path, &info) == 0)
            #expect(info.st_mode & 0o077 == 0)
        }
        await host.shutdown()
        try database(fixture, "PRAGMA user_version=99")
        #expect(throws: RuntimeFailure.versionMismatch) { try makeHost(fixture, URL(fileURLWithPath: "/usr/bin/true")) }
        try database(fixture, "PRAGMA user_version=1")
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: fixture.root.appendingPathComponent("runtime.sqlite").path)
        #expect(throws: RuntimeFailure.storageBlocked) { try makeHost(fixture, URL(fileURLWithPath: "/usr/bin/true")) }
    }

    @Test func missingTailEventIsAnErrorAndItsSequenceIsNeverReused() async throws {
        let fixture = try RuntimeFixture()
        defer { fixture.remove() }
        let journal = try RuntimeJournal(directory: fixture.root)
        let command = RuntimeCommand(kind: .startTask)
        var run = RuntimeRunSnapshot(commandID: command.commandID, goal: "synthetic")
        _ = try journal.accept(command, hash: "synthetic", run: run, isNew: true)
        run.state = .exited
        try journal.transition(run, delivery: .observed)
        let cursor = try journal.snapshot().eventSequence
        try database(fixture, "DELETE FROM events WHERE sequence=(SELECT MAX(sequence) FROM events)")
        #expect(throws: RuntimeFailure.storageBlocked) { try journal.events(after: cursor - 1) }
        try journal.transition(run, delivery: .observed)
        #expect(try journal.snapshot().eventSequence > cursor)
        journal.close()
    }

    @Test func symlinkLockDirectoryIsRejectedWithoutCreatingExternalLock() throws {
        let fixture = try RuntimeFixture()
        let outside = try RuntimeFixture()
        defer { fixture.remove(); outside.remove() }
        try FileManager.default.createSymbolicLink(at: fixture.root.appendingPathComponent("locks"), withDestinationURL: outside.root)
        #expect(throws: RuntimeFailure.storageBlocked) { try makeHost(fixture, URL(fileURLWithPath: "/usr/bin/true")) }
        #expect(try FileManager.default.contentsOfDirectory(atPath: outside.root.path).isEmpty)
    }

    @Test func replacingDatabaseBlocksMutationAndPreservesReplacement() async throws {
        let fixture = try RuntimeFixture()
        defer { fixture.remove() }
        let host = try makeHost(fixture, URL(fileURLWithPath: "/usr/bin/true"))
        let command = try await startCommand(host)
        let file = fixture.root.appendingPathComponent("runtime.sqlite")
        try FileManager.default.moveItem(at: file, to: fixture.root.appendingPathComponent("moved.sqlite"))
        let replacement = Data("replacement synthetic".utf8)
        try replacement.write(to: file)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        await #expect(throws: RuntimeFailure.storageBlocked) { try await host.execute(command) }
        #expect(try Data(contentsOf: file) == replacement)
        await host.shutdown()
    }

    @Test(arguments: ["database", "missing", "directory"], [false, true])
    func changedStoragePathsBlockReadsAndMutations(change: String, readFirst: Bool) async throws {
        let fixture = try RuntimeFixture()
        let movedDirectory = fixture.root.appendingPathExtension("moved")
        defer { fixture.remove(); try? FileManager.default.removeItem(at: movedDirectory) }
        let host = try makeHost(fixture, URL(fileURLWithPath: "/usr/bin/true"))
        let command = try await startCommand(host)
        let file = fixture.root.appendingPathComponent("runtime.sqlite")
        let replacement = Data("replacement synthetic".utf8)
        if change == "directory" {
            try FileManager.default.moveItem(at: fixture.root, to: movedDirectory)
            try FileManager.default.createDirectory(at: fixture.root, withIntermediateDirectories: false,
                attributes: [.posixPermissions: 0o700])
        } else {
            try FileManager.default.moveItem(at: file, to: fixture.root.appendingPathComponent("moved.sqlite"))
        }
        if change != "missing" {
            try replacement.write(to: file)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        }
        if readFirst {
            await #expect(throws: RuntimeFailure.storageBlocked) { try await host.snapshot() }
            await #expect(throws: RuntimeFailure.storageBlocked) { try await host.events(after: 0) }
            await #expect(throws: RuntimeFailure.storageBlocked) { try await host.queryReceipt(command.commandID) }
        }
        await #expect(throws: RuntimeFailure.storageBlocked) { try await host.execute(command) }
        #expect(await host.health().state == .storageBlocked)
        if change == "missing" {
            #expect(!FileManager.default.fileExists(atPath: file.path))
        } else {
            #expect(try Data(contentsOf: file) == replacement)
        }
        await host.shutdown()
    }

    @Test func simultaneousShutdownWaitsForTheSameDrain() async throws {
        let fixture = try RuntimeFixture()
        defer { fixture.remove() }
        let script = try fixture.script("printf forbidden >> marker\n")
        try await fixture.grant([script]) {
            let gate = PreparationGate(execution: SyntheticRuntimeExecution(launcher: fixture.launcher, executable: script, directory: fixture.root))
            let host = try InProcessRuntimeHost(syntheticDirectory: fixture.root, execution: gate)
            _ = try await host.execute(startCommand(host))
            _ = try await gate.waitUntilPrepared()
            let first = Task { await host.shutdown() }
            for _ in 0..<100 {
                if await host.health().state != .ready { break }
                try await Task.sleep(for: .milliseconds(1))
            }
            let probe = ShutdownProbe()
            let second = Task { await probe.start(); await host.shutdown(); await probe.finish() }
            while await !probe.started { await Task.yield() }
            try await Task.sleep(for: .milliseconds(20))
            #expect(await !probe.finished)
            await gate.release()
            await first.value
            await second.value
            #expect(await probe.finished)
            #expect(await host.health().state == .closed)
            #expect(!fixture.markerExists)
            let reopened = try makeHost(fixture, script)
            await reopened.shutdown()
        }
    }

    @Test func failedDispatchCommitNeverOpensPreparedGate() async throws {
        let fixture = try RuntimeFixture()
        defer { fixture.remove() }
        let script = try fixture.script("printf forbidden >> marker\n")
        try await fixture.grant([script]) {
            let gate = PreparationGate(execution: SyntheticRuntimeExecution(launcher: fixture.launcher, executable: script, directory: fixture.root))
            let host = try InProcessRuntimeHost(syntheticDirectory: fixture.root, execution: gate)
            let command = try await startCommand(host)
            _ = try await host.execute(command)
            let identity = try await gate.waitUntilPrepared()
            try database(fixture, "CREATE TRIGGER fail_dispatch BEFORE INSERT ON events BEGIN SELECT RAISE(ABORT, 'synthetic'); END")
            await gate.release()
            for _ in 0..<100 {
                if await host.health().state == .storageBlocked, kill(identity.pid, 0) == -1 && errno == ESRCH { break }
                try await Task.sleep(for: .milliseconds(10))
            }
            #expect(await host.health().state == .storageBlocked)
            #expect(try await host.queryReceipt(command.commandID).delivery == .notDispatched)
            #expect(!fixture.markerExists)
            #expect(kill(identity.pid, 0) == -1 && errno == ESRCH)
            await host.shutdown()
        }
    }

    @Test func reapedLeaderDoesNotConfirmThatItsGroupWasStopped() async throws {
        let fixture = try RuntimeFixture()
        defer { fixture.remove() }
        let script = try fixture.script("/bin/sleep 30 >/dev/null 2>&1 &\nprintf '%s' \"$!\" > descendant-pid\nexit 0\n")
        try await fixture.grant([script]) {
            let execution = SyntheticRuntimeExecution(launcher: fixture.launcher, executable: script, directory: fixture.root)
            let prepared = try await execution.prepare(runID: UUID(), generation: UUID())
            defer { _ = prepared.stop() }
            try prepared.start()
            await #expect(throws: (any Error).self) { try await prepared.collect() }
            let pid = try #require(Int32(String(contentsOf: fixture.root.appendingPathComponent("descendant-pid"), encoding: .utf8)))
            let identity = try #require(ProcessIdentity.capture(pid))
            defer {
                // Only the fixture-reported, identity-matching member of this owned group.
                if ProcessIdentity.capture(pid) == identity, getpgid(pid) == prepared.identity.pgid { kill(pid, SIGKILL) }
            }
            #expect(getpgid(pid) == prepared.identity.pgid)
            #expect(!prepared.stop())
            if ProcessIdentity.capture(pid) == identity, getpgid(pid) == prepared.identity.pgid { kill(pid, SIGKILL) }
            for _ in 0..<200 {
                if kill(pid, 0) == -1 && errno == ESRCH { break }
                try await Task.sleep(for: .milliseconds(10))
            }
            #expect(kill(pid, 0) == -1 && errno == ESRCH)
        }
    }

    private func runningProcess(_ host: InProcessRuntimeHost) async throws -> RuntimeProcessRecord {
        for _ in 0..<500 {
            if let run = try await host.snapshot().runs.first, run.state == .running, let process = run.process { return process }
            try await Task.sleep(for: .milliseconds(10))
        }
        throw RuntimeFailure.notReady
    }
    private func database(_ fixture: RuntimeFixture, _ sql: String) throws {
        var handle: OpaquePointer?
        guard sqlite3_open(fixture.root.appendingPathComponent("runtime.sqlite").path, &handle) == SQLITE_OK else {
            sqlite3_close(handle); throw RuntimeFailure.storageBlocked
        }
        defer { sqlite3_close(handle) }
        guard sqlite3_exec(handle, sql, nil, nil, nil) == SQLITE_OK else { throw RuntimeFailure.storageBlocked }
    }

    private func makeHost(_ fixture: RuntimeFixture, _ executable: URL) throws -> InProcessRuntimeHost {
        try InProcessRuntimeHost(syntheticDirectory: fixture.root,
            execution: SyntheticRuntimeExecution(launcher: fixture.launcher, executable: executable, directory: fixture.root))
    }
    private func startCommand(_ host: InProcessRuntimeHost) async throws -> RuntimeCommand {
        let snapshot = try await host.snapshot()
        return RuntimeCommand(kind: .startTask, storageID: snapshot.storageID, serviceEpoch: host.serviceEpoch,
            workspaceID: snapshot.workspaceID, expectedRevision: snapshot.revision, startTask: .init(goal: "synthetic"))
    }
    private func result(_ host: InProcessRuntimeHost, _ command: RuntimeCommand) async -> Bool {
        do { _ = try await host.execute(command); return true } catch { return false }
    }
    private func finished(_ host: InProcessRuntimeHost) async throws -> RuntimeRunSnapshot {
        for _ in 0..<500 {
            if let run = try await host.snapshot().runs.first, !run.state.isActive { return run }
            try await Task.sleep(for: .milliseconds(10))
        }
        throw RuntimeFailure.notReady
    }
}

private actor PreparationGate: RuntimeExecution {
    private let execution: SyntheticRuntimeExecution
    private var prepared: (any PreparedRuntimeExecution)?
    private var continuation: CheckedContinuation<Void, Never>?
    init(execution: SyntheticRuntimeExecution) { self.execution = execution }
    func prepare(runID: UUID, generation: UUID) async throws -> any PreparedRuntimeExecution {
        let value = try await execution.prepare(runID: runID, generation: generation)
        prepared = value
        await withCheckedContinuation { continuation = $0 }
        return value
    }
    func waitUntilPrepared() async throws -> RuntimeProcessRecord {
        for _ in 0..<500 {
            if let prepared, continuation != nil { return prepared.identity }
            try await Task.sleep(for: .milliseconds(10))
        }
        throw RuntimeFailure.notReady
    }
    func release() { continuation?.resume(); continuation = nil }
}

private actor ShutdownProbe {
    private(set) var started = false
    private(set) var finished = false
    func start() { started = true }
    func finish() { finished = true }
}
