import CSQLite
import Foundation
import Testing
@testable import PlocCore

private let sourceStoreSession = "01990000-0000-7000-8000-000000000020"
private let sourceStoreUser = "01990000-0000-7000-8000-000000000101"
private let sourceStoreAssistant = "01990000-0000-7000-8000-000000000102"
private let codexSourceFixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    .deletingLastPathComponent().appendingPathComponent("fixtures/paginated.jsonl")

private func sourceStoreDirectory() throws -> URL {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    return directory
}

private func sourceStoreClaudeLine(id: String, parent: String?, text: String, role: String = "user") throws -> Data {
    let row: [String: Any] = ["type": role, "uuid": id, "sessionId": sourceStoreSession,
                            "parentUuid": parent ?? NSNull(), "timestamp": "2026-10-07T00:00:00Z",
                            "message": ["role": role, "content": text]]
    return try JSONSerialization.data(withJSONObject: row, options: [.sortedKeys]) + Data([10])
}

private func sourceStoreSQL(_ directory: URL, _ sql: String) throws {
    var database: OpaquePointer?
    guard sqlite3_open(directory.appendingPathComponent("snapshots.sqlite").path, &database) == SQLITE_OK else {
        throw PlocError.storageFailure
    }
    defer { sqlite3_close(database) }
    guard sqlite3_exec(database, sql, nil, nil, nil) == SQLITE_OK else { throw PlocError.storageFailure }
}

@Test func claudeAndCodexSameUUIDRemainSeparateAcrossReindexRestartAndDelete() async throws {
    let directory = try sourceStoreDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let claudeFile = directory.appendingPathComponent("selected-claude.jsonl")
    let raw = try sourceStoreClaudeLine(id: sourceStoreUser, parent: nil, text: "합성 공개 계약")
        + sourceStoreClaudeLine(id: sourceStoreAssistant, parent: sourceStoreUser, text: "합성 공개 응답", role: "assistant")
    try raw.write(to: claudeFile)
    let store = SnapshotStore(directory: directory)
    let codex = try await store.importFile(codexSourceFixture)
    let claude = try await store.importFile(claudeFile)
    #expect(claude.snapshot.sourceKind == .claudeCode)
    #expect(codex.snapshot.sourceKind == .codex)
    #expect(codex.snapshot.id != claude.snapshot.id)
    #expect(try await store.threadSelections().count == 2)
    let hits = try await store.search("공개")
    #expect(hits.count == 2)
    #expect(Set(hits.map(\.threadID)) == [sourceStoreSession, "claude-code:" + sourceStoreSession])
    let hit = try #require(hits.first { $0.snapshotID == claude.snapshot.id })
    let before = hit.matches.map(\.anchor)
    for anchor in before { #expect(try anchor.resolve(in: raw).excerpt == "공개") }
    #expect(try await store.search("공개", requestsOnly: true).count == 2)
    try await store.rebuildSearchIndex()
    let restarted = SnapshotStore(directory: directory)
    let after = try #require(try await restarted.search("공개").first { $0.snapshotID == claude.snapshot.id })
    #expect(after.matches.map(\.anchor) == before)
    #expect(try await restarted.load(claude.snapshot.id).raw == raw)
    #expect(try await restarted.importFile(claudeFile).duplicate)
    try await restarted.deleteAll()
    #expect(try await restarted.list().isEmpty)
    #expect(try await restarted.threadSelections().isEmpty)
    #expect(try await restarted.search("공개").isEmpty)
    #expect(try Data(contentsOf: claudeFile) == raw)
}

@Test func claudeAppendAndOlderImportPreserveActiveWhileBranchRequiresChoice() async throws {
    let directory = try sourceStoreDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = SnapshotStore(directory: directory)
    let file = directory.appendingPathComponent("selected.jsonl")
    let base = try sourceStoreClaudeLine(id: sourceStoreUser, parent: nil, text: "합성 첫 요청")
    try base.write(to: file)
    let first = try await store.importFile(file)
    let append = try base + sourceStoreClaudeLine(id: sourceStoreAssistant, parent: sourceStoreUser, text: "합성 추가 응답", role: "assistant")
    try append.write(to: file)
    let newest = try await store.importFile(file)
    #expect(try await store.threadSelections().first?.activeSnapshotID == newest.snapshot.id)
    try base.write(to: file)
    #expect(try await store.importFile(file).duplicate)
    #expect(try await store.threadSelections().first?.activeSnapshotID == newest.snapshot.id)
    let branch = try append + sourceStoreClaudeLine(id: "01990000-0000-7000-8000-000000000103", parent: sourceStoreUser, text: "합성 분기 응답", role: "assistant")
    try branch.write(to: file)
    let branched = try await store.importFile(file)
    let selection = try #require(try await store.threadSelections().first)
    #expect(selection.activeSnapshotID == newest.snapshot.id)
    #expect(selection.needsSelection)
    #expect(try await store.search("분기").isEmpty)
    try await store.selectActiveSnapshot(branched.snapshot.id)
    #expect(try await store.search("분기").first?.snapshotID == branched.snapshot.id)
    #expect(try await store.load(first.snapshot.id).raw == base)
}

@Test func existingCodexSummaryWithoutSourceAndAdapterTamperingAreHandled() async throws {
    let directory = try sourceStoreDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = SnapshotStore(directory: directory)
    let imported = try await store.importFile(codexSourceFixture)
    // The already persisted v1/v2 summaries did not have a source field.
    var object = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(imported.snapshot)) as? [String: Any])
    object.removeValue(forKey: "sourceKind")
    let oldSummary = try JSONSerialization.data(withJSONObject: object)
    let hex = oldSummary.map { String(format: "%02x", $0) }.joined()
    try sourceStoreSQL(directory, "UPDATE snapshots SET summary=X'\(hex)'")
    let old = try await store.load(imported.snapshot.id)
    #expect(old.snapshot.sourceKind == .codex)
    let original = try Data(contentsOf: codexSourceFixture)
    #expect(old.raw == original)
    try await store.rebuildSearchIndex()
    #expect(try await store.search("공개").count == 1)
    try sourceStoreSQL(directory, "UPDATE snapshots SET adapter_version='swift-claude-jsonl-v1'")
    await #expect(throws: PlocError.corruptEvidence) { try await store.load(imported.snapshot.id) }
}

