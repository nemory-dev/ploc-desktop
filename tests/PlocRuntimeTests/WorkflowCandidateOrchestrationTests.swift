import Foundation
import PlocCore
import Testing
@testable import PlocRuntime

struct WorkflowCandidateOrchestrationTests {
    @Test(arguments: [false, true])
    func workflowCandidateAutomaticallySelectsChecksAndPreservesFailedEvidence(fail: Bool) async throws {
        let f = try await CandidateOrchestrationFixture.make(fail: fail); defer { f.remove() }
        let prepared = try await f.grant { try await f.orchestrator().prepareCandidateReview(f.review) }
        let runs = try #require(prepared.candidateValidations)
        let encoded = try WorkflowDigest.encode(prepared)
        #expect(prepared.manualPrompt == nil && !String(decoding: encoded, as: UTF8.self).contains("manualPrompt"))
        #expect(runs.map(\.validationID) == ["review"])
        #expect(runs.allSatisfy { $0.terminationConfirmed && $0.artifact.attemptID == f.review.attempt.id })
        #expect(try runs[0].evidence.passed == !fail)
        #expect(try await f.orchestrator().prepareCandidateReview(f.review) == prepared)
        #expect(try String(contentsOf: f.count, encoding: .utf8) == "run\n")
        #expect(try f.base.store.loadWorkflow(f.review.workflowID).execution?.results.count == 1)
        #expect(try f.base.store.loadWorkflow(f.review.workflowID).attempts.last?.runtime == nil)
        #expect(try f.base.store.commands(workflowID: f.review.workflowID).last?.submissionStarted == false)
        await f.runtime.shutdown()
    }

    @Test(arguments: ["selection", "intent", "submission", "returned", "result", "preparation", "prepared"])
    func workflowCandidateInterruptionKeepsOriginalSelection(boundary: String) async throws {
        let f = try await CandidateOrchestrationFixture.make(); defer { f.remove() }
        let interrupted = f.orchestrator { point in
            switch point {
            case .selectionSaved where boundary == "selection", .intentSaved where boundary == "intent",
                 .submissionStarted where boundary == "submission", .validationSaved where boundary == "result",
                 .validationReturned where boundary == "returned", .preparationSaved where boundary == "prepared",
                 .beforeCompletion where boundary == "preparation": throw WorkflowError.conflict
            default: break
            }
        }
        await #expect(throws: WorkflowError.conflict) { try await f.grant { try await interrupted.prepareCandidateReview(f.review) } }
        let selected = try Data(contentsOf: f.selection)
        let countBefore = try? String(contentsOf: f.count, encoding: .utf8)
        if ["selection", "submission"].contains(boundary) {
            await #expect(throws: (any Error).self) { try await f.grant { try await f.orchestrator().prepareCandidateReview(f.review) } }
            #expect((try? String(contentsOf: f.count, encoding: .utf8)) == countBefore)
        } else {
            let prepared = try await f.grant { try await f.orchestrator().prepareCandidateReview(f.review) }
            #expect(prepared.candidateValidations?.count == 1)
            #expect(try String(contentsOf: f.count, encoding: .utf8) == "run\n")
        }
        #expect(try Data(contentsOf: f.selection) == selected)
        await f.runtime.shutdown()
    }

