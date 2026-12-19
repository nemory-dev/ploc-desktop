import Foundation
import PlocCore
import Testing
@testable import PlocRuntime

@Suite(.serialized) struct WorkflowProgressionTests {
    @Test func workflowLegacyScopeDoesNotAcquireReviewCapability() throws {
        let code = WorkflowStep(role: .implementation, allowedPaths: ["src"], validationIDs: ["test"])
        let review = WorkflowStep(role: .review, dependencies: [code.id], allowedPaths: ["src"], validationIDs: ["test"])
        let plan = try WorkflowPlanVersion(workflowID: UUID(), version: 1, steps: [code, review])
        let original = planningScope()
        let bytes = try WorkflowDigest.encode(original)
        #expect(!String(decoding: bytes, as: UTF8.self).contains("reviewEnabled"))
        let legacy = try JSONDecoder().decode(WorkflowPlanningScope.self, from: bytes)
        #expect(throws: WorkflowError.invalidValue) { try legacy.validate(plan) }
        var enabled = legacy; enabled.reviewEnabled = true
        try enabled.validate(plan)
        #expect(try enabled.digest != legacy.digest)
    }
    enum Mode: CaseIterable { case running, paused, restored }
    @Test func workflowApprovedQueueStartsWhenAnotherProjectsSlotsReturn() async throws {
        let f = try await PlanningWorkspaceFixture.make(); defer { f.git.remove() }
        let store = try WorkflowStore.open(storageDirectory: f.storage)
        let launches = WorkflowWorkspaceLaunches()
        let runtime = try WorkflowRuntimeBinding(store: store, launch: { try launches.get($0.attempt.id) })
        let coordinator = try WorkflowCoordinator(store: store, driver: runtime)
        let planning = WorkflowPlanningService(store: store, provider: WorkflowPlanningRuntime(
            directory: store.directory.appendingPathComponent("planning-calls"), registrations: [f.project.planner, f.project.reviewer]))
        let workspace = WorkflowWorkspace(store: store, runtime: runtime, coordinator: coordinator,
            planning: planning, projects: [f.project], launches: launches, checkpoint: {
                if $0 == .afterPreparation { throw WorkflowError.conflict }
            })
        do {
            try await f.grant {
                let id = try await workspace.createWorkflow(projectID: f.project.id, goal: "슬롯 반환 뒤 시작")
                try await workspace.generatePlan(id, revision: 0)
                let approval = try await workspace.planApproval(id, dispositions: [])
                let blocker = WorkflowProject(repositoryIdentity: "synthetic-slot-holder", targetRef: "refs/heads/main", isSynthetic: true)
                try store.saveProject(blocker)
                var held = WorkflowRecord(projectID: blocker.id, goal: "합성 슬롯 점유")
                let plan = try WorkflowPlanVersion(workflowID: held.id, version: 1, steps: (0..<2).map { _ in
                    WorkflowStep(role: .implementation, allowedPaths: ["src"], validationIDs: ["test"])
                })
                held.plans = [plan]; try store.createWorkflow(held)
                try store.transitionWorkflow(held.id, to: .planning, expectedRevision: 0)
                try store.transitionWorkflow(held.id, to: .awaitingPlanApproval, expectedRevision: 1)
                try await coordinator.activateSynthetic(held.id, planID: plan.id, expectedRevision: 2, now: Date())
                for _ in 0..<2 { _ = try #require(try store.reserveNext(now: Date(), workflowID: held.id)) }
                try await workspace.approvePlan(approval)
                #expect(try store.commands(workflowID: id).isEmpty)
                for command in try store.commands(workflowID: held.id) {
                    var evidence = WorkflowRecoveryEvidence()
                    evidence.journalIdentityMatches = true; evidence.historyComplete = true; evidence.child = .neverCreated
                    evidence.submissionNeverStarted = true; evidence.noSubmissionInFlight = true
                    try #require(!evidence.holdsProviderSlot)
                    try store.recordRecovery(command.id, payloadHash: command.payloadHash, expectedRevision: command.revision, evidence: evidence)
                }
                let end = ContinuousClock.now.advanced(by: .seconds(5))
                while try store.commands(workflowID: id).isEmpty && ContinuousClock.now < end { try await Task.sleep(for: .milliseconds(20)) }
                #expect(try store.commands(workflowID: id).count == 1)
                #expect(try store.commands(workflowID: held.id).count == 2)
            }
            await workspace.close()
        } catch { await workspace.close(); throw error }
    }
    @Test func workflowReviewScopeRequiresAllProducersAndTerminalReview() throws {
        var scope = planningScope(); scope.reviewEnabled = true
        let a = WorkflowStep(role: .implementation, allowedPaths: ["src"], validationIDs: ["test"])
        let b = WorkflowStep(role: .implementation, allowedPaths: ["src"], validationIDs: ["test"])
        let review = WorkflowStep(role: .review, dependencies: [a.id], allowedPaths: ["src"], validationIDs: ["test"])
        let child = WorkflowStep(role: .implementation, dependencies: [review.id], allowedPaths: ["src"], validationIDs: ["test"])
        let duplicate = WorkflowStep(role: .review, dependencies: [a.id], allowedPaths: ["src"], validationIDs: ["test"])
        for steps in [[a, b, review], [a, review, child], [a, review, duplicate]] {
            let plan = try WorkflowPlanVersion(workflowID: UUID(), version: 1, steps: steps)
            #expect(throws: WorkflowError.invalidValue) { try scope.validate(plan) }
        }
    }
    @Test(arguments: Mode.allCases) func workflowOwnedExecutionFinalizesAndStartsReviewedSuccessorOnce(mode: Mode) async throws {
        let f = try await PlanningWorkspaceFixture.make(reviewStep: true, waitsForCompletion: mode != .running)
        var exported = false
        defer { if !exported { f.git.remove() } }
        try await f.grant {
            let head = try await f.git.git(["rev-parse", "HEAD"])
            var workspace = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.storage, syntheticConfiguration: f.config))
            do {
                let id = try await workspace.createWorkflow(projectID: f.project.id, goal: "구현 뒤 검토까지 진행")
                try await workspace.generatePlan(id, revision: 0)
                let approval = try await workspace.planApproval(id, dispositions: [])
                let dispatch = try #require(try await workspace.prepareApprovedPlan(approval).first)
                let preparation = try RuntimeStoragePolicy.read(WorkflowArtifactPreparation.self,
                    at: f.storage.appendingPathComponent("Workflows/v1/artifacts/preparation-\(dispatch.attempt.id).json"))
                let allowed = CommandExecutionPolicy.allowedTestExecutables.union([preparation.space.directory.appendingPathComponent("provider.py").path, f.project.commands[0].executable.path])
                try await CommandExecutionPolicy.$allowedTestExecutables.withValue(allowed) {
                    try await workspace.submitPrepared(dispatch)
                    if mode != .running {
                        let running = try #require(try await workspace.snapshot().workflows.first)
                        try await workspace.pause(id, revision: running.revision)
                        let folder = preparation.space.directory.appendingPathComponent("src")
                        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                        try Data().write(to: folder.appendingPathComponent("continue"))
                        let paused = try await Self.wait(workspace, stage: "일시정지 중 코드 결과 확정") { $0.workflows.first?.execution?.results.count == 1 }
                        #expect(paused.commands.count == 1)
                        if mode == .restored {
                            await workspace.close()
                            workspace = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.storage, syntheticConfiguration: f.config))
                        }
                        let current = try #require(try await workspace.snapshot().workflows.first)
                        #expect(current.execution?.control == .paused)
                        try await workspace.resume(id, revision: current.revision)
                    }
                    _ = try await Self.wait(workspace, stage: "코드 결과 확정") { $0.workflows.first?.execution?.results.count == 1 }
                    _ = try await Self.wait(workspace, stage: "후속 단계 예약") { $0.commands.count == 2 }
                    _ = try await Self.wait(workspace, stage: "후보 준비·검증") { $0.commands.count == 2 && $0.commands.allSatisfy(\.submissionStarted) }
                    let snapshot = try await Self.wait(workspace, stage: "검토 제공자 종료") { $0.commands.allSatisfy { !$0.holdsProviderSlot } }
                    #expect(snapshot.issues.isEmpty, "\(snapshot.issues.map(\.message))")
                    #expect(snapshot.commands.count == 2)
                    if let command = snapshot.commands.first(where: { $0.id != dispatch.attempt.commandID }) {
                        let next = try JSONDecoder().decode(WorkflowDispatch.self, from: command.payload)
                        let root = f.storage.appendingPathComponent("Workflows/v1")
                        for relative in ["artifacts/candidate-selection-\(next.attempt.id).json", "finalization/candidate-\(next.attempt.id).json",
                                         "artifacts/review-preparation-\(next.attempt.id).json", "runtimes/\(next.attempt.id)/binding.json"] {
                            #expect(FileManager.default.fileExists(atPath: root.appendingPathComponent(relative).path), "Missing phase: \(relative)")
                        }
                        #expect(command.submissionStarted)
                    }
                    let detail = try await workspace.inspect(id)
                    #expect(detail.workflow.execution?.results.count == 1)
                    #expect(detail.workflow.attempts.first?.outcome == .succeeded)
                    let review = try #require(detail.reviews.first?.request)
                    #expect(review.blockers.isEmpty)
                    if mode == .running {
                        let root = f.storage.appendingPathComponent("Workflows/v1/execution/\(id)")
                        let artifacts = try await WorkflowArtifacts.openSynthetic(project: f.project.project, plan: try #require(detail.workflow.plans.last),
                            repository: f.git.repo, directory: root.appendingPathComponent("artifacts"), lockDirectory: root.appendingPathComponent("locks"))
                        let artifact = try #require(detail.workflow.execution?.results.first?.artifact)
                        let scopedExport = try await artifacts.export(id: artifact.id, withinScopes: ["src"])
                        #expect(scopedExport.files.map(\.path) == ["src/result.txt"])
                        await #expect(throws: (any Error).self) { try await artifacts.export(id: artifact.id, withinScopes: ["sr"]) }
                        await #expect(throws: (any Error).self) { try await artifacts.export(id: artifact.id, allowedPaths: ["src"]) }
                        if let output = ProcessInfo.processInfo.environment["PLOC_WORKFLOW_PROGRESS_UI_EXPORT"] {
                            try WorkflowDigest.encode(["configuration": f.config.path, "storage": f.storage.path]).write(to: URL(fileURLWithPath: output))
                            exported = true; return
                        }
                    }
                    try await workspace.decide(review, id: UUID(), action: .approve, dispositions: [], reason: "합성 검토 확인")
                    #expect(try await workspace.snapshot().commands.count == 2)
                    #expect(try await workspace.inspect(id).workflow.execution?.results.count == 2)
                }
                #expect(try await f.git.git(["rev-parse", "HEAD"]) == head)
                #expect(try await f.git.git(["status", "--porcelain"]).isEmpty)
                await workspace.close()
                workspace = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.storage, syntheticConfiguration: f.config))
                #expect(try await workspace.snapshot().commands.count == 2)
                #expect(try await workspace.snapshot().workflows.first?.execution?.control == .paused)
                await workspace.close()
            } catch {
                await workspace.close()
                throw error
            }
        }
    }
    private static func wait(_ workspace: WorkflowWorkspace, stage: String,
                             until ready: (WorkflowWorkspaceSnapshot) -> Bool) async throws -> WorkflowWorkspaceSnapshot {
        let deadline = ContinuousClock.now.advanced(by: .seconds(15))
        var snapshot = try await workspace.snapshot()
        while (!ready(snapshot) || !snapshot.issues.isEmpty) && ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(30)); snapshot = try await workspace.snapshot()
        }
        try #require(snapshot.issues.isEmpty, "\(stage): \(snapshot.issues.map(\.message))")
        try #require(ready(snapshot), "\(stage): 예약 \(snapshot.commands.count), 결과 \(snapshot.workflows.first?.execution?.results.count ?? 0)")
        return snapshot
    }

}
