import Foundation
import PlocCore

/// Only the synthetic dialect is supported. No installed CLI discovery or attestation API is assumed.
struct ComparisonLaunchPolicy: Sendable {
    let slot: ComparisonSlot
    let version: String
    let tools: [String]?
    let mcpEnabled: Bool
    let hooksDisabled: Bool
    let instructionsDisabled: Bool
    let prePromptProven: Bool
    let safeConfiguration: Bool
    let executable: URL?
    let launcher: URL?
    let directory: URL?
    private let executableIdentity: RuntimeFileIdentity?
    private let executableHash: String?
    private let directoryIdentity: RuntimeFileIdentity?

    static func installed(_ slot: ComparisonSlot) -> Self {
        .init(slot: slot, version: "not-proven", tools: nil, mcpEnabled: true, hooksDisabled: false,
              instructionsDisabled: false, prePromptProven: false, safeConfiguration: false,
              executable: nil, launcher: nil, directory: nil, executableIdentity: nil, executableHash: nil, directoryIdentity: nil)
    }
    /// Local fixture evidence, never accepted from UI or persisted records. Exact TaskLocal allowlist still required.
    static func synthetic(slot: ComparisonSlot, executable: URL, launcher: URL, directory: URL,
                          version: String = "comparison-synthetic-v1", tools: [String]? = [], mcpEnabled: Bool = false,
                          hooksDisabled: Bool = true, instructionsDisabled: Bool = true,
                          prePromptProven: Bool = true, safeConfiguration: Bool = true) throws -> Self {
        _ = try OwnedProcess.validateSyntheticRoot(directory)
        let identity = try RuntimeFileIdentity.capture(executable, directory: false)
        return .init(slot: slot, version: version, tools: tools, mcpEnabled: mcpEnabled, hooksDisabled: hooksDisabled,
            instructionsDisabled: instructionsDisabled, prePromptProven: prePromptProven, safeConfiguration: safeConfiguration,
            executable: executable, launcher: launcher, directory: directory, executableIdentity: identity,
            executableHash: ComparisonDigest.hash(try Data(contentsOf: executable)),
            directoryIdentity: try RuntimeFileIdentity.capture(directory, directory: true, privateDirectory: true))
    }
    func validate(spec: ComparisonCandidateSpec) throws {
        guard slot == spec.slot, version == "comparison-synthetic-v1", tools == [], !mcpEnabled,
              hooksDisabled, instructionsDisabled, prePromptProven, safeConfiguration,
              let executable, let launcher, let directory, let executableIdentity, let directoryIdentity, let executableHash,
              spec.model.matches(reported: selection(spec.model)), spec.effort.matches(reported: selection(spec.effort)) else {
            throw ComparisonExecutionError(.unsupportedCapability)
        }
        guard CommandExecutionPolicy.isTesting, CommandExecutionPolicy.restrictsExecution,
              CommandExecutionPolicy.allowedTestExecutables.contains(RuntimePath.canonical(executable)),
              CommandExecutionPolicy.allowedTestExecutables.contains(RuntimePath.canonical(launcher)) else {
            throw ComparisonExecutionError(.unsupportedCapability)
        }
        try executableIdentity.validate(directory: false); try directoryIdentity.validate(directory: true, privateDirectory: true)
        guard ComparisonDigest.hash(try Data(contentsOf: executable)) == executableHash else { throw ComparisonExecutionError(.unsupportedCapability) }
        try CommandExecutionPolicy.validateCLI(launcher)
        try CommandExecutionPolicy.validate(executable: executable, arguments: arguments(spec))
        _ = try OwnedProcess.validateSyntheticRoot(directory)
    }
    func arguments(_ spec: ComparisonCandidateSpec) -> [String] {
        let common = ["--comparison-synthetic-protocol", version, "--provider", slot.rawValue]
        let isolation: [String] = slot == .codex
            ? ["app-server", "--sandbox", "read-only", "--approval-policy", "never", "--tools", "", "--web", "disabled", "--hooks", "off", "--instructions", "off", "--mcp", "off"]
            : ["-p", "--output-format", "stream-json", "--verbose", "--input-format", "text", "--tools", "", "--disallowedTools", "mcp__*", "--strict-mcp-config", "--mcp-config", "{\"mcpServers\":{}}", "--safe-mode", "--restricted", "--no-session-persistence", "--hooks", "off", "--instructions", "off"]
        return common + isolation + (selection(spec.model).map { ["--model", $0] } ?? [])
            + (selection(spec.effort).map { ["--effort", $0] } ?? [])
    }
    func prepare(spec: ComparisonCandidateSpec) throws -> ComparisonProtocolCandidate {
        try validate(spec: spec)
        guard let executable, let launcher, let directory else { throw ComparisonExecutionError(.unsupportedCapability) }
        let process = try OwnedProcess.prepareSynthetic(launcher: launcher, executable: executable,
            arguments: arguments(spec), directory: directory, mode: .stdio)
        return .init(process: process, slot: slot, attestation: .init(identity: version + ":" + (executableHash ?? ""),
            effectiveModel: selection(spec.model), effectiveEffort: selection(spec.effort)))
    }
    private func selection(_ value: ComparisonSelection) -> String? {
        if case .explicit(let text) = value { return text }; return nil
    }
}

public enum ComparisonProtocolEvent: String, Codable, Sendable { case session, turn, assistantDelta, assistantFinal, completed, providerError, forbidden, protocolViolation }
public struct ComparisonUsage: Codable, Equatable, Sendable {
    public let inputTokens: Int?
    public let outputTokens: Int?
    public let cachedInputTokens: Int?
    public init(inputTokens: Int? = nil, outputTokens: Int? = nil, cachedInputTokens: Int? = nil) {
        self.inputTokens = inputTokens; self.outputTokens = outputTokens; self.cachedInputTokens = cachedInputTokens
    }
}
public struct ComparisonProviderEvidence: Codable, Sendable {
    public let sessionID: String?
    public let turnID: String?
    public var events: [ComparisonProtocolEvent]
    public var usage: ComparisonUsage?
    public var durationMilliseconds: Int?
    public init(sessionID: String? = nil, turnID: String? = nil, events: [ComparisonProtocolEvent] = [],
                usage: ComparisonUsage? = nil, durationMilliseconds: Int? = nil) {
        self.sessionID = sessionID; self.turnID = turnID; self.events = events
        self.usage = usage; self.durationMilliseconds = durationMilliseconds
    }
    func validate() throws {
        guard events.count <= 1024, [sessionID, turnID].allSatisfy({ $0.map { !$0.isEmpty && $0.utf8.count <= 128 && !$0.unicodeScalars.contains(where: { $0.value < 32 }) } ?? true }),
              [usage?.inputTokens, usage?.outputTokens, usage?.cachedInputTokens, durationMilliseconds].allSatisfy({ $0.map { $0 >= 0 && $0 <= 1_000_000_000 } ?? true }) else {
            throw ComparisonExecutionError(.providerUnknown)
        }
    }
}
