import Foundation
import PlocCore
import PlocRuntimeProtocol
import Testing
@testable import PlocRuntime

struct WorkflowOrchestrationTests {
    @Test func workflowStopAtFinalizationBoundaryPreservesValidationWithoutPublishingResult() async throws {
        let f = try await Self.code(); defer { f.remove() }
        let runtime = try f.binding(), coordinator = try WorkflowCoordinator(store: f.store, driver: runtime)
        try await f.activate(coordinator)
        let d = try f.reserve(), p = try await f.bridge.prepare(d)
        try await f.execute(runtime, d, p)
        let orchestrator = WorkflowArtifactOrchestrator(bridge: f.bridge, runtime: runtime, coordinator: coordinator) { point in
            if case .beforeCompletion = point {
                try await coordinator.stop(d.workflowID, expectedRevision: f.store.loadWorkflow(d.workflowID).revision)
            }
        }
        let during = try await Self.grant(f) { try await orchestrator.finalizePending(workflowID: d.workflowID) }
        let saved = try Self.record(f, d)
        let validation = try #require(saved.validations.first)
        #expect(try await f.runner.result(id: validation.id)?.terminationConfirmed == true)
        let stopped = try f.store.loadWorkflow(d.workflowID), commands = try f.store.commands(workflowID: d.workflowID)
        #expect(stopped.state == .cancelled && stopped.execution?.results.isEmpty == true)
        #expect(commands.count == 1 && commands.first?.recovery == .terminationObserved)
        let after = try await orchestrator.finalizePending(workflowID: d.workflowID)
        for report in [during, after] {
            #expect(report.completedAttemptIDs.isEmpty)
            let failure = try #require(report.failures.first)
            #expect(failure.attemptID == d.attempt.id)
            #expect(failure.error is WorkflowExecutionStopped)
        }
        #expect(try Self.record(f, d) == saved)
        #expect(try f.store.loadWorkflow(d.workflowID) == stopped)
        #expect(try f.store.commands(workflowID: d.workflowID) == commands)
        await runtime.shutdown()
    }

