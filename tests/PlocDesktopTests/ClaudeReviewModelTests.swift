import Foundation
import PlocCore
import Testing
@testable import PlocDesktop

private let sharedSourceThreadID = "01990000-0000-7000-8000-000000000020"

private func claudeReviewDirectory() throws -> URL {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    return directory
}

private func claudeReviewFixture(in directory: URL, includingNonRequestRecords: Bool = false) throws -> URL {
    var records: [[String: Any]] = [
        ["type": "user", "uuid": "01990000-0000-7000-8000-000000000030", "parentUuid": NSNull(),
         "sessionId": sharedSourceThreadID, "timestamp": "2026-10-07T00:00:00Z", "version": "2.1.0",
         "message": ["role": "user", "content": [["type": "text", "text": "합성 Claude요청문구: 공통키워드를 확인해 주세요."]]]],
        ["type": "assistant", "uuid": "01990000-0000-7000-8000-000000000031",
         "parentUuid": "01990000-0000-7000-8000-000000000030", "sessionId": sharedSourceThreadID,
         "timestamp": "2026-10-07T00:00:01Z", "version": "2.1.0",
         "message": ["role": "assistant", "content": [["type": "text", "text": "합성 Claude응답문구: 공통키워드의 근거를 확인했습니다."]]]]
    ]
    if includingNonRequestRecords {
        records.append(contentsOf: [
            ["type": "assistant", "uuid": "01990000-0000-7000-8000-000000000032",
             "parentUuid": "01990000-0000-7000-8000-000000000031", "sessionId": sharedSourceThreadID,
             "timestamp": "2026-10-07T00:00:02Z", "version": "2.1.0",
             "message": ["role": "assistant", "content": [["type": "tool_use", "id": "synthetic-tool",
                                                            "name": "Bash", "input": ["command": "synthetic-command"]]]]],
            ["type": "user", "uuid": "01990000-0000-7000-8000-000000000033",
             "parentUuid": "01990000-0000-7000-8000-000000000032", "sessionId": sharedSourceThreadID,
             "timestamp": "2026-10-07T00:00:03Z", "version": "2.1.0",
             "message": ["role": "user", "content": [["type": "tool_result", "tool_use_id": "synthetic-tool",
                                                       "content": "도구유일문구: 공통키워드가 있는 합성 결과"]]]],
            ["type": "user", "uuid": "01990000-0000-7000-8000-000000000034",
             "parentUuid": "01990000-0000-7000-8000-000000000033", "sessionId": sharedSourceThreadID,
             "timestamp": "2026-10-07T00:00:04Z", "version": "2.1.0", "isMeta": true,
             "message": ["role": "user", "content": [["type": "text", "text": "맥락유일문구: 공통키워드가 있는 합성 지침"]]]]
        ])
    }
    var data = Data()
    for record in records {
        data.append(try JSONSerialization.data(withJSONObject: record, options: [.sortedKeys, .withoutEscapingSlashes]))
        data.append(10)
    }
    let file = directory.appendingPathComponent("claude-session.jsonl")
    try data.write(to: file)
    return file
}

private enum ClaudeReviewWaitError: Error { case timedOut }

@MainActor
private func waitForClaudeReview(_ condition: @MainActor () async throws -> Bool) async throws {
    let clock = ContinuousClock()
    let deadline = clock.now.advanced(by: .seconds(5))
    while clock.now < deadline {
        if try await condition() { return }
        try await Task.sleep(for: .milliseconds(10))
    }
    throw ClaudeReviewWaitError.timedOut
}

@Test @MainActor func claudeReviewOpensVerifiedRequestAndResponseThenRestoresPosition() async throws {
    let directory = try claudeReviewDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = SnapshotStore(directory: directory)
    let imported = try await store.importFile(claudeReviewFixture(in: directory))
    #expect(imported.snapshot.sourceKind == .claudeCode)
    let model = ReviewModel(store: store)
    await model.start()
    var lastResult: SearchResult?
    var lastMatch: SearchMatch?
    for query in ["Claude요청문구", "Claude응답문구"] {
        model.requestsOnly = query == "Claude요청문구"
        model.query = query
        try await waitForClaudeReview { !model.isSearching }
        let result = try #require(model.searchResults.first)
        let match = try #require(result.matches.first)
        model.open(result, match: match)
        try await waitForClaudeReview { model.loaded?.snapshot.id == imported.snapshot.id }
        let loaded = try #require(model.loaded)
        #expect(loaded.snapshot.sourceKind == .claudeCode)
        #expect(loaded.inspection.sourceKind == .claudeCode)
        #expect(result.threadID == loaded.snapshot.threadKey)
        #expect(model.targetEventID == match.eventID)
        #expect(model.targetAnchor == match.anchor)
        let evidence = try match.anchor.resolve(in: loaded.raw)
        #expect(evidence.excerpt == query)
        #expect(evidence.warning == nil)
        let original = try await store.originalRecord(in: loaded, eventID: match.eventID)
        #expect(evidence.record == original)
        model.returnToSearch()
        #expect(model.query == query)
        #expect(model.selectedResultID == result.id)
        #expect(model.searchResults.first?.matches.first?.anchor == match.anchor)
        lastResult = result
        lastMatch = match
    }
    let result = try #require(lastResult)
    let match = try #require(lastMatch)
    model.open(result, match: match)
    try await waitForClaudeReview {
        let state = try await store.readingState()
        return state?.snapshotID == imported.snapshot.id && state?.eventID == match.eventID
    }
    let restarted = ReviewModel(store: SnapshotStore(directory: directory))
    await restarted.start()
    #expect(restarted.query == "Claude응답문구")
    #expect(restarted.loaded?.snapshot.id == imported.snapshot.id)
    #expect(restarted.loaded?.snapshot.sourceKind == .claudeCode)
    #expect(restarted.readingEventID == match.eventID)
    #expect(!restarted.showSearch)
    await restarted.deleteAll()
}

