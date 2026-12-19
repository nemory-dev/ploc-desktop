import Foundation
import PlocCore
import Testing
@testable import PlocRuntime

struct WorkflowReviewDecisionTests {
    @Test func workflowReviewRouterRejectsForeignForgedAndCancelledChoices() async throws {
        let f = try await ReviewDecisionFixture.make(); defer { f.remove() }
        let router = f.router(), request = try #require(try await router.request(f.base.review))
        let other = try RuntimeFixture(); defer { other.remove() }
        let store = try WorkflowStore.open(storageDirectory: other.root.appendingPathComponent("workflow")); defer { store.close() }
        let foreign = WorkflowReviewRouter(store: store, bridge: f.base.bridge, runtime: f.runtime, coordinator: f.coordinator)
        await #expect(throws: (any Error).self) { try await foreign.request(f.base.review) }
        let forged = WorkflowCandidateReviewRequest(review: .init(result: request.review.result, sessionID: "another-session",
            effectiveModel: nil, rawDigest: request.review.rawDigest, source: .synthetic), blockers: [], snapshot: request.snapshot)
        await #expect(throws: (any Error).self) {
            try await router.decide(forged, id: UUID(), action: .approve, dispositions: [], reason: "위조된 표시 데이터")
        }
        await #expect(throws: (any Error).self) {
            try await router.decide(request, id: UUID(), action: .approve, dispositions: [], reason: "  ")
        }
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await router.decide(request, id: UUID(), action: .approve, dispositions: [], reason: "취소된 확인")
        }
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(try await router.recovery(f.base.review) == nil)
        #expect(try f.base.base.store.loadWorkflow(f.base.review.workflowID).execution?.results.count == 1)
        await f.runtime.shutdown()
    }

    @Test func workflowReviewIncompleteCoverageCannotBeApproved() async throws {
        let f = try await ReviewDecisionFixture.make(coverageComplete: false); defer { f.remove() }
        let router = f.router(), request = try #require(try await router.request(f.base.review))
        #expect(request.blockers == [.incompleteInput])
        await #expect(throws: (any Error).self) {
            try await router.decide(request, id: UUID(), action: .approve, dispositions: [], reason: "입력 누락 면제 시도")
        }
        #expect(try await router.recovery(f.base.review) == nil)
        await f.runtime.shutdown()
    }

    @Test func workflowReviewDecisionIsExplicitImmutableAndIdempotent() async throws {
        let f = try await ReviewDecisionFixture.make(); defer { f.remove() }
        let router = f.router()
        let request = try #require(try await router.request(f.base.review))
        #expect(request.blockers.isEmpty)
        #expect(try f.base.base.store.loadWorkflow(f.base.review.workflowID).execution?.results.count == 1)
        #expect(try await router.decision(f.base.review) == nil)
        let id = UUID()
        let decision = try await router.decide(request, id: id, action: .approve, dispositions: [], reason: "합성 후보 검토 확인")
        #expect(decision.id == id && decision.action == .approve)
        #expect(try await router.decision(f.base.review) == decision)
        #expect(try await router.decide(request, id: id, action: .approve, dispositions: [], reason: "합성 후보 검토 확인") == decision)
        let record = try f.base.base.store.loadWorkflow(f.base.review.workflowID)
        #expect(record.execution?.results.count == 2)
        #expect(record.attempts.last?.outcome == .succeeded)
        #expect(record.state == .running)
        #expect(try String(contentsOf: f.base.count, encoding: .utf8) == "run\n")
        await #expect(throws: (any Error).self) {
            try await router.decide(request, id: UUID(), action: .requestChanges, dispositions: [], reason: "다른 결정")
        }
        await f.runtime.shutdown()
    }

    @Test func workflowReviewHumanDecisionCannotWaiveFailedValidation() async throws {
        let f = try await ReviewDecisionFixture.make(fail: true); defer { f.remove() }
        let router = f.router(), request = try #require(try await router.request(f.base.review))
        #expect(request.blockers == [.validationFailed])
        await #expect(throws: (any Error).self) {
            try await router.decide(request, id: UUID(), action: .approve, dispositions: [], reason: "실패를 무시하려는 확인")
        }
        #expect(try await router.decision(f.base.review) == nil)
        let original = try #require(f.prepared.candidateValidations?.first)
        _ = try await router.decide(request, id: UUID(), action: .requestChanges, dispositions: [], reason: "검증 실패 수정 필요")
        let record = try f.base.base.store.loadWorkflow(f.base.review.workflowID)
        #expect(record.attempts.last?.outcome == .failed)
        let originalEvidence = try original.evidence
        #expect(record.execution?.results.last?.validations == [originalEvidence])
        #expect(record.execution?.retryAuthorizedAttemptIDs.isEmpty == true)
        #expect(try await f.base.runner.candidateResult(id: original.id) == original)
        await f.runtime.shutdown()
    }

    @Test func workflowReviewBlockingDissentRequiresExactHumanDisposition() async throws {
        let f = try await ReviewDecisionFixture.make(finding: true); defer { f.remove() }
        let router = f.router(), request = try #require(try await router.request(f.base.review))
        #expect(request.blockers == [.unresolvedFinding])
        let digest = try request.review.result.digest
        for disposition in [
            WorkflowReviewDisposition(findingID: "risk", reviewDigest: digest, action: .rejected, decidedBy: .agent, reason: "agent 이견"),
            .init(findingID: "risk", reviewDigest: digest, action: .applied, decidedBy: .human, reason: "새 검토 없이 반영 주장"),
            .init(findingID: "risk", reviewDigest: String(repeating: "a", count: 64), action: .rejected, decidedBy: .human, reason: "다른 검토")
        ] {
            await #expect(throws: (any Error).self) {
                try await router.decide(request, id: UUID(), action: .approve, dispositions: [disposition], reason: "차단 조건 시험")
            }
        }
        let human = WorkflowReviewDisposition(findingID: "risk", reviewDigest: digest, action: .rejected, decidedBy: .human, reason: "합성 근거와 영향 확인 후 기각")
        let decision = try await router.decide(request, id: UUID(), action: .approve, dispositions: [human], reason: "명시적 로컬 사람 확인")
        #expect(decision.dispositions == [human])
        #expect(try f.base.base.store.loadWorkflow(f.base.review.workflowID).attempts.last?.outcome == .succeeded)
        await f.runtime.shutdown()
    }
}