    @Test func workflowAutomaticallyFinalizesCodeWithOriginalValidationIDs() async throws {
        let f = try await DocumentBridgeFixture.make(steps: [
            .init(role: .implementation, allowedPaths: ["a.txt"], validationIDs: ["test"])
        ]); defer { f.remove() }
        let runtime = try f.binding(), coordinator = try WorkflowCoordinator(store: f.store, driver: runtime)
        try await f.activate(coordinator)
        let d = try f.reserve(), p = try await f.bridge.prepare(d)
        try await f.execute(runtime, d, p)
        let orchestrator = WorkflowArtifactOrchestrator(bridge: f.bridge, runtime: runtime, coordinator: coordinator)
        let report = try await CommandExecutionPolicy.$allowedTestExecutables.withValue([f.validator.path, f.launcher.path]) {
            try await orchestrator.finalizePending(workflowID: d.workflowID)
        }
        #expect(report.failures.isEmpty)
        #expect(report.completedAttemptIDs == [d.attempt.id])
        let w = try f.store.loadWorkflow(d.workflowID)
        #expect(w.attempts.first?.outcome == .succeeded)
        let completion = try RuntimeStoragePolicy.read(WorkflowArtifactCompletionRecord.self,
            at: f.store.directory.appendingPathComponent("artifacts/completion-\(d.attempt.id).json"))
        let selected = try #require(completion.validationRuns.first)
        let result = try #require(try await f.runner.result(id: selected.id))
        let digest = try WorkflowDigest.hash(WorkflowDigest.encode(result))
        #expect(selected.digest == digest)
        #expect(result.evidence.passed)
        let files = try FileManager.default.contentsOfDirectory(atPath: f.git.root.appendingPathComponent("validation").path)
        #expect(files.filter { $0.hasPrefix("validation-") }.count == 1)
        #expect(try await orchestrator.finalizePending(workflowID: d.workflowID).completedAttemptIDs.isEmpty)
        #expect(try f.store.loadWorkflow(d.workflowID).state == .running)
        await runtime.shutdown()
    }
    @Test(arguments: ["submission", "result", "completion"])
    func workflowFinalizationReopenNeverResubmitsSelectedValidation(boundary: String) async throws {
        let f = try await Self.code(); defer { f.remove() }
        let runtime = try f.binding(), coordinator = try WorkflowCoordinator(store: f.store, driver: runtime)
        try await f.activate(coordinator)
        let d = try f.reserve(), p = try await f.bridge.prepare(d)
        try await f.execute(runtime, d, p)
        let first = WorkflowArtifactOrchestrator(bridge: f.bridge, runtime: runtime, coordinator: coordinator, checkpoint: { point in
            switch point {
            case .submissionStarted where boundary == "submission", .validationSaved where boundary == "result", .beforeCompletion where boundary == "completion":
                throw WorkflowError.conflict
            default: break
            }
        })
        let report = try await Self.grant(f) { try await first.finalizePending(workflowID: d.workflowID) }
        #expect(report.failures.count == 1)
        #expect(try f.store.loadWorkflow(d.workflowID).execution?.results.isEmpty == true)
        let original = try Self.record(f, d)
        let id = try #require(original.validations.first?.id)
        let saved = try await f.runner.result(id: id)
        #expect((saved == nil) == (boundary == "submission"))
        await runtime.shutdown()
        let reopened = try f.binding(), restored = try WorkflowCoordinator(store: f.store, driver: reopened)
        let second = WorkflowArtifactOrchestrator(bridge: f.bridge, runtime: reopened, coordinator: restored)
        // No execution permission is granted on reopen; only original durable evidence can be used.
        let next = try await second.finalizePending(workflowID: d.workflowID)
        #expect(next.completedAttemptIDs == (boundary == "submission" ? [] : [d.attempt.id]))
        #expect(next.failures.count == (boundary == "submission" ? 1 : 0))
        #expect(try Self.record(f, d) == original)
        #expect(try await f.runner.result(id: id) == saved)
        await reopened.shutdown()
    }

    @Test func workflowFinalizationStopsStaleValidationBeforeExecution() async throws {
        let f = try await Self.code(); defer { f.remove() }
        let runtime = try f.binding(), coordinator = try WorkflowCoordinator(store: f.store, driver: runtime)
        try await f.activate(coordinator)
        let d = try f.reserve(), p = try await f.bridge.prepare(d)
        try await f.execute(runtime, d, p)
        let orchestrator = WorkflowArtifactOrchestrator(bridge: f.bridge, runtime: runtime, coordinator: coordinator, checkpoint: { point in
            if case .submissionStarted = point {
                let w = try f.store.loadWorkflow(d.workflowID)
                try f.store.updateWorkflow(w.id, expectedRevision: w.revision) { $0.execution?.invalidatedAttemptIDs.insert(d.attempt.id) }
            }
        })
        let report = try await Self.grant(f) { try await orchestrator.finalizePending(workflowID: d.workflowID) }
        #expect(report.failures.count == 1)
        let id = try #require(Self.record(f, d).validations.first?.id)
        let result = try await f.runner.result(id: id)
        #expect(result?.process == nil)
        #expect(result?.evidence.passed != true)
        #expect(try f.store.loadWorkflow(d.workflowID).execution?.results.isEmpty == true)
        await runtime.shutdown()
    }

