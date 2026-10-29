import CSQLite
import Foundation
import PlocCore
import PlocRuntimeProtocol
import Testing
@testable import PlocRuntime

// No provider binary or user configuration: every request is recorded by this allowlisted child.
private let codexAdapterFixture = #"""
#!/usr/bin/python3
import json,sys,pathlib
def send(x): print(json.dumps(x),flush=True)
for line in sys.stdin:
 m=json.loads(line); method=m.get('method'); ident=m.get('id'); p=m.get('params',{})
 with open('rpc-manifest','a') as f: f.write(json.dumps(m)+'\n')
 if method=='initialize': send({'id':ident,'result':{}})
 elif method=='account/read': send({'id':ident,'result':{'account':{'type':'chatgpt'}}})
 elif method=='config/read': send({'id':ident,'result':{'config':{'features':{'apps':False,'hooks':False,'plugins':False,'enable_mcp_apps':False},'mcp_servers':{'fixture':{}}}}})
 elif method=='mcpServerStatus/list': send({'id':ident,'result':{'data':[]}})
 elif method in ('thread/start','thread/resume'): send({'id':ident,'result':{'thread':{'id':'owned-thread','turns':[]},'sandbox':{'type':'readOnly' if p.get('sandbox')=='read-only' else 'workspaceWrite'},'approvalPolicy':p.get('approvalPolicy')}})
 elif method=='turn/start':
  pathlib.Path('prompt-seen').write_text('seen')
  send({'method':'turn/started','params':{'threadId':'owned-thread','turn':{'id':'turn-1'}}})
  send({'id':ident,'result':{'turn':{'id':'turn-1'}}})
  send({'id':0,'method':'item/commandExecution/requestApproval','params':{'threadId':'owned-thread','turnId':'turn-1','itemId':'tool-1','command':'printf SAFE'}})
 elif method=='turn/interrupt':
  send({'id':ident,'result':{}})
  send({'method':'turn/completed','params':{'threadId':'owned-thread','turn':{'id':p['turnId'],'status':'interrupted'}}})
 elif method is None and ident==0:
  pathlib.Path('approval-effect').write_text(json.dumps(m))
  send({'method':'item/started','params':{'threadId':'owned-thread','turnId':'turn-1','item':{'id':'tool-1','type':'commandExecution'}}})
  send({'method':'item/agentMessage/delta','params':{'threadId':'foreign','turnId':'turn-1','delta':'WRONG'}})
  send({'method':'item/agentMessage/delta','params':{'threadId':'owned-thread','turnId':'turn-1','delta':'SAFE'}})
  send({'method':'turn/completed','params':{'threadId':'owned-thread','turn':{'id':'turn-1','status':'completed'}}})
