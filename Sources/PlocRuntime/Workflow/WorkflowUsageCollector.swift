import Foundation
import PlocCore
import PlocRuntimeProtocol

public enum WorkflowUsageScope: String, Codable, Sendable { case codexSessionCumulative, claudeFinal }
public enum WorkflowUsageReason: String, Codable, Sendable {
    case missingUsage, malformedUsage, foreignScope, counterReset, startScopeUnverified, finalScopeUnverified
    case observationOverflow, conflictingResult
}

/// The original dispatch and binding digest include role, registration and command identity.
/// A provider session name alone is never an attribution key.
public struct WorkflowUsageAttribution: Codable, Equatable, Sendable {
    public let dispatch: WorkflowDispatch
    public let storageID: UUID
    public let serviceEpoch: UUID
    public internal(set) var runtime: WorkflowRuntimeReference?
    public let bindingDigest: String
}

public struct WorkflowUsageSample: Codable, Equatable, Sendable {
    public let sequence: Int
    public let timestamp: Date
    public let sourceDigest: String
    /// Provider field names and integers only. No output, tool arguments or arbitrary JSON keys.
    public let total: [String: Int64]
    public let last: [String: Int64]
    public let modelContextWindow: Int64?
    public let malformed: Bool
}

public struct WorkflowUsageRecord: Codable, Equatable, Sendable {
    public let version: Int
    public internal(set) var attribution: WorkflowUsageAttribution
    public let source: WorkflowEvidenceSource
    public let scope: WorkflowUsageScope
    public let counterEpoch: UUID
    public internal(set) var sessionID: String?
    public internal(set) var turnID: String?
    public internal(set) var effectiveModel: String?
    /// Thread configuration is not attestation of the model that handled each request.
    public internal(set) var reportedModel: String?
    /// nil preserves historical records and their original encoding/hash.
    public internal(set) var configurationEvidence: WorkflowConfigurationEvidence?
    /// Settings observed at the complete outbound turn/prompt write, not copied from study declarations.
    public internal(set) var modelRequest: WorkflowModelRequest?
    public internal(set) var freshSession = false
    public internal(set) var startConfirmed = false
    public internal(set) var finalBoundary = false
    public internal(set) var samples: [WorkflowUsageSample] = []
    public internal(set) var reasons: [WorkflowUsageReason] = []

    /// Completeness applies to the pinned synthetic oracle, not actual CLI/subagent scope or billing.
    public func report() throws -> WorkflowUsageReport {
        guard version == 1, source == .synthetic, WorkflowDigest.isValid(attribution.bindingDigest), samples.count <= 64,
              Set(reasons).count == reasons.count,
              [sessionID, turnID, effectiveModel, reportedModel].compactMap({ $0 }).allSatisfy(WorkflowUsageCollector.validID),
              scope == (attribution.dispatch.attempt.provider == .codex ? .codexSessionCumulative : .claudeFinal)
        else { throw RuntimeFailure.storageBlocked }
        try configurationEvidence?.validate(role: attribution.dispatch.attempt.role)
        try modelRequest?.validate(provider: attribution.dispatch.attempt.provider)
        for (index, sample) in samples.enumerated() {
            guard sample.sequence == index + 1, sample.timestamp.timeIntervalSince1970.isFinite,
                  WorkflowDigest.isValid(sample.sourceDigest) else { throw RuntimeFailure.storageBlocked }
            try WorkflowUsageCollector.validateRaw(sample.total, scope: scope)
            try WorkflowUsageCollector.validateRaw(sample.last, scope: scope)
            guard sample.modelContextWindow.map({ $0 >= 0 }) ?? true,
                  !sample.malformed || reasons.contains(.malformedUsage) else { throw RuntimeFailure.storageBlocked }
            if !sample.malformed {
                _ = try WorkflowUsageCollector.counts(sample.total, scope: scope)
                if scope == .codexSessionCumulative { _ = try WorkflowUsageCollector.counts(sample.last, scope: scope) }
            }
        }
        var reasons = reasons
        func add(_ reason: WorkflowUsageReason) { if !reasons.contains(reason) { reasons.append(reason) } }
        if samples.isEmpty { add(.missingUsage) }
        if !freshSession || !startConfirmed { add(.startScopeUnverified) }
        if !finalBoundary { add(.finalScopeUnverified) }
        let invalid = reasons.contains { ![.missingUsage, .startScopeUnverified, .finalScopeUnverified].contains($0) }
        let counts = try invalid ? nil : samples.last.map { try WorkflowUsageCollector.counts($0.total, scope: scope) }
        let complete = reasons.isEmpty && counts != nil
        // An unknown baseline never attributes the whole resumed session to this attempt.
        let observed = invalid || !freshSession ? nil : counts?.input
        return .init(record: self, inputTokens: complete ? counts?.input : nil, observedInputTokens: observed,
            outputTokens: complete ? counts?.output : nil, cachedInputTokens: complete ? counts?.cacheRead : nil,
            cacheWriteInputTokens: complete ? counts?.cacheWrite : nil, reasoningOutputTokens: complete ? counts?.reasoning : nil,
            coverage: complete ? .complete : observed == nil ? .unknown : .partial, reasons: reasons)
    }
}