    @Test(arguments: ["missing-progress", "corrupt-progress", "missing-selection", "changed-instructions", "changed-paths"])
    func workflowCandidateCannotReplaceLostOrChangedSelection(mode: String) async throws {
        let f = try await CandidateOrchestrationFixture.make(); defer { f.remove() }
        let interrupted = f.orchestrator { point in if case .intentSaved = point { throw WorkflowError.conflict } }
        await #expect(throws: WorkflowError.conflict) { try await interrupted.prepareCandidateReview(f.review) }
        let selected = try Data(contentsOf: f.selection)
        if mode == "missing-progress" { try FileManager.default.removeItem(at: f.progress) }
        if mode == "corrupt-progress" { try Data("{}".utf8).write(to: f.progress) }
        if mode == "missing-selection" { try FileManager.default.removeItem(at: f.selection) }
        let bridge = WorkflowArtifactBridge(store: f.base.store, artifacts: f.base.artifacts, runner: f.runner,
            allowedPaths: mode == "changed-paths" ? ["shared.txt", "a.txt", "provider.py"] : ["shared.txt", "a.txt"],
            instructions: mode == "changed-instructions" ? [.init(id: "required", version: 2, text: "Changed")] : DocumentBridgeFixture.instructions)
        let resumed = WorkflowArtifactOrchestrator(bridge: bridge, runtime: f.runtime, coordinator: f.coordinator)
        await #expect(throws: (any Error).self) { try await f.grant { try await resumed.prepareCandidateReview(f.review) } }
        #expect(!FileManager.default.fileExists(atPath: f.count.path))
        if mode != "missing-selection" { #expect(try Data(contentsOf: f.selection) == selected) }
        await f.runtime.shutdown()
    }

    @Test(arguments: ["stale", "provider-submitted"])
    func workflowCandidateChecksCurrentSelectionBeforeRunnerGO(mode: String) async throws {
        let f = try await CandidateOrchestrationFixture.make(); defer { f.remove() }
        let interrupted = f.orchestrator { point in
            if case .submissionStarted = point {
                if mode == "provider-submitted" {
                    try f.base.store.markSubmissionStarted(f.review.attempt.commandID, expectedRevision: 0)
                } else {
                    let w = try f.base.store.loadWorkflow(f.review.workflowID)
                    try f.base.store.updateWorkflow(w.id, expectedRevision: w.revision) { $0.execution?.invalidatedAttemptIDs.insert(f.review.attempt.id) }
                }
            }
        }
        await #expect(throws: (any Error).self) { try await f.grant { try await interrupted.prepareCandidateReview(f.review) } }
        #expect(!FileManager.default.fileExists(atPath: f.count.path))
        let progress = try RuntimeStoragePolicy.read(WorkflowCandidateValidationSelection.self, at: f.progress)
        #expect(progress.validations[0].submissionStarted && progress.validations[0].resultDigest == nil)
        #expect(try await f.runner.candidateResult(id: progress.validations[0].id) == nil)
        await f.runtime.shutdown()
    }

    @Test(arguments: [false, true])
    func workflowCandidateMissingOrCorruptRunnerResultNeverReruns(corrupt: Bool) async throws {
        let f = try await CandidateOrchestrationFixture.make(); defer { f.remove() }
        let interrupted = f.orchestrator { point in if case .validationSaved = point { throw WorkflowError.conflict } }
        await #expect(throws: WorkflowError.conflict) { try await f.grant { try await interrupted.prepareCandidateReview(f.review) } }
        let progress = try RuntimeStoragePolicy.read(WorkflowCandidateValidationSelection.self, at: f.progress)
        let file = f.base.git.root.appendingPathComponent("candidate-runner/validation-\(progress.validations[0].id).json")
        if corrupt { try Data("{}".utf8).write(to: file) }
        else { try FileManager.default.removeItem(at: file) }
        await #expect(throws: (any Error).self) { try await f.grant { try await f.orchestrator().prepareCandidateReview(f.review) } }
        #expect(try String(contentsOf: f.count, encoding: .utf8) == "run\n")
        #expect(try RuntimeStoragePolicy.read(WorkflowCandidateValidationSelection.self, at: f.progress) == progress)
        await f.runtime.shutdown()
    }

    @Test(arguments: ["cancel", "stop", "invalidate"])
    func workflowCandidateOwnedRunStopsAndSerializesOrchestrators(mode: String) async throws {
        let f = try await CandidateOrchestrationFixture.make(slow: true); defer { f.remove() }
        let signal = CandidateSubmissionSignal()
        let orchestrator = f.orchestrator { point in if case .submissionStarted = point { await signal.resolve(true) } }
        try await f.grant {
            let task = Task {
                do {
                    let result = try await orchestrator.prepareCandidateReview(f.review)
                    await signal.resolve(false); return result
                } catch { await signal.resolve(false); throw error }
            }
            let submitted = await signal.wait()
            if !submitted { _ = try await task.value }
            try #require(submitted)
            let selected = try RuntimeStoragePolicy.read(WorkflowCandidateValidationSelection.self, at: f.progress)
            let id = try #require(selected.validations.first?.id)
            let preparationStarted = ContinuousClock.now
            let preparationDeadline = preparationStarted.advanced(by: .seconds(30))
            var state = try await f.runner.state(id: id)
            while (state == nil || state == .intent), ContinuousClock.now < preparationDeadline {
                try await Task.sleep(for: .milliseconds(10))
                state = try await f.runner.state(id: id)
            }
            let prepared = state == .prepared || state == .running || state == .finished
            if !prepared { task.cancel(); _ = try? await task.value }
            try #require(prepared, "runner snapshot 준비: state=\(String(describing: state)), elapsed=\(ContinuousClock.now - preparationStarted)")
            // Git snapshot preparation precedes the five-second child execution observation.
            let deadline = ContinuousClock.now.advanced(by: .seconds(5))
            while !FileManager.default.fileExists(atPath: f.count.path), ContinuousClock.now < deadline {
                try await Task.sleep(for: .milliseconds(10))
            }
            let started = FileManager.default.fileExists(atPath: f.count.path)
            if !started { task.cancel(); _ = try? await task.value }
            try #require(started, "runner 준비 후 실행 관측: state=\(String(describing: state))")
            await #expect(throws: WorkflowError.conflict) { try await orchestrator.prepareCandidateReview(f.review) }
            await #expect(throws: (any Error).self) { try await f.orchestrator().prepareCandidateReview(f.review) }
            await #expect(throws: (any Error).self) { try await f.orchestrator().finalizePending(workflowID: f.review.workflowID) }
            if mode == "cancel" { task.cancel() }
            else if mode == "stop" {
                try await f.coordinator.stop(f.review.workflowID, expectedRevision: f.base.store.loadWorkflow(f.review.workflowID).revision)
            } else {
                let w = try f.base.store.loadWorkflow(f.review.workflowID)
                try f.base.store.updateWorkflow(w.id, expectedRevision: w.revision) { $0.execution?.invalidatedAttemptIDs.insert(f.review.attempt.id) }
            }
            if mode == "cancel" { await #expect(throws: CancellationError.self) { try await task.value } }
            else { await #expect(throws: (any Error).self) { try await task.value } }
        }
        let progress = try RuntimeStoragePolicy.read(WorkflowCandidateValidationSelection.self, at: f.progress)
        let result = try #require(try await f.runner.candidateResult(id: progress.validations[0].id))
        #expect(result.terminationConfirmed)
        #expect(try !result.evidence.passed)
        #expect(try String(contentsOf: f.count, encoding: .utf8) == "run\n")
        #expect(try !RuntimeStoragePolicy.exists(f.base.store.directory.appendingPathComponent("artifacts/review-preparation-\(f.review.attempt.id).json")))
        await f.runtime.shutdown()
    }

    @Test func workflowCandidateSelectionPinsRunnerEvenForDocumentOnlyCandidate() async throws {
        let f = try await CandidateOrchestrationFixture.make(producerRole: .planning); defer { f.remove() }
        let interrupted = f.orchestrator { point in if case .intentSaved = point { throw WorkflowError.conflict } }
        await #expect(throws: WorkflowError.conflict) { try await interrupted.prepareCandidateReview(f.review) }
        let runner = try WorkflowValidationRunner.openSynthetic(project: f.base.git.project, plan: f.base.git.plan,
            commands: [.init(id: "review", executable: f.executable, arguments: [f.count.path], timeout: 6)],
            launcher: f.base.launcher, directory: f.base.git.root.appendingPathComponent("replacement-runner"), lockDirectory: f.base.git.locks)
        let bridge = WorkflowArtifactBridge(store: f.base.store, artifacts: f.base.artifacts, runner: runner,
            allowedPaths: ["shared.txt"], instructions: DocumentBridgeFixture.instructions,
            documentContracts: [DocumentBridgeFixture.contract(.planning)])
        let resumed = WorkflowArtifactOrchestrator(bridge: bridge, runtime: f.runtime, coordinator: f.coordinator)
        await #expect(throws: (any Error).self) { try await f.grant { try await resumed.prepareCandidateReview(f.review) } }
        await #expect(throws: (any Error).self) { try await resumed.candidateRecovery(workflowID: f.review.workflowID, attemptID: f.review.attempt.id) }
        #expect(!FileManager.default.fileExists(atPath: f.count.path))
        await f.runtime.shutdown()
    }
}

extension WorkflowCandidateOrchestrationTests {
    @Test func workflowCandidateBridgeCannotBypassOriginalOrchestrationSelection() async throws {
        let f = try await CandidateOrchestrationFixture.make(); defer { f.remove() }
        let interrupted = f.orchestrator { point in if case .submissionStarted = point { throw WorkflowError.conflict } }
        await #expect(throws: WorkflowError.conflict) { try await interrupted.prepareCandidateReview(f.review) }
        let original = try Data(contentsOf: f.selection)
        let target = try await f.bridge.candidateValidationTarget(f.review)
        let alternate = try await f.grant {
            try await f.runner.runCandidate(id: UUID(), target: target, validationID: "review", artifacts: f.base.artifacts)
        }
        await #expect(throws: (any Error).self) { try await f.bridge.prepareReview(f.review, validationRunIDs: [alternate.id]) }
        await #expect(throws: (any Error).self) { try await f.bridge.prepareReview(f.review) }
        #expect(try !RuntimeStoragePolicy.exists(f.base.store.directory.appendingPathComponent("artifacts/review-preparation-\(f.review.attempt.id).json")))
        #expect(try Data(contentsOf: f.selection) == original)
        await f.runtime.shutdown()
    }

    @Test(arguments: ["selection", "progress"])
    func workflowCandidateReviewGORequiresOriginalOrchestrationRecord(file: String) async throws {
        let f = try await CandidateOrchestrationFixture.make(); defer { f.remove() }
        let prepared = try await f.grant { try await f.orchestrator().prepareCandidateReview(f.review) }
        try FileManager.default.removeItem(at: file == "selection" ? f.selection : f.progress)
        #expect(throws: (any Error).self) { try prepared.validateCurrent(store: f.base.store) }
        await f.runtime.shutdown()
    }
}

struct CandidateOrchestrationFixture {
    let base: DocumentBridgeFixture
    let runner: WorkflowValidationRunner
    let bridge: WorkflowArtifactBridge
    let runtime: WorkflowRuntimeBinding
    let coordinator: WorkflowCoordinator
    let producer: WorkflowDispatch
    let review: WorkflowDispatch
    let executable: URL
    var count: URL { base.git.root.appendingPathComponent("candidate-count") }
    var selection: URL { base.store.directory.appendingPathComponent("artifacts/candidate-selection-\(review.attempt.id).json") }
    var progress: URL { base.store.directory.appendingPathComponent("finalization/candidate-\(review.attempt.id).json") }
    func orchestrator(checkpoint: @escaping @Sendable (WorkflowFinalizationCheckpoint) async throws -> Void = { _ in }) -> WorkflowArtifactOrchestrator {
        .init(bridge: bridge, runtime: runtime, coordinator: coordinator, checkpoint: checkpoint)
    }
    func grant<T>(_ body: () async throws -> T) async rethrows -> T {
        try await CommandExecutionPolicy.$allowedTestExecutables.withValue([executable.path, base.validator.path, base.launcher.path], operation: body)
    }
    func remove() { base.remove() }
    static func make(fail: Bool = false, validationIDs: [String] = ["review"], slow: Bool = false,
                     producerRole: WorkflowRole = .implementation) async throws -> Self {
        let code = WorkflowStep(role: producerRole, allowedPaths: producerRole == .implementation ? ["a.txt"] : ["."],
            validationIDs: producerRole == .implementation ? ["test"] : ["document"])
        let reviewStep = WorkflowStep(role: .review, dependencies: [code.id], allowedPaths: ["."], validationIDs: validationIDs)
        let base = try await DocumentBridgeFixture.make(steps: [code, reviewStep])
        let executable = base.git.root.appendingPathComponent("candidate-check")
        let script = slow ? "#!/Library/Developer/CommandLineTools/usr/bin/python3\nimport pathlib,sys,time\np=pathlib.Path(sys.argv[1])\np.write_text('run\\n')\ntime.sleep(15)\np.write_text('run\\nfinished\\n')\n" :
            "#!/bin/sh\nprintf 'run\\n' >> \"$1\"\n" + (fail ? "exit 7\n" : "test -f a.txt\n")
        try Data(script.utf8).write(to: executable)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: executable.path)
        let commands: [WorkflowValidationCommand] = [.init(id: "test", executable: base.validator, timeout: 5)] +
            validationIDs.map { .init(id: $0, executable: executable, arguments: [base.git.root.appendingPathComponent("candidate-count").path], timeout: slow ? 20 : 5) }
        let runner = try WorkflowValidationRunner.openSynthetic(project: base.git.project, plan: base.git.plan,
            commands: commands, launcher: base.launcher, directory: base.git.root.appendingPathComponent("candidate-runner"), lockDirectory: base.git.locks)
        let bridge = WorkflowArtifactBridge(store: base.store, artifacts: base.artifacts, runner: runner,
            allowedPaths: producerRole == .implementation ? ["shared.txt", "a.txt"] : ["shared.txt"], instructions: DocumentBridgeFixture.instructions,
            documentContracts: [DocumentBridgeFixture.contract(.planning)])
        let runtime = try base.binding(), coordinator = try WorkflowCoordinator(store: base.store, driver: runtime)
        try await base.activate(coordinator)
        let producer = try base.reserve(), input = try await bridge.prepare(producer)
        try await base.execute(runtime, producer, input)
        let finalizer = WorkflowArtifactOrchestrator(bridge: bridge, runtime: runtime, coordinator: coordinator)
        let report = try await WorkflowOrchestrationTests.grant(base) { try await finalizer.finalizePending(workflowID: producer.workflowID) }
        try #require(report.completedAttemptIDs == [producer.attempt.id])
        let review = try #require(try base.store.reserveNext(now: Date()))
        return .init(base: base, runner: runner, bridge: bridge, runtime: runtime, coordinator: coordinator,
            producer: producer, review: review, executable: executable)
    }
}

private actor CandidateSubmissionSignal {
    private var result: Bool?
    private var waiters: [CheckedContinuation<Bool, Never>] = []
    func resolve(_ value: Bool) {
        guard result == nil else { return }
        result = value
        let pending = waiters; waiters.removeAll()
        for waiter in pending { waiter.resume(returning: value) }
    }
    func wait() async -> Bool {
        if let result { return result }
        return await withCheckedContinuation { waiters.append($0) }
    }
}
