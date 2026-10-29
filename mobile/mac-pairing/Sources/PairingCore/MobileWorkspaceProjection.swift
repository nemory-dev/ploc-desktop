import Foundation
import PlocCore
import PlocRuntimeProtocol

/// Internal typed engine state. It is never Encodable and is not a remote document API.
public struct PairingWorkspaceState: Sendable {
    public let snapshot: RuntimeSnapshot
    public let tasks: [AgentTask]
    public init(snapshot: RuntimeSnapshot, tasks: [AgentTask]) { self.snapshot = snapshot; self.tasks = tasks }
}
public enum MobileWorkspaceProjection {
    static let methods: Set<String> = ["item/commandExecution/requestApproval", "item/fileChange/requestApproval",
        "item/permissions/requestApproval", "item/tool/requestUserInput"]
    static func runTasks(_ state: PairingWorkspaceState) throws -> [UUID: AgentTask] {
        guard state.snapshot.runs.count <= RuntimeSharedWorkspaceLimits.runs else { throw RuntimeFailure.quotaExceeded }
        var mapped: [UUID: AgentTask] = [:], taskIDs: Set<UUID> = []
        for task in state.tasks {
            guard taskIDs.insert(task.id).inserted, task.goal.utf8.count <= RuntimeSharedWorkspaceLimits.goalBytes else { throw RuntimeFailure.storageBlocked }
            for run in task.runs {
                guard mapped.updateValue(task, forKey: run.id) == nil else { throw RuntimeFailure.storageBlocked }
            }
        }
        guard Set(state.snapshot.runs.map(\.id)).count == state.snapshot.runs.count,
              state.snapshot.runs.allSatisfy({ mapped[$0.id] != nil }) else { throw RuntimeFailure.storageBlocked }
        return mapped
    }
    public static func remotelyActionable(_ approval: RuntimeApproval) -> Bool {
        guard methods.contains(approval.scope.method), approval.detail.utf8.count <= 4096,
              approval.questions.count <= 16, approval.scope.providerSessionID.utf8.count <= 1024,
              approval.scope.turnID.utf8.count <= 1024,
              approval.questions.allSatisfy({ question in
                  question.id.utf8.count <= 256 && question.text.utf8.count <= 4096 && question.options.count <= 32 &&
                  question.options.allSatisfy { $0.utf8.count <= 1024 }
              }), let encoded = try? JSONEncoder().encode(approval), encoded.count <= 32_768 else { return false }
        return true
    }
    public static func frame(state: PairingWorkspaceState, handshake: RuntimeHandshake,
                             access: WorkspaceDeviceAccess, alias: String) throws -> RuntimeMobileFrame {
        let snapshot = state.snapshot
        guard handshake.protocolMajor == 1, handshake.schemaMajor == 6 else { throw RuntimeFailure.versionMismatch }
        guard snapshot.storageID == access.storageID, snapshot.workspaceID == access.workspaceID,
              let revision = snapshot.revision, access.permissions.contains(.read) else { throw RuntimeFailure.invalidScope }
        let mapping = try runTasks(state)
        let runs = try snapshot.runs.map { run -> RuntimeMobileRun in
            guard let task = mapping[run.id] else { throw RuntimeFailure.storageBlocked }
            var publicRun = run
            if var status = run.outputStatus {
                if let reason = status.reason, !["outputBudgetExceeded", "outputStorageFailure", "explicitPurge"].contains(reason) { status.reason = nil }
                publicRun.outputStatus = status
            }
            return RuntimeMobileRun(run: publicRun, goal: task.goal)
        }
        let approvals = try (snapshot.approvals ?? []).filter { $0.state == .pending }.map { approval -> RuntimeApproval in
            guard let run = snapshot.runs.first(where: { $0.id == approval.scope.runID }),
                  approval.scope.storageID == access.storageID, approval.scope.workspaceID == access.workspaceID,
                  approval.scope.serviceEpoch == handshake.serviceEpoch, approval.scope.runGeneration == run.generation,
                  mapping[run.id]?.id == approval.scope.taskID else { throw RuntimeFailure.storageBlocked }
            guard remotelyActionable(approval) else {
                return .init(id: approval.id, scope: approval.scope, detail: "Mac에서 전체 내용을 확인하세요.",
                    canAllow: false, expiresAt: approval.expiresAt, state: approval.state)
            }
            return approval
        }
        let result = RuntimeMobileFrame(handshake: .init(serviceEpoch: handshake.serviceEpoch,
            clientConnectionID: handshake.clientConnectionID, schemaMajor: handshake.schemaMajor,
            capabilities: [.health, .receipts, .snapshots, .events, .receiptHashSchemesV1, .sharedWorkspace], maxPayload: 65_000),
            snapshot: .init(eventSequence: snapshot.eventSequence, storageID: access.storageID,
                workspaceID: access.workspaceID, revision: revision, runs: runs), approvals: approvals,
            access: .init(alias: alias, generation: access.generation, actions: access.permissions.map(\.rawValue).sorted()))
        guard try JSONEncoder().encode(result).count <= RuntimeLimits.maxPayload else { throw RuntimeFailure.payloadTooLarge }
        return result
    }
    static func events(_ page: RuntimeEventPage, state: PairingWorkspaceState, after: UInt64) throws -> RuntimeEventPage {
        let mapping = try runTasks(state)
        var next = after
        let events = try page.events.map { event -> RuntimeEvent in
            guard next < UInt64.max, event.sequence == next + 1, mapping[event.runID] != nil,
                  state.snapshot.runs.contains(where: { $0.id == event.runID }) else { throw RuntimeFailure.storageBlocked }
            next = event.sequence
            // Reconstruct the explicit event DTO; no provider or task document fields are copied.
            var value = RuntimeEvent(kind: event.kind, runID: event.runID, state: event.state,
                stream: event.stream, bytes: event.bytes, approvalID: event.approvalID, outputCoverage: event.outputCoverage)
            value.sequence = event.sequence; return value
        }
        guard page.nextSequence == next else { throw RuntimeFailure.storageBlocked }
        return .init(nextSequence: next, events: events, hasMore: page.hasMore)
    }
}
