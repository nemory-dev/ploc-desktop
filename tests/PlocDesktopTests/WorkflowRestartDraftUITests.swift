import Foundation
import PlocCore
import Testing
@testable import PlocRuntime
@testable import PlocDesktop

@MainActor struct WorkflowRestartDraftUITests {
    @Test func restartDraftRejectsForeignPreviewBeforeGoalSubmission() async throws {
        let engine = RestartDraftUIEngine(mode: "foreign-read"), model = WorkflowAppModel(engine: engine, interval: .seconds(60))
        await model.open(); model.select(engine.source.id); await model.inspect(); await model.inspectRestartDraft()
        #expect(model.restartDraft == nil && model.restartDraftError != nil)
        await model.createRestartDraft(goal: "외래 조회", confirmed: true)
        #expect(await engine.creates == 0)
        #expect(await model.prepareToQuit())
    }
    @Test(arguments: ["normal", "uncertain", "refresh", "foreign"])
    func restartDraftRequiresEvidenceAndOpensOnlyMatchingSavedDraft(mode: String) async throws {
        let engine = RestartDraftUIEngine(mode: mode), model = WorkflowAppModel(engine: engine, interval: .seconds(60))
        await model.open(); model.select(engine.source.id); await model.inspect()
        await model.createRestartDraft(goal: "새 목표", confirmed: true)
        #expect(await engine.creates == 0)
        await model.inspectRestartDraft()
        try #require(model.restartDraft?.source == engine.source)
        await model.createRestartDraft(goal: "새 목표", confirmed: false)
        await model.createRestartDraft(goal: " ", confirmed: true)
        #expect(await engine.creates == 0)
        await model.createRestartDraft(goal: "새 목표", confirmed: true)
        if mode != "normal" {
            #expect(model.selectedID == engine.source.id && model.restartDraftError != nil)
            if mode != "foreign" { await model.createRestartDraft(goal: "같은 요청 확인", confirmed: true) }
        }
        if mode != "foreign" {
            #expect(model.selected?.restartOrigin?.sourceWorkflowID == engine.source.id)
            #expect(model.selected?.execution == nil && model.restartDraftError == nil)
        }
        #expect(await model.prepareToQuit())
    }
    @Test func restartDraftDiscardsLateReadAndBlocksDuplicateWrites() async throws {
        let engine = RestartDraftUIEngine(mode: "delay"), model = WorkflowAppModel(engine: engine, interval: .seconds(60))
        await model.open(); model.select(engine.source.id); await model.inspect()
        let reading = Task { await model.inspectRestartDraft() }
        await engine.waitForRead(); model.select(nil); await engine.release(); await reading.value
        #expect(model.restartDraft == nil && model.selectedID == nil)
        model.select(engine.source.id); await model.inspect(); await model.inspectRestartDraft()
        let writing = Task { await model.createRestartDraft(goal: "새 목표", confirmed: true) }
        await engine.waitForWrite()
        await model.createRestartDraft(goal: "중복", confirmed: true)
        #expect(await engine.creates == 1)
        model.select(nil); await engine.release(); await writing.value
        #expect(model.selectedID == nil && model.restartDraft == nil)
        #expect(await model.prepareToQuit())
    }
}

private actor RestartDraftUIEngine: WorkflowRestartDraftAppEngine {
    nonisolated let source: WorkflowRecord
    let mode: String
    var records: [WorkflowRecord]
    var creates = 0
    var readStarted = false, writeStarted = false, delayedRead = false, failSnapshot = false
    var waiting: CheckedContinuation<Void, Never>?
    init(mode: String) {
        self.mode = mode
        var value = WorkflowRecord(projectID: UUID(), goal: "원래 작업")
        value.execution = .init(planID: UUID(), startedAt: .distantPast, policy: .init())
        source = value; records = [value]
    }
    func snapshot(observing: Bool) throws -> WorkflowWorkspaceSnapshot {
        if failSnapshot { failSnapshot = false; throw WorkflowStoreError.storageBlocked }
        return .init(workflows: records, commands: [], issues: [], sampledAt: Date())
    }
    func inspect(_ workflowID: UUID) throws -> WorkflowWorkspaceDetail {
        var detail = WorkflowWorkspaceDetail(workflow: try #require(records.first { $0.id == workflowID }), usage: nil,
            recoveries: [], reviews: [], requests: [], issues: [], sampledAt: Date())
        detail.delivery = .init(merge: nil, e2e: nil)
        return detail
    }
    func restartDraftPreview(_ workflowID: UUID) async throws -> WorkflowRestartDraftPreview {
        if mode == "delay" && !delayedRead {
            delayedRead = true; readStarted = true
            await withCheckedContinuation { waiting = $0 }
        }
        let scope = WorkflowPlanningScope(baseOID: String(repeating: "b", count: 40), configurationDigest: String(repeating: "a", count: 64),
            instructionVersion: 1, testConfigurationVersion: 1, instructions: [], allowedPaths: ["src"], validationIDs: ["test"])
        return .init(source: mode == "foreign-read" ? WorkflowRecord(projectID: source.projectID, goal: "다른 작업") : source,
            scope: scope, evidenceDigest: String(repeating: "a", count: 64))
    }
    func createRestartDraft(_ shown: WorkflowRestartDraftPreview, goal: String) async throws -> UUID {
        creates += 1
        if mode == "delay" { writeStarted = true; await withCheckedContinuation { waiting = $0 } }
        if mode == "foreign" { return source.id }
        if records.count == 1 { records.append(try shown.draft(goal: goal)) }
        if creates == 1 && mode == "uncertain" { throw WorkflowStoreError.storageBlocked }
        if creates == 1 && mode == "refresh" { failSnapshot = true }
        return records[1].id
    }
    func waitForRead() async { while !readStarted { await Task.yield() } }
    func waitForWrite() async { while !writeStarted { await Task.yield() } }
    func release() { waiting?.resume(); waiting = nil }
    func confirm(_ recovery: WorkflowWorkspaceRecovery, confirmation: WorkflowTerminationConfirmation) throws { throw WorkflowError.invalidTransition }
    func decide(_ request: WorkflowCandidateReviewRequest, id: UUID, action: WorkflowCandidateReviewDecision.Action,
                dispositions: [WorkflowReviewDisposition], reason: String) throws { throw WorkflowError.invalidTransition }
    func pause(_ workflowID: UUID, revision: UInt64) throws { throw WorkflowError.invalidTransition }
    func stop(_ workflowID: UUID, revision: UInt64) throws { throw WorkflowError.invalidTransition }
    func close() {}
}
