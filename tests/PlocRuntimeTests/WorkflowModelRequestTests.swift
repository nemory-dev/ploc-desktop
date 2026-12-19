import Foundation
import PlocCore
import Testing
@testable import PlocRuntime

@Suite(.serialized) struct WorkflowModelRequestTests {
    @Test func codexReceivesPinnedRequestAndRetainsItAfterReopen() async throws {
        let f = try WorkflowUsageFixture(); defer { f.remove() }
        let script = try f.python(WorkflowUsageTests.codex.replacingOccurrences(of: "  usage(100); usage(100); usage(150)", with: """
          p=m['params']
          usage(150 if p.get('model')=='synthetic-pinned-model' and p.get('effort')=='high' else 50)
        """))
        try await f.runtime.grant([script]) {
            let binding = try f.binding(script, modelRequest: ["model": "synthetic-pinned-model", "effort": "high"])
            let dispatch = try await f.reserve()
            _ = try await binding.start(dispatch); try await f.wait(binding, dispatch)
            let report = try #require(try await binding.usage(dispatch))
            #expect(report.inputTokens == 150)
            let json = try #require(JSONSerialization.jsonObject(with: WorkflowDigest.encode(report.record)) as? [String: Any])
            let request = try #require(json["modelRequest"] as? [String: String])
            #expect(request == ["model": "synthetic-pinned-model", "effort": "high"])
            #expect(report.record.reportedModel == "synthetic-model" && report.record.effectiveModel == nil)
            await binding.shutdown()
            // Reopening must use the original binding, not the caller's new selection.
            let reopened = try f.binding(script, modelRequest: ["model": "different", "effort": "low"])
            #expect(try await reopened.usage(dispatch) == report)
            await reopened.shutdown()
        }
    }

    @Test func claudeReceivesPinnedArgumentsAndRecordsSentPrompt() async throws {
        let f = try WorkflowUsageFixture(); defer { f.remove() }
        let script = try f.python(Self.claude)
        try await f.runtime.grant([script, URL(fileURLWithPath: "/usr/bin/sandbox-exec")]) {
            let binding = try f.binding(script, modelRequest: ["model": "synthetic-pinned-model", "effort": "high"])
            let dispatch = try await f.reserve(role: .review)
            _ = try await binding.start(dispatch); try await f.wait(binding, dispatch)
            let report = try #require(try await binding.usage(dispatch))
            #expect(report.inputTokens == 150)
            #expect(report.record.modelRequest == .init(model: "synthetic-pinned-model", effort: "high"))
            #expect(report.record.effectiveModel == "synthetic-effective-model")
            #expect(try await binding.reviewResult(dispatch)?.result.verdict == .accept)
            await binding.shutdown()
            let reopened = try f.binding(script)
            #expect(try await reopened.usage(dispatch) == report)
            await reopened.shutdown()
        }
    }

    @Test(arguments: [false, true])
    func rejectedRequestRetainsOnlySettingsActuallySent(rejectTurn: Bool) async throws {
        let f = try WorkflowUsageFixture(); defer { f.remove() }
        let response = "send({'id':ident,'error':{'code':-32602,'message':'synthetic rejection'}})"
        let body = rejectTurn ? WorkflowUsageTests.codex.replacingOccurrences(
            of: "  send({'id':ident,'result':{'turn':{'id':'same-turn'}}})", with: "  " + response) :
            WorkflowUsageTests.codex.replacingOccurrences(of: "send({'id':ident,'result':{'account':{'type':'chatgpt'}}})", with: response)
        let script = try f.python(body)
        try await f.runtime.grant([script]) {
            let binding = try f.binding(script, modelRequest: ["model": "synthetic-pinned-model", "effort": "high"])
            let dispatch = try await f.reserve()
            _ = try await binding.start(dispatch); try await f.wait(binding, dispatch)
            let report = try #require(try await binding.usage(dispatch))
            #expect((report.record.modelRequest != nil) == rejectTurn)
            #expect(report.record.effectiveModel == nil)
            await binding.shutdown()
        }
    }

    @Test func requestAuditComparesObservedSettingsWithoutPromotingEffectiveModel() async throws {
        let f = try WorkflowUsageFixture(); defer { f.remove() }
        let script = try f.python(WorkflowUsageTests.codex)
        try await f.runtime.grant([script]) {
            let binding = try f.binding(script, modelRequest: ["model": "synthetic-pinned-model", "effort": "high"])
            let dispatch = try await f.reserve()
            _ = try await binding.start(dispatch); try await f.wait(binding, dispatch)
            let source = try f.scheduling.store.measurementStudySource(dispatch.workflowID)
            let summary = try await WorkflowUsageMeasurement(store: f.scheduling.store, reader: binding).summary(workflowID: dispatch.workflowID)
            let evidence = try #require(summary.attempts.first?.report?.record.configurationEvidence)
            for mode in ["same", "model", "effort"] {
                let configuration = WorkflowStudyConfiguration(providers: [WorkflowRole.planning, .implementation, .review, .retrospective].map {
                    .init(role: $0, provider: $0 == .review ? .claude : .codex,
                        requestedModel: mode == "model" ? "different" : "synthetic-pinned-model", effort: mode == "effort" ? "low" : "high",
                        cliVersion: "synthetic-v1", executableDigest: evidence.executableDigest)
                }, policy: source.workflow.policy, instructionVersion: evidence.instructionVersion, instructionsDigest: evidence.instructionsDigest,
                    reviewCheckpoints: [.plan, .candidate], cacheState: .unobserved)
                let assignment = WorkflowStudyAssignment(blockID: UUID(), workflowID: dispatch.workflowID, projectID: dispatch.projectID,
                    baseOID: String(repeating: "a", count: 40), requirements: ["test"], rubricVersion: 1, checks: [], configuration: configuration)
                let audit = try WorkflowStudyConfigurationAudit.inspect(assignment: assignment, source: source, summary: summary)
                #expect(audit.hasMismatch == (mode != "same"))
                #expect(!audit.findings.contains { [.requestedModelUnobserved, .effortUnobserved].contains($0.issue) })
                #expect(audit.findings.contains { $0.issue == .cliVersionUnobserved })
                #expect(audit.findings.contains { $0.issue == .effectiveModelUnobserved })
                #expect(audit.findings.contains { $0.issue.rawValue == "requestedModelMismatch" } == (mode == "model"))
                #expect(audit.findings.contains { $0.issue.rawValue == "effortMismatch" } == (mode == "effort"))
            }
            await binding.shutdown()
        }
    }

