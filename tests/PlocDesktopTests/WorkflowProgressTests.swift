import Foundation
import PlocCore
import Testing
@testable import PlocRuntime
@testable import PlocDesktop

@MainActor struct WorkflowProgressTests {
    @Test func stopShowsExitAndUnconfirmedResultSeparatelyForLegacyAndNewAttempts() {
        var attempt = WorkflowAttempt(stepID: UUID(), planID: UUID(), provider: .codex, role: .implementation)
        attempt.outcome = .running
        var command = WorkflowCommandIntent(id: attempt.commandID, workflowID: UUID(), payload: Data())
        var evidence = WorkflowRecoveryEvidence()
        evidence.journalIdentityMatches = true; evidence.receiptMatches = true; evidence.child = .exited
        command.evidence = evidence
        #expect(WorkflowProgressText.outcome(attempt, command: command, control: .stopping) == "종료 미확인")
        #expect(WorkflowProgressText.observation(command).contains("슬롯 보존"))
        evidence.terminalResultMatches = true; command.evidence = evidence
        #expect(WorkflowProgressText.observation(command) == "자식 프로세스 종료 확인 · 슬롯 반환")
        for outcome in [WorkflowAttemptOutcome.running, .unknown] {
            attempt.outcome = outcome
            #expect(WorkflowProgressText.outcome(attempt, command: command, control: .stopped) == "단계 결과 미확정")
        }
        attempt.outcome = .succeeded
        #expect(WorkflowProgressText.outcome(attempt, command: command, control: .stopped) == "성공")
    }

