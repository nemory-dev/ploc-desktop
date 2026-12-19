import Foundation
import PlocCore
import PlocRuntimeProtocol
import Testing
@testable import PlocRuntime

@Suite(.serialized) struct WorkflowConfigurationEvidenceTests {
    @Test func runtimeRetainsOriginalExecutableAndContextConditionsAcrossReopen() async throws {
        let f = try WorkflowUsageFixture(); defer { f.remove() }
        let script = try f.python(WorkflowUsageTests.codex)
        try await f.runtime.grant([script]) {
            let binding = try f.binding(script), dispatch = try await f.reserve()
            _ = try await binding.start(dispatch); try await f.wait(binding, dispatch)
            let report = try #require(try await binding.usage(dispatch))
            let json = try #require(JSONSerialization.jsonObject(with: WorkflowDigest.encode(report.record)) as? [String: Any])
            let evidence = try #require(json["configurationEvidence"] as? [String: Any])
            let executableDigest = WorkflowDigest.hash(try Data(contentsOf: script))
            let instructionsDigest = WorkflowDigest.hash(try WorkflowDigest.encode([
                WorkflowContextInstruction(id: "required", version: 1, text: "Synthetic usage")
            ]))
            #expect(evidence["executableDigest"] as? String == executableDigest)
            #expect(evidence["instructionVersion"] as? Int == 1)
            #expect(evidence["instructionsDigest"] as? String == instructionsDigest)
            #expect(report.record.reportedModel == "synthetic-model" && report.record.effectiveModel == nil)
            await binding.shutdown()
            let reopened = try f.binding(script)
            #expect(try await reopened.usage(dispatch) == report)
            await reopened.shutdown()
        }
    }

    @Test func legacyUsageEncodingAndDigestAreUnchanged() throws {
        let collector = WorkflowUsageTests().collector()
        let record = collector.snapshot(), encoded = try WorkflowDigest.encode(record)
        var json = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        #expect(json["configurationEvidence"] == nil)
        json.removeValue(forKey: "configurationEvidence")
        let legacy = try JSONSerialization.data(withJSONObject: json, options: [.sortedKeys, .withoutEscapingSlashes])
        let decoded = try JSONDecoder().decode(WorkflowUsageRecord.self, from: legacy)
        #expect(try WorkflowDigest.encode(decoded) == encoded)
        #expect(decoded.configurationEvidence == nil)
    }

    @Test(arguments: ["executableDigest", "contextManifestDigest", "instructionsDigest", "instructionVersion", "reviewCheckpoint", "instructionScope", "callBounds"])
    func rewrittenEnvelopeHashDoesNotAuthorizeDifferentExecutionConditions(field: String) async throws {
        let f = try WorkflowUsageFixture(); defer { f.remove() }
        let script = try f.python(WorkflowUsageTests.codex)
        try await f.runtime.grant([script]) {
            let binding = try f.binding(script), dispatch = try await f.reserve()
            _ = try await binding.start(dispatch); try await f.wait(binding, dispatch)
            let original = try #require(try await binding.usage(dispatch))
            await binding.shutdown()
            var object = try #require(JSONSerialization.jsonObject(with: WorkflowDigest.encode(original.record)) as? [String: Any])
            var evidence = try #require(object["configurationEvidence"] as? [String: Any])
            switch field {
            case "instructionVersion": evidence[field] = 2
            case "reviewCheckpoint": evidence[field] = "plan"
            case "instructionScope": evidence[field] = "retrospectiveContract"
            case "callBounds":
                var bounds = try #require(evidence[field] as? [String: Any])
                bounds["deadline"] = try #require(bounds["deadline"] as? Double) + 60
                evidence[field] = bounds
            default: evidence[field] = WorkflowDigest.hash(Data("different evidence".utf8))
            }
            object["configurationEvidence"] = evidence
            let changed = try JSONDecoder().decode(WorkflowUsageRecord.self, from: JSONSerialization.data(withJSONObject: object))
            struct Envelope: Codable { let record: WorkflowUsageRecord; let digest: String }
            try RuntimeStoragePolicy.write(Envelope(record: changed, digest: WorkflowDigest.hash(WorkflowDigest.encode(changed))), at: f.usageURL(dispatch))
            let reopened = try f.binding(script)
            await #expect(throws: (any Error).self) { try await reopened.usage(dispatch) }
            await reopened.shutdown()
        }
    }

