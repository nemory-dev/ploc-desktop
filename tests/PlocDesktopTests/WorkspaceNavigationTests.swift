import Foundation
import PlocCore
import Testing
@testable import PlocDesktop

@Test @MainActor func WorkspaceNavigationCorrectingFolderClearsOnlyItsOwnFailure() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let repo = root.appendingPathComponent("repo")
    try FileManager.default.createDirectory(at: repo, withIntermediateDirectories: true)
    _ = try await BoundedCommand.run(executable: URL(fileURLWithPath: "/usr/bin/git"), arguments: ["init", "-q"], directory: repo)
    let model = AgentWorkspaceModel(directory: root.appendingPathComponent("state"), lockDirectory: root.appendingPathComponent("locks"))
    await model.load()
    model.goal = "작성한 목표 유지"
    #expect(model.draftFolderHint?.contains("선택") == true && !model.canStartDraft)
    model.workspacePath = "relative"
    #expect(model.draftFolderHint?.contains("전체 경로") == true)
    model.workspacePath = root.appendingPathComponent("missing").path
    await model.startNewTask()
    #expect(model.errorMessage != nil && model.workspaceBannerError == nil && model.canRetryFolderCheck)
    model.workspacePath = repo.path
    await model.refreshExperienceSuggestions()
    #expect(model.errorMessage == nil && model.draftFolderHint == nil)
    #expect(model.goal == "작성한 목표 유지" && model.tasks.isEmpty)

    try FileManager.default.createDirectory(at: model.recordFileURL, withIntermediateDirectories: true)
    await model.saveReportingError()
    let failure = try #require(model.errorMessage)
    model.workspacePath = root.path
    await model.refreshExperienceSuggestions()
    #expect(model.storageIssue == .write && model.workspaceBannerError == failure)
    #expect(!model.canStart)
}

@Test @MainActor func WorkspaceNavigationMissingCLINeverCreatesTask() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let repo = root.appendingPathComponent("repo")
    try FileManager.default.createDirectory(at: repo, withIntermediateDirectories: true)
    _ = try await BoundedCommand.run(executable: URL(fileURLWithPath: "/usr/bin/git"), arguments: ["init", "-q"], directory: repo)
    let cli = root.appendingPathComponent("codex")
    let storage = root.appendingPathComponent("state")
    let model = AgentWorkspaceModel(directory: storage, lockDirectory: root.appendingPathComponent("locks"))
    await model.load()
    model.goal = "목표 보존"
    model.workspacePath = repo.path
    await model.refreshExperienceSuggestions()
    try await withFixtureExecutables([cli]) {
        model.cliPaths[.codex] = cli.path
        #expect(!model.canStartDraft)
        try Data(handoffCodex.utf8).write(to: cli)
        model.refreshDraftCLI()
        #expect(model.draftCLIPath == nil && !model.canStartDraft)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: cli.path)
        model.refreshDraftCLI()
        #expect(model.canStartDraft)
        model.provider = .claude
        #expect(!model.canStartDraft && model.draftCLIPath == nil)
        model.provider = .codex
        #expect(model.canStartDraft)
        try FileManager.default.moveItem(at: cli, to: root.appendingPathComponent("moved"))
        await model.startNewTask()
        #expect(model.errorMessage != nil && model.draftCLIPath == nil && !model.canStartDraft)
        #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("codex.calls").path))
    }
    #expect(model.tasks.isEmpty && !model.hasActiveRun && model.selectedTaskID == nil)
    #expect(try await AgentTaskStore(directory: storage).load().isEmpty)
    #expect(model.goal == "목표 보존")
}

@Test @MainActor func WorkspaceNavigationRetryChecksGitAndPermissionsWithoutLosingGoal() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let project = root.appendingPathComponent("repo")
    try FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)
    let model = AgentWorkspaceModel(directory: root.appendingPathComponent("state"), lockDirectory: root.appendingPathComponent("locks"))
    await model.load()
    model.goal = "다시 확인"
    model.workspacePath = project.path
    await model.refreshExperienceSuggestions()
    #expect(model.draftFolderHint?.contains("Git 저장소") == true && model.canRetryFolderCheck)
    _ = try await BoundedCommand.run(executable: URL(fileURLWithPath: "/usr/bin/git"), arguments: ["init", "-q"], directory: project)
    try FileManager.default.setAttributes([.posixPermissions: 0o100], ofItemAtPath: project.path)
    defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: project.path) }
    await model.refreshExperienceSuggestions()
    #expect(model.draftFolderHint?.contains("권한") == true && !model.canStartDraft)
    await model.startNewTask()
    #expect(model.tasks.isEmpty && model.canRetryFolderCheck)
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: project.path)
    await model.refreshExperienceSuggestions()
    #expect(model.draftFolderHint == nil && model.errorMessage == nil && !model.canRetryFolderCheck)
    #expect(model.tasks.isEmpty && model.goal == "다시 확인")
}

