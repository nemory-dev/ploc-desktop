import Foundation
import Testing
@testable import PlocCore

@Suite struct EvidenceAnchorTests {
    private func source(_ content: [[String: Any]]) throws -> (Data, EvidenceEvent) {
        let metadata: [String: Any] = ["type": "session_meta", "payload": [
            "id": "01990000-0000-7000-8000-000000000030", "cli_version": "0.158.0-alpha.2",
            "history_mode": "paginated",
        ]]
        let record: [String: Any] = ["type": "event_msg", "payload": [
            "type": "item_completed", "thread_id": "01990000-0000-7000-8000-000000000030",
            "turn_id": "turn-anchor", "item": ["id": "item-anchor", "type": "UserMessage", "content": content],
        ]]
        var raw = try JSONSerialization.data(withJSONObject: metadata, options: [.sortedKeys])
        raw.append(10)
        raw.append(try JSONSerialization.data(withJSONObject: record, options: [.sortedKeys]))
        raw.append(10)
        return (raw, try #require(JSONLReader.parse(raw).events.first))
    }

    private func source(_ text: String) throws -> (Data, EvidenceEvent) {
        try source([["type": "text", "text": text]])
    }

    private func changed(_ anchor: EvidenceAnchor, _ values: [String: Any]) throws -> EvidenceAnchor {
        var object = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(anchor)) as? [String: Any])
        for (key, value) in values { object[key] = value }
        return try JSONDecoder().decode(EvidenceAnchor.self, from: JSONSerialization.data(withJSONObject: object))
    }

    private func fallback(_ anchor: EvidenceAnchor, raw: Data, record: String) throws {
        let resolved = try anchor.resolve(in: raw)
        #expect(resolved.record == record)
        #expect(resolved.excerpt == nil)
        #expect(resolved.warning == "발췌 위치 확인 필요")
    }

    @Test func fullPartPreservesOriginalContentIndexAndDecodedBytes() throws {
        let first = "각 첫 필드"
        let second = "다음 필드 🚀"
        let (raw, event) = try source([
            ["type": "image", "url": "synthetic"], ["type": "text", "text": first],
            ["type": "image", "url": "synthetic"], ["type": "Text", "text": second],
        ])
        for (part, text, contentIndex) in [(0, first, 1), (1, second, 3)] {
            let anchor = try EvidenceAnchor.make(snapshotID: "snapshot", raw: raw, event: event, partIndex: part)
            #expect(anchor.jsonPointer == "/payload/item/content/\(contentIndex)/text")
            #expect(anchor.snapshotDigest == digest(raw))
            #expect(anchor.eventID == event.id)
            #expect(anchor.locator == event.locator)
            #expect(anchor.utf8Start == 0)
            #expect(anchor.utf8End == text.utf8.count)
            #expect(anchor.excerptDigest == digest(Data(text.utf8)))
            let resolved = try anchor.resolve(in: raw)
            #expect(resolved.excerpt?.utf8.elementsEqual(text.utf8) == true)
            #expect(resolved.warning == nil)
            #expect(digest(Data(resolved.record.utf8)) == event.locator.digest)
        }
    }

    @Test func nfdKoreanSearchRangeMapsToOriginalUTF8() throws {
        let text = "앞 각나 뒤"
        let (raw, event) = try source(text)
        let start = "앞 ".utf8.count
        let anchor = try EvidenceAnchor.make(snapshotID: "snapshot", raw: raw, event: event, partIndex: 0,
                                             normalizedUTF8Range: start..<(start + "각나".utf8.count))
        #expect(anchor.utf8Start == start)
        #expect(anchor.utf8End == start + "각나".utf8.count)
        #expect(try anchor.resolve(in: raw).excerpt?.utf8.elementsEqual("각나".utf8) == true)
    }

    @Test func emojiScalarSubrangeRemainsExact() throws {
        for prefix in ["앞 ", "가 "] {
            let (raw, event) = try source(prefix + "👩🏽‍💻 뒤")
            let start = (prefix.precomposedStringWithCanonicalMapping + "👩🏽‍").utf8.count
            let anchor = try EvidenceAnchor.make(snapshotID: "snapshot", raw: raw, event: event, partIndex: 0,
                                                 normalizedUTF8Range: start..<(start + "💻".utf8.count))
            #expect(anchor.utf8Start == (prefix + "👩🏽‍").utf8.count)
            #expect(try anchor.resolve(in: raw).excerpt == "💻")
        }
    }

    @Test func escapedJSONUsesDecodedStringCoordinates() throws {
        let (initial, _) = try source("placeholder")
        let text = String(decoding: initial, as: UTF8.self)
            .replacingOccurrences(of: "placeholder", with: #"quote\" slash\\ line\n\uD83D\uDE80 \u1100\u1161"#)
        let raw = Data(text.utf8)
        let event = try #require(JSONLReader.parse(raw).events.first)
        let prefix = "quote\" slash\\ line\n"
        let anchor = try EvidenceAnchor.make(snapshotID: "snapshot", raw: raw, event: event, partIndex: 0,
                                             normalizedUTF8Range: prefix.utf8.count..<(prefix + "🚀 가").utf8.count)
        #expect(anchor.utf8Start == prefix.utf8.count)
        #expect(anchor.utf8End == (prefix + "🚀 가").utf8.count)
        let resolved = try anchor.resolve(in: raw)
        #expect(resolved.excerpt?.utf8.elementsEqual("🚀 가".utf8) == true)
        #expect(resolved.record.contains(#"\uD83D\uDE80"#))
    }

    @Test func repeatedPhraseUsesChosenOccurrenceAndField() throws {
        let text = "각 반복 반복"
        let (raw, event) = try source([["type": "text", "text": text], ["type": "text", "text": text]])
        let start = "각 반복 ".utf8.count
        let anchor = try EvidenceAnchor.make(snapshotID: "snapshot", raw: raw, event: event, partIndex: 1,
                                             normalizedUTF8Range: start..<(start + "반복".utf8.count))
        #expect(anchor.jsonPointer == "/payload/item/content/1/text")
        #expect(anchor.utf8Start == start)
        #expect(try anchor.resolve(in: raw).excerpt == "반복")
    }

    @Test func substringInsideWordDoesNotExpandMatch() throws {
        let (raw, event) = try source("api-key-value")
        let anchor = try EvidenceAnchor.make(snapshotID: "snapshot", raw: raw, event: event, partIndex: 0,
                                             normalizedUTF8Range: 4..<7)
        #expect(try anchor.resolve(in: raw).excerpt == "key")
    }

    @Test func nonScalarSearchBoundaryFallsBackToWholeRecord() throws {
        let (raw, event) = try source("각")
        let anchor = try EvidenceAnchor.make(snapshotID: "snapshot", raw: raw, event: event, partIndex: 0,
                                             normalizedUTF8Range: 1..<2)
        try fallback(anchor, raw: raw, record: String(decoding: raw.subdata(in: event.locator.offset..<raw.count), as: UTF8.self))
    }

    @Test func reorderedCombiningMarksDoNotInventOriginalRange() throws {
        let (raw, event) = try source("a\u{0301}\u{0323}")
        let anchor = try EvidenceAnchor.make(snapshotID: "snapshot", raw: raw, event: event, partIndex: 0,
                                             normalizedUTF8Range: 3..<5)
        try fallback(anchor, raw: raw, record: String(decoding: raw.subdata(in: event.locator.offset..<raw.count), as: UTF8.self))
    }

    @Test func missingFieldAndWrongExcerptHashFallBackWithoutSimilarTextRecovery() throws {
        let (raw, event) = try source("same same")
        let anchor = try EvidenceAnchor.make(snapshotID: "snapshot", raw: raw, event: event, partIndex: 0)
        let record = try anchor.resolve(in: raw).record
        try fallback(changed(anchor, ["jsonPointer": "/payload/item/content/9/text"]), raw: raw, record: record)
        try fallback(changed(anchor, ["excerptDigest": digest(Data("different".utf8))]), raw: raw, record: record)
        try fallback(changed(anchor, ["utf8Start": -1]), raw: raw, record: record)
    }

    @Test func restoredRangeMustStillBeOnOriginalScalarBoundaries() throws {
        let (raw, event) = try source("각")
        let anchor = try EvidenceAnchor.make(snapshotID: "snapshot", raw: raw, event: event, partIndex: 0)
        let altered = try changed(anchor, ["utf8Start": 1, "utf8End": 2])
        try fallback(altered, raw: raw, record: anchor.resolve(in: raw).record)
    }

    @Test func snapshotAndRecordHashDamageThrowCorruptEvidence() throws {
        let (raw, event) = try source("원문")
        let anchor = try EvidenceAnchor.make(snapshotID: "snapshot", raw: raw, event: event, partIndex: 0)
        var altered = raw
        altered[0] = 32
        #expect(throws: PlocError.corruptEvidence) { try anchor.resolve(in: altered) }
        let encoded = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(anchor)) as? [String: Any])
        var locator = try #require(encoded["locator"] as? [String: Any])
        locator["digest"] = digest(Data())
        let badRecordHash = try changed(anchor, ["locator": locator])
        #expect(throws: PlocError.corruptEvidence) { try badRecordHash.resolve(in: raw) }
        locator["offset"] = Int.max
        locator["length"] = Int.max
        let badBounds = try changed(anchor, ["locator": locator])
        #expect(throws: PlocError.corruptEvidence) { try badBounds.resolve(in: raw) }
    }

    @Test func codableRoundTripStoresVersionsAndIDIsStable() throws {
        let (raw, event) = try source("가 stable")
        let first = try EvidenceAnchor.make(snapshotID: "snapshot", raw: raw, event: event, partIndex: 0)
        let second = try EvidenceAnchor.make(snapshotID: "snapshot", raw: raw, event: event, partIndex: 0)
        #expect(first.id == second.id)
        let encoded = try JSONEncoder().encode(first)
        #expect(try JSONDecoder().decode(EvidenceAnchor.self, from: encoded) == first)
        let object = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        #expect(object["adapterVersion"] as? String == JSONLReader.adapterVersion)
        #expect(!(object["normalizationVersion"] as? String ?? "").isEmpty)
        #expect(!(object["anchorVersion"] as? String ?? "").isEmpty)
        #expect(try JSONDecoder().decode(EvidenceAnchor.self, from: encoded).resolve(in: raw).warning == nil)
    }

    @Test func emptyFullPartIsValidAndInvalidPartIndexIsRejected() throws {
        let (raw, event) = try source("")
        let anchor = try EvidenceAnchor.make(snapshotID: "snapshot", raw: raw, event: event, partIndex: 0)
        #expect(anchor.utf8Start == 0)
        #expect(anchor.utf8End == 0)
        #expect(try anchor.resolve(in: raw).excerpt == "")
        #expect(throws: PlocError.notFound) { try EvidenceAnchor.make(snapshotID: "snapshot", raw: raw, event: event, partIndex: -1) }
        #expect(throws: PlocError.notFound) { try EvidenceAnchor.make(snapshotID: "snapshot", raw: raw, event: event, partIndex: 1) }
    }

    @Test func verifiedSnapshotBuilderPreservesPublicAnchorAndRejectsDamagedRecord() throws {
        let (raw, event) = try source("가 원문")
        let expected = try EvidenceAnchor.make(snapshotID: "snapshot", raw: raw, event: event, partIndex: 0,
                                               normalizedUTF8Range: 0..<3)
        let actual = try EvidenceAnchor.make(snapshotID: "snapshot", raw: raw, event: event, partIndex: 0,
                                             normalizedUTF8Range: 0..<3, verifiedSnapshotDigest: digest(raw))
        #expect(actual == expected)
        var altered = raw
        altered[event.locator.offset] = 32
        #expect(throws: PlocError.corruptEvidence) {
            try EvidenceAnchor.make(snapshotID: "snapshot", raw: altered, event: event, partIndex: 0,
                                    verifiedSnapshotDigest: digest(raw))
        }
    }

    @Test func outOfFieldAndFutureAnchorVersionFallBack() throws {
        let (raw, event) = try source("각")
        let anchor = try EvidenceAnchor.make(snapshotID: "snapshot", raw: raw, event: event, partIndex: 0)
        let record = String(decoding: raw.subdata(in: event.locator.offset..<raw.count), as: UTF8.self)
        let outOfField = try EvidenceAnchor.make(snapshotID: "snapshot", raw: raw, event: event, partIndex: 0,
                                                 normalizedUTF8Range: 0..<Int.max)
        try fallback(outOfField, raw: raw, record: record)
        try fallback(changed(anchor, ["anchorVersion": "future"]), raw: raw, record: record)
    }

    @Test func cancellationStopsCreationAndResolution() async throws {
        let (raw, event) = try source("취소")
        let anchor = try EvidenceAnchor.make(snapshotID: "snapshot", raw: raw, event: event, partIndex: 0)
        let creation = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try EvidenceAnchor.make(snapshotID: "snapshot", raw: raw, event: event, partIndex: 0)
        }
        let resolution = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try anchor.resolve(in: raw)
        }
        await #expect(throws: CancellationError.self) { try await creation.value }
        await #expect(throws: CancellationError.self) { try await resolution.value }
    }

    @Test func extremeCombiningSequenceKeepsFullFieldAndFallsBackForUnverifiedInterior() throws {
        let text = "a\u{0301}" + String(repeating: "\u{0300}", count: 1024)
        let (raw, event) = try source(text)
        let full = try EvidenceAnchor.make(snapshotID: "snapshot", raw: raw, event: event, partIndex: 0)
        #expect(try full.resolve(in: raw).excerpt?.utf8.elementsEqual(text.utf8) == true)
        let count = text.precomposedStringWithCanonicalMapping.utf8.count
        let partial = try EvidenceAnchor.make(snapshotID: "snapshot", raw: raw, event: event, partIndex: 0,
                                               normalizedUTF8Range: (count - 2)..<count)
        try fallback(partial, raw: raw, record: String(decoding: raw.subdata(in: event.locator.offset..<raw.count), as: UTF8.self))
    }
}