public struct WorkflowUsageReport: Equatable, Sendable {
    public let record: WorkflowUsageRecord
    public let inputTokens: Int64?
    public let observedInputTokens: Int64?
    public let outputTokens: Int64?
    public let cachedInputTokens: Int64?
    public let cacheWriteInputTokens: Int64?
    public let reasoningOutputTokens: Int64?
    public let coverage: WorkflowCoverage
    public let reasons: [WorkflowUsageReason]
}

/// Bounded synchronous observation only. Provider callbacks never do I/O or await an actor.
/// The host persists snapshots outside the approval writer, including before collection returns.
final class WorkflowUsageCollector: @unchecked Sendable {
    private let lock = NSLock()
    private let storageLock = NSLock()
    private var value: WorkflowUsageRecord
    private var persisted: WorkflowUsageRecord?
    private struct Envelope: Codable { let record: WorkflowUsageRecord; let digest: String }
    init(attribution: WorkflowUsageAttribution, scope: WorkflowUsageScope, configurationEvidence: WorkflowConfigurationEvidence? = nil) {
        value = .init(version: 1, attribution: attribution, source: .synthetic, scope: scope, counterEpoch: UUID(),
            configurationEvidence: configurationEvidence)
    }
    func snapshot() -> WorkflowUsageRecord { lock.withLock { value } }
    func modelRequestSent(_ request: WorkflowModelRequest) {
        lock.withLock {
            guard (try? request.validate(provider: value.attribution.dispatch.attempt.provider)) != nil,
                  value.modelRequest == nil || value.modelRequest == request else { add(.conflictingResult); return }
            value.modelRequest = request
        }
    }
    func bind(_ context: RuntimeExecutionContext) throws {
        try lock.withLock {
            let runtime = WorkflowRuntimeReference(workspaceID: context.workspaceID, runID: context.run.id, generation: context.run.generation)
            guard value.attribution.storageID == context.storageID, value.attribution.serviceEpoch == context.serviceEpoch,
                  value.attribution.runtime == nil || value.attribution.runtime == runtime else { throw WorkflowAdapterError.invalidBinding }
            value.attribution.runtime = runtime
        }
    }
    func openSession(_ id: String, fresh: Bool, model: String?) {
        lock.withLock {
            guard Self.validID(id), model == nil || Self.validID(model!), value.sessionID == nil || value.sessionID == id
            else { add(.foreignScope); return }
            value.sessionID = id; value.freshSession = fresh; value.reportedModel = model
        }
    }
    func confirmTurn(_ id: String) {
        lock.withLock {
            guard Self.validID(id), value.turnID == nil || value.turnID == id else { add(.foreignScope); return }
            value.turnID = id; value.startConfirmed = true
        }
    }
    func codexUsage(_ params: [String: Any]) {
        lock.withLock {
            guard value.scope == .codexSessionCumulative, let sessionID = value.sessionID,
                  params["threadId"] as? String == sessionID,
                  let turn = params["turnId"] as? String, Self.validID(turn), value.turnID == nil || value.turnID == turn
            else { add(.foreignScope); return }
            value.turnID = turn
            if value.finalBoundary { add(.finalScopeUnverified) }
            do {
                guard let usage = params["tokenUsage"] as? [String: Any] else { throw RuntimeFailure.malformed }
                let rawTotal = try Self.numeric(usage["total"], fields: Self.codexFields)
                let rawLast = try Self.numeric(usage["last"], fields: Self.codexFields)
                let total = rawTotal.values, last = rawLast.values
                var malformed = rawTotal.malformed || rawLast.malformed
                var window: Int64?
                do {
                    _ = try Self.counts(total, scope: value.scope); _ = try Self.counts(last, scope: value.scope)
                    window = try Self.integer(usage["modelContextWindow"])
                } catch { malformed = true }
                if malformed { add(.malformedUsage) }
                let digest = WorkflowDigest.hash(try JSONSerialization.data(withJSONObject: params, options: [.sortedKeys]))
                if let previous = value.samples.last {
                    if previous.total == total && previous.last == last && previous.modelContextWindow == window && previous.malformed == malformed { return }
                    if previous.total.contains(where: { key, old in total[key].map { $0 < old } ?? false }) { add(.counterReset) }
                }
                append(total: total, last: last, window: window, digest: digest, malformed: malformed)
            } catch { add(.malformedUsage) }
        }
    }
    func codexCompleted(status: String) {
        lock.withLock { value.finalBoundary = status == "completed" }
    }
    func claudeResult(_ bytes: Data, sessionID: String, truncated: Bool) {
        lock.withLock {
            guard value.scope == .claudeFinal, !truncated, bytes.count <= 1_048_576 else { add(.malformedUsage); return }
            do {
                guard let result = try JSONSerialization.jsonObject(with: bytes) as? [String: Any],
                      result["type"] as? String == "result", result["session_id"] as? String == sessionID, Self.validID(sessionID),
                      let status = result["subtype"] as? String, status == "success" || status.hasPrefix("error_"),
                      let error = result["is_error"],
                      (try JSONDecoder().decode(Bool.self, from: JSONSerialization.data(withJSONObject: error, options: [.fragmentsAllowed]))) == (status != "success")
                else { add(.foreignScope); return }
                guard value.sessionID == nil || value.sessionID == sessionID else { add(.foreignScope); return }
                value.sessionID = sessionID; value.freshSession = true; value.startConfirmed = true
                if let model = result["model"] {
                    guard let model = model as? String, Self.validID(model) else { throw RuntimeFailure.malformed }
                    value.effectiveModel = model
                }
                guard let usage = result["usage"] as? [String: Any] else { add(.missingUsage); return }
                let raw = try Self.numeric(usage, fields: Self.claudeFields)
                var total = raw.values, malformed = raw.malformed
                do {
                    if let rawDetails = usage["output_tokens_details"] {
                        guard let details = rawDetails as? [String: Any] else { throw RuntimeFailure.malformed }
                        if let reasoning = try Self.integer(details["thinking_tokens"]) { total["output_tokens_details.thinking_tokens"] = reasoning }
                    }
                    _ = try Self.counts(total, scope: value.scope)
                } catch { malformed = true }
                if malformed { add(.malformedUsage) }
                let digest = WorkflowDigest.hash(bytes)
                if let previous = value.samples.last {
                    if previous.sourceDigest != digest { add(.conflictingResult) }
                    return
                }
                append(total: total, last: [:], window: nil, digest: digest, malformed: malformed); value.finalBoundary = true
            } catch { add(.malformedUsage) }
        }
    }
    private func append(total: [String: Int64], last: [String: Int64], window: Int64?, digest: String, malformed: Bool) {
        guard value.samples.count < 64 else { add(.observationOverflow); return }
        value.samples.append(.init(sequence: value.samples.count + 1, timestamp: Date(), sourceDigest: digest,
                                   total: total, last: last, modelContextWindow: window, malformed: malformed))
    }
    private func add(_ reason: WorkflowUsageReason) { if !value.reasons.contains(reason) { value.reasons.append(reason) } }

