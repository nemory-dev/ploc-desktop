import Foundation
import Testing
@testable import PlocCore

let lessonOutput = """
검토 결과입니다. 테스트 실행 여부는 별도 확인하세요.
PLOC_LESSON: SQLite 연결을 바꾸기 전에 rollback 경로를 확인한다
PLOC_WHEN: SQLite migration 작업에서
PLOC_WHY: 실패 중 기존 데이터 보존이 필요했기 때문이다
PLOC_END
"""

func experienceTask(workspace: String = "/synthetic", output: String = lessonOutput) -> AgentTask {
    var task = AgentTask(workspace: workspace, goal: "SQLite migration 개선", provider: .codex)
    task.runs[0].state = .needsReview; task.runs[0].sessionID = "synthetic"
    task.runs[0].output = output
    task.runs[0].assistantResponse = output
    task.runs[0].after = WorkspaceReview(capturedAt: Date(), rootPath: workspace, revision: "HEAD", status: "", diff: "", truncated: false)
    return task
}

@Test func experiencePreparesUnconfirmedDraftWithImmutableEvidenceAndNeverOverwritesChoice() throws {
    var task = experienceTask()
    ExperienceLearning.prepare(task: &task, runID: task.runs[0].id)
    var draft = try #require(task.experiences?.first)
    #expect(draft.state == .draft)
    #expect(draft.judgment.contains("rollback"))
    #expect(draft.evidence.outputHash == AgentHandoff.hash(lessonOutput))
    #expect(draft.evidence.runID == task.runs[0].id)
    try draft.confirm(judgment: "수정한 판단", condition: "migration일 때", reason: "사용자가 확인한 이유", source: task.runs[0])
    task.experiences = [draft]
    ExperienceLearning.prepare(task: &task, runID: task.runs[0].id)
    #expect(task.experiences?.count == 1)
    #expect(task.experiences?.first?.judgment == "수정한 판단")
    #expect(task.experiences?.first?.state == .confirmed)
    #expect(task.experiences?.first?.revision == 1)
    task.experiences?[0].dismiss()
    ExperienceLearning.prepare(task: &task, runID: task.runs[0].id)
    #expect(task.experiences?.first?.state == .dismissed)
}

@Test func experienceDoesNotInventJudgmentOrPromoteUncertainOutputs() throws {
    for output in ["ordinary response", "PLOC_LESSON: not finished", String(repeating: "x", count: 600) + "\nPLOC_END"] {
        var task = experienceTask(output: output)
        ExperienceLearning.prepare(task: &task, runID: task.runs[0].id)
        let draft = try #require(task.experiences?.first)
        #expect(draft.judgment.isEmpty)
        #expect(draft.state == .draft)
    }
    for state in [AgentRunState.running, .unknown, .failed] {
        var task = experienceTask(); task.runs[0].state = state
        ExperienceLearning.prepare(task: &task, runID: task.runs[0].id)
        #expect(task.experiences?.isEmpty != false)
    }
    var task = experienceTask(); ExperienceLearning.prepare(task: &task, runID: task.runs[0].id)
    var draft = try #require(task.experiences?.first)
    #expect(throws: Error.self) { try draft.confirm(judgment: "", condition: "condition", reason: "", source: task.runs[0]) }
    #expect(throws: Error.self) { try draft.confirm(judgment: String(repeating: "한", count: 513), condition: "condition", reason: "", source: task.runs[0]) }
    task.runs[0].output = "changed"
    #expect(throws: Error.self) { try draft.confirm(judgment: "judgment", condition: "condition", reason: "", source: task.runs[0]) }
}

@Test func experienceReuseRespectsConfirmationProjectRelevanceExclusionAndSnapshots() throws {
    var source = experienceTask()
    ExperienceLearning.prepare(task: &source, runID: source.runs[0].id)
    #expect(ExperienceReuse.candidates(tasks: [source], workspace: "/synthetic", goal: "SQLite migration").isEmpty)
    try source.experiences?[0].confirm(judgment: "SQLite rollback 검증", condition: "migration 작업", reason: "데이터 보존", source: source.runs[0])
    #expect(ExperienceReuse.candidates(tasks: [source], workspace: "/other", goal: "SQLite migration").isEmpty)
    #expect(ExperienceReuse.candidates(tasks: [source], workspace: "/synthetic", goal: "새 아이콘 그리기").isEmpty)
    let matches = ExperienceReuse.candidates(tasks: [source], workspace: "/synthetic", goal: "SQLite migration 개선")
    #expect(matches.count == 1)
    #expect(matches[0].matchedTerms.contains("sqlite"))
    let excluded = try ExperienceReuse.packet(candidates: matches, excluding: [matches[0].id])
    #expect(excluded.uses.isEmpty)
    let packet = try ExperienceReuse.packet(candidates: matches, excluding: [])
    #expect(packet.uses.count == 1)
    #expect(packet.prompt.contains("현재 지시"))
    #expect(packet.prompt.contains("SQLite rollback 검증"))
    source.experiences?[0].dismiss()
    #expect(ExperienceReuse.candidates(tasks: [source], workspace: "/synthetic", goal: "SQLite migration").isEmpty)
    #expect(packet.uses[0].judgment == "SQLite rollback 검증")
    #expect(packet.uses[0].revision == 1)
    #expect(packet.prompt.utf8.count <= 8192)
}

