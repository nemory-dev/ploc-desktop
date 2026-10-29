import Foundation
import Testing
@testable import PlocCore

@Test func ordinaryTestsRejectUnapprovedCLIResolutionAndCommandLaunch() async throws {
    #expect(CommandExecutionPolicy.isTesting)
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let executable = root.appendingPathComponent("codex")
    let marker = root.appendingPathComponent("launched")
    try Data("#!/bin/sh\n/usr/bin/touch launched\n".utf8).write(to: executable)
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: executable.path)
    // Only a synthetic executable is reachable, including before the guard exists.
    #expect(throws: Error.self) {
        try CLIConfiguration.executable(.codex, environment: ["PATH": root.path, "HOME": root.path])
    }
    #expect(throws: Error.self) { try CLIConfiguration.executable(.codex, override: executable.path) }
    await #expect(throws: Error.self) {
        try await BoundedCommand.run(executable: executable, arguments: ["auth", "status"], directory: root)
    }
    #expect(!FileManager.default.fileExists(atPath: marker.path))
}

@Test func fixturePermissionIsScopedAndSandboxCannotHideUnapprovedTarget() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let fixture = root.appendingPathComponent("fixture")
    let other = root.appendingPathComponent("other")
    for file in [fixture, other] {
        try Data("#!/bin/sh\nprintf FIXTURE_ONLY\n".utf8).write(to: file)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: file.path)
    }
    let alias = root.appendingPathComponent("alias")
    try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: other)
    try await CommandExecutionPolicy.$allowedTestExecutables.withValue([RuntimePath.canonical(fixture)]) {
        #expect(try CLIConfiguration.executable(.claude, override: fixture.path) == fixture)
        let result = try await BoundedCommand.run(executable: fixture, arguments: [], directory: root)
        #expect(result.stdout == "FIXTURE_ONLY")
        // A global live opt-in must not grant permission; only a live test's task-local scope can.
        #expect(throws: Error.self) {
            try CLIConfiguration.executable(.codex, override: other.path, environment: ["PLOC_M1_LIVE": "1"])
        }
        #expect(throws: Error.self) { try CommandExecutionPolicy.validateCLI(alias) }
        await #expect(throws: Error.self) {
            try await BoundedCommand.run(executable: URL(fileURLWithPath: "/usr/bin/sandbox-exec"),
                                         arguments: ["-p", "(version 1)(allow default)", other.path], directory: root)
        }
        await Task.detached {
            #expect(throws: Error.self) { try CommandExecutionPolicy.validateCLI(fixture) }
        }.value
    }
    #expect(throws: Error.self) { try CommandExecutionPolicy.validateCLI(fixture) }
}
