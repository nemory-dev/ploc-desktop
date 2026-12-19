import Foundation
import PlocCore
import Testing
@testable import PlocRuntime

struct WorkflowDeliveryRecoveryTests {
    @Test func workflowDeliveryConfirmationReopensThroughRegisteredWorkspace() async throws {
        let f = try await PlanningWorkspaceFixture.make(reviewStep: true); defer { f.git.remove() }
        var project = f.project
        project.e2eCommand = .init(id: "e2e", executable: project.commands[0].executable, timeout: 5)
        try RuntimeStoragePolicy.write(WorkflowWorkspaceLaunch(storageDirectory: f.storage, registrations: [], planningProjects: [project]), at: f.config)
        try await f.grant {
            var workspace = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.storage, syntheticConfiguration: f.config))
            do {
                let id = try await workspace.createWorkflow(projectID: project.id, goal: "종료 확인과 새 실행 재개방")
                try await workspace.generatePlan(id, revision: 0)
                let approval = try await workspace.planApproval(id, dispositions: [])
                let dispatch = try #require(try await workspace.prepareApprovedPlan(approval).first)
                let preparation = try RuntimeStoragePolicy.read(WorkflowArtifactPreparation.self,
                    at: f.storage.appendingPathComponent("Workflows/v1/artifacts/preparation-\(dispatch.attempt.id).json"))
                try await CommandExecutionPolicy.$allowedTestExecutables.withValue(CommandExecutionPolicy.allowedTestExecutables.union([preparation.space.directory.appendingPathComponent("provider.py").path])) {
                    try await workspace.submitPrepared(dispatch)
                    let end = ContinuousClock.now.advanced(by: .seconds(20))
                    while ContinuousClock.now < end {
                        let snapshot = try await workspace.snapshot()
                        if snapshot.commands.count == 2 && snapshot.commands.allSatisfy({ $0.submissionStarted && !$0.holdsProviderSlot }) { break }
                        try await Task.sleep(for: .milliseconds(25))
                    }
                    let detail = try await workspace.inspect(id)
                    let request = try #require(detail.reviews.first?.request)
                    try await workspace.decide(request, id: UUID(), action: .approve, dispositions: [], reason: "복구 전 승인")
                    let preview = try await workspace.changes(request.dispatch)
                    await #expect(throws: (any Error).self) {
                        try await workspace.applyChanges(preview, checkpoint: { point in
                            if case .commandSaved = point { throw WorkflowArtifactError.incomplete }
                        })
                    }
                    let unknown = try #require(try await workspace.mergeStatus(request.dispatch))
                    let recovery = try #require(try await workspace.deliveryRecoveries(unknown.intent).first)
                    try await workspace.confirmDeliveryTermination(unknown.intent, recovery: recovery,
                        confirmation: .init(processesStopped: true, note: "재개방 전 확인"))
                    await workspace.close()
                    workspace = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.storage, syntheticConfiguration: f.config))
                    let observed = try #require(try await workspace.mergeStatus(request.dispatch))
                    #expect(observed.state == .notApplied && observed.terminationReleases.count == 1)
                    _ = try await workspace.cancelMerge(observed, reason: "새 승인")
                    let merge = try await workspace.applyChanges(workspace.changes(request.dispatch))
                    #expect(try await workspace.runE2E(merge).state == .passed)
                    let root = f.storage.appendingPathComponent("Workflows/v1/execution/\(id)/runner")
                    let intent = try RuntimeStoragePolicy.read(WorkflowE2EIntent.self, at: WorkflowE2EIntent.file(merge.intent, root: root))
                    // Simulate a lost terminal record; this is not a real parent SIGKILL test.
                    var journal = try WorkflowE2EJournal.read(intent)
                    journal.finishedAt = nil; journal.targetPreserved = nil
                    journal.commands[1].terminationConfirmed = false; journal.commands[1].exitCode = nil
                    try journal.save(intent)
                    let bytes = try Data(contentsOf: intent.journalFile)
                    let e2eRecovery = try #require(try await workspace.deliveryRecoveries(merge.intent).first)
                    try await workspace.confirmDeliveryTermination(merge.intent, recovery: e2eRecovery,
                        confirmation: .init(processesStopped: true, note: "원래 E2E 종료 확인"))
                    await workspace.close()
                    workspace = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.storage, syntheticConfiguration: f.config))
                    let restored = try await workspace.e2eStatus(merge.intent)
                    #expect(restored.state == .incomplete && restored.terminationRelease != nil)
                    #expect(try await workspace.restartE2E(merge, previous: restored).state == .passed)
                    #expect(try Data(contentsOf: intent.journalFile) == bytes)
                    await workspace.close()
                    workspace = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.storage, syntheticConfiguration: f.config))
                    #expect(try await workspace.inspect(id).delivery?.state == .completed)
                    #expect(try await workspace.e2eStatus(merge.intent).previousExecutionID == intent.id)
                }
                await workspace.close()
            } catch { await workspace.close(); throw error }
        }
    }
    @Test(arguments: [false, true]) func workflowMergeHumanConfirmationPreservesUnknownCommandAndAllowsCancellation(branchOnly: Bool) async throws {
        let f = try await ReviewDecisionFixture.make(); defer { f.remove() }
        let store = f.base.base.store, id = f.base.review.workflowID
        let workspace = WorkflowWorkspace(store: store, runtime: f.runtime, coordinator: f.coordinator, bridges: [id: f.base.bridge])
        let request = try #require(try await f.router().request(f.base.review))
        _ = try await f.router().decide(request, id: UUID(), action: .approve, dispositions: [], reason: "미확인 복구 시험")
        let preview = try await workspace.changes(f.base.review)
        await CommandExecutionPolicy.$allowedTestExecutables.withValue([f.base.base.launcher.path]) {
            await #expect(throws: (any Error).self) {
                try await workspace.applyChanges(preview, checkpoint: { point in
                    if case .commandSaved = point {
                        let intent = try RuntimeStoragePolicy.read(WorkflowMergeIntent.self, at: WorkflowMergeIntent.file(id, store: store))
                        let count = try WorkflowMergeJournal.read(intent, store: store).commands.count
                        if !branchOnly || count == 2 {
                            throw WorkflowArtifactError.incomplete
                        }
                    }
                })
            }
        }
        let merge = try #require(try await workspace.mergeStatus(f.base.review))
        #expect(merge.state == .unknown)
        let original = try Data(contentsOf: WorkflowMergeJournal.file(merge.intent, store: store))
        let record = try store.loadWorkflow(id)
        let recovery = try #require(try await workspace.deliveryRecoveries(merge.intent).first)
        #expect(recovery.kind == .merge && recovery.children.first?.process == nil)
        await #expect(throws: (any Error).self) { try await workspace.cancelMerge(merge, reason: "종료 확인 전") }
        await #expect(throws: (any Error).self) {
            try await workspace.confirmDeliveryTermination(merge.intent, recovery: recovery, confirmation: .init(processesStopped: false, note: "미확인"))
        }
        let confirmation = WorkflowTerminationConfirmation(processesStopped: true, note: "별도로 자식 종료 확인")
        try await workspace.confirmDeliveryTermination(merge.intent, recovery: recovery, confirmation: confirmation)
        try await workspace.confirmDeliveryTermination(merge.intent, recovery: recovery, confirmation: confirmation)
        #expect(try await workspace.deliveryRecoveries(merge.intent).isEmpty)
        let observed = try #require(try await workspace.mergeStatus(f.base.review))
        #expect(observed.state == (branchOnly ? .branchOnly : .notApplied))
        #expect(try Data(contentsOf: WorkflowMergeJournal.file(merge.intent, store: store)) == original)
        #expect(try store.loadWorkflow(id) == record)
        if branchOnly {
            let applied = try await CommandExecutionPolicy.$allowedTestExecutables.withValue([f.base.base.launcher.path]) {
                try await workspace.completeMergeFiles(observed, reason: "원래 파일 확인 후 갱신")
            }
            #expect(applied.state == .applied)
            let before = try JSONDecoder().decode(WorkflowMergeJournal.self, from: original)
            #expect(try WorkflowMergeJournal.read(merge.intent, store: store).commands.prefix(before.commands.count) == before.commands[...])
        } else {
            let cancelled = try await workspace.cancelMerge(observed, reason: "새 승인 전 취소")
            #expect(cancelled.cancellation != nil)
            #expect(try Data(contentsOf: WorkflowMergeJournal.file(merge.intent, store: store)) == original)
        }
        await workspace.close()
    }

    @Test func workflowE2EHumanConfirmationRequiresSeparateRestartAndPreservesOriginal() async throws {
        let f = try await E2EFixture.make(); defer { f.remove() }
        let old = f.base.base.bridge
        let bridge = await WorkflowArtifactBridge(store: f.store, artifacts: old.artifacts, runner: f.runner,
            allowedPaths: old.allowedPaths, instructions: old.instructions, instructionVersion: old.instructionVersion,
            testConfigurationVersion: old.testConfigurationVersion, documentContracts: old.documentContracts)
        let workspace = WorkflowWorkspace(store: f.store, runtime: f.base.runtime, coordinator: f.base.coordinator,
            bridges: [f.merge.intent.dispatch.workflowID: bridge])
        await f.grant {
            await #expect(throws: (any Error).self) {
                try await f.runner.runE2E(f.merge, artifacts: f.base.base.base.artifacts, store: f.store) { point in
                    if case .intentSaved = point { throw WorkflowValidationError.incomplete }
                }
            }
        }
        let file = WorkflowE2EIntent.file(f.merge.intent, root: f.root)
        let intent = try RuntimeStoragePolicy.read(WorkflowE2EIntent.self, at: file)
        let original = try Data(contentsOf: intent.journalFile)
        let recovery = try #require(try await workspace.deliveryRecoveries(f.merge.intent).first)
        let confirmation = WorkflowTerminationConfirmation(processesStopped: true, note: "중단된 E2E 자식 종료 확인")
        try await workspace.confirmDeliveryTermination(f.merge.intent, recovery: recovery, confirmation: confirmation)
        let observed = try await workspace.e2eStatus(f.merge.intent)
        #expect(observed.state == .incomplete && observed.terminationRelease != nil)
        #expect(!FileManager.default.fileExists(atPath: f.marker.path))
        await #expect(throws: (any Error).self) { try await f.runner.runE2E(f.merge, artifacts: f.base.base.base.artifacts, store: f.store) }
        let result = try await f.grant {
            try await workspace.restartE2E(f.merge, previous: observed)
        }
        #expect(result.state == .passed)
        let next = try RuntimeStoragePolicy.read(WorkflowE2EIntent.self, at: file)
        #expect(next.id != intent.id && next.supersedesIntentID == intent.id)
        #expect(next.worktree != intent.worktree)
        #expect(try RuntimeStoragePolicy.read(WorkflowE2EIntent.self, at: intent.historyFile) == intent)
        #expect(try Data(contentsOf: intent.journalFile) == original)
        await #expect(throws: (any Error).self) {
            try await f.runner.restartE2E(f.merge, previous: observed, artifacts: f.base.base.base.artifacts, store: f.store)
        }
        await workspace.close()
    }

    @Test func workflowE2ERecoveryRejectsStaleCorruptLiveAndExpiredEvidence() async throws {
        let f = try await E2EFixture.make(); defer { f.remove() }
        await f.grant {
            await #expect(throws: (any Error).self) {
                try await f.runner.runE2E(f.merge, artifacts: f.base.base.base.artifacts, store: f.store) { point in
                    if case .intentSaved = point { throw WorkflowValidationError.incomplete }
                }
            }
        }
        let intent = try RuntimeStoragePolicy.read(WorkflowE2EIntent.self, at: WorkflowE2EIntent.file(f.merge.intent, root: f.root))
        let original = try Data(contentsOf: intent.journalFile)
        let shown = try #require(try await f.runner.e2eRecovery(f.merge.intent, store: f.store))
        let confirmation = WorkflowTerminationConfirmation(processesStopped: true, note: "경계 대조")
        var journal = try WorkflowE2EJournal.read(intent)
        journal.failure = "changed after display"
        try journal.save(intent)
        await #expect(throws: (any Error).self) {
            try await f.runner.confirmE2ETermination(f.merge.intent, recovery: shown, confirmation: confirmation, store: f.store)
        }
        try Data("corrupt".utf8).write(to: intent.journalFile)
        await #expect(throws: (any Error).self) { try await f.runner.e2eRecovery(f.merge.intent, store: f.store) }
        try original.write(to: intent.journalFile)
        let foreign = WorkflowDeliveryRecovery(id: shown.id, mergeID: UUID(), kind: shown.kind,
            intentDigest: shown.intentDigest, recordDigest: shown.recordDigest, children: shown.children)
        await #expect(throws: (any Error).self) {
            try await f.runner.confirmE2ETermination(f.merge.intent, recovery: foreign, confirmation: confirmation, store: f.store)
        }
        try await f.grant {
            let child = try OwnedProcess.prepareWorkflowGit(launcher: URL(fileURLWithPath: intent.authority.launcher.path),
                executable: intent.merge.gitExecutable, arguments: ["--version"], directory: f.repo)
            defer { child.close() }
            try RuntimeStoragePolicy.privateDirectory(intent.worktree)
            journal = WorkflowE2EJournal(intentID: intent.id)
            journal.worktreeDirectory = try .capture(intent.worktree, directory: true, privateDirectory: true)
            journal.commands = [try intent.specifications[0]]
            journal.commands[0].process = .init(child.identity)
            try journal.save(intent)
            let live = try #require(try await f.runner.e2eRecovery(f.merge.intent, store: f.store))
            #expect(!live.canConfirm && live.children.first?.liveGroupObserved == true)
            await #expect(throws: (any Error).self) {
                try await f.runner.confirmE2ETermination(f.merge.intent, recovery: live, confirmation: confirmation, store: f.store)
            }
        }
        try original.write(to: intent.journalFile)
        try await f.runner.confirmE2ETermination(f.merge.intent, recovery: shown, confirmation: confirmation, store: f.store)
        let observed = try await f.runner.e2eStatus(f.merge.intent, store: f.store)
        let checkout = f.repo.appendingPathComponent("a.txt"), bytes = try Data(contentsOf: checkout)
        try Data("external edit".utf8).write(to: checkout)
        await f.grant {
            await #expect(throws: (any Error).self) {
                try await f.runner.restartE2E(f.merge, previous: observed, artifacts: f.base.base.base.artifacts, store: f.store)
            }
        }
        #expect(try Data(contentsOf: checkout) == Data("external edit".utf8))
        try bytes.write(to: checkout)
        let id = f.merge.intent.dispatch.workflowID
        let deadline = try #require(try f.store.loadWorkflow(id).execution?.deadline)
        _ = try await f.base.coordinator.pollRuntime(now: deadline.addingTimeInterval(1))
        let expired = try f.store.loadWorkflow(id)
        await f.grant {
            await #expect(throws: (any Error).self) {
                try await f.runner.restartE2E(f.merge, previous: observed, artifacts: f.base.base.base.artifacts, store: f.store)
            }
        }
        #expect(try f.store.loadWorkflow(id) == expired)
        #expect(try RuntimeStoragePolicy.read(WorkflowE2EIntent.self, at: WorkflowE2EIntent.file(f.merge.intent, root: f.root)) == intent)
        #expect(try Data(contentsOf: intent.journalFile) == original)
        #expect(!FileManager.default.fileExists(atPath: f.marker.path))
        await f.base.runtime.shutdown()
    }
}