@Test func WorkspaceNavigationDistinguishesOnlyCollidingProjectNames() {
    let spring = "/synthetic/봄/공통/안내서", autumn = "/synthetic/가을/공통/안내서"
    let labels = TaskProjectLabels.make([spring, autumn, spring, "/synthetic/기타", "/안내서", "/다른/안내서"])
    #expect(labels[spring] == "봄/공통/안내서")
    #expect(labels[autumn] == "가을/공통/안내서")
    #expect(labels["/synthetic/기타"] == "기타")
    #expect(labels["/안내서"] == "/안내서")
    #expect(labels["/다른/안내서"] == "다른/안내서")
    #expect(TaskProjectLabels.make([spring, spring])[spring] == "안내서")
}

@Test(arguments: [true, false]) @MainActor
func WorkspaceNavigationRequiresChoiceBeforeStartingInAnotherProject(useViewed: Bool) async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let storage = root.appendingPathComponent("state")
    let tasks = try ["가을", "봄"].map { season in
        let project = root.appendingPathComponent("\(season)/안내서")
        try FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)
        return AgentTask(workspace: project.path, goal: "같은 요청", provider: .codex)
    }
    try await AgentTaskStore(directory: storage).save(tasks)
    let model = AgentWorkspaceModel(directory: storage, lockDirectory: root.appendingPathComponent("locks"))
    await model.load()
    #expect(model.selectedTaskID == tasks[0].id)
    model.selectedTaskID = tasks[1].id
    model.beginNewTask()
    model.goal = "보존할 새 목표"
    model.provider = .claude
    var captures = 0
    model.workspaceValidator = { _ in
        captures += 1
        throw AgentRuntimeError.message("프로젝트 확인 전 실행 준비")
    }
    await model.startNewTask()
    #expect(captures == 0)
    #expect(model.tasks.count == 2 && model.workspacePath == tasks[0].workspace)
    #expect(model.goal == "보존할 새 목표" && model.provider == .claude)
    let choice = try #require(model.newTaskProjectChoice)
    #expect(choice.draft == tasks[0].workspace && choice.viewed == tasks[1].workspace)
    model.chooseNewTaskProject(choice, useViewed: useViewed)
    #expect(model.newTaskProjectChoice == nil)
    #expect(model.workspacePath == tasks[useViewed ? 1 : 0].workspace)
    #expect(model.goal == "보존할 새 목표" && model.provider == .claude)
    #expect(captures == 0)
    await model.startNewTask()
    #expect(captures == 1 && model.tasks.count == 2)
    #expect(model.goal == "보존할 새 목표" && model.provider == .claude)
}

@Test @MainActor func WorkspaceNavigationManualFolderWinsOverStaleChoiceAndExperienceReturn() async throws {
    let fixture = try await navigationFixture()
    defer { try? FileManager.default.removeItem(at: fixture.root) }
    let model = fixture.model
    model.workspacePath = "/synthetic/other"
    model.beginNewTask()
    let original = try #require(model.newTaskProjectChoice)
    model.goal = "다른 폴더 선택"
    model.openExperienceSource(fixture.use)
    model.returnFromExperienceSource()
    #expect(model.newTaskProjectChoice == original)
    model.workspacePath = "/synthetic/manual"
    model.chooseNewTaskProject(original, useViewed: true)
    #expect(model.newTaskProjectChoice == nil)
    #expect(model.workspacePath == "/synthetic/manual" && model.goal == "다른 폴더 선택")
    model.workspacePath = original.draft
    #expect(model.newTaskProjectChoice == original)
    model.workspacePath = original.viewed + "/"
    #expect(model.newTaskProjectChoice == nil)
}

