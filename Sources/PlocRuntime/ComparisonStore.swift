import Darwin
import Foundation
import PlocCore

public enum ComparisonStoreError: Error, Equatable, Sendable {
    case storageBlocked, conflict, quota, corrupt, unsupportedVersion, readOnly, missing
}

enum ComparisonStoreFaultPoint: Sendable { case afterArtifactSync, beforeControlRename, afterControlRename, beforeDirectorySync, readback }

public struct ComparisonStoreLimits: Sendable {
    public let maxComparisons: Int
    public let totalBytes: Int
    public let controlReserveBytes: Int
    public let newComparisonBytes: Int
    public init(maxComparisons: Int = 128, totalBytes: Int = 256 * 1_024 * 1_024,
                controlReserveBytes: Int = 8 * 1_024 * 1_024, newComparisonBytes: Int = 8 * 1_024 * 1_024) {
        self.maxComparisons = maxComparisons; self.totalBytes = totalBytes
        self.controlReserveBytes = controlReserveBytes; self.newComparisonBytes = newComparisonBytes
    }
}

public struct ComparisonArtifactReference: Codable, Sendable {
    public var sequence: UInt64 = 0
    public var byteCount = 0
    public var frameByteCount = 0
    public var framesHash = ComparisonDigest.hash(Data())
    public var responseHash: String?
    public var responseBytes: Int?
    public var evidenceHash: String?
    public var claimsHash: String?
}

/// A single control replacement commits record, artifacts, receipts and decisions together.
public struct ComparisonStoredControl: Codable, Sendable {
    public let version: Int
    public var record: ComparisonRecord
    public var codex = ComparisonArtifactReference()
    public var claude = ComparisonArtifactReference()
    public var codexProcess: ComparisonProcessEvidence?
    public var claudeProcess: ComparisonProcessEvidence?
    init(record: ComparisonRecord) { version = 1; self.record = record }
    public subscript(slot: ComparisonSlot) -> ComparisonArtifactReference {
        get { slot == .codex ? codex : claude }
        set { if slot == .codex { codex = newValue } else { claude = newValue } }
    }
    public func process(_ slot: ComparisonSlot) -> ComparisonProcessEvidence? { slot == .codex ? codexProcess : claudeProcess }
    mutating func setProcess(_ value: ComparisonProcessEvidence, slot: ComparisonSlot) {
        if slot == .codex { codexProcess = value } else { claudeProcess = value }
    }
}

public struct ComparisonStoredOutput: Sendable {
    public let chunks: Data
    public let response: Data?
    public let hasOrphanTail: Bool
    public let evidence: ComparisonProviderEvidence?
    public let claims: Data?
}

/// Synchronous filesystem transactions, serialized independently of the engine's suspension points.
/// No lock or file transaction spans an await. The lifetime lease permits exactly one writer.
public final class ComparisonStore: @unchecked Sendable {
    public let directory: URL
    public let readOnly: Bool
    private let mutex = NSRecursiveLock()
    private let limits: ComparisonStoreLimits
    private let owner: Owner
    private var lease: WorkspaceLease?
    private var directories: [String: DirectoryIdentity] = [:]
    private var blocked = false
    private var closed = false
    private var pending: Pending?
    private let fault: @Sendable (ComparisonStoreFaultPoint) throws -> Void
    private struct Pending {
        let control: ComparisonStoredControl
        let expectedRevision: UInt64?
        let priorControlHash: String?
    }
    private struct Owner: Codable, Equatable { let version: Int; let storageID: UUID; let identity: DirectoryIdentity }

    public var storageBlocked: Bool { mutex.lock(); defer { mutex.unlock() }; return blocked }

