import Foundation

public struct RuntimeStartTask: Codable, Equatable, Sendable {
    public let goal: String
    public init(goal: String) { self.goal = goal }
}

public enum RuntimePayloadHashScheme: String, Codable, Sendable { case sha256, epochKeyed }

public struct RuntimeReceipt: Codable, Equatable, Sendable {
    /// observed means transport/process evidence, never that the user's goal succeeded.
    public enum Delivery: String, Codable, Sendable { case notDispatched, dispatching, written, observed, unknown }
    public let commandID: UUID
    public let payloadHash: String
    public let acceptedRevision: UInt64
    public let runID: UUID
    public var delivery: Delivery
    public var eventSequence: UInt64
    /// A settled parallel operation may fail after its durable acceptance reply.
    /// Absent on older receipts and on unknown outcomes recovered after restart.
    public var failure: RuntimeFailure?
    public let approvalID: UUID?
    public let terminalSequence: UInt64?
    public let taskID: UUID?
    public let groupID: UUID?
    public let payloadHashScheme: RuntimePayloadHashScheme?
    public let commandKind: RuntimeCommand.Kind?
    public let acceptedServiceEpoch: UUID?
    public init(commandID: UUID, payloadHash: String, acceptedRevision: UInt64, runID: UUID,
                delivery: Delivery = .notDispatched, eventSequence: UInt64 = 0, approvalID: UUID? = nil, terminalSequence: UInt64? = nil,
                taskID: UUID? = nil, groupID: UUID? = nil, payloadHashScheme: RuntimePayloadHashScheme? = nil,
                commandKind: RuntimeCommand.Kind? = nil, acceptedServiceEpoch: UUID? = nil, failure: RuntimeFailure? = nil) {
        self.commandID = commandID; self.payloadHash = payloadHash; self.acceptedRevision = acceptedRevision
        self.runID = runID; self.delivery = delivery; self.eventSequence = eventSequence
        self.failure = failure
        self.approvalID = approvalID
        self.terminalSequence = terminalSequence
        self.taskID = taskID; self.groupID = groupID
        self.payloadHashScheme = payloadHashScheme; self.commandKind = commandKind; self.acceptedServiceEpoch = acceptedServiceEpoch
    }
}

public struct RuntimeProcessRecord: Codable, Equatable, Sendable {
    public let pid: Int32
    public let pgid: Int32
    public let uid: UInt32
    public let startSeconds: UInt64
    public let startMicroseconds: UInt64
    public let bootID: String
    public init(pid: Int32, pgid: Int32, uid: UInt32, startSeconds: UInt64, startMicroseconds: UInt64, bootID: String) {
        self.pid = pid; self.pgid = pgid; self.uid = uid
        self.startSeconds = startSeconds; self.startMicroseconds = startMicroseconds; self.bootID = bootID
    }
}

/// Exact Claude log boundary, independent of a terminal screen or UI lifetime.
public struct RuntimeResponseCursor: Codable, Equatable, Sendable {
    public let file: URL
    public let sessionID: String
    public let offset: UInt64
    public let identity: String?
    public init(file: URL, sessionID: String, offset: UInt64, identity: String?) {
        self.file = file; self.sessionID = sessionID; self.offset = offset; self.identity = identity
    }
}

public struct RuntimeRunSnapshot: Codable, Equatable, Sendable, Identifiable {
    public enum State: String, Codable, Sendable {
        case preparing, running, stopping, exited, failed, interrupted, unknown
        public var isActive: Bool { self == .preparing || self == .running || self == .stopping }
    }
    public let id: UUID
    public let generation: UUID
    public let commandID: UUID
    public var goal: String
    public var state: State
    public var process: RuntimeProcessRecord?
    public var exitCode: Int32?
    public var outputTruncated: Bool
    public var providerSessionID: String?
    public var terminalClientRequired: Bool?
    public var assistantResponse: String?
    public var assistantResponseTruncated: Bool?
    public var responseNotice: String?
    public var claudeResponseCursor: RuntimeResponseCursor?
    public var outputStatus: RuntimeOutputStatus?
    public init(id: UUID = UUID(), generation: UUID = UUID(), commandID: UUID, goal: String) {
        self.id = id; self.generation = generation; self.commandID = commandID; self.goal = goal
        state = .preparing; process = nil; exitCode = nil; outputTruncated = false; providerSessionID = nil
    }
}

public struct RuntimeSnapshot: Codable, Sendable {
    public let eventSequence: UInt64
    public let storageID: UUID?
    public let workspaceID: UUID?
    public let revision: UInt64?
    public let runs: [RuntimeRunSnapshot]
    public let approvals: [RuntimeApproval]?
    public init(eventSequence: UInt64, storageID: UUID, workspaceID: UUID, revision: UInt64, runs: [RuntimeRunSnapshot], approvals: [RuntimeApproval]? = nil) {
        self.eventSequence = eventSequence; self.storageID = storageID; self.workspaceID = workspaceID
        self.revision = revision; self.runs = runs
        self.approvals = approvals
    }
}

public struct RuntimeEvent: Codable, Sendable {
    public enum Kind: String, Codable, Sendable { case runChanged, output, commandAccepted, recovery, approvalChanged, operationChanged }
    public enum Stream: String, Codable, Sendable { case stdout, stderr }
    public var sequence: UInt64
    public let kind: Kind
    public let runID: UUID
    public let state: RuntimeRunSnapshot.State?
    public let stream: Stream?
    public let bytes: Data?
    public let approvalID: UUID?
    public let terminalSize: RuntimeTerminalSize?
    public let terminalClientRequired: Bool?
    public let outputCoverage: RuntimeOutputCoverage?
    public init(kind: Kind, runID: UUID, state: RuntimeRunSnapshot.State? = nil,
                stream: Stream? = nil, bytes: Data? = nil, approvalID: UUID? = nil, terminalSize: RuntimeTerminalSize? = nil,
                terminalClientRequired: Bool? = nil, outputCoverage: RuntimeOutputCoverage? = nil) {
        sequence = 0; self.kind = kind; self.runID = runID; self.state = state; self.stream = stream; self.bytes = bytes
        self.approvalID = approvalID
        self.terminalSize = terminalSize; self.terminalClientRequired = terminalClientRequired
        self.outputCoverage = outputCoverage
    }
}

public struct RuntimeEventPage: Codable, Sendable {
    public let nextSequence: UInt64
    public let events: [RuntimeEvent]
    public let hasMore: Bool
    public init(nextSequence: UInt64, events: [RuntimeEvent], hasMore: Bool) {
        self.nextSequence = nextSequence; self.events = events; self.hasMore = hasMore
    }
}
