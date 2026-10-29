import AppKit
import Foundation
import PlocCore
import Testing
@testable import PlocDesktop

@Test @MainActor func workspaceAutomaticallyDraftsConfirmsReusesExcludesAndRestoresExperience() async throws {
    _ = NSApplication.shared
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let project = root.appendingPathComponent("project")
    try FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    _ = try await BoundedCommand.run(executable: URL(fileURLWithPath: "/usr/bin/git"), arguments: ["init", "-q"], directory: project)
    let response = "PLOC_LESSON: SQLite rollback 검증\nPLOC_WHEN: SQLite migration 작업\nPLOC_WHY: 기존 데이터 보존\nPLOC_END\n"
    let literal = String(decoding: try JSONEncoder().encode(response), as: UTF8.self)
    let script = handoffCodex.replacingOccurrences(of: "'delta':'CODEX_EVIDENCE'", with: "'delta':" + literal)
    let cli = root.appendingPathComponent("codex")
    try Data(script.utf8).write(to: cli)
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: cli.path)
    try await withFixtureExecutables([cli]) {
        let model = AgentWorkspaceModel(directory: root.appendingPathComponent("state"), lockDirectory: root.appendingPathComponent("locks"))
        await model.load(); model.cliPaths[.codex] = cli.path; model.workspacePath = project.path
        model.goal = "SQLite migration 개선"
        await model.startNewTask()
        try await experienceWait { !model.hasActiveRun }
        let sourceTaskID = try #require(model.selectedTask?.id)
        let draft = try #require(model.selectedTask?.experiences?.first)
        #expect(draft.judgment == "SQLite rollback 검증")
        #expect(draft.state == .draft)
        await model.confirmExperience(id: draft.id, judgment: draft.judgment, condition: draft.condition, reason: draft.reason)
        #expect(model.errorMessage == nil)
        #expect(model.selectedTask?.experiences?.first?.state == .confirmed)

        model.selectedTaskID = nil; model.goal = "다음 SQLite migration"
        #expect(model.experienceCandidates.count == 1)
        await model.startNewTask()
        try await experienceWait { !model.hasActiveRun }
        let run = try #require(model.selectedRun)
        let packet = try #require(run.experienceContext)
        #expect(packet.uses.first?.sourceTaskID == sourceTaskID)
        #expect(packet.prompt.contains("SQLite rollback 검증"))
        let task = try #require(model.selectedTask)
        let review = try AgentHandoff.review(task: task, source: run, current: try #require(run.after))
        #expect(review.context?.prompt.contains("SQLite rollback 검증") == true)
        await model.recordExperienceFeedback(runID: run.id, experienceID: draft.id, feedback: .notApplicable)
        #expect(model.selectedRun?.experienceContext?.uses.first?.feedback == .notApplicable)
        let adjusted = try #require(model.selectedTask)
        let nextReview = try AgentHandoff.review(task: adjusted, source: try #require(model.selectedRun), current: try #require(run.after))
        #expect(try ExperienceReuse.followUpPrompt(model.selectedRun?.experienceContext).contains("SQLite rollback 검증") == false)
        #expect(nextReview.context?.prompt.contains("제외한 판단") == true)

        model.selectedTaskID = nil; model.excludedExperienceIDs = [draft.id]
        await model.startNewTask()
        try await experienceWait { !model.hasActiveRun }
        #expect(model.selectedRun?.experienceContext?.uses.isEmpty == true)
        let subfolder = project.appendingPathComponent("Sources")
        try FileManager.default.createDirectory(at: subfolder, withIntermediateDirectories: true)
        model.selectedTaskID = nil; model.workspacePath = subfolder.path; model.excludedExperienceIDs = []
        #expect(model.experienceCandidates.isEmpty)
        await model.startNewTask()
        try await experienceWait { !model.hasActiveRun }
        #expect(model.selectedRun?.experienceContext?.uses.isEmpty == true)
        model.selectedTaskID = nil; model.workspacePath = subfolder.path
        await model.refreshExperienceSuggestions()
        #expect(model.experienceCandidates.count == 1)
        #expect(await model.prepareToQuit())
        let tasks = try await AgentTaskStore(directory: root.appendingPathComponent("state")).load()
        #expect(tasks.first(where: { $0.id == sourceTaskID })?.experiences?.first?.state == .confirmed)
        #expect(tasks.flatMap(\.runs).contains { $0.experienceContext?.uses.first?.feedback == .notApplicable })
    }
}

@Test @MainActor func experienceConfirmationStorageFailureKeepsDraftAndBlocksNewRuns() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let storage = root.appendingPathComponent("state")
    defer { try? FileManager.default.removeItem(at: root) }
    var task = AgentTask(workspace: "/synthetic", goal: "SQLite", provider: .codex)
    task.runs[0].state = .needsReview; task.runs[0].output = "source"
    ExperienceLearning.prepare(task: &task, runID: task.runs[0].id)
    try await AgentTaskStore(directory: storage).save([task])
    let model = AgentWorkspaceModel(directory: storage, lockDirectory: root.appendingPathComponent("locks"))
    await model.load()
    try FileManager.default.moveItem(at: storage, to: root.appendingPathComponent("preserved"))
    try Data("blocked".utf8).write(to: storage)
    await model.confirmExperience(id: try #require(task.experiences?.first?.id), judgment: "SQLite rollback", condition: "migration", reason: "")
    #expect(model.selectedTask?.experiences?.first?.state == .draft)
    #expect(!model.canStart)
    #expect(model.errorMessage != nil)
}

@MainActor private func experienceWait(_ condition: () -> Bool) async throws {
    let end = Date().addingTimeInterval(6)
    while !condition() {
        guard Date() < end else { throw AgentRuntimeError.message("experience test timeout") }
        try await Task.sleep(for: .milliseconds(20))
    }
}
