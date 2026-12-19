import Foundation
import PlocCore
import Testing
@testable import PlocRuntime

struct WorkflowRetrospectiveRuntimeTests {
    @Test(arguments: [false, true], [false, true])
    func retrospectiveRuntimeReopensCitedDraftAndOriginalUsageWithoutReplay(retry: Bool, selected: Bool) async throws {
        let f = try RuntimeFixture(); defer { f.remove() }
        let store = try WorkflowStore.open(storageDirectory: f.root.appendingPathComponent("store")); defer { store.close() }
        let project = WorkflowProject(repositoryIdentity: f.root.path, targetRef: "refs/heads/main", isSynthetic: true)
        let workflow = WorkflowRecord(projectID: project.id, goal: "합성 Codex 회고")
        try store.saveProject(project); try store.createWorkflow(workflow)
        let source = try store.retrospectiveSource(workflow.id)
        let record = try store.saveRetrospective(WorkflowRetrospectiveService.collect(.init(workflowID: workflow.id, expectedRevision: workflow.revision), source: source,
            detail: .init(workflow: workflow, usage: nil, recoveries: [], reviews: [], requests: [], issues: [], sampledAt: Date())), source: source)
        let script = retry ? Self.codex.replacingOccurrences(of: "  send({'method':'turn/started'", with: "  if not req.get('retryOf'): draft['observations'][0]['citations'][0]['quote']='invented-quote'\n  send({'method':'turn/started'") : Self.codex
        let executable = try planningScript(script, name: "retrospective.py", root: f.root)
        let registration = try WorkflowRegistration(project: project, provider: .codex, role: .retrospective, directory: f.root, executable: executable, launcher: f.launcher)
        let runtime = WorkflowRetrospectiveRuntime(directory: f.root.appendingPathComponent("calls"), registrations: [registration])
        let generator = WorkflowRetrospectiveGenerator(store: store, provider: runtime)
        let selectedIDs = selected ? [record.evidence[0].id] : nil
        var request = try WorkflowRetrospectiveDraftRequest(record: record, selectedEvidenceIDs: selectedIDs)
        if retry {
            let firstRequest = request
            let failed = try await f.grant([executable, URL(fileURLWithPath: "/usr/bin/sandbox-exec")]) { try await generator.generate(firstRequest) }
            #expect(failed.resolution?.outcome == .failed)
            request = try .init(record: record, retryOf: failed.id, selectedEvidenceIDs: selectedIDs)
        }
        let call = try await f.grant([executable, URL(fileURLWithPath: "/usr/bin/sandbox-exec")]) { try await generator.generate(request) }
        #expect(call.resolution?.outcome == .completed)
        let invocation = try await generator.invocation(call.id)
        let original = try #require(try await runtime.retrospectiveUsage(invocation))
        #expect(original.inputTokens == 120 && original.coverage == .complete)
        #expect(original.record.attribution.dispatch.attempt.role == .retrospective)
        await generator.close()
        let restored = WorkflowRetrospectiveRuntime(directory: f.root.appendingPathComponent("calls"), registrations: [registration])
        let reopened = WorkflowRetrospectiveGenerator(store: store, provider: restored)
        #expect(try await restored.observe(invocation).draft == call.resolution?.draft)
        #expect(try await restored.retrospectiveUsage(invocation) == original)
        #expect(try await reopened.generate(request) == call)
        if selected {
            let changed = try WorkflowRetrospectiveDraftRequest(id: request.id, record: record, retryOf: request.retryOf,
                selectedEvidenceIDs: record.evidence.map(\.id).sorted())
            await #expect(throws: WorkflowError.conflict) { try await reopened.generate(changed) }
            #expect(original.record.configurationEvidence?.instructionVersion == 2)
        }
        let usage = try await WorkflowUsageMeasurement(store: store, reader: RetrospectiveUnusedUsage(), retrospectiveReader: reopened).summary(workflowID: workflow.id)
        #expect(usage.retrospectiveCalls.count == (retry ? 2 : 1))
        #expect(usage.providers.first { $0.provider == .codex }?.inputTokens == (retry ? 240 : 120))
        #expect(!usage.isFinal)
        for mode in ["same", "bounds", "instructions", "missing", "legacy"] {
            let configuration = try WorkflowStudyConfiguration(providers: [WorkflowRole.planning, .implementation, .review, .retrospective].map {
                .init(role: $0, provider: $0 == .review ? .claude : .codex, requestedModel: "synthetic-model", effort: "high",
                    cliVersion: "synthetic-v1", executableDigest: registration.executableDigest)
            }, policy: workflow.policy, instructionVersion: 1, instructionsDigest: WorkflowDigest.hash(Data("project instruction".utf8)),
                reviewCheckpoints: [.plan, .candidate], cacheState: .unobserved,
                executionBounds: mode == "missing" ? nil : .init(planningCallTimeoutSeconds: 600,
                    retrospectiveCallTimeoutSeconds: mode == "bounds" ? 300 : 600),
                retrospectiveInstructions: mode == "missing" ? nil : mode == "instructions" ?
                    .init(version: 2, digest: WorkflowDigest.hash(Data("different contract".utf8))) :
                    selected && mode != "legacy" ? .init(version: 2, digest: WorkflowDigest.hash(WorkflowDigest.encode(WorkflowRetrospectiveCall.selectedContextInstructions))) : .retrospective())
            let assignment = WorkflowStudyAssignment(blockID: UUID(), workflowID: workflow.id, projectID: project.id,
                baseOID: String(repeating: "a", count: 40), requirements: ["test"], rubricVersion: 1, checks: [], configuration: configuration)
            let audit = try WorkflowStudyConfigurationAudit.inspect(assignment: assignment,
                source: store.measurementStudySource(workflow.id), summary: usage)
            #expect(audit.hasMismatch == (["bounds", "instructions"].contains(mode) || (selected && mode == "legacy")))
            #expect(audit.findings.contains { $0.issue == .callBoundsMismatch } == (mode == "bounds"))
            #expect(audit.findings.contains { $0.issue == .instructionsMismatch } == (mode == "instructions" || (selected && mode == "legacy")))
            #expect(audit.findings.contains { $0.issue == .retrospectiveInstructionDeclarationMissing } == (mode == "missing"))
            #expect(audit.findings.contains { $0.issue == .callLimitDeclarationMissing } == (mode == "missing"))
            #expect(audit.findings.contains { $0.issue == .effectiveEffortUnobserved })
            #expect(audit.findings.contains { $0.issue == .executionLimitsUnverified })
        }
        #expect(try store.loadWorkflow(workflow.id) == workflow)
        #expect(!FileManager.default.fileExists(atPath: f.root.appendingPathComponent("forbidden").path))
        await reopened.close()
    }
    @Test(arguments: ["invalid-citation", "missing-usage", "after-completion", "before-submission"])
    func retrospectiveRuntimeRetainsFailuresAndRecoversWithoutResubmission(mode: String) async throws {
        let f = try RuntimeFixture(); defer { f.remove() }
        let project = WorkflowProject(repositoryIdentity: f.root.path, targetRef: "refs/heads/main", isSynthetic: true)
        let evidence = try WorkflowRetrospectiveEvidence(id: "result:1", kind: .result, sourceIDs: ["result:1"], title: "실패", value: ["state": "failed"])
        let record = WorkflowRetrospectiveRecord(capture: .init(workflowID: UUID(), expectedRevision: 0), projectID: project.id,
            goal: "합성 회고", workflowState: .failed, capturedAt: Date(), sourceDigest: WorkflowDigest.hash(Data("source".utf8)), evidence: [evidence], issues: [])
        let call = WorkflowRetrospectiveCall(request: try .init(record: record), workflowID: record.capture.workflowID, projectID: project.id, startedAt: Date())
        let invocation = try WorkflowRetrospectiveInvocation(call: call, record: record)
        var script = Self.codex
        if mode == "invalid-citation" { script = script.replacingOccurrences(of: "item['digest']", with: "'0'*64") }
        if mode == "missing-usage" { script = script.components(separatedBy: "\n").filter { !$0.contains("thread/tokenUsage/updated") }.joined(separator: "\n") }
        let executable = try planningScript(script, name: "retrospective.py", root: f.root)
        let registration = try WorkflowRegistration(project: project, provider: .codex, role: .retrospective, directory: f.root, executable: executable, launcher: f.launcher)
        let runtime = WorkflowRetrospectiveRuntime(directory: f.root.appendingPathComponent("calls"), registrations: [registration], checkpoint: {
            if (mode == "after-completion" && $0 == .afterCompletion) || (mode == "before-submission" && $0 == .beforeSubmission) { throw WorkflowError.conflict }
        })
        try await f.grant([executable, URL(fileURLWithPath: "/usr/bin/sandbox-exec")]) {
            if mode == "missing-usage" { try await runtime.run(invocation) }
            else { await #expect(throws: (any Error).self) { try await runtime.run(invocation) } }
        }
        await runtime.close()
        let restored = WorkflowRetrospectiveRuntime(directory: f.root.appendingPathComponent("calls"), registrations: [registration])
        let observed = try await restored.observe(invocation)
        #expect(observed.status == (mode == "invalid-citation" ? .failed : mode == "before-submission" ? .notAccepted : .completed))
        if mode == "missing-usage" {
            let report = try #require(try await restored.retrospectiveUsage(invocation))
            #expect(report.inputTokens == nil && report.coverage == .unknown)
        }
        await #expect(throws: WorkflowError.conflict) { try await restored.run(invocation) }
        await restored.close()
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
  send({'id':ident,'result':{'thread':{'id':'synthetic-retrospective','turns':[]},'sandbox':{'type':'readOnly'},'approvalPolicy':'never'}})
 elif method=='turn/start':
  try: open('forbidden','w')
  except PermissionError: pass
  else: raise RuntimeError('write allowed')
  packet=json.loads(p['input'][0]['text']); assert packet['manifest']['role']=='retrospective'
  inputs={v['id']:json.loads(v['text']) for v in packet['inputs']}
  req=inputs['retrospective-request']; record=inputs['retrospective-evidence']; item=record['evidence'][0]
  draft={'requestID':req['id'],'recordDigest':req['recordDigest'],'observations':[{'id':'o1','text':'수집 당시 상태를 관찰했다.','citations':[{'evidenceID':item['id'],'digest':item['digest'],'quote':item['body'][:20]}]}],'hypotheses':[{'id':'h1','text':'원인은 추가 확인이 필요하다.','observationIDs':['o1']}],'limitations':['합성 응답이며 실제 원인을 확정하지 않는다.']}
  if 'selectedEvidenceIDs' in req:
   assert packet['manifest']['instructionVersion']==2
   assert record['recordDigest']==req['recordDigest']
   assert set(req['selectedEvidenceIDs'])=={v['id'] for v in record['evidence']}
   assert not set(req['selectedEvidenceIDs']).intersection(record['omittedEvidenceIDs'])
   assert len(record['evidence'])+len(record['omittedEvidenceIDs'])==record['totalEvidenceCount']
   draft['limitations'].append(record['coverageNotice'])
  send({'method':'turn/started','params':{'threadId':'synthetic-retrospective','turn':{'id':'turn-1'}}})
  send({'id':ident,'result':{'turn':{'id':'turn-1'}}})
  send({'method':'item/agentMessage/delta','params':{'threadId':'synthetic-retrospective','turnId':'turn-1','delta':json.dumps(draft)}})
  counts={'inputTokens':120,'cachedInputTokens':20,'outputTokens':10,'reasoningOutputTokens':0,'totalTokens':130}
  send({'method':'thread/tokenUsage/updated','params':{'threadId':'synthetic-retrospective','turnId':'turn-1','tokenUsage':{'total':counts,'last':counts}}})
  send({'method':'turn/completed','params':{'threadId':'synthetic-retrospective','turn':{'id':'turn-1','status':'completed'}}})
"""#
}
private struct RetrospectiveUnusedUsage: WorkflowUsageReader {
    func usage(_ dispatch: WorkflowDispatch) async throws -> WorkflowUsageReport? { throw WorkflowError.invalidReference }
}