@Test @MainActor func WorkspaceNavigationChecksDisplayedGitRootBeforeLaunchAndRecoversAfterMove() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let project = root.appendingPathComponent("봄/안내서"), child = project.appendingPathComponent("하위")
    let alias = root.appendingPathComponent("별칭")
    try FileManager.default.createDirectory(at: child, withIntermediateDirectories: true)
    try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: project)
    _ = try await BoundedCommand.run(executable: URL(fileURLWithPath: "/usr/bin/git"), arguments: ["init", "-q"], directory: project)
    let storage = root.appendingPathComponent("state")
    let task = AgentTask(workspace: project.path, goal: "같은 저장소", provider: .codex)
    try await AgentTaskStore(directory: storage).save([task])
    let model = AgentWorkspaceModel(directory: storage, lockDirectory: root.appendingPathComponent("locks"))
    await model.load()
    model.workspacePath = alias.path
    model.selectedTaskID = nil
    #expect(model.newTaskProjectChoice == nil)
    model.workspacePath = child.path
    model.goal = "이동 후에도 유지"
    let displayed = try #require(model.draftProjectPath)
    // The button still represents the child directory when the asynchronous lookup completes.
    await model.refreshExperienceSuggestions()
    #expect(model.draftProjectPath == RuntimePath.canonical(project))
    try #require(displayed != model.draftProjectPath)
    model.cliPaths[.codex] = root.appendingPathComponent("unused-cli").path
    await model.startNewTask(displayedProjectPath: displayed)
    #expect(model.errorMessage?.contains("실제 Git 프로젝트") == true)
    #expect(model.canStart && model.goal == "이동 후에도 유지" && model.tasks.count == 1)
    let resolved = try #require(model.draftProjectPath)
    try FileManager.default.moveItem(at: project, to: root.appendingPathComponent("이동됨"))
    await model.startNewTask(displayedProjectPath: resolved)
    #expect(model.errorMessage?.contains("존재하는 Git 프로젝트") == true)
    #expect(model.canStart && model.goal == "이동 후에도 유지" && model.tasks.count == 1)
    #expect(try await AgentTaskStore(directory: storage).load().count == 1)
}

@Test @MainActor func WorkspaceNavigationReturnsToNewInputWithoutChangingExperienceConsent() async throws {
    let fixture = try await navigationFixture()
    defer { try? FileManager.default.removeItem(at: fixture.root) }
    let model = fixture.model
    model.selectedTaskID = nil
    model.selectedRunID = nil
    model.workspacePath = "/synthetic/input"
    model.goal = "SQLite migration draft"
    model.provider = .claude
    model.excludedExperienceIDs = [fixture.use.id]

    model.openExperienceSource(fixture.use)
    #expect(model.selectedTaskID == fixture.use.sourceTaskID)
    #expect(model.showExperience)
    #expect(model.experienceReturnTitle == "입력으로 돌아가기")
    model.returnFromExperienceSource()

    #expect(model.selectedTaskID == nil)
    #expect(model.selectedRunID == nil)
    #expect(model.workspacePath == "/synthetic/input")
    #expect(model.goal == "SQLite migration draft")
    #expect(model.provider == .claude)
    #expect(model.excludedExperienceIDs == [fixture.use.id])
    #expect(model.experienceReturnTitle == nil)
    #expect(!model.showExperience)
}

@Test @MainActor func WorkspaceNavigationReturnsToExactPreviousRunAndDefaultsToGit() async throws {
    let fixture = try await navigationFixture()
    defer { try? FileManager.default.removeItem(at: fixture.root) }
    let model = fixture.model
    let destination = try #require(model.tasks.first(where: { $0.id != fixture.use.sourceTaskID }))
    model.selectedTaskID = destination.id
    model.selectedRunID = destination.runs.first?.id

    model.openExperienceSource(fixture.use)
    #expect(model.showExperience)
    #expect(model.experienceReturnTitle == "이전 작업으로 돌아가기")
    model.returnFromExperienceSource()
    #expect(model.selectedTaskID == destination.id)
    #expect(model.selectedRunID == destination.runs.first?.id)
    #expect(!model.showExperience)

    model.showExperience = true
    model.selectedRunID = destination.runs.last?.id
    #expect(!model.showExperience)
    model.showExperience = true
    model.selectedTaskID = fixture.use.sourceTaskID
    #expect(!model.showExperience)
}

@Test @MainActor func WorkspaceNavigationNewTaskClearsGoalAndConsentButKeepsProjectAndProvider() async throws {
    let fixture = try await navigationFixture()
    defer { try? FileManager.default.removeItem(at: fixture.root) }
    let model = fixture.model
    model.workspacePath = "/synthetic/input"
    model.goal = "previous goal"
    model.provider = .claude
    model.excludedExperienceIDs = [fixture.use.id]
    model.openExperienceSource(fixture.use)

    model.beginNewTask()

    #expect(model.selectedTaskID == nil)
    #expect(model.selectedRunID == nil)
    #expect(model.goal.isEmpty)
    #expect(model.excludedExperienceIDs.isEmpty)
    #expect(model.workspacePath == "/synthetic/input")
    #expect(model.provider == .claude)
    #expect(model.experienceReturnTitle == nil)
    #expect(!model.showExperience)
    #expect(try await AgentTaskStore(directory: fixture.root.appendingPathComponent("state")).load().count == 2)
}

