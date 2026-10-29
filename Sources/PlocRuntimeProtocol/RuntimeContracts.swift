import Foundation

public enum RuntimeLimits {
    public static let protocolMajor = 1
    public static let maxPayload = 1_048_576
}

public enum RuntimeFailure: String, Error, Codable, Sendable {
    case notReady, unsupported, versionMismatch, payloadTooLarge, malformed, handshakeRequired, connectionLost
    case invalidScope, staleEpoch, staleRevision, conflict, workspaceBusy, notFound, storageBlocked, quotaExceeded
    case accessChanged, alreadyDecided
}

public enum RuntimeCapability: String, Codable, Sendable { case health, syntheticExecution, receipts, snapshots, events, terminalLeases, outputLeases, workspaceOperations, parallelOperations, receiptHashSchemesV1, sharedWorkspace }
public struct RuntimeHandshake: Codable, Sendable {
    public let protocolMajor: Int
    public let schemaMajor: Int?
    public let serviceEpoch: UUID
    public let clientConnectionID: UUID
    public let maxPayload: Int
    public let capabilities: [RuntimeCapability]

    public init(serviceEpoch: UUID, clientConnectionID: UUID = UUID(), schemaMajor: Int? = nil,
                capabilities: [RuntimeCapability] = [.health], maxPayload: Int = RuntimeLimits.maxPayload) {
        protocolMajor = RuntimeLimits.protocolMajor
        self.schemaMajor = schemaMajor
        self.serviceEpoch = serviceEpoch
        self.clientConnectionID = clientConnectionID
        self.maxPayload = maxPayload
        self.capabilities = capabilities
    }
}

public struct RuntimeHealth: Codable, Sendable {
    public enum State: String, Codable, Sendable { case bootstrapOnly, ready, storageBlocked, draining, closed }
    public let state: State
    public let serviceEpoch: UUID
    public init(serviceEpoch: UUID, state: State = .bootstrapOnly) { self.state = state; self.serviceEpoch = serviceEpoch }
}

/// G0 still rejects mutations. The in-process host requires the complete scope below.
public struct RuntimeCommand: Codable, Sendable {
    public enum Kind: String, Codable, Sendable {
        case startTask, resumeRun, startReview, startFix, confirmExperience, dismissExperience
        case recordFeedback, refreshDiff, parallelOperation, answerApproval, interruptRun
        case terminalInput, terminalResize, purgeRunOutput
    }
    public var commandID: UUID
    public var kind: Kind
    public var storageID: UUID?
    public var serviceEpoch: UUID?
    public var workspaceID: UUID?
    public var expectedRevision: UInt64?
    public var startTask: RuntimeStartTask?
    public var runID: UUID?
    public var approvalAnswer: RuntimeApprovalAnswer?
    public var terminalInput: RuntimeTerminalInput?
    public var workspaceRoute: RuntimeWorkspaceRoute?
    public var workspaceMutation: RuntimeWorkspaceMutation?
    public var parallelMutation: RuntimeParallelMutation?
    public init(commandID: UUID = UUID(), kind: Kind, storageID: UUID? = nil, serviceEpoch: UUID? = nil,
                workspaceID: UUID? = nil, expectedRevision: UInt64? = nil,
                startTask: RuntimeStartTask? = nil, runID: UUID? = nil, approvalAnswer: RuntimeApprovalAnswer? = nil,
                terminalInput: RuntimeTerminalInput? = nil, workspaceRoute: RuntimeWorkspaceRoute? = nil,
                workspaceMutation: RuntimeWorkspaceMutation? = nil, parallelMutation: RuntimeParallelMutation? = nil) {
        self.commandID = commandID; self.kind = kind; self.storageID = storageID; self.serviceEpoch = serviceEpoch
        self.workspaceID = workspaceID; self.expectedRevision = expectedRevision
        self.startTask = startTask; self.runID = runID
        self.approvalAnswer = approvalAnswer
        self.terminalInput = terminalInput
        self.workspaceRoute = workspaceRoute; self.workspaceMutation = workspaceMutation; self.parallelMutation = parallelMutation
    }
}

