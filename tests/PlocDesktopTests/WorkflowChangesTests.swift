import Foundation
import PlocCore
import Testing
@testable import PlocRuntime
@testable import PlocDesktop

@MainActor struct WorkflowChangesTests {
    @Test func planReviewNeverOpensCandidateApplication() async throws {
        let engine = WorkflowChangesUIEngine(), model = WorkflowAppModel(engine: engine, interval: .seconds(60))
        await engine.usePlanReview()
        await model.open(); model.select(engine.records[0].id); await model.inspect()
        let item = try #require(model.detail?.reviews.first)
        #expect(item.purpose == .plan)
        await model.inspectChanges(item)
        #expect(await engine.calls.isEmpty)
        await model.inspectInitialDelivery(item)
        #expect(model.initialDelivery == nil && model.changes == nil && model.merge == nil)
        #expect(await model.prepareToQuit())
    }
    @Test func workflowInitialDeliveryShowsSeparateApprovalReceiptOnSuccess() async throws {
        let engine = WorkflowChangesUIEngine(), model = WorkflowAppModel(engine: engine, interval: .seconds(60))
        await model.open(); model.select(engine.records[0].id); await model.inspect()
        let item = try #require(model.detail?.reviews.first)
        await model.inspectInitialDelivery(item)
        await model.applyInitialDelivery(confirmed: true, reason: "최초 반영 범위 확인", durationSeconds: 900)
        #expect(model.merge?.state == .applied && model.merge?.intent.initialApproval?.reason == "최초 반영 범위 확인")
        #expect(model.initialDelivery == nil && model.changes == nil && model.changesError == nil)
        #expect(await engine.initialCalls == 1)
        #expect(await engine.applyCalls == 0)
        #expect(await engine.e2eRuns == 0)
        #expect(await model.prepareToQuit())
    }
    @Test func workflowInitialDeliveryRequiresDisplayConfirmationAndDropsLateResults() async throws {
        let engine = WorkflowChangesUIEngine(), model = WorkflowAppModel(engine: engine, interval: .seconds(60))
        await engine.enableInitial(delays: true)
        await model.open(); model.select(engine.records[0].id); await model.inspect()
        let item = try #require(model.detail?.reviews.first)
        await model.applyInitialDelivery(confirmed: true, reason: "조회 전", durationSeconds: 900)
        #expect(await engine.initialCalls == 0)
        await model.inspectInitialDelivery(item)
        try #require(model.initialDelivery?.candidate.dispatch == item.dispatch)
        await model.applyChanges()
        await model.applyInitialDelivery(confirmed: false, reason: "확인 전", durationSeconds: 900)
        await model.applyInitialDelivery(confirmed: true, reason: "", durationSeconds: 900)
        #expect(await engine.applyCalls == 0)
        #expect(await engine.initialCalls == 0)
        let pending = Task { await model.applyInitialDelivery(confirmed: true, reason: "범위 확인", durationSeconds: 300) }
        await engine.waitForRead()
        await model.applyInitialDelivery(confirmed: true, reason: "중복", durationSeconds: 300)
        #expect(await engine.initialCalls == 1)
        model.select(engine.records[1].id)
        await engine.release(); await pending.value
        #expect(model.initialDelivery == nil && model.merge == nil && model.changes == nil)
        #expect(await model.prepareToQuit())
    }
    @Test(arguments: [false, true]) func workflowInitialDeliveryRejectsForeignAndFailedResults(foreign: Bool) async throws {
        let engine = WorkflowChangesUIEngine(), model = WorkflowAppModel(engine: engine, interval: .seconds(60))
        await engine.enableInitial(foreign: foreign, fails: !foreign)
        await model.open(); model.select(engine.records[0].id); await model.inspect()
        let item = try #require(model.detail?.reviews.first)
        await model.inspectInitialDelivery(item)
        await model.applyInitialDelivery(confirmed: true, reason: "범위 확인", durationSeconds: 300)
        #expect(model.initialDelivery == nil && model.changesError != nil && model.merge == nil)
        await model.applyInitialDelivery(confirmed: true, reason: "자동 재시도 차단", durationSeconds: 300)
        #expect(await engine.initialCalls == (foreign ? 0 : 1))
        #expect(await model.prepareToQuit())
    }
    @Test func workflowContinuationRequiresFreshDisplayConfirmationAndRejectsDuplicateLateResult() async throws {
        let engine = WorkflowChangesUIEngine(), model = WorkflowAppModel(engine: engine, interval: .seconds(60))
        await engine.enableContinuation(delays: true)
        await model.open(); model.select(engine.records[0].id); await model.inspect()
        await model.continueDelivery(confirmed: true, reason: "조회 전", durationSeconds: 900)
        #expect(await engine.continuationCalls == 0)
        await model.inspectDeliveryContinuation()
        #expect(model.deliveryContinuation?.action == .e2e)
        await model.continueDelivery(confirmed: false, reason: "확인 전", durationSeconds: 900)
        await model.continueDelivery(confirmed: true, reason: "", durationSeconds: 900)
        await model.continueDelivery(confirmed: true, reason: "범위 밖 기한", durationSeconds: 3601)
        #expect(await engine.continuationCalls == 0)
        let pending = Task { await model.continueDelivery(confirmed: true, reason: "범위 확인", durationSeconds: 900) }
        await engine.waitForRead()
        await model.continueDelivery(confirmed: true, reason: "중복", durationSeconds: 900)
        #expect(await engine.continuationCalls == 1)
        #expect(!(await model.prepareToQuit()))
        model.select(engine.records[1].id)
        await engine.release(); await pending.value
        #expect(model.deliveryContinuation == nil && model.merge == nil && model.e2e == nil && model.deliveryContinuationError == nil)
        #expect(await model.prepareToQuit())
    }
    @Test(arguments: [false, true]) func workflowContinuationRejectsForeignOrFailedApproval(foreign: Bool) async throws {
        let engine = WorkflowChangesUIEngine(), model = WorkflowAppModel(engine: engine, interval: .seconds(60))
        await engine.enableContinuation(fails: !foreign, foreign: foreign)
        await model.open(); model.select(engine.records[0].id); await model.inspect()
        await model.inspectDeliveryContinuation()
        await model.continueDelivery(confirmed: true, reason: "범위 확인", durationSeconds: 900)
        #expect(model.deliveryContinuation == nil && model.deliveryContinuationError != nil)
        #expect(await engine.continuationCalls == (foreign ? 0 : 1))
        await model.continueDelivery(confirmed: true, reason: "오류 후 재시도", durationSeconds: 900)
        #expect(await engine.continuationCalls == (foreign ? 0 : 1))
        #expect(await model.prepareToQuit())
    }
    @Test func workflowContinuationConnectsSuccessfulResultToE2E() async throws {
        let engine = WorkflowChangesUIEngine(), model = WorkflowAppModel(engine: engine, interval: .seconds(60))
        await engine.enableContinuation()
        await model.open(); model.select(engine.records[0].id); await model.inspect()
        await model.inspectDeliveryContinuation()
        await model.continueDelivery(confirmed: true, reason: "범위 확인", durationSeconds: 300)
        #expect(model.e2e?.state == .passed && model.deliveryContinuation == nil && model.deliveryContinuationError == nil)
        #expect(await engine.continuationCalls == 1)
        #expect(await model.prepareToQuit())
    }
    @Test func workflowDeliveryConfirmationDropsLateResponseAndBlocksDuplicate() async throws {
        let engine = WorkflowChangesUIEngine(), model = WorkflowAppModel(engine: engine, interval: .seconds(60))
        await engine.enableDeliveryRecovery(delays: true)
        await model.open(); model.select(engine.records[0].id); await model.inspect()
        let recovery = try #require(model.deliveryRecoveries.first)
        let pending = Task { await model.confirmDeliveryTermination(recovery, processesStopped: true, note: "종료 확인") }
        await engine.waitForRead()
        await model.confirmDeliveryTermination(recovery, processesStopped: true, note: "중복")
        #expect(await engine.deliveryConfirmations == 1)
        #expect(!(await model.prepareToQuit()))
        model.select(engine.records[1].id)
        await engine.release(); await pending.value
        #expect(model.deliveryRecoveries.isEmpty && model.merge == nil && model.e2e == nil && model.deliveryRecoveryError == nil)
        #expect(await model.prepareToQuit())
    }
    @Test func workflowDeliveryConfirmationFailureRequiresReload() async throws {
        let engine = WorkflowChangesUIEngine(), model = WorkflowAppModel(engine: engine, interval: .seconds(60))
        await engine.enableDeliveryRecovery(fails: true)
        await model.open(); model.select(engine.records[0].id); await model.inspect()
        let recovery = try #require(model.deliveryRecoveries.first)
        await model.confirmDeliveryTermination(recovery, processesStopped: true, note: "종료 확인")
        #expect(model.deliveryRecoveries.isEmpty && model.merge == nil && model.e2e == nil && model.deliveryRecoveryError != nil)
        await model.restartE2E()
        #expect(await engine.e2eRestarts == 0)
        #expect(await model.prepareToQuit())
    }
    @Test func workflowDeliveryRecoveryRejectsForeignEvidence() async throws {
        let engine = WorkflowChangesUIEngine(), model = WorkflowAppModel(engine: engine, interval: .seconds(60))
        await engine.enableDeliveryRecovery(foreign: true)
        await model.open(); model.select(engine.records[0].id); await model.inspect()
        #expect(model.deliveryRecoveries.isEmpty && model.deliveryRecoveryError != nil)
        #expect(await engine.deliveryConfirmations == 0)
        #expect(await model.prepareToQuit())
    }
    @Test func workflowDeliveryRecoveryRequiresConfirmationAndSeparateE2ERestart() async throws {
        let engine = WorkflowChangesUIEngine(), model = WorkflowAppModel(engine: engine, interval: .seconds(60))
        await engine.enableDeliveryRecovery()
        await model.open(); model.select(engine.records[0].id); await model.inspect()
        let item = try #require(model.detail?.reviews.first)
        await model.inspectChanges(item)
        let recovery = try #require(model.deliveryRecoveries.first)
        await model.confirmDeliveryTermination(recovery, processesStopped: false, note: "확인 전")
        #expect(await engine.deliveryConfirmations == 0)
        await model.confirmDeliveryTermination(recovery, processesStopped: true, note: "종료 확인")
        #expect(await engine.deliveryConfirmations == 1)
        #expect(model.e2e?.state == .incomplete && model.e2e?.terminationRelease != nil)
        #expect(await engine.e2eRuns == 0)
        #expect(await engine.e2eRestarts == 0)
        await model.runE2E()
        #expect(await engine.e2eRuns == 0)
        await model.restartE2E()
        #expect(await engine.e2eRestarts == 1)
        #expect(model.e2e?.state == .passed)
        #expect(await model.prepareToQuit())
    }
    @Test(arguments: [false, true]) func workflowCancellationFailureDoesNotShowRetiredApproval(foreign: Bool) async throws {
        let engine = WorkflowChangesUIEngine(), model = WorkflowAppModel(engine: engine, interval: .seconds(60))
        await engine.enableCancellation(fails: !foreign, foreign: foreign)
        await model.open(); model.select(engine.records[0].id); await model.inspect()
        await model.cancelMerge(reason: "정확한 취소 결과 필요")
        #expect(await engine.cancelCalls == 1)
        #expect(model.merge == nil && model.changes == nil && model.changesError != nil)
        #expect(!model.canControlImplementation)
        #expect(await model.prepareToQuit())
    }

