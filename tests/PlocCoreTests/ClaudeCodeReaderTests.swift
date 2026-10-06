import Foundation
import Testing
@testable import PlocCore

private let claudeSessionID = "01990000-0000-7000-8000-000000000100"
private let claudeFixtureURL = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    .deletingLastPathComponent().appendingPathComponent("fixtures/claude-session.jsonl")

private func claudeUUID(_ index: Int) -> String {
    "01990000-0000-7000-8000-" + String(format: "%012d", index)
}

private func claudeMessage(_ index: Int, role: String = "user", content: Any = "합성 요청",
                           parent: Int? = nil) -> [String: Any] {
    ["type": role, "uuid": claudeUUID(index), "sessionId": claudeSessionID,
     "parentUuid": parent.map { claudeUUID($0) as Any } ?? NSNull(), "version": "2.1.0",
     "timestamp": "2026-01-02T03:04:05.006Z", "message": ["role": role, "content": content]]
}

private func claudeData(_ records: [[String: Any]]) throws -> Data {
    var data = Data()
    for record in records {
        data.append(try JSONSerialization.data(withJSONObject: record, options: [.sortedKeys]))
        data.append(10)
    }
    return data
}

@Test func claudeFixturePreservesRolesCountsPointersAndExactRawEvidence() throws {
    let raw = try Data(contentsOf: claudeFixtureURL)
    let inspection = try ClaudeCodeReader.parse(raw)
    #expect(inspection.sourceKind == .claudeCode)
    #expect(inspection.adapterVersion == "swift-claude-jsonl-v1")
    #expect(inspection.sourceVersion == "2.1.0")
    #expect(inspection.threadID == claudeSessionID)
    #expect(inspection.threadKey == "claude-code:" + claudeSessionID)
    #expect(inspection.counts.events == 6)
    #expect(inspection.counts.duplicates == 1)
    #expect(inspection.counts.ignored == 2)
    #expect(inspection.counts.unsupported == 1)
    #expect(inspection.counts.rawRecords == 10)
    #expect(inspection.events.map(\.kind) == ["UserMessage", "AgentMessage", "ToolResult", "ToolUse", "UserMessage", "AgentMessage", "unsupported"])
    #expect(inspection.events[0].textPointers == ["/message/content"])
    #expect(inspection.events[1].textPointers == ["/message/content/1/text"])
    #expect(inspection.events[4].textPointers == ["/message/content/0/text", "/message/content/1/text"])
    #expect(inspection.events[0].occurredAtMS == 1_767_323_045_006)
    #expect(inspection.events[1].occurredAtMS == 1_767_323_046_000)
    #expect(inspection.events[4].textParts[0].contains("각 👩🏽‍💻"))
    #expect(inspection.limitations.contains("non_text_content"))
    #expect(!inspection.limitations.contains("branched_history"))
    for event in inspection.events {
        #expect(event.sourceKind == .claudeCode)
        let record = try inspection.rawRecord(for: event.id, in: raw)
        #expect(Data(record.utf8).count == event.locator.length)
        #expect(digest(Data(record.utf8)) == event.locator.digest)
        #expect(event.locator.line >= 2)
    }
}

@Test func claudeAlwaysReportsExperimentalSelectedFileAndUnknownCompletion() throws {
    let inspection = try ClaudeCodeReader.parse(claudeData([claudeMessage(1)]))
    for warning in ["experimental_format", "selected_file_only", "completion_unknown"] {
        #expect(inspection.limitations.contains(warning))
    }
}

@Test func claudeToolOnlyMessagesNeverBecomeSearchableUserRequests() throws {
    let toolResult: [[String: Any]] = [["type": "tool_result", "tool_use_id": "synthetic-tool", "content": "도구 결과의 요청 같은 텍스트"]]
    let toolUse: [[String: Any]] = [["type": "tool_use", "id": "synthetic-tool", "name": "Read", "input": ["file_path": "synthetic.md"]]]
    let inspection = try ClaudeCodeReader.parse(claudeData([
        claudeMessage(1, content: toolResult), claudeMessage(2, role: "assistant", content: toolUse, parent: 1),
    ]))
    #expect(inspection.events.map(\.kind) == ["ToolResult", "ToolUse"])
    #expect(inspection.events.allSatisfy { $0.textParts.isEmpty && $0.textPointers.isEmpty })
    #expect(inspection.counts.events == 2)
}

