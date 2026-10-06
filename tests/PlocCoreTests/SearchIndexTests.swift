import Foundation
import Testing
@testable import PlocCore

private func searchDirectory() throws -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}
private let searchFixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    .deletingLastPathComponent().appendingPathComponent("fixtures/paginated.jsonl")

@Test func searchFindsKoreanShortTermsAndTreatsOperatorsLiterally() async throws {
    let directory = try searchDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = SnapshotStore(directory: directory)
    let first = try await store.importFile(searchFixture)
    try await store.prepareSearchIndex()
    let hits = try await store.search("공개")
    #expect(hits.count == 1)
    #expect(hits[0].snapshotID == first.snapshot.id)
    #expect(hits[0].matches.count == 1)
    #expect(hits[0].matchCount == 1)
    let evidence = try hits[0].matches[0].anchor.resolve(in: try await store.load(first.snapshot.id).raw)
    #expect(evidence.excerpt == "공개")
    #expect(try await store.search("  ").isEmpty)
    #expect(try await store.search("없는 표현").isEmpty)
    for query in ["\"", "OR", "*", "' OR 1=1 --", "NEAR(공개)", "abc\u{0}def", "공개 \" API", "line\nbreak"] {
        _ = try await store.search(query)
    }
}

@Test func searchKeepsLatestAppendWhenOlderRevisionIsImported() async throws {
    let directory = try searchDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let base = try Data(contentsOf: searchFixture)
    let extended = directory.appendingPathComponent("extended.jsonl")
    let oldText = String(decoding: base, as: UTF8.self)
    let line = oldText.split(separator: "\n")[3].replacingOccurrences(of: "기존 공개 API", with: "추가 fooBarBaz snake_case 잠금을")
        .replacingOccurrences(of: "user-1", with: "extra-user")
    try (base + Data((line + "\n").utf8)).write(to: extended)
    let store = SnapshotStore(directory: directory)
    let current = try await store.importFile(extended)
    _ = try await store.importFile(searchFixture)
    try await store.prepareSearchIndex()
    for query in ["barbaz", "CASE", "잠금", "잠금을", "잠금을".decomposedStringWithCanonicalMapping] {
        let hits = try await store.search(query)
        #expect(hits.count == 1)
        #expect(hits.first?.snapshotID == current.snapshot.id)
    }
    let before = try await store.search("잠금")
    try await store.rebuildSearchIndex()
    let after = try await store.search("잠금")
    #expect(before[0].matches[0].anchor == after[0].matches[0].anchor)
    #expect(after[0].generation > before[0].generation)
    let restarted = SnapshotStore(directory: directory)
    #expect(try await restarted.search("잠금").count == 1)
    try await restarted.deleteAll()
    #expect(try await restarted.search("잠금").isEmpty)
}

@Test func divergentRevisionNeedsExplicitSelectionAndOldEvidenceStillLoads() async throws {
    let directory = try searchDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = SnapshotStore(directory: directory)
    let original = try await store.importFile(searchFixture)
    try await store.prepareSearchIndex()
    let fork = directory.appendingPathComponent("fork.jsonl")
    let data = try String(contentsOf: searchFixture, encoding: .utf8)
        .replacingOccurrences(of: "기존 공개 API", with: "갈라진 내용")
    try Data(data.utf8).write(to: fork)
    let changed = try await store.importFile(fork)
    #expect(try await store.search("공개").first?.snapshotID == original.snapshot.id)
    #expect(try await store.search("갈라진").isEmpty)
    #expect(try await store.threadSelections().first?.needsSelection == true)
    try await store.selectActiveSnapshot(changed.snapshot.id)
    #expect(try await store.search("갈라진").first?.snapshotID == changed.snapshot.id)
    #expect(try await store.load(original.snapshot.id).raw == Data(contentsOf: searchFixture))
}

@Test func readingStateSurvivesRestartAndIsClearedByDeletion() async throws {
    let directory = try searchDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = SnapshotStore(directory: directory)
    let imported = try await store.importFile(searchFixture)
    let state = ReadingState(snapshotID: imported.snapshot.id, eventID: "synthetic", query: "\"잠금\"\n\u{0}", requestsOnly: true)
    try await store.saveReadingState(state)
    let restarted = SnapshotStore(directory: directory)
    #expect(try await restarted.readingState() == state)
    try await restarted.deleteAll()
    #expect(try await restarted.readingState() == nil)
}

@Test func corruptedDerivedTextCannotHighlightDifferentOriginalText() async throws {
    let directory = try searchDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = SnapshotStore(directory: directory)
    _ = try await store.importFile(searchFixture)
    try Database(directory: directory).execute("UPDATE passages SET normalized_text='잠금' WHERE kind='UserMessage'")
    await #expect(throws: PlocError.corruptEvidence) { try await store.search("잠금") }
}

@Test func searchMapsNFDRepeatedTextEmojiAndEscapedFieldsToExactOriginal() async throws {
    let directory = try searchDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let lines = try String(contentsOf: searchFixture, encoding: .utf8).split(separator: "\n").map(String.init)
    var record = try #require(JSONSerialization.jsonObject(with: Data(lines[3].utf8)) as? [String: Any])
    var payload = try #require(record["payload"] as? [String: Any])
    var item = try #require(payload["item"] as? [String: Any])
    let original = "잠금 잠금 👩‍💻 \"quote\"\nnext".decomposedStringWithCanonicalMapping
    item["content"] = [["type": "text", "text": original], ["type": "image"], ["type": "Text", "text": "다른 잠금"]]
    payload["item"] = item
    record["payload"] = payload
    let modified = try JSONSerialization.data(withJSONObject: record, options: [.sortedKeys])
    let raw = Data((lines[0] + "\n").utf8) + modified + Data("\n".utf8)
    let input = directory.appendingPathComponent("unicode.jsonl")
    try raw.write(to: input)
    let store = SnapshotStore(directory: directory)
    _ = try await store.importFile(input)
    let found = try await store.search("잠금")
    #expect(found.first?.matchCount == 3)
    let matches = try #require(found.first?.matches)
    #expect(matches.count == 3)
    #expect(matches[0].anchor.jsonPointer == "/payload/item/content/0/text")
    #expect(matches[0].anchor.utf8Start == 0)
    #expect(matches[1].anchor.utf8Start > matches[0].anchor.utf8Start)
    #expect(matches[2].anchor.jsonPointer == "/payload/item/content/2/text")
    for match in matches {
        #expect(try match.anchor.resolve(in: raw).excerpt?.precomposedStringWithCanonicalMapping == "잠금")
    }
    let emoji = try await store.search("👩‍💻")
    #expect(try emoji.first?.matches.first?.anchor.resolve(in: raw).excerpt == "👩‍💻")
    let quote = try await store.search("\"quote\"\nnext")
    #expect(try quote.first?.matches.first?.anchor.resolve(in: raw).excerpt == "\"quote\"\nnext")
    try Database(directory: directory).setState("fts_available", 0)
    #expect(try await store.search("quote").count == 1)
}

@Test func literalMatchCountingKeepsOnlyThreeRangesAndCanBeCancelled() async throws {
    let matches = try SearchText.matches(in: String(repeating: "a", count: 10_000), query: "a")
    #expect(matches.count == 10_000)
    #expect(matches.ranges == [0..<1, 1..<2, 2..<3])
    let worker = Task {
        withUnsafeCurrentTask { $0?.cancel() }
        return try SearchText.matches(in: "aaa", query: "a")
    }
    await #expect(throws: CancellationError.self) { try await worker.value }
}
