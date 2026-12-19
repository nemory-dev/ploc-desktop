import Foundation
import PlocCore

enum WorkflowPlanningOutput: Codable, Equatable, Sendable {
    case plan([WorkflowStep])
    case review(WorkflowReviewResult)
}
protocol WorkflowPlanningProvider: WorkflowPlanningUsageReader {
    func run(_ invocation: WorkflowPlanningInvocation) async throws -> WorkflowPlanningOutput
    func validate(_ invocation: WorkflowPlanningInvocation, output: WorkflowPlanningOutput) async throws
    func observe(_ invocation: WorkflowPlanningInvocation) async throws -> WorkflowPlanningObservation
    func close() async
}

extension WorkflowPlanningProvider {
    func planningUsage(_ invocation: WorkflowPlanningInvocation) async throws -> WorkflowUsageReport? { nil }
    func observe(_ invocation: WorkflowPlanningInvocation) async throws -> WorkflowPlanningObservation {
        throw WorkflowAdapterError.unsupportedCapability
    }
}

actor WorkflowPlanningService: WorkflowPlanningUsageReader {
    let store: WorkflowStore
    let provider: any WorkflowPlanningProvider
    private var busy = false
    init(store: WorkflowStore, provider: any WorkflowPlanningProvider) { self.store = store; self.provider = provider }
    func create(project: WorkflowProject, goal: String, scope: WorkflowPlanningScope) throws -> WorkflowRecord {
        guard project.isSynthetic else { throw WorkflowAdapterError.actualGateClosed }
        try scope.validate()
        var record = WorkflowRecord(projectID: project.id, goal: goal)
        record.planning = .init(scope: scope)
        try record.validate(project: project)
        try store.saveProject(project)
        try store.createWorkflow(record)
        return record
    }
    func generate(_ id: UUID, expectedRevision: UInt64) async throws {
        guard try !store.isManualMeasurement(id) else { throw WorkflowError.invalidTransition }
        guard !busy, try store.retrospectiveCalls().allSatisfy({ $0.resolution != nil }), try store.workflows().allSatisfy({ $0.planning?.activeCallID == nil }) else { throw WorkflowError.conflict }
        busy = true; defer { busy = false }
        var record = try editable(id, revision: expectedRevision)
        guard record.planning?.activeCallID == nil else { throw WorkflowError.invalidTransition }
        if record.state != .planning {
            try store.transitionWorkflow(id, to: .planning, expectedRevision: record.revision)
            record = try store.loadWorkflow(id)
        }
        do {
            if record.plans.isEmpty { try await call(id, role: .planning) }
            while true {
                record = try store.loadWorkflow(id)
                let state = try planning(record), plan = try currentPlan(record)
                if state.reviews.last?.planID != plan.id { try await call(id, role: .review) }
                record = try store.loadWorkflow(id)
                let reviewed = try planning(record), review = try currentReview(record)
                let blockers = try review.result.contentBlockers(expected: review.invocation.binding(), dispositions: [],
                    readOnlyVerified: true, inputComplete: true)
                if blockers.isEmpty {
                    try store.transitionWorkflow(id, to: .awaitingPlanApproval, expectedRevision: record.revision)
                    return
                }
                // Incomplete/failed review cannot authorize either an implementation or an automatic correction.
                guard blockers == [.unresolvedFinding], review.result.verdict == .revise,
                      reviewed.corrections < min(2, record.policy.maxRetries) else { return }
                try await call(id, role: .planning)
            }
        } catch {
            let current = try store.loadWorkflow(id)
            try store.updateWorkflow(id, expectedRevision: current.revision) { $0.planning?.error = String(describing: error) }
            throw error
        }
    }
    func replaceSteps(_ id: UUID, revision: UInt64, steps: [WorkflowStep]) throws {
        guard !busy else { throw WorkflowError.conflict }
        let record = try editable(id, revision: revision), state = try planning(record)
        guard state.activeCallID == nil else { throw WorkflowError.invalidTransition }
        let plan = try WorkflowPlanVersion(workflowID: id, version: (record.plans.last?.version ?? 0) + 1, steps: steps)
        try state.scope.validate(plan)
        try store.updateWorkflow(id, expectedRevision: revision) {
            $0.plans.append(plan); $0.planning?.error = nil; $0.planning?.approval = nil
            if $0.state != .planning { try $0.transition(to: .planning, expectedRevision: revision) }
        }
    }
    func approval(_ id: UUID, dispositions: [WorkflowReviewDisposition]) async throws -> WorkflowPlanApprovalRequest {
        let record = try store.loadWorkflow(id), state = try planning(record), review = try currentReview(record)
        guard !busy, state.activeCallID == nil, record.execution == nil else { throw WorkflowError.invalidTransition }
        try await provider.validate(review.invocation, output: .review(review.result))
        guard try store.loadWorkflow(id) == record else { throw WorkflowError.conflict }
        let currentGate = try gate(record, dispositions: dispositions)
        _ = try currentGate.approval(workflowRevision: record.revision)
        if record.state == .planning {
            try store.transitionWorkflow(id, to: .awaitingPlanApproval, expectedRevision: record.revision)
            return try currentGate.approval(workflowRevision: store.loadWorkflow(id).revision)
        }
        guard record.state == .awaitingPlanApproval else { throw WorkflowError.invalidTransition }
        return try currentGate.approval(workflowRevision: record.revision)
    }
    func validateApproval(_ request: WorkflowPlanApprovalRequest) async throws {
        guard try await approval(request.workflowID, dispositions: request.dispositions) == request else { throw WorkflowError.conflict }
    }
    func activate(_ request: WorkflowPlanApprovalRequest, now: Date) async throws {
        let record = try store.loadWorkflow(request.workflowID)
        if let original = record.planning?.approval {
            guard original == request, record.execution?.planID == request.planID else { throw WorkflowError.conflict }
            return
        }
        try await validateApproval(request)
        try store.activateSynthetic(request.workflowID, planID: request.planID, expectedRevision: request.workflowRevision, now: now, approval: request)
    }
    func recovery(_ id: UUID) async throws -> WorkflowPlanningRecovery {
        guard !busy else { throw WorkflowError.conflict }
        let record = try store.loadWorkflow(id)
        guard let call = record.planning?.calls.last, record.planning?.activeCallID == call.id else { throw WorkflowError.invalidTransition }
        let observed = try await provider.observe(call)
        guard try store.loadWorkflow(id) == record else { throw WorkflowError.conflict }
        return .init(workflowID: id, workflowRevision: record.revision, callID: call.id, status: observed.status,
                     evidenceDigest: observed.evidenceDigest, message: observed.message, canConfirmTermination: observed.canConfirmTermination)
    }
    func validateAcceptedPlan(_ request: WorkflowPlanApprovalRequest) async throws {
        guard !busy else { throw WorkflowError.conflict }
        let record = try store.loadWorkflow(request.workflowID), review = try currentReview(record)
        guard record.planning?.approval == request, record.acceptedPlanID == request.planID else { throw WorkflowError.conflict }
        try await provider.validate(review.invocation, output: .review(review.result))
        guard try store.loadWorkflow(record.id) == record else { throw WorkflowError.conflict }
    }
    func resolve(_ request: WorkflowPlanningRecovery, reason: String, confirmStopped: Bool = false) async throws {
        let abandonment = request.status == .unknown && request.canConfirmTermination && confirmStopped
        guard !busy, request.canResolve || abandonment,
              let outcome = WorkflowPlanningResolution.Outcome(rawValue: abandonment ? "abandoned" : request.status.rawValue),
              !reason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, reason.utf8.count <= 4096 else { throw WorkflowError.invalidTransition }
        busy = true; defer { busy = false }
        let resolution = WorkflowPlanningResolution(callID: request.callID, outcome: outcome, evidenceDigest: request.evidenceDigest, reason: reason)
        let record = try store.loadWorkflow(request.workflowID)
        if let saved = record.planning?.resolutions?.first(where: { $0.callID == request.callID }) {
            guard saved == resolution else { throw WorkflowError.conflict }; return
        }
        guard record.revision == request.workflowRevision, let call = record.planning?.calls.last,
              call.id == request.callID, record.planning?.activeCallID == call.id else { throw WorkflowError.conflict }
        let observed = try await provider.observe(call)
        guard observed.status == request.status, observed.evidenceDigest == request.evidenceDigest,
              observed.canConfirmTermination == request.canConfirmTermination,
              try store.loadWorkflow(record.id) == record else { throw WorkflowError.conflict }
        if request.status == .completed {
            guard let output = observed.output else { throw WorkflowAdapterError.invalidBinding }
            try await provider.validate(call, output: output)
            guard try store.loadWorkflow(record.id) == record else { throw WorkflowError.conflict }
            try apply(output, invocation: call, record: record, resolution: resolution)
        } else {
            try store.updateWorkflow(record.id, expectedRevision: record.revision) {
                $0.planning?.activeCallID = nil
                $0.planning?.resolutions = (record.planning?.resolutions ?? []) + [resolution]
                $0.planning?.error = request.message
            }
        }
    }
    private func call(_ id: UUID, role: WorkflowRole) async throws {
        let record = try store.loadWorkflow(id), state = try planning(record)
        guard state.activeCallID == nil else { throw WorkflowError.invalidTransition }
        let invocation = WorkflowPlanningInvocation(projectID: record.projectID, workflowID: id, role: role, goal: record.goal,
            scope: state.scope, plan: record.plans.last, feedback: role == .planning ? state.reviews.last?.result : nil)
        _ = try invocation.context()
        try store.updateWorkflow(id, expectedRevision: record.revision) {
            $0.planning?.calls.append(invocation); $0.planning?.activeCallID = invocation.id; $0.planning?.error = nil
        }
        let started = try store.loadWorkflow(id)
        let output = try await provider.run(invocation)
        try await provider.validate(invocation, output: output)
        guard try store.loadWorkflow(id) == started else { throw WorkflowError.conflict }
        try apply(output, invocation: invocation, record: started)
    }
    private func apply(_ output: WorkflowPlanningOutput, invocation: WorkflowPlanningInvocation, record: WorkflowRecord,
                       resolution: WorkflowPlanningResolution? = nil) throws {
        let state = try planning(record), id = record.id
        guard state.activeCallID == invocation.id else { throw WorkflowError.conflict }
        var plan: WorkflowPlanVersion?, review: WorkflowPlanningReview?
        switch (invocation.role, output) {
        case (.planning, .plan(let steps)):
            let value = try WorkflowPlanVersion(workflowID: id, version: (record.plans.last?.version ?? 0) + 1, steps: steps)
            try state.scope.validate(value); plan = value
        case (.review, .review(let result)):
            try result.validate()
            guard try result.binding == invocation.binding() else { throw WorkflowAdapterError.invalidBinding }
            review = .init(invocation: invocation, result: result)
        default: throw WorkflowAdapterError.invalidBinding
        }
        try store.updateWorkflow(id, expectedRevision: record.revision) {
            if let plan {
                $0.plans.append(plan)
                if invocation.plan != nil { $0.planning?.corrections += 1 }
            }
            if let review { $0.planning?.reviews.append(review) }
            $0.planning?.activeCallID = nil; $0.planning?.error = nil
            if let resolution { $0.planning?.resolutions = (state.resolutions ?? []) + [resolution] }
        }
    }
    private func editable(_ id: UUID, revision: UInt64) throws -> WorkflowRecord {
        let record = try store.loadWorkflow(id)
        guard record.revision == revision else { throw WorkflowError.conflict }
        guard record.execution == nil, [.draft, .planning, .awaitingPlanApproval].contains(record.state),
              record.planning?.approval == nil else { throw WorkflowError.invalidTransition }
        return record
    }
    private func planning(_ record: WorkflowRecord) throws -> WorkflowPlanningState {
        guard let value = record.planning else { throw WorkflowError.invalidReference }; return value
    }
    private func currentPlan(_ record: WorkflowRecord) throws -> WorkflowPlanVersion {
        guard let value = record.plans.last else { throw WorkflowError.invalidReference }; return value
    }
    private func currentReview(_ record: WorkflowRecord) throws -> WorkflowPlanningReview {
        guard let review = record.planning?.reviews.last, review.planID == record.plans.last?.id else { throw WorkflowError.invalidReference }
        return review
    }
    private func gate(_ record: WorkflowRecord, dispositions: [WorkflowReviewDisposition]) throws -> WorkflowPlanGate {
        let state = try planning(record), review = try currentReview(record), plan = try currentPlan(record)
        try state.scope.validate(plan)
        return try .init(plan: plan, binding: review.invocation.binding(), review: review.result,
                         scopeDigest: state.scope.digest, readOnlyVerified: true, inputComplete: true, dispositions: dispositions)
    }
    func archiveEvidence(_ workflow: WorkflowRecord) async throws -> String {
        guard !busy, workflow.planning?.activeCallID == nil else { throw WorkflowError.conflict }
        var digests: [String] = []
        for call in workflow.planning?.calls ?? [] {
            let observed = try await provider.observe(call)
            let abandoned = workflow.planning?.resolutions?.first { $0.callID == call.id && $0.outcome == .abandoned }
            guard [.completed, .failed, .notAccepted].contains(observed.status) ||
                (observed.status == .unknown && observed.canConfirmTermination && abandoned?.evidenceDigest == observed.evidenceDigest)
            else { throw WorkflowArtifactError.incomplete }
            digests.append(observed.evidenceDigest)
        }
        return try WorkflowDigest.hash(WorkflowDigest.encode(digests))
    }
    func close() async { await provider.close() }
    func planningUsage(_ invocation: WorkflowPlanningInvocation) async throws -> WorkflowUsageReport? {
        try await provider.planningUsage(invocation)
    }
}
