import Foundation
import PlocCore
import PlocRuntimeProtocol
import Testing
@testable import PlocRuntime

@Suite(.serialized) struct WorkflowUsageTests {
    @Test func workflowUsageDoesNotSumCumulativeSnapshots() throws {
        let c = collector()
        try feed(c, [100, 100, 150])
        c.codexCompleted(status: "completed"); c.confirmTurn("same-turn")
        let report = try c.snapshot().report()
        #expect(report.inputTokens == 150 && report.outputTokens == 20)
        #expect(report.cachedInputTokens == 40 && report.reasoningOutputTokens == 5)
        #expect(report.coverage == .complete && report.record.samples.count == 2)
        #expect(report.record.source == .synthetic)
    }

    @Test func workflowUsageMissingIsNotZero() throws {
        let c = collector()
        c.confirmTurn("same-turn"); c.codexCompleted(status: "completed")
        let report = try c.snapshot().report()
        #expect(report.inputTokens == nil && report.observedInputTokens == nil && report.coverage == .unknown)
        #expect(report.reasons.contains(.missingUsage))
    }

    @Test func workflowUsageDoesNotClaimThreadConfigurationAsEffectiveModel() throws {
        let c = collector(); try feed(c, [100]); c.confirmTurn("same-turn"); c.codexCompleted(status: "completed")
        #expect(try c.snapshot().report().record.effectiveModel == nil)
    }

    @Test func workflowUsageKeepsPartialNumericEvidence() throws {
        let c = collector(); var params = try usage(100)
        var values = params["tokenUsage"] as! [String: Any], total = values["total"] as! [String: Any]
        total.removeValue(forKey: "inputTokens"); values["total"] = total; params["tokenUsage"] = values
        c.codexUsage(params)
        let report = try c.snapshot().report()
        #expect(report.record.samples.last?.total["cachedInputTokens"] == 40)
        #expect(report.inputTokens == nil && report.reasons.contains(.malformedUsage))
    }

    @Test func workflowUsagePostCompletionDoesNotReopenFinalScope() throws {
        let c = collector(); try feed(c, [100]); c.confirmTurn("same-turn"); c.codexCompleted(status: "completed")
        try feed(c, [150])
        #expect(try c.snapshot().report().inputTokens == nil)
        #expect(try c.snapshot().report().reasons.contains(.finalScopeUnverified))
    }

    @Test func workflowUsageBeforeSessionCannotMatchAbsentIdentity() throws {
        let c = WorkflowUsageCollector(attribution: attribution(), scope: .codexSessionCumulative)
        var params = try usage(100); params.removeValue(forKey: "threadId")
        c.codexUsage(params)
        c.openSession("same-thread", fresh: true, model: nil); c.confirmTurn("same-turn"); c.codexCompleted(status: "completed")
        let report = try c.snapshot().report()
        #expect(report.inputTokens == nil && report.reasons.contains(.foreignScope))
        #expect(report.record.samples.isEmpty)
    }

    @Test func workflowUsageCounterResetAndMissingBoundaryStayUncertain() throws {
        let c = collector(); try feed(c, [150, 40]); c.confirmTurn("same-turn"); c.codexCompleted(status: "completed")
        let reset = try c.snapshot().report()
        #expect(reset.inputTokens == nil && reset.coverage == .unknown && reset.reasons.contains(.counterReset))
        let interrupted = collector(); try feed(interrupted, [100]); interrupted.confirmTurn("same-turn")
        interrupted.codexCompleted(status: "interrupted")
        let partial = try interrupted.snapshot().report()
        #expect(partial.inputTokens == nil && partial.observedInputTokens == 100 && partial.coverage == .partial)
        #expect(partial.reasons.contains(.finalScopeUnverified))
        let resumed = collector(fresh: false); try feed(resumed, [100]); resumed.confirmTurn("same-turn"); resumed.codexCompleted(status: "completed")
        #expect(try resumed.snapshot().report().inputTokens == nil)
    }