    @Test func configurationAuditSeparatesObservedMismatchFromUnknownAndPreservesUsage() async throws {
        let f = try WorkflowUsageFixture(); defer { f.remove() }
        let script = try f.python(WorkflowUsageTests.codex)
        try await f.runtime.grant([script]) {
            let binding = try f.binding(script), dispatch = try await f.reserve()
            _ = try await binding.start(dispatch); try await f.wait(binding, dispatch)
            let source = try f.scheduling.store.measurementStudySource(dispatch.workflowID)
            let summary = try await WorkflowUsageMeasurement(store: f.scheduling.store, reader: binding).summary(workflowID: dispatch.workflowID)
            let evidence = try #require(summary.attempts.first?.report?.record.configurationEvidence)
            for mode in ["same", "executable", "instructions", "policy"] {
                let configuration = WorkflowStudyConfiguration(providers: [WorkflowRole.planning, .implementation, .review, .retrospective].map {
                    .init(role: $0, provider: $0 == .review ? .claude : .codex, requestedModel: "synthetic-model", effort: "high",
                        cliVersion: "synthetic-v1", executableDigest: mode == "executable" ? WorkflowDigest.hash(Data()) : evidence.executableDigest)
                }, policy: mode == "policy" ? .init(maxRetries: 0) : source.workflow.policy, instructionVersion: evidence.instructionVersion,
                    instructionsDigest: mode == "instructions" ? WorkflowDigest.hash(Data()) : evidence.instructionsDigest,
                    reviewCheckpoints: [.plan, .candidate], cacheState: .unobserved)
                let assignment = WorkflowStudyAssignment(blockID: UUID(), workflowID: dispatch.workflowID, projectID: dispatch.projectID,
                    baseOID: String(repeating: "a", count: 40), requirements: ["test"], rubricVersion: 1, checks: [], configuration: configuration)
                let audit = try WorkflowStudyConfigurationAudit.inspect(assignment: assignment, source: source, summary: summary)
                #expect(audit.hasMismatch == (mode != "same"))
                #expect(audit.calls.count == 1 && audit.calls[0].reportedModel == "synthetic-model" && audit.calls[0].effectiveModel == nil)
                for issue in [WorkflowConfigurationIssue.requestedModelUnobserved, .effortUnobserved, .cliVersionUnobserved, .effectiveModelUnobserved] {
                    #expect(audit.findings.contains { $0.callID == dispatch.attempt.id && $0.issue == issue })
                }
                #expect(audit.findings.contains { $0.issue == .reviewCheckpointUnobserved && $0.checkpoint == .plan })
                #expect(audit.findings.contains { $0.issue == .reviewCheckpointUnobserved && $0.checkpoint == .candidate })
            }
            #expect(summary.providers.first { $0.provider == .codex }?.inputTokens == 150)
            #expect(try f.scheduling.store.measurementStudySource(dispatch.workflowID) == source)
            await binding.shutdown()
        }
    }

    @Test func legacyClaudeModelMismatchDoesNotDisappearWithMissingBindingConditions() async throws {
        let f = try WorkflowUsageFixture(); defer { f.remove() }
        let dispatch = try await f.reserve(role: .review)
        let collector = WorkflowUsageCollector(attribution: .init(dispatch: dispatch, storageID: UUID(), serviceEpoch: UUID(),
            runtime: .init(workspaceID: UUID(), runID: UUID(), generation: UUID()), bindingDigest: WorkflowDigest.hash(Data())), scope: .claudeFinal)
        collector.claudeResult(Data(#"{"type":"result","subtype":"success","is_error":false,"session_id":"synthetic-session","model":"different-effective-model","usage":{"input_tokens":10,"output_tokens":1,"cache_read_input_tokens":0,"cache_creation_input_tokens":0}}"#.utf8),
            sessionID: "synthetic-session", truncated: false)
        let reader = ConfigurationReportReader(report: try collector.snapshot().report())
        let source = try f.scheduling.store.measurementStudySource(dispatch.workflowID)
        let summary = try await WorkflowUsageMeasurement(store: f.scheduling.store, reader: reader).summary(workflowID: dispatch.workflowID)
        let configuration = WorkflowStudyConfiguration(providers: [WorkflowRole.planning, .implementation, .review, .retrospective].map {
            .init(role: $0, provider: $0 == .review ? .claude : .codex, requestedModel: "declared-model", effort: "high", cliVersion: "v1",
                executableDigest: WorkflowDigest.hash(Data()))
        }, policy: source.workflow.policy, instructionVersion: 1, instructionsDigest: WorkflowDigest.hash(Data()),
            reviewCheckpoints: [.plan, .candidate], cacheState: .unobserved)
        let assignment = WorkflowStudyAssignment(blockID: UUID(), workflowID: dispatch.workflowID, projectID: dispatch.projectID,
            baseOID: String(repeating: "a", count: 40), requirements: ["test"], rubricVersion: 1, checks: [], configuration: configuration)
        let audit = try WorkflowStudyConfigurationAudit.inspect(assignment: assignment, source: source, summary: summary)
        #expect(audit.hasMismatch)
        #expect(audit.findings.contains { $0.issue == .effectiveModelMismatch })
        #expect(audit.findings.contains { $0.issue == .callEvidenceMissing })
        #expect(!audit.findings.contains { $0.issue == .effectiveModelUnobserved })
    }
}

private struct ConfigurationReportReader: WorkflowUsageReader {
    let report: WorkflowUsageReport
    func usage(_ dispatch: WorkflowDispatch) async throws -> WorkflowUsageReport? { report }
}
