import Foundation

public struct SearchMatch: Identifiable, Sendable {
    public let id: String
    public let eventID: String
    public let excerpt: String
    public let anchor: EvidenceAnchor
}

public struct SearchResult: Identifiable, Sendable {
    public var id: String { threadID }
    public let threadID: String
    public let snapshotID: String
    public let generation: Int
    public let title: String
    public let limitations: [String]
    public let matchCount: Int
    public let matches: [SearchMatch]
}

public struct ThreadSelection: Identifiable, Sendable {
    public var id: String { threadID }
    public let threadID: String
    public let activeSnapshotID: String?
    public let reason: String
    public let needsSelection: Bool
}

public enum SearchText {
    public static func normalize(_ text: String) -> String { text.precomposedStringWithCanonicalMapping }

    /// Count literal NFC matches while retaining only the snippets shown in results.
    public static func matches(in text: String, query: String, rangeLimit: Int = 3) throws -> (count: Int, ranges: [Range<Int>]) {
        try Task.checkCancellation()
        guard !query.isEmpty else { return (0, []) }
        var result: [Range<Int>] = []
        var count = 0
        var start = text.startIndex
        while start < text.endIndex {
            try Task.checkCancellation()
            guard let match = text.range(of: query, options: [.caseInsensitive], range: start..<text.endIndex,
                                         locale: Locale(identifier: "en_US_POSIX")), !match.isEmpty else { break }
            count += 1
            if result.count < max(0, rangeLimit) {
                result.append(text.utf8.distance(from: text.utf8.startIndex, to: match.lowerBound)..<text.utf8.distance(from: text.utf8.startIndex, to: match.upperBound))
            }
            start = match.upperBound
        }
        return (count, result)
    }

    public static func excerpt(_ text: String, range: Range<Int>, context: Int = 70) -> String {
        let bytes = Array(text.utf8)
        guard range.lowerBound >= 0, range.upperBound <= bytes.count else { return String(text.prefix(180)) }
        let prefix = String(decoding: bytes[..<range.lowerBound], as: UTF8.self)
        let match = String(decoding: bytes[range], as: UTF8.self)
        let suffix = String(decoding: bytes[range.upperBound...], as: UTF8.self)
        return (prefix.count > context ? "…" : "") + String(prefix.suffix(context)) + "【" + match + "】" + String(suffix.prefix(context)) + (suffix.count > context ? "…" : "")
    }
}
