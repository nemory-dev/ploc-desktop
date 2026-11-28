import CoreFoundation
import Foundation

public enum ComparisonClaimKind: String, Codable, Sendable { case fact, inference, recommendation }
public struct ComparisonCitation: Codable, Sendable {
    public let snapshotID: String
    public let path: String
    public let startLine: Int
    public let endLine: Int
    public let quote: String
    public init(snapshotID: String, path: String, startLine: Int, endLine: Int, quote: String) {
        self.snapshotID = snapshotID; self.path = path; self.startLine = startLine; self.endLine = endLine; self.quote = quote
    }
}
public struct ComparisonClaim: Codable, Sendable, Identifiable {
    public let id: String
    public let kind: ComparisonClaimKind
    public let text: String
    public let citations: [ComparisonCitation]
}
public struct ComparisonResponse: Sendable {
    public let raw: Data
    public let inputID: String
    public let outcome: ComparisonOutcome
    public let summary: String
    public let claims: [ComparisonClaim]
    public let unknowns: [String]
    public var responseHash: String { ComparisonDigest.hash(raw) }
}

/// A complete final response only. Invalid input is preserved by the caller, never repaired or re-requested.
public enum ComparisonResponseParser {
    public static func parse(_ raw: Data, input: ComparisonInput) throws -> ComparisonResponse {
        guard raw.count <= 1_048_576, String(data: raw, encoding: .utf8) != nil else { throw responseFailure("응답의 UTF-8 또는 출력 크기 한도가 유효하지 않습니다.") }
        var scanner = ComparisonJSONKeys(raw)
        try scanner.validate()
        let object = try JSONSerialization.jsonObject(with: raw)
        let root = try dictionary(object, keys: ["schema_version", "input_id", "outcome", "summary", "claims", "unknowns"])
        guard try integer(root["schema_version"]) == 1, let inputID = root["input_id"] as? String,
              Data(inputID.utf8) == Data(input.inputID.utf8),
              let outcomeName = root["outcome"] as? String, let outcome = ComparisonOutcome(rawValue: outcomeName),
              let claimObjects = root["claims"] as? [Any], claimObjects.count <= 32,
              let unknownObjects = root["unknowns"] as? [Any], unknownObjects.count <= 32 else {
            throw responseFailure("응답의 버전·입력ID·결론·개수를 확인하지 못했습니다.")
        }
        let summary = try text(root["summary"])
        let unknowns = try unknownObjects.map { try text($0) }
        var ids = Set<String>(), citationCount = 0
        let claims = try claimObjects.map { value -> ComparisonClaim in
            let object = try dictionary(value, keys: ["id", "kind", "text", "citations"])
            guard let id = object["id"] as? String, validClaimID(id), ids.insert(id).inserted,
                  let kindName = object["kind"] as? String, let kind = ComparisonClaimKind(rawValue: kindName),
                  let citationObjects = object["citations"] as? [Any], citationObjects.count <= 64 else {
                throw responseFailure("주장의 ID·종류·인용 목록이 유효하지 않습니다.")
            }
            citationCount += citationObjects.count
            guard citationCount <= 64 else { throw responseFailure("인용은 후보당 64개까지 허용합니다.") }
            let citations = try citationObjects.map { value -> ComparisonCitation in
                let citation = try dictionary(value, keys: ["snapshot_id", "path", "start_line", "end_line", "quote"])
                guard let snapshotID = citation["snapshot_id"] as? String, snapshotID.utf8.count <= 128,
                      let path = citation["path"] as? String, path.utf8.count <= 4_096 else { throw responseFailure("인용 위치의 타입 또는 길이가 유효하지 않습니다.") }
                return ComparisonCitation(snapshotID: snapshotID, path: path, startLine: try integer(citation["start_line"]),
                                          endLine: try integer(citation["end_line"]), quote: try text(citation["quote"]))
            }
            return ComparisonClaim(id: id, kind: kind, text: try text(object["text"]), citations: citations)
        }
        guard (outcome == .findings) == !claims.isEmpty else { throw responseFailure("findings에는 주장이 필요하고 no_findings/abstain에는 주장이 없어야 합니다.") }
        // Whitespace in the raw response does not consume the derived document's separate budget.
        guard try JSONSerialization.data(withJSONObject: root, options: [.sortedKeys]).count <= 128 * 1_024 else {
            throw responseFailure("파생 응답 문서가 128 KiB 한도를 넘습니다.")
        }
        return ComparisonResponse(raw: raw, inputID: inputID, outcome: outcome, summary: summary, claims: claims, unknowns: unknowns)
    }
    private static func dictionary(_ value: Any, keys: Set<String>) throws -> [String: Any] {
        guard let object = value as? [String: Any], Set(object.keys.map { Data($0.utf8) }) == Set(keys.map { Data($0.utf8) }) else {
            throw responseFailure("응답 필드가 누락되었거나 알 수 없는 필드가 있습니다.")
        }
        return object
    }
    private static func text(_ value: Any?) throws -> String {
        guard let value = value as? String, value.utf8.count <= 4_096 else { throw responseFailure("응답 문자열은 UTF-8 4 KiB 이하여야 합니다.") }
        return value
    }
    private static func integer(_ value: Any?) throws -> Int {
        guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID(),
              number.compare(NSNumber(value: number.intValue)) == .orderedSame else { throw responseFailure("줄 번호와 schema version은 정수여야 합니다.") }
        return number.intValue
    }
    private static func validClaimID(_ value: String) -> Bool {
        let bytes = Array(value.utf8)
        return (2...4).contains(bytes.count) && bytes[0] == 99 && (49...57).contains(bytes[1])
            && bytes.dropFirst(2).allSatisfy { (48...57).contains($0) }
    }
}