    @Test func workflowCancellationDropsLateResponseAndBlocksDuplicate() async throws {
        let engine = WorkflowChangesUIEngine(), model = WorkflowAppModel(engine: engine, interval: .seconds(60))
        await engine.enableCancellation(delays: true)
        await model.open(); model.select(engine.records[0].id); await model.inspect()
        let pending = Task { await model.cancelMerge(reason: "한 번만 취소") }
        await engine.waitForRead()
        await model.cancelMerge(reason: "중복 취소")
        #expect(await engine.cancelCalls == 1)
        #expect(!(await model.prepareToQuit()))
        model.select(engine.records[1].id)
        await engine.release(); await pending.value
        #expect(model.merge == nil && model.changes == nil && model.changesError == nil)
        #expect(await model.prepareToQuit())
    }

    @Test func workflowCancellationRequiresExplicitReloadBeforeNewApproval() async throws {
        let engine = WorkflowChangesUIEngine(), model = WorkflowAppModel(engine: engine, interval: .seconds(60))
        await engine.enableCancellation()
        await model.open(); model.select(engine.records[0].id); await model.inspect()
        let item = try #require(model.detail?.reviews.first)
        await model.inspectChanges(item)
        #expect(model.merge?.state == .notApplied && model.changes == nil)
        await model.cancelMerge(reason: " ")
        #expect(await engine.cancelCalls == 0)
        await model.cancelMerge(reason: "미반영 승인 취소")
        #expect(model.merge?.cancellation != nil && model.changes == nil)
        #expect(!model.canControlImplementation)
        await model.applyChanges()
        #expect(await engine.applyCalls == 0)
        await model.inspectChanges(item)
        #expect(model.changes != nil && model.changesError == nil)
        await model.applyChanges()
        #expect(await engine.applyCalls == 1)
        #expect(model.merge?.state == .applied && model.merge?.cancellation == nil)
        #expect(await model.prepareToQuit())
    }

