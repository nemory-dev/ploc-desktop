import Foundation
import PlocCore

public struct WorkflowWorkspaceFeed: Sendable {
    public let after: UInt64?
    public let sequence: UInt64
    public let replacesAll: Bool
    public let workflows: [WorkflowRecord]
    public let commands: [WorkflowCommandIntent]
    public let events: [WorkflowEvent]
    public var archivedWorkflowIDs: Set<UUID> = []
    public var requests: [WorkflowProviderRequest] = []
    public var issues: [WorkflowWorkspaceIssue] = []
    public var sampledAt = Date()

    public func follows(_ cursor: UInt64?) -> Bool {
        guard after == cursor else { return false }
        if replacesAll { return true }
        guard let cursor, sequence >= cursor, sequence - cursor == UInt64(events.count) else { return false }
        return events.enumerated().allSatisfy { $0.element.sequence == cursor + UInt64($0.offset) + 1 }
    }

    public func applying(to prior: WorkflowWorkspaceSnapshot?) throws -> WorkflowWorkspaceSnapshot {
        guard follows(prior?.eventSequence), Set(workflows.map(\.id)).count == workflows.count,
              Set(commands.map(\.id)).count == commands.count else { throw WorkflowError.conflict }
        let changed = Set(workflows.map(\.id))
        guard commands.allSatisfy({ changed.contains($0.workflowID) }) else { throw WorkflowError.invalidReference }
        let old = prior?.workflows ?? []
        let replacements = Dictionary(uniqueKeysWithValues: workflows.map { ($0.id, $0) })
        let oldIDs = Set(old.map(\.id))
        let records = replacesAll ? workflows : old.map { replacements[$0.id] ?? $0 } + workflows.filter { !oldIDs.contains($0.id) }
        let allCommands = replacesAll ? commands : (prior?.commands ?? []).filter { !changed.contains($0.workflowID) } + commands
        let recent = replacesAll ? events : Array(((prior?.events ?? []) + events).suffix(256))
        return .init(workflows: records, commands: allCommands, issues: issues, sampledAt: sampledAt,
            archivedWorkflowIDs: archivedWorkflowIDs, requests: requests, eventSequence: sequence, events: recent)
    }
}
