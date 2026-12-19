import Foundation
import PlocCore
import PlocRuntimeProtocol
import Testing
@testable import PlocRuntime

@Suite(.serialized) struct WorkflowProviderTests {
    @Test(arguments: ["/bin/sh", "/Library/Developer/CommandLineTools/usr/bin/python3"])
    func workflowReadOnlyInterpreterHasOnlySystemAndPinnedFixtureReads(_ interpreter: String) async throws {
        let f = try RuntimeFixture(); defer { f.remove() }
        let executable = f.root.appendingPathComponent("fixture.py")
        let body = interpreter == "/bin/sh" ? "printf READY\n" : "print('READY')\n"
        try Data(("#!" + interpreter + "\n" + body).utf8).write(to: executable)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: executable.path)
        let registration = try WorkflowRegistration(project: .init(repositoryIdentity: "fixture", targetRef: "refs/heads/main", isSynthetic: true),
            provider: .claude, role: .review, directory: f.root, executable: executable, launcher: f.launcher)
        try await f.grant([executable, URL(fileURLWithPath: "/usr/bin/sandbox-exec")]) {
            let launch = try WorkflowReadOnlySandbox.wrap(registration, arguments: [])
            let process = try OwnedProcess.prepareSynthetic(launcher: f.launcher, executable: launch.executable,
                arguments: launch.arguments, directory: f.root, mode: .stdio)
            try process.sendGO()
            let output = try await process.collect(timeout: 5)
            #expect(output.exitCode == 0, Comment(rawValue: String(decoding: output.stderr, as: UTF8.self)))
            #expect(String(decoding: output.stdout, as: UTF8.self).contains("READY"))
        }
    }
    @Test func claudeNormalizedFixturesKeepFailureAndCoverageDistinct() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("fixtures/workflow/claude-review-cases.json")
        let fixture = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        let expected = try JSONDecoder().decode(WorkflowReviewBinding.self,
            from: JSONSerialization.data(withJSONObject: try #require(fixture["expectedBinding"])))
        let cases = try #require(fixture["cases"] as? [[String: Any]])
        for item in cases {
            let id = try #require(item["id"] as? String), value = try #require(item["input"])
            let bytes = value is NSNull ? Data() : try JSONSerialization.data(withJSONObject: value)
            if id == "complete_review" || id == "partial_review" {
                let parsed = try WorkflowClaudeReviewer.decodeSynthetic(bytes, expected: expected)
                #expect(parsed.result.coverage.complete == (id == "complete_review"))
                #expect(parsed.rawDigest == WorkflowDigest.hash(bytes))
                #expect(parsed.effectiveModel == nil)
                #expect(throws: WorkflowAdapterError.invalidBinding) {
                    try WorkflowClaudeReviewer.decodeSynthetic(bytes, expected: expected, expectedSessionID: "foreign")
                }
            } else {
                #expect(throws: (any Error).self) { try WorkflowClaudeReviewer.decodeSynthetic(bytes, expected: expected) }
            }
        }
        var malformed = try #require(cases[0]["input"] as? [String: Any])
        malformed["is_error"] = 0
        #expect(throws: (any Error).self) {
            try WorkflowClaudeReviewer.decodeSynthetic(JSONSerialization.data(withJSONObject: malformed), expected: expected)
        }
    }

    @Test func workflowCodexUsesRolePolicyAndExactManifest() async throws {
        for role in [WorkflowRole.planning, .implementation, .retrospective] {
            let f = try WorkflowProviderFixture(role: role); defer { f.remove() }
            let executable = try f.python(Self.codexFixture)
            try await f.runtime.grant([executable, URL(fileURLWithPath: "/usr/bin/sandbox-exec")]) {
                let binding = try f.binding(executable: executable)
                let dispatch = try await f.reserve()
                _ = try await binding.start(dispatch)
                let final = try await f.wait(binding, dispatch)
                #expect(final.decision == .terminationObserved)
                let record = try f.runtimeSnapshot(dispatch)
                let response = try #require(record.runs.first?.assistantResponse)
                let output = try #require(JSONSerialization.jsonObject(with: Data(response.utf8)) as? [String: Any])
                #expect(output["policy"] as? String == (role == .implementation ? "workspace-write" : "read-only"))
                #expect(output["approval"] as? String == (role == .implementation ? "on-request" : "never"))
                #expect(output["resume"] as? Bool == false)
                let prompt = try #require(output["prompt"] as? String)
                let packet = try JSONDecoder().decode(WorkflowContextPacket.self, from: Data(prompt.utf8))
                #expect(packet.manifest.attemptID == dispatch.attempt.id && packet.manifest.role == role)
                #expect(try packet.validatedPrompt() == prompt)
                #expect(record.runs.first?.providerSessionID == "synthetic-thread")
                await binding.shutdown()
            }
        }
    }

    @Test func workflowClaudeReadsOnlyStdinAndCannotWriteSourceOrGit() async throws {
        let f = try WorkflowProviderFixture(role: .review); defer { f.remove() }
        let protected = f.runtime.root.appendingPathComponent("source.txt")
        try Data("unchanged".utf8).write(to: protected)
        let metadata = f.runtime.root.appendingPathComponent("git-common")
        try FileManager.default.createDirectory(at: metadata, withIntermediateDirectories: false)
        let config = metadata.appendingPathComponent("config")
        try Data("config".utf8).write(to: config)
        let executable = try f.python(Self.claudeFixture)
        try await f.runtime.grant([executable, URL(fileURLWithPath: "/usr/bin/sandbox-exec")]) {
            let binding = try f.binding(executable: executable)
            let dispatch = try await f.reserve()
            _ = try await binding.start(dispatch)
            #expect(try await f.wait(binding, dispatch).decision == .terminationObserved)
            let raw = try RuntimeStoragePolicy.read(WorkflowProviderResponse.self,
                at: f.scheduling.store.directory.appendingPathComponent("runtimes/\(dispatch.attempt.id)/provider-response.json"))
            #expect(raw.exitCode == 0, Comment(rawValue: String(decoding: raw.stderr, as: UTF8.self)))
            let review = try #require(try await binding.reviewResult(dispatch))
            #expect(review.result.verdict == .accept)
            #expect(review.sessionID == dispatch.attempt.id.uuidString)
            #expect(review.source == .synthetic)
            #expect(try String(contentsOf: protected, encoding: .utf8) == "unchanged")
            #expect(try String(contentsOf: config, encoding: .utf8) == "config")
            #expect(!FileManager.default.fileExists(atPath: metadata.appendingPathComponent("hooks-created").path))
            await binding.shutdown()
            let restored = try f.binding(executable: executable)
            #expect(try await restored.reviewResult(dispatch) == review)
            _ = try await restored.start(dispatch)
            #expect(try await restored.reviewResult(dispatch) == review)
            await restored.shutdown()
        }
    }

    @Test func workflowClaudeExitZeroWithoutStructuredResultFailsClosed() async throws {
        let f = try WorkflowProviderFixture(role: .review); defer { f.remove() }
        let executable = try f.runtime.script("read -r input\nprintf 'accept'\n")
        try await f.runtime.grant([executable, URL(fileURLWithPath: "/usr/bin/sandbox-exec")]) {
            let binding = try f.binding(executable: executable), dispatch = try await f.reserve()
            _ = try await binding.start(dispatch)
            #expect(try await f.wait(binding, dispatch).decision == .terminationObserved)
            await #expect(throws: (any Error).self) { try await binding.reviewResult(dispatch) }
            #expect(try f.runtimeSnapshot(dispatch).runs.first?.state != .exited)
            #expect(try f.scheduling.store.loadWorkflow(dispatch.workflowID).execution?.results.isEmpty == true)
            await binding.shutdown()
        }
    }

    @Test func workflowRejectsForeignManifestBeforeCreatingRuntime() async throws {
        let f = try WorkflowProviderFixture(role: .planning); defer { f.remove() }
        let executable = try f.runtime.script("touch marker\n")
        let binding = try f.binding(executable: executable, foreignProject: true)
        let dispatch = try await f.reserve()
        await #expect(throws: WorkflowAdapterError.invalidBinding) { try await binding.start(dispatch) }
        #expect(!f.runtime.markerExists)
        #expect(!FileManager.default.fileExists(atPath: f.scheduling.store.directory.appendingPathComponent("runtimes/\(dispatch.attempt.id)/binding.json").path))
        await binding.shutdown()
    }

    @Test func workflowRejectsSubstitutedPlanTextBeforeSubmission() async throws {
        let f = try WorkflowProviderFixture(role: .review); defer { f.remove() }
        let executable = try f.runtime.script("touch marker\n")
        let binding = try f.binding(executable: executable, alteredPlan: true), dispatch = try await f.reserve()
        await #expect(throws: WorkflowAdapterError.invalidBinding) { try await binding.start(dispatch) }
        #expect(!f.runtime.markerExists)
        await binding.shutdown()
    }

    @Test func workflowClaudeDoesNotExposeRawResultWithoutSuccessfulRuntimeCompletion() async throws {
        let f = try WorkflowProviderFixture(role: .review); defer { f.remove() }
        try Data("unchanged".utf8).write(to: f.runtime.root.appendingPathComponent("source.txt"))
        let metadata = f.runtime.root.appendingPathComponent("git-common")
        try FileManager.default.createDirectory(at: metadata, withIntermediateDirectories: false)
        try Data("config".utf8).write(to: metadata.appendingPathComponent("config"))
        let executable = try f.python(Self.claudeFixture)
        try await f.runtime.grant([executable, URL(fileURLWithPath: "/usr/bin/sandbox-exec")]) {
            let binding = try f.binding(executable: executable), dispatch = try await f.reserve()
            _ = try await binding.start(dispatch)
            #expect(try await f.wait(binding, dispatch).decision == .terminationObserved)
            #expect(try await binding.reviewResult(dispatch) != nil)
            let responseURL = f.scheduling.store.directory.appendingPathComponent("runtimes/\(dispatch.attempt.id)/provider-response.json")
            let original = try RuntimeStoragePolicy.read(WorkflowProviderResponse.self, at: responseURL)
            var json = try #require(JSONSerialization.jsonObject(with: original.stdout) as? [String: Any])
            var result = try #require(json["structured_output"] as? [String: Any])
            result["coverage"] = ["complete": false, "omissions": ["required-file"]]
            json["structured_output"] = result
            try RuntimeStoragePolicy.write(WorkflowProviderResponse(stdout: JSONSerialization.data(withJSONObject: json),
                stderr: original.stderr, exitCode: original.exitCode, truncated: false), at: responseURL)
            await #expect(throws: (any Error).self) { try await binding.reviewResult(dispatch) }
            try RuntimeStoragePolicy.write(original, at: responseURL)
            await binding.shutdown()
            let root = f.scheduling.store.directory.appendingPathComponent("runtimes/\(dispatch.attempt.id)/runtime")
            let journal = try RuntimeJournal(directory: root)
            var run = try #require(journal.snapshot().runs.first)
            run.state = .unknown; run.exitCode = nil
            try journal.transition(run, delivery: .unknown)
            journal.close()
            let restored = try f.binding(executable: executable)
            await #expect(throws: (any Error).self) { try await restored.reviewResult(dispatch) }
            await restored.shutdown()
        }
    }

    @Test func workflowClaudeInterruptKeepsPartialOutputOutOfReview() async throws {
        let f = try WorkflowProviderFixture(role: .review); defer { f.remove() }
        let executable = try f.runtime.script("read -r input\nprintf 'partial'\n/bin/sleep 30\n")
        try await f.runtime.grant([executable, URL(fileURLWithPath: "/usr/bin/sandbox-exec")]) {
            let binding = try f.binding(executable: executable), dispatch = try await f.reserve()
            _ = try await binding.start(dispatch)
            let deadline = ContinuousClock.now.advanced(by: .seconds(3))
            while try await binding.observe(dispatch).decision != .acceptedRunning && ContinuousClock.now < deadline {
                try await Task.sleep(for: .milliseconds(10))
            }
            _ = try await binding.interrupt(dispatch)
            #expect(try await f.wait(binding, dispatch).holdsProviderSlot == false)
            await #expect(throws: (any Error).self) { try await binding.reviewResult(dispatch) }
            await binding.shutdown()
        }
    }

    private static let codexFixture = #"""
