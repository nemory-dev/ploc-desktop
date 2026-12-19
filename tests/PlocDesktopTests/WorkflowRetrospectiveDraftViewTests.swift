import Foundation
import PlocCore
import Testing
@testable import PlocRuntime
@testable import PlocDesktop

@MainActor struct WorkflowRetrospectiveDraftViewTests {
    @Test func pendingCallShowsOriginalPacketSizeInsteadOfAnUnsubmittedRetry() async throws {
        let engine = try DraftUIEngine(mode: "pending"), model = WorkflowRetrospectiveDraftModel(engine: engine, record: engine.record)
        await model.load(); await model.generate()
        let call = try #require(model.latest)
        let bytes = try call.context(record: engine.record).validatedPrompt().utf8.count
        #expect(model.inputByteCount == bytes)
        await model.load()
        #expect(model.inputByteCount == bytes && !model.canGenerate)
    }
    @Test func oversizedInputIsRejectedLocallyWithoutAnUncertainSubmission() async throws {
        let engine = try DraftUIEngine(large: true), model = WorkflowRetrospectiveDraftModel(engine: engine, record: engine.record)
        await model.load()
        #expect(!model.canGenerate)
        await model.generate()
        #expect(await engine.writes == 0)
        #expect(model.pending == nil && model.loaded)
    }
    @Test func explicitSelectionStartsEmptyPreservesScopeAcrossUncertainSaveAndReload() async throws {
        let engine = try DraftUIEngine(mode: "saved-error", large: true)
        let model = WorkflowRetrospectiveDraftModel(engine: engine, record: engine.record)
        await model.load(); model.setSelectsEvidence(true)
        #expect(model.selectedEvidenceIDs.isEmpty && !model.canGenerate)
        model.setEvidence("result:1", selected: true)
        #expect(model.canGenerate && model.inputByteCount != nil)
        model.setEvidence("large", selected: true)
        #expect(!model.canGenerate)
        model.setEvidence("large", selected: false)
        await model.generate()
        #expect(model.pending?.selectedEvidenceIDs == ["result:1"])
        model.setSelectsEvidence(false); model.setEvidence("large", selected: true)
        #expect(model.selectsEvidence && model.selectedEvidenceIDs == ["result:1"])
        await model.load()
        #expect(model.latest?.request.selectedEvidenceIDs == ["result:1"] && model.pending == nil)
        #expect(await engine.writes == 1)
        let reopened = WorkflowRetrospectiveDraftModel(engine: engine, record: engine.record)
        await reopened.load()
        #expect(reopened.selectsEvidence && reopened.selectedEvidenceIDs == ["result:1"])
        #expect(await engine.writes == 1)
    }
    @Test func selectedDraftKeepsOriginalSelectionOnExplicitRetryAndDisplaysSavedScope() async throws {
        let engine = try DraftUIEngine(large: true), model = WorkflowRetrospectiveDraftModel(engine: engine, record: engine.record)
        await model.load(); model.setSelectsEvidence(true); model.setEvidence("result:1", selected: true)
        await model.generate(); await model.generate(); await model.generate()
        #expect(model.latest?.resolution?.outcome == .completed && model.error == nil)
        #expect(model.calls.count == 2 && model.calls.allSatisfy { $0.request.selectedEvidenceIDs == ["result:1"] })
        #expect(await engine.writes == 2)
        let notice = try #require(try model.latest?.request.coverageNotice(record: engine.record))
        #expect(model.latest?.resolution?.draft?.limitations.contains(notice) == true)
        let reopened = WorkflowRetrospectiveDraftModel(engine: engine, record: engine.record)
        await reopened.load(); await reopened.generate()
        #expect(reopened.selectsEvidence && reopened.selectedEvidenceIDs == ["result:1"] && !reopened.canGenerate)
        #expect(await engine.writes == 2)
    }
    @Test func retrospectiveCompletionReloadsArchiveWithoutResubmitting() async throws {
        let engine = try DraftUIEngine(), model = WorkflowRetrospectiveDraftModel(engine: engine, record: engine.record)
        await model.load()
        let initial = await engine.archiveReads
        #expect(initial > 0)
        await model.generate(); await model.generate()
        #expect(model.latest?.resolution?.outcome == .completed && model.error == nil)
        #expect(await engine.archiveReads > initial)
        #expect(await engine.writes == 2)
    }
    @Test func retrospectiveDraftUIOnlyRetriesFailedSummaryAndOpensCitations() async throws {
        let engine = try DraftUIEngine(), model = WorkflowRetrospectiveDraftModel(engine: engine, record: engine.record)
        await model.load(); await model.generate()
        #expect(model.calls.count == 1 && model.latest?.resolution?.outcome == .failed)
        await model.generate()
        #expect(model.calls.count == 2 && model.latest?.resolution?.outcome == .completed)
        #expect(model.latest?.request.retryOf == model.calls.first?.id)
        await model.generate()
        #expect(await engine.writes == 2)
        #expect(model.evidence("result:1") == engine.record.evidence.first)
    }
    @Test(arguments: ["saved-error", "unsaved-error", "foreign", "cancelled"])
    func retrospectiveDraftUIUncertainWriteOnlyReadsOriginalRequest(mode: String) async throws {
        let engine = try DraftUIEngine(mode: mode), model = WorkflowRetrospectiveDraftModel(engine: engine, record: engine.record)
        await model.load(); await model.generate()
        #expect(model.pending != nil && model.error != nil)
        await model.generate()
        #expect(await engine.writes == 1)
        await model.load()
        if mode == "foreign" { #expect(model.pending != nil && model.error != nil && !model.loaded) }
        else { #expect(model.pending == nil && model.error == nil) }
        #expect(await engine.writes == 1)
    }
    @Test func retrospectiveDraftUIPendingCallRefreshDoesNotResubmit() async throws {
        let engine = try DraftUIEngine(mode: "pending"), model = WorkflowRetrospectiveDraftModel(engine: engine, record: engine.record)
        await model.load(); await model.generate()
        #expect(model.latest?.resolution == nil)
        await model.generate(); await model.refresh()
        #expect(model.latest?.resolution?.outcome == .completed)
        #expect(await engine.writes == 1)
        #expect(await engine.refreshes == 1)
    }
}

private actor DraftUIEngine: WorkflowRetrospectiveDraftEngine, WorkflowArchiveEngine {
    let record: WorkflowRetrospectiveRecord
    let mode: String
    var calls: [WorkflowRetrospectiveCall] = []
    var writes = 0, refreshes = 0, archiveReads = 0
    func archives() async throws -> [WorkflowArchiveRecord] { archiveReads += 1; return [] }
    func archivePreview(_ recordID: UUID) async throws -> WorkflowArchivePreview { throw WorkflowError.invalidTransition }
    func archive(_ shown: WorkflowArchivePreview, requestID: UUID) async throws -> WorkflowArchiveRecord { throw WorkflowError.invalidTransition }
    init(mode: String = "normal", large: Bool = false) throws {
        self.mode = mode
        var evidence = [try WorkflowRetrospectiveEvidence(id: "result:1", kind: .result, sourceIDs: ["result:1"], title: "실패", value: ["outcome": "failed"])]
        if large { evidence.append(try .init(id: "large", kind: .history, sourceIDs: ["large"], title: "큰 근거", value: String(repeating: "가", count: 14_000))) }
        record = .init(capture: .init(workflowID: UUID(), expectedRevision: 0), projectID: UUID(), goal: "회고 UI",
            workflowState: .failed, capturedAt: Date(), sourceDigest: WorkflowDigest.hash(Data()),
            evidence: evidence, issues: [])
    }
    func retrospectiveCalls() async throws -> [WorkflowRetrospectiveCall] { calls }
    func retrospectiveProjectIDs() async throws -> Set<UUID> { [record.projectID] }
    func generateRetrospective(_ request: WorkflowRetrospectiveDraftRequest) async throws -> WorkflowRetrospectiveCall {
        writes += 1
        var call = WorkflowRetrospectiveCall(request: request, workflowID: mode == "foreign" ? UUID() : record.capture.workflowID,
            projectID: record.projectID, startedAt: Date())
        if mode != "pending" { call.resolution = try resolution(request, success: writes > 1) }
        if mode != "unsaved-error" { calls.append(call) }
        if mode.hasSuffix("error") { throw WorkflowError.conflict }
        if mode == "cancelled" { throw CancellationError() }
        return call
    }
    func refreshRetrospective(_ id: UUID) async throws -> WorkflowRetrospectiveCall {
        refreshes += 1
        let index = try #require(calls.firstIndex { $0.id == id })
        calls[index].resolution = try resolution(calls[index].request, success: true)
        return calls[index]
    }
    private func resolution(_ request: WorkflowRetrospectiveDraftRequest, success: Bool) throws -> WorkflowRetrospectiveResolution {
        let item = record.evidence[0]
        let draft = WorkflowRetrospectiveDraft(requestID: request.id, recordDigest: request.recordDigest,
            observations: [.init(id: "o1", text: "실패 기록", citations: [.init(evidenceID: item.id, digest: item.digest, quote: "failed")])],
            hypotheses: [], limitations: try request.coverageNotice(record: record).map { [$0] } ?? [])
        return .init(outcome: success ? .completed : .failed, evidenceDigest: WorkflowDigest.hash(Data()), message: "합성 결과", draft: success ? draft : nil)
    }
}
