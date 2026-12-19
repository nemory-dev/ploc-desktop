import Foundation
import PlocCore

public struct WorkflowDispatch: Codable, Equatable, Sendable {
    public let workflowID: UUID
    public let projectID: UUID
    public let planDigest: String
    public let attempt: WorkflowAttempt
    public let reservation: WorkflowReservation
    /// Present only when a person selected this call and its dependency inputs.
    /// Historical dispatches retain their original encoding and hash.
    public var manualMeasurement: WorkflowManualDispatchBinding? = nil
}

struct WorkflowSchedulingSnapshot: Sendable {
    let project: WorkflowProject
    let workflow: WorkflowRecord
    let commands: [WorkflowCommandIntent]
}

public enum WorkflowScheduler {
    struct Selection { let workflow: WorkflowRecord; let step: WorkflowStep }
    static func next(in snapshots: [WorkflowSchedulingSnapshot], now: Date, workflowID: UUID? = nil,
                     eligibleWorkflowIDs: Set<UUID>? = nil) throws -> Selection? {
        guard now.timeIntervalSince1970.isFinite else { throw WorkflowError.invalidValue }
        var occupied: [WorkflowProvider: Int] = [:]
        // Missing command evidence fails closed, irrespective of a workflow or attempt's displayed state.
        for snapshot in snapshots {
            for attempt in snapshot.workflow.attempts {
                if snapshot.commands.first(where: { $0.id == attempt.commandID })?.holdsProviderSlot != false {
                    occupied[attempt.provider, default: 0] += 1
                }
            }
        }
        var candidates: [(selection: Selection, lastServed: UInt64, queuedAt: Date)] = []
        for snapshot in snapshots {
            let record = snapshot.workflow
            if let workflowID, record.id != workflowID { continue }
            if let eligibleWorkflowIDs, !eligibleWorkflowIDs.contains(record.id) { continue }
            guard snapshot.project.isSynthetic, let execution = record.execution,
                  now >= execution.startedAt, now < execution.deadline,
                  let plan = record.plans.first(where: { $0.id == execution.planID }) else { continue }
            let graph = try WorkflowGraph(plan: plan)
            for step in graph.readySteps(in: record, commands: snapshot.commands) {
                let provider: WorkflowProvider = step.role == .review ? .claude : .codex
                let limit = provider == .codex ? record.policy.codexLimit : record.policy.claudeLimit
                guard occupied[provider, default: 0] < limit else { continue }
                // Keep fairness across completed workflows; creating a new goal must not reset the project's turn.
                let last = snapshots.filter { $0.project.id == record.projectID }.flatMap { prior -> [UInt64] in
                    let ids = Set(prior.workflow.attempts.filter { $0.provider == provider }.map(\.id))
                    return prior.workflow.execution?.reservations.filter { ids.contains($0.attemptID) }.map(\.ordinal) ?? []
                }.max() ?? 0
                candidates.append((.init(workflow: record, step: step), last, execution.startedAt))
            }
        }
        return candidates.min {
            if $0.lastServed != $1.lastServed { return $0.lastServed < $1.lastServed }
            if $0.queuedAt != $1.queuedAt { return $0.queuedAt < $1.queuedAt }
            if $0.selection.workflow.projectID != $1.selection.workflow.projectID {
                return $0.selection.workflow.projectID.uuidString < $1.selection.workflow.projectID.uuidString
            }
            return $0.selection.step.id.uuidString < $1.selection.step.id.uuidString
        }?.selection
    }

    /// Use the existing lease namespace and the canonical common Git directory, not an individual worktree.
    /// This is only an exclusion primitive; P3 supplies verified Git identity and P6 supplies durable merge recovery.
    public static func withGitResource<T: Sendable>(commonDirectory: URL, lockDirectory: URL,
                                                    operation: @Sendable () async throws -> T) async throws -> T {
        let lease = try WorkspaceLease(directory: commonDirectory, lockDirectory: lockDirectory)
        defer { lease.release() }
        return try await operation()
    }
}
