import Foundation
import PlocCore
import Testing
@testable import PlocDesktop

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
