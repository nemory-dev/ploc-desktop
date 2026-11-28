import Foundation
import PlocCore
import Testing
@testable import PlocDesktop

let fakeCodex = #"""
#!/usr/bin/python3
import json,sys
def send(x): print(json.dumps(x),flush=True)
for line in sys.stdin:
 m=json.loads(line); method=m.get('method'); ident=m.get('id')
 if method=='initialize': send({'id':ident,'result':{}})
 elif method=='account/read': send({'id':ident,'result':{'account':{'type':'chatgpt'}}})
 elif method in ('thread/start','thread/resume'): send({'id':ident,'result':{'thread':{'id':'owned-thread'},'sandbox':{'type':'readOnly' if m.get('params',{}).get('sandbox')=='read-only' else 'workspaceWrite'},'approvalPolicy':m.get('params',{}).get('approvalPolicy')}})
 elif method=='turn/start':
  send({'method':'turn/started','params':{'threadId':'owned-thread','turn':{'id':'turn-1'}}})
  send({'id':ident,'result':{'turn':{'id':'turn-1'}}})
  send({'id':77,'method':'item/commandExecution/requestApproval','params':{'threadId':'owned-thread','turnId':'turn-1','itemId':'i','command':'printf SAFE','cwd':'/synthetic','reason':'test'}})
 elif method=='turn/interrupt':
  send({'id':ident,'result':{}})
  send({'method':'turn/completed','params':{'threadId':'owned-thread','turn':{'id':'turn-1','status':'interrupted'}}})
 elif method is None and ident==77:
  send({'method':'item/agentMessage/delta','params':{'threadId':'other-thread','turnId':'turn-1','delta':'WRONG'}})
  send({'method':'item/agentMessage/delta','params':{'threadId':'owned-thread','turnId':'turn-1','delta':m.get('result',{}).get('decision','NONE')}})
  send({'method':'turn/completed','params':{'threadId':'owned-thread','turn':{'id':'turn-1','status':'completed'}}})