    @Test func workflowUsageRejectsForeignAndMalformedValuesWithoutRawText() throws {
        for invalid: Any in [true, -1, 1.5, "100"] {
            let c = collector()
            var params = try usage(100)
            var values = params["tokenUsage"] as! [String: Any]
            var total = values["total"] as! [String: Any]; total["inputTokens"] = invalid
            values["total"] = total; params["tokenUsage"] = values; params["secret"] = "do-not-store"
            c.codexUsage(params)
            let report = try c.snapshot().report()
            #expect(report.reasons.contains(.malformedUsage) && report.inputTokens == nil)
            #expect(!String(decoding: try WorkflowDigest.encode(report.record), as: UTF8.self).contains("do-not-store"))
        }
        let c = collector(); var foreign = try usage(900); foreign["threadId"] = "other-thread"
        c.codexUsage(foreign)
        #expect(try c.snapshot().report().reasons.contains(.foreignScope))
    }

    @Test func workflowUsageBufferOverflowDoesNotClaimComplete() throws {
        let c = collector(); try feed(c, Array(100...200)); c.confirmTurn("same-turn"); c.codexCompleted(status: "completed")
        let report = try c.snapshot().report()
        #expect(report.record.samples.count <= 64 && report.reasons.contains(.observationOverflow))
        #expect(report.inputTokens == nil)
    }

