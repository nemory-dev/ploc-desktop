import Foundation
import PlocRuntime
import PlocRuntimeProtocol

/// One existing engine/facade, with a typed injection seam for deterministic transport tests.
public protocol PairingWorkspaceRuntime: Sendable {
    func handshake() async throws -> RuntimeHandshake
    func state() async throws -> PairingWorkspaceState
    func events(after: UInt64) async throws -> RuntimeEventPage
    func receipt(_ commandID: UUID) async throws -> RuntimeReceipt
    func execute(_ command: RuntimeCommand, admission: any RuntimeCommandAdmission) async throws -> RuntimeReceipt
}
private struct WorkspaceRuntimeAdapter: PairingWorkspaceRuntime {
    let facade: RuntimeOperationsHost
    let workspace: RuntimeWorkspaceEngine
    func handshake() async throws -> RuntimeHandshake { try await facade.handshake(protocolMajor: 1) }
    func state() async throws -> PairingWorkspaceState {
        let value = try await workspace.state()
        return .init(snapshot: value.snapshot, tasks: value.tasks)
    }
    func events(after: UInt64) async throws -> RuntimeEventPage { try await facade.events(after: after) }
    func receipt(_ commandID: UUID) async throws -> RuntimeReceipt { try await facade.queryReceipt(commandID) }
    func execute(_ command: RuntimeCommand, admission: any RuntimeCommandAdmission) async throws -> RuntimeReceipt {
        try await facade.execute(command, admission: admission)
    }
}

public struct WorkspacePairingBridge: PairingRuntimeBridge {
    public let gate: WorkspaceAccessGate
    public let alias: String
    private let runtime: any PairingWorkspaceRuntime
    public init(facade: RuntimeOperationsHost, workspace: RuntimeWorkspaceEngine, gate: WorkspaceAccessGate, alias: String) {
        self.init(runtime: WorkspaceRuntimeAdapter(facade: facade, workspace: workspace), gate: gate, alias: alias)
    }
    public init(runtime: any PairingWorkspaceRuntime, gate: WorkspaceAccessGate, alias: String) {
        self.runtime = runtime; self.gate = gate; self.alias = alias
    }
    /// Authentication has completed in PairingRouter. All runtime/ACL failures use a 200 typed envelope.
    public func handle(_ body: Data, deviceID: String) async throws -> Data {
        var commandID: UUID?
        do {
            guard body.count <= 65_000 else { throw RuntimeFailure.payloadTooLarge }
            let request: PairingBridgeRequest
            do { request = try JSONDecoder().decode(PairingBridgeRequest.self, from: body) }
            catch { throw RuntimeFailure.malformed }
            commandID = request.command?.commandID ?? request.commandID
            let access = try gate.access(for: deviceID)
            let encoder = JSONEncoder()
            switch request.operation {
            case "state":
                let handshake = try await runtime.handshake()
                let state = try await checkedState()
                let frame = try MobileWorkspaceProjection.frame(state: state, handshake: handshake, access: access, alias: alias)
                let data = try encode(frame)
                try gate.recordRead(for: deviceID, generation: access.generation)
                return data
            case "events":
                guard let after = request.after else { throw RuntimeFailure.malformed }
                let page = try await runtime.events(after: after)
                let state = try await checkedState()
                let data = try encode(MobileWorkspaceProjection.events(page, state: state, after: after))
                try gate.recordRead(for: deviceID, generation: access.generation)
                return data
            case "receipt":
                guard let id = request.commandID else { throw RuntimeFailure.malformed }
                let receipt = try await runtime.receipt(id)
                let state = try await checkedState(), mapping = try MobileWorkspaceProjection.runTasks(state)
                guard receipt.commandID == id, let task = mapping[receipt.runID],
                      state.snapshot.runs.contains(where: { $0.id == receipt.runID }),
                      receipt.taskID == nil || receipt.taskID == task.id else { throw RuntimeFailure.invalidScope }
                let data = try encoder.encode(receipt)
                try gate.recordRead(for: deviceID, generation: access.generation)
                return data
            case "execute":
                guard let command = request.command else { throw RuntimeFailure.malformed }
                guard [.answerApproval, .interruptRun].contains(command.kind), command.startTask == nil,
                      command.terminalInput == nil, command.workspaceMutation == nil, command.parallelMutation == nil,
                      command.workspaceRoute == nil else { throw RuntimeFailure.unsupported }
                guard command.storageID == gate.storageID, command.workspaceID == gate.workspaceID,
                      let generation = request.accessGeneration else { throw RuntimeFailure.accessChanged }
                let admission = try gate.admission(deviceID: deviceID, generation: generation,
                    permission: command.kind == .answerApproval ? .respond : .interrupt)
                let state = try await checkedState(), mapping = try MobileWorkspaceProjection.runTasks(state)
                guard let runID = command.runID, mapping[runID] != nil,
                      state.snapshot.runs.contains(where: { $0.id == runID }) else { throw RuntimeFailure.invalidScope }
                if command.kind == .answerApproval {
                    guard let answer = command.approvalAnswer else { throw RuntimeFailure.malformed }
                    // Existing receipts and already-decided conflicts belong to the host's durable-ID proof.
                    // Only a currently pending oversized/unsupported approval is locally non-actionable.
                    if let approval = state.snapshot.approvals?.first(where: { $0.id == answer.approvalID && $0.state == .pending }),
                       !MobileWorkspaceProjection.remotelyActionable(approval) { throw RuntimeFailure.unsupported }
                } else if command.approvalAnswer != nil { throw RuntimeFailure.malformed }
                do {
                    let receipt = try await runtime.execute(command, admission: admission)
                    guard try gate.access(for: deviceID).generation == access.generation else { throw RuntimeFailure.accessChanged }
                    return try encoder.encode(receipt)
                } catch let proof as RuntimeCommandFailure {
                    // Only this host-owned typed failure can prove rejectedBeforeCommit.
                    return try encoder.encode(RuntimeErrorEnvelope(error: proof))
                }
            default: throw RuntimeFailure.unsupported
            }
        } catch {
            let failure = RuntimeCommandFailure(code: (error as? RuntimeFailure) ?? .storageBlocked, commandID: commandID, acceptance: .uncertain)
            return try JSONEncoder().encode(RuntimeErrorEnvelope(error: failure))
        }
    }
    private func checkedState() async throws -> PairingWorkspaceState {
        let value = try await runtime.state()
        guard value.snapshot.storageID == gate.storageID, value.snapshot.workspaceID == gate.workspaceID else { throw RuntimeFailure.invalidScope }
        return value
    }
    private func encode<T: Encodable>(_ value: T) throws -> Data {
        let bytes = try JSONEncoder().encode(value)
        guard bytes.count <= RuntimeLimits.maxPayload else { throw RuntimeFailure.payloadTooLarge }
        return bytes
    }
}
