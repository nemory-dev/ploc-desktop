import CryptoKit
import Foundation

/// Comparison records are a separate local format; existing task and runtime wire enums stay unchanged.
public enum ComparisonSlot: String, Codable, Sendable, CaseIterable { case codex, claude }
public enum ComparisonExecutionState: String, Codable, Sendable, CaseIterable {
    case queued, preparing, running, stopping, exited, failed, cancelled, unknown
    public var isActive: Bool {
        switch self {
        case .queued, .preparing, .running, .stopping: true
        case .exited, .failed, .cancelled, .unknown: false
        }
    }
}
public enum ComparisonFormatState: String, Codable, Sendable { case pending, valid, invalid, responseUnconfirmed }
public enum ComparisonCoverage: String, Codable, Sendable { case missing, partial, complete }
public enum ComparisonInputState: String, Codable, Sendable { case ready, missing, corrupt }
public enum ComparisonDrift: String, Codable, Sendable { case notChecked, unchanged, changed, unavailable }
public enum ComparisonAvailability: String, Codable, Sendable {
    case preparing, running, comparable, degraded, unavailable, cancelled, unknown
}
public enum ComparisonChoice: String, Codable, Sendable, CaseIterable {
    case adoptCodex, adoptClaude, partial, reject, deferDecision
}
public enum ComparisonOutcome: String, Codable, Sendable { case findings, noFindings = "no_findings", abstain }
public enum ComparisonFileRole: String, Codable, Sendable { case code, referenceRule }
public enum ComparisonToolObservation: String, Codable, Sendable, CaseIterable { case none, attempted, executed }
public enum ComparisonFailureReason: String, Codable, Sendable, CaseIterable {
    case unsupportedCapability, auth, toolForbidden, timeout, limit, providerUnknown, outputLimit, storage
    case spawn, nonzeroExit, selectionMismatch
}
public enum ComparisonDispatchPhase: String, Codable, Sendable {
    case notDispatched, ready, launchIntent, cliStarted, promptIntent, promptWritten, turnObserved
}
/// Order matches the seven categories in the UI design's independent truth table.
public enum ComparisonCandidateCategory: String, Codable, Sendable, CaseIterable {
    case findings, noClaims, failed, cancelled, unresolved, resolvedUnknown, active
}

public enum ComparisonSelection: Codable, Equatable, Sendable {
    case providerDefault
    case explicit(String)

    public func matches(reported: String?) -> Bool {
        switch self {
        case .providerDefault: true
        case .explicit(let requested):
            !requested.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                && (reported.map { Data($0.utf8) == Data(requested.utf8) } ?? false)
        }
    }
    var digestBytes: Data {
        switch self {
        case .providerDefault: ComparisonDigest.framed([Data("providerDefault".utf8)])
        case .explicit(let value): ComparisonDigest.framed([Data("explicit".utf8), Data(value.utf8)])
        }
    }
}

public struct ComparisonCandidateSpec: Codable, Sendable {
    public let slot: ComparisonSlot
    public var model: ComparisonSelection
    public var effort: ComparisonSelection
    public init(slot: ComparisonSlot, model: ComparisonSelection = .providerDefault, effort: ComparisonSelection = .providerDefault) {
        self.slot = slot; self.model = model; self.effort = effort
    }
    var digestBytes: Data {
        ComparisonDigest.framed([Data(slot.rawValue.utf8), model.digestBytes, effort.digestBytes])
    }
}

public enum ComparisonDigest {
    public static func hash(_ bytes: Data) -> String {
        SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
    }
    public static func framed(_ fields: [Data]) -> Data {
        var result = Data()
        for field in fields {
            var length = UInt64(field.count).bigEndian
            withUnsafeBytes(of: &length) { result.append(contentsOf: $0) }
            result.append(field)
        }
        return result
    }
    public static func isHash(_ value: String) -> Bool {
        value.utf8.count == 64 && value.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
    }
    public static func pathPrecedes(_ lhs: String, _ rhs: String) -> Bool {
        lhs.utf8.lexicographicallyPrecedes(rhs.utf8)
    }
}

