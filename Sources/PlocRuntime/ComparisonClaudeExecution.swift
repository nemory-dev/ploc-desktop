import CoreFoundation
import Foundation
import PlocCore

struct ComparisonClaudeExecution: ComparisonCandidateExecution {
    let policy: ComparisonLaunchPolicy
    init(policy: ComparisonLaunchPolicy = .installed(.claude)) { self.policy = policy }
    func validate(spec: ComparisonCandidateSpec) throws {
        guard spec.slot == .claude else { throw ComparisonExecutionError(.unsupportedCapability) }; try policy.validate(spec: spec)
    }
    func prepare(spec: ComparisonCandidateSpec) async throws -> any ComparisonPreparedCandidate { try validate(spec: spec); return try policy.prepare(spec: spec) }
}
struct ComparisonClaudeProtocol: Sendable {
    private var session: String?, message: String?, assistant: String?, final: Data?
    private var completed = false, model: String?, effort: String?, usage: ComparisonUsage?
    private var events: [ComparisonProtocolEvent] = []
    private var failure: ComparisonFailureReason?
    @discardableResult mutating func consume(_ raw: Data) throws -> Data? {
        do {
            let p = try comparisonObject(raw), type = try comparisonString(p, "type")
            guard !completed, events.count < 1024 else { throw ComparisonExecutionError(.providerUnknown) }
            switch type {
            case "system": try comparisonKeys(p, required: ["type", "subtype", "session_id", "tools", "mcp_servers"])
            case "assistant": try comparisonKeys(p, required: ["type", "session_id", "message_id", "text"])
            case "result": try comparisonKeys(p, required: ["type", "session_id", "subtype", "is_error"], optional: ["message_id", "result", "model", "effort", "usage"])
            default: break
            }
            if type == "system" {
                guard session == nil, try comparisonString(p, "subtype") == "init", p["tools"] as? [String] == [],
                      p["mcp_servers"] as? [String] == [] else { throw ComparisonExecutionError(.toolForbidden) }
                session = try comparisonString(p, "session_id"); events.append(.session)
                return nil
            }
            guard session != nil, try comparisonSame(comparisonString(p, "session_id"), session) else { throw ComparisonExecutionError(.providerUnknown) }
            switch type {
            case "assistant":
                message = try comparisonString(p, "message_id"); assistant = try comparisonString(p, "text", limit: 1_048_576, empty: true)
                events.append(.assistantFinal); return Data((assistant ?? "").utf8)
            case "result":
                let subtype = try comparisonString(p, "subtype")
                guard let error = p["is_error"] as? NSNumber, CFGetTypeID(error) == CFBooleanGetTypeID() else { throw ComparisonExecutionError(.providerUnknown) }
                completed = true; model = try comparisonOptionalString(p, "model"); effort = try comparisonOptionalString(p, "effort")
                usage = try comparisonUsage(p["usage"])
                if subtype != "success" || error.boolValue {
                    failure = subtype == "error_max_turns" || subtype == "error_max_budget_usd" ? .limit : .providerUnknown
                    events.append(.providerError)
                } else {
                    guard message != nil, try comparisonSame(comparisonString(p, "message_id"), message),
                          let assistant, Data(try comparisonString(p, "result", limit: 1_048_576, empty: true).utf8) == Data(assistant.utf8) else {
                        throw ComparisonExecutionError(.providerUnknown)
                    }
                    final = Data(assistant.utf8); events.append(.completed)
                }
            case "tool_use", "user_input", "followup": failure = .toolForbidden; events.append(.forbidden); throw ComparisonExecutionError(.toolForbidden)
            default: throw ComparisonExecutionError(.providerUnknown)
            }
            return nil
        } catch {
            failure = (error as? ComparisonExecutionError)?.reason ?? .providerUnknown
            if events.count < 1024 && events.last != .forbidden { events.append(failure == .toolForbidden ? .forbidden : .protocolViolation) }
            throw ComparisonExecutionError(failure ?? .providerUnknown)
        }
    }
    func completion(exitCode: Int32?, duration: Int? = nil) -> ComparisonCompletion {
        .init(response: failure == nil ? final : nil, exitCode: exitCode, protocolComplete: completed && final != nil && failure == nil,
            processExited: exitCode != nil, effectiveModel: model, effectiveEffort: effort,
            toolObservation: failure == .toolForbidden ? .attempted : .none, failure: failure,
            evidence: .init(sessionID: session, events: events, usage: usage, durationMilliseconds: duration))
    }
}

