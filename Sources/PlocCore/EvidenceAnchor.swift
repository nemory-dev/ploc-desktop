import Foundation

public struct EvidenceAnchor: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let snapshotID: String
    public let snapshotDigest: String
    public let eventID: String
    public let locator: Locator
    public let jsonPointer: String
    public let utf8Start: Int
    public let utf8End: Int
    public let excerptDigest: String
    public let adapterVersion: String
    public let normalizationVersion: String
    public let anchorVersion: String

    private static let currentNormalizationVersion = "nfc-v1"
    private static let currentAnchorVersion = "jsonl-utf8-v1"
    private static let excerptWarning = "발췌 위치 확인 필요"

    private enum CodingKeys: String, CodingKey {
        case id, snapshotID, snapshotDigest, eventID, locator, jsonPointer
        case utf8Start, utf8End, excerptDigest, adapterVersion, normalizationVersion, anchorVersion
    }

    private enum LocatorKeys: String, CodingKey {
        case line, offset, length, digest
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        snapshotID = try container.decode(String.self, forKey: .snapshotID)
        snapshotDigest = try container.decode(String.self, forKey: .snapshotDigest)
        eventID = try container.decode(String.self, forKey: .eventID)
        let record = try container.nestedContainer(keyedBy: LocatorKeys.self, forKey: .locator)
        locator = Locator(line: try record.decode(Int.self, forKey: .line),
                          offset: try record.decode(Int.self, forKey: .offset),
                          length: try record.decode(Int.self, forKey: .length),
                          digest: try record.decode(String.self, forKey: .digest))
        jsonPointer = try container.decode(String.self, forKey: .jsonPointer)
        utf8Start = try container.decode(Int.self, forKey: .utf8Start)
        utf8End = try container.decode(Int.self, forKey: .utf8End)
        excerptDigest = try container.decode(String.self, forKey: .excerptDigest)
        adapterVersion = try container.decode(String.self, forKey: .adapterVersion)
        normalizationVersion = try container.decode(String.self, forKey: .normalizationVersion)
        anchorVersion = try container.decode(String.self, forKey: .anchorVersion)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(snapshotID, forKey: .snapshotID)
        try container.encode(snapshotDigest, forKey: .snapshotDigest)
        try container.encode(eventID, forKey: .eventID)
        var record = container.nestedContainer(keyedBy: LocatorKeys.self, forKey: .locator)
        try record.encode(locator.line, forKey: .line)
        try record.encode(locator.offset, forKey: .offset)
        try record.encode(locator.length, forKey: .length)
        try record.encode(locator.digest, forKey: .digest)
        try container.encode(jsonPointer, forKey: .jsonPointer)
        try container.encode(utf8Start, forKey: .utf8Start)
        try container.encode(utf8End, forKey: .utf8End)
        try container.encode(excerptDigest, forKey: .excerptDigest)
        try container.encode(adapterVersion, forKey: .adapterVersion)
        try container.encode(normalizationVersion, forKey: .normalizationVersion)
        try container.encode(anchorVersion, forKey: .anchorVersion)
    }

    private init(snapshotID: String, snapshotDigest: String, event: EvidenceEvent,
                 jsonPointer: String, originalRange: Range<Int>?, excerptDigest: String, adapterVersion: String) {
        self.snapshotID = snapshotID
        self.snapshotDigest = snapshotDigest
        eventID = event.id
        locator = event.locator
        self.jsonPointer = jsonPointer
        utf8Start = originalRange?.lowerBound ?? -1
        utf8End = originalRange?.upperBound ?? -1
        self.excerptDigest = excerptDigest
        self.adapterVersion = adapterVersion
        normalizationVersion = Self.currentNormalizationVersion
        anchorVersion = Self.currentAnchorVersion
        let identity = [snapshotID, snapshotDigest, event.id, String(locator.line), String(locator.offset),
                        String(locator.length), locator.digest, jsonPointer, String(utf8Start), String(utf8End),
                        excerptDigest, adapterVersion, normalizationVersion, anchorVersion]
        id = digest(Data(identity.joined(separator: "\u{0}").utf8))
    }

    public static func make(snapshotID: String, raw: Data, event: EvidenceEvent, partIndex: Int,
                            normalizedUTF8Range: Range<Int>? = nil) throws -> EvidenceAnchor {
        try Task.checkCancellation()
        return try make(snapshotID: snapshotID, raw: raw, event: event, partIndex: partIndex,
                        normalizedUTF8Range: normalizedUTF8Range, verifiedSnapshotDigest: digest(raw))
    }

    /// The storage actor may reuse a snapshot digest only after validating its immutable raw data.
    /// Record and excerpt validation remain local to this builder.
    static func make(snapshotID: String, raw: Data, event: EvidenceEvent, partIndex: Int,
                     normalizedUTF8Range: Range<Int>? = nil, verifiedSnapshotDigest: String) throws -> EvidenceAnchor {
        return try autoreleasepool { () throws -> EvidenceAnchor in
            try Task.checkCancellation()
            guard event.textParts.indices.contains(partIndex) else { throw PlocError.notFound }
            let record = try recordData(in: raw, locator: event.locator)
            let snapshotDigest = verifiedSnapshotDigest
            let adapterVersion = event.sourceKind.adapterVersion
            let fields = fields(in: record, sourceKind: event.sourceKind) ?? []
            guard fields.indices.contains(partIndex), fields.count == event.textParts.count,
                  zip(fields, event.textParts).allSatisfy({ $0.0.text.utf8.elementsEqual($0.1.utf8) }),
                  event.sourceKind == .codex || fields.map(\.pointer) == event.textPointers else {
                return EvidenceAnchor(snapshotID: snapshotID, snapshotDigest: snapshotDigest, event: event,
                                      jsonPointer: "", originalRange: nil, excerptDigest: "", adapterVersion: adapterVersion)
            }
            let field = fields[partIndex]
            let pointer = field.pointer
            let originalRange: Range<Int>?
            if let normalizedUTF8Range {
                originalRange = try Self.originalRange(in: field.text, normalizedRange: normalizedUTF8Range)
            } else {
                originalRange = 0..<field.text.utf8.count
            }
            let excerpt = originalRange.flatMap { utf8Slice(field.text, range: $0) }
            return EvidenceAnchor(snapshotID: snapshotID, snapshotDigest: snapshotDigest, event: event,
                                  jsonPointer: pointer, originalRange: originalRange,
                                  excerptDigest: excerpt.map { digest(Data($0.utf8)) } ?? "", adapterVersion: adapterVersion)
        }
    }

    public func resolve(in raw: Data) throws -> ResolvedEvidence {
        try Task.checkCancellation()
        guard digest(raw) == snapshotDigest else { throw PlocError.corruptEvidence }
        let data = try Self.recordData(in: raw, locator: locator)
        guard let record = String(data: data, encoding: .utf8) else { throw PlocError.corruptEvidence }
        let fallback = ResolvedEvidence(record: record, excerpt: nil, warning: Self.excerptWarning)
        guard anchorVersion == Self.currentAnchorVersion,
              normalizationVersion == Self.currentNormalizationVersion,
              let sourceKind = Self.sourceKind(for: adapterVersion),
              let text = Self.fields(in: data, sourceKind: sourceKind)?.first(where: { $0.pointer == jsonPointer })?.text,
              utf8Start >= 0, utf8End >= utf8Start,
              let excerpt = Self.utf8Slice(text, range: utf8Start..<utf8End),
              digest(Data(excerpt.utf8)) == excerptDigest else { return fallback }
        return ResolvedEvidence(record: record, excerpt: excerpt, warning: nil)
    }

    private static func recordData(in raw: Data, locator: Locator) throws -> Data {
        guard locator.line > 0, locator.offset >= 0, locator.length > 0,
              locator.offset <= raw.count, locator.length <= raw.count - locator.offset else {
            throw PlocError.corruptEvidence
        }
        let record = raw.subdata(in: locator.offset..<(locator.offset + locator.length))
        guard digest(record) == locator.digest, String(data: record, encoding: .utf8) != nil else {
            throw PlocError.corruptEvidence
        }
        return record
    }

    private static func sourceKind(for adapterVersion: String) -> SourceKind? {
        if adapterVersion == SourceKind.codex.adapterVersion { return .codex }
        if adapterVersion == SourceKind.claudeCode.adapterVersion { return .claudeCode }
        return nil
    }

    /// Build allowed pointers from the immutable record, retaining source array indices and excluding
    /// nested tool output, thinking, images, and other non-text blocks even when they contain text keys.
    private static func fields(in record: Data, sourceKind: SourceKind) -> [(pointer: String, text: String)]? {
        guard let root = (try? JSONSerialization.jsonObject(with: record)) as? [String: Any] else { return nil }
        switch sourceKind {
        case .codex:
            guard root["type"] as? String == "event_msg",
                  let payload = root["payload"] as? [String: Any], payload["type"] as? String == "item_completed",
                  let item = payload["item"] as? [String: Any],
                  let content = item["content"] as? [[String: Any]] else { return nil }
            return content.enumerated().compactMap { index, part in
                guard ["text", "Text"].contains(part["type"] as? String ?? ""),
                      let text = part["text"] as? String else { return nil }
                return ("/payload/item/content/\(index)/text", text)
            }
        case .claudeCode:
            guard let type = root["type"] as? String, ["user", "assistant"].contains(type),
                  let message = root["message"] as? [String: Any], message["role"] as? String == type else { return nil }
            if let text = message["content"] as? String { return [("/message/content", text)] }
            guard let content = message["content"] as? [Any] else { return nil }
            return content.enumerated().compactMap { index, value in
                guard let part = value as? [String: Any], part["type"] as? String == "text",
                      let text = part["text"] as? String else { return nil }
                return ("/message/content/\(index)/text", text)
            }
        }
    }

    private static func utf8Slice(_ text: String, range: Range<Int>) -> String? {
        let data = Data(text.utf8)
        guard range.lowerBound >= 0, range.upperBound <= data.count,
              scalarBoundary(in: data, offset: range.lowerBound),
              scalarBoundary(in: data, offset: range.upperBound) else { return nil }
        return String(data: data.subdata(in: range), encoding: .utf8)
    }

    private static func scalarBoundary(in data: Data, offset: Int) -> Bool {
        offset >= 0 && offset <= data.count && (offset == data.count || data[offset] & 0xc0 != 0x80)
    }

    /// NFC positions never become permanent coordinates. A boundary is usable only when normalizing
    /// the original text on either side reproduces the exact normalized prefix and suffix.
    private static func originalRange(in text: String, normalizedRange: Range<Int>) throws -> Range<Int>? {
        let normalized = text.precomposedStringWithCanonicalMapping
        let normalizedBytes = Data(normalized.utf8)
        guard normalizedRange.lowerBound >= 0, normalizedRange.upperBound <= normalizedBytes.count,
              scalarBoundary(in: normalizedBytes, offset: normalizedRange.lowerBound),
              scalarBoundary(in: normalizedBytes, offset: normalizedRange.upperBound) else { return nil }
        if text.utf8.elementsEqual(normalized.utf8) { return normalizedRange }

        var originalOffset = 0, normalizedOffset = 0
        var originalStart: Int?, originalEnd: Int?
        var assembled = Data()
        var index = text.startIndex
        while index < text.endIndex {
            try Task.checkCancellation()
            let next = text.index(after: index)
            let cluster = String(text[index..<next])
            let normalizedCluster = cluster.unicodeScalars.allSatisfy(\.isASCII)
                ? cluster : cluster.precomposedStringWithCanonicalMapping
            let byteCount = normalizedCluster.utf8.count
            for target in [normalizedRange.lowerBound, normalizedRange.upperBound]
            where target >= normalizedOffset && target <= normalizedOffset + byteCount {
                guard let boundary = try originalBoundary(in: cluster, normalized: normalizedCluster,
                                                          offset: target - normalizedOffset) else { return nil }
                if target == normalizedRange.lowerBound { originalStart = originalOffset + boundary }
                if target == normalizedRange.upperBound { originalEnd = originalOffset + boundary }
            }
            assembled.append(contentsOf: normalizedCluster.utf8)
            originalOffset += cluster.utf8.count
            normalizedOffset += byteCount
            index = next
        }
        guard assembled == normalizedBytes, let start = originalStart, let end = originalEnd, start <= end,
              let excerpt = utf8Slice(text, range: start..<end),
              Data(excerpt.precomposedStringWithCanonicalMapping.utf8) == normalizedBytes.subdata(in: normalizedRange) else {
            return nil
        }
        return start..<end
    }

    private static func originalBoundary(in cluster: String, normalized: String, offset: Int) throws -> Int? {
        if offset == 0 { return 0 }
        if offset == normalized.utf8.count { return cluster.utf8.count }
        if cluster.utf8.elementsEqual(normalized.utf8) { return offset }
        // Bound work for pathological combining sequences. The whole field remains resolvable;
        // an unverified interior boundary uses the same explicit fallback as an ambiguous mapping.
        guard cluster.unicodeScalars.prefix(1025).count <= 1024 else { return nil }
        let normalizedBytes = Data(normalized.utf8)
        var match: Int?
        for boundary in cluster.unicodeScalars.indices {
            try Task.checkCancellation()
            let prefix = String(cluster[..<boundary])
            let normalizedPrefix = Data(prefix.precomposedStringWithCanonicalMapping.utf8)
            guard normalizedPrefix.count == offset,
                  normalizedPrefix == normalizedBytes.prefix(offset),
                  Data(String(cluster[boundary...]).precomposedStringWithCanonicalMapping.utf8) == normalizedBytes.dropFirst(offset) else {
                continue
            }
            guard match == nil else { return nil }
            match = prefix.utf8.count
        }
        return match
    }
}

public struct ResolvedEvidence: Sendable {
    public let record: String
    public let excerpt: String?
    public let warning: String?
}
