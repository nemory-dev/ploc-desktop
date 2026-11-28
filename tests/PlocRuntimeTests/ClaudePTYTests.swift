import CSQLite
import Darwin
import Foundation
import PlocCore
import PlocRuntimeProtocol
import Testing
@testable import PlocRuntime

private let claudePTYFixture = #"""
#!/usr/bin/python3
import sys,json,os,tty,signal,time,pathlib,sqlite3
if 'auth' in sys.argv:
 print(json.dumps({'loggedIn':True,'authMethod':'claude.ai','apiProvider':'firstParty'}));sys.exit(0)
state=json.loads(sqlite3.connect('runtime.sqlite').execute('SELECT payload FROM runs ORDER BY rowid DESC LIMIT 1').fetchone()[0])
assert state['state']=='running'
assert state['providerSessionID']==sys.argv[sys.argv.index('--resume' if '--resume' in sys.argv else '--session-id')+1]
pathlib.Path('launch-args').write_text(json.dumps(sys.argv[1:]))
tty.setraw(0)
signal.signal(signal.SIGINT,signal.SIG_IGN)
os.write(1,b'\x1b[?1049hREADY\x1b[6n\x1b[c\x1b]52;c;Q0xJUA==\x07')
os.write(1,'한'.encode()[:1]);time.sleep(.01);os.write(1,'한'.encode()[1:])
while True:
 b=os.read(0,65536)
 if not b: sys.exit(0)
 with open('input-effect','ab') as f:f.write(b)
 if b'END' in b:
  os.write(1,b'FINAL\x1b[?1049l');sys.exit(0)
 os.write(1,b'ECHO:'+b)