    @Test func workflowClaudeUsageKeepsCacheComponentsAndFailureCost() throws {
        let c = WorkflowUsageCollector(attribution: attribution(provider: .claude), scope: .claudeFinal)
        let bytes = Data(#"{"type":"result","subtype":"error_max_turns","is_error":true,"session_id":"same-thread","usage":{"input_tokens":20,"cache_creation_input_tokens":30,"cache_read_input_tokens":50,"output_tokens":40,"output_tokens_details":{"thinking_tokens":10}},"modelUsage":{"not-an-effective-model":{"inputTokens":9999}}}"#.utf8)
        c.claudeResult(bytes, sessionID: "same-thread", truncated: false)
        let report = try c.snapshot().report()
        #expect(report.inputTokens == 100 && report.outputTokens == 40)
        #expect(report.cachedInputTokens == 50 && report.cacheWriteInputTokens == 30 && report.reasoningOutputTokens == 10)
        #expect(report.record.effectiveModel == nil && report.coverage == .complete)
        c.claudeResult(bytes, sessionID: "same-thread", truncated: false)
        #expect(try c.snapshot().report().record.samples.count == 1)
    }

    @Test func workflowUsagePreservesPartialSnapshotAcrossReopenAndRejectsReplacement() throws {
        let f = try RuntimeFixture(); defer { f.remove() }
        let c = collector(), url = f.root.appendingPathComponent("usage.json")
        try feed(c, [100]); c.confirmTurn("same-turn")
        try c.persist(at: url, validate: {})
        let restored = try WorkflowUsageCollector.read(at: url)
        #expect(restored == c.snapshot())
        #expect(try restored.report().coverage == .partial)
        let other = collector(); try feed(other, [900])
        let otherURL = f.root.appendingPathComponent("other.json")
        try other.persist(at: otherURL, validate: {})
        let bytes = try Data(contentsOf: otherURL)
        try bytes.write(to: url)
        #expect(throws: RuntimeFailure.storageBlocked) { try c.persist(at: url, validate: {}) }
        try Data("broken".utf8).write(to: url)
        #expect(throws: RuntimeFailure.storageBlocked) { try WorkflowUsageCollector.read(at: url) }
    }

    @Test func workflowUsageOverflowAndAbsentCacheFieldRemainDistinct() throws {
        let c = collector(); var params = try usage(100)
        var usage = params["tokenUsage"] as! [String: Any], total = usage["total"] as! [String: Any]
        total.removeValue(forKey: "cacheWriteInputTokens"); usage["total"] = total; params["tokenUsage"] = usage
        c.codexUsage(params); c.confirmTurn("same-turn"); c.codexCompleted(status: "completed")
        #expect(try c.snapshot().report().inputTokens == 100)
        #expect(try c.snapshot().report().cacheWriteInputTokens == nil)
        let claude = WorkflowUsageCollector(attribution: attribution(provider: .claude), scope: .claudeFinal)
        claude.claudeResult(Data(#"{"type":"result","subtype":"success","is_error":false,"session_id":"same-thread","usage":{"input_tokens":9223372036854775807,"cache_read_input_tokens":1,"cache_creation_input_tokens":0,"output_tokens":0}}"#.utf8), sessionID: "same-thread", truncated: false)
        #expect(try claude.snapshot().report().reasons.contains(.malformedUsage))
    }

    @Test func workflowUsageUsesPinnedOracleCases() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("fixtures/workflow/codex-usage-cases.json")
        let fixture = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        for item in try #require(fixture["cases"] as? [[String: Any]]) {
            let id = try #require(item["id"] as? String)
            let c = WorkflowUsageCollector(attribution: attribution(), scope: .codexSessionCumulative)
            c.openSession("fixture-thread", fresh: true, model: nil); c.confirmTurn("fixture-turn")
            for event in try #require(item["input"] as? [[String: Any]]) {
                let params = try #require(event["params"] as? [String: Any])
                if event["method"] as? String == "thread/tokenUsage/updated" { c.codexUsage(params) }
            }
            if id == "cumulative_duplicate" { c.codexCompleted(status: "completed") }
            let report = try c.snapshot().report()
            #expect(report.inputTokens == (id == "cumulative_duplicate" ? 150 : nil))
            if id == "no_final_boundary" { #expect(report.observedInputTokens == 100 && report.coverage == .partial) }
        }
    }

    @Test func workflowUsageTwoProjectsWithSameProviderIDsStaySeparate() async throws {
        let a = try WorkflowUsageFixture(), b = try WorkflowUsageFixture(); defer { a.remove(); b.remove() }
        let scriptA = try a.python(Self.codex), scriptB = try b.python(Self.codex.replacingOccurrences(of: "usage(150)", with: "usage(250)"))
        try await a.runtime.grant([scriptA, scriptB]) {
            let bindingA = try a.binding(scriptA), bindingB = try b.binding(scriptB)
            let da = try await a.reserve(), db = try await b.reserve()
            async let startA = bindingA.start(da), startB = bindingB.start(db)
            _ = try await (startA, startB)
            try await a.wait(bindingA, da); try await b.wait(bindingB, db)
            let ua = try #require(try await bindingA.usage(da)), ub = try #require(try await bindingB.usage(db))
            #expect(ua.inputTokens == 150 && ub.inputTokens == 250)
            #expect(ua.record.sessionID == ub.record.sessionID && ua.record.counterEpoch != ub.record.counterEpoch)
            #expect(ua.record.attribution.dispatch.projectID != ub.record.attribution.dispatch.projectID)
            await #expect(throws: WorkflowStoreError.missing) { try await bindingA.usage(db) }
            await bindingA.shutdown(); await bindingB.shutdown()
            try Data(contentsOf: b.usageURL(db)).write(to: a.usageURL(da))
            let restored = try a.binding(scriptA)
            await #expect(throws: WorkflowAdapterError.invalidBinding) { try await restored.usage(da) }
            await restored.shutdown()
        }
    }

    @Test func workflowClaudeRuntimeFailureStillPersistsReportedUsage() async throws {
        let f = try WorkflowUsageFixture(); defer { f.remove() }
        let script = try f.python(#"""
#!/Library/Developer/CommandLineTools/usr/bin/python3
import json,sys
args=sys.argv[1:]; session=args[args.index('--session-id')+1]
sys.stdin.read()
print(json.dumps({'type':'result','subtype':'error_max_turns','is_error':True,'session_id':session,'usage':{'input_tokens':20,'cache_creation_input_tokens':30,'cache_read_input_tokens':50,'output_tokens':40}}),flush=True)
sys.exit(1)
"""#)
        try await f.runtime.grant([script, URL(fileURLWithPath: "/usr/bin/sandbox-exec")]) {
            let binding = try f.binding(script), dispatch = try await f.reserve(role: .review)
            _ = try await binding.start(dispatch); try await f.wait(binding, dispatch)
            let report = try #require(try await binding.usage(dispatch))
            #expect(report.inputTokens == 100 && report.record.attribution.dispatch.attempt.role == .review)
            await #expect(throws: (any Error).self) { try await binding.reviewResult(dispatch) }
            await binding.shutdown()
            let restored = try f.binding(script)
            #expect(try await restored.usage(dispatch) == report)
            await restored.shutdown()
        }
    }

    @Test func workflowUsageIsBoundAndPersistedByRuntime() async throws {
        let f = try WorkflowUsageFixture(); defer { f.remove() }
        let executable = try f.python(Self.codex)
        try await f.runtime.grant([executable]) {
            let binding = try f.binding(executable), dispatch = try await f.reserve()
            _ = try await binding.start(dispatch)
            let deadline = ContinuousClock.now.advanced(by: .seconds(8))
            var evidence = try await binding.observe(dispatch)
            while evidence.holdsProviderSlot && ContinuousClock.now < deadline {
                try await Task.sleep(for: .milliseconds(10)); evidence = try await binding.observe(dispatch)
            }
            #expect(evidence.decision == .terminationObserved)
            await binding.shutdown()
            #expect(FileManager.default.fileExists(atPath: f.usageURL(dispatch).path))
            let restored = try f.binding(executable)
            let report = try #require(try await restored.usage(dispatch))
            #expect(report.inputTokens == 150 && report.record.attribution.dispatch == dispatch)
            #expect(report.record.sessionID == "same-thread")
            _ = try await restored.start(dispatch)
            #expect(try await restored.usage(dispatch) == report)
            await restored.shutdown()
        }
    }

    func attribution(provider: WorkflowProvider = .codex) -> WorkflowUsageAttribution {
        let stepID = UUID(), attemptID = UUID(), commandID = UUID(), workflowID = UUID(), planID = UUID()
        let attempt = WorkflowAttempt(id: attemptID, stepID: stepID, planID: planID, commandID: commandID, provider: provider, role: provider == .codex ? .implementation : .review)
        let reservation = WorkflowReservation(attemptID: attemptID, inputArtifactIDs: [], scheduledAt: Date(), deadline: Date().addingTimeInterval(10), ordinal: 1)
        let dispatch = WorkflowDispatch(workflowID: workflowID, projectID: UUID(), planDigest: String(repeating: "a", count: 64), attempt: attempt, reservation: reservation)
        return .init(dispatch: dispatch, storageID: UUID(), serviceEpoch: UUID(), runtime: .init(workspaceID: UUID(), runID: UUID(), generation: UUID()), bindingDigest: String(repeating: "b", count: 64))
    }
    func collector(fresh: Bool = true) -> WorkflowUsageCollector {
        let value = WorkflowUsageCollector(attribution: attribution(), scope: .codexSessionCumulative)
        value.openSession("same-thread", fresh: fresh, model: "synthetic-model")
        return value
    }
    func feed(_ c: WorkflowUsageCollector, _ values: [Int]) throws { for value in values { c.codexUsage(try usage(value)) } }
    func usage(_ input: Int) throws -> [String: Any] {
        let counts = ["inputTokens": input, "cachedInputTokens": 40, "cacheWriteInputTokens": 0,
                      "outputTokens": 20, "reasoningOutputTokens": 5, "totalTokens": input + 20]
        return ["threadId": "same-thread", "turnId": "same-turn", "tokenUsage": ["total": counts, "last": counts, "modelContextWindow": 128000]]
    }

    static let codex = #"""
#!/Library/Developer/CommandLineTools/usr/bin/python3
import json,sys
def send(x): print(json.dumps(x),flush=True)
def usage(n):
 v={'inputTokens':n,'cachedInputTokens':40,'cacheWriteInputTokens':0,'outputTokens':20,'reasoningOutputTokens':5,'totalTokens':n+20}
 send({'method':'thread/tokenUsage/updated','params':{'threadId':'same-thread','turnId':'same-turn','tokenUsage':{'total':v,'last':v,'modelContextWindow':128000}}})
for line in sys.stdin:
 m=json.loads(line); method=m.get('method'); ident=m.get('id')
 if method=='initialize': send({'id':ident,'result':{}})
 elif method=='account/read': send({'id':ident,'result':{'account':{'type':'chatgpt'}}})
 elif method=='thread/start': send({'id':ident,'result':{'thread':{'id':'same-thread','turns':[]},'model':'synthetic-model'}})
 elif method=='turn/start':
  send({'method':'turn/started','params':{'threadId':'same-thread','turn':{'id':'same-turn'}}})
  send({'id':ident,'result':{'turn':{'id':'same-turn'}}})
  usage(100); usage(100); usage(150)
  send({'method':'turn/completed','params':{'threadId':'same-thread','turn':{'id':'same-turn','status':'completed'}}})
"""#
}

final class WorkflowUsageFixture: @unchecked Sendable {
    let scheduling: WorkflowSchedulingFixture
    let runtime: RuntimeFixture
    init() throws { scheduling = try .init(); runtime = try .init() }
    func remove() { scheduling.remove(); runtime.remove() }
    func python(_ text: String) throws -> URL {
        let url = runtime.root.appendingPathComponent("usage-provider.py")
        try Data(text.utf8).write(to: url)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.path)
        return url
    }
    func reserve(role: WorkflowRole = .implementation, project: WorkflowProject? = nil) async throws -> WorkflowDispatch {
        let coordinator = try WorkflowCoordinator(store: scheduling.store, driver: WorkflowSyntheticDriver())
        _ = try await scheduling.activate(coordinator, steps: [scheduling.step(role: role)], project: project)
        let dispatch = try #require(try scheduling.store.reserveNext(now: scheduling.now))
        try scheduling.store.markSubmissionStarted(dispatch.attempt.commandID, expectedRevision: 0)
        return dispatch
    }
    func binding(_ executable: URL, modelRequest: [String: String]? = nil, cliVersionEvidence: WorkflowCLIVersionEvidence? = nil,
                 fault: @escaping @Sendable (WorkflowRuntimeCheckpoint) throws -> Void = { _ in }) throws -> WorkflowRuntimeBinding {
        try .init(store: scheduling.store, launch: { [self] dispatch in
            let project = try scheduling.store.project(dispatch.projectID)
            let workflow = try scheduling.store.loadWorkflow(dispatch.workflowID)
            var registration = try WorkflowRegistration(project: project, provider: dispatch.attempt.provider,
                role: dispatch.attempt.role, directory: runtime.root, executable: executable, launcher: runtime.launcher,
                cliVersionEvidence: cliVersionEvidence)
            if let modelRequest {
                var json = try #require(JSONSerialization.jsonObject(with: WorkflowDigest.encode(registration)) as? [String: Any])
                json["modelRequest"] = modelRequest
                registration = try JSONDecoder().decode(WorkflowRegistration.self, from: JSONSerialization.data(withJSONObject: json))
            }
            let plan = try #require(workflow.plans.first(where: { $0.id == dispatch.attempt.planID }))
            let input = WorkflowContextInput(id: "plan", projectID: project.id,
                text: String(decoding: try WorkflowDigest.encode(plan), as: UTF8.self))
            let context = try WorkflowContextPacket(projectID: project.id, workflowID: workflow.id,
                attemptID: dispatch.attempt.id, role: dispatch.attempt.role, planDigest: dispatch.planDigest,
                goal: workflow.goal, instructionVersion: 1, testConfigurationVersion: 1,
                instructions: [.init(id: "required", version: 1, text: "Synthetic usage")], artifacts: [],
                requirements: [.init(input: input, kind: .plan, required: true)], inputs: [input])
            if dispatch.attempt.role == .review {
                return try WorkflowClaudeReviewer.launch(registration: registration, context: context,
                    binding: .init(planHash: dispatch.planDigest, baseOID: String(repeating: "b", count: 40),
                        instructionVersion: 1, testConfigurationVersion: 1, manifestDigest: context.manifest.digest))
            }
            return try WorkflowCodexAdapter.launch(registration: registration, context: context)
        }, fault: fault)
    }
    func usageURL(_ dispatch: WorkflowDispatch) -> URL {
        scheduling.store.directory.appendingPathComponent("runtimes/\(dispatch.attempt.id)/usage.json")
    }
    func wait(_ binding: WorkflowRuntimeBinding, _ dispatch: WorkflowDispatch) async throws {
        let deadline = ContinuousClock.now.advanced(by: .seconds(8))
        while try await binding.observe(dispatch).holdsProviderSlot && ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(try await binding.observe(dispatch).decision == .terminationObserved)
    }
}