func comparisonObject(_ raw: Data) throws -> [String: Any] {
    guard raw.count <= 1_048_576, let object = try JSONSerialization.jsonObject(with: raw) as? [String: Any] else { throw ComparisonExecutionError(.providerUnknown) }
    try comparisonUniqueKeys(raw)
    return object
}
/// Foundation validates grammar; this iterative pass retains duplicate decoded-key evidence.
private func comparisonUniqueKeys(_ raw: Data) throws {
    struct Frame { var object: Bool; var expectsKey = true; var keys = Set<Data>() }
    let bytes = Array(raw)
    var stack: [Frame] = [], index = 0
    while index < bytes.count {
        switch bytes[index] {
        case 123, 91:
            guard stack.count < 12 else { throw ComparisonExecutionError(.providerUnknown) }
            stack.append(.init(object: bytes[index] == 123))
        case 125, 93: _ = stack.popLast()
        case 58: if !stack.isEmpty { stack[stack.count - 1].expectsKey = false }
        case 44: if !stack.isEmpty { stack[stack.count - 1].expectsKey = true }
        case 34:
            let start = index
            index += 1
            while index < bytes.count {
                if bytes[index] == 34 { break }
                if bytes[index] == 92 { index += 1 }
                index += 1
            }
            guard index < bytes.count else { throw ComparisonExecutionError(.providerUnknown) }
            if let last = stack.last, last.object && last.expectsKey {
                let key = try JSONDecoder().decode(String.self, from: Data(bytes[start...index]))
                guard stack[stack.count - 1].keys.insert(Data(key.utf8)).inserted else { throw ComparisonExecutionError(.providerUnknown) }
            }
        default: break
        }
        index += 1
    }
}
func comparisonString(_ object: [String: Any], _ key: String, limit: Int = 128, empty: Bool = false) throws -> String {
    guard let value = object[key] as? String, (empty || !value.isEmpty), value.utf8.count <= limit,
          empty || !value.unicodeScalars.contains(where: { $0.value < 32 }) else { throw ComparisonExecutionError(.providerUnknown) }
    return value
}
func comparisonOptionalString(_ object: [String: Any], _ key: String) throws -> String? {
    object[key] == nil ? nil : try comparisonString(object, key)
}
func comparisonUsage(_ value: Any?) throws -> ComparisonUsage? {
    guard let value else { return nil }
    guard let object = value as? [String: Any] else { throw ComparisonExecutionError(.providerUnknown) }
    func token(_ key: String) throws -> Int? {
        guard let value = object[key] else { return nil }
        guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID(),
              number.compare(NSNumber(value: number.intValue)) == .orderedSame, (0...1_000_000_000).contains(number.intValue) else { throw ComparisonExecutionError(.providerUnknown) }
        return number.intValue
    }
    return try .init(inputTokens: token("input_tokens"), outputTokens: token("output_tokens"), cachedInputTokens: token("cache_read_input_tokens"))
}
func comparisonFailure(_ object: [String: Any]) throws -> ComparisonFailureReason {
    switch try comparisonString(object, "code") {
    case "authentication_required": .auth
    case "usage_limit": .limit
    default: .providerUnknown
    }
}

func comparisonKeys(_ object: [String: Any], required: Set<String>, optional: Set<String> = []) throws {
    let keys = Set(object.keys)
    guard required.isSubset(of: keys), keys.isSubset(of: required.union(optional)) else { throw ComparisonExecutionError(.providerUnknown) }
}

func comparisonSame(_ value: String, _ expected: String?) -> Bool {
    expected.map { Data(value.utf8) == Data($0.utf8) } ?? false
}