@Test @MainActor func WorkspaceNavigationSourceReturnPreservesPendingFollowUpAndSelectedReview() async throws {
    let fixture = try await navigationFixture()
    defer { try? FileManager.default.removeItem(at: fixture.root) }
    let model = fixture.model
    let destination = try #require(model.tasks.first(where: { $0.id != fixture.use.sourceTaskID }))
    model.selectedTaskID = destination.id
    model.selectedRunID = destination.runs.first?.id
    model.followUp = "검증 결과만 다시 확인"
    model.reviewFeedback = "P2 입력 보존 문제만 수정"
    model.reviewResponseConfirmed = true

    model.openExperienceSource(fixture.use)
    #expect(model.followUp.isEmpty)
    #expect(model.reviewFeedback.isEmpty)
    #expect(!model.reviewResponseConfirmed)
    model.followUp = "출처의 다른 요청"
    model.reviewFeedback = "출처의 다른 검토"
    model.reviewResponseConfirmed = false
    model.returnFromExperienceSource()

    #expect(model.selectedTaskID == destination.id)
    #expect(model.selectedRunID == destination.runs.first?.id)
    #expect(model.followUp == "검증 결과만 다시 확인")
    #expect(model.reviewFeedback == "P2 입력 보존 문제만 수정")
    #expect(model.reviewResponseConfirmed)
}

@Test @MainActor func WorkspaceNavigationOrdinarySelectionSynchronouslyClearsRunSpecificInput() async throws {
    let fixture = try await navigationFixture()
    defer { try? FileManager.default.removeItem(at: fixture.root) }
    let model = fixture.model
    let destination = try #require(model.tasks.first(where: { $0.id != fixture.use.sourceTaskID }))
    model.selectedTaskID = destination.id
    model.selectedRunID = destination.runs.first?.id
    model.followUp = "first run request"
    model.reviewFeedback = "first run selected review"
    model.reviewResponseConfirmed = true

    model.selectedRunID = destination.runs.last?.id
    #expect(model.followUp.isEmpty)
    #expect(model.reviewFeedback.isEmpty)
    #expect(!model.reviewResponseConfirmed)
    model.followUp = "second run request"
    model.reviewFeedback = "second run selected review"
    model.reviewResponseConfirmed = true

    model.selectedTaskID = fixture.use.sourceTaskID
    #expect(model.selectedRunID == nil)
    #expect(model.followUp.isEmpty)
    #expect(model.reviewFeedback.isEmpty)
    #expect(!model.reviewResponseConfirmed)
}

@Test(arguments: ["/synthetic/recent-project", ""]) @MainActor
func WorkspaceNavigationLoadedProjectRemainsSelectedForNewTask(workspace: String) async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let storage = root.appendingPathComponent("state")
    let tasks = workspace.isEmpty ? [] : [AgentTask(workspace: workspace, goal: "saved task", provider: .claude)]
    try await AgentTaskStore(directory: storage).save(tasks)
    let model = AgentWorkspaceModel(directory: storage, lockDirectory: root.appendingPathComponent("locks"))

    await model.load()
    #expect(model.workspacePath == workspace)
    #expect(model.canStart)
    #expect(!model.hasActiveRun)
    #expect(model.terminal == nil)
    model.beginNewTask()

    #expect(model.selectedTaskID == nil)
    #expect(model.goal.isEmpty)
    #expect(model.workspacePath == workspace)
    #expect(model.canStart)
    #expect(model.newTaskProjectChoice == nil)
}

@MainActor private func navigationFixture() async throws -> (root: URL, model: AgentWorkspaceModel, use: ExperienceUse) {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    var source = AgentTask(workspace: "/synthetic", goal: "SQLite migration", provider: .codex)
    source.runs[0].state = .needsReview
    source.runs[0].output = "saved output"
    source.runs[0].assistantResponse = "PLOC_LESSON: SQLite rollback\nPLOC_WHEN: SQLite migration\nPLOC_WHY: preserve data\nPLOC_END"
    ExperienceLearning.prepare(task: &source, runID: source.runs[0].id)
    try source.experiences?[0].confirm(judgment: "SQLite rollback", condition: "SQLite migration", reason: "preserve data", source: source.runs[0])
    let use = try #require(ExperienceReuse.candidates(tasks: [source], workspace: "/synthetic", goal: "SQLite").first?.use)
    var destination = AgentTask(workspace: "/synthetic", goal: "next SQLite task", provider: .codex)
    destination.runs[0].state = .needsReview
    var secondRun = AgentRun(provider: .codex)
    secondRun.state = .needsReview
    destination.runs.append(secondRun)
    let storage = root.appendingPathComponent("state")
    try await AgentTaskStore(directory: storage).save([destination, source])
    let model = AgentWorkspaceModel(directory: storage, lockDirectory: root.appendingPathComponent("locks"))
    await model.load()
    return (root, model, use)
}
