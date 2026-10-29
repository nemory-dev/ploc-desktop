import AppKit
import Foundation
import PairingCore
import PlocCore
import PlocRuntime
import PlocRuntimeProtocol
import Testing
@testable import PlocDesktop

@Suite(.serialized) struct MobileConnectionTests {
    @Test @MainActor func connectedModelRejectsUnsupportedProviderBeforeSending() async throws {
        let f = try ConnectedDesktopFixture(); defer { f.remove() }
        _ = try await BoundedCommand.run(executable: URL(fileURLWithPath: "/usr/bin/git"), arguments: ["init", "-q"], directory: f.repo)
        let owner = ConnectedWorkspaceCoordinator(storageDirectory: f.root, launcher: f.launcher, engineFactory: { local in
            try await local.open(executionFactory: { _, _, _ in SyntheticRuntimeExecution(launcher: f.launcher, executable: f.codex, directory: f.root) })
        })
        try await owner.register(repository: f.repo, codex: f.codex)
        let client = try owner.client()
        let model = AgentWorkspaceModel(directory: f.root.appendingPathComponent("projection"), runtimeClient: client,
            runtimeRepositoryID: UUID(), supportedActions: WorkspaceAction.connected, pinnedWorkspace: f.repo.path)
        await model.load()
        model.workspacePath = f.repo.path; model.provider = .claude; model.goal = "unsupported"
        await model.startNewTask()
        #expect(await client.lastCommandID == nil)
        model.provider = .codex; model.goal = String(repeating: "x", count: 4097)
        await model.startNewTask()
        #expect(await client.lastCommandID == nil)
        await model.detachRuntimeProjection()
        #expect(await owner.prepareToQuit())
    }
    @Test @MainActor func connectedOwnerKeepsApplicationAliveAfterWindowClose() async throws {
        let f = try ConnectedDesktopFixture(); defer { f.remove() }
        _ = try await BoundedCommand.run(executable: URL(fileURLWithPath: "/usr/bin/git"), arguments: ["init", "-q"], directory: f.repo)
        let owner = ConnectedWorkspaceCoordinator(storageDirectory: f.root, launcher: f.launcher, engineFactory: { local in
            try await local.open(executionFactory: { _, _, _ in SyntheticRuntimeExecution(launcher: f.launcher, executable: f.codex, directory: f.root) })
        })
        try await owner.register(repository: f.repo, codex: f.codex)
        let delegate = WorkspaceAppDelegate(); delegate.connected = owner
        #expect(delegate.applicationShouldTerminateAfterLastWindowClosed(NSApplication.shared) == false)
        #expect(await owner.prepareToQuit())
    }
}

extension MobileConnectionTests {
    @Test @MainActor func sharingIsExplicitAndStoppingSharingPreservesTheEngine() async throws {
        let f = try ConnectedDesktopFixture(); defer { f.remove() }
        _ = try await BoundedCommand.run(executable: URL(fileURLWithPath: "/usr/bin/git"), arguments: ["init", "-q"], directory: f.repo)
        let spy = SharingOwnerSpy()
        let owner = ConnectedWorkspaceCoordinator(storageDirectory: f.root, launcher: f.launcher, engineFactory: { local in
            try await local.open(executionFactory: { _, _, _ in SyntheticRuntimeExecution(launcher: f.launcher, executable: f.codex, directory: f.root) })
        }, sharingFactory: { context, _ in spy.factories += 1; return try FakeConnectedSharing(context: context, spy: spy) })
        try await owner.register(repository: f.repo, codex: f.codex)
        #expect(spy.factories == 0)
        await owner.startSharing(bind: "127.0.0.1")
        #expect(owner.isSharing)
        #expect(spy.factories == 1 && spy.starts == 1)
        await owner.startSharing(bind: "127.0.0.1")
        #expect(spy.starts == 1)
        #expect(await owner.stopSharing())
        #expect(!owner.isSharing && owner.ownsEngine)
        #expect(spy.stops >= 1)
        #expect(await owner.prepareToQuit())
        #expect(owner.accessGate?.isBlocked == true)
    }
}
@MainActor private final class SharingOwnerSpy { var factories = 0; var starts = 0; var stops = 0 }
@MainActor private final class FakeConnectedSharing: ConnectedWorkspaceSharing {
    let authority: PairingCore.PairingAuthority
    let certificate = Data("synthetic-certificate".utf8)
    private let spy: SharingOwnerSpy
    init(context: ConnectedSharingContext, spy: SharingOwnerSpy) throws {
        self.spy = spy
        authority = try PairingCore.PairingAuthority(directory: context.directory,
            hostID: PairingCore.PairingAuthority.digest(Data("synthetic-certificate".utf8)), accessGate: context.gate)
    }
    func start() async throws -> String { spy.starts += 1; return "https://127.0.0.1:12345" }
    func stopTransport() { spy.stops += 1 }
}

extension MobileConnectionTests {
    @Test @MainActor func registeredAliasSurvivesRestartBeforeAnyDeviceIsShared() async throws {
        let f = try ConnectedDesktopFixture(); defer { f.remove() }
        _ = try await BoundedCommand.run(executable: URL(fileURLWithPath: "/usr/bin/git"), arguments: ["init", "-q"], directory: f.repo)
        let factory: ConnectedWorkspaceCoordinator.EngineFactory = { local in
            try await local.open(executionFactory: { _, _, _ in SyntheticRuntimeExecution(launcher: f.launcher, executable: f.codex, directory: f.root) })
        }
        let first = ConnectedWorkspaceCoordinator(storageDirectory: f.root, launcher: f.launcher, engineFactory: factory)
        try await first.register(repository: f.repo, codex: f.codex, alias: "새 연결 별칭")
        _ = await first.prepareToQuit()
        let reopened = ConnectedWorkspaceCoordinator(storageDirectory: f.root, launcher: f.launcher, engineFactory: factory)
        await reopened.restoreIfPresent()
        #expect(reopened.alias == "새 연결 별칭")
        #expect(!reopened.isSharing)
        _ = await reopened.prepareToQuit()
    }
}