    @Test(arguments: ["model", "effort"])
    func rewrittenUsageHashCannotSubstituteOriginalRequest(field: String) async throws {
        let f = try WorkflowUsageFixture(); defer { f.remove() }
        let script = try f.python(WorkflowUsageTests.codex)
        try await f.runtime.grant([script]) {
            let binding = try f.binding(script, modelRequest: ["model": "synthetic-pinned-model", "effort": "high"])
            let dispatch = try await f.reserve()
            _ = try await binding.start(dispatch); try await f.wait(binding, dispatch)
            let record = try #require(try await binding.usage(dispatch)).record
            await binding.shutdown()
            var json = try #require(JSONSerialization.jsonObject(with: WorkflowDigest.encode(record)) as? [String: Any])
            var request = try #require(json["modelRequest"] as? [String: String])
            request[field] = field == "model" ? "foreign-model" : "low"
            json["modelRequest"] = request
            let changed = try JSONDecoder().decode(WorkflowUsageRecord.self, from: JSONSerialization.data(withJSONObject: json))
            struct Envelope: Codable { let record: WorkflowUsageRecord; let digest: String }
            try RuntimeStoragePolicy.write(Envelope(record: changed, digest: WorkflowDigest.hash(WorkflowDigest.encode(changed))), at: f.usageURL(dispatch))
            let reopened = try f.binding(script)
            await #expect(throws: WorkflowAdapterError.invalidBinding) { try await reopened.usage(dispatch) }
            await reopened.shutdown()
        }
    }

    @Test func legacyRegistrationAndUsagePreserveEncodingAndDoNotBackfillRequests() throws {
        let f = try RuntimeFixture(); defer { f.remove() }
        let script = try f.script("exit 0\n")
        let registration = try WorkflowRegistration(project: .init(repositoryIdentity: "synthetic", targetRef: "refs/heads/main", isSynthetic: true),
            provider: .codex, role: .implementation, directory: f.root, executable: script, launcher: f.launcher)
        let encoded = try WorkflowDigest.encode(registration)
        var json = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        #expect(json["modelRequest"] == nil)
        json.removeValue(forKey: "modelRequest")
        let legacy = try JSONSerialization.data(withJSONObject: json, options: [.sortedKeys, .withoutEscapingSlashes])
        let decoded = try JSONDecoder().decode(WorkflowRegistration.self, from: legacy)
        #expect(try WorkflowDigest.encode(decoded) == encoded)
        let usage = WorkflowUsageTests().collector().snapshot()
        let bytes = try WorkflowDigest.encode(usage)
        #expect(!String(decoding: bytes, as: UTF8.self).contains("modelRequest"))
        #expect(try WorkflowDigest.encode(JSONDecoder().decode(WorkflowUsageRecord.self, from: bytes)) == bytes)
    }

    @Test func malformedSettingsFailBeforeProviderLaunch() async throws {
        for request in [["model": "--version", "effort": "high"], ["model": "model\n", "effort": "high"],
                        ["model": "", "effort": "high"], ["model": String(repeating: "x", count: 257), "effort": "high"],
                        ["model": "synthetic", "effort": "default"], ["model": "synthetic", "effort": "max"]] {
            let f = try WorkflowUsageFixture(); defer { f.remove() }
            let script = try f.runtime.script("touch marker\n")
            let binding = try f.binding(script, modelRequest: request), dispatch = try await f.reserve()
            await #expect(throws: WorkflowAdapterError.invalidBinding) { try await binding.start(dispatch) }
            #expect(!f.runtime.markerExists)
            await binding.shutdown()
        }
        #expect(throws: WorkflowAdapterError.invalidBinding) { try WorkflowModelRequest(model: "synthetic", effort: "minimal").validate(provider: .claude) }
    }

    static let claude = #"""
#!/Library/Developer/CommandLineTools/usr/bin/python3
import json,sys
args=sys.argv[1:]
def option(name): return args[args.index(name)+1] if name in args else None
request=json.loads(sys.stdin.read())
correct=option('--model')=='synthetic-pinned-model' and option('--effort')=='high'
print(json.dumps({'type':'result','subtype':'success','is_error':False,'session_id':option('--session-id'),
 'model':'synthetic-effective-model','permission_denials':[],
 'usage':{'input_tokens':150 if correct else 50,'cache_creation_input_tokens':0,'cache_read_input_tokens':0,'output_tokens':5},
 'structured_output':{'schemaVersion':1,'binding':request['reviewBinding'],'coverage':{'complete':True,'omissions':[]},'findings':[],'verdict':'accept'}}),flush=True)
"""#
}
