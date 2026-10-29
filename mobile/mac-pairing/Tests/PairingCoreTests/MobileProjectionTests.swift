import Foundation
import PlocCore
import PlocRuntimeProtocol
import Testing
@testable import PairingCore

struct MobileProjectionTests {
    func sample() -> (PairingWorkspaceState, RuntimeHandshake, WorkspaceDeviceAccess) {
        var task = AgentTask(workspace: "/PRIVATE_PATH_SENTINEL", goal: "사용자가 적은 목표", provider: .codex)
        task.runs[0].initialPrompt = "PRIVATE_PROMPT_SENTINEL"
        task.runs[0].sessionID = "PRIVATE_PROVIDER_SENTINEL"
        var run = RuntimeRunSnapshot(id: task.runs[0].id, commandID: UUID(), goal: "PRIVATE_PROMPT_SENTINEL")
        run.providerSessionID = "PRIVATE_PROVIDER_SENTINEL"
        run.process = .init(pid: 7654321, pgid: 7654321, uid: 501, startSeconds: 1, startMicroseconds: 1, bootID: "PRIVATE_BOOT_SENTINEL")
        run.claudeResponseCursor = .init(file: URL(fileURLWithPath: "/PRIVATE_LOG_SENTINEL"), sessionID: "private", offset: 1, identity: nil)
        run.outputStatus = .init(coverage: .purged, retainedBytes: 0, discardedBytes: 19, reason: "/PRIVATE_STATUS_SENTINEL")
        let storage = UUID(), workspace = UUID(), handshake = RuntimeHandshake(serviceEpoch: UUID(), schemaMajor: 6)
        let snapshot = RuntimeSnapshot(eventSequence: 2, storageID: storage, workspaceID: workspace, revision: 2, runs: [run])
        return (.init(snapshot: snapshot, tasks: [task]), handshake,
                .init(deviceID: String(repeating: "a", count: 64), storageID: storage, workspaceID: workspace, permissions: [.read]))
    }
    @Test func explicitDTOExposesOnlyTaskGoalAndRetainsPurgeCoverage() throws {
        let (state, handshake, access) = sample()
        let frame = try MobileWorkspaceProjection.frame(state: state, handshake: handshake, access: access, alias: "테스트")
        let bytes = try JSONEncoder().encode(frame), text = String(decoding: bytes, as: UTF8.self)
        #expect(!text.contains("PRIVATE_")); #expect(!text.contains("7654321"))
        #expect(frame.snapshot.runs.first?.goal == "사용자가 적은 목표")
        #expect(frame.snapshot.runs.first?.outputStatus?.coverage == .purged)
        #expect(frame.snapshot.runs.first?.outputStatus?.discardedBytes == 19)
        #expect(!frame.handshake.capabilities.contains(.syntheticExecution))
        #expect(!frame.handshake.capabilities.contains(.terminalLeases))
        #expect(frame.handshake.capabilities.contains(.receiptHashSchemesV1))
        #expect(frame.handshake.maxPayload == 65_000)
    }
    @Test func unknownOrDuplicateRunMappingAndWrongWorkspaceFailClosed() throws {
        let (state, handshake, access) = sample()
        #expect(throws: RuntimeFailure.self) {
            try MobileWorkspaceProjection.frame(state: .init(snapshot: state.snapshot, tasks: []), handshake: handshake, access: access, alias: "test")
        }
        #expect(throws: RuntimeFailure.self) {
            try MobileWorkspaceProjection.frame(state: .init(snapshot: state.snapshot, tasks: state.tasks + state.tasks), handshake: handshake, access: access, alias: "test")
        }
        #expect(throws: RuntimeFailure.self) {
            try MobileWorkspaceProjection.frame(state: state, handshake: handshake,
                access: .init(deviceID: access.deviceID, storageID: UUID(), workspaceID: access.workspaceID, permissions: [.read]), alias: "test")
        }
    }
    @Test func oversizedApprovalIsMacOnlyWithoutTruncatedAllowTarget() throws {
        let (state, handshake, access) = sample(), run = try #require(state.snapshot.runs.first), task = try #require(state.tasks.first)
        let scope = RuntimeApprovalScope(storageID: access.storageID, serviceEpoch: handshake.serviceEpoch,
            workspaceID: access.workspaceID, taskID: task.id, runID: run.id, runGeneration: run.generation,
            providerConnectionGeneration: UUID(), providerSessionID: "exact-session", turnID: "exact-turn",
            wireID: .integer(0), method: "item/commandExecution/requestApproval", targetHash: String(repeating: "b", count: 64))
        let approval = RuntimeApproval(scope: scope, detail: String(repeating: "x", count: 4097), expiresAt: Date().addingTimeInterval(120))
        let snapshot = RuntimeSnapshot(eventSequence: 2, storageID: access.storageID, workspaceID: access.workspaceID, revision: 2, runs: [run], approvals: [approval])
        let frame = try MobileWorkspaceProjection.frame(state: .init(snapshot: snapshot, tasks: state.tasks), handshake: handshake, access: access, alias: "test")
        let mobile = try #require(frame.approvals.first)
        #expect(!mobile.canAllow); #expect(mobile.questions.isEmpty)
        #expect(mobile.detail.contains("Mac")); #expect(mobile.scope == approval.scope)
        #expect(!MobileWorkspaceProjection.remotelyActionable(approval))
    }
}

extension MobileProjectionTests {
    @Test func eventProjectionPreservesContiguousCursorAndCoverageButRejectsUnknownRun() throws {
        let (state, _, _) = sample(), id = try #require(state.snapshot.runs.first?.id)
        var event = RuntimeEvent(kind: .output, runID: id, stream: .stdout, bytes: Data("shared output".utf8),
            terminalSize: .init(columns: 100, rows: 20), terminalClientRequired: true, outputCoverage: .partial)
        event.sequence = 3
        let page = try MobileWorkspaceProjection.events(.init(nextSequence: 3, events: [event], hasMore: true), state: state, after: 2)
        #expect(page.events.first?.sequence == 3); #expect(page.events.first?.outputCoverage == .partial)
        #expect(page.events.first?.terminalSize == nil); #expect(page.hasMore)
        var foreign = RuntimeEvent(kind: .output, runID: UUID(), bytes: Data("private".utf8)); foreign.sequence = 3
        #expect(throws: RuntimeFailure.storageBlocked) {
            try MobileWorkspaceProjection.events(.init(nextSequence: 3, events: [foreign], hasMore: false), state: state, after: 2)
        }
    }
}