"""#

@Test @MainActor func codexReviewRejectsEscalationWithoutExposingAllowButton() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    _ = try await BoundedCommand.run(executable: URL(fileURLWithPath: "/usr/bin/git"), arguments: ["init", "-q"], directory: root)
    let executable = root.appendingPathComponent("fake-codex")
    let script = fakeCodex.replacingOccurrences(of: "elif method=='account/read':", with: """
    elif method=='config/read': send({'id':ident,'result':{'config':{'features':{'apps':False,'hooks':False,'plugins':False,'enable_mcp_apps':False},'mcp_servers':{}}}})
     elif method=='mcpServerStatus/list': send({'id':ident,'result':{'data':[]}})
     elif method=='account/read':
    """)
    try Data(script.utf8).write(to: executable)
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: executable.path)
    try await withFixtureExecutables([executable]) {
        let session = CodexSession()
        var output = "", finished = false
        session.onOutput = { output += $0 }; session.onFinish = { _ in finished = true }
        try await session.start(executable: executable, directory: root, environment: [:], sessionID: nil, prompt: "review", reviewing: true)
        try await codexWait { finished }
        #expect(session.requests.isEmpty)
        #expect(output.contains("decline"))
        #expect(await session.close())
    }
}

@MainActor private func codexWait(_ condition: () -> Bool) async throws {
    let end = Date().addingTimeInterval(5)
    while !condition() {
        guard Date() < end else { throw AgentRuntimeError.message("test timeout") }
        try await Task.sleep(for: .milliseconds(10))
    }
}

// Backpressure is exercised on the pipe buffer with a suspending consumer. Blocking
// MainActor per token makes unrelated AppKit tests pay this test's synthetic delay.
@Test(arguments: [0, 1, 2]) func codexKeepsBurstOutputWhenConsumerIsSlowerThanPipe(_ consumer: Int) async throws {
    let buffer = RPCOutputBuffer()
    let expected = (0..<500).map { Data("BURST_\(consumer)_TOKEN_\($0)".utf8) }
    // Queue the entire burst before consumption: more than 32 chunks must survive
    // even when readiness notifications have coalesced to a single wakeup.
    for data in expected { #expect(buffer.append(data)) }
    var received: [Data] = []
    for data in buffer.take() {
        received.append(data)
        try await Task.sleep(for: .milliseconds(2))
        buffer.release(data.count)
    }
    #expect(received == expected)
    #expect(buffer.take().isEmpty)
}

@Test func codexOutputBudgetIncludesTakenChunksUntilParsingReleasesThem() {
    let buffer = RPCOutputBuffer()
    let bytes = Data(repeating: 65, count: 12 * 1_024 * 1_024 - 256)
    #expect(buffer.append(bytes))
    let batch = buffer.take()
    #expect(batch == [bytes])
    #expect(!buffer.append(Data([66])))
    for data in batch { buffer.release(data.count) }
    #expect(buffer.append(Data([66])))
    for data in buffer.take() { buffer.release(data.count) }
}

@Test(arguments: [0, 1, 2]) @MainActor func codexDeliversOrderedBurstBeforeApprovalAndCompletion(_ consumer: Int) async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let script = fakeCodex.replacingOccurrences(of: "import json,sys", with: "import json,sys,time")
        .replacingOccurrences(of: "send({'id':77,'method':", with: """
    for n in range(500):
       send({'method':'item/agentMessage/delta','params':{'threadId':'owned-thread','turnId':'turn-1','delta':'BURST_TOKEN_'+str(n)+'\\n'}})
       time.sleep(0.0003)
      send({'id':77,'method':
    """)
        .replacingOccurrences(of: "'status':'completed'}}})", with: "'status':'completed'}}});sys.exit(0)")
    let executable = root.appendingPathComponent("burst-codex-\(consumer)")
    try Data(script.utf8).write(to: executable)
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: executable.path)
    try await withFixtureExecutables([executable]) {
        let session = CodexSession()
        var output = "", assistant = "", failure: String?, outcome: AgentTurnOutcome?
        session.onOutput = { output += $0 }
        session.onAssistantText = { assistant += $0 }
        session.onFailure = { failure = $0 }
        session.onFinish = { outcome = $0 }
        do {
            try await session.start(executable: executable, directory: root, environment: [:], sessionID: nil, prompt: "synthetic")
            try await codexWait { failure != nil || !session.requests.isEmpty }
            #expect(failure == nil)
            let expected = (0..<500).map { "BURST_TOKEN_\($0)\n" }.joined()
            #expect(output == expected)
            #expect(assistant == expected)
            let request = try #require(session.requests.first)
            try session.respond(id: request.id, allow: false)
            try await codexWait { failure != nil || outcome != nil }
            #expect(failure == nil)
            #expect(outcome == .completed)
            #expect(assistant == expected + "decline")
            #expect(output.hasPrefix(expected))
        } catch {
            _ = await session.close()
            throw error
        }
        #expect(await session.close())
    }
}

@Test @MainActor func codexReviewRefusesEffectivePolicyOrExternalToolMismatchBeforePrompt() async throws {
    let scripts = [
        handoffCodex.replacingOccurrences(of: "{'data':[]}", with: "{'data':[{'runtimeStatus':'ready','tools':{'write':{}}}]}"),
        handoffCodex.replacingOccurrences(of: "'readOnly' if p.get('sandbox')=='read-only' else 'workspaceWrite'", with: "'workspaceWrite'")
    ]
    for script in scripts {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let project = root.appendingPathComponent("project")
        try FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        _ = try await BoundedCommand.run(executable: URL(fileURLWithPath: "/usr/bin/git"), arguments: ["init", "-q"], directory: project)
        let executable = root.appendingPathComponent("codex")
        try Data(script.utf8).write(to: executable)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: executable.path)
        try await withFixtureExecutables([executable]) {
            let session = CodexSession()
            var output = ""
            session.onOutput = { output += $0 }
            await #expect(throws: Error.self) {
                try await session.start(executable: executable, directory: project, environment: [:], sessionID: nil, prompt: "must not be sent", reviewing: true)
            }
            #expect(output.isEmpty)
            #expect(await session.close())
        }
    }
}

@Test @MainActor func codexMatchesApprovalToRunRejectsLateResponseAndIgnoresForeignEvents() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let executable = root.appendingPathComponent("fake-codex")
    try Data(fakeCodex.utf8).write(to: executable)
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: executable.path)
    try await withFixtureExecutables([executable]) {
        var output = "", finished = false
        let session = CodexSession()
        session.onOutput = { output += $0 }
        session.onFinish = { _ in finished = true }
        try await session.start(executable: executable, directory: root, environment: [:], sessionID: nil, prompt: "synthetic")
        try await codexWait { !session.requests.isEmpty }
        #expect(getpgid(session.processID) == session.processID)
        let request = try #require(session.requests.first)
        try session.respond(id: request.id, allow: false)
        try await codexWait { finished }
        #expect(output.contains("decline"))
        #expect(!output.contains("WRONG"))
        #expect(session.requests.isEmpty)
        #expect(throws: Error.self) { try session.respond(id: request.id, allow: true) }
        #expect(await session.close())
    }
}

@Test @MainActor func codexCloseMustReapItsToolProcessGroupBeforeReleasingWorkspace() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let script = fakeCodex.replacingOccurrences(of: "import json,sys", with: """
    import json,sys,subprocess,pathlib,time
    child=subprocess.Popen([sys.executable,'-c','import signal,time,pathlib;signal.signal(signal.SIGTERM,signal.SIG_IGN);signal.signal(signal.SIGINT,signal.SIG_IGN);pathlib.Path("child-ready").write_text("ready");time.sleep(30)'])
    while not pathlib.Path('child-ready').exists(): time.sleep(0.01)
    """)
        .replacingOccurrences(of: "elif method=='turn/start':", with: """
    elif method=='turn/start':
      send({'method':'item/agentMessage/delta','params':{'threadId':'owned-thread','turnId':'turn-1','delta':'CHILD='+str(child.pid)}})
    """)
    let executable = root.appendingPathComponent("fake-codex")
    try Data(script.utf8).write(to: executable)
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: executable.path)
    try await withFixtureExecutables([executable]) {
        let session = CodexSession()
        try await session.start(executable: executable, directory: root, environment: [:], sessionID: nil, prompt: "synthetic")
        try await codexWait { !session.requests.isEmpty }
        let group = session.processID
        defer { kill(-group, SIGKILL) }
        #expect(getpgid(group) == group)
        #expect(await session.close())
        #expect(kill(-group, 0) != 0)
    }
}

@Test @MainActor func codexRequestOnClosedConnectionFailsWithoutLeakingContinuation() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let executable = root.appendingPathComponent("fake-codex")
    try Data(fakeCodex.utf8).write(to: executable)
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: executable.path)
    try await withFixtureExecutables([executable]) {
        let rpc = CodexRPCConnection()
        try rpc.launch(executable: executable, arguments: [], directory: root, environment: [:])
        _ = try await rpc.request("initialize", params: [:])
        #expect(await rpc.close())
        var finished = false
        let request = Task {
            do { _ = try await rpc.request("account/read", params: [:], timeout: 0.05) }
            catch { finished = true }
        }
        try await Task.sleep(for: .milliseconds(150))
        #expect(finished)
        // Also drain a broken implementation's continuation so the test does not hang.
        _ = await rpc.close()
        await request.value
    }
}

@Test @MainActor func codexInterruptionClearsApprovalAndPreservesExactSessionForResume() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let executable = root.appendingPathComponent("fake-codex")
    try Data(fakeCodex.utf8).write(to: executable)
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: executable.path)
    try await withFixtureExecutables([executable]) {
        let session = CodexSession()
        var outcome: AgentTurnOutcome?
        session.onFinish = { outcome = $0 }
        try await session.start(executable: executable, directory: root, environment: [:], sessionID: "owned-thread", prompt: "continue")
        try await codexWait { !session.requests.isEmpty }
        try await session.interrupt()
        try await codexWait { outcome != nil }
        #expect(outcome == .interrupted)
        #expect(session.sessionID == "owned-thread")
        #expect(session.requests.isEmpty)
        #expect(await session.close())
    }
}