    @Test func workflowProgressInspectionRestoresMergeAndE2EWithoutRunning() async throws {
        let engine = WorkflowChangesUIEngine(), model = WorkflowAppModel(engine: engine, interval: .seconds(60))
        await engine.enableE2E()
        await model.open(); model.select(engine.records[0].id); await model.inspect()
        #expect(model.merge?.state == .applied)
        #expect(model.e2e?.state == .notRun)
        #expect(model.deliveryState == .e2eNotRun && !model.canControlImplementation)
        #expect(await engine.e2eRuns == 0)
        #expect(await engine.applyCalls == 0)
        #expect(await engine.calls.isEmpty)
        #expect(await model.prepareToQuit())
    }
    @Test func workflowUnknownMergeNeverFallsBackToFreshApproval() async throws {
        let engine = WorkflowChangesUIEngine(), model = WorkflowAppModel(engine: engine, interval: .seconds(60))
        await model.open(); model.select(engine.records[0].id); await model.inspect()
        let item = try #require(model.detail?.reviews.first)
        await engine.failMergeLookup()
        await model.inspectChanges(item)
        #expect(await engine.mergeCalls == [item.dispatch])
        #expect(await engine.calls.isEmpty)
        #expect(model.merge == nil && model.changes == nil && model.changesError != nil)
        await model.applyChanges()
        #expect(await engine.applyCalls == 0)
        #expect(await model.prepareToQuit())
    }

    @Test func workflowChangesShowsFailureWithoutInventingCandidate() async throws {
        let engine = WorkflowChangesUIEngine(), model = WorkflowAppModel(engine: engine, interval: .seconds(60))
        await model.open(); model.select(engine.records[0].id); await model.inspect()
        let item = try #require(model.detail?.reviews.first)
        await model.inspectChanges(item)
        #expect(await engine.calls == [item.dispatch])
        #expect(model.changes == nil && model.changesError != nil)
        #expect(await model.prepareToQuit())
    }
    @Test func workflowChangesDropsLateFailureAfterProjectSelectionAndBlocksDuplicateLoad() async throws {
        let engine = WorkflowChangesUIEngine(), model = WorkflowAppModel(engine: engine, interval: .seconds(60))
        await model.open(); model.select(engine.records[0].id); await model.inspect()
        let item = try #require(model.detail?.reviews.first)
        await engine.delay()
        let pending = Task { await model.inspectChanges(item) }
        await engine.waitForRead()
        await model.inspectChanges(item)
        #expect(await engine.calls == [item.dispatch])
        #expect(!(await model.prepareToQuit()))
        model.select(engine.records[1].id)
        await engine.release(); await pending.value
        #expect(model.changes == nil && model.changesError == nil)
        #expect(await model.prepareToQuit())
    }
}