@Test func claudeMixedTextAndToolsKeepsOnlyOriginalTextFields() throws {
    let content: [[String: Any]] = [
        ["type": "tool_result", "tool_use_id": "synthetic", "content": "도구 출력"],
        ["type": "text", "text": "사용자가 덧붙인 원문"],
        ["type": "image", "source": ["type": "base64", "media_type": "image/png", "data": "synthetic"]],
        ["type": "text", "text": "둘째 원문"],
    ]
    let inspection = try ClaudeCodeReader.parse(claudeData([claudeMessage(1, content: content)]))
    #expect(inspection.events[0].kind == "UserMessage")
    #expect(inspection.events[0].textParts == ["사용자가 덧붙인 원문", "둘째 원문"])
    #expect(inspection.events[0].textPointers == ["/message/content/1/text", "/message/content/3/text"])
    #expect(inspection.limitations.contains("non_text_content"))
}

@Test(arguments: ["isSidechain", "isMeta", "isCompactSummary", "teamName"])
func claudeContextFlagsDoNotBecomeSearchableUserRequests(flag: String) throws {
    var record = claudeMessage(1)
    if flag == "teamName" { record[flag] = "synthetic-team" } else { record[flag] = true }
    let inspection = try ClaudeCodeReader.parse(claudeData([record]))
    #expect(inspection.events[0].kind == "ContextRecord")
    #expect(inspection.events[0].textParts.isEmpty)
    #expect(inspection.events[0].textPointers.isEmpty)
    let warning = ["isSidechain": "sidechain_history", "isMeta": "metadata_messages",
                   "isCompactSummary": "compacted_history", "teamName": "team_history"][flag]!
    #expect(inspection.limitations.contains(warning))
}

@Test func claudeSemanticDuplicatesRevisionsAndReturnToEarlierContentStayDistinct() throws {
    let first = claudeMessage(1)
    let revised = claudeMessage(1, content: "수정된 합성 요청")
    let raw = try claudeData([first, first, revised, first, first])
    let inspection = try ClaudeCodeReader.parse(raw)
    #expect(inspection.counts.duplicates == 2)
    #expect(inspection.counts.events == 3)
    #expect(Set(inspection.events.map(\.id)).count == 3)
    #expect(inspection.events[1].supersedes == inspection.events[0].id)
    #expect(inspection.events[2].supersedes == inspection.events[1].id)
    #expect(try ClaudeCodeReader.parse(raw).events == inspection.events)
    #expect(inspection.limitations.contains("event_revisions"))
}

@Test func claudeDifferentUUIDsWithEqualTextRemainDifferentEvidence() throws {
    let inspection = try ClaudeCodeReader.parse(claudeData([claudeMessage(1), claudeMessage(2, parent: 1)]))
    #expect(inspection.events.count == 2)
    #expect(inspection.events[0].id != inspection.events[1].id)
    #expect(inspection.counts.duplicates == 0)
}

@Test func claudeMixedSessionIDsAreRejectedEvenOnMetadata() throws {
    var other = claudeMessage(2, parent: 1)
    other["sessionId"] = claudeUUID(999)
    #expect(throws: PlocError.invalidMetadata) { try ClaudeCodeReader.parse(claudeData([claudeMessage(1), other])) }
    #expect(throws: PlocError.invalidMetadata) {
        try ClaudeCodeReader.parse(claudeData([claudeMessage(1), ["type": "progress", "sessionId": claudeUUID(999)]]))
    }
}

