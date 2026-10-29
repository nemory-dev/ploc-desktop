import Foundation

/// JSON-RPC IDs retain their type. Display text is never a routing key.
public enum RuntimeWireID: Codable, Equatable, Hashable, Sendable {
    case integer(Int64), string(String)
    public init(from decoder: any Decoder) throws {
        let value = try decoder.singleValueContainer()
        if let integer = try? value.decode(Int64.self) { self = .integer(integer) }
        else { self = .string(try value.decode(String.self)) }
    }
    public func encode(to encoder: any Encoder) throws {
        var value = encoder.singleValueContainer()
        switch self {
        case .integer(let integer): try value.encode(integer)
        case .string(let string): try value.encode(string)
        }
    }
}

public struct RuntimeApprovalScope: Codable, Equatable, Sendable {
    public var storageID: UUID
    public var serviceEpoch: UUID
    public var workspaceID: UUID
    public var taskID: UUID
    public var runID: UUID
    public var runGeneration: UUID
    public var providerConnectionGeneration: UUID
    public var providerSessionID: String
    public var turnID: String
    public var wireID: RuntimeWireID
    public var method: String
    public var targetHash: String
    public var approvalRevision: UInt64
    public init(storageID: UUID, serviceEpoch: UUID, workspaceID: UUID, taskID: UUID, runID: UUID,
                runGeneration: UUID, providerConnectionGeneration: UUID, providerSessionID: String,
                turnID: String, wireID: RuntimeWireID, method: String, targetHash: String,
                approvalRevision: UInt64 = 1) {
        self.storageID = storageID; self.serviceEpoch = serviceEpoch; self.workspaceID = workspaceID
        self.taskID = taskID; self.runID = runID; self.runGeneration = runGeneration
        self.providerConnectionGeneration = providerConnectionGeneration; self.providerSessionID = providerSessionID
        self.turnID = turnID; self.wireID = wireID; self.method = method
        self.targetHash = targetHash; self.approvalRevision = approvalRevision
    }
}

public struct RuntimeInputQuestion: Codable, Equatable, Sendable, Identifiable {
    public let id: String
    public let text: String
    public let options: [String]
    public let secret: Bool
    public init(id: String, text: String, options: [String] = [], secret: Bool = false) {
        self.id = id; self.text = text; self.options = options; self.secret = secret
    }
}

public struct RuntimeApproval: Codable, Equatable, Sendable, Identifiable {
    public enum State: String, Codable, Sendable { case pending, decided, invalidated }
    public let id: UUID
    public let scope: RuntimeApprovalScope
    public let detail: String
    public let questions: [RuntimeInputQuestion]
    public let canAllow: Bool
    /// Display deadline only; the current writer also checks a monotonic deadline.
    public let expiresAt: Date
    public var state: State
    public init(id: UUID = UUID(), scope: RuntimeApprovalScope, detail: String,
                questions: [RuntimeInputQuestion] = [], canAllow: Bool = true, expiresAt: Date,
                state: State = .pending) {
        self.id = id; self.scope = scope; self.detail = detail; self.questions = questions
        self.canAllow = canAllow; self.expiresAt = expiresAt; self.state = state
    }
}

public struct RuntimeApprovalAnswer: Codable, Equatable, Sendable {
    public let approvalID: UUID
    public let scope: RuntimeApprovalScope
    public let allow: Bool
    public let answers: [String: String]
    public init(approvalID: UUID, scope: RuntimeApprovalScope, allow: Bool, answers: [String: String] = [:]) {
        self.approvalID = approvalID; self.scope = scope; self.allow = allow; self.answers = answers
    }
}