private actor WorkflowChangesUIEngine: WorkflowInitialDeliveryAppEngine, WorkflowFailureFollowUpAppEngine, WorkflowRefinementAppEngine, WorkflowMergeCancellationAppEngine, WorkflowDeliveryRecoveryAppEngine, WorkflowDeliveryContinuationAppEngine {
    private var planReview = false
    func usePlanReview() { planReview = true }
    var initialCalls = 0
    private var initialDelays = false, initialForeign = false, initialFails = false
    func enableInitial(delays: Bool = false, foreign: Bool = false, fails: Bool = false) {
        initialDelays = delays; initialForeign = foreign; initialFails = fails
    }
    func initialDelivery(_ dispatch: WorkflowDispatch) throws -> WorkflowInitialDeliveryPreview {
        var target = dispatch
        if initialForeign { target = .init(workflowID: UUID(), projectID: dispatch.projectID, planDigest: dispatch.planDigest,
            attempt: dispatch.attempt, reservation: dispatch.reservation) }
        let merge = Self.merge(target).intent, oid = merge.candidate.commitOID
        let review = WorkflowClaudeReview(result: .init(schemaVersion: 1, binding: .init(planHash: target.planDigest,
            baseOID: oid, instructionVersion: 1, testConfigurationVersion: 1, manifestDigest: target.planDigest),
            coverage: .init(complete: true, omissions: []), findings: [], verdict: .accept), sessionID: "synthetic",
            effectiveModel: nil, rawDigest: target.planDigest, source: .synthetic)
        return .init(candidate: .init(dispatch: target, candidate: merge.candidate,
            changes: .init(projectID: target.projectID, artifact: nil, artifactIDs: merge.candidate.artifactIDs,
                baseOID: oid, candidateOID: oid, targetOID: oid, diff: "synthetic", files: []),
            review: review, validations: [], decision: merge.decision, target: merge.target, sampledAt: Date()),
            workflowDigest: target.planDigest, originalDeadline: Date().addingTimeInterval(-60))
    }
    func applyInitialDelivery(_ shown: WorkflowInitialDeliveryPreview, reason: String, durationSeconds: Int) async throws -> WorkflowMergeSnapshot {
        initialCalls += 1
        if initialDelays {
            entered = true; started?.resume(); started = nil
            await withCheckedContinuation { waiting = $0 }
        }
        if initialFails { throw WorkflowStoreError.storageBlocked }
        let original = Self.merge(shown.candidate.dispatch).intent
        let approval = try WorkflowInitialDeliveryApproval(shown, reason: reason, durationSeconds: durationSeconds)
        let intent = WorkflowMergeIntent(id: approval.executionID, dispatch: approval.dispatch, candidate: approval.candidate,
            target: approval.target, decision: approval.decision, approvedAt: approval.approvedAt, launcher: original.launcher,
            launcherDigest: original.launcherDigest, gitExecutable: original.gitExecutable, gitDigest: original.gitDigest,
            initialApproval: approval)
        return .init(intent: intent, state: .applied, journalDigest: shown.workflowDigest, message: "최초 반영됨")
    }
    var continuationCalls = 0
    private var continuationDelays = false, continuationFails = false, continuationForeign = false
    func enableContinuation(delays: Bool = false, fails: Bool = false, foreign: Bool = false) {
        includesE2E = true; e2eState = .notRun
        continuationDelays = delays; continuationFails = fails; continuationForeign = foreign
    }
    func deliveryContinuation(_ merge: WorkflowMergeSnapshot) throws -> WorkflowDeliveryContinuationPreview {
        let source = continuationForeign ? Self.merge(merge.intent.dispatch) : merge
        return .init(merge: source, e2e: try e2eStatus(source.intent), action: .e2e, workflowDigest: merge.journalDigest,
            originalDeadline: Date().addingTimeInterval(-60), originalAttemptDeadline: Date().addingTimeInterval(-60), diff: "synthetic diff")
    }
    func continueDelivery(_ shown: WorkflowDeliveryContinuationPreview, reason: String, durationSeconds: Int) async throws -> WorkflowMergeSnapshot {
        continuationCalls += 1
        if continuationDelays {
            entered = true; started?.resume(); started = nil
            await withCheckedContinuation { waiting = $0 }
        }
        if continuationFails { throw WorkflowStoreError.storageBlocked }
        e2eState = .passed
        return shown.merge
    }
    private var recoveryEnabled = false
    private var deliveryDelays = false, deliveryFails = false, deliveryForeign = false
    private var deliveryRelease: WorkflowDeliveryTerminationRelease?
    var deliveryConfirmations = 0, e2eRestarts = 0
    func enableDeliveryRecovery(delays: Bool = false, fails: Bool = false, foreign: Bool = false) {
        includesE2E = true; recoveryEnabled = true; deliveryDelays = delays; deliveryFails = fails; deliveryForeign = foreign
    }
    func deliveryRecoveries(_ intent: WorkflowMergeIntent) throws -> [WorkflowDeliveryRecovery] {
        guard recoveryEnabled, deliveryRelease == nil else { return [] }
        return [.init(id: intent.id, mergeID: deliveryForeign ? UUID() : intent.id, kind: .e2e, intentDigest: intent.launcherDigest,
            recordDigest: intent.launcherDigest, children: [])]
    }
    func confirmDeliveryTermination(_ intent: WorkflowMergeIntent, recovery: WorkflowDeliveryRecovery,
                                      confirmation: WorkflowTerminationConfirmation) async throws {
        deliveryConfirmations += 1
        if deliveryFails { throw WorkflowStoreError.storageBlocked }
        if deliveryDelays {
            entered = true; started?.resume(); started = nil
            await withCheckedContinuation { waiting = $0 }
        }
        deliveryRelease = .init(recovery: recovery, confirmation: confirmation, confirmedAt: Date())
    }
    func restartE2E(_ merge: WorkflowMergeSnapshot, previous: WorkflowE2ESnapshot) throws -> WorkflowE2ESnapshot {
        e2eRestarts += 1; recoveryEnabled = false
        return .init(mergeID: merge.intent.id, candidateOID: merge.intent.candidate.commitOID, state: .passed,
            targetPreserved: true, command: nil, commands: [], failure: nil, worktree: nil)
    }
    let records = (0..<2).map { WorkflowRecord(projectID: UUID(), goal: "후보 조회 \($0)") }
    var calls: [WorkflowDispatch] = []
    var mergeCalls: [WorkflowDispatch] = []
    var applyCalls = 0
    var followUpCalls = 0
    var controlCalls = 0
    var cancelCalls = 0
    private var cancellationEnabled = false
    private var cancellationFails = false, cancellationForeign = false, cancellationDelays = false
    func enableCancellation(fails: Bool = false, foreign: Bool = false, delays: Bool = false) {
        includesE2E = true; cancellationEnabled = true
        cancellationFails = fails; cancellationForeign = foreign; cancellationDelays = delays
    }
    func cancelMerge(_ snapshot: WorkflowMergeSnapshot, reason: String) async throws -> WorkflowMergeSnapshot {
        cancelCalls += 1
        if cancellationFails { throw WorkflowStoreError.storageBlocked }
        if cancellationDelays {
            entered = true; started?.resume(); started = nil
            await withCheckedContinuation { waiting = $0 }
        }
        let value = WorkflowMergeCancellation(intent: snapshot.intent, journalDigest: snapshot.journalDigest,
            reason: reason, cancelledAt: Date())
        let result = WorkflowMergeSnapshot(intent: snapshot.intent, state: .notApplied,
            journalDigest: cancellationForeign ? "other-journal" : snapshot.journalDigest, message: "취소됨", cancellation: value)
        mergeValue = result; return result
    }
    private var inspectionFails = false, foreignDelivery = false
    func failInspection() { inspectionFails = true }
    func useForeignDelivery() { foreignDelivery = true }
    private var delayFollowUp = true, failFollowUp = false, failFollowUpRefresh = false, failSnapshot = false
    func immediateFollowUp(fail: Bool = false, failRefresh: Bool = false) {
        delayFollowUp = false; failFollowUp = fail; failFollowUpRefresh = failRefresh
    }
    func createFailureFollowUp(_ merge: WorkflowMergeIntent, evidence: WorkflowE2ESnapshot) async throws -> UUID {
        followUpCalls += 1
        if failFollowUp { failFollowUp = false; throw WorkflowStoreError.storageBlocked }
        if delayFollowUp {
            entered = true; started?.resume(); started = nil
            await withCheckedContinuation { waiting = $0 }
        }
        failSnapshot = failFollowUpRefresh; failFollowUpRefresh = false
        return records[1].id
    }
    let artifactID = UUID()
    private var includesRefinement = false
    var refinementCalls: [(UUID, String)] = []
    func enableRefinement() { includesRefinement = true }
    func refineChanges(_ preview: WorkflowIntegrationPreview, artifactID: UUID, instruction: String) async throws {
        refinementCalls.append((artifactID, instruction))
        entered = true; started?.resume(); started = nil
        await withCheckedContinuation { waiting = $0 }
        throw WorkflowError.conflict
    }
    private var mergeFailure = false
    func failMergeLookup() { mergeFailure = true }
    func mergeStatus(_ dispatch: WorkflowDispatch) throws -> WorkflowMergeSnapshot? {
        mergeCalls.append(dispatch)
        if mergeFailure { throw WorkflowArtifactError.incomplete }
        if includesE2E {
            if mergeValue == nil { mergeValue = Self.merge(dispatch) }
            return mergeValue
        }
        return nil
    }
    func applyChanges(_ preview: WorkflowIntegrationPreview) throws -> WorkflowMergeSnapshot {
        applyCalls += 1
        if cancellationEnabled, let previous = mergeValue {
            var intent = Self.merge(preview.dispatch).intent
            intent.supersedesIntentID = previous.intent.id
            let result = WorkflowMergeSnapshot(intent: intent, state: .applied, journalDigest: previous.journalDigest, message: "새 승인 반영")
            mergeValue = result; return result
        }
        throw WorkflowArtifactError.invalidBinding
    }
    func completeMergeFiles(_ snapshot: WorkflowMergeSnapshot, reason: String) throws -> WorkflowMergeSnapshot {
        throw WorkflowArtifactError.invalidBinding
    }
    private var includesE2E = false, e2eLookupFails = false, delaysE2ERun = false
    private var mergeValue: WorkflowMergeSnapshot?
    private var e2eState: WorkflowE2EState = .notRun
    var e2eRuns = 0
    func enableE2E(lookupFails: Bool = false, delayRun: Bool = false) {
        includesE2E = true; e2eLookupFails = lookupFails; delaysE2ERun = delayRun
    }
    func e2eStatus(_ merge: WorkflowMergeIntent) throws -> WorkflowE2ESnapshot {
        if e2eLookupFails { throw WorkflowValidationError.incomplete }
        if recoveryEnabled {
            return .init(mergeID: merge.id, candidateOID: merge.candidate.commitOID, state: .incomplete,
                targetPreserved: nil, command: nil, commands: [], failure: nil, worktree: nil, terminationRelease: deliveryRelease)
        }
        var command = WorkflowE2ECommand(kind: .validation, executable: URL(fileURLWithPath: "/synthetic/e2e"),
            arguments: [], directory: URL(fileURLWithPath: "/synthetic"), environment: [:], timeout: 5)
        command.terminationConfirmed = true; command.exitCode = 7
        return .init(mergeID: merge.id, candidateOID: merge.candidate.commitOID, state: e2eState,
            targetPreserved: e2eState == .notRun ? nil : true, command: nil,
            commands: e2eState == .notRun ? [] : [command], failure: nil, worktree: nil)
    }
    func runE2E(_ merge: WorkflowMergeSnapshot) async throws -> WorkflowE2ESnapshot {
        e2eRuns += 1
        if delaysE2ERun {
            entered = true; started?.resume(); started = nil
            await withCheckedContinuation { waiting = $0 }
        }
        e2eState = .failed
        return try e2eStatus(merge.intent)
    }
    private static func merge(_ dispatch: WorkflowDispatch) -> WorkflowMergeSnapshot {
        let identity = RuntimeFileIdentity(path: "/private/tmp/synthetic-ui-only", device: 0, inode: 0)
        let digest = String(repeating: "a", count: 64), oid = String(repeating: "b", count: 40)
        let candidate = WorkflowGitCandidate(projectID: dispatch.projectID, workflowID: dispatch.workflowID, planDigest: dispatch.planDigest,
            baseOID: oid, commitOID: oid, treeOID: oid, artifactIDs: [], sinkArtifactIDs: [], composition: [], ref: "refs/ploc/test")
        let snapshot = WorkflowReviewRequestSnapshot(dispatch: dispatch, runtime: .init(workspaceID: UUID(), runID: UUID(), generation: UUID()),
            preparationDigest: digest, reviewDigest: digest, directory: identity,
            source: .init(root: identity, parent: identity, bindingDigest: digest, responseDigest: digest))
        let decision = WorkflowCandidateReviewDecision(id: UUID(), action: .approve, dispositions: [], reason: "UI fixture", decidedAt: Date(),
            result: .init(attemptID: dispatch.attempt.id, artifact: nil, validations: []), snapshot: snapshot)
        let intent = WorkflowMergeIntent(id: UUID(), dispatch: dispatch, candidate: candidate,
            target: .init(checkout: identity.path, targetRef: "refs/heads/main", expectedOID: oid, indexTreeOID: oid,
                repository: identity, administrative: identity, common: identity, registrationDigest: digest, indexDigest: digest),
            decision: decision, approvedAt: Date(), launcher: identity, launcherDigest: digest, gitExecutable: identity, gitDigest: digest)
        return .init(intent: intent, state: .applied, journalDigest: digest, message: "합성 UI 반영됨")
    }
    private var delayed = false, entered = false
    private var waiting: CheckedContinuation<Void, Never>?, started: CheckedContinuation<Void, Never>?
    func snapshot(observing: Bool) throws -> WorkflowWorkspaceSnapshot {
        if failSnapshot { failSnapshot = false; throw WorkflowStoreError.storageBlocked }
        return .init(workflows: records, commands: [], issues: [], sampledAt: Date())
    }
    func inspect(_ workflowID: UUID) throws -> WorkflowWorkspaceDetail {
        if inspectionFails { throw WorkflowStoreError.storageBlocked }
        let record = try #require(records.first { $0.id == workflowID })
        let attempt = WorkflowAttempt(stepID: UUID(), planID: UUID(), provider: .claude, role: .review)
        let dispatch = WorkflowDispatch(workflowID: record.id, projectID: record.projectID, planDigest: String(repeating: "a", count: 64),
            attempt: attempt, reservation: .init(attemptID: attempt.id, inputArtifactIDs: [], scheduledAt: Date(), deadline: Date().addingTimeInterval(60), ordinal: 1))
        var request: WorkflowCandidateReviewRequest?
        if planReview {
            var snapshot = Self.merge(dispatch).intent.decision.snapshot
            snapshot.purpose = .plan
            let review = WorkflowClaudeReview(result: .init(schemaVersion: 1,
                binding: .init(planHash: dispatch.planDigest, baseOID: String(repeating: "b", count: 40),
                    instructionVersion: 1, testConfigurationVersion: 1, manifestDigest: dispatch.planDigest),
                coverage: .init(complete: true, omissions: []), findings: [], verdict: .accept), sessionID: dispatch.attempt.id.uuidString,
                effectiveModel: nil, rawDigest: dispatch.planDigest, source: .synthetic)
            request = .init(review: review, blockers: [], snapshot: snapshot)
        }
        var detail = WorkflowWorkspaceDetail(workflow: record, usage: nil, recoveries: [], reviews: [.init(dispatch: dispatch, request: request, recovery: nil)], requests: [], issues: [], sampledAt: Date())
        if includesE2E && (workflowID == records[0].id || foreignDelivery) {
            if mergeValue == nil { mergeValue = Self.merge(dispatch) }
            if cancellationEnabled, let original = mergeValue, original.cancellation == nil {
                mergeValue = .init(intent: original.intent, state: .notApplied, journalDigest: original.journalDigest, message: "미반영")
            }
            let merge = try #require(mergeValue)
            detail.delivery = .init(merge: merge, e2e: try? e2eStatus(merge.intent), followUpID: nil)
        } else { detail.delivery = .init(merge: nil, e2e: nil, followUpID: nil) }
        return detail
    }
    func delay() { delayed = true }
    func waitForRead() async { if !entered { await withCheckedContinuation { started = $0 } } }
    func release() { waiting?.resume(); waiting = nil }
    func changes(_ dispatch: WorkflowDispatch) async throws -> WorkflowIntegrationPreview {
        calls.append(dispatch)
        if includesRefinement || cancellationEnabled {
            let merge = Self.merge(dispatch).intent, oid = merge.candidate.commitOID, digest = dispatch.planDigest
            let candidate = WorkflowGitCandidate(projectID: dispatch.projectID, workflowID: dispatch.workflowID, planDigest: digest,
                baseOID: oid, commitOID: oid, treeOID: oid, artifactIDs: [artifactID], sinkArtifactIDs: [artifactID], composition: [], ref: "refs/ploc/test")
            let review = WorkflowClaudeReview(result: .init(schemaVersion: 1,
                binding: .init(planHash: digest, baseOID: oid, instructionVersion: 1, testConfigurationVersion: 1,
                    manifestDigest: digest, candidateOID: oid, targetExpectedOID: oid),
                coverage: .init(complete: true, omissions: []), findings: [], verdict: .revise),
                sessionID: "synthetic", effectiveModel: nil, rawDigest: digest, source: .synthetic)
            return .init(dispatch: dispatch, candidate: cancellationEnabled ? (mergeValue?.intent.candidate ?? candidate) : candidate,
                changes: .init(projectID: dispatch.projectID, artifact: nil, artifactIDs: [artifactID],
                    baseOID: oid, candidateOID: oid, targetOID: oid, diff: "", files: []),
                review: review, validations: [], decision: cancellationEnabled ? mergeValue?.intent.decision : nil,
                target: merge.target, sampledAt: Date())
        }
        if delayed {
            entered = true; started?.resume(); started = nil
            await withCheckedContinuation { waiting = $0 }
        }
        throw WorkflowArtifactError.changedRepository
    }
    func confirm(_ recovery: WorkflowWorkspaceRecovery, confirmation: WorkflowTerminationConfirmation) throws { throw WorkflowError.invalidTransition }
    func decide(_ request: WorkflowCandidateReviewRequest, id: UUID, action: WorkflowCandidateReviewDecision.Action,
                dispositions: [WorkflowReviewDisposition], reason: String) throws { throw WorkflowError.invalidTransition }
    func pause(_ workflowID: UUID, revision: UInt64) throws { controlCalls += 1; throw WorkflowError.invalidTransition }
    func stop(_ workflowID: UUID, revision: UInt64) throws { controlCalls += 1; throw WorkflowError.invalidTransition }
    func close() {}
}

