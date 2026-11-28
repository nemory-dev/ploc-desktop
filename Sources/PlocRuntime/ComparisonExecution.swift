import Darwin
import Foundation
import PlocCore

/// Historical evidence only. This value never grants signal or launch authority after restart.
public struct ComparisonProcessEvidence: Codable, Equatable, Sendable {
    public let pid: Int32
    public let pgid: Int32
    public let uid: UInt32
    public let start: ProcessIdentity
    public let bootID: String
    public init(_ identity: OwnedProcessIdentity) {
        pid = identity.pid; pgid = identity.pgid; uid = identity.uid
        start = identity.start; bootID = identity.bootID
    }
}

enum ComparisonProcessObservation: Sendable { case absent, present, unverified }
enum ComparisonProcessProbe {
    static func observe(_ evidence: ComparisonProcessEvidence) -> ComparisonProcessObservation {
        guard evidence.pid > 0, evidence.pgid == evidence.pid, evidence.uid == getuid(),
              evidence.start.startSeconds > 0, evidence.start.startMicroseconds < 1_000_000,
              !evidence.bootID.isEmpty else { return .unverified }
        // Conservative across boot, reused leaders and surviving groups: only confirmed absence unblocks.
        let pidAbsent = kill(evidence.pid, 0) == -1 && errno == ESRCH
        let groupAbsent = kill(-evidence.pgid, 0) == -1 && errno == ESRCH
        if pidAbsent && groupAbsent { return .absent }
        if ProcessIdentity.capture(evidence.pid) == evidence.start { return .present }
        return .unverified
    }
}

struct ComparisonExecutionError: Error, Sendable {
    let reason: ComparisonFailureReason
    init(_ reason: ComparisonFailureReason) { self.reason = reason }
}
struct ComparisonAttestation: Sendable {
    let identity: String
    let effectiveModel: String?
    let effectiveEffort: String?
}
struct ComparisonCompletion: Sendable {
    let response: Data?
    let exitCode: Int32?
    let protocolComplete: Bool
    let processExited: Bool
    var effectiveModel: String? = nil
    var effectiveEffort: String? = nil
    var toolObservation = ComparisonToolObservation.none
    var failure: ComparisonFailureReason? = nil
    var evidence: ComparisonProviderEvidence? = nil
}

/// Trusted local factory only; no executable/argv/env is accepted from saved records or UI.
protocol ComparisonCandidateExecution: Sendable {
    func validate(spec: ComparisonCandidateSpec) throws
    func prepare(spec: ComparisonCandidateSpec) async throws -> any ComparisonPreparedCandidate
}
protocol ComparisonPreparedCandidate: Sendable {
    var identity: ComparisonProcessEvidence? { get }
    func start() throws
    func attestBeforePrompt(spec: ComparisonCandidateSpec) async throws -> ComparisonAttestation
    func sendPrompt(_ bytes: Data) async throws
    func collect(output: @escaping @Sendable (Data) async throws -> Void) async throws -> ComparisonCompletion
    func interrupt() async
    /// Must confirm the owned group is absent, as well as reap and close its descriptors.
    func stop() async -> Bool
}
