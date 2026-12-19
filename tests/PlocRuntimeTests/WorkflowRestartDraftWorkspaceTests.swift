import Foundation
import PlocCore
import Testing
@testable import PlocRuntime

struct WorkflowRestartDraftWorkspaceTests {
    @Test(arguments: [false, true]) func expiredUnapprovedCandidateRestartsWithFreshApprovalAndChecksEvidence(rejected: Bool) async throws {
        let f = try await PlanningWorkspaceFixture.make(reviewStep: true); defer { f.git.remove() }
        try await f.grant {
            var workspace = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.storage, syntheticConfiguration: f.config))
            var stage = "원래 계획"
            do {
                let id = try await workspace.createWorkflow(projectID: f.project.id, goal: "미승인 후보의 원래 목표")
                try await workspace.generatePlan(id, revision: 0)
                let dispatch = try #require(try await workspace.prepareApprovedPlan(workspace.planApproval(id, dispositions: [])).first)
                let preparation = try RuntimeStoragePolicy.read(WorkflowArtifactPreparation.self,
                    at: f.storage.appendingPathComponent("Workflows/v1/artifacts/preparation-\(dispatch.attempt.id).json"))
                try await CommandExecutionPolicy.$allowedTestExecutables.withValue(CommandExecutionPolicy.allowedTestExecutables.union([preparation.space.directory.appendingPathComponent("provider.py").path])) {
                    try await workspace.submitPrepared(dispatch)
                    let end = ContinuousClock.now.advanced(by: .seconds(60))
                    while ContinuousClock.now < end {
                        let snapshot = try await workspace.snapshot()
                        if snapshot.commands.count == 2 && snapshot.commands.allSatisfy({ $0.submissionStarted && !$0.holdsProviderSlot }) { break }
                        try await Task.sleep(for: .milliseconds(25))
                    }
                    stage = "원래 검토 조회"
                    let review = try #require(try await workspace.inspect(id).reviews.first?.request)
                    stage = "변경 요청 저장"
                    if rejected { try await workspace.decide(review, id: UUID(), action: .requestChanges, dispositions: [], reason: "새 구현이 필요") }
                    await #expect(throws: (any Error).self) { try await workspace.restartDraftPreview(id) }
                    await workspace.close()
                    stage = "원래 기한 경과 관측"
                    let store = try WorkflowStore.open(storageDirectory: f.storage)
                    let deadline = try #require(try store.loadWorkflow(id).execution?.deadline)
                    let coordinator = try WorkflowCoordinator(store: store, driver: RestartDraftNoChildDriver())
                    _ = try await coordinator.pollRuntime(now: deadline.addingTimeInterval(1))
                    let original = try store.loadWorkflow(id)
                    store.close()
                    stage = "만료 작업 재개방"
                    workspace = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.storage, syntheticConfiguration: f.config))
                    stage = "새 초안 근거 조회"
                    let shown = try await workspace.restartDraftPreview(id)
                    #expect(try shown.origin.attemptIDs.count == 2 && shown.origin.artifactIDs.count == (rejected ? 2 : 1))
                    let file = f.storage.appendingPathComponent("Workflows/v1/artifacts/review-preparation-\(review.dispatch.attempt.id).json")
                    let bytes = try Data(contentsOf: file)
                    try Data("corrupt".utf8).write(to: file)
                    await #expect(throws: (any Error).self) { try await workspace.createRestartDraft(shown, goal: "손상된 근거") }
                    try bytes.write(to: file)
                    let active = f.storage.appendingPathComponent("Workflows/v1/execution/\(id)/runner/active.json")
                    let activeBytes = try Data(contentsOf: active)
                    try RuntimeStoragePolicy.write(["id": UUID().uuidString], at: active)
                    await #expect(throws: (any Error).self) { try await workspace.createRestartDraft(shown, goal: "미확인 검증 자식") }
                    try activeBytes.write(to: active)
                    let stale = WorkflowRestartDraftPreview(source: shown.source, scope: shown.scope, evidenceDigest: String(repeating: "0", count: 64))
                    await #expect(throws: WorkflowError.conflict) { try await workspace.createRestartDraft(stale, goal: "오래된 근거") }
                    stage = "새 초안 저장"
                    let id2 = try await workspace.createRestartDraft(shown, goal: "미승인 변경을 현재 범위에서 다시 구현")
                    stage = "새 계획 생성"
                    try await workspace.generatePlan(id2, revision: 0)
                    stage = "새 계획 승인 근거"
                    let approval = try await workspace.planApproval(id2, dispositions: [])
                    #expect(try await workspace.planApprovalReceipt(approval) == .notAccepted)
                    stage = "새 계획 승인·예약"
                    let fresh = try await workspace.prepareApprovedPlan(approval)
                    #expect(fresh.count == 1 && fresh.first?.workflowID == id2)
                    let snapshot = try await workspace.snapshot(observing: false)
                    #expect(snapshot.workflows.first { $0.id == id } == original)
                    let restarted = try #require(snapshot.workflows.first { $0.id == id2 })
                    #expect(restarted.attempts.count == 1 && restarted.execution?.results.isEmpty == true)
                    #expect(restarted.execution?.deadline != original.execution?.deadline)
                    #expect(try restarted.restartOrigin == shown.origin)
                    await #expect(throws: (any Error).self) { try await workspace.initialDelivery(review.dispatch) }
                    #expect(try await f.git.git(["status", "--porcelain"]).isEmpty)
                }
                await workspace.close()
            } catch { await workspace.close(); Issue.record(error, "단계: \(stage)") }
        }
    }
    @Test(arguments: [false, true]) func expiredUnfinishedWorkflowCreatesNewPlanWithoutRevivingOriginal(movesBase: Bool) async throws {
        let f = try await PlanningWorkspaceFixture.make(); defer { f.git.remove() }
        try await f.grant {
            var workspace = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.storage,
                syntheticConfiguration: f.config, checkpoint: { if $0 == .afterApproval { throw WorkflowError.conflict } }))
            do {
                let id = try await workspace.createWorkflow(projectID: f.project.id, goal: "미완료 원래 작업")
                try await workspace.generatePlan(id, revision: 0)
                await #expect(throws: WorkflowError.conflict) { try await workspace.approvePlan(workspace.planApproval(id, dispositions: [])) }
                await workspace.close()
                let store = try WorkflowStore.open(storageDirectory: f.storage)
                let deadline = try #require(try store.loadWorkflow(id).execution?.deadline)
                let coordinator = try WorkflowCoordinator(store: store, driver: RestartDraftNoChildDriver())
                _ = try await coordinator.pollRuntime(now: deadline.addingTimeInterval(1))
                let original = try store.loadWorkflow(id)
                store.close()
                if movesBase {
                    try Data("current base\n".utf8).write(to: f.git.repo.appendingPathComponent("shared.txt"))
                    try await f.git.git(["add", "shared.txt"])
                    try await f.git.git(["-c", "user.name=Fixture", "-c", "user.email=fixture@example.invalid", "commit", "-qm", "new synthetic base"])
                }
                workspace = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.storage, syntheticConfiguration: f.config))
                var shown = try await workspace.restartDraftPreview(id)
                #expect(shown.source == original)
                if movesBase {
                    #expect(shown.scope.baseOID != original.planning?.scope.baseOID)
                    try Data("later base\n".utf8).write(to: f.git.repo.appendingPathComponent("shared.txt"))
                    await #expect(throws: (any Error).self) { try await workspace.createRestartDraft(shown, goal: "dirty 범위") }
                    try await f.git.git(["add", "shared.txt"])
                    try await f.git.git(["-c", "user.name=Fixture", "-c", "user.email=fixture@example.invalid", "commit", "-qm", "later synthetic base"])
                    await #expect(throws: WorkflowError.conflict) { try await workspace.createRestartDraft(shown, goal: "오래된 범위") }
                    shown = try await workspace.restartDraftPreview(id)
                    #expect(try await workspace.prepareReady(workflowID: id).isEmpty)
                    await #expect(throws: (any Error).self) { try await workspace.resume(id, revision: original.revision) }
                }
                let head = try await f.git.git(["rev-parse", "HEAD"])
                let index = try Data(contentsOf: f.git.repo.appendingPathComponent(".git/index"))
                let draftID = try await workspace.createRestartDraft(shown, goal: "새 범위에서 미완료 구현 재계획")
                #expect(draftID != id)
                #expect(try await workspace.createRestartDraft(shown, goal: "중복 요청") == draftID)
                let snapshot = try await workspace.snapshot(observing: false)
                let draft = try #require(snapshot.workflows.first { $0.id == draftID })
                #expect(snapshot.workflows.first { $0.id == id } == original)
                #expect(snapshot.commands.isEmpty && snapshot.workflows.count == 2)
                #expect(draft.state == .draft && draft.execution == nil && draft.plans.isEmpty && draft.attempts.isEmpty)
                #expect(draft.planning?.scope == shown.scope && draft.planning?.approval == nil)
                await workspace.close()
                workspace = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.storage, syntheticConfiguration: f.config))
                #expect(try await workspace.createRestartDraft(shown, goal: "응답 미확인 후 다시 열기") == draftID)
                try await workspace.generatePlan(draftID, revision: 0)
                let planned = try #require(try await workspace.snapshot(observing: false).workflows.first { $0.id == draftID })
                #expect(planned.state == .awaitingPlanApproval && planned.execution == nil && planned.attempts.isEmpty)
                for call in planned.planning?.calls ?? [] {
                    #expect(try call.context().manifest.goal.contains(id.uuidString))
                }
                #expect(try await workspace.snapshot(observing: false).workflows.first { $0.id == id } == original)
                #expect(try await f.git.git(["rev-parse", "HEAD"]) == head)
                #expect(try Data(contentsOf: f.git.repo.appendingPathComponent(".git/index")) == index)
                await workspace.close()
            } catch { await workspace.close(); throw error }
        }
    }
}

private struct RestartDraftNoChildDriver: WorkflowObservationDriver {
    func start(_ dispatch: WorkflowDispatch) async throws -> WorkflowRecoveryEvidence { throw WorkflowError.invalidTransition }
    func interrupt(_ dispatch: WorkflowDispatch) async throws -> WorkflowRecoveryEvidence { throw WorkflowError.invalidTransition }
    func observe(_ dispatch: WorkflowDispatch) async throws -> WorkflowRecoveryEvidence { throw WorkflowError.invalidTransition }
}
