import Foundation
import PlocCore
import PlocRuntimeProtocol

/// Transient view of the runtime authority. Only `projection` is stored in WorkflowStore.
/// Keep this value for an exact retry; refreshing must not rewrite an old command's revision.
public struct WorkflowProviderRequest: Sendable, Identifiable {
    public var id: UUID { approval.id }
    public let dispatch: WorkflowDispatch
    public let bindingDigest: String
    public let runtimeRevision: UInt64
    public let approval: RuntimeApproval
    public let receipt: RuntimeReceipt?
    public let canAnswer: Bool
    public let projection: WorkflowRequest
    public var receivedAt: Date? = nil

    static func target(bindingDigest: String, approval: RuntimeApproval) throws -> String {
        var original = approval; original.state = .pending
        return WorkflowDigest.hash(Data(bindingDigest.utf8) + (try WorkflowDigest.encode(original)))
    }
}

struct WorkflowProviderRequestObservation: Sendable {
    struct Item: Sendable {
        let approval: RuntimeApproval
        let receipt: RuntimeReceipt?
        var receivedAt: Date? = nil
    }
    let snapshot: RuntimeSnapshot
    let startReceipt: RuntimeReceipt?
    let items: [Item]
}

public struct WorkflowRequestReport: Sendable {
    public struct Failure: Sendable {
        public let workflowID: UUID
        public let commandID: UUID
        public let error: any Error
    }
    public var requests: [WorkflowProviderRequest] = []
    public var failures: [Failure] = []
}

/// Provider requests only. Plan/merge/recovery decisions retain their separate authority.
public struct WorkflowRequestRouter: Sendable {
    private let store: WorkflowStore
    private let runtime: WorkflowRuntimeBinding
    public init(store: WorkflowStore, runtime: WorkflowRuntimeBinding) {
        self.store = store; self.runtime = runtime
    }
    /// A failed source is explicitly reported, never silently shown as an empty inbox.
    public func refresh() async throws -> WorkflowRequestReport {
        var report = WorkflowRequestReport()
        for workflow in try store.workflows() {
            for command in try store.commands(workflowID: workflow.id) {
                try Task.checkCancellation()
                do {
                    let dispatch = try JSONDecoder().decode(WorkflowDispatch.self, from: command.payload)
                    report.requests += try await runtime.providerRequests(dispatch)
                } catch is CancellationError { throw CancellationError() }
                catch { report.failures.append(.init(workflowID: workflow.id, commandID: command.id, error: error)) }
            }
        }
        return report
    }
    /// commandID is supplied by the caller and retained through retries/receipt queries.
    /// Answers are transient and use the runtime's epoch-keyed digest, never workflow events.
    public func answer(_ request: WorkflowProviderRequest, commandID: UUID,
                       allow: Bool, answers: [String: String] = [:]) async throws -> RuntimeReceipt {
        try await runtime.answerProviderRequest(request, commandID: commandID, allow: allow, answers: answers)
    }
    public func receipt(_ request: WorkflowProviderRequest, commandID: UUID) async throws -> RuntimeReceipt? {
        try await runtime.providerRequestReceipt(request, commandID: commandID)
    }
}

struct WorkflowProviderRequestAdmission: RuntimeCommandAdmission {
    let store: WorkflowStore
    let dispatch: WorkflowDispatch
    let validate: @Sendable () throws -> Void
    func commit(_ body: () throws -> RuntimeReceipt) throws -> RuntimeReceipt {
        try store.withProviderRequestAdmission(dispatch) {
            try validate()
            return try body()
        }
    }
}