extension WorkflowChangesTests {
    @Test func workflowProgressCannotUseForeignOrFailedInspectionAndNeverControlsMergedImplementation() async throws {
        let engine = WorkflowChangesUIEngine(), model = WorkflowAppModel(engine: engine, interval: .seconds(60))
        await engine.enableE2E()
        await model.open(); model.select(engine.records[0].id); await model.inspect()
        await model.pause(); await model.stop()
        #expect(await engine.controlCalls == 0)
        model.select(engine.records[1].id); await engine.useForeignDelivery(); await model.inspect()
        #expect(model.merge == nil && model.e2e == nil && model.detailError != nil)
        #expect(model.deliveryState != .completed)
        model.select(engine.records[0].id); await engine.failInspection(); await model.inspect()
        #expect(model.merge == nil && !model.detailIsCurrent && model.deliveryState == nil)
        #expect(await model.prepareToQuit())
    }

    @Test func workflowProgressE2ELookupFailureCannotBecomeNotRun() async throws {
        let engine = WorkflowChangesUIEngine(), model = WorkflowAppModel(engine: engine, interval: .seconds(60))
        await engine.enableE2E(lookupFails: true)
        await model.open(); model.select(engine.records[0].id); await model.inspect()
        #expect(model.merge?.state == .applied && model.e2eError != nil && model.deliveryState == .unknown)
        await model.runE2E()
        #expect(await engine.e2eRuns == 0)
        #expect(await model.prepareToQuit())
    }

