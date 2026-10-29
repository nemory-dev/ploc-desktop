import AppKit
import Foundation
import PlocCore
import Testing
@testable import PlocDesktop

@Test @MainActor func parallelWorkspaceRunsIndependentLanesStopsOneAndReviewsFrozenIntegration() async throws {
    _ = NSApplication.shared
    let fixture = try await parallelDesktopFixture()
    try await withFixtureExecutables([fixture.codex, fixture.claude]) {
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let model = ParallelWorkspaceModel(directory: fixture.root.appendingPathComponent("state"), lockDirectory: fixture.root.appendingPathComponent("locks"))
        await model.load()
        model.repositoryPath = fixture.project.path
        model.codexGoal = "CODEX_GOAL_ONLY"
        model.claudeGoal = "CLAUDE_GOAL_ONLY"
        model.cliPaths = [.codex: fixture.codex.path, .claude: fixture.claude.path]
        do {
            await model.createAndStart()
            let group = try #require(model.selectedGroup)
            let codex = try #require(model.model(for: .codex))
            let claude = try #require(model.model(for: .claude))
            try await parallelDesktopWait { codex.codex?.requests.isEmpty == false && claude.terminal?.transcript.contains("CLAUDE_LANE") == true }
            #expect(codex.hasActiveRun && claude.hasActiveRun)
            #expect(codex.selectedTask?.workspace == group.codexPath)
            #expect(claude.selectedTask?.workspace == group.claudePath)
            #expect(codex.selectedTask?.goal.contains("CODEX_GOAL_ONLY") == true)
            #expect(codex.selectedTask?.goal.contains("CLAUDE_GOAL_ONLY") == false)
            #expect(claude.selectedTask?.goal.contains("CODEX_GOAL_ONLY") == false)
            #expect(codex.selectedRun?.sessionID != claude.selectedRun?.sessionID)
            #expect(codex.selectedRun?.processIdentity != nil)
            #expect(claude.selectedRun?.processIdentity != nil)
            #expect(codex.selectedRun?.experienceContext?.uses.isEmpty == true)
            #expect(claude.selectedRun?.experienceContext?.uses.isEmpty == true)
            await model.integrate()
            #expect(model.selectedGroup?.snapshots.isEmpty == true)
            await codex.stop()
            try await parallelDesktopWait { !codex.hasActiveRun }
            #expect(codex.selectedRun?.state == .interrupted)
            #expect(claude.hasActiveRun)
            await claude.stop()
            try await parallelDesktopWait { !claude.hasActiveRun }
            let draft = try #require(codex.selectedTask?.experiences?.first)
            await codex.confirmExperience(id: draft.id, judgment: "Codex lane only", condition: "CLAUDE_GOAL_ONLY", reason: "isolation check")
            #expect(codex.selectedTask?.experiences?.first?.state == .confirmed)
            await model.retryLane(.claude)
            try await parallelDesktopWait { claude.terminal?.transcript.contains("CLAUDE_LANE") == true }
            #expect(claude.selectedRun?.experienceContext?.uses.isEmpty == true)
            await claude.stop()
            try await parallelDesktopWait { !claude.hasActiveRun }
            await model.confirmLane(.codex)
            await model.confirmLane(.claude)
            #expect(model.isLaneConfirmed(.codex) && model.isLaneConfirmed(.claude))
            // A confirmation must not authorize a different tree.
            let changed = URL(fileURLWithPath: group.codexPath).appendingPathComponent("after-confirm.txt")
            try Data("late change".utf8).write(to: changed)
            await model.integrate()
            #expect(model.selectedGroup?.snapshots.isEmpty == true)
            #expect(model.errorMessage != nil)
            try FileManager.default.removeItem(at: changed)
            await model.confirmLane(.codex)
            await model.integrate()
            #expect(model.errorMessage == nil)
            #expect(model.selectedGroup?.state == .needsReview)
            let integrated = try #require(model.selectedGroup?.integrationPath)
            #expect(FileManager.default.fileExists(atPath: integrated + "/codex.txt"))
            #expect(FileManager.default.fileExists(atPath: integrated + "/claude.txt"))
            #expect(!FileManager.default.fileExists(atPath: fixture.project.path + "/codex.txt"))
            model.reviewProvider = .codex
            let lateIntegrated = URL(fileURLWithPath: integrated).appendingPathComponent("after-integration.txt")
            try Data("changed after freeze".utf8).write(to: lateIntegrated)
            await model.startIntegrationReview()
            #expect(model.model(for: .integration)?.tasks.isEmpty == true)
            #expect(model.errorMessage != nil)
            try FileManager.default.removeItem(at: lateIntegrated)
            await model.startIntegrationReview()
            let review = try #require(model.model(for: .integration))
            try await parallelDesktopWait { !review.hasActiveRun }
            #expect(review.selectedRun?.effectivePurpose == .review)
            #expect(review.selectedRun?.initialPrompt?.contains(codex.selectedTask!.id.uuidString) == true)
            #expect(review.selectedRun?.initialPrompt?.contains(claude.selectedTask!.id.uuidString) == true)
            #expect(review.selectedRun?.initialPrompt?.contains(model.selectedGroup!.snapshots[0].patchHash) == true)
            #expect(review.selectedRun?.assistantResponse?.contains("READ_ONLY_REVIEW") == true)
            #expect(await model.prepareToQuit())
        } catch {
            _ = await model.prepareToQuit()
            throw error
        }
    }
}