    @Test func workflowFinalizationUsesFullDocumentAndKeepsReviewPending() async throws {
        let document = WorkflowStep(role: .planning, allowedPaths: ["."], validationIDs: ["document"])
        let code = WorkflowStep(role: .implementation, dependencies: [document.id], allowedPaths: ["a.txt"], validationIDs: ["test"])
        let review = WorkflowStep(role: .review, dependencies: [code.id], allowedPaths: ["."], validationIDs: ["review"])
        let f = try await DocumentBridgeFixture.make(steps: [document, code, review]); defer { f.remove() }
        let runtime = try f.binding(), coordinator = try WorkflowCoordinator(store: f.store, driver: runtime)
        try await f.activate(coordinator)
        let orchestrator = WorkflowArtifactOrchestrator(bridge: f.bridge, runtime: runtime, coordinator: coordinator)
        for _ in 0..<2 {
            let d = try f.reserve(), p = try await f.bridge.prepare(d)
            try await f.execute(runtime, d, p)
            let report = try await Self.grant(f) { try await orchestrator.finalizePending(workflowID: d.workflowID) }
            #expect(report.failures.isEmpty)
            #expect(report.completedAttemptIDs == [d.attempt.id])
            if d.attempt.role == .planning {
                let artifact = try await f.artifacts.document(id: d.attempt.id)
                #expect(artifact.document.sections.first!.text.utf8.count > 4096)
                #expect(artifact.inputOID == f.git.base)
            }
        }
        let reservedReview = try f.reserve()
        #expect(reservedReview.attempt.role == .review)
        let report = try await orchestrator.finalizePending(workflowID: reservedReview.workflowID)
        #expect(report.completedAttemptIDs.isEmpty && report.failures.isEmpty)
        let w = try f.store.loadWorkflow(reservedReview.workflowID)
        #expect(w.execution?.results.count == 2)
        #expect(w.attempts.last?.outcome == .unknown)
        #expect(w.state == .running)
        await runtime.shutdown()
    }

    @Test func workflowFinalizationRecordsMalformedDocumentFailure() async throws {
        let f = try await DocumentBridgeFixture.make(response: "not a document", steps: [.init(role: .planning, allowedPaths: ["."], validationIDs: ["document"])]); defer { f.remove() }
        let runtime = try f.binding(), coordinator = try WorkflowCoordinator(store: f.store, driver: runtime)
        try await f.activate(coordinator)
        let d = try f.reserve(), p = try await f.bridge.prepare(d)
        try await f.execute(runtime, d, p)
        let orchestrator = WorkflowArtifactOrchestrator(bridge: f.bridge, runtime: runtime, coordinator: coordinator)
        let report = try await orchestrator.finalizePending(workflowID: d.workflowID)
        #expect(report.failures.isEmpty && report.completedAttemptIDs == [d.attempt.id])
        let w = try f.store.loadWorkflow(d.workflowID)
        #expect(w.attempts.first?.outcome == .failed)
        #expect(w.execution?.results.first?.artifact == nil)
        await runtime.shutdown()
    }