// Initializers and semantics live with the durable execution contracts. G0 manufactures none.
public struct RuntimeTerminalLease: Codable, Sendable {
    public let leaseID: UUID
    public init(leaseID: UUID = UUID()) { self.leaseID = leaseID }
}

public struct RuntimeTerminalSize: Codable, Equatable, Sendable {
    public let columns: Int
    public let rows: Int
    public init(columns: Int, rows: Int) { self.columns = columns; self.rows = rows }
    public var isValid: Bool { (2...1000).contains(columns) && (2...1000).contains(rows) }
}

/// Raw terminal keys are transient. Only their keyed digest and delivery receipt are durable.
public struct RuntimeTerminalInput: Codable, Sendable {
    public let leaseID: UUID
    public let sequence: UInt64
    public let bytes: Data?
    public let size: RuntimeTerminalSize?
    public init(leaseID: UUID, sequence: UInt64, bytes: Data? = nil, size: RuntimeTerminalSize? = nil) {
        self.leaseID = leaseID; self.sequence = sequence; self.bytes = bytes; self.size = size
    }
}

public struct RuntimeRequest: Codable, Sendable {
    public enum Operation: String, Codable, Sendable {
        case handshake, health, execute, queryReceipt, snapshot, events, attachTerminal, releaseTerminal, attachOutput, releaseOutput, workspaceState, workspacePage, workspaceScope
    }
    public let protocolMajor: Int
    public let operation: Operation
    public let command: RuntimeCommand?
    public let identifier: UUID?
    public let afterSequence: UInt64?
    public let workspaceRoute: RuntimeWorkspaceRoute?
    public let workspaceCursor: RuntimeWorkspaceCursor?
    public init(protocolMajor: Int = RuntimeLimits.protocolMajor, operation: Operation,
                command: RuntimeCommand? = nil, identifier: UUID? = nil, afterSequence: UInt64? = nil, workspaceRoute: RuntimeWorkspaceRoute? = nil,
                workspaceCursor: RuntimeWorkspaceCursor? = nil) {
        self.protocolMajor = protocolMajor; self.operation = operation; self.command = command
        self.identifier = identifier; self.afterSequence = afterSequence
        self.workspaceRoute = workspaceRoute
        self.workspaceCursor = workspaceCursor
    }
}

public struct RuntimeReply: Codable, Sendable {
    public var failure: RuntimeFailure?
    public var handshake: RuntimeHandshake?
    public var health: RuntimeHealth?
    public var receipt: RuntimeReceipt?
    public var snapshot: RuntimeSnapshot?
    public var events: RuntimeEventPage?
    public var terminal: RuntimeTerminalLease?
    public var outputLease: RuntimeOutputLease?
    public var workspace: RuntimeWorkspaceProjection?
    public var workspacePage: RuntimeWorkspacePage?
    public var workspaceScope: RuntimeWorkspaceScope?
    public init(failure: RuntimeFailure? = nil, handshake: RuntimeHandshake? = nil, health: RuntimeHealth? = nil,
                receipt: RuntimeReceipt? = nil, snapshot: RuntimeSnapshot? = nil,
                events: RuntimeEventPage? = nil, terminal: RuntimeTerminalLease? = nil, outputLease: RuntimeOutputLease? = nil, workspace: RuntimeWorkspaceProjection? = nil,
                workspacePage: RuntimeWorkspacePage? = nil, workspaceScope: RuntimeWorkspaceScope? = nil) {
        self.failure = failure; self.handshake = handshake; self.health = health
        self.receipt = receipt; self.snapshot = snapshot; self.events = events; self.terminal = terminal
        self.outputLease = outputLease
        self.workspace = workspace
        self.workspacePage = workspacePage
        self.workspaceScope = workspaceScope
    }
}
