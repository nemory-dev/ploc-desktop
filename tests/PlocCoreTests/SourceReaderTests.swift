import Foundation
import Testing
@testable import PlocCore

private let sourceDetectionCodex = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    .deletingLastPathComponent().appendingPathComponent("fixtures/paginated.jsonl")

@Test func sourceDetectionKeepsCodexVersionRejectionAndRefusesUnrelatedJSON() throws {
    let raw = try Data(contentsOf: sourceDetectionCodex)
    #expect(try SourceReader.parse(raw).sourceKind == .codex)
    let future = Data(String(decoding: raw, as: UTF8.self).replacingOccurrences(of: "0.158.0-alpha.2", with: "future").utf8)
    #expect(throws: PlocError.unsupportedVersion) { try SourceReader.parse(future) }
    for text in ["", "{}\n", "{\"token\":\"synthetic\"}\n", "{\"type\":\"credential\",\"sessionId\":\"01990000-0000-7000-8000-000000000020\"}\n"] {
        #expect(throws: PlocError.invalidMetadata) { try SourceReader.parse(Data(text.utf8)) }
    }
    #expect(throws: PlocError.unsupportedDatabase) { try SourceReader.parse(raw, adapterVersion: "future-adapter") }
}

@Test func sourceDetectionPreservesMalformedLeadingClaudeRowsAndIncompleteTail() throws {
    let line = """
    {"type":"user","uuid":"01990000-0000-7000-8000-000000000101","sessionId":"01990000-0000-7000-8000-000000000020","parentUuid":null,"message":{"role":"user","content":"합성 요청"}}
    """
    let raw = Data(("{bad}\n" + line + "\n{incomplete").utf8)
    let parsed = try SourceReader.parse(raw)
    #expect(parsed.sourceKind == .claudeCode)
    #expect(parsed.counts.rawRecords == 3)
    #expect(parsed.counts.errors == 1)
    #expect(parsed.counts.incomplete == 1)
    #expect(parsed.events.first?.locator.line == 2)
    #expect(parsed.events.first?.occurredAtMS == nil)
    #expect(parsed.limitations.contains("timestamp_missing"))
}

@Test func sessionIDAndUserTypeAloneDoNotIdentifyTranscript() throws {
    for raw in [
        "{\"type\":\"user\",\"sessionId\":\"01990000-0000-7000-8000-000000000020\",\"token\":\"synthetic\"}\n",
        "{\"type\":\"progress\",\"sessionId\":\"01990000-0000-7000-8000-000000000020\",\"data\":{}}\n"
    ] {
        #expect(throws: PlocError.invalidMetadata) { try SourceReader.parse(Data(raw.utf8)) }
    }
}