    @Test(arguments: ["invalidated", "stop", "cancel"])
    func workflowFinalizationStopsOwnedValidationWhenNoLongerCurrent(mode: String) async throws {
        let f = try await Self.code(); defer { f.remove() }
        let ready = f.git.root.appendingPathComponent("validator-ready"), escaped = f.git.root.appendingPathComponent("validator-finished")
        let executable = f.git.root.appendingPathComponent("slow-validator")
        try Data("#!/Library/Developer/CommandLineTools/usr/bin/python3\nimport pathlib,sys,time\npathlib.Path(sys.argv[1]).write_text('ready')\ntime.sleep(4)\npathlib.Path(sys.argv[2]).write_text('finished')\n".utf8).write(to: executable)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: executable.path)
        let runner = try WorkflowValidationRunner.openSynthetic(project: f.git.project, plan: f.git.plan,
            commands: [.init(id: "test", executable: executable, arguments: [ready.path, escaped.path], timeout: 8)],
            launcher: f.launcher, directory: f.git.root.appendingPathComponent("slow-validation"), lockDirectory: f.git.locks)
        let bridge = WorkflowArtifactBridge(store: f.store, artifacts: f.artifacts, runner: runner,
            allowedPaths: ["shared.txt"], instructions: DocumentBridgeFixture.instructions)
        let runtime = try f.binding(), coordinator = try WorkflowCoordinator(store: f.store, driver: runtime)
        try await f.activate(coordinator)
        let d = try f.reserve(), p = try await bridge.prepare(d)
        try await f.execute(runtime, d, p)
        let submitted = FinalizationSubmissionSignal()
        let orchestrator = WorkflowArtifactOrchestrator(bridge: bridge, runtime: runtime, coordinator: coordinator, checkpoint: { point in
            if case .submissionStarted = point { await submitted.resolve(true) }
        })
        try await CommandExecutionPolicy.$allowedTestExecutables.withValue([executable.path, f.launcher.path]) {
            let task = Task {
                do {
                    let report = try await orchestrator.finalizePending(workflowID: d.workflowID)
                    await submitted.resolve(false); return report
                } catch {
                    await submitted.resolve(false); throw error
                }
            }
            // Artifact finalization precedes submission; it is not part of the child startup wait.
            let reached = await submitted.wait()
            if !reached { _ = try await task.value }
            try #require(reached)
            let deadline = ContinuousClock.now.advanced(by: .seconds(10))
            while !FileManager.default.fileExists(atPath: ready.path), ContinuousClock.now < deadline {
                try await Task.sleep(for: .milliseconds(10))
            }
            let didStart = FileManager.default.fileExists(atPath: ready.path)
            if !didStart { task.cancel(); _ = try? await task.value }
            try #require(didStart)
            await #expect(throws: WorkflowError.conflict) { try await orchestrator.finalizePending(workflowID: d.workflowID) }
            let concurrent = WorkflowArtifactOrchestrator(bridge: bridge, runtime: runtime, coordinator: coordinator)
            await #expect(throws: (any Error).self) { try await concurrent.finalizePending(workflowID: d.workflowID) }
            if mode == "cancel" { task.cancel() }
            else if mode == "stop" {
                try await coordinator.stop(d.workflowID, expectedRevision: f.store.loadWorkflow(d.workflowID).revision)
            } else {
                let w = try f.store.loadWorkflow(d.workflowID)
                try f.store.updateWorkflow(w.id, expectedRevision: w.revision) { $0.execution?.invalidatedAttemptIDs.insert(d.attempt.id) }
            }
            if mode == "cancel" { await #expect(throws: CancellationError.self) { try await task.value } }
            else { #expect(try await task.value.failures.count == 1) }
        }
        #expect(!FileManager.default.fileExists(atPath: escaped.path))
        let id = try #require(Self.record(f, d).validations.first?.id)
        let result = try #require(try await runner.result(id: id))
        #expect(!result.evidence.passed)
        #expect(result.terminationConfirmed)
        #expect(try f.store.loadWorkflow(d.workflowID).execution?.results.isEmpty == true)
        await runtime.shutdown()
    }


    @Test func workflowFinalizationPreservesEveryRequiredCheckIncludingFailures() async throws {
        let f = try await DocumentBridgeFixture.make(steps: [.init(role: .implementation, allowedPaths: ["a.txt"], validationIDs: ["z-pass", "a-fail"])]); defer { f.remove() }
        let executable = f.git.root.appendingPathComponent("multi-validator")
        try Data("#!/bin/sh\n[ \"$1\" = pass ]\n".utf8).write(to: executable)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: executable.path)
        let runner = try WorkflowValidationRunner.openSynthetic(project: f.git.project, plan: f.git.plan,
            commands: [.init(id: "z-pass", executable: executable, arguments: ["pass"], timeout: 5),
                       .init(id: "a-fail", executable: executable, arguments: ["fail"], timeout: 5)],
            launcher: f.launcher, directory: f.git.root.appendingPathComponent("multi-validation"), lockDirectory: f.git.locks)
        let bridge = WorkflowArtifactBridge(store: f.store, artifacts: f.artifacts, runner: runner,
            allowedPaths: ["shared.txt"], instructions: DocumentBridgeFixture.instructions)
        let runtime = try f.binding(), coordinator = try WorkflowCoordinator(store: f.store, driver: runtime)
        try await f.activate(coordinator)
        let d = try f.reserve(), p = try await bridge.prepare(d)
        try await f.execute(runtime, d, p)
        let orchestrator = WorkflowArtifactOrchestrator(bridge: bridge, runtime: runtime, coordinator: coordinator)
        let report = try await CommandExecutionPolicy.$allowedTestExecutables.withValue([executable.path, f.launcher.path]) {
            try await orchestrator.finalizePending(workflowID: d.workflowID)
        }
        #expect(report.failures.isEmpty && report.completedAttemptIDs == [d.attempt.id])
        let w = try f.store.loadWorkflow(d.workflowID)
        #expect(w.attempts.first?.outcome == .failed)
        #expect(w.execution?.results.first?.validations.map(\.validationID) == ["a-fail", "z-pass"])
        #expect(w.execution?.results.first?.validations.map(\.passed) == [false, true])
        #expect(try Self.record(f, d).validations.count == 2)
        await runtime.shutdown()
    }