@Test @MainActor func parallelWorkspaceFailureInOneLaneDoesNotStopSibling() async throws {
    _ = NSApplication.shared
    let fixture = try await parallelDesktopFixture()
    try await withFixtureExecutables([fixture.codex, fixture.claude]) {
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let model = ParallelWorkspaceModel(directory: fixture.root.appendingPathComponent("state"), lockDirectory: fixture.root.appendingPathComponent("locks"))
        await model.load()
        model.repositoryPath = fixture.project.path; model.codexGoal = "one"; model.claudeGoal = "two"
        model.cliPaths = [.codex: fixture.root.appendingPathComponent("absent-codex").path, .claude: fixture.claude.path]
        do {
            await model.createAndStart()
            let codex = try #require(model.model(for: .codex))
            let claude = try #require(model.model(for: .claude))
            try await parallelDesktopWait { claude.terminal?.transcript.contains("CLAUDE_LANE") == true }
            #expect(codex.selectedRun?.state == .failed)
            #expect(codex.errorMessage != nil)
            #expect(claude.hasActiveRun)
            #expect(await model.prepareToQuit())
            #expect(!claude.hasActiveRun)
        } catch { _ = await model.prepareToQuit(); throw error }
    }
}

@Test @MainActor func parallelWorkspaceLoadDoesNotLaunchAndBlocksCorruptManifest() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let model = ParallelWorkspaceModel(directory: root, lockDirectory: root.appendingPathComponent("locks"))
    await model.load()
    #expect(!model.hasActiveRun)
    #expect(model.groups.isEmpty)
    #expect(model.canCreate)
    let manifest = root.appendingPathComponent("parallel-worktrees.json")
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    try Data("corrupt".utf8).write(to: manifest)
    await model.load()
    #expect(!model.canCreate)
    #expect(model.errorMessage != nil)
    #expect(try String(contentsOf: manifest, encoding: .utf8) == "corrupt")
}

@Test @MainActor func workspaceStandaloneReviewUsesReadOnlyPolicyBeforeSendingPrompt() async throws {
    let fixture = try await parallelDesktopFixture()
    try await withFixtureExecutables([fixture.codex, fixture.claude]) {
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let model = AgentWorkspaceModel(directory: fixture.root.appendingPathComponent("review"), lockDirectory: fixture.root.appendingPathComponent("locks"))
        await model.load()
        model.workspacePath = fixture.project.path; model.provider = .codex; model.goal = "standalone combined review"
        model.cliPaths[.codex] = fixture.codex.path
        do {
            await model.startNewTask(purpose: .review)
            try await parallelDesktopWait { !model.hasActiveRun || model.codex?.requests.isEmpty == false }
            #expect(model.selectedRun?.effectivePurpose == .review)
            #expect(model.selectedRun?.assistantResponse?.contains("READ_ONLY_REVIEW") == true)
            #expect(model.codex?.requests.isEmpty != false)
            let originalSession = try #require(model.selectedRun?.sessionID)
            model.followUp = "이 검토에서 실패 경로를 더 확인"
            await model.resumeSelected()
            try await parallelDesktopWait { !model.hasActiveRun }
            #expect(model.errorMessage == nil)
            #expect(model.selectedTask?.runs.count == 2)
            #expect(model.selectedRun?.sessionID == originalSession)
            #expect(model.selectedRun?.effectivePurpose == .review)
            #expect(model.selectedRun?.context == nil)
            #expect(model.selectedRun?.independentReviewContext?.rootRunID == model.selectedTask?.runs.first?.id)
            model.followUp = "추가로 경계 조건 확인"
            await model.resumeSelected()
            try await parallelDesktopWait { !model.hasActiveRun }
            #expect(model.selectedTask?.runs.count == 3)
            #expect(model.selectedRun?.independentReviewContext?.prompt.contains("실패 경로를 더 확인") == true)
            #expect(model.selectedRun?.independentReviewContext?.prompt.contains("추가로 경계 조건 확인") == true)
            #expect(await model.prepareToQuit())
        } catch { _ = await model.prepareToQuit(); throw error }
    }
}

