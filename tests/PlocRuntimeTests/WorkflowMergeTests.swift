import Foundation
import PlocCore
import Testing
@testable import PlocRuntime

struct WorkflowMergeTests {
    @Test(arguments: ["shared.txt", "a.txt"])
    func workflowTwoTreeUpdateRejectsConcurrentUserBytes(path: String) async throws {
        let f = try await WorkflowArtifactFixture.make(); defer { f.remove() }
        let artifacts = try await f.manager()
        let candidate = try await f.complete(artifacts, index: 0, path: path, text: "candidate\n")
        let index = try Data(contentsOf: f.repo.appendingPathComponent(".git/index"))
        try await f.git(["update-ref", "refs/heads/main", candidate.commitOID, f.base])
        try Data("external user bytes\n".utf8).write(to: f.repo.appendingPathComponent(path))
        let result = try await WorkflowGit.run(["read-tree", "-m", "-u", f.base, candidate.commitOID], at: f.repo)
        #expect(result.exitCode != 0)
        #expect(try String(contentsOf: f.repo.appendingPathComponent(path), encoding: .utf8) == "external user bytes\n")
        #expect(try Data(contentsOf: f.repo.appendingPathComponent(".git/index")) == index)
        #expect(try await f.git(["rev-parse", "HEAD"]) == candidate.commitOID)
    }

