import Foundation
import PlocRuntimeWire

/// Transport boundary only. The shipped implementation reads synthetic in-memory state.
public protocol RuntimeClientTransport: Sendable {
    func connect() async throws -> RuntimeHandshake
    func snapshot() async throws -> RuntimeSnapshot
    func approvals() async throws -> [RuntimeApproval]
    func events(afterSequence: UInt64) async throws -> RuntimeEventPage
    func execute(_ command: RuntimeCommand) async throws -> RuntimeReceipt
    func queryReceipt(_ commandID: UUID) async throws -> RuntimeReceipt
    func disconnect() async
}

/// Fixture envelope; its fields are the actual shared Codable DTOs, not mirrored models.
public struct SyntheticClientFixture: Codable, Sendable {
    public let handshake: RuntimeHandshake
    public let snapshot: RuntimeSnapshot
    public let approvals: [RuntimeApproval]

    public init(handshake: RuntimeHandshake, snapshot: RuntimeSnapshot, approvals: [RuntimeApproval]) {
        self.handshake = handshake; self.snapshot = snapshot; self.approvals = approvals
    }

    public static func bundled() throws -> Self {
        try JSONDecoder().decode(Self.self, from: SyntheticFixtureData.bytes)
    }
}
