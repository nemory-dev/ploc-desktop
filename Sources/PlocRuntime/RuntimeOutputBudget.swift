import Foundation
import PlocRuntimeProtocol

/// Trusted host configuration, never supplied by a wire command. Tests use smaller budgets.
public struct RuntimeOutputBudget: Sendable {
    public let perRunBytes: UInt64
    public let storageBytes: UInt64
    public let controlReserveBytes: UInt64
    public init(perRunBytes: UInt64 = 64 * 1024 * 1024, storageBytes: UInt64 = 1024 * 1024 * 1024,
                controlReserveBytes: UInt64 = 16 * 1024 * 1024) {
        self.perRunBytes = perRunBytes; self.storageBytes = storageBytes
        self.controlReserveBytes = controlReserveBytes
    }
    func validate() throws {
        guard perRunBytes > 0, storageBytes <= UInt64(Int64.max), controlReserveBytes > 0,
              controlReserveBytes < storageBytes else { throw RuntimeFailure.malformed }
    }
}