    @Test func workflowMergeAppliesOnlyApprovedCandidate() async throws {
        let f = try await ReviewDecisionFixture.make(); defer { f.remove() }
        let service = WorkflowIntegration(bridge: f.base.bridge, runtime: f.runtime)
        let request = try #require(try await f.router().request(f.base.review))
        _ = try await f.router().decide(request, id: UUID(), action: .approve, dispositions: [], reason: "합성 반영 검토")
        let preview = try await service.preview(f.base.review)
        let result = try await CommandExecutionPolicy.$allowedTestExecutables.withValue([f.base.base.launcher.path]) {
            try await service.apply(preview)
        }
        #expect(result.state == .applied)
        #expect(result.intent.candidate == preview.candidate)
        #expect(try await f.base.base.git.git(["rev-parse", "HEAD"]) == preview.candidate.commitOID)
        #expect(try await f.base.base.git.git(["status", "--porcelain=v1"]) == "")
        #expect(try String(contentsOf: f.base.base.git.repo.appendingPathComponent("a.txt"), encoding: .utf8) == "code\n")
        await f.runtime.shutdown()
    }
    @Test(arguments: [false, true]) func workflowMergedPlanningWorkspaceRestoresOriginalAuthority(branchOnly: Bool) async throws {
        let f = try await PlanningWorkspaceFixture.make(reviewStep: true); defer { f.git.remove() }
        try await f.grant {
            var workspace = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.storage, syntheticConfiguration: f.config))
            do {
                let id = try await workspace.createWorkflow(projectID: f.project.id, goal: "검토 뒤 반영과 재시작")
                try await workspace.generatePlan(id, revision: 0)
                let approval = try await workspace.planApproval(id, dispositions: [])
                let dispatch = try #require(try await workspace.prepareApprovedPlan(approval).first)
                let preparation = try RuntimeStoragePolicy.read(WorkflowArtifactPreparation.self,
                    at: f.storage.appendingPathComponent("Workflows/v1/artifacts/preparation-\(dispatch.attempt.id).json"))
                let allowed = CommandExecutionPolicy.allowedTestExecutables.union([preparation.space.directory.appendingPathComponent("provider.py").path])
                try await CommandExecutionPolicy.$allowedTestExecutables.withValue(allowed) {
                    try await workspace.submitPrepared(dispatch)
                    _ = try await wait(workspace) { $0.workflows.first?.execution?.results.count == 1 }
                    _ = try await wait(workspace) { $0.commands.count == 2 }
                    _ = try await wait(workspace) { $0.commands.allSatisfy(\.submissionStarted) }
                    _ = try await wait(workspace) { $0.commands.allSatisfy { !$0.holdsProviderSlot } }
                    let detail = try await workspace.inspect(id)
                    let review = try #require(detail.reviews.first?.request)
                    try await workspace.decide(review, id: UUID(), action: .approve, dispositions: [], reason: "정확한 후보 검토 승인")
                    let preview = try await workspace.changes(review.dispatch)
                    let hook = f.git.repo.appendingPathComponent(".git/hooks/reference-transaction")
                    try Data("#!/bin/sh\ntouch \"$PWD/hook-ran\"\n".utf8).write(to: hook)
                    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: hook.path)
                    let merged: WorkflowMergeSnapshot
                    if branchOnly {
                        await #expect(throws: (any Error).self) {
                            try await workspace.applyChanges(preview, checkpoint: { point in
                                if case .afterCAS = point { throw WorkflowArtifactError.incomplete }
                            })
                        }
                        merged = try #require(try await workspace.mergeStatus(review.dispatch))
                        #expect(merged.state == .branchOnly)
                    } else {
                        merged = try await workspace.applyChanges(preview)
                        #expect(merged.state == .applied)
                    }
                    #expect(!FileManager.default.fileExists(atPath: f.git.repo.appendingPathComponent("hook-ran").path))
                    await workspace.close()
                    workspace = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.storage, syntheticConfiguration: f.config))
                    let observed = try #require(try await workspace.mergeStatus(review.dispatch))
                    #expect(observed == merged)
                    if branchOnly {
                        let finished = try await workspace.completeMergeFiles(observed, reason: "재시작 후 원래 파일 갱신 승인")
                        #expect(finished.state == .applied)
                    }
                    let restored = try await workspace.inspect(id)
                    #expect(restored.workflow.planning?.scope.baseOID == preview.target.expectedOID)
                    #expect(restored.reviews.first?.recovery?.decision == preview.decision, "\(restored.issues.map(\.message))")
                    #expect(restored.issues.isEmpty, "\(restored.issues.map(\.message))")
                    #expect(try await workspace.snapshot().commands.count == 2)
                    #expect(try await f.git.git(["rev-parse", "HEAD"]) == preview.candidate.commitOID)
                    await #expect(throws: (any Error).self) { try await workspace.changes(review.dispatch) }
                }
                await workspace.close()
            } catch { await workspace.close(); throw error }
        }
    }

    private func wait(_ workspace: WorkflowWorkspace, condition: (WorkflowWorkspaceSnapshot) -> Bool) async throws -> WorkflowWorkspaceSnapshot {
        let end = ContinuousClock.now.advanced(by: .seconds(20))
        while ContinuousClock.now < end {
            let snapshot = try await workspace.snapshot()
            if condition(snapshot) { return snapshot }
            try await Task.sleep(for: .milliseconds(25))
        }
        throw WorkflowArtifactError.incomplete
    }

    @Test(arguments: ["file", "ref", "index-lock"])
    func workflowMergePreservesExternalChangeAfterCAS(change: String) async throws {
        let f = try await ReviewDecisionFixture.make(); defer { f.remove() }
        let request = try #require(try await f.router().request(f.base.review))
        _ = try await f.router().decide(request, id: UUID(), action: .approve, dispositions: [], reason: "합성 간섭 검토")
        let git = f.base.base.git
        let service = WorkflowIntegration(bridge: f.base.bridge, runtime: f.runtime, checkpoint: { point in
            if case .afterCAS = point {
                switch change {
                case "file": try Data("external\n".utf8).write(to: git.repo.appendingPathComponent("a.txt"))
                case "ref": try await git.git(["update-ref", "refs/heads/main", git.base])
                default: try Data("held".utf8).write(to: git.repo.appendingPathComponent(".git/index.lock"))
                }
            }
        })
        let preview = try await service.preview(f.base.review)
        let result = try await CommandExecutionPolicy.$allowedTestExecutables.withValue([f.base.base.launcher.path]) {
            try await service.apply(preview)
        }
        #expect(result.state == (change == "index-lock" ? .branchOnly : .needsAttention))
        if change == "file" { #expect(try String(contentsOf: git.repo.appendingPathComponent("a.txt"), encoding: .utf8) == "external\n") }
        if change == "index-lock" { #expect(try String(contentsOf: git.repo.appendingPathComponent(".git/index.lock"), encoding: .utf8) == "held") }
        #expect(try await git.git(["rev-parse", "HEAD"]) == (change == "ref" ? git.base : preview.candidate.commitOID))
        let journal = try WorkflowMergeJournal.read(result.intent, store: f.base.base.store)
        #expect(journal.commands.filter { $0.operation == .compareAndSwap }.count == 1)
        await f.runtime.shutdown()
    }

    @Test func workflowMergeRecoveryObservesBeforeRetry() async throws {
        let f = try await ReviewDecisionFixture.make(); defer { f.remove() }
        let service = WorkflowIntegration(bridge: f.base.bridge, runtime: f.runtime)
        let request = try #require(try await f.router().request(f.base.review))
        _ = try await f.router().decide(request, id: UUID(), action: .approve, dispositions: [], reason: "합성 중단 검토")
        let preview = try await service.preview(f.base.review)
        let interrupted = WorkflowIntegration(bridge: f.base.bridge, runtime: f.runtime, checkpoint: { point in
            if case .afterCAS = point { throw WorkflowArtifactError.incomplete }
        })
        let index = try Data(contentsOf: f.base.base.git.repo.appendingPathComponent(".git/index"))
        try await CommandExecutionPolicy.$allowedTestExecutables.withValue([f.base.base.launcher.path]) {
            await #expect(throws: (any Error).self) { try await interrupted.apply(preview) }
            let snapshot = try #require(try await service.mergeStatus(f.base.review))
            #expect(snapshot.state == .branchOnly)
            #expect(try Data(contentsOf: f.base.base.git.repo.appendingPathComponent(".git/index")) == index)
            #expect(try await f.base.base.git.git(["rev-parse", "HEAD"]) == preview.candidate.commitOID)
            let restored = try await WorkflowArtifacts.openIntegration(project: f.base.base.git.project, plan: f.base.base.git.plan,
                directory: f.base.base.git.root.appendingPathComponent("artifacts"), lockDirectory: f.base.base.git.locks,
                intent: snapshot.intent, store: f.base.base.store)
            #expect(try await restored.observeIntegration(snapshot.intent, store: f.base.base.store) == snapshot)
            await #expect(throws: (any Error).self) {
                try await restored.exportCandidate(preview.candidate, allowedPaths: ["a.txt", "shared.txt"])
            }
            let originalJournal = try WorkflowMergeJournal.read(snapshot.intent, store: f.base.base.store)
            var uncertain = originalJournal
            uncertain.commands[0].process = nil; uncertain.commands[0].goRequested = false
            uncertain.commands[0].terminationConfirmed = false; uncertain.commands[0].exitCode = nil
            let journalFile = WorkflowMergeJournal.file(snapshot.intent, store: f.base.base.store)
            try RuntimeStoragePolicy.write(uncertain, at: journalFile)
            #expect(try await service.mergeStatus(f.base.review)?.state == .unknown)
            await #expect(throws: (any Error).self) { try await service.completeFiles(snapshot, reason: "미확인 실행 재시도 금지") }
            #expect(try Data(contentsOf: f.base.base.git.repo.appendingPathComponent(".git/index")) == index)
            try RuntimeStoragePolicy.write(originalJournal, at: journalFile)
            let done = try await service.completeFiles(snapshot, reason: "원래 파일과 자식 종료 확인 후 파일 갱신 승인")
            #expect(done.state == .applied)
            await #expect(throws: (any Error).self) { try await service.completeFiles(snapshot, reason: "중복 클릭") }
            #expect(try await f.base.base.git.git(["status", "--porcelain=v1"]) == "")
        }
        await f.runtime.shutdown()
    }

    @Test(arguments: ["unapproved", "dirty", "moved"])
    func workflowChangedTargetInvalidatesMergeApproval(change: String) async throws {
        let f = try await ReviewDecisionFixture.make(); defer { f.remove() }
        let service = WorkflowIntegration(bridge: f.base.bridge, runtime: f.runtime)
        if change != "unapproved" {
            let request = try #require(try await f.router().request(f.base.review))
            _ = try await f.router().decide(request, id: UUID(), action: .approve, dispositions: [], reason: "합성 검토")
        }
        let preview = try await service.preview(f.base.review)
        if change == "dirty" { try Data("user edit\n".utf8).write(to: f.base.base.git.repo.appendingPathComponent("shared.txt")) }
        if change == "moved" { try await f.base.base.git.git(["update-ref", "refs/heads/main", preview.candidate.commitOID, preview.target.expectedOID]) }
        await #expect(throws: (any Error).self) { try await service.apply(preview) }
        #expect(try await service.mergeStatus(f.base.review) == nil)
        await f.runtime.shutdown()
    }

}
