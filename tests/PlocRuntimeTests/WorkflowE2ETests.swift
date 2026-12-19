import Foundation
import PlocCore
import Testing
@testable import PlocRuntime

struct WorkflowE2ETests {
    @Test(arguments: ["pass", "fail", "timeout", "output"])
    func workflowE2EFailureRemainsMergedFailure(mode: String) async throws {
        let f = try await ReviewDecisionFixture.make(); defer { f.remove() }
        let base = f.base.base, repo = base.git.repo
        let executable = base.git.root.appendingPathComponent("e2e-check")
        let body = "#!/bin/sh\npwd\n/usr/bin/git rev-parse HEAD\ntest -f .git && test -f a.txt || exit 81\n" +
            (mode == "timeout" ? "/bin/sleep 5\n" : mode == "output" ? "printf '%20000s' x\n" : "exit \(mode == "fail" ? 7 : 0)\n")
        try Data(body.utf8).write(to: executable)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: executable.path)
        let runner = try WorkflowValidationRunner.openSynthetic(project: base.git.project, plan: base.git.plan,
            commands: [.init(id: "test", executable: base.validator, timeout: 5)], launcher: base.launcher,
            directory: base.git.root.appendingPathComponent("e2e-runner"), lockDirectory: base.git.locks,
            e2eCommand: .init(id: "e2e", executable: executable, timeout: mode == "timeout" ? 0.2 : 5))
        let service = WorkflowIntegration(bridge: f.base.bridge, runtime: f.runtime)
        let request = try #require(try await f.router().request(f.base.review))
        _ = try await f.router().decide(request, id: UUID(), action: .approve, dispositions: [], reason: "E2E 전용 후보 승인")
        let preview = try await service.preview(f.base.review)
        try await CommandExecutionPolicy.$allowedTestExecutables.withValue([base.launcher.path, executable.path]) {
            let merge = try await service.apply(preview)
            let hook = repo.appendingPathComponent(".git/hooks/post-checkout")
            try Data("#!/bin/sh\ntouch '\(repo.appendingPathComponent("hook-ran").path)'\n".utf8).write(to: hook)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: hook.path)
            let index = try Data(contentsOf: repo.appendingPathComponent(".git/index"))
            let bytes = try Data(contentsOf: repo.appendingPathComponent("a.txt"))
            #expect(try await runner.e2eStatus(merge.intent, store: base.store).state == .notRun)
            let result = try await runner.runE2E(merge, artifacts: base.artifacts, store: base.store)
            #expect(result.state == (mode == "pass" ? .passed : mode == "timeout" ? .timedOut : .failed), "failure=\(result.failure ?? "none") commands=\(result.commands)")
            #expect(result.targetPreserved == true)
            #expect(!FileManager.default.fileExists(atPath: repo.appendingPathComponent("hook-ran").path))
            if mode == "output" { #expect(result.commands.last?.truncated == true) }
            try #require(result.commands.count == 2, "commands=\(result.commands), failure=\(result.failure ?? "none")")
            let command = try #require(result.commands.last)
            #expect(command.terminationConfirmed && command.goRequested && command.process != nil)
            #expect(command.directory.path != repo.path)
            #expect(mode == "timeout" || String(decoding: command.stdout, as: UTF8.self).contains(preview.candidate.commitOID))
            #expect(try Data(contentsOf: repo.appendingPathComponent(".git/index")) == index)
            #expect(try Data(contentsOf: repo.appendingPathComponent("a.txt")) == bytes)
            #expect(try await service.mergeStatus(f.base.review)?.state == .applied)
            #expect(try await runner.e2eStatus(merge.intent, store: base.store) == result)
            await #expect(throws: (any Error).self) { try await runner.runE2E(merge, artifacts: base.artifacts, store: base.store) }
            // Existing candidate validation still requires the original base HEAD.
            await #expect(throws: (any Error).self) { try await base.artifacts.exportCandidate(preview.candidate, allowedPaths: ["a.txt", "shared.txt"]) }
        }
        await f.runtime.shutdown()
    }
}

