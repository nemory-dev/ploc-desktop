import AppKit
import Foundation
import PlocCore
import Testing
@testable import PlocDesktop

@Test @MainActor func directSessionTransportAndPTYRejectUnapprovedExecutablesBeforeLaunch() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let executable = root.appendingPathComponent("synthetic-cli")
    try Data("#!/bin/sh\n/usr/bin/touch launched\n".utf8).write(to: executable)
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: executable.path)
    let rpc = CodexRPCConnection()
    #expect(throws: Error.self) { try rpc.launch(executable: executable, arguments: [], directory: root, environment: [:]) }
    #expect(rpc.processID == 0)
    #expect(await rpc.close())
    let session = CodexSession()
    await #expect(throws: Error.self) {
        try await session.start(executable: executable, directory: root, environment: [:], sessionID: "restored", prompt: "synthetic")
    }
    #expect(await session.close())
    _ = NSApplication.shared
    let terminal = ClaudeTerminalSession()
    await #expect(throws: Error.self) {
        try await terminal.start(executable: executable, arguments: [], directory: root, environment: [:])
    }
    await #expect(throws: Error.self) {
        try await terminal.start(executable: URL(fileURLWithPath: "/usr/bin/sandbox-exec"),
                                 arguments: ["-p", "(version 1)(allow default)", executable.path], directory: root, environment: [:])
    }
    #expect(!terminal.running && terminal.processID == nil)
    #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("launched").path))
}

@Test @MainActor func restoredWorkspaceCannotFallbackWhenNegativeGuardUnexpectedlyAllowsResume() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    _ = try await BoundedCommand.run(executable: URL(fileURLWithPath: "/usr/bin/git"), arguments: ["init", "-q"], directory: root)
    for provider in AgentProvider.allCases {
        let storage = root.appendingPathComponent(provider.rawValue)
        var task = AgentTask(workspace: root.path, goal: "synthetic restore", provider: provider)
        task.runs[0].state = .interrupted
        task.runs[0].sessionID = UUID().uuidString
        try await AgentTaskStore(directory: storage).save([task])
        let model = AgentWorkspaceModel(directory: storage, lockDirectory: root.appendingPathComponent("locks"))
        await model.load()
        #expect(model.cliPaths.isEmpty) // No ambient UserDefaults paths, including restored children.
        model.followUp = "synthetic resume"
        await model.resumeSelected()
        #expect(model.errorMessage?.contains("테스트") == true)
        #expect(model.codex == nil && model.terminal == nil && !model.hasActiveRun)
        #expect(model.selectedRun?.processID == nil)
        #expect(await model.prepareToQuit())
    }
}
