import Foundation
import Testing
@testable import PlocCore

struct ComparisonCitationTests {
    @Test func exactWholeLinesMatchWithoutNewlineUnicodeOrWhitespaceNormalization() {
        for (body, start, end, quote) in [("한글\r\nsecond\nlast", 1, 2, "한글\r\nsecond"), ("a\n", 1, 1, "a"),
                                          ("a\r\n", 1, 1, "a"), ("a\n\n", 2, 2, ""), ("last", 1, 1, "last"), ("\n", 1, 1, "")] {
            let input = comparisonTestInput(bytes: Data(body.utf8))
            let citation = cite(input, start: start, end: end, quote: quote)
            let check = ComparisonCitationValidator.validate(citation, input: input)
            #expect(check.status == .matched)
            #expect(check.actual == Data(quote.utf8))
            #expect(check.location != nil)
        }
        let input = comparisonTestInput(bytes: Data("é  end\r\nnext\n".utf8))
        for quote in ["e\u{301}  end", "é end", "é  end\r\n", "é  …", "end"] {
            let result = ComparisonCitationValidator.validate(cite(input, end: 1, quote: quote), input: input)
            #expect(result.status == .mismatched)
            #expect(result.reason == .quote)
            #expect(result.location != nil) // A wrong quote does not erase a valid anchor.
        }
    }

    @Test func unsafeMissingAndNonExactPathsNeverOpenLiveFiles() {
        let input = comparisonTestInput(path: "é.swift")
        for path in ["../sentinel", "/tmp/sentinel", "file:///tmp/sentinel", "https://example.invalid", "a%2Fb", "missing", "e\u{301}.swift"] {
            let result = ComparisonCitationValidator.validate(cite(input, path: path), input: input)
            #expect(result.status == .mismatched)
            #expect(result.reason == .path)
            #expect(result.actual == nil)
            #expect(result.location == nil)
        }
    }

    @Test func snapshotRangeAndCorruptionHaveDistinctStatusesAndNoLocation() {
        let input = comparisonTestInput()
        for (start, end) in [(0, 1), (2, 1), (1, 4), (Int.max, Int.max), (-1, 2)] {
            let result = ComparisonCitationValidator.validate(cite(input, start: start, end: end), input: input)
            #expect(result.status == .mismatched)
            #expect(result.reason == .range)
            #expect(result.location == nil)
        }
        let other = cite(input, snapshot: String(repeating: "f", count: 64))
        #expect(ComparisonCitationValidator.validate(other, input: input).reason == .snapshot)
        let empty = comparisonTestInput(bytes: Data())
        #expect(ComparisonCitationValidator.validate(cite(empty, end: 1, quote: ""), input: empty).reason == .range)
        for state in [ComparisonInputState.corrupt, .missing] {
            let check = ComparisonCitationValidator.validate(cite(input), input: input, inputState: state)
            #expect(check.status == .unverifiable)
            #expect(check.reason == .inputUnavailable)
            #expect(check.actual == nil)
            #expect(check.location == nil)
        }
    }

    @Test func oppositeClaimsAtSameLocationRemainSeparateIncludingMismatchedQuote() throws {
        let input = comparisonTestInput()
        let codex = try ComparisonResponseParser.parse(comparisonTestResponse(input), input: input)
        var wrongQuote = comparisonTestCitationObject(input); wrongQuote["quote"] = "opposite quote"
        let claude = try ComparisonResponseParser.parse(comparisonTestResponse(input, claims: [comparisonTestClaim(input, text: "재실행 위험이 없다", citations: [wrongQuote])]), input: input)
        let rows = ComparisonAlignment.rows(codex: codex, claude: claude, input: input)
        #expect(rows.count == 1)
        #expect(rows[0].location?.start == 1)
        #expect(rows.flatMap(\.claims).count == 2)
        #expect(rows[0].claims.map(\.slot) == [.claude, .codex])
        #expect(rows[0].claims[0].citations[0].status == .mismatched)
        #expect(rows[0].claims[1].citations[0].status == .matched)
        #expect(rows[0].claims[0].claim.text != rows[0].claims[1].claim.text)
    }

    @Test func firstValidLocationAnchorsOnceAndUnanchoredClaimsArePreserved() throws {
        let input = comparisonTestInput()
        var invalid = comparisonTestCitationObject(input); invalid["path"] = "missing"
        var later = comparisonTestCitationObject(input); later["start_line"] = 3; later["end_line"] = 3; later["quote"] = "last"
        let claims = [comparisonTestClaim(input, id: "c3", citations: []), comparisonTestClaim(input, id: "c2", citations: [invalid, later, comparisonTestCitationObject(input)]), comparisonTestClaim(input, id: "c1")]
        let response = try ComparisonResponseParser.parse(comparisonTestResponse(input, claims: claims), input: input)
        let rows = ComparisonAlignment.rows(codex: response, claude: nil, input: input)
        #expect(rows.map { $0.location?.start } == [1, 3, nil])
        #expect(rows.flatMap(\.claims).map { $0.claim.id } == ["c1", "c2", "c3"])
        #expect(response.claims.map(\.id) == ["c3", "c2", "c1"])
        #expect(ComparisonAlignment.rows(codex: nil, claude: nil, input: input).isEmpty)
    }

    private func cite(_ input: ComparisonInput, path: String? = nil, start: Int = 1, end: Int = 2, quote: String = "한글\r\nsecond", snapshot: String? = nil) -> ComparisonCitation {
        .init(snapshotID: snapshot ?? input.snapshotID, path: path ?? input.files[0].path, startLine: start, endLine: end, quote: quote)
    }
}