@Test(arguments: ["uuid", "sessionId", "role", "content", "type"])
func claudeInvalidMessageRowsAreCountedWithoutDroppingValidEvidence(field: String) throws {
    var invalid = claudeMessage(2, parent: 1)
    if field == "uuid" { invalid["uuid"] = "invalid" }
    if field == "sessionId" { invalid.removeValue(forKey: "sessionId") }
    if field == "role" { invalid["message"] = ["role": "assistant", "content": "잘못된 역할"] }
    if field == "content" { invalid["message"] = ["role": "user", "content": 42] }
    if field == "type" { invalid.removeValue(forKey: "type") }
    let inspection = try ClaudeCodeReader.parse(claudeData([claudeMessage(1), invalid]))
    #expect(inspection.counts.events == 1)
    #expect(inspection.counts.errors == 1)
    #expect(inspection.counts.rawRecords == 2)
    #expect(inspection.limitations.contains("malformed_records"))
}

@Test func claudeUnknownRowsAndContentBlocksPreserveUnsupportedRawEvents() throws {
    let unknown: [String: Any] = ["type": "future_record", "sessionId": claudeSessionID, "payload": ["text": "미지원 원문"]]
    let block = claudeMessage(2, content: [["type": "future_block", "text": "미지원 본문"]], parent: 1)
    let raw = try claudeData([claudeMessage(1), unknown, block])
    let inspection = try ClaudeCodeReader.parse(raw)
    #expect(inspection.counts.unsupported == 2)
    #expect(inspection.counts.rawRecords == 3)
    #expect(inspection.events[1].kind == "unsupported")
    #expect(inspection.events[2].kind == "unsupported")
    #expect(inspection.events[1].textParts.isEmpty)
    #expect(inspection.events[2].textParts.isEmpty)
    #expect(try inspection.rawRecord(for: inspection.events[1].id, in: raw).contains("future_record"))
}

@Test func claudeMalformedRowsIncompleteTailAndBlankLinesHaveExactCoverageCounts() throws {
    var raw = try claudeData([claudeMessage(1)])
    raw.append(Data("{bad}\n\n{unfinished".utf8))
    let inspection = try ClaudeCodeReader.parse(raw)
    #expect(inspection.counts.events == 1)
    #expect(inspection.counts.errors == 2)
    #expect(inspection.counts.incomplete == 1)
    #expect(inspection.counts.rawRecords == 4)
    #expect(inspection.limitations.contains("incomplete_tail"))
}

@Test func claudeKnownMetadataMayOmitSessionAndCanConnectParentChain() throws {
    let progress: [String: Any] = ["type": "progress", "uuid": claudeUUID(2), "parentUuid": claudeUUID(1)]
    let records = [["type": "system", "subtype": "init"], claudeMessage(1), progress,
                   claudeMessage(3, role: "assistant", parent: 2), ["type": "attachment"]]
    let inspection = try ClaudeCodeReader.parse(claudeData(records))
    #expect(inspection.counts.ignored == 3)
    #expect(inspection.counts.events == 2)
    #expect(inspection.counts.rawRecords == 5)
    #expect(!inspection.limitations.contains("missing_parent"))
    #expect(!inspection.limitations.contains("branched_history"))
}

@Test func claudeMissingVersionAndTimeAreExplicitlyUnknown() throws {
    var record = claudeMessage(1)
    record.removeValue(forKey: "timestamp")
    record.removeValue(forKey: "version")
    let inspection = try ClaudeCodeReader.parse(claudeData([record]))
    #expect(inspection.sourceVersion == "unknown")
    #expect(inspection.events[0].occurredAtMS == nil)
    #expect(inspection.limitations.contains("source_version_missing"))
    #expect(inspection.limitations.contains("timestamp_missing"))
}

@Test(arguments: ["not-a-date", "2026-01-02", "2026-99-02T03:04:05Z", "2026-01-02T03:04:05Z trailing", "2026-01-02T03:04:05Zjunk", "2026-01-02T03:04:05Z\n",
                  "2026-02-30T03:04:05Z", "2025-02-29T03:04:05Z", "2026-00-02T03:04:05Z", "2026-01-00T03:04:05Z",
                  "2026-01-02T24:04:05Z", "2026-01-02T03:60:05Z", "2026-01-02T03:04:60Z",
                  "2026-01-02T03:04:05+24:00", "2026-01-02T03:04:05+00:60"])