@Test @MainActor func parallelWorkspaceRestoreKeepsUnknownAndCorruptLanesSeparateWithoutLaunching() async throws {
    _ = NSApplication.shared
    let fixture = try await parallelDesktopFixture()
    try await withFixtureExecutables([fixture.codex, fixture.claude]) {
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let group = try await seedStoppedParallelGroup(fixture)
        let sessions = fixture.root.appendingPathComponent("state/sessions/" + group.id.uuidString.lowercased())
        let codexStore = AgentTaskStore(directory: sessions.appendingPathComponent("codex"))
        var tasks = try await codexStore.load()
        tasks[0].runs[tasks[0].runs.count - 1].state = .running
        tasks[0].runs[tasks[0].runs.count - 1].processID = nil
        try await codexStore.save(tasks)
        let corrupt = sessions.appendingPathComponent("claude/tasks.json")
        try Data("corrupt lane".utf8).write(to: corrupt)
        let restored = ParallelWorkspaceModel(directory: fixture.root.appendingPathComponent("state"), lockDirectory: fixture.root.appendingPathComponent("locks"))
        await restored.load()
        let codex = try #require(restored.model(for: .codex))
        let claude = try #require(restored.model(for: .claude))
        #expect(codex.selectedRun?.state == .unknown)
        #expect(codex.codex == nil && codex.terminal == nil)
        #expect(codex.canStart)
        #expect(!claude.canStart)
        #expect(claude.tasks.isEmpty && claude.errorMessage != nil)
        #expect(!restored.hasActiveRun)
        #expect(try String(contentsOf: corrupt, encoding: .utf8) == "corrupt lane")
        #expect(await restored.prepareToQuit())
    }
}

@Test @MainActor func parallelWorkspaceQuitStopsSiblingEvenWhenOneLaneCannotSave() async throws {
    _ = NSApplication.shared
    let fixture = try await parallelDesktopFixture()
    try await withFixtureExecutables([fixture.codex, fixture.claude]) {
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let model = ParallelWorkspaceModel(directory: fixture.root.appendingPathComponent("state"), lockDirectory: fixture.root.appendingPathComponent("locks"))
        await model.load()
        model.repositoryPath = fixture.project.path; model.codexGoal = "one"; model.claudeGoal = "two"
        model.cliPaths = [.codex: fixture.codex.path, .claude: fixture.claude.path]
        do {
            await model.createAndStart()
            let group = try #require(model.selectedGroup)
            let codex = try #require(model.model(for: .codex))
            let claude = try #require(model.model(for: .claude))
            try await parallelDesktopWait { codex.codex?.requests.isEmpty == false && claude.terminal?.transcript.contains("CLAUDE_LANE") == true }
            let file = fixture.root.appendingPathComponent("state/sessions/\(group.id.uuidString.lowercased())/codex/tasks.json")
            let saved = file.appendingPathExtension("saved")
            try FileManager.default.moveItem(at: file, to: saved)
            try FileManager.default.createDirectory(at: file, withIntermediateDirectories: false)
            #expect(!(await model.prepareToQuit()))
            #expect(!codex.hasActiveRun && !claude.hasActiveRun)
            try FileManager.default.removeItem(at: file)
            try FileManager.default.moveItem(at: saved, to: file)
            await codex.saveReportingError()
            #expect(await model.prepareToQuit())
        } catch { _ = await model.prepareToQuit(); throw error }
    }
}