extension WorkflowE2ETests {
    @Test(arguments: ["file", "index", "ref", "worktree", "executable", "after-run"])
    func workflowE2EExternalChangesNeverPassOrOverwrite(change: String) async throws {
        let f = try await E2EFixture.make(); defer { f.remove() }
        let originalIndex = try Data(contentsOf: f.repo.appendingPathComponent(".git/index"))
        let result = try await f.grant {
            try await f.runner.runE2E(f.merge, artifacts: f.base.base.base.artifacts, store: f.store) { point in
                let intentFile = WorkflowE2EIntent.file(f.merge.intent, root: f.root)
                guard try RuntimeStoragePolicy.exists(intentFile) else { return }
                let intent = try RuntimeStoragePolicy.read(WorkflowE2EIntent.self, at: intentFile)
                let journal = try WorkflowE2EJournal.read(intent)
                guard journal.commands.last?.kind == .validation else { return }
                let boundary = ["after-run", "stale"].contains(change) ? "resultSaved" : "beforeGO"
                guard String(describing: point) == boundary else { return }
                switch change {
                case "stale":
                    let record = try f.store.loadWorkflow(f.merge.intent.dispatch.workflowID)
                    try f.store.updateWorkflow(record.id, expectedRevision: record.revision) {
                        $0.execution?.retryAuthorizedAttemptIDs.insert(f.merge.intent.dispatch.attempt.id)
                    }
                case "index": try Data("external index".utf8).write(to: f.repo.appendingPathComponent(".git/index"))
                case "ref": try await f.base.base.base.git.git(["update-ref", "refs/heads/main", f.base.base.base.git.base])
                case "worktree": try Data("external".utf8).write(to: intent.worktree.appendingPathComponent("a.txt"))
                case "executable": try Data("#!/bin/sh\nexit 9\n".utf8).write(to: f.executable)
                default: try Data("external user bytes".utf8).write(to: f.repo.appendingPathComponent("a.txt"))
                }
            }
        }
        #expect(result.state == .failed, "\(result)")
        #expect(result.commands.last?.succeeded == (["after-run", "stale"].contains(change)))
        if ["file", "after-run"].contains(change) {
            #expect(try String(contentsOf: f.repo.appendingPathComponent("a.txt"), encoding: .utf8) == "external user bytes")
        }
        if change == "index" { #expect(try Data(contentsOf: f.repo.appendingPathComponent(".git/index")) == Data("external index".utf8)) }
        else { #expect(try Data(contentsOf: f.repo.appendingPathComponent(".git/index")) == originalIndex) }
        #expect(try await f.base.base.base.git.git(["rev-parse", "HEAD"]) == (change == "ref" ? f.base.base.base.git.base : f.merge.intent.candidate.commitOID))
        #expect(FileManager.default.fileExists(atPath: f.marker.path) == (["after-run", "stale"].contains(change)))
        await f.base.runtime.shutdown()
    }

    @Test func workflowE2EStaleAuthorityCannotPassAfterExitZero() async throws {
        try await workflowE2EExternalChangesNeverPassOrOverwrite(change: "stale")
    }

    @Test func workflowE2EMissingConfigurationNeverUsesCandidateValidation() async throws {
        let f = try await E2EFixture.make(); defer { f.remove() }
        let status = try await f.base.base.runner.e2eStatus(f.merge.intent, store: f.store)
        #expect(status.state == .notConfigured && status.commands.isEmpty)
        await #expect(throws: (any Error).self) {
            try await f.base.base.runner.runE2E(f.merge, artifacts: f.base.base.base.artifacts, store: f.store)
        }
        #expect(try await f.runner.e2eStatus(f.merge.intent, store: f.store).state == .notRun)
        await f.base.runtime.shutdown()
    }

    @Test(arguments: [false, true]) func workflowE2EPlanningWorkspaceRestoresAndRunsSeparateCommand(closeWhileRunning: Bool) async throws {
        let f = try await PlanningWorkspaceFixture.make(reviewStep: true); defer { f.git.remove() }
        var project = f.project
        let e2eStarted = f.git.root.appendingPathComponent("e2e-started")
        try Data("#!/bin/sh\nif [ \"$1\" = e2e ]; then touch \"$2\"; sleep 10; fi\nexit 0\n".utf8).write(to: project.commands[0].executable)
        project.e2eCommand = .init(id: "e2e", executable: project.commands[0].executable,
            arguments: closeWhileRunning ? ["e2e", e2eStarted.path] : [], timeout: 5)
        try RuntimeStoragePolicy.write(WorkflowWorkspaceLaunch(storageDirectory: f.storage, registrations: [], planningProjects: [project]), at: f.config)
        try await f.grant {
            var workspace = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.storage, syntheticConfiguration: f.config))
            do {
                let id = try await workspace.createWorkflow(projectID: project.id, goal: "정확한 반영 후 E2E 실행")
                try await workspace.generatePlan(id, revision: 0)
                let approval = try await workspace.planApproval(id, dispositions: [])
                let dispatch = try #require(try await workspace.prepareApprovedPlan(approval).first)
                let preparation = try RuntimeStoragePolicy.read(WorkflowArtifactPreparation.self,
                    at: f.storage.appendingPathComponent("Workflows/v1/artifacts/preparation-\(dispatch.attempt.id).json"))
                try await CommandExecutionPolicy.$allowedTestExecutables.withValue(CommandExecutionPolicy.allowedTestExecutables.union([preparation.space.directory.appendingPathComponent("provider.py").path])) {
                    try await workspace.submitPrepared(dispatch)
                    let deadline = ContinuousClock.now.advanced(by: .seconds(20))
                    while ContinuousClock.now < deadline {
                        let snapshot = try await workspace.snapshot()
                        if snapshot.commands.count == 2 && snapshot.commands.allSatisfy({ $0.submissionStarted && !$0.holdsProviderSlot }) { break }
                        try await Task.sleep(for: .milliseconds(25))
                    }
                    let detail = try await workspace.inspect(id)
                    let review = try #require(detail.reviews.first?.request)
                    try await workspace.decide(review, id: UUID(), action: .approve, dispositions: [], reason: "반영 전 원래 검토 승인")
                    let preview = try await workspace.changes(review.dispatch)
                    let merge = try await workspace.applyChanges(preview)
                    #expect(try await workspace.e2eStatus(merge.intent).state == .notRun)
                    await workspace.close()
                    workspace = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.storage, syntheticConfiguration: f.config))
                    let result: WorkflowE2ESnapshot
                    if closeWhileRunning {
                        let runningWorkspace = workspace
                        let pending = Task { try await runningWorkspace.runE2E(merge) }
                        let end = ContinuousClock.now.advanced(by: .seconds(20))
                        while !FileManager.default.fileExists(atPath: e2eStarted.path) && ContinuousClock.now < end {
                            try await Task.sleep(for: .milliseconds(25))
                        }
                        #expect(FileManager.default.fileExists(atPath: e2eStarted.path))
                        await workspace.close()
                        result = try await pending.value
                        #expect(result.state == .cancelled && result.commands.last?.terminationConfirmed == true, "\(result)")
                    } else {
                        result = try await workspace.runE2E(merge)
                        #expect(result.state == .passed, "\(result)")
                    }
                    #expect(result.targetPreserved == true)
                    await workspace.close()
                    workspace = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.storage, syntheticConfiguration: f.config))
                    #expect(try await workspace.e2eStatus(merge.intent) == result)
                    #expect(try await workspace.mergeStatus(review.dispatch)?.state == .applied)
                    #expect(try await workspace.inspect(id).issues.isEmpty)
                    #expect(try await workspace.snapshot().commands.count == 2)
                    await #expect(throws: (any Error).self) { try await workspace.runE2E(merge) }
                }
                await workspace.close()
            } catch { await workspace.close(); throw error }
        }
    }
}

