import Darwin
import Foundation
import Security
import Testing
@testable import PlocRuntime

struct RuntimeSigningTests {
    @Test func requirementMatchesOnlyExactIdentifierAndHash() throws {
        let identity = try RuntimeDevelopmentIdentity(executable: URL(fileURLWithPath: "/usr/bin/true"))
        #expect(!identity.cdhash.isEmpty)
        #expect(try identity.matches(URL(fileURLWithPath: "/usr/bin/true")))
        #expect(try !identity.matches(URL(fileURLWithPath: "/usr/bin/false")))
        #expect(throws: (any Error).self) {
            _ = try RuntimeDevelopmentIdentity(executable: URL(fileURLWithPath: "/private/tmp/ploc-no-such-code"))
        }
    }

    @Test func bundlePeerRejectsSymlinkAndWritableComponents() throws {
        let root = URL(fileURLWithPath: "/private/tmp/ploc-signing-\(UUID())")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: root) }
        let child = root.appendingPathComponent("peer")
        try FileManager.default.createSymbolicLink(at: child, withDestinationURL: URL(fileURLWithPath: "/usr/bin/true"))
        #expect(throws: (any Error).self) { try RuntimeDevelopmentIdentity.validateBundlePeer(child, bundle: root) }
        try FileManager.default.removeItem(at: child)
        try Data().write(to: child)
        try FileManager.default.setAttributes([.posixPermissions: 0o666], ofItemAtPath: child.path)
        #expect(throws: (any Error).self) { try RuntimeDevelopmentIdentity.validateBundlePeer(child, bundle: root) }
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: child.path)
        try RuntimeDevelopmentIdentity.validateBundlePeer(child, bundle: root)
        #expect(throws: (any Error).self) {
            try RuntimeDevelopmentIdentity.validateBundlePeer(URL(fileURLWithPath: "/usr/bin/true"), bundle: root)
        }
    }

    @Test func launchEnvironmentExcludesCredentialsAndAmbientPath() throws {
        let source = ["HOME": "/synthetic", "USER": "fixture", "PATH": "/malicious", "LANG": "C",
                      "ANTHROPIC_API_KEY": "synthetic-sentinel", "OPENAI_BASE_URL": "synthetic-sentinel",
                      "CODEX_HOME": "/forbidden", "CLAUDE_CODE_SESSION_ID": "fixture", "SSH_AUTH_SOCK": "/socket"]
        let env = try RuntimeLaunchEnvironment.synthetic(source: source, root: "/private/tmp/fixture", executable: "/usr/bin/true")
        #expect(env["HOME"] == "/synthetic")
        #expect(env["PATH"] == RuntimeLaunchEnvironment.searchPath)
        #expect(env["PLOC_TEST_MODE"] == "1")
        #expect(env["PLOC_TEST_EXECUTABLE"] == "/usr/bin/true")
        for key in ["ANTHROPIC_API_KEY", "OPENAI_BASE_URL", "CODEX_HOME", "CLAUDE_CODE_SESSION_ID", "SSH_AUTH_SOCK"] {
            #expect(env[key] == nil)
        }
        #expect(!RuntimeLaunchEnvironment.canFind("ploc-missing-synthetic-tool", path: "/usr/bin:/bin"))
        #expect(RuntimeLaunchEnvironment.canFind("git", path: "/usr/bin:/bin"))
        #expect(!RuntimeLaunchEnvironment.canFind("../bin/sh", path: "/usr"))
    }

    @Test func explicitToolPathControlsDiscoveryAndChildPath() throws {
        let root = URL(fileURLWithPath: "/private/tmp/ploc-tools-\(UUID())")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: root) }
        let rg = root.appendingPathComponent("rg")
        try Data("synthetic fixture; never executed".utf8).write(to: rg)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: rg.path)
        #expect(RuntimeLaunchEnvironment.toolPath("rg", override: rg.path) == rg.path)
        let env = try RuntimeLaunchEnvironment.synthetic(source: ["PATH": "/ambient", "OPENAI_API_KEY": "excluded"],
            root: root.path, executable: "/usr/bin/true", toolPaths: ["rg": rg.path])
        #expect(env["PATH"] == root.path + ":" + RuntimeLaunchEnvironment.searchPath)
        #expect(env["OPENAI_API_KEY"] == nil)
        #expect(RuntimeLaunchEnvironment.canFind("rg", path: env["PATH"]!))
        try FileManager.default.removeItem(at: rg)
        #expect(RuntimeLaunchEnvironment.toolPath("rg", override: rg.path) == nil)
        #expect(throws: (any Error).self) {
            _ = try RuntimeLaunchEnvironment.synthetic(source: [:], root: root.path,
                executable: "/usr/bin/true", toolPaths: ["rg": rg.path])
        }
    }

    @Test func invalidOverrideNeverFallsBackToAnotherExecutable() {
        for path in ["git", "", "/usr/bin/../bin/git", "/usr/bin", "/usr/bin/true", "/missing/git", "/tmp/a:b/git", "/usr/bin/git\0"] {
            #expect(RuntimeLaunchEnvironment.toolPath("git", override: path) == nil)
        }
        #expect(RuntimeLaunchEnvironment.toolPath("../git") == nil)
        #expect(RuntimeLaunchEnvironment.toolPath("git", path: ":.:relative:/usr/bin") == "/usr/bin/git")
    }

    @Test func toolMustBeRegularExecutableButMayUseAnInstalledSymlink() throws {
        let root = URL(fileURLWithPath: "/private/tmp/ploc-tool-type-\(UUID())")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: root) }
        let rg = root.appendingPathComponent("rg")
        #expect(mkfifo(rg.path, 0o700) == 0)
        #expect(RuntimeLaunchEnvironment.toolPath("rg", override: rg.path) == nil)
        try FileManager.default.removeItem(at: rg)
        let target = root.appendingPathComponent("fixture")
        try Data("synthetic; never executed".utf8).write(to: target)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: target.path)
        try FileManager.default.createSymbolicLink(at: rg, withDestinationURL: target)
        #expect(RuntimeLaunchEnvironment.toolPath("rg", override: rg.path) == rg.path)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: target.path)
        #expect(RuntimeLaunchEnvironment.toolPath("rg", override: rg.path) == nil)
    }
}