@Test @MainActor func parallelWorkspaceRevalidatesWorktreeOwnershipBeforeResumingLane() async throws {
    _ = NSApplication.shared
    let fixture = try await parallelDesktopFixture()
    try await withFixtureExecutables([fixture.codex, fixture.claude]) {
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let group = try await seedStoppedParallelGroup(fixture)
        let model = ParallelWorkspaceModel(directory: fixture.root.appendingPathComponent("state"), lockDirectory: fixture.root.appendingPathComponent("locks"))
        model.cliPaths = [.codex: fixture.codex.path, .claude: fixture.claude.path]
        await model.load()
        let child = try #require(model.model(for: .codex))
        let marker = URL(fileURLWithPath: group.codexPath).appendingPathComponent(".git")
        let original = try Data(contentsOf: marker)
        let sibling = try Data(contentsOf: URL(fileURLWithPath: group.claudePath).appendingPathComponent(".git"))
        try sibling.write(to: marker)
        child.followUp = "must not launch through a borrowed index"
        await child.resumeSelected()
        #expect(!child.hasActiveRun)
        #expect(child.errorMessage != nil)
        #expect(child.selectedTask?.runs.count == 1)
        try original.write(to: marker)
        #expect(await model.prepareToQuit())
    }
}

@Test @MainActor func parallelWorkspaceRejectsGoalWhoseScopeWouldExceedHandoffLimit() async throws {
    _ = NSApplication.shared
    let fixture = try await parallelDesktopFixture()
    try await withFixtureExecutables([fixture.codex, fixture.claude]) {
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let model = ParallelWorkspaceModel(directory: fixture.root.appendingPathComponent("state"), lockDirectory: fixture.root.appendingPathComponent("locks"))
        await model.load()
        model.repositoryPath = fixture.project.path
        model.codexGoal = String(repeating: "a", count: 16_384); model.claudeGoal = "two"
        model.cliPaths = [.codex: fixture.codex.path, .claude: fixture.claude.path]
        await model.createAndStart()
        #expect(model.groups.isEmpty)
        #expect(model.errorMessage != nil)
        #expect(await model.prepareToQuit())
    }
}

@Test @MainActor func parallelWorkspaceCanCancelIntegrationWithoutChangingLaneResults() async throws {
    _ = NSApplication.shared
    let fixture = try await parallelDesktopFixture()
    try await withFixtureExecutables([fixture.codex, fixture.claude]) {
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let group = try await seedStoppedParallelGroup(fixture)
        let model = ParallelWorkspaceModel(directory: fixture.root.appendingPathComponent("state"), lockDirectory: fixture.root.appendingPathComponent("locks"))
        await model.load()
        await model.confirmLane(.codex)
        await model.confirmLane(.claude)
        #expect(model.isLaneConfirmed(.codex) && model.isLaneConfirmed(.claude))
        let applying = Task { @MainActor in await model.integrate() }
        try await parallelDesktopWait { model.isBusy }
        #expect(model.canStopIntegration)
        model.stopIntegration()
        await applying.value
        #expect(model.selectedGroup?.state != .needsReview)
        #expect(model.errorMessage != nil)
        #expect(!model.isBusy)
        #expect(try String(contentsOfFile: group.codexPath + "/codex.txt", encoding: .utf8) == "CODEX_ONLY")
        #expect(try String(contentsOfFile: group.claudePath + "/claude.txt", encoding: .utf8) == "CLAUDE_ONLY")
        // Cancellation before the freeze leaves a ready group; a later cancellation keeps immutable snapshots.
        if model.selectedGroup?.snapshots.count == 2 { await model.rebuildIntegration() }
        else { await model.integrate() }
        #expect(model.selectedGroup?.state == .needsReview)
        #expect(await model.prepareToQuit())
    }
}

@Test @MainActor func parallelWorkspaceReviewRefreshDuringIntegrationDoesNotPoisonStorageHealth() async throws {
    _ = NSApplication.shared
    let fixture = try await parallelDesktopFixture()
    try await withFixtureExecutables([fixture.codex, fixture.claude]) {
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        _ = try await seedStoppedParallelGroup(fixture)
        let model = ParallelWorkspaceModel(directory: fixture.root.appendingPathComponent("state"), lockDirectory: fixture.root.appendingPathComponent("locks"))
        await model.load()
        await model.confirmLane(.codex)
        await model.confirmLane(.claude)
        let applying = Task { @MainActor in await model.integrate() }
        try await parallelDesktopWait { model.isBusy }
        try await Task.sleep(for: .milliseconds(100))
        await model.model(for: .codex)?.refreshSelectedReview()
        await applying.value
        #expect(model.storageAvailable)
        #expect(model.selectedGroup?.state == .needsReview)
        #expect(await model.prepareToQuit())
    }
}

