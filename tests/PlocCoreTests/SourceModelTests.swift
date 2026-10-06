import Foundation
import Testing
@testable import PlocCore

@Test func sourceModelDefaultsOldSummaryToCodexAndKeepsOriginalThreadKey() throws {
    let data = Data("""
    {"id":"synthetic","sourceName":"selected.jsonl","importedAt":0,"sourceVersion":"0.158.0-alpha.2","threadID":"same-id","eventCount":1,"limitations":[]}
    """.utf8)
    let snapshot = try JSONDecoder().decode(Snapshot.self, from: data)
    #expect(snapshot.sourceKind == .codex)
    #expect(snapshot.threadKey == "same-id")
    let claude = Snapshot(id: "claude", sourceName: "selected.jsonl", importedAt: Date(timeIntervalSince1970: 0),
                          sourceVersion: "unknown", threadID: "same-id", eventCount: 1, limitations: [], sourceKind: .claudeCode)
    #expect(claude.threadKey == "claude-code:same-id")
    #expect(try JSONDecoder().decode(Snapshot.self, from: JSONEncoder().encode(claude)) == claude)
}

@Test func sourceModelRejectsUnknownPersistedSourceInsteadOfDefaultingToCodex() throws {
    let data = Data("""
    {"id":"synthetic","sourceName":"selected.jsonl","importedAt":0,"sourceVersion":"x","threadID":"same-id","eventCount":1,"limitations":[],"sourceKind":"future"}
    """.utf8)
    #expect(throws: DecodingError.self) { try JSONDecoder().decode(Snapshot.self, from: data) }
}

@Test func explicitNullSourceIsNotOldMissingSource() throws {
    let data = Data("""
    {"id":"synthetic","sourceName":"selected.jsonl","importedAt":0,"sourceVersion":"x","threadID":"same-id","eventCount":1,"limitations":[],"sourceKind":null}
    """.utf8)
    #expect(throws: DecodingError.self) { try JSONDecoder().decode(Snapshot.self, from: data) }
}
