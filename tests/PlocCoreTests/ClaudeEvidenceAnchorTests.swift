import Foundation
import Testing
@testable import PlocCore

@Suite struct ClaudeEvidenceAnchorTests {
    private func source(content: Any, textParts: [String], pointers: [String]) throws -> (Data, EvidenceEvent) {
        let record: [String: Any] = [
            "type": "user", "uuid": "message-anchor", "sessionId": "claude-session-anchor",
            "message": ["role": "user", "content": content],
        ]
        var raw = try JSONSerialization.data(withJSONObject: record, options: [.sortedKeys])
        raw.append(10)
        return (raw, event(raw: raw, textParts: textParts, pointers: pointers))
    }

    private func event(raw: Data, textParts: [String], pointers: [String]) -> EvidenceEvent {
        EvidenceEvent(id: "claude-event-anchor", threadID: "claude-session-anchor", turnID: "turn-anchor",
                      itemID: "message-anchor", kind: "UserMessage", textParts: textParts, occurredAtMS: nil,
                      itemJSON: "{}", locator: Locator(line: 1, offset: 0, length: raw.count, digest: digest(raw)),
                      inherited: false, supersedes: nil, sourceKind: .claudeCode, textPointers: pointers)
    }

    private func changed(_ anchor: EvidenceAnchor, _ values: [String: Any]) throws -> EvidenceAnchor {
        var object = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(anchor)) as? [String: Any])
        for (key, value) in values { object[key] = value }
        return try JSONDecoder().decode(EvidenceAnchor.self, from: JSONSerialization.data(withJSONObject: object))
    }

    private func fallback(_ anchor: EvidenceAnchor, raw: Data) throws {
        let result = try anchor.resolve(in: raw)
        #expect(result.record.utf8.elementsEqual(raw) == true)
        #expect(result.excerpt == nil)
        #expect(result.warning == "발췌 위치 확인 필요")
    }

    @Test func stringContentUsesClaudePointerAndOriginalDecodedBytes() throws {
        let text = "가 원문 🚀"
        let (raw, event) = try source(content: text, textParts: [text], pointers: ["/message/content"])
        let anchor = try EvidenceAnchor.make(snapshotID: "claude-snapshot", raw: raw, event: event, partIndex: 0)
        #expect(anchor.adapterVersion == SourceKind.claudeCode.adapterVersion)
        #expect(anchor.jsonPointer == "/message/content")
        #expect(anchor.anchorVersion == "jsonl-utf8-v1")
        #expect(anchor.utf8End == text.utf8.count)
        #expect(anchor.excerptDigest == digest(Data(text.utf8)))
        #expect(try anchor.resolve(in: raw).excerpt?.utf8.elementsEqual(text.utf8) == true)
        #expect(try anchor.resolve(in: raw).warning == nil)
        #expect(try JSONDecoder().decode(EvidenceAnchor.self, from: JSONEncoder().encode(anchor)) == anchor)
        #expect(try EvidenceAnchor.make(snapshotID: "claude-snapshot", raw: raw, event: event, partIndex: 0,
                                      verifiedSnapshotDigest: digest(raw)) == anchor)
    }

    @Test func mixedBlocksKeepOriginalIndicesAndSelectedOccurrence() throws {
        let first = "가 반복 반복"
        let second = "나 👩🏽‍💻"
        let content: [[String: Any]] = [
            ["type": "image", "source": ["type": "base64", "data": "synthetic"]],
            ["type": "text", "text": first],
            ["type": "tool_use", "id": "tool-anchor", "name": "synthetic", "input": ["text": first]],
            ["type": "text", "text": second],
            ["type": "thinking", "thinking": first, "text": first],
            ["type": "tool_result", "tool_use_id": "tool-anchor", "content": [["type": "text", "text": first]]],
        ]
        let (raw, event) = try source(content: content, textParts: [first, second],
                                      pointers: ["/message/content/1/text", "/message/content/3/text"])
        let firstStart = "가 반복 ".utf8.count
        let firstAnchor = try EvidenceAnchor.make(snapshotID: "claude-snapshot", raw: raw, event: event, partIndex: 0,
                                                  normalizedUTF8Range: firstStart..<(firstStart + "반복".utf8.count))
        #expect(firstAnchor.jsonPointer == "/message/content/1/text")
        #expect(firstAnchor.utf8Start == "가 반복 ".utf8.count)
        #expect(try firstAnchor.resolve(in: raw).excerpt == "반복")
        let secondStart = "나 👩🏽‍".utf8.count
        let secondAnchor = try EvidenceAnchor.make(snapshotID: "claude-snapshot", raw: raw, event: event, partIndex: 1,
                                                   normalizedUTF8Range: secondStart..<(secondStart + "💻".utf8.count))
        #expect(secondAnchor.jsonPointer == "/message/content/3/text")
        #expect(secondAnchor.utf8Start == "나 👩🏽‍".utf8.count)
        #expect(try secondAnchor.resolve(in: raw).excerpt == "💻")
    }

    @Test func JSONEscapesResolveToDecodedClaudeStringCoordinates() throws {
        let (initial, _) = try source(content: "placeholder", textParts: ["placeholder"], pointers: ["/message/content"])
        let raw = Data(String(decoding: initial, as: UTF8.self)
            .replacingOccurrences(of: "placeholder", with: #"quote\" line\n\u1100\u1161 \uD83D\uDE80"#).utf8)
        let decoded = "quote\" line\n가 🚀"
        let event = event(raw: raw, textParts: [decoded], pointers: ["/message/content"])
        let start = "quote\" line\n".utf8.count
        let anchor = try EvidenceAnchor.make(snapshotID: "claude-snapshot", raw: raw, event: event, partIndex: 0,
                                             normalizedUTF8Range: start..<(start + "가 🚀".utf8.count))
        #expect(anchor.utf8Start == start)
        #expect(anchor.utf8End == decoded.utf8.count)
        #expect(try anchor.resolve(in: raw).excerpt?.utf8.elementsEqual("가 🚀".utf8) == true)
        #expect(try anchor.resolve(in: raw).record.contains(#"\u1100\u1161"#))
    }

    @Test func eventTextAndPointersMustExactlyMatchActualFields() throws {
        let content: [[String: Any]] = [["type": "text", "text": "same"], ["type": "text", "text": "same"]]
        for pointers in [["/message/content/1/text", "/message/content/0/text"], [],
                         ["/message/content/00/text", "/message/content/1/text"]] {
            let (raw, event) = try source(content: content, textParts: ["same", "same"], pointers: pointers)
            try fallback(EvidenceAnchor.make(snapshotID: "claude-snapshot", raw: raw, event: event, partIndex: 0), raw: raw)
        }
        let (raw, event) = try source(content: "가", textParts: ["가"], pointers: ["/message/content"])
        try fallback(EvidenceAnchor.make(snapshotID: "claude-snapshot", raw: raw, event: event, partIndex: 0), raw: raw)
    }

    @Test func toolResultAndNonTextPointersNeverBecomeSearchEvidence() throws {
        let content: [[String: Any]] = [
            ["type": "tool_result", "tool_use_id": "tool-anchor", "text": "same", "content": [["type": "text", "text": "same"]]],
            ["type": "thinking", "text": "same", "thinking": "same"],
            ["type": "text", "text": "same"],
        ]
        let (raw, event) = try source(content: content, textParts: ["same"], pointers: ["/message/content/2/text"])
        let valid = try EvidenceAnchor.make(snapshotID: "claude-snapshot", raw: raw, event: event, partIndex: 0)
        #expect(try valid.resolve(in: raw).excerpt == "same")
        for pointer in ["/message/content/0/text", "/message/content/1/text", "/message/content/0/content/0/text",
                        "/message/content", "/message/content/02/text", "/message/content/-1/text"] {
            try fallback(changed(valid, ["jsonPointer": pointer]), raw: raw)
            let forged = self.event(raw: raw, textParts: ["same"], pointers: [pointer])
            try fallback(EvidenceAnchor.make(snapshotID: "claude-snapshot", raw: raw, event: forged, partIndex: 0), raw: raw)
        }
    }

    @Test func adaptersAndNormalizationVersionsAreCheckedBeforeResolvingFields() throws {
        let (raw, event) = try source(content: "same", textParts: ["same"], pointers: ["/message/content"])
        let anchor = try EvidenceAnchor.make(snapshotID: "claude-snapshot", raw: raw, event: event, partIndex: 0)
        for value in ["future-adapter", JSONLReader.adapterVersion] {
            try fallback(changed(anchor, ["adapterVersion": value]), raw: raw)
        }
        try fallback(changed(anchor, ["normalizationVersion": "future-nfc"]), raw: raw)
        try fallback(changed(anchor, ["anchorVersion": "future-anchor"]), raw: raw)
        let codexURL = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("fixtures/paginated.jsonl")
        let codexRaw = try Data(contentsOf: codexURL)
        let codexEvent = try #require(JSONLReader.parse(codexRaw).events.first)
        let codexAnchor = try EvidenceAnchor.make(snapshotID: "codex-snapshot", raw: codexRaw, event: codexEvent, partIndex: 0)
        for value in ["future-adapter", SourceKind.claudeCode.adapterVersion] {
            let result = try changed(codexAnchor, ["adapterVersion": value]).resolve(in: codexRaw)
            #expect(result.excerpt == nil)
            #expect(result.warning == "발췌 위치 확인 필요")
        }
        #expect(try changed(codexAnchor, ["normalizationVersion": "future-nfc"]).resolve(in: codexRaw).excerpt == nil)
    }

    @Test func wrongExcerptAndSnapshotDamageKeepExistingFailureContract() throws {
        let (raw, event) = try source(content: "same", textParts: ["same"], pointers: ["/message/content"])
        let anchor = try EvidenceAnchor.make(snapshotID: "claude-snapshot", raw: raw, event: event, partIndex: 0)
        try fallback(changed(anchor, ["excerptDigest": digest(Data("other".utf8))]), raw: raw)
        var altered = raw
        altered[0] = 32
        #expect(throws: PlocError.corruptEvidence) { try anchor.resolve(in: altered) }
    }

    @Test func codexAnchorIDAndPointerRemainBackwardCompatible() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("fixtures/paginated.jsonl")
        let raw = try Data(contentsOf: url)
        let event = try #require(JSONLReader.parse(raw).events.first)
        let anchor = try EvidenceAnchor.make(snapshotID: "codex-backward-fixture", raw: raw, event: event, partIndex: 0)
        #expect(anchor.jsonPointer == "/payload/item/content/0/text")
        #expect(anchor.anchorVersion == "jsonl-utf8-v1")
        #expect(anchor.adapterVersion == JSONLReader.adapterVersion)
        #expect(anchor.id == "6b59cc25e33bf8aa314bedab38f8a69d06990f1c278b484453b65d6e488ab580")
        #expect(try anchor.resolve(in: raw).excerpt == event.textParts[0])
    }

    @Test func hybridFieldsCannotSwitchAdaptersAcrossRecordEnvelopes() throws {
        let (claudeRaw, _) = try source(content: "same", textParts: ["same"], pointers: ["/message/content"])
        var claudeObject = try #require(JSONSerialization.jsonObject(with: claudeRaw) as? [String: Any])
        claudeObject["payload"] = ["type": "item_completed", "item": ["content": [["type": "text", "text": "same"]]]]
        let hybridClaude = try JSONSerialization.data(withJSONObject: claudeObject, options: [.sortedKeys]) + Data([10])
        let claudeEvent = event(raw: hybridClaude, textParts: ["same"], pointers: ["/message/content"])
        let claudeAnchor = try EvidenceAnchor.make(snapshotID: "hybrid-claude", raw: hybridClaude, event: claudeEvent, partIndex: 0)
        #expect(try claudeAnchor.resolve(in: hybridClaude).excerpt == "same")
        try fallback(changed(claudeAnchor, ["adapterVersion": SourceKind.codex.adapterVersion,
                                          "jsonPointer": "/payload/item/content/0/text"]), raw: hybridClaude)

        let codexRecord: [String: Any] = ["type": "event_msg", "payload": ["type": "item_completed", "item": [
            "content": [["type": "text", "text": "same"]],
        ]], "message": ["role": "user", "content": "same"]]
        let hybridCodex = try JSONSerialization.data(withJSONObject: codexRecord, options: [.sortedKeys]) + Data([10])
        let codexEvent = EvidenceEvent(id: "hybrid-codex-event", threadID: "thread", turnID: "turn", itemID: "item",
                                      kind: "UserMessage", textParts: ["same"], occurredAtMS: nil, itemJSON: "{}",
                                      locator: Locator(line: 1, offset: 0, length: hybridCodex.count, digest: digest(hybridCodex)),
                                      inherited: false, supersedes: nil)
        let codexAnchor = try EvidenceAnchor.make(snapshotID: "hybrid-codex", raw: hybridCodex, event: codexEvent, partIndex: 0)
        #expect(try codexAnchor.resolve(in: hybridCodex).excerpt == "same")
        try fallback(changed(codexAnchor, ["adapterVersion": SourceKind.claudeCode.adapterVersion,
                                         "jsonPointer": "/message/content"]), raw: hybridCodex)
    }

    @Test func claudeRootTypeAndMessageRoleMustMatchBeforeHighlighting() throws {
        let (initial, _) = try source(content: "same", textParts: ["same"], pointers: ["/message/content"])
        let original = try #require(JSONSerialization.jsonObject(with: initial) as? [String: Any])
        for (type, role) in [("progress", "user"), ("user", "assistant"), ("assistant", "user")] {
            var object = original
            object["type"] = type
            object["message"] = ["role": role, "content": "same"]
            let raw = try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]) + Data([10])
            let event = event(raw: raw, textParts: ["same"], pointers: ["/message/content"])
            try fallback(EvidenceAnchor.make(snapshotID: "invalid-envelope", raw: raw, event: event, partIndex: 0), raw: raw)
        }
    }

    @Test func codexPayloadTypeMustDescribeCompletedItemBeforeHighlighting() throws {
        let record: [String: Any] = ["type": "event_msg", "payload": ["type": "task_complete", "item": [
            "content": [["type": "text", "text": "same"]],
        ]]]
        let raw = try JSONSerialization.data(withJSONObject: record, options: [.sortedKeys]) + Data([10])
        let event = EvidenceEvent(id: "invalid-codex-event", threadID: "thread", turnID: "turn", itemID: "item",
                                  kind: "UserMessage", textParts: ["same"], occurredAtMS: nil, itemJSON: "{}",
                                  locator: Locator(line: 1, offset: 0, length: raw.count, digest: digest(raw)),
                                  inherited: false, supersedes: nil)
        try fallback(EvidenceAnchor.make(snapshotID: "invalid-codex-envelope", raw: raw, event: event, partIndex: 0), raw: raw)
    }
}
