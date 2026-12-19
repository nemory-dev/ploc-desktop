import Foundation
import PlocCore

public protocol WorkflowUsageReader: Sendable {
    /// Trusted local reader; validates original runtime identity and never submits work.
    func usage(_ dispatch: WorkflowDispatch) async throws -> WorkflowUsageReport?
}

extension WorkflowRuntimeBinding: WorkflowUsageReader {}

public protocol WorkflowPlanningUsageReader: Sendable {
    func planningUsage(_ invocation: WorkflowPlanningInvocation) async throws -> WorkflowUsageReport?
}

public protocol WorkflowRetrospectiveUsageReader: Sendable {
    func retrospectiveUsage(_ call: WorkflowRetrospectiveCall) async throws -> WorkflowUsageReport?
}
public struct WorkflowRetrospectiveUsage: Sendable {
    public let call: WorkflowRetrospectiveCall
    public let report: WorkflowUsageReport?
    public let error: (any Error)?
}

public struct WorkflowPlanningUsage: Sendable {
    public let invocation: WorkflowPlanningInvocation
    public let isActive: Bool
    public let report: WorkflowUsageReport?
    public let error: (any Error)?
}

public struct WorkflowAttemptUsage: Sendable {
    public let attempt: WorkflowAttempt
    public let commandRevision: UInt64
    public let holdsProviderSlot: Bool
    /// nil with no error means missing/unsupported; a read failure stays visible separately.
    public let report: WorkflowUsageReport?
    public let error: (any Error)?
}

public struct WorkflowProviderUsage: Sendable {
    public let provider: WorkflowProvider
    public let attemptCount: Int
    public let completeAttemptCount: Int
    public let observedInputTokens: Int64?
    /// Complete attempt observations only. Workflow settlement is a separate condition.
    public let inputTokens: Int64?
    public let coverage: WorkflowCoverage
}

public struct WorkflowUsageSummary: Sendable {
    public let workflowID: UUID
    public let projectID: UUID
    public let workflowRevision: UInt64
    public let sampledAt: Date
    public let source: WorkflowEvidenceSource
    public let isFinal: Bool
    public let attempts: [WorkflowAttemptUsage]
    public let providers: [WorkflowProviderUsage]
    public var planningCalls: [WorkflowPlanningUsage] = []
    public var retrospectiveCalls: [WorkflowRetrospectiveUsage] = []

    /// The caller supplies the original trial ID and independently evaluated outcome.
    /// This creates a value only; it neither accepts work nor persists an evaluation.
    public func trial(id: UUID, studyID: UUID, provider: WorkflowProvider,
                      outcome: WorkflowTrialOutcome, humanMinutes: Double? = nil) throws -> WorkflowTrial {
        guard let usage = providers.first(where: { $0.provider == provider }) else { throw WorkflowError.invalidReference }
        let coverage: WorkflowCoverage = isFinal ? usage.coverage : usage.observedInputTokens == nil ? .unknown : .partial
        let trial = WorkflowTrial(id: id, studyID: studyID, workflowID: workflowID, provider: provider, outcome: outcome,
            humanMinutes: humanMinutes, inputTokens: usage.observedInputTokens, coverage: coverage, source: source)
        try trial.validate(); return trial
    }
}

public struct WorkflowUsageMeasurement: Sendable {
    private let store: WorkflowStore
    private let reader: any WorkflowUsageReader
    private let planningReader: (any WorkflowPlanningUsageReader)?
    private let retrospectiveReader: (any WorkflowRetrospectiveUsageReader)?
    public init(store: WorkflowStore, reader: any WorkflowUsageReader, planningReader: (any WorkflowPlanningUsageReader)? = nil,
                retrospectiveReader: (any WorkflowRetrospectiveUsageReader)? = nil) {
        self.store = store; self.reader = reader; self.planningReader = planningReader; self.retrospectiveReader = retrospectiveReader
    }