    @Test func workflowFailureDraftRefreshFailureKeepsOriginalEvidenceForRetry() async throws {
        let engine = WorkflowChangesUIEngine(), model = WorkflowAppModel(engine: engine, interval: .seconds(60))
        await engine.enableE2E(); await engine.immediateFollowUp(failRefresh: true)
        await model.open(); model.select(engine.records[0].id); await model.inspect()
        await model.inspectChanges(try #require(model.detail?.reviews.first)); await model.runE2E()
        await model.createFailureFollowUp()
        #expect(model.selectedID == engine.records[0].id && model.e2e?.state == .failed)
        #expect(model.actionError != nil)
        await model.createFailureFollowUp()
        #expect(model.selectedID == engine.records[1].id && model.actionError == nil)
        #expect(await model.prepareToQuit())
    }
    @Test(arguments: [false, true]) func workflowFailureDraftOpensSavedTaskAndAllowsUncertainRetry(uncertain: Bool) async throws {
        let engine = WorkflowChangesUIEngine(), model = WorkflowAppModel(engine: engine, interval: .seconds(60))
        await engine.enableE2E(); await engine.immediateFollowUp(fail: uncertain)
        await model.open(); model.select(engine.records[0].id); await model.inspect()
        await model.inspectChanges(try #require(model.detail?.reviews.first)); await model.runE2E()
        await model.createFailureFollowUp()
        if uncertain {
            #expect(model.selectedID == engine.records[0].id && model.actionError != nil)
            await model.createFailureFollowUp()
        }
        #expect(model.selectedID == engine.records[1].id && model.detail?.workflow.id == engine.records[1].id)
        #expect(model.actionError == nil && !model.isBusy)
        #expect(await engine.followUpCalls == (uncertain ? 2 : 1))
        #expect(await engine.e2eRuns == 1)
        #expect(await engine.applyCalls == 0)
        #expect(await model.prepareToQuit())
    }
    @Test func workflowFailureDraftBlocksDuplicateAndDropsLateSelection() async throws {
        let engine = WorkflowChangesUIEngine(), model = WorkflowAppModel(engine: engine, interval: .seconds(60))
        await engine.enableE2E()
        await model.open(); model.select(engine.records[0].id); await model.inspect()
        await model.inspectChanges(try #require(model.detail?.reviews.first))
        await model.createFailureFollowUp()
        #expect(await engine.followUpCalls == 0)
        await model.runE2E()
        let pending = Task { await model.createFailureFollowUp() }
        let deadline = ContinuousClock.now.advanced(by: .seconds(2))
        while await engine.followUpCalls == 0 && ContinuousClock.now < deadline { await Task.yield() }
        let calls = await engine.followUpCalls
        #expect(calls == 1)
        if calls == 1 {
            await model.createFailureFollowUp()
            #expect(await engine.followUpCalls == 1)
            model.select(nil)
            await engine.release()
        }
        await pending.value
        #expect(model.selectedID == nil && model.actionError == nil)
        #expect(await engine.e2eRuns == 1)
        #expect(await engine.applyCalls == 0)
        #expect(await model.prepareToQuit())
    }
}

extension WorkflowChangesTests {
    @Test func workflowRefinementRequiresSelectionAndDropsLateResponse() async throws {
        let engine = WorkflowChangesUIEngine(), model = WorkflowAppModel(engine: engine, interval: .seconds(60))
        await engine.enableRefinement()
        await model.open(); model.select(engine.records[0].id); await model.inspect()
        await model.inspectChanges(try #require(model.detail?.reviews.first))
        await model.refineChanges(artifactID: UUID(), instruction: "다른 artifact")
        await model.refineChanges(artifactID: engine.artifactID, instruction: " ")
        #expect(await engine.refinementCalls.isEmpty)
        let pending = Task { await model.refineChanges(artifactID: engine.artifactID, instruction: "선택한 보완 지시") }
        // Yield through the main actor without waiting forever if the action is still unimplemented.
        let deadline = ContinuousClock.now.advanced(by: .seconds(2))
        while await engine.refinementCalls.isEmpty && ContinuousClock.now < deadline { await Task.yield() }
        let calls = await engine.refinementCalls
        #expect(calls.count == 1)
        if calls.count == 1 {
            #expect(calls[0].0 == engine.artifactID && calls[0].1 == "선택한 보완 지시")
            await model.refineChanges(artifactID: engine.artifactID, instruction: "중복")
            #expect(await engine.refinementCalls.count == 1)
            #expect(!(await model.prepareToQuit()))
            model.select(engine.records[1].id)
            await engine.release()
        }
        await pending.value
        #expect(model.changes == nil || calls.isEmpty)
        #expect(model.changesError == nil)
        #expect(await model.prepareToQuit())
    }
    @Test func workflowE2EUnknownLookupBlocksExecution() async throws {
        let engine = WorkflowChangesUIEngine(), model = WorkflowAppModel(engine: engine, interval: .seconds(60))
        await engine.enableE2E(lookupFails: true)
        await model.open(); model.select(engine.records[0].id); await model.inspect()
        await model.inspectChanges(try #require(model.detail?.reviews.first))
        #expect(model.merge?.state == .applied && model.e2e == nil && model.e2eError != nil)
        await model.runE2E()
        #expect(await engine.e2eRuns == 0)
        #expect(await model.prepareToQuit())
    }
    @Test func workflowE2EFailureKeepsMergeAndBlocksDuplicateExecution() async throws {
        let engine = WorkflowChangesUIEngine(), model = WorkflowAppModel(engine: engine, interval: .seconds(60))
        await engine.enableE2E()
        await model.open(); model.select(engine.records[0].id); await model.inspect()
        await model.inspectChanges(try #require(model.detail?.reviews.first))
        #expect(model.e2e?.state == .notRun)
        await model.runE2E()
        #expect(model.merge?.state == .applied && model.e2e?.state == .failed)
        await model.runE2E()
        #expect(await engine.e2eRuns == 1)
        #expect(await model.prepareToQuit())
    }
    @Test func workflowE2EDropsLateResultAndBlocksCloseWhileExecuting() async throws {
        let engine = WorkflowChangesUIEngine(), model = WorkflowAppModel(engine: engine, interval: .seconds(60))
        await engine.enableE2E(delayRun: true)
        await model.open(); model.select(engine.records[0].id); await model.inspect()
        await model.inspectChanges(try #require(model.detail?.reviews.first))
        let pending = Task { await model.runE2E() }
        await engine.waitForRead()
        await model.runE2E()
        #expect(await engine.e2eRuns == 1)
        #expect(!(await model.prepareToQuit()))
        model.select(engine.records[1].id)
        await engine.release(); await pending.value
        #expect(model.merge == nil && model.e2e == nil && model.e2eError == nil)
        #expect(await model.prepareToQuit())
    }
}
