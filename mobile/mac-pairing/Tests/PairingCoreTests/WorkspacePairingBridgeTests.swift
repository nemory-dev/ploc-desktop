import CryptoKit
import Foundation
import PlocCore
import PlocRuntimeProtocol
import Testing
@testable import PairingCore

private actor BridgeRuntime: PairingWorkspaceRuntime {
    let value: PairingWorkspaceState
    let greeting: RuntimeHandshake
    var executeCalls = 0
    var queryCalls = 0
    var rejection: RuntimeCommandFailure?
    var failure: RuntimeFailure?
    var queried: RuntimeReceipt?
    init(state: PairingWorkspaceState, handshake: RuntimeHandshake) { value = state; greeting = handshake }
    func handshake() async throws -> RuntimeHandshake { greeting }
    func state() async throws -> PairingWorkspaceState { value }
    func events(after: UInt64) async throws -> RuntimeEventPage { .init(nextSequence: after, events: [], hasMore: false) }
    func receipt(_ commandID: UUID) async throws -> RuntimeReceipt {
        queryCalls += 1
        guard let queried else { throw RuntimeFailure.notFound }; return queried
    }
    func execute(_ command: RuntimeCommand, admission: any RuntimeCommandAdmission) async throws -> RuntimeReceipt {
        executeCalls += 1
        if let rejection { throw rejection }; if let failure { throw failure }
        return try admission.commit { .init(commandID: command.commandID, payloadHash: String(repeating: "a", count: 64),
            acceptedRevision: 2, runID: command.runID!, commandKind: command.kind, acceptedServiceEpoch: command.serviceEpoch) }
    }
    func setRejection(_ value: RuntimeCommandFailure?) { rejection = value }
    func setFailure(_ value: RuntimeFailure?) { failure = value }
    func setReceipt(_ value: RuntimeReceipt) { queried = value }
}
struct WorkspacePairingBridgeTests {
    let helpers = PairingAuthorityTests()
    @Test func gatewayNeverReachesRuntimeWithoutReadAndRejectsRemoteStart() async throws {
        let root = try helpers.directory(); defer { try? FileManager.default.removeItem(at: root) }
        let (state, handshake, value) = MobileProjectionTests().sample()
        let runtime = BridgeRuntime(state: state, handshake: handshake)
        let gate = WorkspaceAccessGate(storageID: value.storageID, workspaceID: value.workspaceID)
        let controller = try WorkspaceAccessController(directory: root, storageID: gate.storageID, workspaceID: gate.workspaceID, alias: "test", gate: gate)
        gate.setRegisteredDevices([value.deviceID]); try await controller.setSharing(true)
        let bridge = WorkspacePairingBridge(runtime: runtime, gate: gate, alias: "test")
        for operation in ["state", "events", "receipt", "execute"] {
            let bytes = try await bridge.handle(JSONSerialization.data(withJSONObject: ["operation": operation]), deviceID: value.deviceID)
            let error = try JSONDecoder().decode(RuntimeErrorEnvelope.self, from: bytes)
            #expect(error.error.acceptance == .uncertain); #expect(error.error.code == "accessChanged")
        }
        #expect(await runtime.executeCalls == 0); #expect(await runtime.queryCalls == 0)
        try await controller.setPermissions([.read, .respond, .interrupt], for: value.deviceID)
        let access = try gate.access(for: value.deviceID)
        let command = RuntimeCommand(kind: .startTask, storageID: value.storageID, serviceEpoch: handshake.serviceEpoch,
            workspaceID: value.workspaceID, expectedRevision: 2, startTask: .init(goal: "forbidden"))
        let bytes = try await bridge.handle(JSONEncoder().encode(RuntimeSharedExecuteRequest(accessGeneration: access.generation, command: command)), deviceID: value.deviceID)
        #expect(try JSONDecoder().decode(RuntimeErrorEnvelope.self, from: bytes).error.code == "unsupported")
        #expect(await runtime.executeCalls == 0)
    }
    @Test func admissionAndReadChecksDoNotInventRejectedBeforeCommitProof() async throws {
        let root = try helpers.directory(); defer { try? FileManager.default.removeItem(at: root) }
        let (state, handshake, value) = MobileProjectionTests().sample(), run = try #require(state.snapshot.runs.first)
        let runtime = BridgeRuntime(state: state, handshake: handshake)
        let gate = WorkspaceAccessGate(storageID: value.storageID, workspaceID: value.workspaceID)
        let controller = try WorkspaceAccessController(directory: root, storageID: gate.storageID, workspaceID: gate.workspaceID, alias: "test", gate: gate)
        gate.setRegisteredDevices([value.deviceID]); try await controller.setPermissions([.read, .interrupt], for: value.deviceID)
        try await controller.setSharing(true)
        let bridge = WorkspacePairingBridge(runtime: runtime, gate: gate, alias: "test")
        let command = RuntimeCommand(kind: .interruptRun, storageID: value.storageID, serviceEpoch: handshake.serviceEpoch,
            workspaceID: value.workspaceID, expectedRevision: 2, runID: run.id)
        func request(_ generation: UUID) throws -> Data { try JSONEncoder().encode(RuntimeSharedExecuteRequest(accessGeneration: generation, command: command)) }
        let old = try gate.access(for: value.deviceID).generation
        try await controller.setPermissions([.read, .interrupt], for: value.deviceID)
        var error = try JSONDecoder().decode(RuntimeErrorEnvelope.self, from: await bridge.handle(request(old), deviceID: value.deviceID)).error
        #expect(error.code == "accessChanged"); #expect(error.acceptance == .uncertain); #expect(error.commandID == command.commandID)
        #expect(await runtime.executeCalls == 0)
        let generation = try gate.access(for: value.deviceID).generation
        await runtime.setRejection(.init(code: .staleRevision, commandID: command.commandID, acceptance: .rejectedBeforeCommit))
        error = try JSONDecoder().decode(RuntimeErrorEnvelope.self, from: await bridge.handle(request(generation), deviceID: value.deviceID)).error
        #expect(error.acceptance == .rejectedBeforeCommit)
        await runtime.setRejection(nil); await runtime.setFailure(.storageBlocked)
        error = try JSONDecoder().decode(RuntimeErrorEnvelope.self, from: await bridge.handle(request(generation), deviceID: value.deviceID)).error
        #expect(error.code == "storageBlocked"); #expect(error.acceptance == .uncertain)
    }
    @Test func receiptRequiresCurrentReadAndExactWorkspaceRunMapping() async throws {
        let root = try helpers.directory(); defer { try? FileManager.default.removeItem(at: root) }
        let (state, handshake, access) = MobileProjectionTests().sample(), run = try #require(state.snapshot.runs.first)
        let runtime = BridgeRuntime(state: state, handshake: handshake)
        let gate = WorkspaceAccessGate(storageID: access.storageID, workspaceID: access.workspaceID)
        let controller = try WorkspaceAccessController(directory: root, storageID: gate.storageID, workspaceID: gate.workspaceID, alias: "test", gate: gate)
        gate.setRegisteredDevices([access.deviceID]); try await controller.setPermissions([.read], for: access.deviceID); try await controller.setSharing(true)
        let bridge = WorkspacePairingBridge(runtime: runtime, gate: gate, alias: "test"), id = UUID()
        let request = try JSONSerialization.data(withJSONObject: ["operation": "receipt", "commandID": id.uuidString])
        await runtime.setReceipt(.init(commandID: id, payloadHash: "opaque", acceptedRevision: 2, runID: UUID()))
        let denied = try JSONDecoder().decode(RuntimeErrorEnvelope.self, from: await bridge.handle(request, deviceID: access.deviceID))
        #expect(denied.error.code == "invalidScope"); #expect(denied.error.acceptance == .uncertain)
        await runtime.setReceipt(.init(commandID: id, payloadHash: "opaque", acceptedRevision: 2, runID: run.id))
        let receipt = try JSONDecoder().decode(RuntimeReceipt.self, from: await bridge.handle(request, deviceID: access.deviceID))
        #expect(receipt.commandID == id); #expect(gate.lastRead(for: access.deviceID) != nil)
        try await controller.setPermissions([], for: access.deviceID)
        let reads = await runtime.queryCalls
        _ = try await bridge.handle(request, deviceID: access.deviceID)
        #expect(await runtime.queryCalls == reads)
    }
    @Test func registeredMalformedBodyIsTypedButUnauthenticatedRequestNeverReachesRuntime() async throws {
        let root = try helpers.directory(); defer { try? FileManager.default.removeItem(at: root) }
        let (state, handshake, access) = MobileProjectionTests().sample(), runtime = BridgeRuntime(state: state, handshake: handshake)
        let gate = WorkspaceAccessGate(storageID: access.storageID, workspaceID: access.workspaceID)
        let controller = try WorkspaceAccessController(directory: root, storageID: gate.storageID, workspaceID: gate.workspaceID, alias: "test", gate: gate)
        let authority = try PairingAuthority(directory: root, hostID: String(repeating: "a", count: 64), accessGate: gate)
        let key = P256.Signing.PrivateKey(), token = try await authority.offer()
        _ = try await authority.submit(helpers.proof(authority, key: key, body: "{\"operation\":\"pair\",\"token\":\"\(token)\",\"name\":\"Synthetic\"}"))
        let device = try #require(await authority.pendingDevices().first)
        try await authority.approve(device.id); try await controller.setPermissions([.read], for: device.id); try await controller.setSharing(true)
        let router = PairingRouter(authority: authority, bridge: WorkspacePairingBridge(runtime: runtime, gate: gate, alias: "test"))
        let proof = try await helpers.proof(authority, key: key, body: "invalid json")
        var response: Data?
        do { response = try await router.handle(path: "/v1/request", bytes: JSONEncoder().encode(proof)) } catch { }
        let bytes = try #require(response, "A registered signed malformed body must reach the typed runtime error path")
        #expect(try JSONDecoder().decode(RuntimeErrorEnvelope.self, from: bytes).error.code == "malformed")
        let foreign = P256.Signing.PrivateKey()
        await #expect(throws: (any Error).self) {
            try await router.handle(path: "/v1/request", bytes: JSONEncoder().encode(helpers.proof(authority, key: foreign, body: #"{"operation":"state"}"#)))
        }
    }
}

extension WorkspacePairingBridgeTests {
    @Test func manuallyConstructedAllowCannotBypassMacOnlyApproval() async throws {
        let root = try helpers.directory(); defer { try? FileManager.default.removeItem(at: root) }
        let (initial, handshake, value) = MobileProjectionTests().sample(), run = try #require(initial.snapshot.runs.first), task = try #require(initial.tasks.first)
        let scope = RuntimeApprovalScope(storageID: value.storageID, serviceEpoch: handshake.serviceEpoch, workspaceID: value.workspaceID,
            taskID: task.id, runID: run.id, runGeneration: run.generation, providerConnectionGeneration: UUID(),
            providerSessionID: "session", turnID: "turn", wireID: .integer(0), method: "item/commandExecution/requestApproval", targetHash: String(repeating: "c", count: 64))
        let approval = RuntimeApproval(scope: scope, detail: String(repeating: "x", count: 4097), expiresAt: Date().addingTimeInterval(120))
        let state = PairingWorkspaceState(snapshot: .init(eventSequence: 2, storageID: value.storageID, workspaceID: value.workspaceID,
            revision: 2, runs: [run], approvals: [approval]), tasks: initial.tasks)
        let runtime = BridgeRuntime(state: state, handshake: handshake), gate = WorkspaceAccessGate(storageID: value.storageID, workspaceID: value.workspaceID)
        let controller = try WorkspaceAccessController(directory: root, storageID: gate.storageID, workspaceID: gate.workspaceID, alias: "test", gate: gate)
        gate.setRegisteredDevices([value.deviceID]); try await controller.setPermissions([.read, .respond], for: value.deviceID); try await controller.setSharing(true)
        let bridge = WorkspacePairingBridge(runtime: runtime, gate: gate, alias: "test"), generation = try gate.access(for: value.deviceID).generation
        for allow in [true, false] {
            let command = RuntimeCommand(kind: .answerApproval, storageID: value.storageID, serviceEpoch: handshake.serviceEpoch,
                workspaceID: value.workspaceID, expectedRevision: 2, runID: run.id,
                approvalAnswer: .init(approvalID: approval.id, scope: approval.scope, allow: allow))
            let request = try JSONEncoder().encode(RuntimeSharedExecuteRequest(accessGeneration: generation, command: command))
            let error = try JSONDecoder().decode(RuntimeErrorEnvelope.self, from: await bridge.handle(request, deviceID: value.deviceID)).error
            #expect(error.code == "unsupported"); #expect(error.acceptance == .uncertain)
        }
        #expect(await runtime.executeCalls == 0)
    }
    @Test func sharedEnvelopeGenerationDoesNotChangeInternalCommandHash() throws {
        let command = RuntimeCommand(kind: .interruptRun, storageID: UUID(), serviceEpoch: UUID(), workspaceID: UUID(), expectedRevision: 1, runID: UUID())
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
        let a = RuntimeSharedExecuteRequest(accessGeneration: UUID(), command: command)
        let b = RuntimeSharedExecuteRequest(accessGeneration: UUID(), command: command)
        #expect(try encoder.encode(a) != encoder.encode(b))
        #expect(try encoder.encode(a.command) == encoder.encode(b.command))
    }
}
