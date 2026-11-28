import Foundation

public enum ComparisonCitationStatus: String, Codable, Sendable { case matched, mismatched, unverifiable }
public enum ComparisonCitationReason: String, Codable, Sendable { case snapshot, path, range, quote, inputUnavailable }
public struct ComparisonLocation: Codable, Hashable, Sendable {
    public let path: String
    public let start: Int
    public let end: Int
    // Swift String equality normalizes Unicode; these locations require exact Git path bytes.
    public static func == (lhs: Self, rhs: Self) -> Bool {
        Data(lhs.path.utf8) == Data(rhs.path.utf8) && lhs.start == rhs.start && lhs.end == rhs.end
    }
    public func hash(into hasher: inout Hasher) { hasher.combine(Data(path.utf8)); hasher.combine(start); hasher.combine(end) }
}
public struct ComparisonCitationCheck: Codable, Sendable {
    public let citation: ComparisonCitation
    public let status: ComparisonCitationStatus
    public let reason: ComparisonCitationReason?
    public let actual: Data?
    public let location: ComparisonLocation?
}

/// Compares immutable in-memory snapshot bytes only. Never opens a citation's path or URL.
public enum ComparisonCitationValidator {
    public static func validate(_ citation: ComparisonCitation, input: ComparisonInput,
                                inputState: ComparisonInputState = .ready) -> ComparisonCitationCheck {
        func failure(_ reason: ComparisonCitationReason, unverifiable: Bool = false) -> ComparisonCitationCheck {
            .init(citation: citation, status: unverifiable ? .unverifiable : .mismatched, reason: reason, actual: nil, location: nil)
        }
        guard inputState == .ready else { return failure(.inputUnavailable, unverifiable: true) }
        guard Data(citation.snapshotID.utf8) == Data(input.snapshotID.utf8) else { return failure(.snapshot) }
        guard (try? ComparisonPathPolicy.validate([citation.path])) != nil,
              let file = input.files.first(where: { Data($0.path.utf8) == Data(citation.path.utf8) }) else { return failure(.path) }
        guard let actual = ComparisonLineIndex(bytes: file.bytes).excerpt(start: citation.startLine, end: citation.endLine) else { return failure(.range) }
        let matched = actual == Data(citation.quote.utf8)
        return .init(citation: citation, status: matched ? .matched : .mismatched, reason: matched ? nil : .quote, actual: actual,
                     location: .init(path: file.path, start: citation.startLine, end: citation.endLine))
    }
}

public struct ComparisonAlignedClaim: Sendable {
    public let slot: ComparisonSlot
    public let claim: ComparisonClaim
    public let citations: [ComparisonCitationCheck]
}
public struct ComparisonAlignmentRow: Sendable {
    public let location: ComparisonLocation?
    public let claims: [ComparisonAlignedClaim]
}

/// Mechanical location grouping only; opposite claims and repeated statements are never merged.
public enum ComparisonAlignment {
    public static func rows(codex: ComparisonResponse?, claude: ComparisonResponse?, input: ComparisonInput,
                            inputState: ComparisonInputState = .ready) -> [ComparisonAlignmentRow] {
        var values: [(ComparisonLocation?, ComparisonAlignedClaim)] = []
        for (slot, response) in [(ComparisonSlot.codex, codex), (.claude, claude)] {
            guard let response else { continue }
            for claim in response.claims {
                let checks = claim.citations.map { ComparisonCitationValidator.validate($0, input: input, inputState: inputState) }
                values.append((checks.compactMap(\.location).first, .init(slot: slot, claim: claim, citations: checks)))
            }
        }
        values.sort { lhs, rhs in
            switch (lhs.0, rhs.0) {
            case (.some(let a), .some(let b)):
                if Data(a.path.utf8) != Data(b.path.utf8) { return ComparisonDigest.pathPrecedes(a.path, b.path) }
                if a.start != b.start { return a.start < b.start }
                if a.end != b.end { return a.end < b.end }
            case (.some, .none): return true
            case (.none, .some): return false
            case (.none, .none): break
            }
            if lhs.1.slot != rhs.1.slot { return ComparisonDigest.pathPrecedes(lhs.1.slot.rawValue, rhs.1.slot.rawValue) }
            return ComparisonDigest.pathPrecedes(lhs.1.claim.id, rhs.1.claim.id)
        }
        var rows: [ComparisonAlignmentRow] = []
        for (location, claim) in values {
            if let last = rows.last, last.location == location {
                rows[rows.count - 1] = .init(location: location, claims: last.claims + [claim])
            } else { rows.append(.init(location: location, claims: [claim])) }
        }
        return rows
    }
}