@Test @MainActor func reviewKeepsCodexAndClaudeWithTheSameSessionUUIDSeparate() async throws {
    let directory = try claudeReviewDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = SnapshotStore(directory: directory)
    let codexFixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().appendingPathComponent("fixtures/paginated.jsonl")
    let codex = try await store.importFile(codexFixture)
    let claude = try await store.importFile(claudeReviewFixture(in: directory))
    #expect(codex.snapshot.threadID == claude.snapshot.threadID)
    #expect(codex.snapshot.threadKey != claude.snapshot.threadKey)
    #expect(codex.snapshot.id != claude.snapshot.id)
    let model = ReviewModel(store: store)
    await model.start()
    #expect(model.snapshots.count == 2)
    #expect(model.selections.count == 2)
    #expect(Set(model.selections.map(\.threadID)) == Set([codex.snapshot.threadKey, claude.snapshot.threadKey]))
    model.query = "합성"
    try await waitForClaudeReview { !model.isSearching }
    #expect(model.searchResults.count == 2)
    let results = model.searchResults
    for result in results {
        let match = try #require(result.matches.first)
        model.open(result, match: match)
        try await waitForClaudeReview { model.loaded?.snapshot.id == result.snapshotID }
        let loaded = try #require(model.loaded)
        #expect(result.threadID == loaded.snapshot.threadKey)
        let expectedSource: SourceKind = result.snapshotID == codex.snapshot.id ? .codex : .claudeCode
        #expect(loaded.snapshot.sourceKind == expectedSource)
        #expect(loaded.inspection.sourceKind == expectedSource)
        let selection = try #require(model.selections.first { $0.threadID == loaded.snapshot.threadKey })
        #expect(selection.activeSnapshotID == result.snapshotID)
        let evidence = try match.anchor.resolve(in: loaded.raw)
        #expect(evidence.excerpt == "합성")
        #expect(evidence.warning == nil)
        model.returnToSearch()
        #expect(model.selectedResultID == result.id)
        #expect(model.searchResults.count == 2)
    }
    // Explicit Claude revision selection must leave the Codex thread's search target intact.
    await model.selectRevision(claude.snapshot.id)
    try await waitForClaudeReview { !model.isSearching }
    #expect(Set(model.searchResults.map(\.snapshotID)) == Set([codex.snapshot.id, claude.snapshot.id]))
    #expect(model.selections.first { $0.threadID == codex.snapshot.threadKey }?.activeSnapshotID == codex.snapshot.id)
    #expect(model.selections.first { $0.threadID == claude.snapshot.threadKey }?.activeSnapshotID == claude.snapshot.id)
    await model.deleteAll()
}

@Test @MainActor func claudeReviewRequestFilterExcludesToolAndContextRecordsButKeepsOriginals() async throws {
    let directory = try claudeReviewDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = SnapshotStore(directory: directory)
    let imported = try await store.importFile(claudeReviewFixture(in: directory, includingNonRequestRecords: true))
    let model = ReviewModel(store: store)
    await model.start()
    model.requestsOnly = true
    model.query = "공통키워드"
    try await waitForClaudeReview { !model.isSearching }
    let result = try #require(model.searchResults.first)
    #expect(result.matchCount == 1)
    let loaded = try await store.load(imported.snapshot.id)
    for match in result.matches {
        #expect(loaded.inspection.events.first { $0.id == match.eventID }?.kind == "UserMessage")
    }
    let nonRequests = loaded.inspection.events.filter { ["ToolUse", "ToolResult", "ContextRecord"].contains($0.kind) }
    #expect(nonRequests.count == 3)
    for event in nonRequests {
        #expect(event.textParts.isEmpty)
        let original = try await store.originalRecord(in: loaded, eventID: event.id)
        #expect(!original.isEmpty)
    }
    for query in ["도구유일문구", "맥락유일문구"] {
        model.query = query
        try await waitForClaudeReview { !model.isSearching }
        #expect(model.searchResults.isEmpty)
        #expect(model.searchError == nil)
    }
    model.requestsOnly = false
    model.query = "공통키워드"
    try await waitForClaudeReview { !model.isSearching }
    #expect(model.searchResults.first?.matchCount == 2)
    #expect(model.searchError == nil)
    await model.deleteAll()
}