private func responseFailure(_ message: String) -> AgentRuntimeError { .message(message) }

/// Foundation validates JSON grammar; this bounded structural pass also rejects duplicate decoded keys.
/// JSONSerialization alone would discard that evidence by keeping just one duplicate value.
private struct ComparisonJSONKeys {
    let bytes: [UInt8]
    var index = 0
    init(_ raw: Data) { bytes = Array(raw) }
    mutating func validate() throws {
        whitespace()
        guard peek == 123 else { throw responseFailure("응답은 단일 JSON object여야 합니다.") }
        try value(depth: 0)
        whitespace()
        guard index == bytes.count else { throw responseFailure("JSON 앞뒤 설명 또는 여러 응답은 허용하지 않습니다.") }
    }
    private var peek: UInt8? { index < bytes.count ? bytes[index] : nil }
    private mutating func whitespace() { while let byte = peek, [9, 10, 13, 32].contains(byte) { index += 1 } }
    private mutating func consume(_ byte: UInt8) throws {
        whitespace()
        guard peek == byte else { throw responseFailure("JSON 구조가 올바르지 않습니다.") }
        index += 1
    }
    private mutating func string() throws -> String {
        whitespace()
        let start = index
        guard peek == 34 else { throw responseFailure("JSON key는 문자열이어야 합니다.") }
        index += 1
        while let byte = peek {
            index += 1
            if byte == 34 { return try JSONDecoder().decode(String.self, from: Data(bytes[start..<index])) }
            if byte == 92 {
                guard index < bytes.count else { break }
                index += 1
            }
        }
        throw responseFailure("JSON 문자열이 끝나지 않았습니다.")
    }
    private mutating func value(depth: Int) throws {
        guard depth <= 12 else { throw responseFailure("응답 JSON 중첩 한도를 초과했습니다.") }
        whitespace()
        switch peek {
        case 123:
            index += 1; whitespace()
            var keys = Set<Data>()
            if peek == 125 { index += 1; return }
            while true {
                let key = try string()
                guard keys.insert(Data(key.utf8)).inserted else { throw responseFailure("중복 JSON key를 거절했습니다.") }
                try consume(58); try value(depth: depth + 1); whitespace()
                if peek == 125 { index += 1; return }
                try consume(44)
            }
        case 91:
            index += 1; whitespace()
            if peek == 93 { index += 1; return }
            while true {
                try value(depth: depth + 1); whitespace()
                if peek == 93 { index += 1; return }
                try consume(44)
            }
        case 34: _ = try string()
        case .some:
            let start = index
            while let byte = peek, ![9, 10, 13, 32, 44, 93, 125].contains(byte) { index += 1 }
            guard index > start else { throw responseFailure("JSON 값이 없습니다.") }
        case nil: throw responseFailure("JSON 응답이 끝나지 않았습니다.")
        }
    }
}
