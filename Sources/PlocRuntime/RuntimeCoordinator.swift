import Foundation
import PlocCore
import PlocRuntimeProtocol

/// Bootstrap only. Acquiring a writer does not activate legacy import or any CLI adapter.
public actor RuntimeCoordinator: RuntimeHost {
    public nonisolated let serviceEpoch = UUID()
    private let writer: WorkspaceLease
    public init(directory: URL) throws {
        writer = try WorkspaceLease(directory: directory, lockDirectory: directory.appendingPathComponent("locks"))
    }
    public func handshake(protocolMajor: Int) throws -> RuntimeHandshake {
        guard protocolMajor == RuntimeLimits.protocolMajor else { throw RuntimeFailure.versionMismatch }
        return RuntimeHandshake(serviceEpoch: serviceEpoch)
    }
    public func health() -> RuntimeHealth { .init(serviceEpoch: serviceEpoch) }
    public func execute(_ command: RuntimeCommand) throws -> RuntimeReceipt { throw RuntimeFailure.notReady }
    public func queryReceipt(_ commandID: UUID) throws -> RuntimeReceipt { throw RuntimeFailure.unsupported }
    public func snapshot() throws -> RuntimeSnapshot { throw RuntimeFailure.notReady }
    public func events(after sequence: UInt64) throws -> RuntimeEventPage { throw RuntimeFailure.unsupported }
    public func attachTerminal(runID: UUID) throws -> RuntimeTerminalLease { throw RuntimeFailure.unsupported }
    public func releaseTerminal(leaseID: UUID) throws { throw RuntimeFailure.unsupported }
}
