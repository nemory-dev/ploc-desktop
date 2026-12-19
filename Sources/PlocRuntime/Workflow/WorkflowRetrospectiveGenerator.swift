import Foundation
import PlocCore

struct WorkflowRetrospectiveInvocation: Codable, Equatable, Sendable {
    let call: WorkflowRetrospectiveCall
    let record: WorkflowRetrospectiveRecord
    init(call: WorkflowRetrospectiveCall, record: WorkflowRetrospectiveRecord) throws {
        try call.validate(record: record)
        var pending = call; pending.resolution = nil
        self.call = pending; self.record = record
    }
    var id: UUID { call.id }
    var projectID: UUID { call.projectID }
    var workflowID: UUID { call.workflowID }
    func context() throws -> WorkflowContextPacket { try call.context(record: record) }
    func dispatch() -> WorkflowDispatch {
        let attempt = WorkflowAttempt(id: id, stepID: id, planID: record.id, commandID: id, provider: .codex, role: .retrospective)
        return .init(workflowID: workflowID, projectID: projectID, planDigest: call.request.recordDigest, attempt: attempt,
            reservation: .init(attemptID: id, inputArtifactIDs: [], scheduledAt: call.startedAt, deadline: call.deadline, ordinal: 1))
    }
}
struct WorkflowRetrospectiveObservationResult: Sendable {
    let status: WorkflowPlanningRecoveryStatus
    let draft: WorkflowRetrospectiveDraft?
    let evidenceDigest: String
    let message: String
}
protocol WorkflowRetrospectiveProvider: Sendable {
    func run(_ invocation: WorkflowRetrospectiveInvocation) async throws
    func observe(_ invocation: WorkflowRetrospectiveInvocation) async throws -> WorkflowRetrospectiveObservationResult
    func retrospectiveUsage(_ invocation: WorkflowRetrospectiveInvocation) async throws -> WorkflowUsageReport?
    func close() async
}

actor WorkflowRetrospectiveGenerator: WorkflowRetrospectiveUsageReader {
    let store: WorkflowStore
    let provider: any WorkflowRetrospectiveProvider
    private var busy = false
    init(store: WorkflowStore, provider: any WorkflowRetrospectiveProvider) { self.store = store; self.provider = provider }
    func generate(_ request: WorkflowRetrospectiveDraftRequest) async throws -> WorkflowRetrospectiveCall {
        guard !busy else { throw WorkflowError.conflict }
        busy = true; defer { busy = false }
        if let saved = try store.retrospectiveCalls().first(where: { $0.id == request.id }) {
            guard saved.request == request else { throw WorkflowError.conflict }
            // Same request never resubmits, even if the parent died before runtime binding.
            return saved
        }
        guard let record = try store.retrospectives().first(where: { $0.id == request.recordID }) else { throw WorkflowError.invalidReference }
        let call = WorkflowRetrospectiveCall(request: request, workflowID: record.capture.workflowID, projectID: record.projectID, startedAt: Date())
        let invocation = try WorkflowRetrospectiveInvocation(call: call, record: record)
        _ = try invocation.context() // Fail closed on the existing prompt limit; never truncate evidence.
        try Task.checkCancellation()
        _ = try store.reserveRetrospectiveCall(call)
        // A thrown run can still have a durable response. Only original runtime evidence resolves it.
        do { try await provider.run(invocation) }
        catch is CancellationError { throw CancellationError() }
        catch {
            let observed = try await provider.observe(invocation)
            if [.alive, .unknown].contains(observed.status) { throw error }
            return try resolve(invocation, observed: observed)
        }
        try Task.checkCancellation()
        return try resolve(invocation, observed: await provider.observe(invocation))
    }
    func refresh(_ id: UUID) async throws -> WorkflowRetrospectiveCall {
        guard !busy else { throw WorkflowError.conflict }
        busy = true; defer { busy = false }
        let invocation = try invocation(id)
        guard let call = try store.retrospectiveCalls().first(where: { $0.id == id }) else { throw WorkflowError.invalidReference }
        if call.resolution != nil { return call }
        let observed = try await provider.observe(invocation)
        try Task.checkCancellation()
        return try resolve(invocation, observed: observed)
    }
    func invocation(_ id: UUID) throws -> WorkflowRetrospectiveInvocation {
        guard let call = try store.retrospectiveCalls().first(where: { $0.id == id }),
              let record = try store.retrospectives().first(where: { $0.id == call.request.recordID }) else { throw WorkflowError.invalidReference }
        return try .init(call: call, record: record)
    }
    private func resolve(_ invocation: WorkflowRetrospectiveInvocation, observed: WorkflowRetrospectiveObservationResult) throws -> WorkflowRetrospectiveCall {
        guard [.completed, .failed, .notAccepted].contains(observed.status) else { return invocation.call }
        if observed.status == .completed {
            guard let draft = observed.draft else { throw WorkflowError.invalidReference }
            try draft.validate(request: invocation.call.request, record: invocation.record)
        } else if observed.draft != nil { throw WorkflowError.invalidReference }
        let resolution = WorkflowRetrospectiveResolution(outcome: observed.status == .completed ? .completed : .failed,
            evidenceDigest: observed.evidenceDigest, message: observed.message, draft: observed.draft)
        return try store.resolveRetrospectiveCall(invocation.call, resolution: resolution)
    }
    func retrospectiveUsage(_ call: WorkflowRetrospectiveCall) async throws -> WorkflowUsageReport? {
        try await provider.retrospectiveUsage(invocation(call.id))
    }
    func archiveEvidence(_ calls: [WorkflowRetrospectiveCall]) async throws -> String {
        guard !busy else { throw WorkflowError.conflict }
        var digests: [String] = []
        for call in calls {
            guard let resolution = call.resolution else { throw WorkflowArtifactError.incomplete }
            let observed = try await provider.observe(invocation(call.id))
            guard [.completed, .failed, .notAccepted].contains(observed.status),
                  (observed.status == .completed) == (resolution.outcome == .completed),
                  observed.draft == resolution.draft else { throw WorkflowArtifactError.incomplete }
            digests.append(observed.evidenceDigest)
        }
        return try WorkflowDigest.hash(WorkflowDigest.encode(digests))
    }
    func close() async { await provider.close() }
}
