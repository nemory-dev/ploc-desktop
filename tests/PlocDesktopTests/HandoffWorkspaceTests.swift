import AppKit
import Foundation
import PlocCore
import Testing
@testable import PlocDesktop

let handoffCodex = #"""
#!/usr/bin/python3
import json,sys,uuid,pathlib
pathlib.Path(__file__).with_suffix('.calls').open('a').write('start\n')
def send(x): print(json.dumps(x),flush=True)
for line in sys.stdin:
 m=json.loads(line); method=m.get('method'); ident=m.get('id'); p=m.get('params',{})
 if method=='initialize': send({'id':ident,'result':{}})
 elif method=='account/read': send({'id':ident,'result':{'account':{'type':'chatgpt'}}})
 elif method=='config/read': send({'id':ident,'result':{'config':{'features':{'apps':False,'hooks':False,'plugins':False,'enable_mcp_apps':False},'mcp_servers':{'write-mcp':{'enabled':True}}}}})
 elif method=='mcpServerStatus/list': send({'id':ident,'result':{'data':[]}})
 elif method in ('thread/start','thread/resume'):
  thread=p.get('threadId','thread-'+str(uuid.uuid4()))
  pathlib.Path(__file__).with_suffix('.trace').open('a').write(json.dumps(p)+'\n')
  if p.get('sandbox')=='read-only' and p.get('config',{}).get('mcp_servers.write-mcp.enabled') is not False: send({'id':ident,'error':{'code':-1,'message':'MCP not disabled'}})
  else: send({'id':ident,'result':{'thread':{'id':thread},'sandbox':{'type':'readOnly' if p.get('sandbox')=='read-only' else 'workspaceWrite'},'approvalPolicy':p.get('approvalPolicy')}})
 elif method=='turn/start':
  pathlib.Path(__file__).with_suffix('.sent').open('a').write(json.dumps(p['input'][0]['text'])+'\n')
  send({'method':'turn/started','params':{'threadId':thread,'turn':{'id':'turn'}}})
  send({'id':ident,'result':{'turn':{'id':'turn'}}})
  send({'method':'item/agentMessage/delta','params':{'threadId':thread,'turnId':'turn','delta':'CODEX_EVIDENCE'}})
  send({'method':'turn/completed','params':{'threadId':thread,'turn':{'id':'turn','status':'completed'}}})