@Test @MainActor func parallelWorkspaceIntegrationWaitsForEarlierReviewRefreshWithoutPoisoningHealth() async throws {
    _ = NSApplication.shared
    let fixture = try await parallelDesktopFixture()
    try await withFixtureExecutables([fixture.codex, fixture.claude]) {
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        _ = try await seedStoppedParallelGroup(fixture)
        let model = ParallelWorkspaceModel(directory: fixture.root.appendingPathComponent("state"), lockDirectory: fixture.root.appendingPathComponent("locks"))
        await model.load()
        await model.confirmLane(.codex)
        await model.confirmLane(.claude)
        let refreshing = Task { @MainActor in await model.model(for: .codex)?.refreshSelectedReview() }
        try await Task.sleep(for: .milliseconds(20))
        await model.integrate()
        await refreshing.value
        #expect(model.storageAvailable)
        // The user may start integration again after the earlier refresh has finished.
        if model.selectedGroup?.state == .ready { await model.integrate() }
        #expect(model.selectedGroup?.state == .needsReview)
        #expect(await model.prepareToQuit())
    }
}

@Test @MainActor func parallelWorkspaceOffersRecoveryWhenIntegratedTreeChangedAfterConfirmation() async throws {
    let fixture = try await parallelDesktopFixture()
    try await withFixtureExecutables([fixture.codex, fixture.claude]) {
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        _ = try await seedStoppedParallelGroup(fixture)
        let model = ParallelWorkspaceModel(directory: fixture.root.appendingPathComponent("state"), lockDirectory: fixture.root.appendingPathComponent("locks"))
        model.cliPaths = [.codex: fixture.codex.path, .claude: fixture.claude.path]
        await model.load()
        await model.confirmLane(.codex)
        await model.confirmLane(.claude)
        await model.integrate()
        let old = try #require(model.selectedGroup?.integrationPath)
        try Data("manual change".utf8).write(to: URL(fileURLWithPath: old + "/after-integration.txt"))
        await model.startIntegrationReview()
        #expect(model.errorMessage != nil)
        #expect(model.selectedGroup?.state == .needsReview)
        #expect(model.canRebuildIntegration)
        await model.rebuildIntegration()
        let fresh = try #require(model.selectedGroup?.integrationPath)
        #expect(fresh != old)
        #expect(model.selectedGroup?.previousIntegrationPaths.contains(old) == true)
        #expect(FileManager.default.fileExists(atPath: old + "/after-integration.txt"))
        #expect(!FileManager.default.fileExists(atPath: fresh + "/after-integration.txt"))
        #expect(model.selectedGroup?.state == .needsReview)
        #expect(await model.prepareToQuit())
    }
}

@Test @MainActor func parallelWorkspaceExplainsBlockedReviewWhenPreviousProcessIsStillAlive() async throws {
    let fixture = try await parallelDesktopFixture()
    try await withFixtureExecutables([fixture.codex, fixture.claude]) {
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        _ = try await seedStoppedParallelGroup(fixture)
        @MainActor func freeze() async throws -> ParallelWorktreeGroup {
            let setup = ParallelWorkspaceModel(directory: fixture.root.appendingPathComponent("state"), lockDirectory: fixture.root.appendingPathComponent("locks"))
            await setup.load()
            await setup.confirmLane(.codex)
            await setup.confirmLane(.claude)
            await setup.integrate()
            #expect(setup.selectedGroup?.state == .needsReview)
            #expect(await setup.prepareToQuit())
            return try #require(setup.selectedGroup)
        }
        let group = try await freeze()
        let store = AgentTaskStore(directory: fixture.root.appendingPathComponent("state/sessions/\(group.id.uuidString.lowercased())/codex"))
        var tasks = try await store.load()
        tasks[0].runs[tasks[0].runs.count - 1].processID = ProcessInfo.processInfo.processIdentifier
        tasks[0].runs[tasks[0].runs.count - 1].processIdentity = ProcessIdentity.capture(ProcessInfo.processInfo.processIdentifier)
        tasks[0].runs[tasks[0].runs.count - 1].state = .unknown
        try await store.save(tasks)
        let restored = ParallelWorkspaceModel(directory: fixture.root.appendingPathComponent("state"), lockDirectory: fixture.root.appendingPathComponent("locks"))
        restored.cliPaths = [.codex: fixture.codex.path, .claude: fixture.claude.path]
        await restored.load()
        await restored.startIntegrationReview()
        #expect(restored.errorMessage != nil)
        #expect(restored.model(for: .integration)?.tasks.isEmpty == true)
        #expect(!restored.hasActiveRun)
        #expect(!restored.canRebuildIntegration)
        #expect(await restored.prepareToQuit())
    }
}