func claudeInvalidTimestampPreservesTextWithExplicitUnknownTime(timestamp: String) throws {
    var bad = claudeMessage(2, parent: 1)
    bad["timestamp"] = timestamp
    let inspection = try ClaudeCodeReader.parse(claudeData([claudeMessage(1), bad]))
    #expect(inspection.counts.errors == 0)
    try #require(inspection.events.count == 2)
    #expect(inspection.events[1].occurredAtMS == nil)
    #expect(inspection.events[1].textParts == ["합성 요청"])
    #expect(inspection.limitations.contains("timestamp_invalid"))
}

@Test(arguments: ["2026-01-02T03:04:05.006Z", "2026-01-02T12:04:05.006+09:00", "2026-01-01T22:04:05.006-05:00"])
func claudeValidFractionalAndTimezoneTimestampsAgreeWithoutInventedTime(timestamp: String) throws {
    var record = claudeMessage(1)
    record["timestamp"] = timestamp
    let inspection = try ClaudeCodeReader.parse(claudeData([record]))
    #expect(inspection.events[0].occurredAtMS == 1_767_323_045_006)
    #expect(!inspection.limitations.contains("timestamp_invalid"))
    var leap = claudeMessage(1)
    leap["timestamp"] = "2024-02-29T00:00:00Z"
    let leapInspection = try ClaudeCodeReader.parse(claudeData([leap]))
    #expect(leapInspection.events[0].occurredAtMS != nil)
    #expect(!leapInspection.limitations.contains("timestamp_invalid"))
}

@Test(arguments: ["uuid", "parentUuid"])
func claudeMalformedMetadataIdentityCannotCreateAnInventedRoot(field: String) throws {
    let values: [Any] = field == "uuid" ? ["invalid", 42, true, NSNull()] : ["invalid", 42, true]
    for value in values {
        var metadata: [String: Any] = ["type": "progress", "uuid": claudeUUID(2), "parentUuid": claudeUUID(1)]
        metadata[field] = value
        let inspection = try ClaudeCodeReader.parse(claudeData([
            claudeMessage(1), metadata, claudeMessage(3, role: "assistant", parent: 1),
        ]))
        #expect(inspection.counts.events == 2)
        #expect(inspection.counts.errors == 1)
        #expect(inspection.counts.ignored == 0)
        #expect(inspection.counts.rawRecords == 3)
        #expect(inspection.limitations.contains("malformed_records"))
        #expect(!inspection.limitations.contains("branched_history"))
    }
}

@Test func claudeLeadingDamageAndUnknownRowsStillPreserveLaterSessionCoverage() throws {
    var raw = Data("{broken}\n{\"type\":\"future_record\",\"payload\":{\"text\":\"합성 미지원\"}}\n".utf8)
    raw.append(try claudeData([claudeMessage(1)]))
    let inspection = try ClaudeCodeReader.parse(raw)
    #expect(inspection.counts.errors == 1)
    #expect(inspection.counts.unsupported == 1)
    #expect(inspection.counts.events == 1)
    #expect(inspection.counts.rawRecords == 3)
    #expect(inspection.events.map(\.kind) == ["unsupported", "UserMessage"])
    #expect(inspection.events.allSatisfy { $0.threadID == claudeSessionID })
    #expect(inspection.events[0].locator.line == 2)
    #expect(try inspection.rawRecord(for: inspection.events[0].id, in: raw).contains("future_record"))
}

@Test func claudeJSONWhitespaceAndKeyOrderDoNotCreateDuplicateEvents() throws {
    let record = claudeMessage(1)
    var raw = try claudeData([record])
    var spaced = try JSONSerialization.data(withJSONObject: record, options: [.prettyPrinted])
    // Keep one JSON object per line while changing only insignificant JSON whitespace.
    spaced = Data(String(decoding: spaced, as: UTF8.self).replacingOccurrences(of: "\n", with: " ").utf8)
    raw.append(spaced)
    raw.append(10)
    let inspection = try ClaudeCodeReader.parse(raw)
    #expect(inspection.counts.events == 1)
    #expect(inspection.counts.duplicates == 1)
    #expect(inspection.counts.rawRecords == 2)
}

