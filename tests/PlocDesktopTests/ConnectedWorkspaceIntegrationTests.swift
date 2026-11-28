import CryptoKit
import Foundation
import PairingCore
import PlocCore
import PlocRuntime
import PlocRuntimeProtocol
import Testing
@testable import PlocDesktop

@Suite(.serialized) struct ConnectedWorkspaceIntegrationTests {
    @Test @MainActor func pairingStatusFollowsRegistrationIndependentlyOfReadPermission() async throws {
        let f = try ConnectedDesktopFixture(); defer { f.remove() }
        let (owner, _, session, signer, router) = try await sharedOwner(f, approve: false)
        let id = PairingAuthority.digest(signer.publicKey.derRepresentation)
        func status() async throws -> String? {
            let bytes = try await send(["operation": "pairStatus"], signer: signer, session: session, router: router)
            return (try JSONSerialization.jsonObject(with: bytes) as? [String: String])?["status"]
        }
        await owner.refreshDevices()
        #expect(owner.pendingDevices.map(\.id) == [id])
        #expect(try await status() == "pending")
        await owner.approveDevice(id)
        #expect(owner.devices.map(\.id) == [id])
        #expect(owner.devicePermissions[id] == nil)
        #expect(try await status() == "approved")
        await owner.savePermissions([.read], for: id)
        #expect(owner.devicePermissions[id] == [.read])
        #expect(try await status() == "approved")
        await owner.savePermissions([], for: id)
        #expect(try await status() == "approved")
        await owner.revokeDevice(id)
        await #expect(throws: (any Error).self) { try await status() }
        #expect(await owner.prepareToQuit())
    }