@Test @MainActor func parallelWorkspaceExplainsPreviousProcessEvenWhenOlderRunIsSelected() async throws {
    let fixture = try await parallelDesktopFixture()
    try await withFixtureExecutables([fixture.codex, fixture.claude]) {
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let directory = fixture.root.appendingPathComponent("state")
        let locks = fixture.root.appendingPathComponent("locks")
        let manager = ParallelWorktreeManager(directory: directory, lockDirectory: locks)
        let group = try await manager.create(repository: fixture.project, codexGoal: "one", claudeGoal: "two")
        var task = AgentTask(workspace: group.codexPath, goal: "synthetic", provider: .codex)
        task.runs[0].state = .needsReview
        task.runs[0].sessionID = "synthetic-session"
        var latest = AgentRun(provider: .codex)
        latest.sessionID = task.runs[0].sessionID
        latest.state = .unknown
        latest.processID = ProcessInfo.processInfo.processIdentifier
        task.runs.append(latest)
        let store = AgentTaskStore(directory: directory.appendingPathComponent("sessions/\(group.id.uuidString.lowercased())/codex"))
        try await store.save([task])
        let model = ParallelWorkspaceModel(directory: directory, lockDirectory: locks)
        model.cliPaths = [.codex: fixture.codex.path, .claude: fixture.claude.path]
        await model.load()
        let child = try #require(model.model(for: .codex))
        child.selectedRunID = task.runs[0].id
        child.followUp = "continue"
        #expect(model.executionBlockReason(for: .codex)?.contains("이전 CLI") == true)
        #expect(model.executionBlockReason(for: .claude) == nil)
        await child.resumeSelected()
        #expect(child.tasks[0].runs.count == 2)
        #expect(child.errorMessage?.contains("이전 CLI") == true)
        #expect(!model.hasActiveRun)
    }
}

