import AppKit
import Foundation
import PlocCore
import Testing
@testable import PlocDesktop

@Test @MainActor func workspaceRestoresUncertainRunWithoutLaunchingAndBlocksCorruptStorage() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let store = AgentTaskStore(directory: root)
    let task = AgentTask(workspace: "/synthetic", goal: "prior task", provider: .claude)
    try await store.save([task])
    let model = AgentWorkspaceModel(directory: root)
    await model.load()
    #expect(model.tasks.first?.runs.first?.state == .unknown)
    #expect(!model.hasActiveRun)
    #expect(model.terminal == nil)
    try Data("corrupt".utf8).write(to: root.appendingPathComponent("tasks.json"))
    let broken = AgentWorkspaceModel(directory: root)
    await broken.load()
    #expect(!broken.canStart)
    #expect(broken.errorMessage != nil)
    #expect(String(decoding: try Data(contentsOf: root.appendingPathComponent("tasks.json")), as: UTF8.self) == "corrupt")
}

@Test @MainActor func workspaceRefusesEmptyGoalAndMissingFolderWithoutCreatingRun() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let model = AgentWorkspaceModel(directory: root)
    await model.load()
    model.goal = " "
    await model.startNewTask()
    #expect(model.tasks.isEmpty)
    #expect(model.errorMessage != nil)
    model.goal = "synthetic goal"
    model.workspacePath = root.appendingPathComponent("absent").path
    await model.startNewTask()
    #expect(model.tasks.isEmpty)
    #expect(!model.hasActiveRun)
}

@Test @MainActor func workspaceStorageAllowsOnlyOneAppWriter() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let first = AgentWorkspaceModel(directory: root)
    await first.load()
    #expect(first.canStart)
    let second = AgentWorkspaceModel(directory: root)
    await second.load()
    #expect(!second.canStart)
    #expect(second.errorMessage != nil)
    #expect(first.canStart)
}

@Test @MainActor func workspaceCompletionStaysReviewableAfterConnectionCleanup() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    _ = try await BoundedCommand.run(executable: URL(fileURLWithPath: "/usr/bin/git"), arguments: ["init", "-q"], directory: root)
    let executable = root.appendingPathComponent("fake-codex")
    try Data(fakeCodex.utf8).write(to: executable)
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: executable.path)
    try await withFixtureExecutables([executable]) {
        let model = AgentWorkspaceModel(directory: root.appendingPathComponent("state"), lockDirectory: root.appendingPathComponent("locks"))
        await model.load()
        model.workspacePath = root.path
        model.cliPaths[.codex] = executable.path
        model.goal = "synthetic"
        await model.startNewTask()
        let end = Date().addingTimeInterval(5)
        while model.codex?.requests.isEmpty != false, Date() < end { try await Task.sleep(for: .milliseconds(10)) }
        let session = try #require(model.codex)
        let request = try #require(session.requests.first)
        try session.respond(id: request.id, allow: false)
        while model.hasActiveRun, Date() < end { try await Task.sleep(for: .milliseconds(10)) }
        #expect(!model.hasActiveRun)
        #expect(model.selectedRun?.state == .needsReview)
        #expect(model.selectedRun?.after != nil)
        #expect(model.canStart)
        let restored = try await AgentTaskStore(directory: root.appendingPathComponent("state")).load()
        #expect(restored.first?.runs.last?.state == .needsReview)
    }
}

@Test @MainActor func terminalHostsRealPTYAndStopsOwnedProcessGroup() async throws {
    _ = NSApplication.shared
    try await withFixtureExecutables([URL(fileURLWithPath: "/usr/bin/python3")]) {
        let session = ClaudeTerminalSession()
        let code = "import os,time,signal,sys;signal.signal(signal.SIGINT,signal.SIG_IGN);signal.signal(signal.SIGTERM,lambda *_:(print('\\x1b[2J\\x1b[HCLI_EXIT',flush=True),sys.exit(0)));print('PTY_OK:'+str(os.isatty(0)),flush=True);time.sleep(30)"
        try await session.start(executable: URL(fileURLWithPath: "/usr/bin/python3"), arguments: ["-c", code],
                          directory: FileManager.default.temporaryDirectory, environment: ["TERM": "xterm-256color"])
        let end = Date().addingTimeInterval(5)
        while !session.transcript.contains("PTY_OK:True"), Date() < end { try await Task.sleep(for: .milliseconds(20)) }
        #expect(session.transcript.contains("PTY_OK:True"))
        #expect(session.running)
        #expect(await session.stop())
        #expect(!session.running)
        #expect(session.transcript.contains("PTY_OK:True"))
        #expect(!session.transcript.contains("CLI_EXIT"))
    }
}