@Test func searchRefusesCorruptedSourceThreadProjection() async throws {
    let directory = try sourceStoreDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = SnapshotStore(directory: directory)
    _ = try await store.importFile(codexSourceFixture)
    try sourceStoreSQL(directory, "UPDATE threads SET thread_id='claude-code:synthetic-other'")
    await #expect(throws: PlocError.corruptEvidence) { try await store.search("공개") }
}

@Test func claimedSummarySourceMustMatchVerifiedRawAdapter() async throws {
    let directory = try sourceStoreDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = SnapshotStore(directory: directory)
    let imported = try await store.importFile(codexSourceFixture)
    let claimed = Snapshot(id: imported.snapshot.id, sourceName: imported.snapshot.sourceName,
                           importedAt: imported.snapshot.importedAt, sourceVersion: imported.snapshot.sourceVersion,
                           threadID: imported.snapshot.threadID, eventCount: imported.snapshot.eventCount,
                           limitations: imported.snapshot.limitations, sourceKind: .claudeCode)
    let hex = try JSONEncoder().encode(claimed).map { String(format: "%02x", $0) }.joined()
    try sourceStoreSQL(directory, "UPDATE snapshots SET summary=X'\(hex)'")
    await #expect(throws: PlocError.corruptEvidence) { try await store.load(imported.snapshot.id) }
    await #expect(throws: PlocError.corruptEvidence) { try await store.search("공개") }
}

@Test func searchRejectsOutOfRangeOrNonIntegerDerivedFieldIndex() async throws {
    let directory = try sourceStoreDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = SnapshotStore(directory: directory)
    _ = try await store.importFile(codexSourceFixture)
    for invalid in ["4294967296", "0.5"] {
        try sourceStoreSQL(directory, "UPDATE passages SET part_index=\(invalid) WHERE normalized_text LIKE '%공개%'")
        await #expect(throws: PlocError.corruptEvidence) { try await store.search("공개") }
    }
}

@Test func corruptedActiveSourcePointerCannotBeAcceptedByImport() async throws {
    let directory = try sourceStoreDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = SnapshotStore(directory: directory)
    _ = try await store.importFile(codexSourceFixture)
    let claudeFile = directory.appendingPathComponent("claude.jsonl")
    try sourceStoreClaudeLine(id: sourceStoreUser, parent: nil, text: "합成 원문").write(to: claudeFile)
    let claude = try await store.importFile(claudeFile)
    try sourceStoreSQL(directory, "UPDATE threads SET active_snapshot_id='\(claude.snapshot.id)' WHERE thread_id='\(sourceStoreSession)'")
    let changed = directory.appendingPathComponent("changed-codex.jsonl")
    let codexRaw = try String(contentsOf: codexSourceFixture, encoding: .utf8)
    try Data(codexRaw.replacingOccurrences(of: "기존 공개 API", with: "변경된 공개 API").utf8).write(to: changed)
    await #expect(throws: PlocError.corruptEvidence) { try await store.importFile(changed) }
    #expect(try await store.list().count == 2)
}
