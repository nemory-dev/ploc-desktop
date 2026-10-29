import Foundation

public enum RuntimeOutputCoverage: String, Codable, Sendable { case complete, partial, unknown, purged }

public struct RuntimeOutputStatus: Codable, Equatable, Sendable {
    public enum Checkpoint: String, Codable, Sendable { case pending, complete, blocked }
    public var coverage: RuntimeOutputCoverage
    public var retainedBytes: UInt64
    public var discardedBytes: UInt64
    public var reason: String?
    public var purgeCommandID: UUID?
    public var checkpoint: Checkpoint?
    public init(coverage: RuntimeOutputCoverage = .complete, retainedBytes: UInt64 = 0,
                discardedBytes: UInt64 = 0, reason: String? = nil) {
        self.coverage = coverage; self.retainedBytes = retainedBytes
        self.discardedBytes = discardedBytes; self.reason = reason
    }
}

/// A reader pins local output while replay/finalization spans actor calls.
public struct RuntimeOutputLease: Codable, Sendable {
    public let leaseID: UUID
    public let runID: UUID
    public init(leaseID: UUID = UUID(), runID: UUID) { self.leaseID = leaseID; self.runID = runID }
}
