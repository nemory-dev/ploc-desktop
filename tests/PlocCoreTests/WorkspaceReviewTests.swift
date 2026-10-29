import Foundation
import Testing
@testable import PlocCore

@Test func boundedCommandPreservesArgumentsLimitsOutputAndTimesOut() async throws {
    let cwd = FileManager.default.temporaryDirectory
    let value = try await BoundedCommand.run(executable: URL(fileURLWithPath: "/usr/bin/printf"),
                                            arguments: ["%s", "$(false);한글"], directory: cwd)
    #expect(value.stdout == "$(false);한글")
    let capped = try await BoundedCommand.run(executable: URL(fileURLWithPath: "/usr/bin/printf"),
                                             arguments: ["abcdef"], directory: cwd, limit: 3)
    #expect(capped.stdout == "abc")
    #expect(capped.truncated)
    await #expect(throws: Error.self) {
        try await BoundedCommand.run(executable: URL(fileURLWithPath: "/bin/sleep"),
                                     arguments: ["10"], directory: cwd, timeout: 0.05)
    }
}

@Test func gitReviewPreservesExistingChangesAndReportsCurrentWithoutMutation() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    func git(_ args: [String]) async throws {
        let result = try await BoundedCommand.run(executable: URL(fileURLWithPath: "/usr/bin/git"), arguments: args, directory: root)
        #expect(result.exitCode == 0)
    }
    try await git(["init", "-q"])
    let file = root.appendingPathComponent("source.txt")
    try Data("original\n".utf8).write(to: file)
    try await git(["add", "source.txt"])
    try await git(["-c", "user.name=M1", "-c", "user.email=m1@example.invalid", "-c", "core.hooksPath=/dev/null", "commit", "-qm", "initial"])
    try Data("user change\n".utf8).write(to: file)
    let before = try await WorkspaceReview.capture(directory: root)
    #expect(before.diff.contains("+user change"))
    try Data("agent change\n".utf8).write(to: file)
    try Data("new\n".utf8).write(to: root.appendingPathComponent("new.txt"))
    let after = try await WorkspaceReview.capture(directory: root)
    #expect(after.diff.contains("+agent change"))
    #expect(after.status.contains("new.txt"))
    #expect(after.diff.contains("새 파일: new.txt"))
    #expect(after.diff.contains("new\n"))
    #expect(before.revision == after.revision)
    #expect(String(data: try Data(contentsOf: file), encoding: .utf8) == "agent change\n")
}

@Test func gitReviewDoesNotFollowUntrackedSymlinksOutsideProject() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    _ = try await BoundedCommand.run(executable: URL(fileURLWithPath: "/usr/bin/git"), arguments: ["init", "-q"], directory: root)
    let outside = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: outside) }
    try Data("MUST_NOT_READ_OUTSIDE".utf8).write(to: outside)
    try FileManager.default.createSymbolicLink(at: root.appendingPathComponent("external.txt"), withDestinationURL: outside)
    let review = try await WorkspaceReview.capture(directory: root)
    #expect(!review.diff.contains("MUST_NOT_READ_OUTSIDE"))
}

@Test func gitReviewFingerprintChangesWhenUntrackedSymlinkTargetChangesWithoutReadingTarget() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    _ = try await BoundedCommand.run(executable: URL(fileURLWithPath: "/usr/bin/git"), arguments: ["init", "-q"], directory: root)
    let link = root.appendingPathComponent("link")
    try FileManager.default.createSymbolicLink(atPath: link.path, withDestinationPath: "/unread-first-target")
    let before = try await WorkspaceReview.capture(directory: root)
    try FileManager.default.removeItem(at: link)
    try FileManager.default.createSymbolicLink(atPath: link.path, withDestinationPath: "/unread-second-target")
    let after = try await WorkspaceReview.capture(directory: root)
    #expect(before.status == after.status)
    #expect(before.fingerprint != after.fingerprint)
    #expect(!after.diff.contains("/unread-second-target"))
}
