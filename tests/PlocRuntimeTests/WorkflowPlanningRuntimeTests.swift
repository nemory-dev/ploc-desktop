import Foundation
import PlocCore
import Testing
@testable import PlocRuntime

struct WorkflowPlanningRuntimeTests {
    @Test func workflowTerminalInvalidPlanRemainsARecoverableFailure() async throws {
        let f = try RuntimeFixture(); defer { f.remove() }
        let project = WorkflowProject(repositoryIdentity: f.root.path, targetRef: "refs/heads/main", isSynthetic: true)
        let executable = try planningScript(Self.codex.replacingOccurrences(of: "'allowedPaths':['src']", with: "'allowedPaths':['outside']"), name: "planner.py", root: f.root)
        let registration = try WorkflowRegistration(project: project, provider: .codex, role: .planning, directory: f.root, executable: executable, launcher: f.launcher)
        let runtime = WorkflowPlanningRuntime(directory: f.root.appendingPathComponent("calls"), registrations: [registration])
        let call = WorkflowPlanningInvocation(projectID: project.id, workflowID: UUID(), role: .planning, goal: "잘못된 범위", scope: planningScope(), plan: nil, feedback: nil)
        try await f.grant([executable, URL(fileURLWithPath: "/usr/bin/sandbox-exec")]) {
            let output = try await runtime.run(call)
            await #expect(throws: (any Error).self) { try await runtime.validate(call, output: output) }
            #expect(try await runtime.observe(call).status == .failed)
        }
        await runtime.close()
    }
    @Test func workflowPlanningUsageReadsOriginalAttributionAfterRestart() async throws {
        let f = try RuntimeFixture(); defer { f.remove() }
        let project = WorkflowProject(repositoryIdentity: f.root.path, targetRef: "refs/heads/main", isSynthetic: true)
        let body = Self.codex.replacingOccurrences(of: "  send({'method':'turn/completed'", with: "  counts={'inputTokens':120,'cachedInputTokens':20,'outputTokens':10,'reasoningOutputTokens':0,'totalTokens':130}\n  send({'method':'thread/tokenUsage/updated','params':{'threadId':'synthetic-planner','turnId':'turn-1','tokenUsage':{'total':counts,'last':counts}}})\n  send({'method':'turn/completed'")
        let executable = try planningScript(body, name: "planner.py", root: f.root)
        let registration = try WorkflowRegistration(project: project, provider: .codex, role: .planning, directory: f.root, executable: executable, launcher: f.launcher)
        let runtime = WorkflowPlanningRuntime(directory: f.root.appendingPathComponent("calls"), registrations: [registration])
        let call = WorkflowPlanningInvocation(projectID: project.id, workflowID: UUID(), role: .planning, goal: "계획 사용량", scope: planningScope(), plan: nil, feedback: nil)
        try await f.grant([executable, URL(fileURLWithPath: "/usr/bin/sandbox-exec")]) { _ = try await runtime.run(call) }
        let original = try #require(try await runtime.planningUsage(call))
        #expect(original.coverage == .complete && original.inputTokens == 120)
        #expect(original.record.attribution.dispatch.attempt.id == call.id && original.record.attribution.dispatch.attempt.role == .planning)
        await runtime.close()
        let restored = WorkflowPlanningRuntime(directory: f.root.appendingPathComponent("calls"), registrations: [registration])
        #expect(try await restored.planningUsage(call) == original)
        try Data("{}".utf8).write(to: f.root.appendingPathComponent("calls/\(call.id)/usage.json"))
        await #expect(throws: (any Error).self) { try await restored.planningUsage(call) }
        await restored.close()
    }
    @Test func workflowPlanningRecoveryReadsCompletionWithoutSavedResult() async throws {
        let f = try RuntimeFixture(); defer { f.remove() }
        let project = WorkflowProject(repositoryIdentity: f.root.path, targetRef: "refs/heads/main", isSynthetic: true)
        let executable = try planningScript(Self.codex, name: "planner.py", root: f.root)
        let registration = try WorkflowRegistration(project: project, provider: .codex, role: .planning, directory: f.root, executable: executable, launcher: f.launcher)
        let runtime = WorkflowPlanningRuntime(directory: f.root.appendingPathComponent("calls"), registrations: [registration], checkpoint: {
            if $0 == .afterCompletion { throw WorkflowError.conflict }
        })
        let call = WorkflowPlanningInvocation(projectID: project.id, workflowID: UUID(), role: .planning, goal: "원래 결과", scope: planningScope(), plan: nil, feedback: nil)
        try await f.grant([executable, URL(fileURLWithPath: "/usr/bin/sandbox-exec")]) {
            await #expect(throws: (any Error).self) { try await runtime.run(call) }
        }
        await runtime.close()
        let restored = WorkflowPlanningRuntime(directory: f.root.appendingPathComponent("calls"), registrations: [registration])
        let observation = try await restored.observe(call)
        #expect(observation.status == .completed)
        try await restored.validate(call, output: #require(observation.output))
        await #expect(throws: (any Error).self) { try await restored.run(call) }
        #expect(!FileManager.default.fileExists(atPath: f.root.appendingPathComponent("calls/\(call.id)/result.json").path))
        await restored.close()
    }

    @Test func workflowPlanningRecoveryProvesNonAcceptanceButNotMissingStorage() async throws {
        let f = try RuntimeFixture(); defer { f.remove() }
        let project = WorkflowProject(repositoryIdentity: f.root.path, targetRef: "refs/heads/main", isSynthetic: true)
        let executable = try planningScript(Self.codex, name: "planner.py", root: f.root)
        let registration = try WorkflowRegistration(project: project, provider: .codex, role: .planning, directory: f.root, executable: executable, launcher: f.launcher)
        let runtime = WorkflowPlanningRuntime(directory: f.root.appendingPathComponent("calls"), registrations: [registration], checkpoint: {
            if $0 == .beforeSubmission { throw WorkflowError.conflict }
        })
        let call = WorkflowPlanningInvocation(projectID: project.id, workflowID: UUID(), role: .planning, goal: "미접수", scope: planningScope(), plan: nil, feedback: nil)
        #expect(try await runtime.observe(call).status == .unknown)
        await #expect(throws: (any Error).self) { try await runtime.run(call) }
        let observation = try await runtime.observe(call)
        #expect(observation.status == .notAccepted)
        let journal = f.root.appendingPathComponent("calls/\(call.id)/runtime/runtime.sqlite")
        try FileManager.default.removeItem(at: journal)
        await #expect(throws: (any Error).self) { try await runtime.observe(call) }
        #expect(!FileManager.default.fileExists(atPath: journal.path))
        await runtime.close()
    }

    @Test func workflowPlanningRunsReadOnlyProvidersAndValidatesOriginalEvidence() async throws {
        let f = try RuntimeFixture(); defer { f.remove() }
        let project = WorkflowProject(repositoryIdentity: f.root.path, targetRef: "refs/heads/main", isSynthetic: true)
        let codex = try planningScript(Self.codex, name: "codex.py", root: f.root)
        let claude = try planningScript(Self.claude, name: "claude.py", root: f.root)
        let registrations = try [WorkflowRegistration(project: project, provider: .codex, role: .planning, directory: f.root, executable: codex, launcher: f.launcher),
                                 WorkflowRegistration(project: project, provider: .claude, role: .review, directory: f.root, executable: claude, launcher: f.launcher)]
        let runtime = WorkflowPlanningRuntime(directory: f.root.appendingPathComponent("calls"), registrations: registrations)
        let invocation = WorkflowPlanningInvocation(projectID: project.id, workflowID: UUID(), role: .planning,
            goal: "합성 기능", scope: planningScope(), plan: nil, feedback: nil)
        try await f.grant([codex, claude, URL(fileURLWithPath: "/usr/bin/sandbox-exec")]) {
            let output = try await runtime.run(invocation)
            guard case .plan(let steps) = output else { Issue.record("missing plan"); return }
            #expect(steps.count == 1 && steps.first?.allowedPaths == ["src"])
            try await runtime.validate(invocation, output: output)
            await #expect(throws: (any Error).self) { try await runtime.run(invocation) }
            let plan = try WorkflowPlanVersion(workflowID: invocation.workflowID, version: 1, steps: steps)
            let review = WorkflowPlanningInvocation(projectID: project.id, workflowID: invocation.workflowID, role: .review,
                goal: invocation.goal, scope: invocation.scope, plan: plan, feedback: nil)
            let reviewed = try await runtime.run(review)
            guard case .review(let result) = reviewed else { Issue.record("missing review"); return }
            #expect(try result.binding == review.binding())
            #expect(result.verdict == .accept)
            try await runtime.validate(review, output: reviewed)
            #expect(!FileManager.default.fileExists(atPath: f.root.appendingPathComponent("forbidden").path))
            await runtime.close()
            let reopened = WorkflowPlanningRuntime(directory: f.root.appendingPathComponent("calls"), registrations: registrations)
            try await reopened.validate(review, output: reviewed)
            await #expect(throws: (any Error).self) { try await reopened.run(invocation) }
            let raw = f.root.appendingPathComponent("calls/\(review.id)/provider-response.json")
            try Data("{}".utf8).write(to: raw)
            await #expect(throws: (any Error).self) { try await reopened.validate(review, output: reviewed) }
            await reopened.close()
        }
    }
    static let codex = #"""
import json,sys
def send(v): print(json.dumps(v),flush=True)
for line in sys.stdin:
 m=json.loads(line); method=m.get('method'); p=m.get('params',{}); ident=m.get('id')
 if method=='initialize': send({'id':ident,'result':{}})
 elif method=='account/read': send({'id':ident,'result':{'account':{'type':'chatgpt'}}})
 elif method=='config/read': send({'id':ident,'result':{'config':{'features':{'apps':False,'hooks':False,'plugins':False,'enable_mcp_apps':False}}}})
 elif method=='mcpServerStatus/list': send({'id':ident,'result':{'data':[]}})
 elif method=='thread/start':
  assert p['sandbox']=='read-only' and p['approvalPolicy']=='never'
  send({'id':ident,'result':{'thread':{'id':'synthetic-planner','turns':[]},'sandbox':{'type':'readOnly'},'approvalPolicy':'never'}})
 elif method=='turn/start':
  try: open('forbidden','w')
  except PermissionError: pass
  else: raise RuntimeError('write allowed')
  packet=json.loads(p['input'][0]['text']); assert packet['manifest']['role']=='planning'
  steps=[{'id':'00000000-0000-0000-0000-000000000001','role':'implementation','dependencies':[],'allowedPaths':['src'],'validationIDs':['test']}]
  send({'method':'turn/started','params':{'threadId':'synthetic-planner','turn':{'id':'turn-1'}}})
  send({'id':ident,'result':{'turn':{'id':'turn-1'}}})
  send({'method':'item/agentMessage/delta','params':{'threadId':'synthetic-planner','turnId':'turn-1','delta':json.dumps({'steps':steps})}})
  send({'method':'turn/completed','params':{'threadId':'synthetic-planner','turn':{'id':'turn-1','status':'completed'}}})
"""#
    static let claude = #"""
import json,sys
args=sys.argv[1:]; request=json.loads(sys.stdin.read())
assert args[args.index('--tools')+1]=='' and '--safe-mode' in args
try: open('forbidden','w')
except PermissionError: pass
else: raise RuntimeError('write allowed')
print(json.dumps({'type':'result','subtype':'success','is_error':False,'session_id':args[args.index('--session-id')+1],
 'permission_denials':[],'structured_output':{'schemaVersion':1,'binding':request['reviewBinding'],
 'coverage':{'complete':True,'omissions':[]},'findings':[],'verdict':'accept'}}),flush=True)
"""#
}

func planningScript(_ body: String, name: String, root: URL) throws -> URL {
    let file = root.appendingPathComponent(name)
    try Data(("#!/Library/Developer/CommandLineTools/usr/bin/python3\n" + body).utf8).write(to: file)
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: file.path)
    return file
}
