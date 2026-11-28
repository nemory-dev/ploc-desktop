import Foundation
import Testing
@testable import PlocCore

struct ComparisonResponseTests {
    @Test func preservesExactFinalBytesAndOriginalClaimOrder() throws {
        let input = comparisonTestInput()
        let bytes = try comparisonTestResponse(input, claims: [comparisonTestClaim(input, id: "c2"), comparisonTestClaim(input, id: "c1")])
        let raw = Data(" \n".utf8) + bytes + Data("\r\n".utf8)
        let response = try ComparisonResponseParser.parse(raw, input: input)
        #expect(response.raw == raw)
        #expect(response.responseHash == ComparisonDigest.hash(raw))
        #expect(response.claims.map(\.id) == ["c2", "c1"])
        #expect(response.claims[0].kind == .inference)
        #expect(response.claims[0].citations[0].quote == "한글\r\nsecond")
        #expect(response.unknowns == ["선택 범위 밖 호출자"])
    }

    @Test func acceptsNoFindingsAndAbstentionAsConclusionsRatherThanTransportFailures() throws {
        let input = comparisonTestInput()
        for outcome in ["no_findings", "abstain"] {
            let parsed = try ComparisonResponseParser.parse(comparisonTestResponse(input, outcome: outcome, claims: []), input: input)
            #expect(parsed.outcome.rawValue == outcome)
            #expect(parsed.claims.isEmpty)
        }
        let noEvidence = try ComparisonResponseParser.parse(comparisonTestResponse(input, claims: [comparisonTestClaim(input, citations: [])]), input: input)
        #expect(noEvidence.claims[0].citations.isEmpty)
    }

    @Test func refusesFencesPrefixSuffixMultipleObjectsDuplicateKeysAndInvalidUTF8() throws {
        let input = comparisonTestInput(), raw = try comparisonTestResponse(input)
        let text = String(decoding: raw, as: UTF8.self)
        let duplicateRoot = text.replacingOccurrences(of: "\"schema_version\":1", with: "\"schema_version\":1,\"schema_version\":1")
        let duplicateEscaped = text.replacingOccurrences(of: "\"schema_version\":1", with: "\"schema_version\":1,\"schema_ve\\u0072sion\":1")
        let duplicateNested = text.replacingOccurrences(of: "\"start_line\":1", with: "\"start_line\":1,\"start_line\":2")
        for invalid in [Data("```json\n\(text)\n```".utf8), Data("answer: \(text)".utf8), raw + Data(" explanation".utf8), raw + raw,
                        Data(duplicateRoot.utf8), Data(duplicateEscaped.utf8), Data(duplicateNested.utf8),
                        Data("[]".utf8), Data("null".utf8), Data([0xff]), Data("{\"a\":\"\\uD800\"}".utf8),
                        raw + Data([0]), Data("\u{feff}".utf8) + raw] {
            #expect(throws: (any Error).self) { try ComparisonResponseParser.parse(invalid, input: input) }
        }
    }

    @Test func validatesExactFieldSetsTypesIdentityAndOutcomeRelations() throws {
        let input = comparisonTestInput()
        let valid = try JSONSerialization.jsonObject(with: comparisonTestResponse(input)) as! [String: Any]
        var variants: [[String: Any]] = []
        for (key, value) in [("schema_version", 2 as Any), ("schema_version", true as Any), ("schema_version", "1" as Any),
                             ("input_id", String(repeating: "f", count: 64) as Any), ("summary", 42 as Any),
                             ("claims", "wrong" as Any), ("unknowns", [1] as Any), ("unexpected", "field" as Any)] {
            var copy = valid; copy[key] = value; variants.append(copy)
        }
        for key in valid.keys { var copy = valid; copy.removeValue(forKey: key); variants.append(copy) }
        for outcome in ["no_findings", "abstain", "unknown"] { var copy = valid; copy["outcome"] = outcome; variants.append(copy) }
        var empty = valid; empty["claims"] = []; variants.append(empty)
        for id in ["c0", "c01", "c1000", "other", "c1\n"] {
            var copy = valid; copy["claims"] = [comparisonTestClaim(input, id: id)]; variants.append(copy)
        }
        var duplicate = valid; duplicate["claims"] = [comparisonTestClaim(input), comparisonTestClaim(input)]; variants.append(duplicate)
        for key in ["kind", "text", "citations", "id"] {
            var claim = comparisonTestClaim(input); claim.removeValue(forKey: key)
            var copy = valid; copy["claims"] = [claim]; variants.append(copy)
        }
        for changes in [["kind": "bug"], ["truth": "verified"], ["text": 2], ["citations": "bad"]] as [[String: Any]] {
            var claim = comparisonTestClaim(input); claim.merge(changes) { _, new in new }
            var copy = valid; copy["claims"] = [claim]; variants.append(copy)
        }
        for changes in [["start_line": true], ["start_line": 1.5], ["end_line": "2"], ["quote": NSNull()], ["verified": true]] as [[String: Any]] {
            var citation = comparisonTestCitationObject(input); citation.merge(changes) { _, new in new }
            var copy = valid; copy["claims"] = [comparisonTestClaim(input, citations: [citation])]; variants.append(copy)
        }
        for variant in variants {
            #expect(throws: (any Error).self) { try ComparisonResponseParser.parse(JSONSerialization.data(withJSONObject: variant), input: input) }
        }
    }