@Test @MainActor func parallelPreviousIntegrationReviewsRemainReadableAfterRebuildWithoutChangingEvidence() async throws {
    let fixture = try await parallelDesktopFixture()
    let exportForUI = ProcessInfo.processInfo.environment["PLOC_UI_EXPORT"] == "1"
    try await withFixtureExecutables([fixture.codex, fixture.claude]) {
        defer { if !exportForUI { try? FileManager.default.removeItem(at: fixture.root) } }
        let directory = fixture.root.appendingPathComponent("ParallelTasks")
        let locks = fixture.root.appendingPathComponent("locks")
        let manager = ParallelWorktreeManager(directory: directory, lockDirectory: locks)
        let group = try await manager.create(repository: fixture.project, codexGoal: "합성 코드 작업", claudeGoal: "합성 문서 작업")
        let sessions = directory.appendingPathComponent("sessions/\(group.id.uuidString.lowercased())")
        var sources: [ParallelWorktreeSource] = []
        for (provider, path, lane) in [(AgentProvider.codex, group.codexPath, "codex"), (.claude, group.claudePath, "claude")] {
            try Data("synthetic \(lane)".utf8).write(to: URL(fileURLWithPath: path).appendingPathComponent(lane + ".txt"))
            let snapshot = try await WorkspaceReview.capture(directory: URL(fileURLWithPath: path))
            var task = AgentTask(workspace: path, goal: "합성 작업", provider: provider)
            task.runs[0].state = .needsReview
            task.runs[0].output = "합성 \(lane) 결과"
            task.runs[0].after = snapshot
            try await AgentTaskStore(directory: sessions.appendingPathComponent(lane)).save([task])
            sources.append(ParallelWorktreeSource(taskID: task.id, runID: task.runs[0].id, provider: provider,
                response: task.runs[0].output, expectedFingerprint: snapshot.fingerprint))
        }
        let integrated = try await manager.integrate(groupID: group.id, sources: sources)
        let oldPath = try #require(integrated.integrationPath)
        let oldStorage = sessions.appendingPathComponent("reviews/" + URL(fileURLWithPath: oldPath).lastPathComponent)
        let oldFile = oldStorage.appendingPathComponent("tasks.json")
        var review = AgentTask(workspace: oldPath, goal: "재구성 전 합성 통합 검토", provider: .codex)
        review.runs[0].purpose = .review
        review.runs[0].state = .needsReview
        review.runs[0].output = "ARCHIVED_REVIEW: 재구성 전 응답입니다. 실제 모델 검토가 아닌 합성 화면 표본입니다."
        review.runs[0].assistantResponse = review.runs[0].output
        review.runs[0].after = try await WorkspaceReview.capture(directory: URL(fileURLWithPath: oldPath))
        try await AgentTaskStore(directory: oldStorage).save([review])
        let evidence = try Data(contentsOf: oldFile)
        let model = ParallelWorkspaceModel(directory: directory, lockDirectory: locks)
        await model.load()
        #expect(model.model(for: .integration)?.selectedRun?.id == review.runs[0].id)
        await model.rebuildIntegration()
        #expect(model.selectedGroup?.integrationPath != oldPath)
        #expect(model.model(for: .integration)?.tasks.isEmpty == true)
        let archive = try await model.loadPreviousIntegrationReviews(groupID: group.id, path: oldPath)
        #expect(archive.first?.runs.first?.id == review.runs[0].id)
        #expect(archive.first?.runs.first?.output.contains("ARCHIVED_REVIEW") == true)
        #expect(archive.first?.runs.first?.after?.fingerprint == review.runs[0].after?.fingerprint)
        #expect(try Data(contentsOf: oldFile) == evidence)
        #expect(!model.hasActiveRun)
        await #expect(throws: Error.self) { try await model.loadPreviousIntegrationReviews(groupID: group.id, path: group.codexPath) }
        var wrongSource = review
        wrongSource.runs[0].purpose = .implementation
        try await AgentTaskStore(directory: oldStorage).save([wrongSource])
        await #expect(throws: Error.self) { try await model.loadPreviousIntegrationReviews(groupID: group.id, path: oldPath) }
        try Data("corrupt".utf8).write(to: oldFile)
        await #expect(throws: Error.self) { try await model.loadPreviousIntegrationReviews(groupID: group.id, path: oldPath) }
        #expect(try String(contentsOf: oldFile, encoding: .utf8) == "corrupt")
        try FileManager.default.removeItem(at: oldFile)
        #expect(try await model.loadPreviousIntegrationReviews(groupID: group.id, path: oldPath).isEmpty)
        #expect(!FileManager.default.fileExists(atPath: oldFile.path))
        try evidence.write(to: oldFile)
        #expect(await model.prepareToQuit())
        #expect(try Data(contentsOf: oldFile) == evidence)
        if exportForUI { print("PLOC_UI_FIXTURE=" + fixture.root.path) }
    }
}

@Test @MainActor func parallelRestoredChildrenCannotFallbackToInstalledCLIs() async throws {
    let fixture = try await parallelDesktopFixture()
    defer { try? FileManager.default.removeItem(at: fixture.root) }
    try await withFixtureExecutables([fixture.codex, fixture.claude]) {
        _ = try await seedStoppedParallelGroup(fixture)
    }
    // A fresh model and fresh task-local scope have no executable grants or saved CLI paths.
    let restored = ParallelWorkspaceModel(directory: fixture.root.appendingPathComponent("state"), lockDirectory: fixture.root.appendingPathComponent("locks"))
    await restored.load()
    for lane in [ParallelLane.codex, .claude] {
        let child = try #require(restored.model(for: lane))
        #expect(child.cliPaths.isEmpty)
        await restored.retryLane(lane)
        #expect(child.errorMessage?.contains("테스트") == true)
        #expect(child.codex == nil && child.terminal == nil && !child.hasActiveRun)
        #expect(child.selectedRun?.processID == nil)
    }
    #expect(await restored.prepareToQuit())
}

@MainActor private func seedStoppedParallelGroup(_ fixture: (root: URL, project: URL, codex: URL, claude: URL)) async throws -> ParallelWorktreeGroup {
    let model = ParallelWorkspaceModel(directory: fixture.root.appendingPathComponent("state"), lockDirectory: fixture.root.appendingPathComponent("locks"))
    await model.load()
    model.repositoryPath = fixture.project.path; model.codexGoal = "one"; model.claudeGoal = "two"
    model.cliPaths = [.codex: fixture.codex.path, .claude: fixture.claude.path]
    do {
        await model.createAndStart()
        let group = try #require(model.selectedGroup)
        try await parallelDesktopWait { model.model(for: .codex)?.codex?.requests.isEmpty == false && model.model(for: .claude)?.terminal?.transcript.contains("CLAUDE_LANE") == true }
        #expect(await model.prepareToQuit())
        return group
    } catch { _ = await model.prepareToQuit(); throw error }
}

