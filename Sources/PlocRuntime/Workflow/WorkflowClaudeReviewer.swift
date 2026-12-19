import Darwin
import Foundation
import PlocCore
import PlocRuntimeProtocol

public struct WorkflowClaudeReview: Codable, Equatable, Sendable {
    public let result: WorkflowReviewResult
    public let sessionID: String
    public let effectiveModel: String?
    public let rawDigest: String
    public let source: WorkflowEvidenceSource
}

struct WorkflowProviderResponse: Codable, Sendable {
    let stdout: Data
    let stderr: Data
    let exitCode: Int32
    let truncated: Bool
}

/// This adapter accepts pinned synthetic registrations only; installed CLI activation remains closed.
public struct WorkflowClaudeReviewer: RuntimeExecution {
    let registration: WorkflowRegistration
    let prompt: String
    let sessionID: String
    let binding: WorkflowReviewBinding
    let validate: @Sendable () throws -> Void
    let saveResponse: @Sendable (WorkflowProviderResponse) throws -> Void
    var usage: WorkflowUsageCollector? = nil
    private struct Input: Codable { let context: WorkflowContextPacket; let reviewBinding: WorkflowReviewBinding }
    private struct Envelope: Decodable {
        let type: String
        let subtype: String
        let is_error: Bool
        let session_id: String
        let model: String?
        let structured_output: WorkflowReviewResult
    }
    public static func launch(registration: WorkflowRegistration, context: WorkflowContextPacket,
                              binding: WorkflowReviewBinding) throws -> WorkflowRuntimeLaunch {
        guard registration.provider == .claude, registration.role == .review, context.manifest.role == .review
        else { throw WorkflowAdapterError.unsupportedCapability }
        _ = try context.validatedPrompt(); try binding.validate()
        guard binding.planHash == context.manifest.planDigest, binding.manifestDigest == (try context.manifest.digest),
              binding.instructionVersion == context.manifest.instructionVersion,
              binding.testConfigurationVersion == context.manifest.testConfigurationVersion,
              binding.candidateOID == nil || context.manifest.inputs.contains(where: { $0.kind == .diff && $0.required })
        else { throw WorkflowAdapterError.invalidBinding }
        let bytes = try WorkflowDigest.encode(Input(context: context, reviewBinding: binding))
        guard bytes.count <= 32_768 else { throw RuntimeFailure.malformed }
        return .init(registration: registration, capabilities: .init(provider: .claude, supported: [.review, .structuredResult]),
            prompt: String(decoding: bytes, as: UTF8.self), adapter: .claudeReview, context: context, reviewBinding: binding)
    }
    public static func launch(registration: WorkflowRegistration, preparation: WorkflowCandidateReviewPreparation) throws -> WorkflowRuntimeLaunch {
        let launch = try launch(registration: registration, context: preparation.context, binding: preparation.binding)
        return .init(registration: registration, capabilities: launch.capabilities, prompt: launch.prompt,
            adapter: .claudeReview, context: preparation.context, reviewBinding: preparation.binding, candidatePreparation: preparation)
    }