    public static func open(directory: URL, readOnly: Bool = false, limits: ComparisonStoreLimits = .init()) throws -> ComparisonStore {
        try .init(directory: directory, readOnly: readOnly, limits: limits, fault: { _ in })
    }
    static func open(directory: URL, readOnly: Bool = false, limits: ComparisonStoreLimits = .init(),
                     fault: @escaping @Sendable (ComparisonStoreFaultPoint) throws -> Void) throws -> ComparisonStore {
        try .init(directory: directory, readOnly: readOnly, limits: limits, fault: fault)
    }
    private init(directory: URL, readOnly: Bool, limits: ComparisonStoreLimits,
                 fault: @escaping @Sendable (ComparisonStoreFaultPoint) throws -> Void) throws {
        guard (1...128).contains(limits.maxComparisons), limits.totalBytes > 0, limits.totalBytes <= 256 * 1_024 * 1_024,
              limits.controlReserveBytes >= 0, limits.newComparisonBytes > 0,
              limits.controlReserveBytes <= limits.totalBytes - limits.newComparisonBytes else { throw ComparisonStoreError.quota }
        self.directory = directory; self.readOnly = readOnly; self.limits = limits; self.fault = fault
        if !readOnly { try ComparisonStoreFiles.makeDirectory(directory) }
        let identity = try DirectoryIdentity.capture(directory)
        let ownerURL = directory.appendingPathComponent("owner.json")
        let acquired: WorkspaceLease?
        if readOnly { acquired = nil }
        else {
            let lockURL = directory.appendingPathComponent("locks")
            // Validate the lock directory before WorkspaceLease, which is also used by existing source writers.
            // Initialization of an empty store is the only path that may create this directory.
            if try ComparisonStoreFiles.exists(ownerURL) { _ = try DirectoryIdentity.capture(lockURL) }
            else {
                guard try FileManager.default.contentsOfDirectory(atPath: directory.path).isEmpty else { throw ComparisonStoreError.corrupt }
                try ComparisonStoreFiles.makeDirectory(lockURL)
            }
            acquired = try WorkspaceLease(directory: directory, lockDirectory: lockURL)
        }
        do {
            if try ComparisonStoreFiles.exists(ownerURL) {
                let value = try JSONDecoder().decode(Owner.self, from: ComparisonStoreFiles.read(ownerURL, limit: 4_096))
                guard value.version == 1 else { throw ComparisonStoreError.unsupportedVersion }
                guard value.identity == identity else { throw ComparisonStoreError.corrupt }
                owner = value
                _ = try DirectoryIdentity.capture(directory.appendingPathComponent("runs"))
            } else {
                guard !readOnly else { throw ComparisonStoreError.missing }
                owner = Owner(version: 1, storageID: UUID(), identity: identity)
                try ComparisonStoreFiles.writeNew(Self.encode(owner), to: ownerURL)
                try ComparisonStoreFiles.makeDirectory(directory.appendingPathComponent("runs"))
                try ComparisonStoreFiles.sync(directory)
            }
            lease = acquired
            directories[directory.path] = identity
            let runs = directory.appendingPathComponent("runs")
            directories[runs.path] = try DirectoryIdentity.capture(runs)
        } catch { acquired?.release(); throw error }
    }
    public func close() {
        mutex.lock(); defer { mutex.unlock() }
        closed = true; lease?.release(); lease = nil
    }
    deinit { lease?.release() }

    public func comparisonIDs() throws -> [UUID] { try access { try ids() } }
    public func load(_ id: UUID) throws -> ComparisonStoredControl { try access { try readControl(id) } }
    public func preparedInput(_ id: UUID) throws -> PreparedComparisonInput {
        try access {
            let control = try readControl(id)
            return try verifiedInput(control)
        }
    }
    public func queryReceipt(_ id: UUID, payloadHash: String? = nil) throws -> ComparisonReceipt? {
        try access {
            var found: ComparisonReceipt?
            for comparisonID in try ids() {
                // Receipt lookup remains possible when a referenced raw artifact is damaged.
                let record = try readControl(comparisonID, verifyArtifacts: false).record
                for receipt in record.receipts where receipt.commandID == id {
                    guard found == nil else { throw ComparisonStoreError.corrupt }
                    if let payloadHash, payloadHash != receipt.payloadHash { throw ComparisonStoreError.conflict }
                    found = receipt
                }
            }
            return found
        }
    }

    /// Validated control metadata only. Callers must keep evidence/decisions blocked if load() failed.
    public func metadata(_ id: UUID) throws -> ComparisonStoredControl {
        try access { try readControl(id, verifyArtifacts: false) }
    }

    @discardableResult public func create(record: ComparisonRecord, prepared: PreparedComparisonInput) throws -> ComparisonStoredControl {
        try access(writing: true) {
            guard record.revision == 0, record.inputID == prepared.input.inputID, record.snapshotID == prepared.input.snapshotID,
                  record.planDigest == ComparisonPlan(input: prepared.input, codex: record.codex.spec, claude: record.claude.spec,
                    timeoutSeconds: record.timeoutSeconds, policyVersion: record.policyVersion).digest else { throw ComparisonStoreError.conflict }
            let control = ComparisonStoredControl(record: record)
            try validate(control)
            for receipt in record.receipts {
                if try queryReceipt(receipt.commandID) != nil { throw ComparisonStoreError.conflict }
            }
            guard try ids().count < limits.maxComparisons else { throw ComparisonStoreError.quota }
            try checkSpace(additional: limits.newComparisonBytes, useReserve: false)
            let run = runDirectory(record.id)
            guard try !ComparisonStoreFiles.exists(run) else { throw ComparisonStoreError.conflict }
            try ComparisonStoreFiles.makeDirectory(run); try track(run)
            _ = try prepared.copy(to: run.appendingPathComponent("input"))
            let candidates = run.appendingPathComponent("candidates")
            try ComparisonStoreFiles.makeDirectory(candidates); try track(candidates)
            for slot in ComparisonSlot.allCases {
                let slotURL = candidates.appendingPathComponent(slot.rawValue)
                try ComparisonStoreFiles.makeDirectory(slotURL); try track(slotURL)
            }
            try ComparisonStoreFiles.sync(candidates)
            try ComparisonStoreFiles.sync(run)
            try ComparisonStoreFiles.sync(directory.appendingPathComponent("runs"))
            try save(control, expectedRevision: nil)
            return control
        }
    }

    public func commit(record: ComparisonRecord, expectedRevision: UInt64) throws {
        try access(writing: true) {
            var control = try readControl(record.id)
            try validateTransition(from: control.record, to: record, expectedRevision: expectedRevision)
            control.record = record
            try validate(control)
            try save(control, expectedRevision: expectedRevision)
        }
    }

