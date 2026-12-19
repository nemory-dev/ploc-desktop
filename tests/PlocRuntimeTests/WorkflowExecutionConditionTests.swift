import Foundation
import PlocCore
import PlocRuntimeProtocol
import Testing
@testable import PlocRuntime

@Suite(.serialized) struct WorkflowExecutionConditionTests {
    @Test func explicitPhaseConditionsCannotBeSilentlyDiscarded() throws {
        let original = configuration()
        let bytes = try WorkflowDigest.encode(original)
        var json = try #require(JSONSerialization.jsonObject(with: bytes) as? [String: Any])
        json["executionBounds"] = ["planningCallTimeoutSeconds": 600, "retrospectiveCallTimeoutSeconds": 600]
        json["retrospectiveInstructions"] = ["version": 1, "digest": WorkflowDigest.hash(Data("separate contract".utf8))] as [String: Any]
        let decoded = try JSONDecoder().decode(WorkflowStudyConfiguration.self, from: JSONSerialization.data(withJSONObject: json))
        try decoded.validate()
        let encoded = try #require(JSONSerialization.jsonObject(with: WorkflowDigest.encode(decoded)) as? [String: Any])
        #expect(encoded["executionBounds"] != nil)
        #expect(encoded["retrospectiveInstructions"] != nil)
        #expect(!original.hasSameControls(as: decoded))
        #expect(try WorkflowDigest.encode(JSONDecoder().decode(WorkflowStudyConfiguration.self, from: bytes)) == bytes)
    }

