import Foundation
import Testing
@testable import PlocCore

@Test func handoffGitExcerptExcludesCredentialFilesButStillDetectsTheirChanges() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    _ = try await BoundedCommand.run(executable: URL(fileURLWithPath: "/usr/bin/git"), arguments: ["init", "-q"], directory: root)
    try Data("private-synthetic-value".utf8).write(to: root.appendingPathComponent(".env"))
    try Data("private-mcp-value".utf8).write(to: root.appendingPathComponent(".mcp.json"))
    try Data("public implementation".utf8).write(to: root.appendingPathComponent("main.swift"))
    let before = try await WorkspaceReview.capture(directory: root)
    #expect(before.handoffDiff?.contains("public implementation") == true)
    #expect(before.handoffDiff?.contains("private-synthetic-value") == false)
    #expect(before.handoffDiff?.contains("private-mcp-value") == false)
    _ = try await BoundedCommand.run(executable: URL(fileURLWithPath: "/usr/bin/git"), arguments: ["add", "--", ".env", ".mcp.json"], directory: root)
    let staged = try await WorkspaceReview.capture(directory: root)
    #expect(staged.handoffDiff?.contains("private-synthetic-value") == false)
    #expect(staged.handoffDiff?.contains("private-mcp-value") == false)
    try Data("different-private-synthetic-value".utf8).write(to: root.appendingPathComponent(".env"))
    let after = try await WorkspaceReview.capture(directory: root)
    #expect(staged.fingerprint != after.fingerprint)
    #expect(after.handoffDiff?.contains("different-private-synthetic-value") == false)
}