    /// READY identity and launch intent share the same atomic commit point, before GO.
    public func commitLaunchIntent(record: ComparisonRecord, expectedRevision: UInt64,
                                   slot: ComparisonSlot, process: ComparisonProcessEvidence?) throws {
        try access(writing: true) {
            var control = try readControl(record.id)
            try validateTransition(from: control.record, to: record, expectedRevision: expectedRevision)
            guard control.process(slot) == nil, record[slot].dispatchPhase == .launchIntent else { throw ComparisonStoreError.conflict }
            control.record = record
            if let process { control.setProcess(process, slot: slot) }
            try save(control, expectedRevision: expectedRevision)
        }
    }

    @discardableResult public func appendOutput(comparisonID: UUID, slot: ComparisonSlot, attemptID: UUID, generation: UUID,
                                               sequence: UInt64, bytes: Data) throws -> ComparisonStoredControl {
        try access(writing: true) {
            var control = try readControl(comparisonID)
            try checkAttempt(control, slot: slot, id: attemptID, generation: generation)
            var reference = control[slot]
            guard sequence == reference.sequence + 1, reference.responseHash == nil else { throw ComparisonStoreError.conflict }
            guard !bytes.isEmpty, bytes.count <= 32 * 1_024, reference.byteCount <= 1_024 * 1_024 - bytes.count,
                  sequence <= 16_384 else { throw ComparisonStoreError.quota }
            let output = try readOutput(control, slot: slot)
            guard !output.hasOrphanTail else { throw ComparisonStoreError.corrupt }
            let frame = frameBytes(sequence: sequence, bytes: bytes)
            guard reference.frameByteCount + frame.count <= 2 * 1_024 * 1_024 else { throw ComparisonStoreError.quota }
            try checkSpace(additional: frame.count, useReserve: false)
            let url = candidateDirectory(comparisonID, slot).appendingPathComponent("assistant.chunks")
            let previousFrames = reference.frameByteCount == 0 ? Data() : try ComparisonStoreFiles.read(url, limit: 2 * 1_024 * 1_024)
            reference.sequence = sequence; reference.byteCount += bytes.count; reference.frameByteCount += frame.count
            reference.framesHash = ComparisonDigest.hash(previousFrames + frame)
            let revision = control.record.revision
            guard revision < UInt64.max else { throw ComparisonStoreError.quota }
            control.record.revision += 1; control[slot] = reference
            let staged = try pendingControl(control, expectedRevision: revision)
            try ComparisonStoreFiles.append(frame, to: url)
            pending = staged
            try fault(.afterArtifactSync)
            try save(control, expectedRevision: revision)
            return control
        }
    }

    @discardableResult public func finalizeArtifact(comparisonID: UUID, slot: ComparisonSlot, attemptID: UUID, generation: UUID,
                                                   response: Data) throws -> ComparisonStoredControl {
        try access(writing: true) {
            var control = try readControl(comparisonID)
            try checkAttempt(control, slot: slot, id: attemptID, generation: generation)
            guard response.count <= 1_024 * 1_024 else { throw ComparisonStoreError.quota }
            var reference = control[slot]
            guard reference.responseHash == nil else { throw ComparisonStoreError.conflict }
            try checkSpace(additional: response.count, useReserve: false)
            let revision = control.record.revision
            guard revision < UInt64.max else { throw ComparisonStoreError.quota }
            reference.responseHash = ComparisonDigest.hash(response); reference.responseBytes = response.count
            control[slot] = reference; control.record[slot].responseHash = reference.responseHash
            control.record.revision += 1
            let staged = try pendingControl(control, expectedRevision: revision)
            try ComparisonStoreFiles.writeNew(response, to: candidateDirectory(comparisonID, slot).appendingPathComponent("response.utf8"))
            try ComparisonStoreFiles.sync(candidateDirectory(comparisonID, slot))
            pending = staged
            try fault(.afterArtifactSync)
            try save(control, expectedRevision: revision)
            return control
        }
    }

    /// Allowlisted metadata and locally derived claims are immutable artifacts, referenced by one control commit.
    @discardableResult public func finalizeEvidence(comparisonID: UUID, slot: ComparisonSlot, attemptID: UUID, generation: UUID,
                                                   evidence: ComparisonProviderEvidence, deriveClaims: Bool) throws -> ComparisonStoredControl {
        try access(writing: true) {
            var control = try readControl(comparisonID)
            try checkAttempt(control, slot: slot, id: attemptID, generation: generation)
            var reference = control[slot]
            guard reference.evidenceHash == nil, reference.claimsHash == nil else { throw ComparisonStoreError.conflict }
            try evidence.validate()
            let metadata = try Self.encode(evidence) + Data([10])
            let claims: Data?
            if deriveClaims {
                guard let response = try readOutput(control, slot: slot).response else { throw ComparisonStoreError.conflict }
                claims = try derivedClaims(response, control: control)
            } else { claims = nil }
            guard max(reference.byteCount, reference.responseBytes ?? 0) <= 1_048_576 - metadata.count,
                  metadata.count <= 128 * 1_024, (claims?.count ?? 0) <= 128 * 1_024 else { throw ComparisonStoreError.quota }
            try checkSpace(additional: metadata.count + (claims?.count ?? 0), useReserve: false)
            reference.evidenceHash = ComparisonDigest.hash(metadata)
            reference.claimsHash = claims.map(ComparisonDigest.hash)
            let revision = control.record.revision
            guard revision < UInt64.max else { throw ComparisonStoreError.quota }
            control[slot] = reference; control.record.revision += 1
            let staged = try pendingControl(control, expectedRevision: revision)
            let candidate = candidateDirectory(comparisonID, slot)
            try ComparisonStoreFiles.writeNew(metadata, to: candidate.appendingPathComponent("protocol.jsonl"))
            if let claims { try ComparisonStoreFiles.writeNew(claims, to: candidate.appendingPathComponent("claims.json")) }
            try ComparisonStoreFiles.sync(candidate)
            pending = staged
            try fault(.afterArtifactSync)
            try save(control, expectedRevision: revision)
            return control
        }
    }
    private func derivedClaims(_ response: Data, control: ComparisonStoredControl) throws -> Data {
        let input = try verifiedInput(control).input
        let parsed = try ComparisonResponseParser.parse(response, input: input)
        var document = try comparisonObject(response)
        document["response_hash"] = parsed.responseHash
        document["citation_checks"] = try parsed.claims.map { claim in
            try claim.citations.map { citation in
                let check = ComparisonCitationValidator.validate(citation, input: input)
                return try JSONSerialization.jsonObject(with: Self.encode(check))
            }
        }
        return try JSONSerialization.data(withJSONObject: document, options: [.sortedKeys])
    }