"""#

@Suite(.serialized) struct CodexAdapterTests {
    @Test func headlessHostPersistsSessionAndRoutesApprovalOnce() async throws {
        let fixture = try RuntimeFixture(); defer { fixture.remove() }
        let executable = try codexScript(fixture)
        try await fixture.grant([executable]) {
            let host = try InProcessRuntimeHost(syntheticDirectory: fixture.root,
                execution: CodexRuntimeExecution(launcher: fixture.launcher, executable: executable, directory: fixture.root))
            try await startCodex(host)
            let waiting = try await waitCodex(host) { !($0.approvals ?? []).isEmpty }
            let run = try #require(waiting.runs.first)
            #expect(run.providerSessionID == "owned-thread")
            let approval = try #require(waiting.approvals?.first)
            #expect(approval.scope.wireID == .integer(0))
            let command = RuntimeCommand(kind: .answerApproval, storageID: waiting.storageID, serviceEpoch: host.serviceEpoch,
                workspaceID: waiting.workspaceID, expectedRevision: waiting.revision, runID: run.id,
                approvalAnswer: .init(approvalID: approval.id, scope: approval.scope, allow: true))
            let receipt = try await host.execute(command)
            #expect(receipt.delivery == .written || receipt.delivery == .observed)
            _ = try await waitCodex(host) { $0.runs.first?.state == .exited }
            #expect(try await host.execute(command).commandID == receipt.commandID)
            let observed = try await host.queryReceipt(command.commandID)
            #expect(observed.delivery == .observed)
            let manifest = try String(contentsOf: fixture.root.appendingPathComponent("rpc-manifest"), encoding: .utf8)
            #expect(manifest.components(separatedBy: "\"decision\": \"accept\"").count - 1 == 1)
            let page = try await host.events(after: 0)
            let output = page.events.compactMap(\.bytes).reduce(Data(), +)
            #expect(String(decoding: output, as: UTF8.self).contains("SAFE"))
            #expect(!String(decoding: output, as: UTF8.self).contains("WRONG"))
            let group = try #require(run.process?.pgid)
            await host.shutdown()
            #expect(kill(-group, 0) == -1)
        }
    }

    @Test func assistantProjectionResetsAndKeepsToolMetadataOutOfFinalResponse() async throws {
        let fixture = try RuntimeFixture(); defer { fixture.remove() }
        let script = codexAdapterFixture.replacingOccurrences(of: "  send({'id':0,'method':'item/commandExecution/requestApproval','params':{'threadId':'owned-thread','turnId':'turn-1','itemId':'tool-1','command':'printf SAFE'}})", with: """
  send({'method':'item/started','params':{'threadId':'owned-thread','turnId':'turn-1','item':{'id':'old','type':'agentMessage'}}})
  send({'method':'item/agentMessage/delta','params':{'threadId':'owned-thread','turnId':'turn-1','itemId':'old','delta':'DRAFT'}})
  send({'method':'item/started','params':{'threadId':'owned-thread','turnId':'turn-1','item':{'id':'final','type':'agentMessage'}}})
  send({'method':'item/commandExecution/outputDelta','params':{'threadId':'owned-thread','turnId':'turn-1','delta':'TOOL'}})
  send({'method':'item/agentMessage/delta','params':{'threadId':'owned-thread','turnId':'turn-1','itemId':'final','delta':'최종 응답'}})
  send({'method':'item/completed','params':{'threadId':'owned-thread','turnId':'turn-1','item':{'id':'tool','type':'commandExecution','exitCode':0}}})
  send({'method':'turn/completed','params':{'threadId':'owned-thread','turn':{'id':'turn-1','status':'completed'}}})