"""#

@MainActor private func handoffWait(_ condition: () -> Bool) async throws {
    let end = Date().addingTimeInterval(6)
    while !condition() {
        guard Date() < end else { throw AgentRuntimeError.message("handoff test timeout") }
        try await Task.sleep(for: .milliseconds(20))
    }
}

@Test @MainActor func workspaceHandsOffBothDirectionsAndReturnsToExactImplementationSession() async throws {
    _ = NSApplication.shared
    for provider in AgentProvider.allCases {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let project = root.appendingPathComponent("project")
        try FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        _ = try await BoundedCommand.run(executable: URL(fileURLWithPath: "/usr/bin/git"), arguments: ["init", "-q"], directory: project)
        let codex = root.appendingPathComponent("codex")
        let claude = root.appendingPathComponent("claude")
        try Data(handoffCodex.utf8).write(to: codex)
        try Data(#"""
        #!/usr/bin/python3
        import sys,json,time,pathlib
        pathlib.Path(__file__).with_suffix('.calls').open('a').write('start\n')
        if 'auth' in sys.argv:
         print(json.dumps({'loggedIn':True,'authMethod':'claude.ai','apiProvider':'firstParty'}));sys.exit(0)
        pathlib.Path(__file__).with_suffix('.trace').open('a').write(json.dumps(sys.argv[1:])+'\n')
        print('CLAUDE_EVIDENCE',flush=True)
        time.sleep(30)
        """#.utf8).write(to: claude)
        for file in [codex, claude] { try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: file.path) }
        try await withFixtureExecutables([codex, claude]) {
            let model = AgentWorkspaceModel(directory: root.appendingPathComponent("state"), lockDirectory: root.appendingPathComponent("locks"))
            await model.load()
            model.workspacePath = project.path; model.provider = provider; model.goal = "synthetic handoff goal"
            model.cliPaths = [.codex: codex.path, .claude: claude.path]
            await model.startNewTask()
            if provider == .claude {
                try await handoffWait { model.terminal?.transcript.contains("CLAUDE_EVIDENCE") == true }
                await model.stop()
            }
            try await handoffWait { !model.hasActiveRun }
            let original = try #require(model.selectedRun?.sessionID)
            let sourceID = try #require(model.selectedRun?.id)
            let recipient = provider == .codex ? claude : codex
            let calls = recipient.appendingPathExtension("calls")
            let entered = AsyncStream<Void>.makeStream(), resume = AsyncStream<Void>.makeStream()
            model.workspaceValidator = { _ in
                entered.continuation.yield(())
                for await _ in resume.stream { break }
            }
            let preparing = Task { await model.startReview() }
            for await _ in entered.stream { break }
            #expect(!model.hasActiveRun)
            let taskID = model.selectedTaskID
            model.selectedTaskID = nil
            model.selectedTaskID = taskID
            resume.continuation.yield(())
            await preparing.value
            model.workspaceValidator = nil
            #expect(model.reviewPreview == nil)
            await model.startReview()
            #expect(model.selectedTask?.runs.count == 1)
            let cancelled = try #require(model.reviewPreview)
            #expect(cancelled.context.sourceRunID == sourceID && cancelled.recipient != provider)
            model.cancelReviewPreview()
            await model.sendReview(cancelled.id)
            #expect(model.reviewPreview == nil && model.selectedRun?.id == sourceID)
            await model.startReview()
            let prior = try #require(model.reviewPreview)
            try Data("합성 변경".utf8).write(to: project.appendingPathComponent("changed.txt"))
            await model.sendReview(prior.id)
            let refreshed = try #require(model.reviewPreview)
            #expect(model.reviewPreviewChanged && refreshed.id != prior.id && refreshed.context.prompt.contains("합성 변경"))
            await model.sendReview(prior.id)
            #expect(model.selectedTask?.runs.count == 1 && !FileManager.default.fileExists(atPath: calls.path))
            let savedBefore = try await AgentTaskStore(directory: root.appendingPathComponent("state")).load()
            #expect(savedBefore.first?.runs.count == 1)
            async let first: Void = model.sendReview(refreshed.id)
            async let second: Void = model.sendReview(refreshed.id)
            _ = await (first, second)
            #expect(model.errorMessage == nil)
            #expect(model.selectedRun?.effectivePurpose == .review)
            if model.selectedRun?.provider == .claude {
                try await handoffWait { model.terminal?.transcript.contains("CLAUDE_EVIDENCE") == true }
                await model.stop()
            }
            try await handoffWait { !model.hasActiveRun }
            let sent: String
            if provider == .codex {
                let lines = try String(contentsOf: claude.appendingPathExtension("trace"), encoding: .utf8).split(separator: "\n")
                #expect(lines.count == 1)
                let arguments = try JSONDecoder().decode([String].self, from: Data(try #require(lines.first).utf8))
                sent = try #require(arguments.last)
            } else {
                let lines = try String(contentsOf: codex.appendingPathExtension("sent"), encoding: .utf8).split(separator: "\n")
                #expect(lines.count == 1)
                sent = try JSONDecoder().decode(String.self, from: Data(try #require(lines.first).utf8))
            }
            let saved = try await AgentTaskStore(directory: root.appendingPathComponent("state")).load()
            #expect(saved.first?.runs.count == 2)
            let stored = try #require(saved.first?.runs.last?.context?.prompt)
            #expect(sent.utf8.elementsEqual(refreshed.context.prompt.utf8) && stored.utf8.elementsEqual(sent.utf8))
            #expect(model.selectedRun?.context?.prompt.contains("synthetic handoff goal") == true)
            #expect(model.selectedRun?.context?.sourceOutputHash.count == 64)
            if model.selectedRun?.provider == .claude {
                await model.startFix()
                #expect(model.errorMessage != nil)
                #expect(model.selectedTask?.runs.count == 2)
                model.reviewResponseConfirmed = true
            }
            let stale = project.appendingPathComponent("stale.txt")
            try Data("changed after review".utf8).write(to: stale)
            await model.startFix()
            #expect(model.errorMessage != nil)
            #expect(model.selectedTask?.runs.count == 2)
            try FileManager.default.removeItem(at: stale)
            await model.startFix()
            #expect(model.errorMessage == nil)
            #expect(model.selectedRun?.effectivePurpose == .fix)
            #expect(model.selectedRun?.provider == provider)
            #expect(model.selectedRun?.sessionID == original)
            if provider == .claude {
                try await handoffWait { model.terminal?.transcript.contains("CLAUDE_EVIDENCE") == true }
                await model.stop()
            }
            try await handoffWait { !model.hasActiveRun }
            #expect(model.selectedTask?.runs.count == 3)
            #expect(model.selectedTask?.experiences?.count == 3)
            #expect(model.selectedTask?.experiences?.allSatisfy { $0.state == .draft } == true)
            #expect(await model.prepareToQuit())
            let restored = try await AgentTaskStore(directory: root.appendingPathComponent("state")).load()
            #expect(restored.first?.runs.last?.context?.sourceRunID == restored.first?.runs[1].id)
        }
    }
}