struct E2EFixture {
    let base: ReviewDecisionFixture
    let runner: WorkflowValidationRunner
    let merge: WorkflowMergeSnapshot
    let executable: URL
    let command: WorkflowValidationCommand
    var store: WorkflowStore { base.base.base.store }
    var repo: URL { base.base.base.git.repo }
    var root: URL { base.base.base.git.root.appendingPathComponent("e2e-runner") }
    var marker: URL { base.base.base.git.root.appendingPathComponent("e2e-ran") }
    func remove() { base.remove() }
    func grant<T>(_ body: () async throws -> T) async rethrows -> T {
        try await CommandExecutionPolicy.$allowedTestExecutables.withValue([base.base.base.launcher.path, executable.path], operation: body)
    }
    static func make(mode: String = "pass") async throws -> Self {
        let f = try await ReviewDecisionFixture.make(), base = f.base.base
        let executable = base.git.root.appendingPathComponent("e2e-check")
        let marker = base.git.root.appendingPathComponent("e2e-ran")
        let ending = mode == "timeout" ? "/bin/sleep 5\n" : "exit \(mode == "fail" ? 7 : 0)\n"
        try Data(("#!/bin/sh\ntest -f .git && test -f a.txt || exit 81\nprintf 'ran\\n' >> '\(marker.path)'\npwd\n/usr/bin/git rev-parse HEAD\n" + ending).utf8).write(to: executable)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: executable.path)
        let command = WorkflowValidationCommand(id: "e2e", executable: executable, timeout: mode == "timeout" ? 0.2 : 5)
        let runner = try WorkflowValidationRunner.openSynthetic(project: base.git.project, plan: base.git.plan,
            commands: [.init(id: "test", executable: base.validator, timeout: 5)], launcher: base.launcher,
            directory: base.git.root.appendingPathComponent("e2e-runner"), lockDirectory: base.git.locks, e2eCommand: command)
        let request = try #require(try await f.router().request(f.base.review))
        _ = try await f.router().decide(request, id: UUID(), action: .approve, dispositions: [], reason: "E2E 합성 후보 승인")
        let service = WorkflowIntegration(bridge: f.base.bridge, runtime: f.runtime)
        let preview = try await service.preview(f.base.review)
        let merge = try await CommandExecutionPolicy.$allowedTestExecutables.withValue([base.launcher.path]) { try await service.apply(preview) }
        return .init(base: f, runner: runner, merge: merge, executable: executable, command: command)
    }
}

