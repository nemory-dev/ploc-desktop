import Foundation
import PlocCore

struct ComparisonCodexExecution: ComparisonCandidateExecution {
    let policy: ComparisonLaunchPolicy
    init(policy: ComparisonLaunchPolicy = .installed(.codex)) { self.policy = policy }
    func validate(spec: ComparisonCandidateSpec) throws {
        guard spec.slot == .codex else { throw ComparisonExecutionError(.unsupportedCapability) }; try policy.validate(spec: spec)
    }
    func prepare(spec: ComparisonCandidateSpec) async throws -> any ComparisonPreparedCandidate { try validate(spec: spec); return try policy.prepare(spec: spec) }
}

/// Strict fixture dialect; this is not a claim of compatibility with an installed app-server version.
struct ComparisonCodexProtocol: Sendable {
    private var session: String?, turn: String?, final: Data?
    private var completed = false
    private var model: String?, effort: String?, usage: ComparisonUsage?
    private var events: [ComparisonProtocolEvent] = []
    private var failure: ComparisonFailureReason?
    @discardableResult mutating func consume(_ raw: Data) throws -> Data? {
        do {
            let root = try comparisonObject(raw), method = try comparisonString(root, "method")
            try comparisonKeys(root, required: ["method", "params"])
            guard let p = root["params"] as? [String: Any], !completed else { throw ComparisonExecutionError(.providerUnknown) }
            switch method {
            case "thread/started": try comparisonKeys(p, required: ["thread_id"])
            case "turn/started": try comparisonKeys(p, required: ["thread_id", "turn_id"])
            case "item/agentMessage/delta": try comparisonKeys(p, required: ["thread_id", "turn_id", "item_id", "delta"])
            case "item/completed": try comparisonKeys(p, required: ["thread_id", "turn_id", "item_id", "text"])
            case "turn/completed": try comparisonKeys(p, required: ["thread_id", "turn_id"], optional: ["model", "effort", "usage"])
            case "error": try comparisonKeys(p, required: ["code"])
            default: break
            }
            guard events.count < 1024 else { throw ComparisonExecutionError(.outputLimit) }
            switch method {
            case "thread/started":
                guard session == nil else { throw ComparisonExecutionError(.providerUnknown) }
                session = try comparisonString(p, "thread_id"); events.append(.session)
            case "turn/started":
                guard session != nil, turn == nil, try comparisonSame(comparisonString(p, "thread_id"), session) else { throw ComparisonExecutionError(.providerUnknown) }
                turn = try comparisonString(p, "turn_id"); events.append(.turn)
            case "item/agentMessage/delta", "item/completed", "turn/completed":
                guard session != nil, turn != nil, try comparisonSame(comparisonString(p, "thread_id"), session),
                      try comparisonSame(comparisonString(p, "turn_id"), turn) else { throw ComparisonExecutionError(.providerUnknown) }
                if method == "turn/completed" {
                    completed = true; model = try comparisonOptionalString(p, "model"); effort = try comparisonOptionalString(p, "effort")
                    usage = try comparisonUsage(p["usage"]); events.append(.completed)
                } else {
                    _ = try comparisonString(p, "item_id")
                    let text = try comparisonString(p, method == "item/completed" ? "text" : "delta", limit: 1_048_576, empty: true)
                    if method == "item/completed" { final = Data(text.utf8); events.append(.assistantFinal); return Data(text.utf8) }
                    else { final = nil; events.append(.assistantDelta); return Data(text.utf8) }
                }
            case "error": failure = try comparisonFailure(p); events.append(.providerError)
            case "item/commandExecution", "item/fileChange", "requestUserInput", "turn/followup", "tool/call":
                failure = .toolForbidden; events.append(.forbidden); throw ComparisonExecutionError(.toolForbidden)
            default: throw ComparisonExecutionError(.providerUnknown)
            }
            return nil
        } catch {
            failure = (error as? ComparisonExecutionError)?.reason ?? .providerUnknown
            if events.count < 1024 && events.last != .forbidden { events.append(.protocolViolation) }
            throw ComparisonExecutionError(failure ?? .providerUnknown)
        }
    }
    func completion(exitCode: Int32?, duration: Int? = nil) -> ComparisonCompletion {
        .init(response: completed && failure == nil ? final : nil, exitCode: exitCode,
            protocolComplete: completed && final != nil && failure == nil, processExited: exitCode != nil,
            effectiveModel: model, effectiveEffort: effort, toolObservation: failure == .toolForbidden ? .attempted : .none,
            failure: failure, evidence: .init(sessionID: session, turnID: turn, events: events, usage: usage, durationMilliseconds: duration))
    }
}