    func persist(at url: URL, validate: @Sendable () throws -> Void) throws {
        try storageLock.withLock {
            try validate()
            let snapshot = snapshot()
            if let persisted {
                guard try Self.read(at: url) == persisted else { throw RuntimeFailure.storageBlocked }
                if persisted == snapshot { return }
            } else if try RuntimeStoragePolicy.exists(url) { throw RuntimeFailure.conflict }
            _ = try snapshot.report()
            try RuntimeStoragePolicy.write(Envelope(record: snapshot, digest: WorkflowDigest.hash(WorkflowDigest.encode(snapshot))), at: url)
            try validate(); persisted = snapshot
        }
    }
    static func read(at url: URL) throws -> WorkflowUsageRecord {
        let envelope = try RuntimeStoragePolicy.read(Envelope.self, at: url)
        guard envelope.digest == (try WorkflowDigest.hash(WorkflowDigest.encode(envelope.record))) else { throw RuntimeFailure.storageBlocked }
        _ = try envelope.record.report(); return envelope.record
    }
    static func validID(_ id: String) -> Bool { !id.isEmpty && id.utf8.count <= 4096 && !id.contains("\0") }
    private static let codexFields = ["inputTokens", "outputTokens", "cachedInputTokens", "cacheWriteInputTokens", "reasoningOutputTokens", "totalTokens"]
    private static let claudeFields = ["input_tokens", "output_tokens", "cache_creation_input_tokens", "cache_read_input_tokens"]
    private static func numeric(_ object: Any?, fields: [String]) throws -> (values: [String: Int64], malformed: Bool) {
        guard let object = object as? [String: Any] else { throw RuntimeFailure.malformed }
        var result: [String: Int64] = [:]
        var malformed = false
        for field in fields {
            do { if let number = try integer(object[field]) { result[field] = number } }
            catch { malformed = true }
        }
        return (result, malformed)
    }
    private static func integer(_ value: Any?) throws -> Int64? {
        guard let value, !(value is NSNull) else { return nil }
        let number = try JSONDecoder().decode(Int64.self, from: JSONSerialization.data(withJSONObject: value, options: [.fragmentsAllowed]))
        guard number >= 0 else { throw RuntimeFailure.malformed }; return number
    }
    struct Counts { let input: Int64; let output: Int64; let cacheRead: Int64; let cacheWrite: Int64?; let reasoning: Int64? }
    static func validateRaw(_ fields: [String: Int64], scope: WorkflowUsageScope) throws {
        let allowed = scope == .codexSessionCumulative ? codexFields : claudeFields + ["output_tokens_details.thinking_tokens"]
        guard fields.keys.allSatisfy(allowed.contains), fields.values.allSatisfy({ $0 >= 0 }) else { throw RuntimeFailure.malformed }
    }
    static func counts(_ fields: [String: Int64], scope: WorkflowUsageScope) throws -> Counts {
        try validateRaw(fields, scope: scope)
        func required(_ key: String) throws -> Int64 { guard let value = fields[key] else { throw RuntimeFailure.malformed }; return value }
        func sum(_ a: Int64, _ b: Int64) throws -> Int64 {
            let result = a.addingReportingOverflow(b); guard !result.overflow else { throw RuntimeFailure.malformed }; return result.partialValue
        }
        if scope == .codexSessionCumulative {
            let input = try required("inputTokens"), output = try required("outputTokens"), cached = try required("cachedInputTokens")
            let reasoning = try required("reasoningOutputTokens")
            guard cached <= input, reasoning <= output, try required("totalTokens") == sum(input, output),
                  fields["cacheWriteInputTokens"].map({ $0 <= input }) ?? true else { throw RuntimeFailure.malformed }
            return .init(input: input, output: output, cacheRead: cached, cacheWrite: fields["cacheWriteInputTokens"], reasoning: reasoning)
        }
        let cached = try required("cache_read_input_tokens"), written = try required("cache_creation_input_tokens")
        let input = try sum(sum(required("input_tokens"), cached), written), output = try required("output_tokens")
        let reasoning = fields["output_tokens_details.thinking_tokens"]
        guard reasoning.map({ $0 <= output }) ?? true else { throw RuntimeFailure.malformed }
        return .init(input: input, output: output, cacheRead: cached, cacheWrite: written, reasoning: reasoning)
    }
}