    @Test func workflowFinalizationRejectsChangedPreparationBeforeAnyValidation() async throws {
        let f = try await Self.code(); defer { f.remove() }
        let runtime = try f.binding(), coordinator = try WorkflowCoordinator(store: f.store, driver: runtime)
        try await f.activate(coordinator)
        let d = try f.reserve(), p = try await f.bridge.prepare(d)
        try await f.execute(runtime, d, p)
        let first = WorkflowArtifactOrchestrator(bridge: f.bridge, runtime: runtime, coordinator: coordinator, checkpoint: { point in
            if case .intentSaved = point { throw WorkflowError.conflict }
        })
        #expect(try await first.finalizePending(workflowID: d.workflowID).failures.count == 1)
        let file = f.store.directory.appendingPathComponent("finalization/\(d.attempt.id).json")
        let original = try Self.record(f, d)
        var json = try #require(JSONSerialization.jsonObject(with: WorkflowDigest.encode(original)) as? [String: Any])
        json["preparationDigest"] = String(repeating: "a", count: 64)
        try JSONSerialization.data(withJSONObject: json, options: [.sortedKeys]).write(to: file)
        let second = WorkflowArtifactOrchestrator(bridge: f.bridge, runtime: runtime, coordinator: coordinator)
        #expect(try await Self.grant(f) { try await second.finalizePending(workflowID: d.workflowID) }.failures.count == 1)
        let id = try #require(original.validations.first?.id)
        #expect(try await f.runner.state(id: id) == nil)
        #expect(try f.store.loadWorkflow(d.workflowID).execution?.results.isEmpty == true)
        await runtime.shutdown()
    }


    @Test func workflowMissingFinalizationRecordCannotAllocateReplacementRuns() async throws {
        let f = try await Self.code(); defer { f.remove() }
        let runtime = try f.binding(), coordinator = try WorkflowCoordinator(store: f.store, driver: runtime)
        try await f.activate(coordinator)
        let d = try f.reserve(), p = try await f.bridge.prepare(d)
        try await f.execute(runtime, d, p)
        let first = WorkflowArtifactOrchestrator(bridge: f.bridge, runtime: runtime, coordinator: coordinator, checkpoint: { point in
            if case .submissionStarted = point { throw WorkflowError.conflict }
        })
        #expect(try await first.finalizePending(workflowID: d.workflowID).failures.count == 1)
        try FileManager.default.removeItem(at: f.store.directory.appendingPathComponent("finalization/\(d.attempt.id).json"))
        let reopened = WorkflowArtifactOrchestrator(bridge: f.bridge, runtime: runtime, coordinator: coordinator)
        let report = try await Self.grant(f) { try await reopened.finalizePending(workflowID: d.workflowID) }
        #expect(report.completedAttemptIDs.isEmpty && report.failures.count == 1)
        let files = try FileManager.default.contentsOfDirectory(atPath: f.git.root.appendingPathComponent("validation").path)
        #expect(files.filter { $0.hasPrefix("validation-") }.isEmpty)
        #expect(try f.store.loadWorkflow(d.workflowID).execution?.results.isEmpty == true)
        await runtime.shutdown()
    }