public struct ComparisonInputFile: Codable, Sendable {
    public let path: String
    public let mode: String
    public let blobOID: String
    public let bytes: Data
    public let role: ComparisonFileRole
    public var hash: String { ComparisonDigest.hash(bytes) }
    public init(path: String, mode: String, blobOID: String, bytes: Data, role: ComparisonFileRole = .code) {
        self.path = path; self.mode = mode; self.blobOID = blobOID; self.bytes = bytes; self.role = role
    }
    var digestBytes: Data {
        ComparisonDigest.framed([path, mode, blobOID, String(bytes.count), hash].map { Data($0.utf8) })
    }
}

public struct ComparisonInput: Codable, Sendable {
    public let version: Int
    public let commitOID: String
    public let files: [ComparisonInputFile]
    public let question: String
    public let constraints: String
    public let criteria: String
    public let referenceRulePaths: [String]
    public let templateVersion: String
    public let responseSchemaVersion: Int
    public let sourceRoot: String
    public let capturedAt: Date
    public var snapshotID: String {
        ComparisonDigest.hash(ComparisonDigest.framed([Data("comparison-snapshot-v1".utf8), Data(commitOID.utf8)]
            + files.map(\.digestBytes)))
    }
    public var inputID: String {
        ComparisonDigest.hash(ComparisonDigest.framed([
            Data("comparison-input-v1".utf8), Data(snapshotID.utf8), Data(question.utf8), Data(constraints.utf8), Data(criteria.utf8),
            ComparisonDigest.framed(referenceRulePaths.map { Data($0.utf8) }), Data(templateVersion.utf8), Data(String(responseSchemaVersion).utf8)
        ]))
    }
    public init(commitOID: String, files: [ComparisonInputFile], question: String, constraints: String = "", criteria: String,
                referenceRulePaths: [String]? = nil, templateVersion: String = "comparison-prompt-v1", responseSchemaVersion: Int = 1,
                sourceRoot: String, capturedAt: Date = Date()) {
        version = 1; self.commitOID = commitOID
        self.files = files.sorted { ComparisonDigest.pathPrecedes($0.path, $1.path) }
        self.question = question; self.constraints = constraints; self.criteria = criteria
        self.referenceRulePaths = referenceRulePaths ?? files.filter { $0.role == .referenceRule }.map(\.path)
        self.templateVersion = templateVersion; self.responseSchemaVersion = responseSchemaVersion
        self.sourceRoot = sourceRoot; self.capturedAt = capturedAt
    }
}

public struct ComparisonPlan: Sendable {
    public let input: ComparisonInput
    public let codex: ComparisonCandidateSpec
    public let claude: ComparisonCandidateSpec
    public let timeoutSeconds: Int
    public let policyVersion: String
    public var digest: String {
        ComparisonDigest.hash(ComparisonDigest.framed([Data("comparison-plan-v1".utf8), Data(input.inputID.utf8),
            codex.digestBytes, claude.digestBytes, Data(policyVersion.utf8), Data(String(timeoutSeconds).utf8)]))
    }
    public init(input: ComparisonInput, codex: ComparisonCandidateSpec = .init(slot: .codex),
                claude: ComparisonCandidateSpec = .init(slot: .claude), timeoutSeconds: Int = 300,
                policyVersion: String = "comparison-tool0-v1") {
        self.input = input; self.codex = codex; self.claude = claude
        self.timeoutSeconds = timeoutSeconds; self.policyVersion = policyVersion
    }
}

