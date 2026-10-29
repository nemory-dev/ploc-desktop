import AppKit
import Foundation
import PlocCore
import PlocRuntime
import PlocRuntimeProtocol
import Testing
@testable import PlocDesktop

@Suite(.serialized) struct ConnectedWorkspaceTests {
    @Test @MainActor func restrictedSyntheticLaunchNeverOpensConnectedPersonalStorage() async throws {
        let f = try ConnectedDesktopFixture(); defer { f.remove() }
        let spy = ConnectedOwnerSpy()
        let owner = ConnectedWorkspaceCoordinator(storageDirectory: f.root, launcher: f.launcher,
            launchRestriction: "합성 실행 중 연결 공간을 열지 않습니다.", engineFactory: { local in
                spy.opens += 1
                return try await local.open()
            })
        do { try await owner.register(repository: f.repo, codex: f.codex); Issue.record("Restricted launch must reject registration") }
        catch {}
        await owner.restoreIfPresent()
        #expect(spy.opens == 0)
        #expect(!owner.ownsEngine)
        #expect(owner.errorMessage != nil)
    }
    @Test @MainActor func registrationCreatesOneEngineAndProjectionsDoNotOwnDrain() async throws {
        let f = try ConnectedDesktopFixture(); defer { f.remove() }
        _ = try await BoundedCommand.run(executable: URL(fileURLWithPath: "/usr/bin/git"), arguments: ["init", "-q"], directory: f.repo)
        let spy = ConnectedOwnerSpy()
        let owner = ConnectedWorkspaceCoordinator(storageDirectory: f.root, launcher: f.launcher, engineFactory: { local in
            spy.opens += 1
            return try await local.open(executionFactory: { _, _, _ in
                SyntheticRuntimeExecution(launcher: f.launcher, executable: f.codex, directory: f.repo)
            })
        }, drain: { engine in spy.drains += 1; return await engine.shutdown() })
        do { try await owner.register(repository: f.repo, codex: f.codex) } catch RuntimeFailure.unsupported {}
        #expect(owner.ownsEngine)
        #expect(spy.opens == 1)
        guard owner.ownsEngine else { return }
        let one = try await owner.makeProjection(), two = try await owner.makeProjection()
        #expect(one.usesRuntime && two.usesRuntime)
        #expect(one.workspacePath == f.repo.path && two.workspacePath == f.repo.path)
        #expect(one.tasks.isEmpty && two.tasks.isEmpty)
        #expect(spy.opens == 1)
        #expect(await one.prepareToQuit())
        #expect(spy.drains == 0)
        #expect(owner.ownsEngine)
        await two.detachRuntimeProjection()
        #expect(await owner.prepareToQuit())
        #expect(spy.drains == 1)
        #expect(await owner.prepareToQuit())
        #expect(spy.drains == 1)
    }
    @Test @MainActor func failedDrainRemainsUnconfirmedAndCanBeRetried() async throws {
        let f = try ConnectedDesktopFixture(); defer { f.remove() }
        _ = try await BoundedCommand.run(executable: URL(fileURLWithPath: "/usr/bin/git"), arguments: ["init", "-q"], directory: f.repo)
        let spy = ConnectedOwnerSpy()
        let owner = ConnectedWorkspaceCoordinator(storageDirectory: f.root, launcher: f.launcher, engineFactory: { local in
            try await local.open(executionFactory: { _, _, _ in SyntheticRuntimeExecution(launcher: f.launcher, executable: f.codex, directory: f.repo) })
        }, drain: { engine in spy.drains += 1; return spy.drains > 1 ? await engine.shutdown() : false })
        do { try await owner.register(repository: f.repo, codex: f.codex) } catch RuntimeFailure.unsupported {}
        #expect(owner.ownsEngine)
        guard owner.ownsEngine else { return }
        #expect(await owner.prepareToQuit() == false)
        #expect(owner.ownsEngine)
        #expect(owner.errorMessage != nil)
        #expect(await owner.prepareToQuit())
        #expect(spy.drains == 2)
    }
}
@MainActor private final class ConnectedOwnerSpy { var opens = 0; var drains = 0 }

struct ConnectedDesktopFixture: Sendable {
    let root: URL
    let repo: URL
    let codex: URL
    let launcher: URL
    init() throws {
        root = URL(fileURLWithPath: RuntimePath.canonical(FileManager.default.temporaryDirectory.appendingPathComponent("ploc-connected-ui-\(UUID())")))
        repo = root.appendingPathComponent("project")
        codex = root.appendingPathComponent("fixture-codex")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        try FileManager.default.createDirectory(at: repo, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o755])
        try Data("#!/bin/sh\nprintf SYNTHETIC_CONNECTED\n".utf8).write(to: codex)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: codex.path)
        var directory = Bundle(for: ConnectedDesktopBundleToken.self).bundleURL.deletingLastPathComponent()
        var candidate = directory.appendingPathComponent("PlocPTYLauncher")
        for _ in 0..<8 {
            if FileManager.default.isExecutableFile(atPath: candidate.path) { break }
            directory.deleteLastPathComponent(); candidate = directory.appendingPathComponent("PlocPTYLauncher")
        }
        launcher = URL(fileURLWithPath: RuntimePath.canonical(candidate))
    }
    func remove() { try? FileManager.default.removeItem(at: root) }
}
private final class ConnectedDesktopBundleToken {}