    @Test func workflowEventGapReloadsSnapshotWithoutSubmitting() async throws {
        let engine = WorkflowFeedUIEngine(), model = WorkflowAppModel(engine: engine, interval: .seconds(60))
        await model.open()
        #expect(model.snapshot?.eventSequence == 10)
        await model.refresh()
        #expect(model.snapshot?.eventSequence == 12)
        #expect(await engine.reloads == 1)
        #expect(model.errorMessage == nil)
        #expect(await model.prepareToQuit())
    }
    @Test func workflowSyntheticLaunchRequiresExplicitTemporaryStorageAndRejectsAmbiguousModes() throws {
        #expect(try RuntimeSyntheticLaunch.workflowConfiguration(arguments: ["app"]) == nil)
        for args in [
            ["app", "--workflow-synthetic-config", "/private/tmp/fixture/ui.json"],
            ["app", "--storage-directory", "/Users/shared", "--workflow-synthetic-config", "/Users/shared/ui.json"],
            ["app", "--storage-directory", "/private/tmp/fixture", "--workflow-synthetic-config", "/private/tmp/other/ui.json"],
            ["app", "--storage-directory", "/private/tmp/fixture", "--workflow-synthetic-config", "/private/tmp/fixture/ui.json", "--comparison-read-only"]
        ] { #expect(throws: (any Error).self) { try RuntimeSyntheticLaunch.workflowConfiguration(arguments: args) } }
        #expect(try RuntimeSyntheticLaunch.workflowConfiguration(arguments: ["app", "--storage-directory", "/private/tmp/fixture", "--workflow-synthetic-config", "/private/tmp/fixture/ui.json"])?.path == "/private/tmp/fixture/ui.json")
    }
    @Test func workflowOpeningAbsentStoreDoesNotCreatePersonalData() async throws {
        let root = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("workflow-ui-absent-" + UUID().uuidString)
        let model = WorkflowAppModel(directory: root)
        #expect(model.availability == .loading)
        await model.open(); await model.refresh()
        #expect(model.availability == .unregistered && model.errorMessage == nil && !model.canCompose)
        #expect(!model.ownsEngine && model.workflows.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: root.path))
        let partialStore = root.appendingPathComponent("Workflows")
        try FileManager.default.createDirectory(at: partialStore, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        await model.reload()
        #expect(model.availability == .failed && model.errorMessage?.contains("corrupt") == true)
        try FileManager.default.removeItem(at: partialStore)
        await model.reload()
        #expect(model.availability == .unregistered && model.errorMessage == nil)
        #expect(await model.prepareToQuit())
    }
    @Test func workflowOwnsOneObservationLoopAndCancelsItBeforeClosing() async throws {
        let engine = WorkflowUIEngine(), model = WorkflowAppModel(engine: engine, interval: .seconds(60))
        await model.open(); await model.open()
        #expect(model.ownsEngine && model.observing && model.workflows.count == 2)
        #expect(model.availability == .ready && !model.canCompose && !model.offersFirstTask)
        #expect(await engine.snapshots == 1)
        #expect(await model.prepareToQuit())
        #expect(await engine.closed && !model.observing && !model.ownsEngine)
        await model.refresh()
        #expect(await engine.snapshots == 1)
    }
    @Test func reopeningAbsentStoreClearsPreviousInbox() async throws {
        let root = URL(fileURLWithPath: RuntimePath.canonical(FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)))
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: root) }
        let store = try WorkflowStore.open(storageDirectory: root)
        store.close()
        let model = WorkflowAppModel(directory: root)
        await model.open()
        #expect(model.availability == .ready && model.snapshot != nil)
        #expect(await model.prepareToQuit())
        try FileManager.default.moveItem(at: root.appendingPathComponent("Workflows"), to: root.appendingPathComponent("previous"))
        await model.resumeAfterCancelledQuit()
        #expect(model.availability == .unregistered && model.snapshot == nil && model.lastSuccessfulObservation == nil)
        #expect(await model.prepareToQuit())
    }
    @Test func workflowFailedObservationKeepsSnapshotAndShowsError() async throws {
        let engine = WorkflowUIEngine(), model = WorkflowAppModel(engine: engine, interval: .seconds(60))
        await model.open()
        let ids = model.workflows.map(\.id)
        let success = try #require(model.lastSuccessfulObservation)
        await engine.failSnapshots()
        await model.refresh()
        #expect(!ids.isEmpty && model.workflows.map(\.id) == ids && model.errorMessage != nil)
        #expect(model.availability == .failed && model.lastSuccessfulObservation == success)
        #expect(await model.prepareToQuit())
    }
    @Test func workflowLateDetailCannotReplaceAnotherProject() async throws {
        let engine = WorkflowUIEngine(), model = WorkflowAppModel(engine: engine, interval: .seconds(60))
        await model.open()
        let ids = model.workflows.map(\.id)
        try #require(ids.count == 2)
        model.select(ids[0]); await engine.delayInspection()
        let pending = Task { await model.inspect() }
        await engine.waitForInspection()
        #expect(!(await model.prepareToQuit()))
        #expect(await !engine.closed)
        model.select(ids[1]); await engine.releaseInspection()
        await pending.value
        #expect(model.selectedID == ids[1] && model.detail == nil)
        await model.inspect()
        #expect(model.detail?.workflow.id == ids[1])
        #expect(await model.prepareToQuit())
    }
    @Test func workflowDuplicateConfirmationCannotReplaceInFlightChoice() async throws {
        let engine = WorkflowUIEngine(), model = WorkflowAppModel(engine: engine, interval: .seconds(60))
        await model.open(); model.select(try #require(model.workflows.first?.id)); await model.inspect()
        let recovery = try #require(model.detail?.recoveries.first)
        await engine.delayConfirmation()
        let first = Task { await model.confirm(recovery, stopped: true, note: "최초 확인") }
        await engine.waitForConfirmation()
        await model.confirm(recovery, stopped: true, note: "중복 클릭")
        #expect(await engine.confirmations == [.init(processesStopped: true, note: "최초 확인")])
        #expect(!(await model.prepareToQuit()))
        await engine.releaseConfirmation(); await first.value
        #expect(model.pendingRecovery?.confirmation.note == "최초 확인")
        #expect(model.actionError != nil)
        #expect(await model.prepareToQuit())
    }
    @Test func workflowUncertainReleaseKeepsOriginalSelectionUntilExplicitRetry() async throws {
        let engine = WorkflowUIEngine(), model = WorkflowAppModel(engine: engine, interval: .seconds(60))
        await model.open(); model.select(try #require(model.workflows.first?.id)); await model.inspect()
        let recovery = try #require(model.detail?.recoveries.first)
        await model.confirm(recovery, stopped: false, note: "확인 아님")
        #expect(await engine.confirmations.isEmpty)
        await model.confirm(recovery, stopped: true, note: "원래 사람 확인")
        #expect(model.pendingRecovery?.confirmation.note == "원래 사람 확인")
        await model.confirm(recovery, stopped: true, note: "다른 입력")
        #expect(await engine.confirmations.count == 1)
        await model.confirm(recovery, stopped: true, note: "원래 사람 확인")
        #expect(await engine.confirmations.count == 2)
        #expect(await engine.confirmations.allSatisfy { $0 == .init(processesStopped: true, note: "원래 사람 확인") })
        #expect(await model.prepareToQuit())
    }
}

actor WorkflowFeedUIEngine: WorkflowProgressAppEngine {
    let base = WorkflowUIEngine()
    var reloads = 0
    func updates(after sequence: UInt64?) async throws -> WorkflowWorkspaceFeed {
        let records = base.records
        if sequence == nil { return .init(after: nil, sequence: 10, replacesAll: true, workflows: records, commands: [], events: []) }
        return .init(after: sequence, sequence: 12, replacesAll: false, workflows: [], commands: [], events: [])
    }
    func snapshot(observing: Bool) async throws -> WorkflowWorkspaceSnapshot {
        reloads += 1
        return .init(workflows: base.records, commands: [], issues: [], sampledAt: Date(), eventSequence: 12)
    }
    func inspect(_ id: UUID) async throws -> WorkflowWorkspaceDetail { try await base.inspect(id) }
    func confirm(_ recovery: WorkflowWorkspaceRecovery, confirmation: WorkflowTerminationConfirmation) throws { throw WorkflowError.invalidValue }
    func decide(_ request: WorkflowCandidateReviewRequest, id: UUID, action: WorkflowCandidateReviewDecision.Action,
                dispositions: [WorkflowReviewDisposition], reason: String) throws { throw WorkflowError.invalidValue }
    func pause(_ id: UUID, revision: UInt64) throws { throw WorkflowError.invalidValue }
    func resume(_ id: UUID, revision: UInt64) throws { throw WorkflowError.invalidValue }
    func stop(_ id: UUID, revision: UInt64) throws { throw WorkflowError.invalidValue }
    func close() async { await base.close() }
}

actor WorkflowUIEngine: WorkflowAppEngine {
    let records = (0..<2).map { WorkflowRecord(projectID: UUID(), goal: "합성 프로젝트 \($0)") }
    var snapshots = 0, closed = false, fail = false
    var confirmations: [WorkflowTerminationConfirmation] = []
    private var delay = false
    private var entered = false
    private var waiting: CheckedContinuation<Void, Never>?
    private var started: CheckedContinuation<Void, Never>?
    private var delayConfirm = false, confirmationEntered = false
    private var confirmationWaiting: CheckedContinuation<Void, Never>?
    private var confirmationStarted: CheckedContinuation<Void, Never>?
    func snapshot(observing: Bool) throws -> WorkflowWorkspaceSnapshot {
        snapshots += 1
        if fail { throw WorkflowError.conflict }
        return .init(workflows: records, commands: [], issues: [], sampledAt: Date())
    }
    func failSnapshots() { fail = true }
    func delayInspection() { delay = true }
    func waitForInspection() async { if !entered { await withCheckedContinuation { started = $0 } } }
    func releaseInspection() { delay = false; waiting?.resume(); waiting = nil }
    func inspect(_ workflowID: UUID) async throws -> WorkflowWorkspaceDetail {
        if delay {
            entered = true; started?.resume(); started = nil
            await withCheckedContinuation { waiting = $0 }
        }
        let record = try #require(records.first { $0.id == workflowID })
        let recovery = WorkflowFinalizationRecoverySnapshot(workflowID: workflowID, attemptID: record.projectID,
            selectionDigest: String(repeating: "a", count: 64), progressDigest: nil, validations: [])
        return .init(workflow: record, usage: nil, recoveries: [.code(recovery, nil)], reviews: [], requests: [], issues: [], sampledAt: Date())
    }
    func delayConfirmation() { delayConfirm = true }
    func waitForConfirmation() async { if !confirmationEntered { await withCheckedContinuation { confirmationStarted = $0 } } }
    func releaseConfirmation() { delayConfirm = false; confirmationWaiting?.resume(); confirmationWaiting = nil }
    func confirm(_ recovery: WorkflowWorkspaceRecovery, confirmation: WorkflowTerminationConfirmation) async throws {
        confirmations.append(confirmation)
        if delayConfirm {
            confirmationEntered = true; confirmationStarted?.resume(); confirmationStarted = nil
            await withCheckedContinuation { confirmationWaiting = $0 }
        }
        throw WorkflowError.conflict
    }
    func decide(_ request: WorkflowCandidateReviewRequest, id: UUID, action: WorkflowCandidateReviewDecision.Action,
                dispositions: [WorkflowReviewDisposition], reason: String) throws { throw WorkflowError.invalidValue }
    func pause(_ workflowID: UUID, revision: UInt64) throws { throw WorkflowError.invalidValue }
    func stop(_ workflowID: UUID, revision: UInt64) throws { throw WorkflowError.invalidValue }
    func close() { closed = true }
}