    @Test(arguments: ["zero-planning", "oversized-retrospective", "zero-version", "invalid-digest"])
    func invalidPhaseDeclarationsAreRejected(mode: String) throws {
        var json = try #require(JSONSerialization.jsonObject(with: WorkflowDigest.encode(configuration())) as? [String: Any])
        json["executionBounds"] = ["planningCallTimeoutSeconds": mode == "zero-planning" ? 0 : 600,
            "retrospectiveCallTimeoutSeconds": mode == "oversized-retrospective" ? 3601 : 600]
        json["retrospectiveInstructions"] = ["version": mode == "zero-version" ? 0 : 1,
            "digest": mode == "invalid-digest" ? "invalid" : WorkflowDigest.hash(Data())] as [String: Any]
        let decoded = try JSONDecoder().decode(WorkflowStudyConfiguration.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(throws: WorkflowError.invalidValue) { try decoded.validate() }
    }

    @Test(arguments: ["bounds", "retrospective", "missing"])
    func comparedConditionsRequireSamePhaseControls(mode: String) throws {
        let f = try HumanMeasurementFixture(); defer { f.remove() }
        let original = studyManifest(f)
        func configured(_ index: Int) throws -> WorkflowStudyConfiguration {
            let base = configuration()
            return try .init(providers: base.providers, policy: base.policy, instructionVersion: base.instructionVersion,
                instructionsDigest: base.instructionsDigest, reviewCheckpoints: base.reviewCheckpoints, cacheState: base.cacheState,
                executionBounds: index == 1 && mode == "missing" ? nil : .init(
                    planningCallTimeoutSeconds: index == 1 && mode == "bounds" ? 300 : 600, retrospectiveCallTimeoutSeconds: 600),
                retrospectiveInstructions: index == 1 && mode == "retrospective" ? .init(version: 2, digest: WorkflowDigest.hash(Data())) : .retrospective())
        }
        let manifest = try WorkflowStudyManifest(id: original.id, protocolVersion: original.protocolVersion, protocolText: original.protocolText,
            assignmentSeed: original.assignmentSeed, appVersion: original.appVersion, blocks: original.blocks,
            assignments: original.assignments.enumerated().map { index, value in
                .init(id: value.id, blockID: value.blockID, workflowID: value.workflowID, projectID: value.projectID,
                    baseOID: value.baseOID, requirements: value.requirements, rubricVersion: value.rubricVersion,
                    checks: value.checks, configuration: try configured(index))
            })
        #expect(throws: WorkflowError.invalidValue) { try manifest.validate() }
    }

    @Test func observedRequestsDoNotProveEffectiveEffortOrWholeExecutionLimits() async throws {
        let f = try WorkflowUsageFixture(); defer { f.remove() }
        let script = try f.python(WorkflowUsageTests.codex)
        try await f.runtime.grant([script]) {
            let binding = try f.binding(script, modelRequest: ["model": "synthetic-model", "effort": "high"])
            let dispatch = try await f.reserve()
            _ = try await binding.start(dispatch); try await f.wait(binding, dispatch)
            let source = try f.scheduling.store.measurementStudySource(dispatch.workflowID)
            let summary = try await WorkflowUsageMeasurement(store: f.scheduling.store, reader: binding).summary(workflowID: dispatch.workflowID)
            let assignment = WorkflowStudyAssignment(blockID: UUID(), workflowID: dispatch.workflowID, projectID: dispatch.projectID,
                baseOID: String(repeating: "a", count: 40), requirements: ["test"], rubricVersion: 1, checks: [], configuration: nil)
            let audit = try WorkflowStudyConfigurationAudit.inspect(assignment: assignment, source: source, summary: summary)
            #expect(audit.findings.contains { $0.callID == dispatch.attempt.id && $0.issue.rawValue == "effectiveEffortUnobserved" })
            #expect(audit.findings.contains { $0.issue.rawValue == "executionLimitsUnverified" })
            #expect(audit.calls.first?.effectiveModel == nil)
            let record = try #require(summary.attempts.first?.report?.record)
            let json = try #require(JSONSerialization.jsonObject(with: WorkflowDigest.encode(record)) as? [String: Any])
            let evidence = try #require(json["configurationEvidence"] as? [String: Any])
            #expect(evidence["callBounds"] != nil)
            await binding.shutdown()
        }
    }

    @Test func planningDeadlineMustMatchOriginalBindingAfterReopen() async throws {
        let f = try RuntimeFixture(); defer { f.remove() }
        let project = WorkflowProject(repositoryIdentity: f.root.path, targetRef: "refs/heads/main", isSynthetic: true)
        let script = try planningScript(WorkflowPlanningRuntimeTests.codex, name: "planner.py", root: f.root)
        let registration = try WorkflowRegistration(project: project, provider: .codex, role: .planning,
            directory: f.root, executable: script, launcher: f.launcher)
        let directory = f.root.appendingPathComponent("calls")
        let runtime = WorkflowPlanningRuntime(directory: directory, registrations: [registration])
        let call = WorkflowPlanningInvocation(projectID: project.id, workflowID: UUID(), role: .planning,
            goal: "합성 기한", scope: planningScope(), plan: nil, feedback: nil)
        try await f.grant([script, URL(fileURLWithPath: "/usr/bin/sandbox-exec")]) { _ = try await runtime.run(call) }
        let record = try #require(try await runtime.planningUsage(call)).record
        await runtime.close()
        var json = try #require(JSONSerialization.jsonObject(with: WorkflowDigest.encode(record)) as? [String: Any])
        var attribution = try #require(json["attribution"] as? [String: Any])
        var dispatch = try #require(attribution["dispatch"] as? [String: Any])
        var reservation = try #require(dispatch["reservation"] as? [String: Any])
        reservation["deadline"] = try #require(reservation["deadline"] as? Double) + 60
        dispatch["reservation"] = reservation; attribution["dispatch"] = dispatch; json["attribution"] = attribution
        let changed = try JSONDecoder().decode(WorkflowUsageRecord.self, from: JSONSerialization.data(withJSONObject: json))
        struct Envelope: Codable { let record: WorkflowUsageRecord; let digest: String }
        try RuntimeStoragePolicy.write(Envelope(record: changed, digest: WorkflowDigest.hash(WorkflowDigest.encode(changed))),
            at: directory.appendingPathComponent("\(call.id)/usage.json"))
        let reopened = WorkflowPlanningRuntime(directory: directory, registrations: [registration])
        await #expect(throws: WorkflowAdapterError.invalidBinding) { try await reopened.planningUsage(call) }
        await reopened.close()
    }

    @Test(arguments: ["model", "response", "missing-response"])
    func rewrittenUsageHashCannotReplaceClaudeEffectiveModel(mode: String) async throws {
        let f = try WorkflowUsageFixture(); defer { f.remove() }
        let script = try f.python(WorkflowModelRequestTests.claude)
        try await f.runtime.grant([script, URL(fileURLWithPath: "/usr/bin/sandbox-exec")]) {
            let binding = try f.binding(script), dispatch = try await f.reserve(role: .review)
            _ = try await binding.start(dispatch); try await f.wait(binding, dispatch)
            var record = try #require(try await binding.usage(dispatch)).record
            await binding.shutdown()
            if mode == "model" { record.effectiveModel = "forged-effective-model" }
            else {
                let url = f.usageURL(dispatch).deletingLastPathComponent().appendingPathComponent("provider-response.json")
                if mode == "missing-response" { try FileManager.default.removeItem(at: url) }
                else {
                    let response = try RuntimeStoragePolicy.read(WorkflowProviderResponse.self, at: url)
                    let changed = String(decoding: response.stdout, as: UTF8.self).replacingOccurrences(of: "synthetic-effective-model", with: "foreign-model")
                    try RuntimeStoragePolicy.write(WorkflowProviderResponse(stdout: Data(changed.utf8), stderr: response.stderr,
                        exitCode: response.exitCode, truncated: response.truncated), at: url)
                }
            }
            struct Envelope: Codable { let record: WorkflowUsageRecord; let digest: String }
            try RuntimeStoragePolicy.write(Envelope(record: record, digest: WorkflowDigest.hash(WorkflowDigest.encode(record))), at: f.usageURL(dispatch))
            let reopened = try f.binding(script)
            await #expect(throws: (any Error).self) { try await reopened.usage(dispatch) }
            await reopened.shutdown()
        }
    }

    @Test func legacyPlanningBindingPreservesEncodingWithoutBackfillingBounds() async throws {
        let f = try RuntimeFixture(); defer { f.remove() }
        let project = WorkflowProject(repositoryIdentity: f.root.path, targetRef: "refs/heads/main", isSynthetic: true)
        let script = try planningScript(WorkflowPlanningRuntimeTests.codex, name: "planner.py", root: f.root)
        let registration = try WorkflowRegistration(project: project, provider: .codex, role: .planning,
            directory: f.root, executable: script, launcher: f.launcher)
        let directory = f.root.appendingPathComponent("calls")
        let runtime = WorkflowPlanningRuntime(directory: directory, registrations: [registration])
        let call = WorkflowPlanningInvocation(projectID: project.id, workflowID: UUID(), role: .planning,
            goal: "합성 이전 기록", scope: planningScope(), plan: nil, feedback: nil)
        try await f.grant([script, URL(fileURLWithPath: "/usr/bin/sandbox-exec")]) { _ = try await runtime.run(call) }
        let record = try #require(try await runtime.planningUsage(call)).record
        await runtime.close()
        let parent = directory.appendingPathComponent(call.id.uuidString), bindingURL = parent.appendingPathComponent("binding.json")
        let binding = try JSONDecoder().decode(LegacyConditionPlanningBinding.self, from: Data(contentsOf: bindingURL))
        let bindingBytes = try WorkflowDigest.encode(binding)
        try bindingBytes.write(to: bindingURL)
        let digest = WorkflowDigest.hash(bindingBytes)
        var json = try #require(JSONSerialization.jsonObject(with: WorkflowDigest.encode(record)) as? [String: Any])
        var attribution = try #require(json["attribution"] as? [String: Any])
        attribution["bindingDigest"] = digest; json["attribution"] = attribution
        var evidence = try #require(json["configurationEvidence"] as? [String: Any])
        evidence.removeValue(forKey: "callBounds"); json["configurationEvidence"] = evidence
        let legacy = try JSONDecoder().decode(WorkflowUsageRecord.self, from: JSONSerialization.data(withJSONObject: json))
        let legacyBytes = try WorkflowDigest.encode(legacy)
        #expect(!String(decoding: legacyBytes, as: UTF8.self).contains("callBounds"))
        struct Envelope: Codable { let record: WorkflowUsageRecord; let digest: String }
        try RuntimeStoragePolicy.write(Envelope(record: legacy, digest: WorkflowDigest.hash(legacyBytes)), at: parent.appendingPathComponent("usage.json"))
        let originalUsageBytes = try Data(contentsOf: parent.appendingPathComponent("usage.json"))
        let resultURL = parent.appendingPathComponent("result.json")
        var result = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: resultURL)) as? [String: Any])
        result["bindingDigest"] = digest
        try JSONSerialization.data(withJSONObject: result, options: [.sortedKeys, .withoutEscapingSlashes]).write(to: resultURL)
        let reopened = WorkflowPlanningRuntime(directory: directory, registrations: [registration])
        let observed = try #require(try await reopened.planningUsage(call))
        #expect(observed.record == legacy && observed.record.configurationEvidence?.callBounds == nil)
        #expect(try await reopened.observe(call).status == .completed)
        #expect(try Data(contentsOf: bindingURL) == bindingBytes)
        #expect(try Data(contentsOf: parent.appendingPathComponent("usage.json")) == originalUsageBytes)
        await reopened.close()
    }

    @Test func planningReviewAlsoReconcilesTheOriginalEffectiveModel() async throws {
        let f = try RuntimeFixture(); defer { f.remove() }
        let project = WorkflowProject(repositoryIdentity: f.root.path, targetRef: "refs/heads/main", isSynthetic: true)
        let script = try planningScript(WorkflowModelRequestTests.claude, name: "reviewer.py", root: f.root)
        let registration = try WorkflowRegistration(project: project, provider: .claude, role: .review,
            directory: f.root, executable: script, launcher: f.launcher)
        let directory = f.root.appendingPathComponent("calls"), workflowID = UUID()
        let runtime = WorkflowPlanningRuntime(directory: directory, registrations: [registration])
        let plan = try WorkflowPlanVersion(workflowID: workflowID, version: 1,
            steps: [.init(role: .implementation, allowedPaths: ["src"], validationIDs: ["test"])])
        let call = WorkflowPlanningInvocation(projectID: project.id, workflowID: workflowID, role: .review,
            goal: "합성 검토", scope: planningScope(), plan: plan, feedback: nil)
        try await f.grant([script, URL(fileURLWithPath: "/usr/bin/sandbox-exec")]) { _ = try await runtime.run(call) }
        var record = try #require(try await runtime.planningUsage(call)).record
        #expect(record.effectiveModel == "synthetic-effective-model")
        await runtime.close()
        record.effectiveModel = "forged"
        struct Envelope: Codable { let record: WorkflowUsageRecord; let digest: String }
        try RuntimeStoragePolicy.write(Envelope(record: record, digest: WorkflowDigest.hash(WorkflowDigest.encode(record))),
            at: directory.appendingPathComponent("\(call.id)/usage.json"))
        let reopened = WorkflowPlanningRuntime(directory: directory, registrations: [registration])
        await #expect(throws: WorkflowAdapterError.invalidBinding) { try await reopened.planningUsage(call) }
        await reopened.close()
    }

    @Test(arguments: [false, true])
    func modelAuditSeparatesInvalidCountersFromConflictingModelEvidence(conflicting: Bool) async throws {
        let f = try WorkflowUsageFixture(); defer { f.remove() }
        let dispatch = try await f.reserve(role: .review)
        let collector = WorkflowUsageCollector(attribution: .init(dispatch: dispatch, storageID: UUID(), serviceEpoch: UUID(),
            runtime: .init(workspaceID: UUID(), runID: UUID(), generation: UUID()), bindingDigest: WorkflowDigest.hash(Data())), scope: .claudeFinal)
        let result = #"{"type":"result","subtype":"success","is_error":false,"session_id":"session","model":"different-model","usage":{"input_tokens":"invalid","output_tokens":1,"cache_read_input_tokens":0,"cache_creation_input_tokens":0}}"#
        collector.claudeResult(Data(result.utf8), sessionID: "session", truncated: false)
        if conflicting {
            collector.claudeResult(Data(result.replacingOccurrences(of: "different-model", with: "conflicting-model").utf8),
                sessionID: "session", truncated: false)
        }
        let reader = ExecutionConditionReader(report: try collector.snapshot().report())
        let source = try f.scheduling.store.measurementStudySource(dispatch.workflowID)
        let summary = try await WorkflowUsageMeasurement(store: f.scheduling.store, reader: reader).summary(workflowID: dispatch.workflowID)
        let assignment = WorkflowStudyAssignment(blockID: UUID(), workflowID: dispatch.workflowID, projectID: dispatch.projectID,
            baseOID: String(repeating: "a", count: 40), requirements: ["test"], rubricVersion: 1, checks: [], configuration: configuration())
        let audit = try WorkflowStudyConfigurationAudit.inspect(assignment: assignment, source: source, summary: summary)
        #expect(audit.findings.contains { $0.issue == .effectiveModelMismatch } == !conflicting)
        #expect(audit.findings.contains { $0.issue == .effectiveModelUnobserved } == conflicting)
        #expect(reader.report.coverage == .unknown)
    }

    private func configuration() -> WorkflowStudyConfiguration {
        .init(providers: [WorkflowRole.planning, .implementation, .review, .retrospective].map {
            .init(role: $0, provider: $0 == .review ? .claude : .codex, requestedModel: "synthetic-model", effort: "high",
                cliVersion: "v1", executableDigest: WorkflowDigest.hash(Data()))
        }, policy: .init(), instructionVersion: 1, instructionsDigest: WorkflowDigest.hash(Data()),
            reviewCheckpoints: [.plan, .candidate], cacheState: .unobserved)
    }
}

private struct ExecutionConditionReader: WorkflowUsageReader {
    let report: WorkflowUsageReport
    func usage(_ dispatch: WorkflowDispatch) async throws -> WorkflowUsageReport? { report }
}

/// The pre-P8-B6 persisted binding, encoded by the same canonical Swift encoder.
private struct LegacyConditionPlanningBinding: Codable {
    let invocation: WorkflowPlanningInvocation
    let registration: WorkflowRegistration
    let root: RuntimeFileIdentity
    let journal: WorkflowJournalFileIdentity
    let command: RuntimeCommand
    let task: AgentTask
}
