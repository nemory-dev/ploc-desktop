import AppKit
import PlocCore
import SwiftUI
import Testing
@testable import PlocDesktop

@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["PLOC_TASK_NATIVE_UI_TEST"] == "1"))
@MainActor struct TaskWorkspaceNativeViewTests {
    @Test func startShortcutWaitsForBothGitAndCLIAndDoesNotReplayOnRecovery() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let repo = root.appendingPathComponent("project")
        try FileManager.default.createDirectory(at: repo, withIntermediateDirectories: true)
        _ = try await BoundedCommand.run(executable: URL(fileURLWithPath: "/usr/bin/git"), arguments: ["init", "-q"], directory: repo)
        let cli = root.appendingPathComponent("codex")
        try await withFixtureExecutables([cli]) {
            let model = AgentWorkspaceModel(directory: root.appendingPathComponent("state"), lockDirectory: root.appendingPathComponent("locks"))
            await model.load()
            model.cliPaths[.codex] = cli.path
            model.goal = "처음 입력한 목표"
            _ = NSApplication.shared
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1100, height: 600),
                                  styleMask: [.titled, .closable], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = NSHostingView(rootView: shell(model, root: root))
            window.makeKeyAndOrderFront(nil)
            defer { window.close() }
            let event = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command,
                timestamp: 0, windowNumber: window.windowNumber, context: nil, characters: "\r",
                charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36))
            try await Task.sleep(for: .milliseconds(200))
            _ = window.performKeyEquivalent(with: event)
            await Task.yield()
            #expect(!model.canStartDraft && model.errorMessage == nil)
            model.workspacePath = repo.path
            try await wait { model.draftFolderHint == nil }
            _ = window.performKeyEquivalent(with: event)
            try await Task.sleep(for: .milliseconds(100))
            #expect(!model.hasActiveRun && model.errorMessage == nil && model.tasks.isEmpty)
            try Data(handoffCodex.utf8).write(to: cli)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: cli.path)
            model.refreshDraftCLI()
            try await Task.sleep(for: .milliseconds(100))
            #expect(model.canStartDraft && model.tasks.isEmpty && model.goal == "처음 입력한 목표")
            #expect(window.performKeyEquivalent(with: event))
            try await wait { model.tasks.count == 1 && !model.hasActiveRun }
            #expect(model.selectedTask?.goal == "처음 입력한 목표" && model.errorMessage == nil)
            #expect(try String(contentsOf: root.appendingPathComponent("codex.calls"), encoding: .utf8) == "start\n")
        }
    }

    @Test(arguments: ["keep", "switch", "edit"])
    func shortcutRequiresProjectChoiceAndStartsOnlyTheChosenFolder(action: String) async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        var tasks: [AgentTask] = []
        for season in ["가을", "봄"] {
            let folder = root.appendingPathComponent("\(season)/안내서")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            _ = try await BoundedCommand.run(executable: URL(fileURLWithPath: "/usr/bin/git"), arguments: ["init", "-q"], directory: folder)
            tasks.append(AgentTask(workspace: folder.path, goal: "같은 요청", provider: .codex))
        }
        let storage = root.appendingPathComponent("state"), executable = root.appendingPathComponent("codex")
        try await AgentTaskStore(directory: storage).save(tasks)
        let script = handoffCodex.replacingOccurrences(of: "'CODEX_EVIDENCE'", with: "str(pathlib.Path.cwd())")
        try Data(script.utf8).write(to: executable)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: executable.path)
        try await withFixtureExecutables([executable]) {
            let model = AgentWorkspaceModel(directory: storage, lockDirectory: root.appendingPathComponent("locks"))
            await model.load()
            model.cliPaths[.codex] = executable.path
            model.selectedTaskID = tasks[1].id
            model.beginNewTask()
            model.goal = "입력한 목표 유지"
            _ = NSApplication.shared
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1100, height: 700),
                                  styleMask: [.titled, .closable], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = NSHostingView(rootView: shell(model, root: root))
            window.makeKeyAndOrderFront(nil)
            defer { window.close() }
            try await Task.sleep(for: .milliseconds(250))
            let event = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command,
                timestamp: 0, windowNumber: window.windowNumber, context: nil, characters: "\r",
                charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36))
            _ = window.performKeyEquivalent(with: event)
            await Task.yield()
            #expect(!model.hasActiveRun && model.tasks.count == 2)
            model.chooseNewTaskProject(try #require(model.newTaskProjectChoice), useViewed: action == "switch")
            try await Task.sleep(for: .milliseconds(100))
            if action == "edit" {
                // The shortcut was already enabled for autumn. Only the folder changes.
                model.workspacePath = tasks[1].workspace
                try await Task.sleep(for: .milliseconds(100))
            }
            #expect(window.performKeyEquivalent(with: event))
            _ = window.performKeyEquivalent(with: event)
            try await wait { (model.errorMessage != nil || model.tasks.count == 3) && !model.hasActiveRun }
            try #require(model.errorMessage == nil, "\(model.errorMessage ?? "")")
            let expected = RuntimePath.canonical(URL(fileURLWithPath: tasks[action == "keep" ? 0 : 1].workspace))
            #expect(model.selectedTask?.workspace == expected && model.selectedTask?.goal == "입력한 목표 유지")
            #expect(model.selectedRun?.assistantResponse == expected)
            #expect(try String(contentsOf: root.appendingPathComponent("codex.calls"), encoding: .utf8) == "start\n")
        }
    }

    @Test(arguments: [740, 860])
    func resumeShortcutKeepsOriginalTaskAndSessionAtBothHeights(height: Int) async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let project = root.appendingPathComponent("project")
        try FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        _ = try await BoundedCommand.run(executable: URL(fileURLWithPath: "/usr/bin/git"),
                                         arguments: ["init", "-q"], directory: project)
        let executable = root.appendingPathComponent("codex")
        try Data(handoffCodex.utf8).write(to: executable)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: executable.path)
        try await withFixtureExecutables([executable]) {
            let model = AgentWorkspaceModel(directory: root.appendingPathComponent("state"),
                                            lockDirectory: root.appendingPathComponent("locks"))
            await model.load()
            model.workspacePath = project.path
            model.cliPaths[.codex] = executable.path
            model.goal = "synthetic resume"
            await model.startNewTask()
            try await wait { !model.hasActiveRun }
            let original = try #require(model.selectedRun)
            let taskID = try #require(model.selectedTaskID)
            let sessionID = try #require(original.sessionID)

            let app = NSApplication.shared
            let policy = app.activationPolicy()
            app.setActivationPolicy(.regular)
            defer { app.setActivationPolicy(policy) }
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1100, height: height),
                                  styleMask: [.titled, .closable], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = NSHostingView(rootView: shell(model, root: root))
            window.setFrame(NSRect(x: 0, y: 0, width: 1100, height: height), display: true)
            window.makeKeyAndOrderFront(nil)
            defer { window.close() }
            try await Task.sleep(for: .milliseconds(250))
            let event = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command,
                timestamp: 0, windowNumber: window.windowNumber, context: nil, characters: "\r",
                charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36))

            #expect(window.frame.size == NSSize(width: 1100, height: height))
            // Empty input must never dispatch through the shortcut.
            _ = window.performKeyEquivalent(with: event)
            await Task.yield()
            #expect(model.tasks.count == 1 && model.selectedTask?.runs.count == 1)
            model.followUp = "continue synthetic task"
            try await Task.sleep(for: .milliseconds(100))

            #expect(window.performKeyEquivalent(with: event))
            // Both key events arrive before the asynchronous launch can disable the button.
            _ = window.performKeyEquivalent(with: event)
            try await wait { model.selectedTask?.runs.count == 2 && !model.hasActiveRun }
            #expect(model.tasks.count == 1 && model.selectedTaskID == taskID)
            #expect(model.selectedRun?.sessionID == sessionID)
            #expect(model.selectedRun?.context?.sourceRunID == original.id)
            #expect(model.selectedRun?.context?.userRequest == "continue synthetic task")
            #expect(model.followUp.isEmpty)
            _ = window.performKeyEquivalent(with: event)
            await Task.yield()
            #expect(model.selectedTask?.runs.count == 2)
            let saved = try await AgentTaskStore(directory: root.appendingPathComponent("state")).load()
            #expect(saved.count == 1 && saved.first?.runs.count == 2)
            #expect(saved.first?.runs.last?.sessionID == sessionID)
        }
    }

    private func shell(_ model: AgentWorkspaceModel, root: URL) -> AppShellView {
        let locks = root.appendingPathComponent("locks")
        return AppShellView(
            model: model,
            parallel: ParallelWorkspaceModel(directory: root.appendingPathComponent("parallel"), lockDirectory: locks),
            connected: ConnectedWorkspaceCoordinator(storageDirectory: root, lockDirectory: locks),
            comparison: ComparisonWorkspaceModel(directory: root, lockDirectory: locks),
            workflow: WorkflowAppModel(directory: root),
            startsInComparison: false, startsInWorkflow: false
        )
    }

    private func wait(_ condition: () -> Bool) async throws {
        let deadline = ContinuousClock.now.advanced(by: .seconds(6))
        while !condition(), ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(20)) }
        try #require(condition())
    }
}
