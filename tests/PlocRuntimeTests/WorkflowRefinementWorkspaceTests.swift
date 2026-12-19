import Foundation
import PlocCore
import Testing
@testable import PlocRuntime

struct WorkflowRefinementWorkspaceTests {
    @Test func workflowRefinementWorkspaceRestoresSelectionAndRerunsReview() async throws {
        let f = try await PlanningWorkspaceFixture.make(reviewStep: true); defer { f.git.remove() }
        try await f.grant {
            try await CommandExecutionPolicy.$allowedTestExecutables.withValue(CommandExecutionPolicy.allowedTestExecutables.union([f.project.implementation.executable.path])) {
                var workspace = try await Self.open(f)
                do {
                    let head = try await f.git.git(["rev-parse", "HEAD"])
                    let index = try Data(contentsOf: f.git.repo.appendingPathComponent(".git/index"))
                    let id = try await workspace.createWorkflow(projectID: f.project.id, goal: "선택한 산출물 보완과 새 검토")
                    try await workspace.generatePlan(id, revision: 0)
                    let approval = try await workspace.planApproval(id, dispositions: [])
                    try await workspace.approvePlan(approval)
                    try await Self.wait(workspace, commandCount: 2)
                    let detail = try await workspace.inspect(id)
                    let review = try #require(detail.reviews.first?.request)
                    try await workspace.decide(review, id: UUID(), action: .requestChanges, dispositions: [], reason: "선택한 산출물 보완 필요")
                    let preview = try await workspace.changes(review.dispatch)
                    let artifact = try #require(detail.workflow.execution?.results.first?.artifact)
                    try await workspace.refineChanges(preview, artifactID: artifact.id, instruction: "이전 파일을 입력으로 보완")
                    let selected = try #require(try await workspace.snapshot().workflows.first)
                    #expect(selected.execution?.control == .paused)
                    #expect(try await workspace.snapshot().commands.count == 2)
                    await workspace.close()
                    workspace = try await Self.open(f)
                    let restored = try await workspace.inspect(id)
                    #expect(restored.issues.isEmpty)
                    #expect(restored.workflow.execution?.refinements?.first?.artifact == artifact)
                    #expect(try await workspace.snapshot().commands.count == 2)
                    await #expect(throws: (any Error).self) {
                        try await workspace.refineChanges(preview, artifactID: artifact.id, instruction: "중복 입력")
                    }
                    try await workspace.resume(id, revision: restored.workflow.revision)
                    try await Self.wait(workspace, commandCount: 4)
                    let revised = try await workspace.inspect(id)
                    #expect(revised.issues.isEmpty)
                    let nextReview = try #require(revised.reviews.first { $0.dispatch.attempt.id != review.dispatch.attempt.id }?.request)
                    #expect(nextReview.review.result.binding.candidateOID != preview.candidate.commitOID)
                    #expect(revised.workflow.execution?.results.count == 3)
                    let latest = try #require(revised.workflow.execution?.results.last?.artifact)
                    #expect(latest.parentArtifactIDs == [artifact.id])
                    try await workspace.decide(nextReview, id: UUID(), action: .approve, dispositions: [], reason: "보완 후 새 검토 확인")
                    let nextPreview = try await workspace.changes(nextReview.dispatch)
                    #expect(nextPreview.reviewApproved && nextPreview.candidate.artifactIDs == [latest.id])
                    #expect(try await f.git.git(["rev-parse", "HEAD"]) == head)
                    #expect(try Data(contentsOf: f.git.repo.appendingPathComponent(".git/index")) == index)
                    #expect(try await f.git.git(["status", "--porcelain"]).isEmpty)
                    await workspace.close()
                } catch { await workspace.close(); throw error }
            }
        }
    }
    private static func open(_ f: PlanningWorkspaceFixture) async throws -> WorkflowWorkspace {
        try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.storage, syntheticConfiguration: f.config,
            checkpoint: { _ in }, decorateExecution: { base, registration in
                OwnerFixtureExecution(base: base, registration: registration, projects: [f.project])
            }))
    }
    private static func wait(_ workspace: WorkflowWorkspace, commandCount: Int) async throws {
        let deadline = ContinuousClock.now.advanced(by: .seconds(30))
        var last: WorkflowWorkspaceSnapshot?
        while ContinuousClock.now < deadline {
            let snapshot = try await workspace.snapshot()
            last = snapshot
            if snapshot.issues.isEmpty && snapshot.commands.count == commandCount && snapshot.commands.allSatisfy({ $0.submissionStarted && !$0.holdsProviderSlot }) { return }
            try await Task.sleep(for: .milliseconds(25))
        }
        Issue.record("\(commandCount)개 명령의 종료 대기 초과 · \(last?.issues.map(\.message) ?? [])")
        throw WorkflowArtifactError.incomplete
    }
}
