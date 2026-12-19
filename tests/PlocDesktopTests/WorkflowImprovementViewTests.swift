import AppKit
import SwiftUI
import Foundation
import PlocCore
import Testing
@testable import PlocDesktop

@MainActor struct WorkflowImprovementViewTests {
    @Test func improvementWithoutRegisteredProjectIsReadOnly() async throws {
        let record = try improvementUIRecord(), engine = try ImprovementViewEngine(projectID: record.projectID)
        await engine.unregister()
        let model = WorkflowImprovementModel(engine: engine, record: record)
        await model.load(); model.text = "추가 절차"; model.reason = "근거"; model.evidenceID = record.evidence.first?.id
        #expect(model.loaded && !model.canPropose)
        await model.propose()
        #expect(try await engine.improvementHistory(record.projectID).entries.isEmpty)
    }
    @Test func improvementViewRendersDiffAndAppliedVersion() async throws {
        let record = try improvementUIRecord(), engine = try ImprovementViewEngine(projectID: record.projectID)
        let model = WorkflowImprovementModel(engine: engine, record: record)
        await model.load(); model.text = "검증 실패 시 실행 근거를 먼저 대조한다."; model.reason = "실패 관측"; model.evidenceID = record.evidence.first?.id
        await model.propose()
        let renderer = ImageRenderer(content: WorkflowImprovementView(model: model).padding(20).frame(width: 760)
            .background(Color(nsColor: .windowBackgroundColor)).environment(\.locale, Locale(identifier: "ko_KR")))
        renderer.scale = 2
        func render() throws -> Data {
            let image = try #require(renderer.cgImage)
            return try #require(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
        }
        let before = try render()
        model.confirmed = true; await model.decide(.applied)
        let after = try render()
        #expect(before != after && model.history?.applied.count == 1)
        if let path = ProcessInfo.processInfo.environment["PLOC_WORKFLOW_IMPROVEMENT_RENDER_DIRECTORY"] {
            try before.write(to: URL(fileURLWithPath: path).appendingPathComponent("improvement-before.png"))
            try after.write(to: URL(fileURLWithPath: path).appendingPathComponent("improvement-after.png"))
        }
    }
    @Test func improvementUIRequiresDiffConfirmationAndPreservesPendingReceipt() async throws {
        let record = try improvementUIRecord(), engine = try ImprovementViewEngine(projectID: record.projectID)
        let model = WorkflowImprovementModel(engine: engine, record: record)
        await model.load()
        model.text = "실패한 검증의 근거를 먼저 확인한다."; model.reason = "실패 결과 관측"
        model.evidenceID = record.evidence.first?.id
        await engine.failAfterSave()
        await model.propose()
        #expect(!model.loaded && model.pending != nil && model.error != nil)
        await model.load()
        #expect(model.pending == nil && model.loaded)
        #expect(!model.canPropose && model.text.isEmpty && model.reason.isEmpty)
        let proposal = try #require(model.proposals.first)
        model.select(proposal.id)
        await model.decide(.applied)
        #expect(try await engine.improvementHistory(record.projectID).applied.isEmpty)
        #expect(model.diff.contains("+ " + proposal.text))
        await model.decide(.deferred)
        #expect(model.history?.dispositions[proposal.id] == .deferred)
        model.confirmed = true; await model.decide(.applied)
        #expect(model.history?.applied == [proposal])
        #expect(!model.canDecide && model.pending == nil)
    }
    @Test(arguments: [false, true]) func improvementUIRejectsForeignReceiptAndCancelledSaveUntilReadback(cancel: Bool) async throws {
        let record = try improvementUIRecord(), engine = try ImprovementViewEngine(projectID: record.projectID)
        let model = WorkflowImprovementModel(engine: engine, record: record)
        await model.load(); model.text = "다음 절차"; model.reason = "근거"; model.evidenceID = record.evidence.first?.id
        if cancel { await engine.cancelAfterSave() } else { await engine.foreignReceipt() }
        await model.propose()
        #expect(!model.loaded && model.pending != nil && model.error != nil)
        await model.load()
        #expect(model.loaded && model.proposals.count == 1 && model.pending == nil)
    }
    @Test func improvementUIRejectsStaleHistoryAndDoesNotOfferDuplicateDecision() async throws {
        let record = try improvementUIRecord(), engine = try ImprovementViewEngine(projectID: record.projectID)
        let model = WorkflowImprovementModel(engine: engine, record: record)
        await model.load(); model.text = "다음 절차"; model.reason = "근거"; model.evidenceID = record.evidence.first?.id
        await model.propose()
        model.select(try #require(model.proposals.first).id)
        await model.decide(.excluded)
        #expect(!model.canDecide)
        await engine.eraseResponse()
        await model.load()
        #expect(!model.loaded && model.error != nil && model.proposals.count == 1)
    }
}
private actor ImprovementViewEngine: WorkflowImprovementEngine {
    var history: WorkflowImprovementHistory
    var registered = true
    func unregister() { registered = false }
    func improvementProjectIDs() -> Set<UUID> { registered ? [history.projectID] : [] }
    var fail = false, foreign = false, erase = false, cancel = false
    init(projectID: UUID) throws { history = try .init(projectID: projectID) }
    func failAfterSave() { fail = true }
    func cancelAfterSave() { cancel = true }
    func foreignReceipt() { foreign = true }
    func eraseResponse() { erase = true }
    func improvementHistory(_ projectID: UUID) throws -> WorkflowImprovementHistory {
        erase ? try .init(projectID: projectID) : history
    }
    func recordImprovement(_ command: WorkflowImprovementCommand) throws -> WorkflowImprovementEntry {
        let entry = WorkflowImprovementEntry(command: command)
        try history.append(entry)
        if cancel { cancel = false; throw CancellationError() }
        if fail { fail = false; throw WorkflowError.conflict }
        if foreign { foreign = false; return .init(command: .init(projectID: UUID(), expectedRevision: 0, action: command.action)) }
        return entry
    }
}
private func improvementUIRecord() throws -> WorkflowRetrospectiveRecord {
    let evidence = try WorkflowRetrospectiveEvidence(id: "result", kind: .result, sourceIDs: ["workflow"], title: "결과", value: ["state": "failed"])
    return .init(capture: .init(workflowID: UUID(), expectedRevision: 0), projectID: UUID(), goal: "합성 UI", workflowState: .failed,
        capturedAt: Date(), sourceDigest: WorkflowDigest.hash(Data("source".utf8)), evidence: [evidence], issues: [])
}