    public func output(comparisonID: UUID, slot: ComparisonSlot) throws -> ComparisonStoredOutput {
        try access { try readOutput(readControl(comparisonID), slot: slot) }
    }

    /// Explicit disk-only repair: never launch, resend, append output again, or synthesize a receipt.
    public func retryStorageOnly() throws {
        mutex.lock(); defer { mutex.unlock() }
        guard !closed else { throw ComparisonStoreError.storageBlocked }
        guard !readOnly else { throw ComparisonStoreError.readOnly }
        do {
            try validateRoot()
            if let pending {
                let url = controlURL(pending.control.record.id)
                if try ComparisonStoreFiles.exists(url) {
                    let current = try readControl(pending.control.record.id, verifyArtifacts: false)
                    if try Self.encode(current) != Self.encode(pending.control) {
                        guard current.record.revision == pending.expectedRevision,
                              try ComparisonDigest.hash(ComparisonStoreFiles.read(url, limit: 256 * 1_024)) == pending.priorControlHash else {
                            throw ComparisonStoreError.conflict
                        }
                        try atomicControl(pending.control)
                    }
                } else {
                    guard pending.expectedRevision == nil else { throw ComparisonStoreError.corrupt }
                    try atomicControl(pending.control)
                }
                try ComparisonStoreFiles.sync(runDirectory(pending.control.record.id))
                guard try Self.encode(readControl(pending.control.record.id)) == Self.encode(pending.control) else { throw ComparisonStoreError.corrupt }
                self.pending = nil
            }
            for id in try ids() { _ = try readControl(id) }
            blocked = false
        } catch { blocked = true; throw error }
    }