struct WorkflowUsageExecution: RuntimeExecution {
    let base: any RuntimeExecution
    let collector: WorkflowUsageCollector
    let persist: @Sendable () throws -> Void
    func prepare(runID: UUID, generation: UUID) async throws -> any PreparedRuntimeExecution { throw RuntimeFailure.invalidScope }
    func prepare(context: RuntimeExecutionContext) async throws -> any PreparedRuntimeExecution {
        try collector.bind(context); try persist()
        return try await WorkflowUsagePrepared(base: base.prepare(context: context), persist: persist)
    }
}
private struct WorkflowUsagePrepared: PreparedRuntimeExecution {
    let base: any PreparedRuntimeExecution
    let persist: @Sendable () throws -> Void
    var identity: RuntimeProcessRecord { base.identity }
    var sessionID: String? { base.sessionID }
    var responseCursor: RuntimeResponseCursor? { base.responseCursor }
    var terminal: (any RuntimeTerminalController)? { base.terminal }
    func start() throws { try base.start() }
    func collect() async throws -> RuntimeExecutionResult {
        let result: RuntimeExecutionResult
        do { result = try await base.collect() }
        catch { try persist(); throw error }
        try persist(); return result
    }
    func interrupt() async { await base.interrupt() }
    func stop() -> Bool { base.stop() }
}