    @Test func workflowUnresolvedFinalizationBlocksOtherAttemptValidation() async throws {
        let firstStep = WorkflowStep(role: .implementation, allowedPaths: ["a.txt"], validationIDs: ["test"])
        let secondStep = WorkflowStep(role: .implementation, allowedPaths: ["a.txt"], validationIDs: ["test"])
        let f = try await DocumentBridgeFixture.make(steps: [firstStep, secondStep]); defer { f.remove() }
        let runtime = try f.binding(), coordinator = try WorkflowCoordinator(store: f.store, driver: runtime)
        try await f.activate(coordinator)
        let first = try f.reserve(), firstInput = try await f.bridge.prepare(first)
        try await f.execute(runtime, first, firstInput)
        let interrupted = WorkflowArtifactOrchestrator(bridge: f.bridge, runtime: runtime, coordinator: coordinator, checkpoint: { point in
            if case .submissionStarted = point { throw WorkflowError.conflict }
        })
        #expect(try await interrupted.finalizePending(workflowID: first.workflowID).failures.count == 1)
        let second = try f.reserve(), secondInput = try await f.bridge.prepare(second)
        try await f.execute(runtime, second, secondInput)
        let resumed = WorkflowArtifactOrchestrator(bridge: f.bridge, runtime: runtime, coordinator: coordinator)
        let report = try await Self.grant(f) { try await resumed.finalizePending(workflowID: first.workflowID) }
        #expect(report.completedAttemptIDs.isEmpty)
        #expect(report.failures.count == 2)
        let files = try FileManager.default.contentsOfDirectory(atPath: f.git.root.appendingPathComponent("validation").path)
        #expect(files.filter { $0.hasPrefix("validation-") }.isEmpty)
        await runtime.shutdown()
    }


    @Test func workflowCancellationIsNotConvertedToAValidationFailureReport() async throws {
        let f = try await Self.code(); defer { f.remove() }
        let runtime = try f.binding(), coordinator = try WorkflowCoordinator(store: f.store, driver: runtime)
        try await f.activate(coordinator)
        let d = try f.reserve(), p = try await f.bridge.prepare(d)
        try await f.execute(runtime, d, p)
        let orchestrator = WorkflowArtifactOrchestrator(bridge: f.bridge, runtime: runtime, coordinator: coordinator, checkpoint: { point in
            if case .beforeCompletion = point {
                withUnsafeCurrentTask { $0?.cancel() }
                throw WorkflowValidationError.incomplete
            }
        })
        try await Self.grant(f) {
            let task = Task { try await orchestrator.finalizePending(workflowID: d.workflowID) }
            await #expect(throws: CancellationError.self) { try await task.value }
        }
        let id = try #require(Self.record(f, d).validations.first?.id)
        #expect(try await f.runner.result(id: id)?.evidence.passed == true)
        #expect(try f.store.loadWorkflow(d.workflowID).execution?.results.isEmpty == true)
        await runtime.shutdown()
    }

    static func code() async throws -> DocumentBridgeFixture {
        try await DocumentBridgeFixture.make(steps: [.init(role: .implementation, allowedPaths: ["a.txt"], validationIDs: ["test"])])
    }
    static func record(_ f: DocumentBridgeFixture, _ d: WorkflowDispatch) throws -> WorkflowFinalizationRecord {
        try RuntimeStoragePolicy.read(WorkflowFinalizationRecord.self, at: f.store.directory.appendingPathComponent("finalization/\(d.attempt.id).json"))
    }
    static func grant<T: Sendable>(_ f: DocumentBridgeFixture, _ body: () async throws -> T) async rethrows -> T {
        try await CommandExecutionPolicy.$allowedTestExecutables.withValue([f.validator.path, f.launcher.path], operation: body)
    }

}

private actor FinalizationSubmissionSignal {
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