    private func access<T>(writing: Bool = false, _ body: () throws -> T) throws -> T {
        mutex.lock(); defer { mutex.unlock() }
        guard !closed else { throw ComparisonStoreError.storageBlocked }
        if writing {
            guard !readOnly else { throw ComparisonStoreError.readOnly }
            guard !blocked else { throw ComparisonStoreError.storageBlocked }
        }
        do { try validateRoot(); return try body() }
        catch {
            switch error as? ComparisonStoreError {
            case .conflict, .quota, .readOnly: if pending != nil { blocked = true }
            default: blocked = true
            }
            throw error
        }
    }
    private func validateRoot() throws {
        for (path, identity) in directories {
            guard try DirectoryIdentity.capture(URL(fileURLWithPath: path)) == identity else { throw ComparisonStoreError.corrupt }
        }
        let storedOwner = try JSONDecoder().decode(Owner.self, from: ComparisonStoreFiles.read(directory.appendingPathComponent("owner.json"), limit: 4_096))
        guard storedOwner == owner else { throw ComparisonStoreError.corrupt }
    }
    private func track(_ url: URL) throws {
        let identity = try DirectoryIdentity.capture(url)
        if let prior = directories[url.path], prior != identity { throw ComparisonStoreError.corrupt }
        directories[url.path] = identity
    }
    private func ids() throws -> [UUID] {
        let names = try FileManager.default.contentsOfDirectory(atPath: directory.appendingPathComponent("runs").path)
        return try names.sorted().map {
            guard let id = UUID(uuidString: $0), id.uuidString.lowercased() == $0 else { throw ComparisonStoreError.corrupt }
            return id
        }
    }
    private func readControl(_ id: UUID, verifyArtifacts: Bool = true) throws -> ComparisonStoredControl {
        let run = runDirectory(id)
        try track(run)
        let bytes = try ComparisonStoreFiles.read(controlURL(id), limit: 256 * 1_024)
        // Inspect version independently so a future body is never mistaken for an empty record.
        let header = try JSONDecoder().decode(VersionHeader.self, from: bytes)
        guard header.version == 1 else { throw ComparisonStoreError.unsupportedVersion }
        let control = try JSONDecoder().decode(ComparisonStoredControl.self, from: bytes)
        guard control.record.id == id else { throw ComparisonStoreError.corrupt }
        try validate(control)
        try track(run.appendingPathComponent("candidates"))
        for slot in ComparisonSlot.allCases { try track(candidateDirectory(id, slot)) }
        if verifyArtifacts {
            _ = try verifiedInput(control)
            for slot in ComparisonSlot.allCases { _ = try readOutput(control, slot: slot) }
        }
        return control
    }
    private struct VersionHeader: Decodable { let version: Int }
    private func verifiedInput(_ control: ComparisonStoredControl) throws -> PreparedComparisonInput {
        do {
            let prepared = try PreparedComparisonInput.load(from: runDirectory(control.record.id).appendingPathComponent("input"))
            guard prepared.input.inputID == control.record.inputID, prepared.input.snapshotID == control.record.snapshotID,
                  prepared.input.commitOID == control.record.commitOID, prepared.input.sourceRoot == control.record.sourceRoot,
                  ComparisonPlan(input: prepared.input, codex: control.record.codex.spec, claude: control.record.claude.spec,
                    timeoutSeconds: control.record.timeoutSeconds, policyVersion: control.record.policyVersion).digest == control.record.planDigest else {
                throw ComparisonStoreError.corrupt
            }
            return prepared
        } catch { throw ComparisonStoreError.corrupt }
    }
    private func validate(_ control: ComparisonStoredControl) throws {
        let r = control.record
        guard control.version == 1, r.version == 1 else { throw ComparisonStoreError.unsupportedVersion }
        guard ComparisonDigest.isHash(r.inputID), ComparisonDigest.isHash(r.snapshotID), ComparisonDigest.isHash(r.planDigest),
              r.codex.spec.slot == .codex, r.claude.spec.slot == .claude, r.codex.id != r.claude.id,
              r.codex.generation != r.claude.generation,
              Set(r.receipts.map(\.commandID)).count == r.receipts.count,
              Set(r.decisions.map(\.id)).count == r.decisions.count else { throw ComparisonStoreError.corrupt }
        guard r.receipts.count <= 128, r.receipts.filter({ $0.kind != .cancel }).count <= 96,
              r.decisions.count <= 32, try Self.encode(control).count <= 256 * 1_024 else { throw ComparisonStoreError.quota }
        guard r.receipts.allSatisfy({ $0.comparisonID == r.id && $0.acceptedRevision <= r.revision && ComparisonDigest.isHash($0.payloadHash) }),
              r.decisions.allSatisfy({ $0.revision <= r.revision && !$0.reason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && $0.reason.utf8.count <= 4_096 }) else {
            throw ComparisonStoreError.corrupt
        }
        for slot in ComparisonSlot.allCases {
            let a = control[slot]
            if let p = control.process(slot) {
                guard p.pid > 0, p.pgid == p.pid, p.uid == getuid(), p.start.startSeconds > 0,
                      p.start.startMicroseconds < 1_000_000, !p.bootID.isEmpty, p.bootID.utf8.count <= 128 else { throw ComparisonStoreError.corrupt }
            }
            guard a.byteCount >= 0, a.byteCount <= 1_024 * 1_024, a.frameByteCount >= 0, a.frameByteCount <= 2 * 1_024 * 1_024,
                  a.sequence <= 16_384, ComparisonDigest.isHash(a.framesHash),
                  (a.sequence == 0) == (a.frameByteCount == 0), (a.sequence == 0) == (a.byteCount == 0),
                  (a.responseHash == nil) == (a.responseBytes == nil),
                  a.responseHash == r[slot].responseHash else { throw ComparisonStoreError.corrupt }
            guard [a.evidenceHash, a.claimsHash].allSatisfy({ $0.map(ComparisonDigest.isHash) ?? true }),
                  a.claimsHash == nil || (a.evidenceHash != nil && a.responseHash != nil) else { throw ComparisonStoreError.corrupt }
            if let hash = a.responseHash, let count = a.responseBytes {
                guard ComparisonDigest.isHash(hash), count >= 0, count <= 1_024 * 1_024 else { throw ComparisonStoreError.corrupt }
            }
        }
    }
    private func validateTransition(from old: ComparisonRecord, to new: ComparisonRecord, expectedRevision: UInt64) throws {
        guard old.revision == expectedRevision, expectedRevision < UInt64.max, new.revision == expectedRevision + 1 else { throw ComparisonStoreError.conflict }
        var permitted = old
        permitted.revision = new.revision; permitted.codex = new.codex; permitted.claude = new.claude
        permitted.drift = new.drift; permitted.driftObservedAt = new.driftObservedAt
        permitted.receipts = new.receipts; permitted.decisions = new.decisions
        guard try Self.encode(permitted) == Self.encode(new), new.receipts.count >= old.receipts.count,
              new.decisions.count >= old.decisions.count,
              try Self.encode(Array(new.receipts.prefix(old.receipts.count))) == Self.encode(old.receipts),
              try Self.encode(Array(new.decisions.prefix(old.decisions.count))) == Self.encode(old.decisions) else { throw ComparisonStoreError.conflict }
        for slot in ComparisonSlot.allCases {
            guard old[slot].id == new[slot].id, old[slot].generation == new[slot].generation,
                  try Self.encode(old[slot].spec) == Self.encode(new[slot].spec) else { throw ComparisonStoreError.conflict }
        }
        for receipt in new.receipts.dropFirst(old.receipts.count) {
            if try queryReceipt(receipt.commandID) != nil { throw ComparisonStoreError.conflict }
        }
    }
    private func checkAttempt(_ control: ComparisonStoredControl, slot: ComparisonSlot, id: UUID, generation: UUID) throws {
        guard control.record[slot].id == id, control.record[slot].generation == generation else { throw ComparisonStoreError.conflict }
    }
    private func save(_ control: ComparisonStoredControl, expectedRevision: UInt64?) throws {
        try validate(control)
        if pending == nil { pending = try pendingControl(control, expectedRevision: expectedRevision) }
        try atomicControl(control)
        guard try Self.encode(readControl(control.record.id)) == Self.encode(control) else { throw ComparisonStoreError.corrupt }
        pending = nil
    }
    private func pendingControl(_ control: ComparisonStoredControl, expectedRevision: UInt64?) throws -> Pending {
        let prior = expectedRevision == nil ? nil : try ComparisonDigest.hash(ComparisonStoreFiles.read(controlURL(control.record.id), limit: 256 * 1_024))
        return .init(control: control, expectedRevision: expectedRevision, priorControlHash: prior)
    }
    private func atomicControl(_ control: ComparisonStoredControl) throws {
        let url = controlURL(control.record.id), parent = url.deletingLastPathComponent()
        let bytes = try Self.encode(control)
        try checkSpace(additional: bytes.count, useReserve: true)
        try track(parent)
        let parentFD = try ComparisonStoreFiles.openDirectory(parent)
        defer { Darwin.close(parentFD) }
        guard try directories[parent.path]?.matches(parentFD) == true else { throw ComparisonStoreError.corrupt }
        let temporary = ".control-" + UUID().uuidString.lowercased()
        try ComparisonStoreFiles.writeNew(bytes, name: temporary, parentFD: parentFD)
        defer { _ = unlinkat(parentFD, temporary, 0) }
        try fault(.beforeControlRename)
        try validateRoot()
        let current = try ComparisonStoreFiles.read(name: "control.json", parentFD: parentFD, limit: 256 * 1_024)
        guard current.map(ComparisonDigest.hash) == pending?.priorControlHash else { throw ComparisonStoreError.conflict }
        guard renameat(parentFD, temporary, parentFD, "control.json") == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        try fault(.afterControlRename)
        try fault(.beforeDirectorySync)
        guard fsync(parentFD) == 0 else { throw ComparisonStoreError.storageBlocked }
        try fault(.readback)
    }
    private func readOutput(_ control: ComparisonStoredControl, slot: ComparisonSlot) throws -> ComparisonStoredOutput {
        let reference = control[slot], candidate = candidateDirectory(control.record.id, slot)
        let url = candidate.appendingPathComponent("assistant.chunks")
        let frames = try ComparisonStoreFiles.exists(url) ? ComparisonStoreFiles.read(url, limit: 2 * 1_024 * 1_024 + 32 * 1_024 + 80) : Data()
        guard frames.count >= reference.frameByteCount else { throw ComparisonStoreError.corrupt }
        let committed = Data(frames.prefix(reference.frameByteCount))
        guard ComparisonDigest.hash(committed) == reference.framesHash else { throw ComparisonStoreError.corrupt }
        var offset = 0, sequence: UInt64 = 0, raw = Data()
        while offset < committed.count {
            guard committed.count - offset >= 80 else { throw ComparisonStoreError.corrupt }
            let next = readInteger(committed, at: offset), size = readInteger(committed, at: offset + 8)
            guard next == sequence + 1, size > 0, size <= 32 * 1_024, size <= committed.count - offset - 80 else { throw ComparisonStoreError.corrupt }
            let hash = String(decoding: committed[(offset + 16)..<(offset + 80)], as: UTF8.self)
            let chunk = committed.subdata(in: (offset + 80)..<(offset + 80 + Int(size)))
            guard hash == ComparisonDigest.hash(chunk) else { throw ComparisonStoreError.corrupt }
            raw.append(chunk); sequence = next; offset += 80 + Int(size)
        }
        guard raw.count == reference.byteCount, sequence == reference.sequence else { throw ComparisonStoreError.corrupt }
        var response: Data?
        if let hash = reference.responseHash, let size = reference.responseBytes {
            let data = try ComparisonStoreFiles.read(candidate.appendingPathComponent("response.utf8"), limit: 1_024 * 1_024)
            guard data.count == size, ComparisonDigest.hash(data) == hash else { throw ComparisonStoreError.corrupt }
            response = data
        }
        let orphanFinal = try reference.responseHash == nil && ComparisonStoreFiles.exists(candidate.appendingPathComponent("response.utf8"))
        var evidence: ComparisonProviderEvidence?, claims: Data?
        if let hash = reference.evidenceHash {
            let bytes = try ComparisonStoreFiles.read(candidate.appendingPathComponent("protocol.jsonl"), limit: 128 * 1_024)
            guard ComparisonDigest.hash(bytes) == hash else { throw ComparisonStoreError.corrupt }
            evidence = try JSONDecoder().decode(ComparisonProviderEvidence.self, from: bytes)
            try evidence?.validate()
        }
        if let hash = reference.claimsHash {
            let bytes = try ComparisonStoreFiles.read(candidate.appendingPathComponent("claims.json"), limit: 128 * 1_024)
            guard ComparisonDigest.hash(bytes) == hash, let response, try bytes == derivedClaims(response, control: control) else { throw ComparisonStoreError.corrupt }
            claims = bytes
        }
        let orphanEvidence = try reference.evidenceHash == nil && ComparisonStoreFiles.exists(candidate.appendingPathComponent("protocol.jsonl"))
        let orphanClaims = try reference.claimsHash == nil && ComparisonStoreFiles.exists(candidate.appendingPathComponent("claims.json"))
        return .init(chunks: raw, response: response, hasOrphanTail: frames.count != committed.count || orphanFinal || orphanEvidence || orphanClaims,
                     evidence: evidence, claims: claims)
    }
    private func frameBytes(sequence: UInt64, bytes: Data) -> Data {
        var result = Data(), seq = sequence.bigEndian, count = UInt64(bytes.count).bigEndian
        withUnsafeBytes(of: &seq) { result.append(contentsOf: $0) }
        withUnsafeBytes(of: &count) { result.append(contentsOf: $0) }
        result.append(Data(ComparisonDigest.hash(bytes).utf8)); result.append(bytes); return result
    }
    private func readInteger(_ bytes: Data, at offset: Int) -> UInt64 {
        bytes[offset..<(offset + 8)].reduce(UInt64(0)) { ($0 << 8) | UInt64($1) }
    }
    private func checkSpace(additional: Int, useReserve: Bool) throws {
        let used = try ComparisonStoreFiles.allocatedBytes(directory)
        let reserve = useReserve ? 0 : limits.controlReserveBytes
        guard additional >= 0, used <= limits.totalBytes - reserve,
              additional <= limits.totalBytes - reserve - used else { throw ComparisonStoreError.quota }
        var fs = statfs()
        guard statfs(directory.path, &fs) == 0 else { throw ComparisonStoreError.storageBlocked }
        let free = UInt64(fs.f_bavail) * UInt64(fs.f_bsize)
        guard free >= UInt64(additional + reserve) else { throw ComparisonStoreError.quota }
    }
    private func runDirectory(_ id: UUID) -> URL { directory.appendingPathComponent("runs/" + id.uuidString.lowercased()) }
    private func controlURL(_ id: UUID) -> URL { runDirectory(id).appendingPathComponent("control.json") }
    private func candidateDirectory(_ id: UUID, _ slot: ComparisonSlot) -> URL { runDirectory(id).appendingPathComponent("candidates/" + slot.rawValue) }
    private static func encode<T: Encodable>(_ value: T) throws -> Data {
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]; return try encoder.encode(value)
    }
}