#!/usr/bin/python3
import json,sys
policy=None; approval=None; resume=False
def send(x): print(json.dumps(x),flush=True)
for line in sys.stdin:
 m=json.loads(line); method=m.get('method'); p=m.get('params',{}); ident=m.get('id')
 if method=='initialize': send({'id':ident,'result':{}})
 elif method=='account/read': send({'id':ident,'result':{'account':{'type':'chatgpt'}}})
 elif method=='config/read': send({'id':ident,'result':{'config':{'features':{'apps':False,'hooks':False,'plugins':False,'enable_mcp_apps':False}}}})
 elif method=='mcpServerStatus/list': send({'id':ident,'result':{'data':[]}})
 elif method in ('thread/start','thread/resume'):
  policy=p['sandbox']; approval=p['approvalPolicy']; resume=method=='thread/resume'
  send({'id':ident,'result':{'thread':{'id':'synthetic-thread','turns':[]},'sandbox':{'type':'readOnly' if policy=='read-only' else 'workspaceWrite'},'approvalPolicy':approval}})
 elif method=='turn/start':
  send({'method':'turn/started','params':{'threadId':'synthetic-thread','turn':{'id':'turn-1'}}})
  send({'id':ident,'result':{'turn':{'id':'turn-1'}}})
  send({'method':'item/agentMessage/delta','params':{'threadId':'synthetic-thread','turnId':'turn-1','delta':json.dumps({'policy':policy,'approval':approval,'resume':resume,'prompt':p['input'][0]['text']})}})
  send({'method':'turn/completed','params':{'threadId':'synthetic-thread','turn':{'id':'turn-1','status':'completed'}}})