""")
        let executable = try codexScript(fixture, script)
        try await fixture.grant([executable]) {
            let host = try InProcessRuntimeHost(syntheticDirectory: fixture.root,
                execution: CodexRuntimeExecution(launcher: fixture.launcher, executable: executable, directory: fixture.root))
            let task = AgentTask(workspace: fixture.root.path, goal: "synthetic", provider: .codex)
            _ = try await host.beginWorkspaceRun(task: task, runID: task.runs[0].id, prompt: "synthetic",
                execution: CodexRuntimeExecution(launcher: fixture.launcher, executable: executable, directory: fixture.root))
            let final = try await waitCodex(host) { $0.runs.first?.state == .exited }
            #expect(final.runs.first?.assistantResponse == "최종 응답")
            #expect(try await host.workspaceTasks().first?.runs.first?.assistantResponse == "최종 응답")
            let page = try await host.events(after: 0)
            let output = String(decoding: page.events.compactMap(\.bytes).reduce(Data(), +), as: UTF8.self)
            #expect(output.contains("commandExecution"))
            #expect(output.contains("TOOL"))
            await host.shutdown()
        }
    }

    @Test(arguments: ["api", "wrong-thread", "running", "policy", "mcp"])
    func rejectsUnsafeHandshakeBeforePrompt(_ mode: String) async throws {
        let fixture = try RuntimeFixture(); defer { fixture.remove() }
        var script = codexAdapterFixture
        switch mode {
        case "api": script = script.replacingOccurrences(of: "'type':'chatgpt'", with: "'type':'apiKey'")
        case "wrong-thread": script = script.replacingOccurrences(of: "'id':'owned-thread','turns':[]", with: "'id':'foreign','turns':[]")
        case "running": script = script.replacingOccurrences(of: "'turns':[]", with: "'turns':[{'status':'inProgress'}]")
        case "policy": script = script.replacingOccurrences(of: "'readOnly' if p.get('sandbox')=='read-only' else 'workspaceWrite'", with: "'workspaceWrite'")
        default: script = script.replacingOccurrences(of: "{'data':[]}", with: "{'data':[{'runtimeStatus':'ready','tools':{'write':{}}}]}")
        }
        let executable = try codexScript(fixture, script)
        try await fixture.grant([executable]) {
            let host = try InProcessRuntimeHost(syntheticDirectory: fixture.root,
                execution: CodexRuntimeExecution(launcher: fixture.launcher, executable: executable, directory: fixture.root,
                    sessionID: "owned-thread", reviewing: true))
            try await startCodex(host)
            _ = try await waitCodex(host) { $0.runs.first?.state.isActive == false }
            #expect(!FileManager.default.fileExists(atPath: fixture.root.appendingPathComponent("prompt-seen").path))
            await host.shutdown()
        }
    }

    @Test func expirationInterruptsExactTurnWithoutSendingApproval() async throws {
        let fixture = try RuntimeFixture(); defer { fixture.remove() }
        let executable = try codexScript(fixture)
        try await fixture.grant([executable]) {
            let host = try InProcessRuntimeHost(syntheticDirectory: fixture.root,
                execution: CodexRuntimeExecution(launcher: fixture.launcher, executable: executable, directory: fixture.root,
                    approvalTimeout: 0.15))
            try await startCodex(host)
            let final = try await waitCodex(host) { $0.runs.first?.state.isActive == false }
            #expect(final.runs.first?.state == .interrupted)
            #expect(final.approvals?.first?.state == .invalidated)
            let manifest = try String(contentsOf: fixture.root.appendingPathComponent("rpc-manifest"), encoding: .utf8)
            #expect(manifest.contains("turn/interrupt"))
            #expect(manifest.contains("\"turnId\": \"turn-1\""))
            #expect(!FileManager.default.fileExists(atPath: fixture.root.appendingPathComponent("approval-effect").path))
            await host.shutdown()
        }
    }

    @Test func stopUsesExactProviderInterruptAndInvalidatesBeforeSending() async throws {
        let fixture = try RuntimeFixture(); defer { fixture.remove() }
        let executable = try codexScript(fixture)
        try await fixture.grant([executable]) {
            let host = try InProcessRuntimeHost(syntheticDirectory: fixture.root,
                execution: CodexRuntimeExecution(launcher: fixture.launcher, executable: executable, directory: fixture.root))
            try await startCodex(host)
            let waiting = try await waitCodex(host) { !($0.approvals ?? []).isEmpty }
            let run = try #require(waiting.runs.first)
            _ = try await host.execute(.init(kind: .interruptRun, storageID: waiting.storageID, serviceEpoch: host.serviceEpoch,
                workspaceID: waiting.workspaceID, expectedRevision: waiting.revision, runID: run.id))
            let final = try await waitCodex(host) { $0.runs.first?.state == .interrupted }
            #expect(final.approvals?.first?.state == .invalidated)
            let manifest = try String(contentsOf: fixture.root.appendingPathComponent("rpc-manifest"), encoding: .utf8)
            #expect(manifest.contains("turn/interrupt"))
            #expect(manifest.contains("\"turnId\": \"turn-1\""))
            await host.shutdown()
        }
    }

    @Test(arguments: ["session", "approval"])
    func storageFailureStopsProviderWithoutUntrackedRequest(_ stage: String) async throws {
        let fixture = try RuntimeFixture(); defer { fixture.remove() }
        let executable = try codexScript(fixture)
        try await fixture.grant([executable]) {
            let host = try InProcessRuntimeHost(syntheticDirectory: fixture.root,
                execution: CodexRuntimeExecution(launcher: fixture.launcher, executable: executable, directory: fixture.root))
            let trigger = stage == "session" ? """
                CREATE TRIGGER reject_session BEFORE UPDATE ON runs
                WHEN CAST(NEW.payload AS TEXT) LIKE '%providerSessionID%'
                BEGIN SELECT RAISE(FAIL, 'synthetic failure'); END;
                """ : "CREATE TRIGGER reject_approval BEFORE INSERT ON approvals BEGIN SELECT RAISE(FAIL, 'synthetic failure'); END;"
            try editCodexJournal(fixture.root, trigger)
            try await startCodex(host)
            let final = try await waitCodex(host) { $0.runs.first?.state.isActive == false }
            #expect(final.runs.first?.state == .unknown)
            let group = try #require(final.runs.first?.process?.pgid)
            #expect(kill(-group, 0) == -1)
            if stage == "session" {
                #expect(!FileManager.default.fileExists(atPath: fixture.root.appendingPathComponent("prompt-seen").path))
            }
            #expect((final.approvals ?? []).isEmpty)
            #expect(!FileManager.default.fileExists(atPath: fixture.root.appendingPathComponent("approval-effect").path))
            await host.shutdown()
        }
    }

    @Test(arguments: ["timeout", "exit", "frame", "burst"])
    func boundsProtocolIOAndRequestWait(_ mode: String) async throws {
        let fixture = try RuntimeFixture(); defer { fixture.remove() }
        var script = codexAdapterFixture
        switch mode {
        case "timeout": script = script.replacingOccurrences(of: "if method=='initialize': send({'id':ident,'result':{}})", with: "if method=='initialize': pass")
        case "exit": script = script.replacingOccurrences(of: "if method=='initialize': send({'id':ident,'result':{}})", with: "if method=='initialize': sys.exit(0)")
        case "frame": script = script.replacingOccurrences(of: "if method=='initialize': send({'id':ident,'result':{}})", with: "if method=='initialize': print('x'*(8*1024*1024+1),flush=True)")
        default: script = script.replacingOccurrences(of: "  pathlib.Path('prompt-seen')", with: "  pathlib.Path('prompt-seen')")
            .replacingOccurrences(of: "  send({'id':0,'method':", with: """
              for n in range(500): send({'method':'item/agentMessage/delta','params':{'threadId':'owned-thread','turnId':'turn-1','delta':'BURST_TOKEN'}})
              send({'id':0,'method':
            """)
        }
        script = script.replacingOccurrences(of: "for line in sys.stdin:",
            with: "pathlib.Path('ready-for-rpc').write_text('ready')\nfor line in sys.stdin:")
        let executable = try codexScript(fixture, script)
        try await fixture.grant([executable]) {
            let host = try InProcessRuntimeHost(syntheticDirectory: fixture.root,
                execution: ReadyCodexFixtureExecution(base: CodexRuntimeExecution(launcher: fixture.launcher, executable: executable,
                    directory: fixture.root, requestTimeout: 0.5), marker: fixture.root.appendingPathComponent("ready-for-rpc")))
            try await startCodex(host)
            if mode == "burst" {
                let waiting = try await waitCodex(host) { !($0.approvals ?? []).isEmpty }
                let a = try #require(waiting.approvals?.first)
                _ = try await host.execute(.init(kind: .answerApproval, storageID: waiting.storageID, serviceEpoch: host.serviceEpoch,
                    workspaceID: waiting.workspaceID, expectedRevision: waiting.revision, runID: a.scope.runID,
                    approvalAnswer: .init(approvalID: a.id, scope: a.scope, allow: false)))
                _ = try await waitCodex(host) { $0.runs.first?.state == .exited }
                let bytes = try await host.events(after: 0).events.compactMap(\.bytes).reduce(Data(), +)
                #expect(String(decoding: bytes, as: UTF8.self).components(separatedBy: "BURST_TOKEN").count - 1 == 500)
            } else {
                _ = try await waitCodex(host) { $0.runs.first?.state.isActive == false }
                let manifest = try String(contentsOf: fixture.root.appendingPathComponent("rpc-manifest"), encoding: .utf8)
                #expect(manifest.components(separatedBy: "initialize").count - 1 == 1)
                #expect(!manifest.contains("turn/start"))
            }
            await host.shutdown()
        }
    }

    @Test func startupInterruptCannotSendAPromptLater() async throws {
        let fixture = try RuntimeFixture(); defer { fixture.remove() }
        let script = codexAdapterFixture.replacingOccurrences(of: "import json,sys,pathlib", with: "import json,sys,pathlib,time")
            .replacingOccurrences(of: "elif method=='account/read': send", with: "elif method=='account/read': time.sleep(0.25); send")
        let executable = try codexScript(fixture, script)
        try await fixture.grant([executable]) {
            let host = try InProcessRuntimeHost(syntheticDirectory: fixture.root,
                execution: CodexRuntimeExecution(launcher: fixture.launcher, executable: executable, directory: fixture.root))
            try await startCodex(host)
            let running = try await waitCodex(host) { $0.runs.first?.state == .running }
            _ = try await host.execute(.init(kind: .interruptRun, storageID: running.storageID, serviceEpoch: host.serviceEpoch,
                workspaceID: running.workspaceID, expectedRevision: running.revision, runID: running.runs.first?.id))
            _ = try await waitCodex(host) { $0.runs.first?.state == .interrupted }
            #expect(!FileManager.default.fileExists(atPath: fixture.root.appendingPathComponent("prompt-seen").path))
            await host.shutdown()
        }
    }

    @Test func approvalWaitsForExactTurnStartResponse() async throws {
        let fixture = try RuntimeFixture(); defer { fixture.remove() }
        let script = codexAdapterFixture.replacingOccurrences(of: "import json,sys,pathlib", with: "import json,sys,pathlib,time")
            .replacingOccurrences(of: "  send({'id':ident,'result':{'turn':{'id':'turn-1'}}})\n", with: "")
            .replacingOccurrences(of: " elif method=='turn/interrupt':", with: "  time.sleep(0.3)\n  send({'id':ident,'result':{'turn':{'id':'turn-1'}}})\n elif method=='turn/interrupt':")
        let executable = try codexScript(fixture, script)
        try await fixture.grant([executable]) {
            let host = try InProcessRuntimeHost(syntheticDirectory: fixture.root,
                execution: CodexRuntimeExecution(launcher: fixture.launcher, executable: executable, directory: fixture.root))
            try await startCodex(host)
            for _ in 0..<500 {
                if FileManager.default.fileExists(atPath: fixture.root.appendingPathComponent("prompt-seen").path) { break }
                try await Task.sleep(for: .milliseconds(10))
            }
            try await Task.sleep(for: .milliseconds(80))
            #expect(try await host.snapshot().approvals?.isEmpty == true)
            _ = try await waitCodex(host) { !($0.approvals ?? []).isEmpty }
            await host.shutdown()
        }
    }

    @Test func actualPartialStdinWriteIsUnknownAndNeverReplayedAfterDrain() async throws {
        let fixture = try RuntimeFixture(); defer { fixture.remove() }
        let script = codexAdapterFixture
            .replacingOccurrences(of: "import json,sys,pathlib", with: "import json,sys,pathlib,time")
            .replacingOccurrences(of: "'item/commandExecution/requestApproval'", with: "'item/tool/requestUserInput'")
            .replacingOccurrences(of: "'command':'printf SAFE'", with: "'questions':[{'id':'q','question':'synthetic secret','isSecret':True}]")
            .replacingOccurrences(of: " elif method=='turn/interrupt':", with: "  pathlib.Path('prefix-seen').write_text(sys.stdin.read(5))\n  time.sleep(30)\n elif method=='turn/interrupt':")
        let executable = try codexScript(fixture, script)
        try await fixture.grant([executable]) {
            let execution = CodexRuntimeExecution(launcher: fixture.launcher, executable: executable, directory: fixture.root)
            let host = try InProcessRuntimeHost(syntheticDirectory: fixture.root, execution: execution)
            try await startCodex(host)
            let waiting = try await waitCodex(host) { !($0.approvals ?? []).isEmpty }
            let a = try #require(waiting.approvals?.first)
            let answer = RuntimeCommand(kind: .answerApproval, storageID: waiting.storageID, serviceEpoch: host.serviceEpoch,
                workspaceID: waiting.workspaceID, expectedRevision: waiting.revision, runID: a.scope.runID,
                approvalAnswer: .init(approvalID: a.id, scope: a.scope, allow: true, answers: ["q": String(repeating: "S", count: 200_000)]))
            let task = Task { try await host.execute(answer) }
            for _ in 0..<500 {
                if FileManager.default.fileExists(atPath: fixture.root.appendingPathComponent("prefix-seen").path) { break }
                try await Task.sleep(for: .milliseconds(10))
            }
            #expect(try String(contentsOf: fixture.root.appendingPathComponent("prefix-seen"), encoding: .utf8).utf8.count == 5)
            await host.shutdown()
            #expect(try await task.value.delivery == .unknown)
            let reopened = try InProcessRuntimeHost(syntheticDirectory: fixture.root, execution: execution)
            #expect(try await reopened.queryReceipt(answer.commandID).delivery == .unknown)
            await #expect(throws: RuntimeFailure.staleEpoch) { _ = try await reopened.execute(answer) }
            #expect(!FileManager.default.fileExists(atPath: fixture.root.appendingPathComponent("approval-effect").path))
            await reopened.shutdown()
        }
    }

    @Test func outputIsDurableWhileWaitingForApprovalAndReviewDeniesEscalation() async throws {
        for reviewing in [false, true] {
            let fixture = try RuntimeFixture(); defer { fixture.remove() }
            let script = codexAdapterFixture.replacingOccurrences(of: "  send({'id':0,'method':", with: """
              send({'method':'item/agentMessage/delta','params':{'threadId':'owned-thread','turnId':'turn-1','delta':'LIVE_BEFORE_APPROVAL'}})
              send({'id':0,'method':
            """)
            let executable = try codexScript(fixture, script)
            try await fixture.grant([executable]) {
                let host = try InProcessRuntimeHost(syntheticDirectory: fixture.root,
                    execution: CodexRuntimeExecution(launcher: fixture.launcher, executable: executable, directory: fixture.root, reviewing: reviewing))
                try await startCodex(host)
                _ = try await waitCodex(host) { reviewing ? $0.runs.first?.state == .exited : !($0.approvals ?? []).isEmpty }
                let bytes = try await host.events(after: 0).events.compactMap(\.bytes).reduce(Data(), +)
                #expect(String(decoding: bytes, as: UTF8.self).contains("LIVE_BEFORE_APPROVAL"))
                if reviewing {
                    #expect(try await host.snapshot().approvals?.isEmpty == true)
                    let effect = try String(contentsOf: fixture.root.appendingPathComponent("approval-effect"), encoding: .utf8)
                    #expect(effect.contains("decline"))
                }
                await host.shutdown()
            }
        }
    }

    @Test func providerReportedFailedTurnRemainsAKnownFailure() async throws {
        let fixture = try RuntimeFixture(); defer { fixture.remove() }
        let executable = try codexScript(fixture, codexAdapterFixture.replacingOccurrences(of: "'status':'completed'", with: "'status':'failed'"))
        try await fixture.grant([executable]) {
            let host = try InProcessRuntimeHost(syntheticDirectory: fixture.root,
                execution: CodexRuntimeExecution(launcher: fixture.launcher, executable: executable, directory: fixture.root))
            try await startCodex(host)
            let waiting = try await waitCodex(host) { !($0.approvals ?? []).isEmpty }
            let a = try #require(waiting.approvals?.first)
            _ = try await host.execute(.init(kind: .answerApproval, storageID: waiting.storageID, serviceEpoch: host.serviceEpoch,
                workspaceID: waiting.workspaceID, expectedRevision: waiting.revision, runID: a.scope.runID,
                approvalAnswer: .init(approvalID: a.id, scope: a.scope, allow: false)))
            let final = try await waitCodex(host) { $0.runs.first?.state.isActive == false }
            #expect(final.runs.first?.state == .failed)
            #expect(final.runs.first?.exitCode == 1)
            await host.shutdown()
        }
    }
}

/// Keep the short RPC timeout independent of cold Python startup. GO/identity/receipt stay
/// engine-owned; only this test adapter waits for its fixture's input-loop checkpoint.
private struct ReadyCodexFixtureExecution: RuntimeExecution {
    let base: CodexRuntimeExecution
    let marker: URL
    func prepare(runID: UUID, generation: UUID) async throws -> any PreparedRuntimeExecution {
        throw RuntimeFailure.invalidScope
    }
    func prepare(context: RuntimeExecutionContext) async throws -> any PreparedRuntimeExecution {
        ReadyCodexFixturePrepared(base: try await base.prepare(context: context), marker: marker)
    }
}
private struct ReadyCodexFixturePrepared: PreparedRuntimeExecution {
    let base: any PreparedRuntimeExecution
    let marker: URL
    var identity: RuntimeProcessRecord { base.identity }
    func start() throws { try base.start() }
    func collect() async throws -> RuntimeExecutionResult {
        for _ in 0..<500 {
            try Task.checkCancellation()
            if FileManager.default.fileExists(atPath: marker.path) { return try await base.collect() }
            try await Task.sleep(for: .milliseconds(10))
        }
        throw AgentRuntimeError.message("Codex fixture startup checkpoint timeout")
    }
    func interrupt() async { await base.interrupt() }
    func stop() -> Bool { base.stop() }
}

private func codexScript(_ fixture: RuntimeFixture, _ text: String = codexAdapterFixture) throws -> URL {
    let url = fixture.root.appendingPathComponent("codex-fixture")
    try Data(text.utf8).write(to: url)
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.path)
    return url
}
private func startCodex(_ host: InProcessRuntimeHost) async throws {
    let snapshot = try await host.snapshot()
    _ = try await host.execute(.init(kind: .startTask, storageID: snapshot.storageID, serviceEpoch: host.serviceEpoch,
        workspaceID: snapshot.workspaceID, expectedRevision: snapshot.revision, startTask: .init(goal: "synthetic")))
}
private func waitCodex(_ host: InProcessRuntimeHost, _ predicate: (RuntimeSnapshot) -> Bool) async throws -> RuntimeSnapshot {
    for _ in 0..<700 {
        let snapshot = try await host.snapshot()
        if predicate(snapshot) { return snapshot }
        try await Task.sleep(for: .milliseconds(10))
    }
    let snapshot = try await host.snapshot()
    throw AgentRuntimeError.message("Codex fixture timeout · state=\(snapshot.runs.first?.state.rawValue ?? "none") · approvals=\(snapshot.approvals?.count ?? 0) · \(snapshot.runs.first?.responseNotice ?? "no notice")")
}

private func editCodexJournal(_ root: URL, _ sql: String) throws {
    var db: OpaquePointer?
    #expect(sqlite3_open(root.appendingPathComponent("runtime.sqlite").path, &db) == SQLITE_OK)
    defer { sqlite3_close(db) }
    #expect(sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK)
}
