import Foundation
import PlocCore
import Testing
@testable import PlocRuntime

struct WorkflowFinalizationRecoveryTests {
    @Test func workflowMissingProgressWithSavedResultCanBeAbandoned() async throws {
        let f = try await WorkflowOrchestrationTests.code(); defer { f.remove() }
        let runtime = try f.binding(), coordinator = try WorkflowCoordinator(store: f.store, driver: runtime)
        try await f.activate(coordinator)
        let d = try f.reserve(), p = try await f.bridge.prepare(d)
        try await f.execute(runtime, d, p)
        let interrupted = WorkflowArtifactOrchestrator(bridge: f.bridge, runtime: runtime, coordinator: coordinator, checkpoint: { point in
            if case .validationSaved = point { throw WorkflowError.conflict }
        })
        #expect(try await WorkflowOrchestrationTests.grant(f) { try await interrupted.finalizePending(workflowID: d.workflowID) }.failures.count == 1)
        try FileManager.default.removeItem(at: f.store.directory.appendingPathComponent("finalization/\(d.attempt.id).json"))
        let snapshot = try await interrupted.recovery(workflowID: d.workflowID, attemptID: d.attempt.id)
        try #require(snapshot.progressDigest == nil && snapshot.validations.allSatisfy(\.resolved))
        let result = try await f.runner.result(id: snapshot.validations[0].id)
        _ = try await interrupted.confirmAbandonment(snapshot, confirmation: .init(processesStopped: true, note: "진행 파일 누락을 원래 결과와 확인"))
        #expect(try await f.runner.result(id: snapshot.validations[0].id) == result)
        #expect(try f.store.loadWorkflow(d.workflowID).execution?.results.isEmpty == true)
        await runtime.shutdown()
    }
    @Test func workflowFinalizationAbandonmentPreservesAlreadyPassedChecks() async throws {
        let f = try await DocumentBridgeFixture.make(steps: [.init(role: .implementation, allowedPaths: ["a.txt"], validationIDs: ["a", "b"])]); defer { f.remove() }
        let runner = try WorkflowValidationRunner.openSynthetic(project: f.git.project, plan: f.git.plan,
            commands: ["a", "b"].map { .init(id: $0, executable: f.validator, timeout: 5) }, launcher: f.launcher,
            directory: f.git.root.appendingPathComponent("multi-validation"), lockDirectory: f.git.locks)
        let bridge = WorkflowArtifactBridge(store: f.store, artifacts: f.artifacts, runner: runner,
            allowedPaths: ["shared.txt"], instructions: DocumentBridgeFixture.instructions)
        let runtime = try f.binding(), coordinator = try WorkflowCoordinator(store: f.store, driver: runtime)
        try await f.activate(coordinator)
        let d = try f.reserve(), p = try await bridge.prepare(d)
        try await f.execute(runtime, d, p)
        let interrupted = WorkflowArtifactOrchestrator(bridge: bridge, runtime: runtime, coordinator: coordinator, checkpoint: { point in
            if case .validationSaved = point { throw WorkflowError.conflict }
        })
        #expect(try await WorkflowOrchestrationTests.grant(f) { try await interrupted.finalizePending(workflowID: d.workflowID) }.failures.count == 1)
        let snapshot = try await interrupted.recovery(workflowID: d.workflowID, attemptID: d.attempt.id)
        #expect(snapshot.validations.map(\.resolved) == [true, false])
        let first = try #require(try await runner.result(id: snapshot.validations[0].id))
        try #require(first.evidence.passed)
        _ = try await interrupted.confirmAbandonment(snapshot, confirmation: .init(processesStopped: true, note: "후속 검사 포기 확인"))
        #expect(try await runner.result(id: first.id) == first)
        #expect(try await runner.terminationRelease(id: first.id) == nil)
        #expect(try await runner.terminationRelease(id: snapshot.validations[1].id) != nil)
        await #expect(throws: WorkflowValidationError.incomplete) {
            try await bridge.finish(d, runtime: runtime, coordinator: coordinator, validationRunIDs: snapshot.validations.map(\.id))
        }
        #expect(try f.store.loadWorkflow(d.workflowID).execution?.results.isEmpty == true)
        await runtime.shutdown()
    }
    @Test(arguments: ["abandonment", "release"])
    func workflowFinalizationPartialAbandonmentResumesExactConfirmation(boundary: String) async throws {
        let steps = (0..<2).map { _ in WorkflowStep(role: .implementation, allowedPaths: ["a.txt"], validationIDs: ["test"]) }
        let f = try await DocumentBridgeFixture.make(steps: steps); defer { f.remove() }
        let runtime = try f.binding(), coordinator = try WorkflowCoordinator(store: f.store, driver: runtime)
        try await f.activate(coordinator)
        let d = try f.reserve(), p = try await f.bridge.prepare(d)
        try await f.execute(runtime, d, p)
        let interrupted = WorkflowArtifactOrchestrator(bridge: f.bridge, runtime: runtime, coordinator: coordinator, checkpoint: { point in
            switch point {
            case .submissionStarted: throw WorkflowError.conflict
            case .abandonmentSaved where boundary == "abandonment", .terminationReleased where boundary == "release": throw WorkflowError.conflict
            default: break
            }
        })
        #expect(try await interrupted.finalizePending(workflowID: d.workflowID).failures.count == 1)
        let snapshot = try await interrupted.recovery(workflowID: d.workflowID, attemptID: d.attempt.id)
        let confirmation = WorkflowTerminationConfirmation(processesStopped: true, note: "합성 종료 확인의 원래 결정")
        await #expect(throws: WorkflowError.conflict) { try await interrupted.confirmAbandonment(snapshot, confirmation: confirmation) }
        let next = try f.reserve(), nextInput = try await f.bridge.prepare(next)
        try await f.execute(runtime, next, nextInput)
        let resumed = WorkflowArtifactOrchestrator(bridge: f.bridge, runtime: runtime, coordinator: coordinator)
        let saved = try #require(try await resumed.abandonment(workflowID: d.workflowID, attemptID: d.attempt.id))
        #expect(saved.snapshot == snapshot && saved.confirmation == confirmation)
        let report = try await WorkflowOrchestrationTests.grant(f) { try await resumed.finalizePending(workflowID: d.workflowID) }
        #expect(report.completedAttemptIDs == (boundary == "release" ? [next.attempt.id] : []))
        await #expect(throws: WorkflowValidationError.invalidBinding) {
            try await resumed.confirmAbandonment(snapshot, confirmation: .init(processesStopped: true, note: "다른 확인"))
        }
        let release = try await resumed.confirmAbandonment(snapshot, confirmation: confirmation)
        #expect(release.snapshot == snapshot)
        #expect(try await resumed.abandonment(workflowID: d.workflowID, attemptID: d.attempt.id) == release)
        let after = try await WorkflowOrchestrationTests.grant(f) { try await resumed.finalizePending(workflowID: d.workflowID) }
        #expect(after.completedAttemptIDs == (boundary == "release" ? [] : [next.attempt.id]))
        #expect(try f.store.loadWorkflow(d.workflowID).attempts.first?.outcome != .succeeded)
        await runtime.shutdown()
    }

    @Test func workflowFinalizationStaleAndCorruptSelectionCannotBeConfirmed() async throws {
        let f = try await WorkflowOrchestrationTests.code(); defer { f.remove() }
        let runtime = try f.binding(), coordinator = try WorkflowCoordinator(store: f.store, driver: runtime)
        try await f.activate(coordinator)
        let d = try f.reserve(), p = try await f.bridge.prepare(d)
        try await f.execute(runtime, d, p)
        let interrupted = WorkflowArtifactOrchestrator(bridge: f.bridge, runtime: runtime, coordinator: coordinator, checkpoint: { point in
            if case .submissionStarted = point { throw WorkflowError.conflict }
        })
        #expect(try await interrupted.finalizePending(workflowID: d.workflowID).failures.count == 1)
        let snapshot = try await interrupted.recovery(workflowID: d.workflowID, attemptID: d.attempt.id)
        let progress = f.store.directory.appendingPathComponent("finalization/\(d.attempt.id).json"), original = try Data(contentsOf: progress)
        let confirmation = WorkflowTerminationConfirmation(processesStopped: true, note: "변경 전 화면")
        try FileManager.default.removeItem(at: progress)
        await #expect(throws: WorkflowValidationError.invalidBinding) { try await interrupted.confirmAbandonment(snapshot, confirmation: confirmation) }
        try original.write(to: progress)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: progress.path)
        let selection = f.store.directory.appendingPathComponent("artifacts/finalization-selection-\(d.attempt.id).json")
        try Data("{}".utf8).write(to: selection)
        await #expect(throws: (any Error).self) { try await interrupted.confirmAbandonment(snapshot, confirmation: confirmation) }
        #expect(try !RuntimeStoragePolicy.exists(f.store.directory.appendingPathComponent("artifacts/finalization-abandonment-\(d.attempt.id).json")))
        await runtime.shutdown()
    }
    @Test func workflowCompletedFinalizationCannotBeAbandoned() async throws {
        let f = try await WorkflowOrchestrationTests.code(); defer { f.remove() }
        let runtime = try f.binding(), coordinator = try WorkflowCoordinator(store: f.store, driver: runtime)
        try await f.activate(coordinator)
        let d = try f.reserve(), p = try await f.bridge.prepare(d)
        try await f.execute(runtime, d, p)
        let orchestrator = WorkflowArtifactOrchestrator(bridge: f.bridge, runtime: runtime, coordinator: coordinator)
        try #require(try await WorkflowOrchestrationTests.grant(f) { try await orchestrator.finalizePending(workflowID: d.workflowID) }.completedAttemptIDs == [d.attempt.id])
        let snapshot = try await orchestrator.recovery(workflowID: d.workflowID, attemptID: d.attempt.id)
        let confirmation = WorkflowTerminationConfirmation(processesStopped: true, note: "이미 완료된 시도")
        await #expect(throws: WorkflowValidationError.invalidBinding) { try await orchestrator.confirmAbandonment(snapshot, confirmation: confirmation) }
        #expect(try !RuntimeStoragePolicy.exists(f.store.directory.appendingPathComponent("artifacts/finalization-abandonment-\(d.attempt.id).json")))
        await runtime.shutdown()
    }
    @Test(arguments: ["submission", "missing-progress", "selection"])
    func workflowFinalizationHumanAbandonmentReleasesOnlyFutureAttempts(boundary: String) async throws {
        let steps = (0..<2).map { _ in WorkflowStep(role: .implementation, allowedPaths: ["a.txt"], validationIDs: ["test"]) }
        let f = try await DocumentBridgeFixture.make(steps: steps); defer { f.remove() }
        let runtime = try f.binding(), coordinator = try WorkflowCoordinator(store: f.store, driver: runtime)
        try await f.activate(coordinator)
        let first = try f.reserve(), input = try await f.bridge.prepare(first)
        try await f.execute(runtime, first, input)
        let interrupted = WorkflowArtifactOrchestrator(bridge: f.bridge, runtime: runtime, coordinator: coordinator, checkpoint: { point in
            switch point {
            case .selectionSaved where boundary == "selection", .submissionStarted where boundary != "selection": throw WorkflowError.conflict
            default: break
            }
        })
        #expect(try await interrupted.finalizePending(workflowID: first.workflowID).failures.count == 1)
        let progress = f.store.directory.appendingPathComponent("finalization/\(first.attempt.id).json")
        if boundary == "missing-progress" { try FileManager.default.removeItem(at: progress) }
        let originalProgress = try? Data(contentsOf: progress)
        let selection = f.store.directory.appendingPathComponent("artifacts/finalization-selection-\(first.attempt.id).json")
        let originalSelection = try Data(contentsOf: selection)
        let second = try f.reserve(), nextInput = try await f.bridge.prepare(second)
        try await f.execute(runtime, second, nextInput)
        let orchestrator = WorkflowArtifactOrchestrator(bridge: f.bridge, runtime: runtime, coordinator: coordinator)
        #expect(try await WorkflowOrchestrationTests.grant(f) { try await orchestrator.finalizePending(workflowID: first.workflowID) }.completedAttemptIDs.isEmpty)
        let snapshot = try await orchestrator.recovery(workflowID: first.workflowID, attemptID: first.attempt.id)
        #expect(snapshot.validations.allSatisfy { !$0.resolved && $0.observation == .unknown })
        let confirmation = WorkflowTerminationConfirmation(processesStopped: true, note: "합성 누락 제출: 실행 중인 검증이 없음을 확인")
        let release = try await orchestrator.confirmAbandonment(snapshot, confirmation: confirmation)
        #expect(try await orchestrator.confirmAbandonment(snapshot, confirmation: confirmation) == release)
        let reopened = WorkflowArtifactOrchestrator(bridge: f.bridge, runtime: runtime, coordinator: coordinator)
        let report = try await WorkflowOrchestrationTests.grant(f) { try await reopened.finalizePending(workflowID: first.workflowID) }
        #expect(report.completedAttemptIDs == [second.attempt.id])
        #expect(report.failures.map(\.attemptID) == [first.attempt.id])
        #expect(try Data(contentsOf: selection) == originalSelection)
        #expect((try? Data(contentsOf: progress)) == originalProgress)
        let workflow = try f.store.loadWorkflow(first.workflowID)
        #expect(!workflow.execution!.results.contains { $0.attemptID == first.attempt.id })
        #expect(workflow.attempts.first?.outcome != .succeeded)
        for validation in snapshot.validations {
            #expect(try await f.runner.result(id: validation.id) == nil)
            await #expect(throws: WorkflowValidationError.incomplete) {
                try await f.runner.run(id: validation.id, artifactID: validation.artifact.id, validationID: validation.validationID, artifacts: f.artifacts)
            }
        }
        if boundary == "submission" {
            // Provider termination uses its original evidence; human validation release alone
            // cannot release that provider slot or authorize a retry.
            let command = try #require(f.store.commands(workflowID: first.workflowID).first { $0.id == first.attempt.commandID })
            try await coordinator.observe(first, expectedCommandRevision: command.revision, evidence: runtime.observe(first))
            try await coordinator.retryStep(first.workflowID, stepID: first.attempt.stepID,
                                            expectedRevision: f.store.loadWorkflow(first.workflowID).revision)
            let retry = try f.reserve(), retryInput = try await f.bridge.prepare(retry)
            #expect(retry.attempt.id != first.attempt.id && retry.attempt.stepID == first.attempt.stepID)
            try await f.execute(runtime, retry, retryInput)
            #expect(try await WorkflowOrchestrationTests.grant(f) { try await reopened.finalizePending(workflowID: first.workflowID) }.completedAttemptIDs == [retry.attempt.id])
        }
        await runtime.shutdown()
    }
}