@MainActor private func parallelDesktopWait(_ condition: () -> Bool) async throws {
    let deadline = Date().addingTimeInterval(10)
    while !condition() {
        guard Date() < deadline else { throw AgentRuntimeError.message("parallel desktop test timeout") }
        try await Task.sleep(for: .milliseconds(20))
    }
}

private func parallelDesktopFixture() async throws -> (root: URL, project: URL, codex: URL, claude: URL) {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let project = root.appendingPathComponent("project")
    try FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)
    for args in [["init", "-q"], ["-c", "user.name=Ploc Test", "-c", "user.email=test@example.invalid", "-c", "core.hooksPath=/dev/null", "commit", "--allow-empty", "-qm", "fixture"]] {
        let result = try await BoundedCommand.run(executable: URL(fileURLWithPath: "/usr/bin/git"), arguments: args, directory: project)
        guard result.exitCode == 0 else { throw AgentRuntimeError.message(result.stderr) }
    }
    let codex = root.appendingPathComponent("codex")
    try Data(parallelCodexCLI.utf8).write(to: codex)
    let claude = root.appendingPathComponent("claude")
    try Data(#"""
    #!/usr/bin/python3
    import sys,json,time,pathlib
    if 'auth' in sys.argv:
     print(json.dumps({'loggedIn':True,'authMethod':'claude.ai','apiProvider':'firstParty'}));sys.exit(0)
    pathlib.Path('claude.txt').write_text('CLAUDE_ONLY')
    print('CLAUDE_LANE',flush=True)
    time.sleep(30)
    """#.utf8).write(to: claude)
    for path in [codex, claude] { try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: path.path) }
    return (root, project, codex, claude)
}

private let parallelCodexCLI = #"""
#!/usr/bin/python3
import json,sys,uuid,pathlib
def send(x): print(json.dumps(x),flush=True)
for line in sys.stdin:
 m=json.loads(line); method=m.get('method'); ident=m.get('id'); p=m.get('params',{})
 if method=='initialize': send({'id':ident,'result':{}})
 elif method=='account/read': send({'id':ident,'result':{'account':{'type':'chatgpt'}}})
 elif method=='config/read': send({'id':ident,'result':{'config':{'features':{'apps':False,'hooks':False,'plugins':False,'enable_mcp_apps':False},'mcp_servers':{}}}})
 elif method=='mcpServerStatus/list': send({'id':ident,'result':{'data':[]}})
 elif method in ('thread/start','thread/resume'):
  thread=p.get('threadId','owned-'+str(uuid.uuid4())); reviewing=p.get('sandbox')=='read-only'
  send({'id':ident,'result':{'thread':{'id':thread},'sandbox':{'type':'readOnly' if reviewing else 'workspaceWrite'},'approvalPolicy':p.get('approvalPolicy')}})
 elif method=='turn/start':
  send({'method':'turn/started','params':{'threadId':thread,'turn':{'id':'turn'}}})
  send({'id':ident,'result':{'turn':{'id':'turn'}}})
  if reviewing:
   send({'method':'item/agentMessage/delta','params':{'threadId':thread,'turnId':'turn','delta':'READ_ONLY_REVIEW'}})
   send({'method':'turn/completed','params':{'threadId':thread,'turn':{'id':'turn','status':'completed'}}})
  else:
   pathlib.Path('codex.txt').write_text('CODEX_ONLY')
   send({'method':'item/agentMessage/delta','params':{'threadId':thread,'turnId':'turn','delta':'CODEX_LANE\nPLOC_LESSON: Codex only\nPLOC_WHEN: lane scope\nPLOC_WHY: synthetic evidence\nPLOC_END'}})
   send({'id':77,'method':'item/commandExecution/requestApproval','params':{'threadId':thread,'turnId':'turn','itemId':'owned','command':'printf lane','cwd':str(pathlib.Path.cwd()),'reason':'test'}})
 elif method=='turn/interrupt':
  send({'method':'turn/completed','params':{'threadId':thread,'turn':{'id':'turn','status':'interrupted'}}})
  send({'id':ident,'result':{}})
"""#
