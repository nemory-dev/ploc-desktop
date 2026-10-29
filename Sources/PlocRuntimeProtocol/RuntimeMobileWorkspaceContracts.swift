import Foundation

/// Public metadata only; task documents and process/provider records never cross this DTO.
public struct RuntimeWorkspaceAccess: Codable, Sendable {
    public let mode: String
    public let alias: String
    public let generation: UUID
    public let actions: [String]
    public init(mode: String = "sharedWorkspace", alias: String, generation: UUID, actions: [String]) {
        self.mode = mode; self.alias = alias; self.generation = generation; self.actions = actions
    }
}
public struct RuntimeMobileRun: Codable, Sendable {
    public let id: UUID
    public let generation: UUID
    public let commandID: UUID
    public let goal: String
    public let state: RuntimeRunSnapshot.State
    public let exitCode: Int32?
    public let outputTruncated: Bool
    public let outputStatus: RuntimeOutputStatus?
    /// goal must be AgentTask.goal, never RuntimeRunSnapshot.goal (which can contain private context).
    public init(run: RuntimeRunSnapshot, goal: String) {
        id = run.id; generation = run.generation; commandID = run.commandID; self.goal = goal
        state = run.state; exitCode = run.exitCode; outputTruncated = run.outputTruncated; outputStatus = run.outputStatus
    }
}
public struct RuntimeMobileSnapshot: Codable, Sendable {
    public let eventSequence: UInt64
    public let storageID: UUID
    public let workspaceID: UUID
    public let revision: UInt64
    public let runs: [RuntimeMobileRun]
    public init(eventSequence: UInt64, storageID: UUID, workspaceID: UUID, revision: UInt64, runs: [RuntimeMobileRun]) {
        self.eventSequence = eventSequence; self.storageID = storageID; self.workspaceID = workspaceID
        self.revision = revision; self.runs = runs
    }
}
public struct RuntimeMobileFrame: Codable, Sendable {
    public let handshake: RuntimeHandshake
    public let snapshot: RuntimeMobileSnapshot
    public let approvals: [RuntimeApproval]
    public let access: RuntimeWorkspaceAccess
    public init(handshake: RuntimeHandshake, snapshot: RuntimeMobileSnapshot, approvals: [RuntimeApproval], access: RuntimeWorkspaceAccess) {
        self.handshake = handshake; self.snapshot = snapshot; self.approvals = approvals; self.access = access
    }
}
public struct RuntimeSharedExecuteRequest: Codable, Sendable {
    public let operation: String
    public let accessGeneration: UUID
    public let command: RuntimeCommand
    public init(accessGeneration: UUID, command: RuntimeCommand) {
        operation = "execute"; self.accessGeneration = accessGeneration; self.command = command
    }
}

/// Receipt comparison after authenticating the same host/storage/workspace. epochKeyed hashes stay opaque.
public struct RuntimeReceiptExpectation: Sendable {
    public let commandID: UUID
    public let runID: UUID
    public let kind: RuntimeCommand.Kind
    public let approvalID: UUID?
    public let acceptedServiceEpoch: UUID
    public let scheme: RuntimePayloadHashScheme
    public let payloadHash: String?
    public init(commandID: UUID, runID: UUID, kind: RuntimeCommand.Kind, approvalID: UUID?,
                acceptedServiceEpoch: UUID, scheme: RuntimePayloadHashScheme, payloadHash: String?) {
        self.commandID = commandID; self.runID = runID; self.kind = kind; self.approvalID = approvalID
        self.acceptedServiceEpoch = acceptedServiceEpoch; self.scheme = scheme; self.payloadHash = payloadHash
    }
    public func matches(_ receipt: RuntimeReceipt) -> Bool {
        guard receipt.commandID == commandID, receipt.runID == runID, receipt.commandKind == kind,
              receipt.approvalID == approvalID, receipt.acceptedServiceEpoch == acceptedServiceEpoch,
              receipt.payloadHashScheme == scheme, receipt.payloadHash.range(of: "^[0-9a-fA-F]{64}$", options: .regularExpression) != nil else { return false }
        switch scheme {
        case .sha256: return payloadHash != nil && receipt.payloadHash == payloadHash
        case .epochKeyed: return payloadHash == nil
        }
    }
}