    /// Parses the CLI-shaped synthetic envelope and the independent app-normalized schema.
    /// Unknown/missing usage and model remain unknown; modelUsage keys are not effective-model attestation.
    public static func decodeSynthetic(_ bytes: Data, expected: WorkflowReviewBinding, expectedSessionID: String? = nil) throws -> WorkflowClaudeReview {
        try expected.validate()
        guard !bytes.isEmpty, bytes.count <= 1_048_576,
              let envelope = try JSONSerialization.jsonObject(with: bytes) as? [String: Any],
              let denials = envelope["permission_denials"] as? [Any], denials.isEmpty else { throw RuntimeFailure.malformed }
        let value = try JSONDecoder().decode(Envelope.self, from: bytes)
        guard value.type == "result", value.subtype == "success", !value.is_error,
              !value.session_id.isEmpty, value.session_id.utf8.count <= 4096, !value.session_id.contains("\0")
        else { throw RuntimeFailure.malformed }
        try value.structured_output.validate()
        guard value.structured_output.binding == expected, expectedSessionID == nil || expectedSessionID == value.session_id
        else { throw WorkflowAdapterError.invalidBinding }
        if let model = value.model, model.isEmpty || model.utf8.count > 256 || model.contains("\0") { throw RuntimeFailure.malformed }
        return .init(result: value.structured_output, sessionID: value.session_id, effectiveModel: value.model,
                     rawDigest: WorkflowDigest.hash(bytes), source: .synthetic)
    }
    static func arguments(binding: WorkflowReviewBinding, sessionID: String, modelRequest: WorkflowModelRequest? = nil) throws -> [String] {
        try modelRequest?.validate(provider: .claude)
        return ["--print", "--output-format", "json", "--json-schema", try schema(binding: binding), "--session-id", sessionID,
         "--tools", "", "--strict-mcp-config", "--mcp-config", "{\"mcpServers\":{}}",
         "--setting-sources", "", "--safe-mode", "--settings", CLIConfiguration.claudeSettings(reviewing: true),
         "--permission-prompts", "none", "--no-session-persistence"] +
            (modelRequest.map { ["--model", $0.model, "--effort", $0.effort] } ?? [])
    }
    private static func schema(binding: WorkflowReviewBinding) throws -> String {
        func object(_ properties: [String: Any]) -> [String: Any] {
            ["type": "object", "additionalProperties": false, "properties": properties, "required": properties.keys.sorted()]
        }
        let string: [String: Any] = ["type": "string", "minLength": 1, "maxLength": 32_768]
        let finding = object(["id": string, "severity": ["enum": ["blocking", "high", "medium", "low"]],
            "location": string, "evidence": string, "impact": string, "suggestion": string])
        let schema = object(["schemaVersion": ["const": 1],
            "binding": ["const": try JSONSerialization.jsonObject(with: WorkflowDigest.encode(binding))],
            "coverage": object(["complete": ["type": "boolean"], "omissions": ["type": "array", "items": string, "uniqueItems": true]]),
            "findings": ["type": "array", "items": finding, "maxItems": 256], "verdict": ["enum": ["accept", "revise"]]])
        return String(decoding: try JSONSerialization.data(withJSONObject: schema, options: [.sortedKeys]), as: UTF8.self)
    }
    public func prepare(runID: UUID, generation: UUID) async throws -> any PreparedRuntimeExecution { throw RuntimeFailure.invalidScope }
    public func prepare(context: RuntimeExecutionContext) async throws -> any PreparedRuntimeExecution {
        try Task.checkCancellation(); try validate()
        guard registration.provider == .claude, registration.role == .review, context.run.goal == prompt else { throw WorkflowAdapterError.invalidBinding }
        let launch = try WorkflowReadOnlySandbox.wrap(registration,
            arguments: Self.arguments(binding: binding, sessionID: sessionID, modelRequest: registration.modelRequest))
        let process = try OwnedProcess.prepareSynthetic(launcher: URL(fileURLWithPath: registration.launcher.path),
            executable: launch.executable, arguments: launch.arguments, directory: URL(fileURLWithPath: registration.directory.path), mode: .stdio)
        return WorkflowClaudePrepared(process: process, prompt: prompt, sessionID: sessionID, binding: binding, validate: validate,
                                      saveResponse: saveResponse, usage: usage, modelRequest: registration.modelRequest)
    }
}

private struct WorkflowClaudePrepared: PreparedRuntimeExecution {
    let process: OwnedProcess
    let prompt: String
    let sessionID: String?
    let binding: WorkflowReviewBinding
    let validate: @Sendable () throws -> Void
    let saveResponse: @Sendable (WorkflowProviderResponse) throws -> Void
    let usage: WorkflowUsageCollector?
    let modelRequest: WorkflowModelRequest?
    var identity: RuntimeProcessRecord { process.workflowIdentity }
    func start() throws { try validate(); try process.sendGO() }
    func collect() async throws -> RuntimeExecutionResult {
        defer { process.close() }
        try validate()
        let bytes = Data((prompt + "\n").utf8), deadline = ContinuousClock.now.advanced(by: .seconds(10))
        var offset = 0
        while offset < bytes.count {
            try Task.checkCancellation(); try validate()
            guard ContinuousClock.now < deadline else { throw RuntimeFailure.notReady }
            offset += try process.writeProviderInput(Data(bytes.dropFirst(offset)))
            if offset < bytes.count { try await Task.sleep(for: .milliseconds(5)) }
        }
        try process.finishProviderInput()
        if let modelRequest { usage?.modelRequestSent(modelRequest) }
        let output = try await process.collect(timeout: 600)
        if let sessionID { usage?.claudeResult(output.stdout, sessionID: sessionID, truncated: output.truncated) }
        try validate()
        try saveResponse(.init(stdout: output.stdout, stderr: output.stderr, exitCode: output.exitCode, truncated: output.truncated))
        guard output.exitCode == 0, !output.truncated else { throw RuntimeFailure.malformed }
        let review = try WorkflowClaudeReviewer.decodeSynthetic(output.stdout, expected: binding, expectedSessionID: sessionID)
        return .init(stdout: Data(), stderr: Data(), exitCode: 0, truncated: false,
                     assistantResponse: String(decoding: try WorkflowDigest.encode(review.result), as: UTF8.self))
    }
    func stop() -> Bool { process.close() && kill(-process.identity.pgid, 0) == -1 && errno == ESRCH }
}