    /// A sampled projection, not a cross-database transaction or an authorization to run.
    /// Revisions guard against losing a newly reserved attempt while an async read is in flight.
    public func summary(workflowID: UUID) async throws -> WorkflowUsageSummary {
        try Task.checkCancellation()
        let snapshot = try store.usageMeasurementSnapshot(workflowID), workflow = snapshot.workflow
        guard snapshot.project.isSynthetic else { throw WorkflowAdapterError.unsupportedCapability }
        guard Set(snapshot.commands.map(\.id)) == Set(workflow.attempts.map(\.commandID)) else {
            throw WorkflowAdapterError.invalidBinding
        }
        let retrospectivePopulation = try store.retrospectiveCalls().filter { $0.workflowID == workflowID }
        var attempts: [WorkflowAttemptUsage] = []
        for attempt in workflow.attempts {
            try Task.checkCancellation()
            guard let command = snapshot.commands.first(where: { $0.id == attempt.commandID }) else {
                throw WorkflowAdapterError.invalidBinding
            }
            let dispatch = try JSONDecoder().decode(WorkflowDispatch.self, from: command.payload)
            guard dispatch.workflowID == workflow.id, dispatch.projectID == workflow.projectID,
                  dispatch.attempt.id == attempt.id, dispatch.attempt.commandID == attempt.commandID,
                  dispatch.attempt.stepID == attempt.stepID, dispatch.attempt.planID == attempt.planID,
                  dispatch.attempt.provider == attempt.provider, dispatch.attempt.role == attempt.role,
                  dispatch.reservation.attemptID == attempt.id,
                  workflow.plans.first(where: { $0.id == attempt.planID })?.digest == dispatch.planDigest
            else { throw WorkflowAdapterError.invalidBinding }
            var report: WorkflowUsageReport?, failure: (any Error)?
            do {
                if let value = try await reader.usage(dispatch) {
                    guard value.record.attribution.dispatch == dispatch, value == (try value.record.report()),
                          value.coverage != .complete || value.record.attribution.runtime != nil
                    else { throw WorkflowAdapterError.invalidBinding }
                    report = value
                }
            } catch is CancellationError { throw CancellationError() }
            catch { failure = error }
            attempts.append(.init(attempt: attempt, commandRevision: command.revision,
                holdsProviderSlot: command.holdsProviderSlot, report: report, error: failure))
        }
        var planningCalls: [WorkflowPlanningUsage] = []
        for call in workflow.planning?.calls ?? [] {
            try Task.checkCancellation()
            var report: WorkflowUsageReport?, failure: (any Error)?
            do {
                if let value = try await planningReader?.planningUsage(call) {
                    let dispatch = value.record.attribution.dispatch
                    guard dispatch.workflowID == workflow.id, dispatch.projectID == workflow.projectID,
                          dispatch.attempt.id == call.id, dispatch.attempt.commandID == call.id, dispatch.attempt.stepID == call.id,
                          dispatch.attempt.planID == (call.plan?.id ?? call.id), dispatch.attempt.role == call.role,
                          dispatch.attempt.provider == (call.role == .review ? .claude : .codex),
                          dispatch.planDigest == (try call.context().manifest.planDigest),
                          dispatch.reservation.attemptID == call.id, value == (try value.record.report()),
                          value.coverage != .complete || value.record.attribution.runtime != nil else { throw WorkflowAdapterError.invalidBinding }
                    report = value
                }
            } catch is CancellationError { throw CancellationError() }
            catch { failure = error }
            planningCalls.append(.init(invocation: call, isActive: workflow.planning?.activeCallID == call.id, report: report, error: failure))
        }
        var retrospectiveCalls: [WorkflowRetrospectiveUsage] = []
        for call in retrospectivePopulation {
            try Task.checkCancellation()
            var report: WorkflowUsageReport?, failure: (any Error)?
            do {
                if let value = try await retrospectiveReader?.retrospectiveUsage(call) {
                    let dispatch = value.record.attribution.dispatch
                    guard dispatch.workflowID == workflow.id, dispatch.projectID == workflow.projectID,
                          dispatch.attempt.id == call.id, dispatch.attempt.commandID == call.id, dispatch.attempt.stepID == call.id,
                          dispatch.attempt.planID == call.request.recordID, dispatch.attempt.role == .retrospective,
                          dispatch.attempt.provider == .codex, dispatch.planDigest == call.request.recordDigest,
                          dispatch.reservation.attemptID == call.id, dispatch.reservation.scheduledAt == call.startedAt,
                          dispatch.reservation.deadline == call.deadline, value == (try value.record.report()),
                          value.coverage != .complete || value.record.attribution.runtime != nil else { throw WorkflowAdapterError.invalidBinding }
                    report = value
                }
            } catch is CancellationError { throw CancellationError() }
            catch { failure = error }
            retrospectiveCalls.append(.init(call: call, report: report, error: failure))
        }
        try Task.checkCancellation()
        let current = try store.usageMeasurementSnapshot(workflowID)
        guard snapshot.project == current.project, workflow == current.workflow, snapshot.commands == current.commands,
              retrospectivePopulation == (try store.retrospectiveCalls().filter { $0.workflowID == workflowID })
        else { throw WorkflowError.conflict }
        let providers = try [WorkflowProvider.codex, .claude].map { provider in
            let reports = attempts.filter { $0.attempt.provider == provider }.map(\.report) +
                planningCalls.filter { ($0.invocation.role == .review ? WorkflowProvider.claude : .codex) == provider }.map(\.report) +
                (provider == .codex ? retrospectiveCalls.map(\.report) : [])
            return try Self.aggregate(provider, reports: reports)
        }
        let isFinal = [.completed, .failed, .cancelled, .archived].contains(workflow.state) && (!attempts.isEmpty || !planningCalls.isEmpty || !retrospectiveCalls.isEmpty) &&
            attempts.allSatisfy { !$0.holdsProviderSlot && $0.error == nil && $0.report?.coverage == .complete } &&
            planningCalls.allSatisfy { !$0.isActive && $0.error == nil && $0.report?.coverage == .complete } &&
            retrospectiveCalls.allSatisfy { $0.call.resolution != nil && $0.error == nil && $0.report?.coverage == .complete }
        return .init(workflowID: workflow.id, projectID: workflow.projectID, workflowRevision: workflow.revision,
                     sampledAt: Date(), source: .synthetic, isFinal: isFinal, attempts: attempts, providers: providers, planningCalls: planningCalls, retrospectiveCalls: retrospectiveCalls)
    }

    private static func aggregate(_ provider: WorkflowProvider, reports: [WorkflowUsageReport?]) throws -> WorkflowProviderUsage {
        var observed: Int64?
        for report in reports {
            if let value = report?.observedInputTokens {
                let (sum, overflow) = (observed ?? 0).addingReportingOverflow(value)
                guard !overflow else { throw WorkflowError.invalidValue }
                observed = sum
            }
        }
        let complete = reports.filter { $0?.coverage == .complete }.count
        let coverage: WorkflowCoverage = !reports.isEmpty && complete == reports.count ? .complete : observed == nil ? .unknown : .partial
        return .init(provider: provider, attemptCount: reports.count, completeAttemptCount: complete,
            observedInputTokens: observed, inputTokens: coverage == .complete ? observed : nil, coverage: coverage)
    }
}
