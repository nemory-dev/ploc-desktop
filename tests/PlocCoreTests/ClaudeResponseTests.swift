import Foundation
import Testing
@testable import PlocCore

@Test func claudeResponseReadsOnlyNewOwnAssistantTextAndRejectsChangedLog() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let file = root.appendingPathComponent("session.jsonl")
    let sessionID = UUID().uuidString
    func line(_ role: String, _ text: String) throws -> Data {
        var data = try JSONSerialization.data(withJSONObject: ["type": role, "sessionId": sessionID, "message": ["role": role, "content": [["type": "text", "text": text]]]])
        data.append(10); return data
    }
    try line("assistant", "old response").write(to: file)
    let cursor = try ClaudeResponseReader.cursor(file: file, sessionID: sessionID)
    let handle = try FileHandle(forWritingTo: file); try handle.seekToEnd()
    try handle.write(contentsOf: line("user", "tool/quoted output"))
    try handle.write(contentsOf: line("assistant", "new response")); try handle.close()
    #expect(try ClaudeResponseReader.read(cursor) == "new response")
    try Data().write(to: file)
    #expect(throws: Error.self) { try ClaudeResponseReader.read(cursor) }
}

@Test func claudeResponseFailsClosedOnSymlinkPartialAndForeignSession() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let file = root.appendingPathComponent("session.jsonl")
    let id = UUID().uuidString
    let cursor = try ClaudeResponseReader.cursor(file: file, sessionID: id)
    try Data("{partial".utf8).write(to: file)
    #expect(throws: Error.self) { try ClaudeResponseReader.read(cursor) }
    try Data("{\"type\":\"assistant\",\"sessionId\":\"foreign\",\"message\":{\"role\":\"assistant\",\"content\":\"wrong\"}}\n".utf8).write(to: file)
    #expect(throws: Error.self) { try ClaudeResponseReader.read(cursor) }
    let link = root.appendingPathComponent("link.jsonl")
    try FileManager.default.createSymbolicLink(at: link, withDestinationURL: file)
    #expect(throws: Error.self) { try ClaudeResponseReader.cursor(file: link, sessionID: id) }
}

@Test func claudeResponseDoesNotKeepOlderTextAfterAnUnfinishedToolRequest() throws {
    let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".jsonl")
    defer { try? FileManager.default.removeItem(at: file) }
    let id = UUID().uuidString
    let cursor = try ClaudeResponseReader.cursor(file: file, sessionID: id)
    let rows: [[String: Any]] = [
        ["type": "assistant", "sessionId": id, "message": ["role": "assistant", "content": "old text"]],
        ["type": "assistant", "sessionId": id, "message": ["role": "assistant", "content": [["type": "tool_use", "name": "Read"]]]]
    ]
    var data = Data()
    for row in rows { data.append(try JSONSerialization.data(withJSONObject: row)); data.append(10) }
    try data.write(to: file)
    #expect(try ClaudeResponseReader.read(cursor).isEmpty)
}