public struct ComparisonAttempt: Codable, Sendable, Identifiable {
    public let id: UUID
    public let generation: UUID
    public var spec: ComparisonCandidateSpec
    public var execution = ComparisonExecutionState.queued
    public var format = ComparisonFormatState.pending
    public var coverage = ComparisonCoverage.missing
    public var dispatchPhase = ComparisonDispatchPhase.notDispatched
    public var failure: ComparisonFailureReason?
    public var toolObservation = ComparisonToolObservation.none
    public var capabilityAttested = false
    /// Historical identity captured for this attempt, never re-evaluated using today's CLI settings.
    public var attestationIdentity: String?
    public var effectiveModel: String?
    public var effectiveEffort: String?
    public var responseHash: String?
    public var outcome: ComparisonOutcome?
    public var claimIDs: [String] = []
    public var processResolved = false
    public var cancelRequested = false
    public var selectionVerified: Bool { spec.model.matches(reported: effectiveModel) && spec.effort.matches(reported: effectiveEffort) }
    public var isUsable: Bool {
        guard execution == .exited, format == .valid, coverage == .complete, failure == nil,
              toolObservation == .none, capabilityAttested, attestationIdentity?.isEmpty == false,
              selectionVerified, responseHash.map(ComparisonDigest.isHash) == true else { return false }
        switch outcome {
        case .findings: return !claimIDs.isEmpty && claimIDs.count <= 32 && Set(claimIDs).count == claimIDs.count
        case .noFindings, .abstain: return claimIDs.isEmpty
        case nil: return false
        }
    }
    public var category: ComparisonCandidateCategory {
        switch execution {
        case .queued, .preparing, .running, .stopping: return .active
        case .unknown: return processResolved ? .resolvedUnknown : .unresolved
        case .cancelled: return .cancelled
        case .failed: return .failed
        case .exited:
            guard isUsable else { return .failed }
            return outcome == .findings ? .findings : .noClaims
        }
    }
    public init(id: UUID = UUID(), generation: UUID = UUID(), spec: ComparisonCandidateSpec) {
        self.id = id; self.generation = generation; self.spec = spec
    }
}

public struct ComparisonClaimTarget: Codable, Hashable, Sendable {
    public let slot: ComparisonSlot
    public let attemptID: UUID
    public let outputHash: String
    public let claimID: String
    public init(slot: ComparisonSlot, attemptID: UUID, outputHash: String, claimID: String) {
        self.slot = slot; self.attemptID = attemptID; self.outputHash = outputHash; self.claimID = claimID
    }
}
public enum ComparisonCommandKind: String, Codable, Sendable { case start, cancel, decide }
public struct ComparisonReceipt: Codable, Sendable {
    public let commandID: UUID
    public let payloadHash: String
    public let acceptedRevision: UInt64
    public let comparisonID: UUID
    public let kind: ComparisonCommandKind
    public let slot: ComparisonSlot?
    public let accepted: Bool
    public let reason: String?
    public init(commandID: UUID, payloadHash: String, acceptedRevision: UInt64, comparisonID: UUID,
                kind: ComparisonCommandKind, slot: ComparisonSlot? = nil, accepted: Bool, reason: String? = nil) {
        self.commandID = commandID; self.payloadHash = payloadHash; self.acceptedRevision = acceptedRevision
        self.comparisonID = comparisonID; self.kind = kind; self.slot = slot; self.accepted = accepted; self.reason = reason
    }
}
public struct ComparisonDecision: Codable, Sendable, Identifiable {
    public let id: UUID
    public let revision: UInt64
    public let choice: ComparisonChoice
    public let targets: [ComparisonClaimTarget]
    public let reason: String
    public let drift: ComparisonDrift
    public let driftObservedAt: Date
    public let historicalSnapshotAcknowledged: Bool
    public let createdAt: Date
    public let supersedes: UUID?
    public init(id: UUID = UUID(), revision: UInt64, choice: ComparisonChoice, targets: [ComparisonClaimTarget] = [],
                reason: String, drift: ComparisonDrift, driftObservedAt: Date, historicalSnapshotAcknowledged: Bool,
                createdAt: Date = Date(), supersedes: UUID? = nil) {
        self.id = id; self.revision = revision; self.choice = choice; self.targets = targets; self.reason = reason
        self.drift = drift; self.driftObservedAt = driftObservedAt; self.historicalSnapshotAcknowledged = historicalSnapshotAcknowledged
        self.createdAt = createdAt; self.supersedes = supersedes
    }
}
public struct ComparisonRecord: Codable, Sendable, Identifiable {
    public let version: Int
    public let id: UUID
    public let parentComparisonID: UUID?
    public let inputID: String
    public let snapshotID: String
    public let planDigest: String
    public let commitOID: String
    public let sourceRoot: String
    public let question: String
    public let timeoutSeconds: Int
    public let policyVersion: String
    public let createdAt: Date
    public var revision: UInt64 = 0
    public var codex: ComparisonAttempt
    public var claude: ComparisonAttempt
    public var drift = ComparisonDrift.notChecked
    public var driftObservedAt: Date?
    public var receipts: [ComparisonReceipt] = []
    public var decisions: [ComparisonDecision] = []
    public init(id: UUID = UUID(), parentComparisonID: UUID? = nil, plan: ComparisonPlan,
                codex: ComparisonAttempt? = nil, claude: ComparisonAttempt? = nil, createdAt: Date = Date()) {
        version = 1; self.id = id; self.parentComparisonID = parentComparisonID
        inputID = plan.input.inputID; snapshotID = plan.input.snapshotID; planDigest = plan.digest
        commitOID = plan.input.commitOID; sourceRoot = plan.input.sourceRoot; question = plan.input.question
        timeoutSeconds = plan.timeoutSeconds; policyVersion = plan.policyVersion; self.createdAt = createdAt
        self.codex = codex ?? .init(spec: plan.codex); self.claude = claude ?? .init(spec: plan.claude)
    }
    public subscript(slot: ComparisonSlot) -> ComparisonAttempt {
        get { slot == .codex ? codex : claude }
        set { if slot == .codex { codex = newValue } else { claude = newValue } }
    }
}