"""#

@Suite(.serialized) struct ClaudePTYTests {
    @Test func terminalLeaseIsExclusiveAndDetachKeepsOwnedProcess() async throws {
        let f = try RuntimeFixture(); defer { f.remove() }
        let cli = try script(f)
        try await f.grant([cli]) {
            let session = UUID().uuidString.lowercased()
            let host = try InProcessRuntimeHost(syntheticDirectory: f.root, execution: ClaudeRuntimeExecution(
                launcher: f.launcher, executable: cli, directory: f.root, sessionID: session))
            let initial = try await host.snapshot()
            _ = try await host.execute(.init(kind: .startTask, storageID: initial.storageID, serviceEpoch: host.serviceEpoch,
                workspaceID: initial.workspaceID, expectedRevision: initial.revision, startTask: .init(goal: "fixture")))
            let ready = try await wait(host) { $0.runs.first?.terminalClientRequired == true }
            let run = try #require(ready.runs.first)
            #expect(run.providerSessionID == session)
            #expect(ready.approvals?.isEmpty == true)
            let lease = try await host.attachTerminal(runID: run.id)
            await #expect(throws: RuntimeFailure.workspaceBusy) { try await host.attachTerminal(runID: run.id) }
            try await waitForOutput(host, containing: "한")
            let input = try await inputCommand(host, run.id, lease.leaseID, 1, Data("PRIVATE-KEYS".utf8))
            let receipt = try await host.execute(input)
            #expect(receipt.delivery == .written)
            #expect(try await host.execute(input).commandID == receipt.commandID)
            try await waitForOutput(host, containing: "ECHO:PRIVATE-KEYS")
            try await host.releaseTerminal(leaseID: lease.leaseID)
            #expect(kill(try #require(run.process?.pid), 0) == 0)
            let replacement = try await host.attachTerminal(runID: run.id)
            let stale = try await inputCommand(host, run.id, lease.leaseID, 2, Data("STALE".utf8))
            await #expect(throws: RuntimeFailure.invalidScope) { try await host.execute(stale) }
            var duplicate = try await inputCommand(host, run.id, replacement.leaseID, 1, Data("END".utf8))
            duplicate.terminalInput = .init(leaseID: replacement.leaseID, sequence: 2, bytes: Data("END".utf8))
            await #expect(throws: RuntimeFailure.conflict) { try await host.execute(duplicate) }
            let end = try await inputCommand(host, run.id, replacement.leaseID, 1, Data("END".utf8))
            _ = try await host.execute(end)
            _ = try await wait(host) { $0.runs.first?.state == .exited }
            let effect = try Data(contentsOf: f.root.appendingPathComponent("input-effect"))
            #expect(String(decoding: effect, as: UTF8.self) == "PRIVATE-KEYSEND")
            let page = try await host.events(after: 0)
            let raw = page.events.compactMap(\.bytes).reduce(Data(), +)
            #expect(String(decoding: raw, as: UTF8.self).contains("READY"))
            #expect(String(decoding: raw, as: UTF8.self).contains("한"))
            #expect(String(decoding: raw, as: UTF8.self).contains("FINAL"))
            let args = try String(contentsOf: f.root.appendingPathComponent("launch-args"), encoding: .utf8)
            #expect(args.contains("--session-id")); #expect(args.contains("manual")); #expect(!args.contains("--resume"))
            await host.shutdown()
            #expect(kill(try #require(run.process?.pid), 0) == -1)
        }
    }

    @Test func resizeIsJournalledAndInterruptReapsIgnoringCLI() async throws {
        let f = try RuntimeFixture(); defer { f.remove() }
        let cli = try script(f)
        try await f.grant([cli]) {
            let host = try InProcessRuntimeHost(syntheticDirectory: f.root, execution: ClaudeRuntimeExecution(
                launcher: f.launcher, executable: cli, directory: f.root, sessionID: UUID().uuidString, resuming: true))
            let start = try await host.snapshot()
            _ = try await host.execute(.init(kind: .startTask, storageID: start.storageID, serviceEpoch: host.serviceEpoch,
                workspaceID: start.workspaceID, expectedRevision: start.revision, startTask: .init(goal: "resume")))
            let ready = try await wait(host) { $0.runs.first?.terminalClientRequired == true }
            let run = try #require(ready.runs.first)
            let lease = try await host.attachTerminal(runID: run.id)
            try await waitForOutput(host, containing: "한")
            let snap = try await host.snapshot()
            let size = RuntimeTerminalSize(columns: 111, rows: 37)
            _ = try await host.execute(.init(kind: .terminalResize, storageID: snap.storageID, serviceEpoch: host.serviceEpoch,
                workspaceID: snap.workspaceID, expectedRevision: snap.revision, runID: run.id,
                terminalInput: .init(leaseID: lease.leaseID, sequence: 1, size: size)))
            #expect(try await host.events(after: 0).events.contains { $0.terminalSize == size })
            let current = try await host.snapshot()
            _ = try await host.execute(.init(kind: .interruptRun, storageID: current.storageID, serviceEpoch: host.serviceEpoch,
                workspaceID: current.workspaceID, expectedRevision: current.revision, runID: run.id))
            _ = try await wait(host) { $0.runs.first?.state == .interrupted }
            #expect(kill(try #require(run.process?.pid), 0) == -1)
            #expect(!FileManager.default.fileExists(atPath: f.root.appendingPathComponent("input-effect").path))
            let args = try String(contentsOf: f.root.appendingPathComponent("launch-args"), encoding: .utf8)
            #expect(args.contains("--resume")); #expect(!args.contains("--last"))
            await host.shutdown()
        }
    }

    @Test func wireDisconnectRevokesOnlyItsLeaseAndNeverStopsTheRun() async throws {
        let f = try RuntimeFixture(); defer { f.remove() }
        let cli = try script(f)
        try await f.grant([cli]) {
            let host = try await started(f, cli)
            let s = try await wait(host) { $0.runs.first?.terminalClientRequired == true }
            let run = try #require(s.runs.first)
            let a = RuntimeWireSession(host: host), b = RuntimeWireSession(host: host)
            _ = try await wire(a, .init(operation: .handshake)); _ = try await wire(b, .init(operation: .handshake))
            let lease = try #require(try await wire(a, .init(operation: .attachTerminal, identifier: run.id)).terminal)
            let command = try await inputCommand(host, run.id, lease.leaseID, 1, Data("FORBIDDEN".utf8))
            #expect(try await wire(b, .init(operation: .execute, command: command)).failure == .invalidScope)
            await a.disconnect()
            #expect(kill(try #require(run.process?.pid), 0) == 0)
            let replacement = try #require(try await wire(b, .init(operation: .attachTerminal, identifier: run.id)).terminal)
            #expect(replacement.leaseID != lease.leaseID)
            _ = try await wire(b, .init(operation: .handshake)) // new connection incarnation revokes old keys
            let another = try await host.attachTerminal(runID: run.id)
            try await host.releaseTerminal(leaseID: another.leaseID)
            #expect(!FileManager.default.fileExists(atPath: f.root.appendingPathComponent("input-effect").path))
            await host.shutdown()
            #expect(kill(try #require(run.process?.pid), 0) == -1)
        }
    }

    @Test func partialInputIsUnknownAndNeverReplayedAfterRestart() async throws {
        let f = try RuntimeFixture(); defer { f.remove() }
        // This test needs an idle output boundary before taking expectedRevision.
        // Split UTF-8 replay is covered separately; its delayed tail can invalidate this command before any write.
        let body = claudePTYFixture
            .replacingOccurrences(of: "os.write(1,'한'.encode()[:1]);time.sleep(.01);os.write(1,'한'.encode()[1:])", with: "")
            .replacingOccurrences(of: "while True:\n b=os.read(0,65536)", with: "time.sleep(30)\nwhile True:\n b=os.read(0,65536)")
        let cli = try script(f, body)
        try await f.grant([cli]) {
            let host = try await started(f, cli)
            let s = try await wait(host) { $0.runs.first?.terminalClientRequired == true }
            let run = try #require(s.runs.first)
            let lease = try await host.attachTerminal(runID: run.id)
            let command = try await inputCommand(host, run.id, lease.leaseID, 1, Data(repeating: 88, count: 65_536))
            let receipt = try await host.execute(command)
            #expect(receipt.delivery == .unknown)
            _ = try await wait(host) { $0.runs.first?.state == .unknown }
            #expect(try await host.execute(command).delivery == .unknown)
            #expect(try await host.events(after: 0).events.allSatisfy { ($0.bytes?.count ?? 0) < 65_536 })
            await host.shutdown()
            let reopened = try InProcessRuntimeHost(syntheticDirectory: f.root, execution: ClaudeRuntimeExecution(
                launcher: f.launcher, executable: cli, directory: f.root, sessionID: UUID().uuidString))
            #expect(try await reopened.queryReceipt(command.commandID).delivery == .unknown)
            await #expect(throws: RuntimeFailure.staleEpoch) { try await reopened.execute(command) }
            #expect(!FileManager.default.fileExists(atPath: f.root.appendingPathComponent("input-effect").path))
            await reopened.shutdown()
        }
    }

    @Test(arguments: ["api", "uuid", "storage"])
    func invalidPreparationNeverLaunchesPrompt(_ mode: String) async throws {
        let f = try RuntimeFixture(); defer { f.remove() }
        let body = mode == "api" ? claudePTYFixture.replacingOccurrences(of: "'authMethod':'claude.ai'", with: "'authMethod':'apiKey'") : claudePTYFixture
        let cli = try script(f, body)
        try await f.grant([cli]) {
            let host = try InProcessRuntimeHost(syntheticDirectory: f.root, execution: ClaudeRuntimeExecution(
                launcher: f.launcher, executable: cli, directory: f.root, sessionID: mode == "uuid" ? "--last" : UUID().uuidString))
            if mode == "storage" {
                try sqlite(f, "CREATE TRIGGER fail_dispatch BEFORE UPDATE ON runs BEGIN SELECT RAISE(ABORT, 'synthetic'); END")
            }
            let s = try await host.snapshot()
            let command = RuntimeCommand(kind: .startTask, storageID: s.storageID, serviceEpoch: host.serviceEpoch,
                workspaceID: s.workspaceID, expectedRevision: s.revision, startTask: .init(goal: "synthetic"))
            _ = try await host.execute(command)
            if mode == "storage" {
                for _ in 0..<300 {
                    if await host.health().state == .storageBlocked { break }
                    try await Task.sleep(for: .milliseconds(10))
                }
                #expect(await host.health().state == .storageBlocked)
            } else {
                let finished = try await wait(host) { $0.runs.first?.state == .failed }
                #expect(finished.runs.first?.process == nil)
            }
            #expect(!FileManager.default.fileExists(atPath: f.root.appendingPathComponent("launch-args").path))
            #expect(try await host.queryReceipt(command.commandID).delivery == .notDispatched)
            await host.shutdown()
        }
    }

    @Test func outputAfterInputSnapshotRejectsKeysWithoutConsumingSequence() async throws {
        let f = try RuntimeFixture(); defer { f.remove() }
        let body = claudePTYFixture.replacingOccurrences(
            of: "os.write(1,'한'.encode()[:1]);time.sleep(.01);os.write(1,'한'.encode()[1:])",
            with: """
            os.write(1,'한'.encode()[:1])
            while not pathlib.Path('release-tail').exists():time.sleep(.001)
            os.write(1,'한'.encode()[1:])
            """)
        let cli = try script(f, body)
        try await f.grant([cli]) {
            let host = try await started(f, cli)
            let ready = try await wait(host) { $0.runs.first?.terminalClientRequired == true }
            let run = try #require(ready.runs.first), lease = try await host.attachTerminal(runID: run.id)
            let stale = try await inputCommand(host, run.id, lease.leaseID, 1, Data("MUST_NOT_WRITE".utf8))
            try Data().write(to: f.root.appendingPathComponent("release-tail"))
            try await waitForOutput(host, containing: "한")
            #expect(try #require(try await host.snapshot().revision) > #require(stale.expectedRevision))
            await #expect(throws: RuntimeFailure.staleRevision) { try await host.execute(stale) }
            await #expect(throws: RuntimeFailure.notFound) { try await host.queryReceipt(stale.commandID) }
            #expect(!FileManager.default.fileExists(atPath: f.root.appendingPathComponent("input-effect").path))
            let end = try await inputCommand(host, run.id, lease.leaseID, 1, Data("END".utf8))
            let receipt = try await host.execute(end)
            #expect(receipt.delivery == .written)
            #expect(try await host.execute(end).commandID == receipt.commandID)
            _ = try await wait(host) { $0.runs.first?.state == .exited }
            #expect(try String(contentsOf: f.root.appendingPathComponent("input-effect"), encoding: .utf8) == "END")
            await host.shutdown()
        }
    }

    @Test(arguments: [false, true]) func exactResponseCursorExcludesOldAndSidechainMessages(_ large: Bool) async throws {
        let f = try RuntimeFixture(); defer { f.remove() }
        let session = UUID().uuidString.lowercased()
        let responseFile = f.root.appendingPathComponent("response.jsonl")
        try Data(("{\"type\":\"assistant\",\"sessionId\":\"" + session + "\",\"message\":{\"role\":\"assistant\",\"content\":\"OLD\"}}\n").utf8).write(to: responseFile)
        let originalOffset = UInt64(try Data(contentsOf: responseFile).count)
        let newContent = large ? "'N'*100000" : "'NEW'"
        let extra = """
        with open('response.jsonl','a') as f:
         f.write(json.dumps({'type':'assistant','sessionId':'\(session)','message':{'role':'assistant','content':\(newContent)}})+'\\n')
         f.write(json.dumps({'type':'assistant','sessionId':'wrong','isSidechain':True,'message':{'role':'assistant','content':'IGNORE'}})+'\\n')
        """
        let body = claudePTYFixture.replacingOccurrences(of: "pathlib.Path('launch-args')", with: extra + "\npathlib.Path('launch-args')")
        let cli = try script(f, body)
        try await f.grant([cli]) {
            let host = try InProcessRuntimeHost(syntheticDirectory: f.root, execution: ClaudeRuntimeExecution(
                launcher: f.launcher, executable: cli, directory: f.root, sessionID: session, responseFile: responseFile))
            var task = AgentTask(workspace: f.root.path, goal: "fixture", provider: .claude)
            task.runs[0].sessionID = session
            _ = try await host.beginWorkspaceRun(task: task, runID: task.runs[0].id, prompt: "fixture", execution: ClaudeRuntimeExecution(
                launcher: f.launcher, executable: cli, directory: f.root, sessionID: session, responseFile: responseFile))
            let ready = try await wait(host) { $0.runs.first?.terminalClientRequired == true }
            let run = try #require(ready.runs.first), lease = try await host.attachTerminal(runID: run.id)
            // READY precedes a split UTF-8 tail; observe it before capturing the input revision.
            try await waitForOutput(host, containing: "한")
            _ = try await host.execute(inputCommand(host, run.id, lease.leaseID, 1, Data("END".utf8)))
            let final = try await wait(host) { $0.runs.first?.state == .exited }
            #expect(final.runs.first?.claudeResponseCursor?.offset == originalOffset)
            #expect(final.runs.first?.assistantResponse?.utf8.count == (large ? 4096 : 3))
            #expect(final.runs.first?.assistantResponseTruncated == large)
            #expect((final.runs.first?.responseNotice != nil) == large)
            let stored = try #require(try await host.workspaceTasks().first?.runs.first)
            #expect(stored.assistantResponse == (large ? String(repeating: "N", count: 100_000) : "NEW"))
            #expect(stored.claudeResponseCursor?.offset == originalOffset)
            await host.shutdown()
        }
    }

    @Test func readOnlyReviewKeepsSandboxAndManualPolicy() async throws {
        let f = try RuntimeFixture(); defer { f.remove() }
        let body = #"""
        #!/usr/bin/python3
        import sys,json
        if 'auth' in sys.argv:
         print(json.dumps({'loggedIn':True,'authMethod':'claude.ai'}));sys.exit(0)
        print(json.dumps(sys.argv[1:]),flush=True)
        try:
         open('forbidden-review-write','w').write('WRONG')
         print('WRITE_ALLOWED',flush=True)
        except PermissionError: print('WRITE_BLOCKED',flush=True)
        """#
        let cli = try script(f, body)
        try await f.grant([cli]) {
            let initResult = try await BoundedCommand.run(executable: URL(fileURLWithPath: "/usr/bin/git"),
                arguments: ["init", "-q"], directory: f.root)
            #expect(initResult.exitCode == 0)
            let host = try InProcessRuntimeHost(syntheticDirectory: f.root, execution: ClaudeRuntimeExecution(
                launcher: f.launcher, executable: cli, directory: f.root, sessionID: UUID().uuidString, reviewing: true))
            let s = try await host.snapshot()
            _ = try await host.execute(.init(kind: .startTask, storageID: s.storageID, serviceEpoch: host.serviceEpoch,
                workspaceID: s.workspaceID, expectedRevision: s.revision, startTask: .init(goal: "review")))
            let final = try await wait(host) { $0.runs.first?.state == .exited }
            #expect(final.runs.first?.state == .exited)
            let output = String(decoding: try await host.events(after: 0).events.compactMap(\.bytes).reduce(Data(), +), as: UTF8.self)
            #expect(output.contains("WRITE_BLOCKED")); #expect(!output.contains("WRITE_ALLOWED"))
            #expect(output.contains("plan")); #expect(output.contains("--strict-mcp-config"))
            #expect(output.contains("Read,Glob,Grep"))
            #expect(!FileManager.default.fileExists(atPath: f.root.appendingPathComponent("forbidden-review-write").path))
            await host.shutdown()
        }
    }

    @Test func inputJournalFailureStopsRunWithoutDeliveringKeys() async throws {
        let f = try RuntimeFixture(); defer { f.remove() }
        let cli = try script(f)
        try await f.grant([cli]) {
            let host = try await started(f, cli)
            let ready = try await wait(host) { $0.runs.first?.terminalClientRequired == true }
            let run = try #require(ready.runs.first), lease = try await host.attachTerminal(runID: run.id)
            try await waitForOutput(host, containing: "한")
            try sqlite(f, "CREATE TRIGGER fail_input BEFORE INSERT ON receipts BEGIN SELECT RAISE(ABORT, 'synthetic'); END")
            let command = try await inputCommand(host, run.id, lease.leaseID, 1, Data("MUST_NOT_WRITE".utf8))
            await #expect(throws: RuntimeFailure.storageBlocked) { try await host.execute(command) }
            for _ in 0..<200 {
                if kill(try #require(run.process?.pid), 0) == -1 { break }
                try await Task.sleep(for: .milliseconds(10))
            }
            #expect(kill(try #require(run.process?.pid), 0) == -1)
            #expect(!FileManager.default.fileExists(atPath: f.root.appendingPathComponent("input-effect").path))
            await #expect(throws: RuntimeFailure.notFound) { try await host.queryReceipt(command.commandID) }
            await host.shutdown()
        }
    }

    @Test func reapedLeaderWithSurvivingChildStaysUnknown() async throws {
        let f = try RuntimeFixture(); defer { f.remove() }
        let body = #"""
        #!/usr/bin/python3
        import sys,json,signal,subprocess,pathlib,time
        if 'auth' in sys.argv:
         print(json.dumps({'loggedIn':True,'authMethod':'claude.ai'}));sys.exit(0)
        signal.signal(signal.SIGHUP,signal.SIG_IGN)
        child=subprocess.Popen(['/bin/sleep','30'])
        pathlib.Path('descendant-pid').write_text(str(child.pid))
        print('CHILD_STARTED',flush=True);time.sleep(.15)
        """#
        let cli = try script(f, body)
        try await f.grant([cli]) {
            let host = try await started(f, cli)
            let final = try await wait(host) { $0.runs.first?.state == .unknown }
            let run = try #require(final.runs.first)
            let pid = try #require(Int32(String(contentsOf: f.root.appendingPathComponent("descendant-pid"), encoding: .utf8)))
            let identity = try #require(ProcessIdentity.capture(pid))
            defer { if ProcessIdentity.capture(pid) == identity, getpgid(pid) == run.process?.pgid { kill(pid, SIGKILL) } }
            #expect(getpgid(pid) == run.process?.pgid)
            #expect(run.process?.pgid != getpgrp())
            #expect(try await host.queryReceipt(run.commandID).delivery == .unknown)
            if ProcessIdentity.capture(pid) == identity, getpgid(pid) == run.process?.pgid { kill(pid, SIGKILL) }
            for _ in 0..<200 {
                if kill(pid, 0) == -1 { break }
                try await Task.sleep(for: .milliseconds(10))
            }
            #expect(kill(pid, 0) == -1)
            await host.shutdown()
        }
    }

    @Test func terminalKeysAreNotJournalledAndDuplicateSequencesNeverWrite() async throws {
        let f = try RuntimeFixture(); defer { f.remove() }
        let cli = try script(f, claudePTYFixture.replacingOccurrences(of: "os.write(1,b'ECHO:'+b)", with: "os.write(1,b'ACK')"))
        try await f.grant([cli]) {
            let host = try await started(f, cli)
            let ready = try await wait(host) { $0.runs.first?.terminalClientRequired == true }
            let run = try #require(ready.runs.first), lease = try await host.attachTerminal(runID: run.id)
            try await waitForOutput(host, containing: "한") // The fixture writes this UTF-8 tail after READY.
            let first = try await inputCommand(host, run.id, lease.leaseID, 1, Data("PRIVATE_KEYS".utf8))
            _ = try await host.execute(first)
            try await waitForOutput(host, containing: "ACK") // ACK changes revision; observe it before taking another input snapshot.
            let duplicate = try await inputCommand(host, run.id, lease.leaseID, 1, Data("DUPLICATE".utf8))
            await #expect(throws: RuntimeFailure.conflict) { try await host.execute(duplicate) }
            _ = try await host.execute(inputCommand(host, run.id, lease.leaseID, 2, Data("END".utf8)))
            _ = try await wait(host) { $0.runs.first?.state == .exited }
            #expect(try await host.queryReceipt(first.commandID).delivery == .written) // exit does not prove raw key semantics
            await host.shutdown()
            #expect(!String(decoding: try Data(contentsOf: f.root.appendingPathComponent("runtime.sqlite")), as: UTF8.self).contains("PRIVATE_KEYS"))
            #expect(try String(contentsOf: f.root.appendingPathComponent("input-effect"), encoding: .utf8) == "PRIVATE_KEYSEND")
        }
    }

    private func started(_ f: RuntimeFixture, _ cli: URL) async throws -> InProcessRuntimeHost {
        let host = try InProcessRuntimeHost(syntheticDirectory: f.root, execution: ClaudeRuntimeExecution(
            launcher: f.launcher, executable: cli, directory: f.root, sessionID: UUID().uuidString))
        let s = try await host.snapshot()
        _ = try await host.execute(.init(kind: .startTask, storageID: s.storageID, serviceEpoch: host.serviceEpoch,
            workspaceID: s.workspaceID, expectedRevision: s.revision, startTask: .init(goal: "fixture")))
        return host
    }
    private func wire(_ session: RuntimeWireSession, _ request: RuntimeRequest) async throws -> RuntimeReply {
        try JSONDecoder().decode(RuntimeReply.self, from: await session.respond(JSONEncoder().encode(request)))
    }
    private func sqlite(_ f: RuntimeFixture, _ sql: String) throws {
        var database: OpaquePointer?
        guard sqlite3_open(f.root.appendingPathComponent("runtime.sqlite").path, &database) == SQLITE_OK else { throw RuntimeFailure.storageBlocked }
        defer { sqlite3_close(database) }
        guard sqlite3_exec(database, sql, nil, nil, nil) == SQLITE_OK else { throw RuntimeFailure.storageBlocked }
    }

    private func script(_ f: RuntimeFixture, _ body: String = claudePTYFixture) throws -> URL {
        let path = f.root.appendingPathComponent("claude-fixture")
        try Data(body.utf8).write(to: path)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: path.path)
        return path
    }
    private func inputCommand(_ host: InProcessRuntimeHost, _ run: UUID, _ lease: UUID, _ sequence: UInt64, _ bytes: Data) async throws -> RuntimeCommand {
        let s = try await host.snapshot()
        return .init(kind: .terminalInput, storageID: s.storageID, serviceEpoch: host.serviceEpoch,
            workspaceID: s.workspaceID, expectedRevision: s.revision, runID: run,
            terminalInput: .init(leaseID: lease, sequence: sequence, bytes: bytes))
    }
    private func waitForOutput(_ host: InProcessRuntimeHost, containing text: String) async throws {
        for _ in 0..<300 {
            let page = try await host.events(after: 0)
            let bytes = page.events.compactMap(\.bytes).reduce(into: Data()) { $0.append($1) }
            if String(decoding: bytes, as: UTF8.self).contains(text) { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        throw AgentRuntimeError.message("PTY fixture output checkpoint timeout")
    }
    private func wait(_ host: InProcessRuntimeHost, _ predicate: (RuntimeSnapshot) -> Bool) async throws -> RuntimeSnapshot {
        for _ in 0..<500 {
            let s = try await host.snapshot()
            if predicate(s) { return s }
            if s.runs.first?.state.isActive == false { throw RuntimeFailure.notReady }
            try await Task.sleep(for: .milliseconds(10))
        }
        throw RuntimeFailure.notReady
    }
}
