import Darwin
import Foundation
import Testing
@testable import PlocCore

@Test func syntheticSearchScalePreservesLongMessageEvidence() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    for (events, textSize) in [(100, 200), (1000, 200), (1000, 2000)] {
        let threadID = UUID().uuidString
        var records: [[String: Any]] = [["type": "session_meta", "payload": ["id": threadID, "cli_version": "0.158.0-alpha.2", "history_mode": "paginated"]]]
        for index in 0..<events {
            records.append(["type": "event_msg", "payload": ["type": "item_completed", "thread_id": threadID, "turn_id": "synthetic-turn",
                "item": ["type": "UserMessage", "id": "user-\(index)", "content": [["type": "text", "text": String(repeating: "x", count: textSize) + " 잠금 fooBarBaz"]]]]])
        }
        records.append(["type": "event_msg", "payload": ["type": "item_completed", "thread_id": threadID, "turn_id": "synthetic-turn",
            "item": ["type": "AgentMessage", "id": "long-agent", "content": [["type": "text", "text": String(repeating: "가", count: 21_000) + " 끝부분검색"]]]]])
        var raw = Data()
        for record in records {
            try autoreleasepool { raw.append(try JSONSerialization.data(withJSONObject: record, options: [.sortedKeys])); raw.append(10) }
        }
        let input = directory.appendingPathComponent("scale-\(events)-\(textSize).jsonl")
        try raw.write(to: input)
        let storage = directory.appendingPathComponent("db-\(events)-\(textSize)")
        let store = SnapshotStore(directory: storage)
        let started = Date()
        let imported = try await store.importFile(input)
        let importMS = Date().timeIntervalSince(started) * 1000
        let searchStarted = Date()
        let results = try await store.search("잠금")
        let searchMS = Date().timeIntervalSince(searchStarted) * 1000
        #expect(results.first?.matchCount == events)
        #expect(results.first?.matches.count == 3)
        let long = try await store.search("끝부분검색")
        let match = try #require(long.first?.matches.first)
        #expect(try match.anchor.resolve(in: raw).excerpt == "끝부분검색")
        #expect(try await store.load(imported.snapshot.id).inspection.events.last?.textParts.first?.count == 21_006)
        let databaseBytes = try Data(contentsOf: storage.appendingPathComponent("snapshots.sqlite")).count
        var usage = rusage()
        getrusage(RUSAGE_SELF, &usage)
        print("D1a synthetic events=\(events + 1) source_bytes=\(raw.count) db_bytes=\(databaseBytes) import_ms=\(Int(importMS)) search_ms=\(Int(searchMS)) peak_rss_bytes=\(usage.ru_maxrss) fts5_trigram=\(try await store.searchUsesFTS())")
    }
}