@Test func claudeNonStringAndNullTimesRemainUnknownWithoutDroppingText() throws {
    for value: Any in [42, true, NSNull()] {
        var record = claudeMessage(1)
        record["timestamp"] = value
        let inspection = try ClaudeCodeReader.parse(claudeData([record]))
        try #require(inspection.events.count == 1)
        #expect(inspection.events[0].occurredAtMS == nil)
        #expect(inspection.events[0].textParts == ["합성 요청"])
        #expect(inspection.counts.events == 1)
        #expect(inspection.counts.errors == 0)
        #expect(inspection.limitations.contains("timestamp_invalid"))
        #expect(!inspection.limitations.contains("timestamp_missing"))
    }
}

@Test(arguments: ["isSidechain", "isMeta", "isCompactSummary", "teamName"])
func claudeMalformedContextFlagsCannotBecomeSearchableRequests(flag: String) throws {
    let invalidValues: [Any] = flag == "teamName" ? [true, 42, NSNull()] : ["true", 1, NSNull()]
    for value in invalidValues {
        var record = claudeMessage(1)
        record[flag] = value
        let inspection = try ClaudeCodeReader.parse(claudeData([record]))
        try #require(inspection.events.count == 1)
        #expect(inspection.events[0].kind == "ContextRecord")
        #expect(inspection.events[0].textParts.isEmpty)
        #expect(inspection.limitations.contains("context_flags_invalid"))
    }
    if flag != "teamName" {
        var record = claudeMessage(1)
        record[flag] = false
        let inspection = try ClaudeCodeReader.parse(claudeData([record]))
        #expect(inspection.events[0].kind == "UserMessage")
    }
}

@Test func claudeMissingParentBranchesCyclesAndCompactionAreVisible() throws {
    let missing = try ClaudeCodeReader.parse(claudeData([claudeMessage(1, parent: 999)]))
    #expect(missing.limitations.contains("missing_parent"))
    let branched = try ClaudeCodeReader.parse(claudeData([
        claudeMessage(1), claudeMessage(2, role: "assistant", parent: 1), claudeMessage(3, role: "assistant", parent: 1),
    ]))
    #expect(branched.events.count == 3)
    #expect(branched.limitations.contains("branched_history"))
    let cycle = try ClaudeCodeReader.parse(claudeData([claudeMessage(1, parent: 2), claudeMessage(2, parent: 1)]))
    #expect(cycle.limitations.contains("cyclic_parent_chain"))
    let compact = try ClaudeCodeReader.parse(claudeData([
        claudeMessage(1), ["type": "system", "subtype": "compact_boundary", "sessionId": claudeSessionID],
    ]))
    #expect(compact.limitations.contains("compacted_history"))
}

@Test func claudeInvalidMetadataAndBothSizeLimitsAreRejected() throws {
    #expect(throws: PlocError.invalidMetadata) { try ClaudeCodeReader.parse(Data()) }
    #expect(throws: PlocError.invalidMetadata) { try ClaudeCodeReader.parse(Data("{}\n".utf8)) }
    var invalid = claudeMessage(1)
    invalid["sessionId"] = "not-a-uuid"
    #expect(throws: PlocError.invalidMetadata) { try ClaudeCodeReader.parse(claudeData([invalid])) }
    #expect(throws: PlocError.fileTooLarge) { try ClaudeCodeReader.parse(Data(count: JSONLReader.maxFileBytes + 1)) }
    let oversized = try claudeData([claudeMessage(1)]) + Data(count: JSONLReader.maxRecordBytes + 1)
    #expect(throws: PlocError.recordTooLarge) { try ClaudeCodeReader.parse(oversized) }
}

@Test func claudeCancellationStopsParsing() async throws {
    let raw = try claudeData([claudeMessage(1)])
    let worker = Task {
        withUnsafeCurrentTask { $0?.cancel() }
        return try ClaudeCodeReader.parse(raw)
    }
    await #expect(throws: CancellationError.self) { try await worker.value }
}