public enum ComparisonBlockReason: String, Sendable { case storage, inputMissing, evidenceCorrupt, active, unresolvedProcess }
public struct ComparisonProjection: Sendable {
    public let record: ComparisonRecord
    public let availability: ComparisonAvailability
    public let usableCount: Int
    public let drift: ComparisonDrift
    public let allowedChoices: Set<ComparisonChoice>
    public let blockReason: ComparisonBlockReason?
    public static func derive(record: ComparisonRecord, inputState: ComparisonInputState = .ready,
                              outputCorrupt: Bool = false, storageBlocked: Bool = false) -> Self {
        let attempts = [record.codex, record.claude]
        let categories = attempts.map(\.category)
        let usable = attempts.filter(\.isUsable)
        var availability: ComparisonAvailability
        if categories.contains(.unresolved) || categories.contains(.resolvedUnknown) { availability = .unknown }
        else if categories.contains(.active) {
            availability = attempts.contains { $0.execution == .running || $0.execution == .stopping } ? .running : .preparing
        } else if usable.count == 2 { availability = .comparable }
        else if usable.count == 1 { availability = .degraded }
        else if categories.allSatisfy({ $0 == .cancelled }) { availability = .cancelled }
        else { availability = .unavailable }
        let block: ComparisonBlockReason?
        if storageBlocked { block = .storage }
        else if inputState == .corrupt || outputCorrupt { block = .evidenceCorrupt }
        else if inputState == .missing { block = .inputMissing }
        else if categories.contains(.unresolved) { block = .unresolvedProcess }
        else if categories.contains(.active) { block = .active }
        else { block = nil }
        var choices = Set<ComparisonChoice>()
        if block == nil {
            choices.insert(.deferDecision)
            if availability == .comparable || availability == .degraded {
                choices.insert(.reject)
                if usable.contains(where: { !$0.claimIDs.isEmpty }) { choices.insert(.partial) }
            }
            if availability == .comparable { choices.formUnion([.adoptCodex, .adoptClaude]) }
        }
        return .init(record: record, availability: availability, usableCount: usable.count, drift: record.drift,
                     allowedChoices: choices, blockReason: block)
    }
}