"""#
    private static let claudeFixture = #"""
#!/usr/bin/python3
import json,sys,pathlib
args=sys.argv[1:]
assert args[args.index('--tools')+1]==''
assert args[args.index('--setting-sources')+1]==''
assert '--safe-mode' in args and '--no-session-persistence' in args
schema=json.loads(args[args.index('--json-schema')+1])
assert schema['additionalProperties']==False
assert 'findings' in schema['required']
session=args[args.index('--session-id')+1]
for name,mode in [('source.txt','w'),('git-common/config','w'),('git-common/hooks-created','w'),('source.txt','r')]:
 try:
  with open(name,mode) as f: pass
 except PermissionError: pass
 else: raise RuntimeError('sandbox allowed '+name+mode)
request=json.loads(sys.stdin.read()); binding=request['reviewBinding']
assert 'manifest' in request['context']
assert schema['properties']['binding']['const']==binding
print(json.dumps({'type':'result','subtype':'success','is_error':False,'session_id':session,'permission_denials':[],
 'structured_output':{'schemaVersion':1,'binding':binding,'coverage':{'complete':True,'omissions':[]},'findings':[],'verdict':'accept'}}),flush=True)
"""#
}

private final class WorkflowProviderFixture: @unchecked Sendable {
    let scheduling: WorkflowSchedulingFixture
    let runtime: RuntimeFixture
    let role: WorkflowRole
    init(role: WorkflowRole) throws { scheduling = try .init(); runtime = try .init(); self.role = role }
    func remove() { scheduling.remove(); runtime.remove() }
    func python(_ body: String) throws -> URL {
        let url = runtime.root.appendingPathComponent("provider.py")
        let pinned = body.replacingOccurrences(of: "#!/usr/bin/python3", with: "#!/Library/Developer/CommandLineTools/usr/bin/python3")
        try Data(pinned.utf8).write(to: url); try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.path)
        return url
    }
    func reserve() async throws -> WorkflowDispatch {
        let coordinator = try WorkflowCoordinator(store: scheduling.store, driver: WorkflowSyntheticDriver())
        _ = try await scheduling.activate(coordinator, steps: [scheduling.step(role: role)])
        let dispatch = try #require(try scheduling.store.reserveNext(now: scheduling.now))
        try scheduling.store.markSubmissionStarted(dispatch.attempt.commandID, expectedRevision: 0)
        return dispatch
    }
    func binding(executable: URL, foreignProject: Bool = false, alteredPlan: Bool = false) throws -> WorkflowRuntimeBinding {
        try .init(store: scheduling.store, launch: { [self] dispatch in
            let project = try scheduling.store.project(dispatch.projectID), workflow = try scheduling.store.loadWorkflow(dispatch.workflowID)
            let registration = try WorkflowRegistration(project: project, provider: dispatch.attempt.provider, role: role,
                directory: runtime.root, executable: executable, launcher: runtime.launcher)
            let plan = try #require(workflow.plans.first(where: { $0.id == dispatch.attempt.planID }))
            let text = alteredPlan ? "substituted plan" : String(decoding: try WorkflowDigest.encode(plan), as: UTF8.self)
            let input = WorkflowContextInput(id: "plan", projectID: foreignProject ? UUID() : project.id, text: text)
            let context = try WorkflowContextPacket(projectID: input.projectID, workflowID: workflow.id, attemptID: dispatch.attempt.id,
                role: role, planDigest: dispatch.planDigest, goal: workflow.goal, instructionVersion: 1, testConfigurationVersion: 1,
                instructions: [.init(id: "required", version: 1, text: "Use only selected inputs")], artifacts: [],
                requirements: [.init(input: input, kind: .plan, required: true)], inputs: [input])
            if role == .review {
                return try WorkflowClaudeReviewer.launch(registration: registration, context: context, binding:
                    .init(planHash: dispatch.planDigest, baseOID: String(repeating: "b", count: 40), instructionVersion: 1,
                        testConfigurationVersion: 1, manifestDigest: context.manifest.digest))
            }
            return try WorkflowCodexAdapter.launch(registration: registration, context: context)
        })
    }
    func wait(_ binding: WorkflowRuntimeBinding, _ dispatch: WorkflowDispatch) async throws -> WorkflowRecoveryEvidence {
        let deadline = ContinuousClock.now.advanced(by: .seconds(8))
        var value = try await binding.observe(dispatch)
        while value.holdsProviderSlot && ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(10)); value = try await binding.observe(dispatch)
        }
        return value
    }
    func runtimeSnapshot(_ dispatch: WorkflowDispatch) throws -> RuntimeSnapshot {
        let root = scheduling.store.directory.appendingPathComponent("runtimes/\(dispatch.attempt.id)/runtime")
        let journal = try RuntimeJournal(directory: root); defer { journal.close() }
        return try journal.snapshot()
    }
}
