import Foundation
import PlocRuntime
import PlocRuntimeProtocol

public protocol PairingRuntimeBridge: Sendable {
    func handle(_ body: Data, deviceID: String) async throws -> Data
}

struct PairingBridgeRequest: Decodable {
    let operation: String
    let command: RuntimeCommand?
    let commandID: UUID?
    let after: UInt64?
    let accessGeneration: UUID?
}

/// Keeps the original standalone synthetic endpoint contract intact.
public struct SyntheticPairingBridge: PairingRuntimeBridge {
    private struct Frame: Encodable {
        let handshake: RuntimeHandshake
        let snapshot: RuntimeSnapshot
        let approvals: [RuntimeApproval]
    }
    public let host: InProcessRuntimeHost
    public init(host: InProcessRuntimeHost) { self.host = host }
    public func handle(_ body: Data, deviceID: String) async throws -> Data {
        let request = try JSONDecoder().decode(PairingBridgeRequest.self, from: body)
        let encoder = JSONEncoder()
        switch request.operation {
        case "state":
            let handshake = try await host.handshake(protocolMajor: 1)
            let snapshot = try await host.snapshot()
            return try encoder.encode(Frame(handshake: .init(serviceEpoch: handshake.serviceEpoch,
                clientConnectionID: handshake.clientConnectionID, schemaMajor: handshake.schemaMajor,
                capabilities: handshake.capabilities, maxPayload: 65_000), snapshot: snapshot,
                approvals: (snapshot.approvals ?? []).filter { $0.state == .pending }))
        case "events":
            guard let after = request.after else { throw PairingError.malformed }
            return try encoder.encode(await host.events(after: after))
        case "receipt":
            guard let id = request.commandID else { throw PairingError.malformed }
            return try encoder.encode(await host.queryReceipt(id))
        case "execute":
            guard let command = request.command, [.startTask, .interruptRun, .answerApproval].contains(command.kind),
                  command.terminalInput == nil else { throw PairingError.denied }
            return try encoder.encode(await host.execute(command))
        default: throw PairingError.denied
        }
    }
}