private struct DirectoryIdentity: Codable, Equatable {
    let path: String; let device: UInt64; let inode: UInt64
    static func capture(_ url: URL) throws -> Self {
        try ComparisonStoreFiles.ancestors(url)
        var info = stat()
        guard url.path == RuntimePath.canonical(url), lstat(url.path, &info) == 0,
              info.st_uid == getuid(), info.st_mode & S_IFMT == S_IFDIR,
              info.st_mode & 0o777 == 0o700 else { throw ComparisonStoreError.corrupt }
        return .init(path: url.path, device: UInt64(info.st_dev), inode: info.st_ino)
    }
    func matches(_ fd: Int32) throws -> Bool {
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_uid == getuid(), info.st_mode & S_IFMT == S_IFDIR,
              info.st_mode & 0o777 == 0o700 else { throw ComparisonStoreError.corrupt }
        return device == UInt64(info.st_dev) && inode == info.st_ino
    }
}

/// Comparison-specific sizes. Existing RuntimeStoragePolicy's 64 KiB registration contract stays intact.
private enum ComparisonStoreFiles {
    static func openDirectory(_ url: URL) throws -> Int32 {
        var fd = Darwin.open("/", O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else { throw ComparisonStoreError.storageBlocked }
        do {
            for part in url.pathComponents.dropFirst() {
                guard part != ".", part != ".." else { throw ComparisonStoreError.corrupt }
                let next = openat(fd, part, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
                guard next >= 0 else { throw ComparisonStoreError.corrupt }
                Darwin.close(fd); fd = next
            }
            return fd
        } catch { Darwin.close(fd); throw error }
    }
    static func read(name: String, parentFD: Int32, limit: Int) throws -> Data? {
        let fd = openat(parentFD, name, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        if fd < 0, errno == ENOENT { return nil }
        guard fd >= 0 else { throw ComparisonStoreError.corrupt }
        defer { Darwin.close(fd) }
        return try read(fd: fd, limit: limit)
    }
    static func writeNew(_ bytes: Data, name: String, parentFD: Int32) throws {
        let fd = openat(parentFD, name, O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC | O_WRONLY, 0o600)
        guard fd >= 0 else { throw ComparisonStoreError.storageBlocked }
        defer { Darwin.close(fd) }
        _ = try checkedFD(fd, limit: 0)
        try write(bytes, fd: fd)
        guard fsync(fd) == 0 else { throw ComparisonStoreError.storageBlocked }
    }
    static func exists(_ url: URL) throws -> Bool {
        let parent = try openDirectory(url.deletingLastPathComponent())
        defer { Darwin.close(parent) }
        var info = stat()
        if fstatat(parent, url.lastPathComponent, &info, AT_SYMLINK_NOFOLLOW) == 0 { return true }
        guard errno == ENOENT else { throw ComparisonStoreError.storageBlocked }; return false
    }
    static func ancestors(_ url: URL) throws {
        var cursor = URL(fileURLWithPath: "/")
        // Foundation standardization rewrites /private/var to the /var symlink on macOS.
        // Inspect the actual canonical components instead of introducing that alias ourselves.
        for part in url.pathComponents.dropFirst() {
            guard part != ".", part != ".." else { throw ComparisonStoreError.corrupt }
            cursor.appendPathComponent(part)
            var info = stat()
            if lstat(cursor.path, &info) == 0 {
                guard info.st_mode & S_IFMT == S_IFDIR else { throw ComparisonStoreError.corrupt }
            } else if errno != ENOENT { throw ComparisonStoreError.storageBlocked }
        }
    }
    static func makeDirectory(_ url: URL) throws {
        try ancestors(url)
        if try !exists(url) {
            let parent = try openDirectory(url.deletingLastPathComponent())
            defer { Darwin.close(parent) }
            guard mkdirat(parent, url.lastPathComponent, 0o700) == 0 else { throw ComparisonStoreError.storageBlocked }
        }
        _ = try DirectoryIdentity.capture(url)
    }
    static func checkedFD(_ fd: Int32, limit: Int) throws -> Int {
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_uid == getuid(), info.st_mode & S_IFMT == S_IFREG,
              info.st_nlink == 1, info.st_mode & 0o777 == 0o600, info.st_size >= 0, info.st_size <= limit else { throw ComparisonStoreError.corrupt }
        return Int(info.st_size)
    }
    static func read(_ url: URL, limit: Int) throws -> Data {
        let parent = try openDirectory(url.deletingLastPathComponent())
        defer { Darwin.close(parent) }
        guard let bytes = try read(name: url.lastPathComponent, parentFD: parent, limit: limit) else { throw ComparisonStoreError.corrupt }
        return bytes
    }
    private static func read(fd: Int32, limit: Int) throws -> Data {
        let size = try checkedFD(fd, limit: limit)
        var data = Data(), buffer = [UInt8](repeating: 0, count: 16_384)
        while true {
            let count = Darwin.read(fd, &buffer, min(buffer.count, limit + 1 - data.count))
            if count < 0, errno == EINTR { continue }
            guard count >= 0 else { throw ComparisonStoreError.storageBlocked }
            if count == 0 { break }
            data.append(contentsOf: buffer.prefix(count))
            guard data.count <= limit else { throw ComparisonStoreError.corrupt }
        }
        guard data.count == size, try checkedFD(fd, limit: limit) == size else { throw ComparisonStoreError.corrupt }
        return data
    }
    static func writeNew(_ bytes: Data, to url: URL) throws {
        let parent = try openDirectory(url.deletingLastPathComponent())
        defer { Darwin.close(parent) }
        try writeNew(bytes, name: url.lastPathComponent, parentFD: parent)
    }
    static func append(_ bytes: Data, to url: URL) throws {
        let parent = try openDirectory(url.deletingLastPathComponent())
        defer { Darwin.close(parent) }
        let fd = openat(parent, url.lastPathComponent, O_CREAT | O_APPEND | O_WRONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC, 0o600)
        guard fd >= 0 else { throw ComparisonStoreError.storageBlocked }
        defer { Darwin.close(fd) }
        _ = try checkedFD(fd, limit: 2 * 1_024 * 1_024)
        try write(bytes, fd: fd)
        guard fsync(fd) == 0 else { throw ComparisonStoreError.storageBlocked }
        guard fsync(parent) == 0 else { throw ComparisonStoreError.storageBlocked }
    }
    private static func write(_ bytes: Data, fd: Int32) throws {
        var offset = 0
        while offset < bytes.count {
            let count = bytes.withUnsafeBytes { Darwin.write(fd, $0.baseAddress!.advanced(by: offset), bytes.count - offset) }
            if count < 0, errno == EINTR { continue }
            guard count > 0 else { throw ComparisonStoreError.storageBlocked }; offset += count
        }
    }
    static func sync(_ url: URL) throws {
        let identity = try DirectoryIdentity.capture(url)
        let fd = try openDirectory(url)
        defer { Darwin.close(fd) }
        guard try identity.matches(fd) else { throw ComparisonStoreError.corrupt }
        guard fsync(fd) == 0 else { throw ComparisonStoreError.storageBlocked }
    }
    static func allocatedBytes(_ root: URL) throws -> Int {
        var total = 0, count = 0
        func walk(_ directory: URL) throws {
            _ = try DirectoryIdentity.capture(directory)
            for name in try FileManager.default.contentsOfDirectory(atPath: directory.path) {
                count += 1; guard count <= 32_768 else { throw ComparisonStoreError.quota }
                let url = directory.appendingPathComponent(name)
                var info = stat()
                guard lstat(url.path, &info) == 0 else { throw ComparisonStoreError.storageBlocked }
                if info.st_mode & S_IFMT == S_IFDIR { try walk(url) }
                else {
                    guard info.st_mode & S_IFMT == S_IFREG, info.st_nlink == 1, info.st_uid == getuid(),
                          info.st_mode & 0o777 == 0o600, info.st_size >= 0,
                          info.st_size <= 256 * 1_024 * 1_024 else { throw ComparisonStoreError.corrupt }
                    total += Int(info.st_size)
                    guard total <= 256 * 1_024 * 1_024 else { throw ComparisonStoreError.quota }
                }
            }
        }
        try walk(root); return total
    }
}