struct ReviewDecisionFixture {
    let base: CandidateOrchestrationFixture
    let runtime: WorkflowRuntimeBinding
    let coordinator: WorkflowCoordinator
    let prepared: WorkflowCandidateReviewPreparation
    func router(checkpoint: @escaping @Sendable (WorkflowReviewDecisionCheckpoint) async throws -> Void = { _ in }) -> WorkflowReviewRouter {
        .init(store: base.base.store, bridge: base.bridge, runtime: runtime, coordinator: coordinator, checkpoint: checkpoint)
    }
    func remove() { base.remove() }
    static func make(fail: Bool = false, finding: Bool = false, coverageComplete: Bool = true, refinement: Bool = false) async throws -> Self {
        let paths = ["a.txt"]
        let producerStep = WorkflowStep(role: .implementation, allowedPaths: paths, validationIDs: ["test"])
        let reviewStep = WorkflowStep(role: .review, dependencies: [producerStep.id], allowedPaths: ["."], validationIDs: ["review"])
        let f = try await DocumentBridgeFixture.make(steps: [producerStep, reviewStep], refinement: refinement)
        var runtimeForCleanup: WorkflowRuntimeBinding?
        do {
            let check = f.git.root.appendingPathComponent("candidate-check")
            try Data(("#!/bin/sh\nprintf 'run\\n' >> \"$1\"\n" + (fail ? "exit 7\n" : "test -f a.txt\n")).utf8).write(to: check)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: check.path)
            let runner = try WorkflowValidationRunner.openSynthetic(project: f.git.project, plan: f.git.plan,
                commands: [.init(id: "test", executable: f.validator, timeout: 5),
                           .init(id: "review", executable: check, arguments: [f.git.root.appendingPathComponent("candidate-count").path], timeout: 5)],
                launcher: f.launcher, directory: f.git.root.appendingPathComponent("candidate-runner"), lockDirectory: f.git.locks)
            let bridge = WorkflowArtifactBridge(store: f.store, artifacts: f.artifacts, runner: runner,
                allowedPaths: ["shared.txt"] + paths, instructions: DocumentBridgeFixture.instructions)
            let executable = f.git.root.appendingPathComponent("reviewer.py")
            let findingJSON = finding ? "[{'id':'risk','severity':'high','location':'a.txt','evidence':'synthetic','impact':'test','suggestion':'check'}]" : "[]"
            let body = WorkflowCandidateBridgeTests.reviewer.replacingOccurrences(of: "'findings':[]", with: "'findings':" + findingJSON)
                .replacingOccurrences(of: "'complete':True", with: coverageComplete ? "'complete':True" : "'complete':False")
            try Data(body.utf8).write(to: executable)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: executable.path)
            let runtime = try WorkflowRuntimeBinding(store: f.store, artifacts: f.artifacts, candidateBridge: bridge, launch: { d in
                if d.attempt.role == .review {
                    let p = try RuntimeStoragePolicy.read(WorkflowCandidateReviewPreparation.self, at: f.git.root.appendingPathComponent("review.json"))
                    return try WorkflowClaudeReviewer.launch(registration: .init(project: f.git.project, provider: .claude, role: .review,
                        directory: f.git.root, executable: executable, launcher: f.launcher), preparation: p)
                }
                let p = try RuntimeStoragePolicy.read(WorkflowArtifactPreparation.self, at: f.git.root.appendingPathComponent("launch-\(d.attempt.id).json"))
                return try WorkflowCodexAdapter.launch(registration: .init(project: f.git.project, provider: .codex, role: d.attempt.role,
                    directory: p.space.directory, executable: p.space.directory.appendingPathComponent("provider.py"), launcher: f.launcher), preparation: p)
            })
            runtimeForCleanup = runtime
            let coordinator = try WorkflowCoordinator(store: f.store, driver: runtime)
            try await f.activate(coordinator)
            let producer = try f.reserve(), input = try await bridge.prepare(producer)
            try await f.execute(runtime, producer, input)
            let orchestrator = WorkflowArtifactOrchestrator(bridge: bridge, runtime: runtime, coordinator: coordinator)
            let finalized = try await WorkflowOrchestrationTests.grant(f) { try await orchestrator.finalizePending(workflowID: producer.workflowID) }
            try #require(finalized.completedAttemptIDs == [producer.attempt.id])
            let review = try #require(try f.store.reserveNext(now: Date()))
            let base = CandidateOrchestrationFixture(base: f, runner: runner, bridge: bridge, runtime: runtime,
                coordinator: coordinator, producer: producer, review: review, executable: check)
            let prepared = try await base.grant { try await orchestrator.prepareCandidateReview(review) }
            try RuntimeStoragePolicy.write(prepared, at: f.git.root.appendingPathComponent("review.json"))
            try base.base.store.markSubmissionStarted(base.review.attempt.commandID, expectedRevision: 0)
            try await CommandExecutionPolicy.$allowedTestExecutables.withValue([executable.path, base.base.launcher.path, "/usr/bin/sandbox-exec"]) {
                _ = try await runtime.start(base.review)
                let deadline = ContinuousClock.now.advanced(by: .seconds(8))
                while try await runtime.observe(base.review).holdsProviderSlot && ContinuousClock.now < deadline {
                    try await Task.sleep(for: .milliseconds(10))
                }
                let observed = try await runtime.observe(base.review)
                if observed.decision != .terminationObserved { await runtime.shutdown() }
                try #require(observed.decision == .terminationObserved, "\(observed)")
            }
            return .init(base: base, runtime: runtime, coordinator: coordinator, prepared: prepared)
        } catch {
            if let runtimeForCleanup { await runtimeForCleanup.shutdown() }
            f.remove(); throw error
        }
    }
}