    @Test func enforcesAllOutputBudgetsBeforeCreatingClaims() throws {
        let input = comparisonTestInput()
        let manyClaims = (1...33).map { comparisonTestClaim(input, id: "c\($0)") }
        let manyCitations = [comparisonTestClaim(input, citations: Array(repeating: comparisonTestCitationObject(input), count: 65))]
        let longText = [comparisonTestClaim(input, text: String(repeating: "가", count: 1_366))]
        var longQuote = comparisonTestCitationObject(input); longQuote["quote"] = String(repeating: "x", count: 4_097)
        for claims in [manyClaims, manyCitations, longText, [comparisonTestClaim(input, citations: [longQuote])]] {
            #expect(throws: (any Error).self) { try ComparisonResponseParser.parse(comparisonTestResponse(input, claims: claims), input: input) }
        }
        var object = try JSONSerialization.jsonObject(with: comparisonTestResponse(input)) as! [String: Any]
        for (key, value) in [("summary", String(repeating: "x", count: 4_097) as Any), ("unknowns", Array(repeating: "unknown", count: 33) as Any),
                             ("unknowns", [String(repeating: "x", count: 4_097)] as Any)] {
            object[key] = value
            #expect(throws: (any Error).self) { try ComparisonResponseParser.parse(JSONSerialization.data(withJSONObject: object), input: input) }
            object = try JSONSerialization.jsonObject(with: comparisonTestResponse(input)) as! [String: Any]
        }
        let overRaw = Data(repeating: 32, count: 1_048_577)
        #expect(throws: (any Error).self) { try ComparisonResponseParser.parse(overRaw, input: input) }
        let derivedOverBudget = try comparisonTestResponse(input, claims: (1...32).map {
            comparisonTestClaim(input, id: "c\($0)", text: String(repeating: "x", count: 4_096))
        })
        #expect(throws: (any Error).self) { try ComparisonResponseParser.parse(derivedOverBudget, input: input) }
    }
}

func comparisonTestInput(bytes: Data = Data("한글\r\nsecond\nlast".utf8), path: String = "src/한글.swift") -> ComparisonInput {
    .init(commitOID: String(repeating: "a", count: 40), files: [.init(path: path, mode: "100644", blobOID: String(repeating: "b", count: 40), bytes: bytes)],
          question: "중복 실행?", criteria: "인용", sourceRoot: "/synthetic/never-read-live")
}
func comparisonTestCitationObject(_ input: ComparisonInput) -> [String: Any] {
    ["snapshot_id": input.snapshotID, "path": input.files[0].path, "start_line": 1, "end_line": 2, "quote": "한글\r\nsecond"]
}
func comparisonTestClaim(_ input: ComparisonInput, id: String = "c1", text: String = "재실행 위험이 있다", citations: [[String: Any]]? = nil) -> [String: Any] {
    ["id": id, "kind": "inference", "text": text, "citations": citations ?? [comparisonTestCitationObject(input)]]
}
func comparisonTestResponse(_ input: ComparisonInput, outcome: String = "findings", claims: [[String: Any]]? = nil) throws -> Data {
    try JSONSerialization.data(withJSONObject: ["schema_version": 1, "input_id": input.inputID, "outcome": outcome,
        "summary": "모델의 검토 의견", "claims": claims ?? [comparisonTestClaim(input)], "unknowns": ["선택 범위 밖 호출자"]], options: [.sortedKeys])
}
