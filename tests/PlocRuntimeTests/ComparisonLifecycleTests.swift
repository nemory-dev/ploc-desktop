import Foundation
import PlocCore
import Testing
@testable import PlocRuntime

struct ComparisonLifecycleTests {
    @Test func corruptedReadOnlyRecordCanQuitWithoutWritingOrProviderEffects() async throws {
        let f = try await ComparisonFixture(); defer { f.remove() }
        let prepared = try await f.files.prepare(), record = ComparisonRecord(plan: .init(input: prepared.input))
        _ = try f.store.create(record: record, prepared: prepared); f.store.close()
        let store = try ComparisonStore.open(directory: f.files.directory, readOnly: true); defer { store.close() }
        let engine = ComparisonEngine(store: store)
        _ = try await engine.recover()
        let manifest = f.files.control(record.id).deletingLastPathComponent().appendingPathComponent("input/common-prompt.utf8")
        try Data("damaged".utf8).write(to: manifest)
        _ = try await engine.state(record.id)
        #expect(store.storageBlocked)
        #expect(await engine.prepareToQuit())
        #expect(try Data(contentsOf: manifest) == Data("damaged".utf8))
        #expect(f.codex.prepareCount == 0 && f.claude.prepareCount == 0)
    }
    @Test func quitWaitsForDecisionObservationAndNeverAppendsAfterClosing() async throws {
        let f = try await ComparisonFixture(); defer { f.remove() }
        let prepared = try await f.files.prepare()
        var record = ComparisonRecord(plan: .init(input: prepared.input))
        for slot in ComparisonSlot.allCases { record[slot].execution = .failed }
        _ = try f.store.create(record: record, prepared: prepared)
        let gate = ComparisonDriftGate()
        let engine = ComparisonEngine(store: f.store, codex: f.codex, claude: f.claude, now: f.clock.now, observeDrift: { _ in await gate.observe() })
        let draft = ComparisonDecision(revision: 0, choice: .deferDecision, reason: "종료 경계", drift: .notChecked, driftObservedAt: Date(), historicalSnapshotAcknowledged: false)
        let pending = Task { try await engine.decide(commandID: UUID(), expectedRevision: 0, comparisonID: record.id, decision: draft) }
        try await comparisonWait { await gate.entered }
        #expect(!(await engine.prepareToQuit()))
        await gate.release()
        await #expect(throws: (any Error).self) { try await pending.value }
        #expect(try f.store.load(record.id).record.decisions.isEmpty)
        #expect(await engine.prepareToQuit())
    }
    @Test func previewAndExplicitNewComparisonKeepParentAndObserveSourceAtBoundaries() async throws {
        let f = try await ComparisonFixture(); defer { f.remove() }
        let prepared = try await f.files.prepare(), parent = UUID()
        let engine = ComparisonEngine(store: f.store, codex: f.codex, claude: f.claude, now: f.clock.now, observeDrift: { _ in .changed })
        f.codex.child.setResponse(inputID: prepared.input.inputID, summary: "synthetic")
        f.claude.child.setResponse(inputID: prepared.input.inputID, summary: "synthetic")
        let p = try await engine.preview(prepared: prepared, parentComparisonID: parent)
        #expect(p.drift == .changed)
        let r = try await engine.start(commandID: UUID(), expectedRevision: 0, previewID: p.id, inputID: p.inputID, planDigest: p.planDigest)
        try await comparisonWait { f.claude.child.promptBytes.count == 1 }
        f.codex.child.finish(); f.claude.child.finish()
        try await comparisonWait { try await engine.state(r.comparisonID).availability == .comparable }
        let state = try await engine.state(r.comparisonID)
        #expect(state.record.parentComparisonID == parent && state.record.drift == .changed)
        #expect(state.record.driftObservedAt != nil)
        #expect(await engine.prepareToQuit())
    }
}
private actor ComparisonDriftGate {
    var entered = false
    var released = false
    func observe() async -> ComparisonDrift {
        entered = true
        while !released { try? await Task.sleep(for: .milliseconds(2)) }
        return .unchanged
    }
    func release() { released = true }
}
