import AppKit
import Foundation
import PlocCore
import Testing
@testable import PlocDesktop

// Explicit opt-in only: uses the signed-in user's subscription quota on a new synthetic project.
// No auth files, account identifiers or raw CLI screens are printed or added to fixtures.
@Suite(.enabled(if: ProcessInfo.processInfo.environment["PLOC_M1_LIVE"] == "1"), .serialized)
@MainActor struct LiveCLITests {
    private func project() async throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("ploc-m1-live-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let result = try await BoundedCommand.run(executable: URL(fileURLWithPath: "/usr/bin/git"), arguments: ["init", "-q"], directory: root)
        #expect(result.exitCode == 0)
        try Data("synthetic M1 test only\n".utf8).write(to: root.appendingPathComponent("seed.txt"))
        return root
    }

    private func wait(_ condition: () -> Bool, seconds: TimeInterval = 120) async throws {
        let end = Date().addingTimeInterval(seconds)
        while !condition() {
            guard Date() < end else { throw AgentRuntimeError.message("Live CLI response timeout") }
            try await Task.sleep(for: .milliseconds(50))
        }
    }

    @Test func codexSubscriptionStartReviewAndExactSessionResume() async throws {
        try await CommandExecutionPolicy.$allowsLiveCLI.withValue(true) {
            let root = try await project()
            let model = AgentWorkspaceModel(directory: root.appendingPathComponent("app-state"), lockDirectory: root.appendingPathComponent("locks"))
            await model.load()
            model.workspacePath = root.path
            model.provider = .codex
            model.cliPaths[.codex] = try CLIConfiguration.executable(.codex).path
            model.goal = "This is a synthetic CLI integration test. Do not use any tools, skills, web or files. Reply only with M1_CODEX plus underscore plus READY."
            await model.startNewTask()
            try await wait { !model.hasActiveRun }
            #expect(model.selectedRun?.state == .needsReview)
            #expect(model.selectedRun?.output.contains("M1_CODEX_READY") == true)
            #expect(model.selectedRun?.before != nil)
            #expect(model.selectedRun?.after != nil)
            let id = try #require(model.selectedRun?.sessionID)
            model.followUp = "Do not use any tools. Repeat the exact marker from your previous response."
            #expect(model.canStart)
            await model.resumeSelected()
            #expect(model.errorMessage == nil)
            try await wait { !model.hasActiveRun }
            #expect(model.selectedTask?.runs.count == 2)
            #expect(model.selectedRun?.sessionID == id)
            #expect(model.selectedRun?.state == .needsReview)
            #expect(model.selectedRun?.output.contains("M1_CODEX_READY") == true)
            #expect(await model.prepareToQuit())
            try FileManager.default.removeItem(at: root)
        }
    }

    @Test func claudeSubscriptionPTYStartStopAndExactSessionResume() async throws {
        try await CommandExecutionPolicy.$allowsLiveCLI.withValue(true) {
            _ = NSApplication.shared
            let root = try await project()
            let model = AgentWorkspaceModel(directory: root.appendingPathComponent("app-state"), lockDirectory: root.appendingPathComponent("locks"))
            await model.load()
            model.workspacePath = root.path
            model.provider = .claude
            model.cliPaths[.claude] = try CLIConfiguration.executable(.claude).path
            model.goal = "Synthetic CLI integration test. Do not use tools, files or the web. Reply only with M1_CLAUDE plus underscore plus READY."
            await model.startNewTask()
            let terminal = try #require(model.terminal)
            var trusted = false
            var navigationSent = Date.distantPast
            let end = Date().addingTimeInterval(30)
            while !terminal.transcript.contains("M1_CLAUDE_READY"), Date() < end, model.hasActiveRun {
                if !trusted, terminal.transcript.contains("Yes, I trust this folder") {
                    // Only this newly created synthetic project is approved. No tool approval is automated.
                    if terminal.transcript.contains("❯ Yes, I trust this folder") {
                        terminal.view.send(txt: "\r")
                        trusted = true
                    } else if Date().timeIntervalSince(navigationSent) > 1 {
                        terminal.view.send(txt: terminal.view.getTerminal().applicationCursor ? "\u{1b}OB" : "\u{1b}[B")
                        navigationSent = Date()
                    }
                }
                try await Task.sleep(for: .milliseconds(100))
            }
            let ready = terminal.transcript.contains("M1_CLAUDE_READY")
            if !ready {
                FileManager.default.createFile(atPath: root.appendingPathComponent("terminal-diagnostic.txt").path,
                                               contents: Data(terminal.transcript.utf8), attributes: [.posixPermissions: 0o600])
                await model.stop()
                throw AgentRuntimeError.message("Claude live response missing; synthetic terminal diagnostic kept locally")
            }
            let id = try #require(model.selectedRun?.sessionID)
            await model.stop()
            try await wait { !model.hasActiveRun }
            #expect(model.selectedRun?.state == .interrupted)
            #expect(model.selectedRun?.after != nil)
            #expect(model.selectedRun?.output.contains("M1_CLAUDE_READY") == true)
            model.followUp = "Do not use tools. Recall the previous marker, and reply only with M1_RESUME plus underscore plus READY."
            await model.resumeSelected()
            let resumed = try #require(model.terminal)
            try await wait { resumed.transcript.contains("M1_RESUME_READY") || !model.hasActiveRun }
            let resumedReady = resumed.transcript.contains("M1_RESUME_READY")
            #expect(resumedReady)
            #expect(model.selectedRun?.sessionID == id)
            await model.stop()
            try await wait { !model.hasActiveRun }
            #expect(model.selectedRun?.state == .interrupted)
            #expect(model.selectedRun?.output.contains("M1_RESUME_READY") == true)
            #expect(await model.prepareToQuit())
            try FileManager.default.removeItem(at: root)
        }
    }
}