@Test func experienceOptionalFieldsKeepLegacyTaskJSONAndStoreFeedback() throws {
    let task = AgentTask(workspace: "/synthetic", goal: "legacy", provider: .codex)
    let restored = try JSONDecoder().decode(AgentTask.self, from: JSONEncoder().encode(task))
    #expect(restored.experiences == nil)
    #expect(restored.runs[0].experienceContext == nil)
}

@Test func experienceReviewUserConstraintsSurviveTheNextFix() throws {
    var task = experienceTask()
    let snapshot = try #require(task.runs[0].after)
    var review = try AgentHandoff.review(task: task, source: task.runs[0], current: snapshot)
    review.state = .interrupted; review.output = "reviewed"; review.after = snapshot; review.userConfirmedReview = true
    task.runs.append(review)
    var continued = AgentRun(provider: review.provider)
    continued.purpose = .review; continued.sessionID = review.sessionID; continued.state = .interrupted
    continued.output = "reviewed again"; continued.after = snapshot; continued.userConfirmedReview = true
    continued.context = try AgentHandoff.continuation(task: task, source: review, current: snapshot, request: "auth 파일은 변경하지 마세요\n" + String(repeating: "상세 설명 ", count: 800))
    task.runs.append(continued)
    let fix = try AgentHandoff.fix(task: task, review: continued, current: snapshot, feedback: "fix only migration")
    #expect(fix.context?.prompt.contains("auth 파일은 변경하지 마세요") == true)
}

@Test func experienceExtractsOnlyTheLastCandidateBlock() throws {
    var task = experienceTask(output: lessonOutput + "\n" + lessonOutput.replacingOccurrences(of: "rollback", with: "transaction"))
    ExperienceLearning.prepare(task: &task, runID: task.runs[0].id)
    #expect(task.experiences?.first?.judgment.contains("transaction") == true)
    #expect(task.experiences?.first?.reason.contains("PLOC_") == false)
}

@Test func experienceNeverExtractsToolOutputAndRequiresFinalCompleteAssistantBlock() throws {
    var task = experienceTask()
    task.runs[0].assistantResponse = "명령 출력에 예문만 있었습니다."
    ExperienceLearning.prepare(task: &task, runID: task.runs[0].id)
    #expect(task.experiences?.first?.judgment.isEmpty == true)
    var after = experienceTask()
    after.runs[0].assistantResponse = lessonOutput + "그 뒤에 다른 응답이 있습니다."
    ExperienceLearning.prepare(task: &after, runID: after.runs[0].id)
    #expect(after.experiences?.first?.judgment.isEmpty == true)
}

@Test func experienceRevisionPreservesUsedSnapshotAndLimitsWithoutCuttingUserConditions() throws {
    var task = experienceTask()
    ExperienceLearning.prepare(task: &task, runID: task.runs[0].id)
    try task.experiences?[0].confirm(judgment: "SQLite rollback", condition: "migration", reason: "old reason", source: task.runs[0])
    let packet = try ExperienceReuse.packet(candidates: ExperienceReuse.candidates(tasks: [task], workspace: "/synthetic", goal: "SQLite migration"), excluding: [])
    try task.experiences?[0].confirm(judgment: "SQLite transaction", condition: "migration", reason: "new reason", source: task.runs[0])
    #expect(task.experiences?.first?.revision == 2)
    #expect(packet.uses.first?.revision == 1)
    #expect(packet.uses.first?.reason == "old reason")
    let snapshot = try #require(task.runs[0].after)
    var long = AgentTask(workspace: "/synthetic", goal: String(repeating: "a", count: 16_385) + " do not edit auth", provider: .codex)
    long.runs[0].state = .needsReview; long.runs[0].sessionID = "source"; long.runs[0].output = "response"
    #expect(throws: Error.self) { try AgentHandoff.review(task: long, source: long.runs[0], current: snapshot) }
    let many = try (0..<5).map { index -> AgentTask in
        var copy = experienceTask()
        ExperienceLearning.prepare(task: &copy, runID: copy.runs[0].id)
        try copy.experiences?[0].confirm(judgment: "SQLite rollback \(index)", condition: "migration", reason: "reason", source: copy.runs[0])
        return copy
    }
    #expect(try ExperienceReuse.packet(candidates: ExperienceReuse.candidates(tasks: many, workspace: "/synthetic", goal: "SQLite migration"), excluding: []).uses.count <= 3)
}
