import Foundation
import PlocCore
import Testing
@testable import PlocRuntime

struct WorkflowWorkspaceTests {
    @Test(arguments: [false, true])
    func workflowLaunchDirectoryHintKeepsCanonicalStorageIdentity(storedAsDirectory: Bool) async throws {
        let f = try RuntimeFixture(); defer { f.remove() }
        let stored = URL(fileURLWithPath: f.root.path, isDirectory: storedAsDirectory)
        let requested = URL(fileURLWithPath: f.root.path, isDirectory: !storedAsDirectory)
        #expect(stored.path == requested.path && stored != requested)
        let store = try WorkflowStore.open(storageDirectory: stored); store.close()
        let file = f.root.appendingPathComponent("ui.json")
        try RuntimeStoragePolicy.write(WorkflowWorkspaceLaunch(storageDirectory: stored, registrations: []), at: file)
        let workspace = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: requested, syntheticConfiguration: file))
        #expect(try await workspace.snapshot(observing: false).workflows.isEmpty)
        await workspace.close()

        for invalid in [f.root.appendingPathComponent("other"),
                        URL(string: "https://example.invalid" + f.root.path)!,
                        URL(string: stored.absoluteString + "?different=1")!] {
            try RuntimeStoragePolicy.write(WorkflowWorkspaceLaunch(storageDirectory: invalid, registrations: []), at: file)
            await #expect(throws: (any Error).self) {
                try await WorkflowWorkspace.openIfPresent(storageDirectory: requested, syntheticConfiguration: file)
            }
        }
    }

    @Test func workflowWorkspaceAbsentPartialAndMismatchedLaunchFailClosed() async throws {
        let f = try RuntimeFixture(); defer { f.remove() }
        let absent = f.root.appendingPathComponent("absent")
        #expect(try await WorkflowWorkspace.openIfPresent(storageDirectory: absent) == nil)
        #expect(!FileManager.default.fileExists(atPath: absent.path))
        try FileManager.default.createDirectory(at: absent.appendingPathComponent("Workflows"), withIntermediateDirectories: true)
        await #expect(throws: (any Error).self) { try await WorkflowWorkspace.openIfPresent(storageDirectory: absent) }
        #expect(!FileManager.default.fileExists(atPath: absent.appendingPathComponent("Workflows/v1/owner.json").path))
        let config = f.root.appendingPathComponent("wrong.json")
        try RuntimeStoragePolicy.write(WorkflowWorkspaceLaunch(storageDirectory: absent, registrations: []), at: config)
        await #expect(throws: (any Error).self) { try await WorkflowWorkspace.openIfPresent(storageDirectory: f.root, syntheticConfiguration: config) }
    }

    @Test func workflowWorkspaceSyntheticLaunchRestoresOriginalReviewAndRelease() async throws {
        let output = ProcessInfo.processInfo.environment["PLOC_WORKFLOW_UI_EXPORT"]
        var exported = false
        let review = try await ReviewDecisionFixture.make(finding: true)
        let code = try await WorkflowOrchestrationTests.code()
        defer { if !exported { review.remove(); code.remove() } }
        let codeRuntime = try code.binding(), codeCoordinator = try WorkflowCoordinator(store: code.store, driver: codeRuntime)
        try await code.activate(codeCoordinator)
        let dispatch = try code.reserve(), prepared = try await code.bridge.prepare(dispatch)
        try await code.execute(codeRuntime, dispatch, prepared)
        let interrupted = WorkflowArtifactOrchestrator(bridge: code.bridge, runtime: codeRuntime, coordinator: codeCoordinator, checkpoint: { point in
            switch point { case .submissionStarted, .abandonmentSaved: throw WorkflowError.conflict; default: break }
        })
        #expect(try await interrupted.finalizePending(workflowID: dispatch.workflowID).failures.count == 1)
        let recovery = try await interrupted.recovery(workflowID: dispatch.workflowID, attemptID: dispatch.attempt.id)
        await #expect(throws: WorkflowError.conflict) {
            try await interrupted.confirmAbandonment(recovery, confirmation: .init(processesStopped: true, note: "합성 fixture: 실행 제출 전 중단을 확인했습니다."))
        }
        let reviewBase = review.base.base
        func configuration(_ f: DocumentBridgeFixture, candidate: Bool) throws -> URL {
            let root = f.git.root.appendingPathComponent("workflow")
            let commands: [WorkflowValidationCommand] = [.init(id: "test", executable: f.validator, timeout: 5)] + (candidate ? [
                .init(id: "review", executable: f.git.root.appendingPathComponent("candidate-check"),
                    arguments: [f.git.root.appendingPathComponent("candidate-count").path], timeout: 5)] : [])
            let config = WorkflowWorkspaceRegistration(workflowID: f.git.plan.workflowID, planID: f.git.plan.id,
                artifacts: f.git.storage, runner: f.git.root.appendingPathComponent(candidate ? "candidate-runner" : "validation"),
                locks: f.git.locks, launcher: f.launcher, commands: commands, allowedPaths: candidate ? ["shared.txt", "a.txt"] : ["shared.txt"],
                instructions: DocumentBridgeFixture.instructions, instructionVersion: 1, testConfigurationVersion: 1,
                documentContracts: candidate ? [] : [DocumentBridgeFixture.contract(.planning), DocumentBridgeFixture.contract(.retrospective)])
            let file = root.appendingPathComponent("ui.json")
            try RuntimeStoragePolicy.write(WorkflowWorkspaceLaunch(storageDirectory: root, registrations: [config]), at: file)
            return file
        }
        let reviewFile = try configuration(reviewBase, candidate: true), codeFile = try configuration(code, candidate: false)
        await review.runtime.shutdown(); await codeRuntime.shutdown()
        reviewBase.store.close(); code.store.close()
        let reopenedReview = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: reviewFile.deletingLastPathComponent(), syntheticConfiguration: reviewFile))
        let reviewDetail = try await reopenedReview.inspect(reviewBase.git.plan.workflowID)
        #expect(reviewDetail.reviews.first?.request?.review.result.findings.count == 1)
        #expect(reviewDetail.issues.isEmpty)
        await reopenedReview.close()
        let reopenedCode = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: codeFile.deletingLastPathComponent(), syntheticConfiguration: codeFile))
        let codeDetail = try await reopenedCode.inspect(code.git.plan.workflowID)
        #expect(codeDetail.recoveries.first?.confirmation != nil && codeDetail.recoveries.first?.releasesSettled == false)
        #expect(codeDetail.issues.isEmpty)
        await reopenedCode.close()
        if let output {
            let files = ["review": reviewFile.path, "recovery": codeFile.path]
            try WorkflowDigest.encode(files).write(to: URL(fileURLWithPath: output))
            exported = true
        }
    }
    @Test func workflowWorkspaceShowsUnknownWithoutReplayingAndKeepsMissingUsage() async throws {
        let f = try WorkflowSchedulingFixture(); defer { f.remove() }
        let driver = WorkflowSyntheticDriver(), first = try WorkflowCoordinator(store: f.store, driver: driver)
        let w = try await f.activate(first, steps: [f.step()])
        let dispatch = try #require(try await first.dispatchReady(now: f.now).first)
        let runtime = try WorkflowRuntimeBinding(store: f.store, launch: { _ in throw WorkflowError.invalidValue })
        let coordinator = try WorkflowCoordinator(store: f.store, driver: runtime)
        let session = WorkflowWorkspace(store: f.store, runtime: runtime, coordinator: coordinator)
        let snapshot = try await session.snapshot()
        #expect(snapshot.workflows.first?.state == .paused)
        #expect(snapshot.commands.count == 1 && snapshot.commands.first?.holdsProviderSlot == true)
        #expect(snapshot.commands.first?.id == dispatch.attempt.commandID)
        let detail = try await session.inspect(w.id)
        #expect(detail.usage?.providers.first?.observedInputTokens == nil)
        #expect(detail.usage?.providers.first?.coverage == .unknown)
        #expect(detail.recoveries.isEmpty && detail.reviews.isEmpty)
        #expect(await driver.starts.count == 1)
        await session.close()
    }

    @Test func workflowWorkspaceResumesOriginalPartialReleaseAndReportsMissingSelection() async throws {
        let f = try await WorkflowOrchestrationTests.code(); defer { f.remove() }
        let runtime = try f.binding(), coordinator = try WorkflowCoordinator(store: f.store, driver: runtime)
        try await f.activate(coordinator)
        let d = try f.reserve(), p = try await f.bridge.prepare(d)
        try await f.execute(runtime, d, p)
        let interrupted = WorkflowArtifactOrchestrator(bridge: f.bridge, runtime: runtime, coordinator: coordinator, checkpoint: { point in
            switch point { case .submissionStarted, .abandonmentSaved: throw WorkflowError.conflict; default: break }
        })
        #expect(try await interrupted.finalizePending(workflowID: d.workflowID).failures.count == 1)
        let original = try await interrupted.recovery(workflowID: d.workflowID, attemptID: d.attempt.id)
        let confirmation = WorkflowTerminationConfirmation(processesStopped: true, note: "원래 종료 확인")
        await #expect(throws: WorkflowError.conflict) { try await interrupted.confirmAbandonment(original, confirmation: confirmation) }
        let session = WorkflowWorkspace(store: f.store, runtime: runtime, coordinator: coordinator, bridges: [d.workflowID: f.bridge])
        let detail = try await session.inspect(d.workflowID)
        let item = try #require(detail.recoveries.first)
        #expect(item.confirmation == confirmation && !item.allResolved)
        try await session.confirm(item, confirmation: confirmation)
        let after = try await session.inspect(d.workflowID)
        #expect(after.recoveries.first?.allResolved == false)
        #expect(after.recoveries.first?.releasesSettled == true)
        #expect(try f.store.loadWorkflow(d.workflowID).execution?.results.isEmpty == true)
        try FileManager.default.removeItem(at: f.store.directory.appendingPathComponent("artifacts/finalization-selection-\(d.attempt.id).json"))
        let missing = try await session.inspect(d.workflowID)
        #expect(!missing.issues.isEmpty && missing.recoveries.isEmpty)
        await session.close()
    }

    @Test func workflowWorkspaceReviewDecisionUsesOriginalRequestAndKeepsHistory() async throws {
        let f = try await ReviewDecisionFixture.make(); defer { f.remove() }
        let session = WorkflowWorkspace(store: f.base.base.store, runtime: f.runtime, coordinator: f.coordinator,
            bridges: [f.base.review.workflowID: f.base.bridge])
        let detail = try await session.inspect(f.base.review.workflowID)
        let request = try #require(detail.reviews.first?.request)
        try await session.decide(request, id: UUID(), action: .approve, dispositions: [], reason: "화면에서 후보 확인")
        let after = try await session.inspect(f.base.review.workflowID)
        #expect(after.reviews.first?.recovery?.applied == true)
        #expect(after.workflow.state != .completed)
        #expect(try String(contentsOf: f.base.count, encoding: .utf8) == "run\n")
        await session.close()
    }
}