extension WorkflowE2ETests {
    @Test func workflowE2EPreparationPinsDirectoryBeforeGO() async throws {
        let f = try await E2EFixture.make(); defer { f.remove() }
        let result = try await f.grant {
            try await f.runner.runE2E(f.merge, artifacts: f.base.base.base.artifacts, store: f.store) { point in
                guard case .childPrepared = point else { return }
                let intent = try RuntimeStoragePolicy.read(WorkflowE2EIntent.self, at: WorkflowE2EIntent.file(f.merge.intent, root: f.root))
                guard try WorkflowE2EJournal.read(intent).commands.last?.kind == .worktree else { return }
                try FileManager.default.moveItem(at: intent.worktree, to: intent.worktree.appendingPathExtension("original"))
                try FileManager.default.createDirectory(at: intent.worktree, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
            }
        }
        #expect(result.state == .failed && result.commands.first?.goRequested == false, "\(result)")
        #expect(result.targetPreserved == true)
        #expect(!FileManager.default.fileExists(atPath: f.marker.path))
        await f.base.runtime.shutdown()
    }
}

extension WorkflowE2ETests {
    @Test func workflowE2ECancellationAfterIntentKeepsDistinctEvidence() async throws {
        let f = try await E2EFixture.make(); defer { f.remove() }
        let gate = E2ETestGate()
        let pending = Task {
            try await f.grant {
                try await f.runner.runE2E(f.merge, artifacts: f.base.base.base.artifacts, store: f.store) { point in
                    if case .intentSaved = point { await gate.hold() }
                }
            }
        }
        await gate.wait(); pending.cancel(); await gate.release()
        let result = try await pending.value
        #expect(result.state == .cancelled && result.commands.isEmpty && result.targetPreserved == true, "\(result)")
        #expect(try await f.runner.e2eStatus(f.merge.intent, store: f.store) == result)
        #expect(!FileManager.default.fileExists(atPath: f.marker.path))
        await f.base.runtime.shutdown()
    }
}
private actor E2ETestGate {
    var entered = false
    var ready: CheckedContinuation<Void, Never>?, pending: CheckedContinuation<Void, Never>?
    func hold() async {
        entered = true; ready?.resume(); ready = nil
        await withCheckedContinuation { pending = $0 }
    }
    func wait() async { if !entered { await withCheckedContinuation { ready = $0 } } }
    func release() { pending?.resume(); pending = nil }
}

extension WorkflowE2ETests {
    @Test func workflowE2EUnknownRunBlocksOtherValidationKinds() async throws {
        let f = try await E2EFixture.make(); defer { f.remove() }
        let base = f.base.base.base
        await #expect(throws: (any Error).self) {
            try await f.runner.runE2E(f.merge, artifacts: base.artifacts, store: f.store) { point in
                if case .intentSaved = point { throw WorkflowValidationError.incomplete }
            }
        }
        #expect(try await f.runner.e2eStatus(f.merge.intent, store: f.store).state == .incomplete)
        // Simulate an external tool returning the synthetic target to its original base.
        // The existing base check alone must not release this runner's unknown E2E slot.
        try await base.git.git(["update-ref", "refs/heads/main", base.git.base, f.merge.intent.candidate.commitOID])
        try await base.git.git(["read-tree", "-m", "-u", f.merge.intent.candidate.commitOID, base.git.base])
        let id = UUID()
        await CommandExecutionPolicy.$allowedTestExecutables.withValue([base.launcher.path, base.validator.path]) {
            await #expect(throws: (any Error).self) {
                try await f.runner.run(id: id, artifactID: f.base.base.producer.attempt.id, validationID: "test", artifacts: base.artifacts)
            }
        }
        #expect(!FileManager.default.fileExists(atPath: f.root.appendingPathComponent("validation-\(id).json").path))
        await f.base.runtime.shutdown()
    }
}