    @Test @MainActor func macAndSignedDeviceShareOneEngineApprovalAndReceipt() async throws {
        let f = try ConnectedDesktopFixture(); defer { f.remove() }
        _ = try await BoundedCommand.run(executable: URL(fileURLWithPath: "/usr/bin/git"), arguments: ["init", "-q"], directory: f.repo)
        let execution = ConnectedApprovalExecution()
        let box = IntegrationContextBox()
        let owner = ConnectedWorkspaceCoordinator(storageDirectory: f.root, launcher: f.launcher,
            engineFactory: { local in try await local.open(executionFactory: { _, _, _ in execution }) },
            sharingFactory: { context, _ in box.context = context; let session = try IntegrationSharing(context: context); box.session = session; return session })
        try await owner.register(repository: f.repo, codex: f.codex)
        #expect(execution.starts == 0)
        await owner.startSharing(bind: "127.0.0.1")
        let context = try #require(box.context), session = try #require(box.session)
        let router = PairingRouter(authority: session.authority, bridge: WorkspacePairingBridge(facade: context.facade,
            workspace: context.workspace, gate: context.gate, alias: context.access.alias))
        let signer = P256.Signing.PrivateKey(), deviceID = PairingAuthority.digest(signer.publicKey.derRepresentation)
        let offer = try await session.authority.offer()
        _ = try await send(["operation": "pair", "token": offer, "name": "합성 기기"], signer: signer, session: session, router: router)
        await owner.approveDevice(deviceID)
        let denied = try JSONDecoder().decode(RuntimeErrorEnvelope.self, from: await send(["operation": "state"], signer: signer, session: session, router: router))
        #expect(denied.error.code == "accessChanged")
        await owner.savePermissions([.read, .respond, .interrupt], for: deviceID)
        let model = try #require(owner.model)
        model.goal = "합성 공유 원래 목표"
        await model.startNewTask()
        for _ in 0..<300 {
            try await model.refreshRuntime()
            if !model.runtimeApprovals.isEmpty { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        let approval = try #require(model.runtimeApprovals.first)
        let frame = try JSONDecoder().decode(RuntimeMobileFrame.self, from: await send(["operation": "state"], signer: signer, session: session, router: router))
        #expect(frame.snapshot.runs.first?.id == model.activeRunID)
        #expect(frame.snapshot.runs.first?.goal == model.goal)
        let command = RuntimeCommand(kind: .answerApproval, storageID: frame.snapshot.storageID, serviceEpoch: frame.handshake.serviceEpoch,
            workspaceID: frame.snapshot.workspaceID, expectedRevision: frame.snapshot.revision, runID: approval.scope.runID,
            approvalAnswer: .init(approvalID: approval.id, scope: approval.scope, allow: true))
        let bytes = try JSONEncoder().encode(RuntimeSharedExecuteRequest(accessGeneration: frame.access.generation, command: command))
        let remote = Task { try await sendBytes(bytes, signer: signer, session: session, router: router) }
        await model.answerRuntimeApproval(approval, allow: true, answers: [:])
        let reply = try await remote.value
        let object = try #require(JSONSerialization.jsonObject(with: reply) as? [String: Any])
        if object["error"] != nil {
            let error = try JSONDecoder().decode(RuntimeErrorEnvelope.self, from: reply)
            #expect(error.error.acceptance == .rejectedBeforeCommit)
            #expect(["alreadyDecided", "staleRevision", "notReady"].contains(error.error.code))
        } else {
            let receipt = try JSONDecoder().decode(RuntimeReceipt.self, from: reply)
            #expect(receipt.commandID == command.commandID)
            let readback = try JSONDecoder().decode(RuntimeReceipt.self, from: await send(["operation": "receipt", "commandID": command.commandID.uuidString], signer: signer, session: session, router: router))
            #expect(readback == receipt)
        }
        for _ in 0..<300 {
            try await model.refreshRuntime()
            if !model.hasActiveRun { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(model.runtimeApprovals.isEmpty)
        #expect(execution.starts == 1 && execution.effects == 1)
        #expect(await owner.stopSharing())
        #expect(owner.ownsEngine && !owner.isSharing)
        #expect(try await context.workspace.state().tasks.count == 1)
        #expect(await owner.prepareToQuit())
    }
    @Test @MainActor func quitDuringRegistrationWaitsAndNeverLeavesAnEngineBehind() async throws {
        let f = try ConnectedDesktopFixture(); defer { f.remove() }
        _ = try await BoundedCommand.run(executable: URL(fileURLWithPath: "/usr/bin/git"), arguments: ["init", "-q"], directory: f.repo)
        let barrier = ConnectedOpenBarrier()
        let owner = ConnectedWorkspaceCoordinator(storageDirectory: f.root, launcher: f.launcher, engineFactory: { local in
            await barrier.wait()
            return try await local.open(executionFactory: { _, _, _ in ConnectedApprovalExecution() })
        })
        let registration = Task { try await owner.register(repository: f.repo, codex: f.codex) }
        while !owner.isBusy { await Task.yield() }
        let quit = Task { await owner.prepareToQuit() }
        while !owner.isClosing { await Task.yield() }
        await barrier.release()
        do { try await registration.value; Issue.record("Registration should be cancelled by Quit") } catch is CancellationError {}
        #expect(await quit.value)
        #expect(!owner.ownsEngine)
    }
    @Test @MainActor func readOnlyCannotControlAndRePairingTheSameKeyDoesNotRestoreOldAccess() async throws {
        let f = try ConnectedDesktopFixture(); defer { f.remove() }
        let (owner, context, session, signer, router) = try await sharedOwner(f)
        let id = PairingAuthority.digest(signer.publicKey.derRepresentation)
        await owner.savePermissions([.read], for: id)
        let frame = try JSONDecoder().decode(RuntimeMobileFrame.self, from: await send(["operation": "state"], signer: signer, session: session, router: router))
        #expect(frame.access.actions == ["read"])
        let command = RuntimeCommand(kind: .interruptRun, storageID: frame.snapshot.storageID, serviceEpoch: frame.handshake.serviceEpoch,
            workspaceID: frame.snapshot.workspaceID, expectedRevision: frame.snapshot.revision, runID: UUID())
        let body = try JSONEncoder().encode(RuntimeSharedExecuteRequest(accessGeneration: frame.access.generation, command: command))
        let denial = try JSONDecoder().decode(RuntimeErrorEnvelope.self, from: await sendBytes(body, signer: signer, session: session, router: router))
        #expect(denial.error.code == "accessChanged")
        #expect(try await context.workspace.state().tasks.isEmpty)
        await owner.revokeDevice(id)
        #expect(owner.devices.isEmpty && owner.devicePermissions[id] == nil)
        let offer = try await session.authority.offer()
        _ = try await send(["operation": "pair", "token": offer, "name": "동일 키 재등록"], signer: signer, session: session, router: router)
        await owner.approveDevice(id)
        #expect(owner.devices.count == 1 && owner.devicePermissions[id] == nil)
        let deniedAgain = try JSONDecoder().decode(RuntimeErrorEnvelope.self, from: await send(["operation": "state"], signer: signer, session: session, router: router))
        #expect(deniedAgain.error.code == "accessChanged")
        #expect(await owner.prepareToQuit())
    }
    @Test(arguments: ["access.json", "gateway/devices.json"]) @MainActor
    func failedPolicyOrIdentitySaveClosesSharingAndNeverReportsSuccess(_ file: String) async throws {
        let f = try ConnectedDesktopFixture(); defer { f.remove() }
        let (owner, context, session, signer, _) = try await sharedOwner(f)
        let id = PairingAuthority.digest(signer.publicKey.derRepresentation)
        let target = owner.storageDirectory.appendingPathComponent(file)
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: target.path)
        if file == "access.json" { await owner.savePermissions([.read], for: id) }
        else {
            await owner.savePermissions([.read], for: id)
            await owner.revokeDevice(id)
        }
        #expect(!owner.isSharing && owner.ownsEngine)
        #expect(context.gate.isBlocked && session.stopped)
        #expect(context.gate.hasStorageFailure)
        #expect(owner.connectionError != nil)
        #expect(await owner.prepareToQuit() == false)
        #expect(await context.workspace.shutdown())
    }
    @MainActor private func sharedOwner(_ f: ConnectedDesktopFixture, approve: Bool = true) async throws -> (ConnectedWorkspaceCoordinator, ConnectedSharingContext, IntegrationSharing, P256.Signing.PrivateKey, PairingRouter) {
        _ = try await BoundedCommand.run(executable: URL(fileURLWithPath: "/usr/bin/git"), arguments: ["init", "-q"], directory: f.repo)
        let box = IntegrationContextBox()
        let owner = ConnectedWorkspaceCoordinator(storageDirectory: f.root, launcher: f.launcher,
            engineFactory: { local in try await local.open(executionFactory: { _, _, _ in ConnectedApprovalExecution() }) },
            sharingFactory: { context, _ in box.context = context; let session = try IntegrationSharing(context: context); box.session = session; return session })
        try await owner.register(repository: f.repo, codex: f.codex)
        await owner.startSharing(bind: "127.0.0.1")
        let context = try #require(box.context), session = try #require(box.session)
        let router = PairingRouter(authority: session.authority, bridge: WorkspacePairingBridge(facade: context.facade,
            workspace: context.workspace, gate: context.gate, alias: context.access.alias))
        let signer = P256.Signing.PrivateKey()
        let offer = try await session.authority.offer()
        _ = try await send(["operation": "pair", "token": offer, "name": "합성 기기"], signer: signer, session: session, router: router)
        if approve { await owner.approveDevice(PairingAuthority.digest(signer.publicKey.derRepresentation)) }
        return (owner, context, session, signer, router)
    }
    @MainActor private func send(_ object: [String: Any], signer: P256.Signing.PrivateKey, session: IntegrationSharing, router: PairingRouter) async throws -> Data {
        try await sendBytes(JSONSerialization.data(withJSONObject: object), signer: signer, session: session, router: router)
    }
    @MainActor private func sendBytes(_ body: Data, signer: P256.Signing.PrivateKey, session: IntegrationSharing, router: PairingRouter) async throws -> Data {
        let nonce = try await session.authority.challenge()
        let signature = try signer.signature(for: PairingAuthority.message(hostID: PairingAuthority.digest(session.certificate), nonce: nonce, body: body))
        let proof = try JSONSerialization.data(withJSONObject: ["publicKey": signer.publicKey.derRepresentation.base64EncodedString(),
            "nonce": nonce, "body": body.base64EncodedString(), "signature": signature.derRepresentation.base64EncodedString()])
        return try await router.handle(path: "/v1/request", bytes: proof)
    }
}
@MainActor private final class IntegrationContextBox { var context: ConnectedSharingContext?; var session: IntegrationSharing? }
@MainActor private final class IntegrationSharing: ConnectedWorkspaceSharing {
    let certificate = Data("synthetic-integration-certificate".utf8)
    let authority: PairingAuthority
    init(context: ConnectedSharingContext) throws {
        authority = try PairingAuthority(directory: context.directory, hostID: PairingAuthority.digest(certificate), accessGate: context.gate)
    }
    func start() async throws -> String { "https://127.0.0.1:12345" }
    private(set) var stopped = false
    func stopTransport() { stopped = true }
}
private actor ConnectedOpenBarrier {
    private var opened = false
    private var waiter: CheckedContinuation<Void, Never>?
    func wait() async { if !opened { await withCheckedContinuation { waiter = $0 } } }
    func release() { opened = true; waiter?.resume(); waiter = nil }
}
private final class ConnectedApprovalExecution: RuntimeExecution, PreparedRuntimeExecution, @unchecked Sendable {
    let identity = RuntimeProcessRecord(pid: Int32.max - 1, pgid: Int32.max - 1, uid: getuid(), startSeconds: 1, startMicroseconds: 0, bootID: "synthetic")
    private let lock = NSLock()
    private var context: RuntimeExecutionContext?
    private var finished = false
    private var startCount = 0
    private var effectCount = 0
    var starts: Int { lock.withLock { startCount } }
    var effects: Int { lock.withLock { effectCount } }
    func prepare(runID: UUID, generation: UUID) throws -> any PreparedRuntimeExecution { throw RuntimeFailure.unsupported }
    func prepare(context: RuntimeExecutionContext) -> any PreparedRuntimeExecution { lock.withLock { self.context = context }; return self }
    func start() { lock.withLock { startCount += 1 } }
    func collect() async throws -> RuntimeExecutionResult {
        let context = lock.withLock { self.context! }
        try await context.persistSession("synthetic-session")
        let scope = RuntimeApprovalScope(storageID: context.storageID, serviceEpoch: context.serviceEpoch, workspaceID: context.workspaceID,
            taskID: context.taskID, runID: context.run.id, runGeneration: context.run.generation, providerConnectionGeneration: UUID(),
            providerSessionID: "synthetic-session", turnID: "synthetic-turn", wireID: .string("한글/🧪"),
            method: "item/commandExecution/requestApproval", targetHash: String(repeating: "a", count: 64), approvalRevision: 1)
        let approval = RuntimeApproval(scope: scope, detail: "합성 승인", canAllow: true, expiresAt: Date().addingTimeInterval(120))
        try await context.registerApproval(approval, ConnectedDecisionWriter(execution: self))
        while !lock.withLock({ finished }) { try await Task.sleep(for: .milliseconds(5)) }
        return .init(stdout: Data("SYNTHETIC_CONNECTED".utf8), stderr: Data(), exitCode: 0, truncated: false)
    }
    func decide() { lock.withLock { effectCount += 1; finished = true } }
    func stop() -> Bool { lock.withLock { finished = true }; return true }
}
private struct ConnectedDecisionWriter: RuntimeApprovalWriter {
    let execution: ConnectedApprovalExecution
    func writeIfCurrent(_ answer: RuntimeApprovalAnswer, approval: RuntimeApproval, claimID: UUID) async -> RuntimeReceipt.Delivery {
        execution.decide(); return .written
    }
    func invalidate(runID: UUID, generation: UUID) async {}
}

extension ConnectedWorkspaceIntegrationTests {
    @Test @MainActor func quitCancelsListenerStartupWithoutTreatingShutdownAsStorageFailure() async throws {
        let f = try ConnectedDesktopFixture(); defer { f.remove() }
        _ = try await BoundedCommand.run(executable: URL(fileURLWithPath: "/usr/bin/git"), arguments: ["init", "-q"], directory: f.repo)
        var session: BlockingConnectedSharing?
        let owner = ConnectedWorkspaceCoordinator(storageDirectory: f.root, launcher: f.launcher,
            engineFactory: { local in try await local.open(executionFactory: { _, _, _ in ConnectedApprovalExecution() }) },
            sharingFactory: { context, _ in let created = try BlockingConnectedSharing(context: context); session = created; return created })
        try await owner.register(repository: f.repo, codex: f.codex)
        let start = Task { await owner.startSharing(bind: "127.0.0.1") }
        while session?.started != true { await Task.yield() }
        #expect(await owner.prepareToQuit())
        await start.value
        #expect(!owner.isSharing && !owner.ownsEngine)
        #expect(owner.accessGate?.isBlocked == true)
        #expect(owner.accessGate?.hasStorageFailure == false)
        #expect(owner.connectionError == nil)
    }
}
@MainActor private final class BlockingConnectedSharing: ConnectedWorkspaceSharing {
    let certificate = Data("synthetic-blocking-certificate".utf8)
    let authority: PairingAuthority
    private var waiter: CheckedContinuation<String, any Error>?
    private(set) var started = false
    init(context: ConnectedSharingContext) throws {
        authority = try PairingAuthority(directory: context.directory, hostID: PairingAuthority.digest(certificate), accessGate: context.gate)
    }
    func start() async throws -> String {
        started = true
        return try await withCheckedThrowingContinuation { waiter = $0 }
    }
    func stopTransport() { waiter?.resume(throwing: CancellationError()); waiter = nil }
}
