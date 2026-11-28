import Darwin
import Foundation
import Testing
@testable import PlocCore

struct ComparisonInputTests {
    @Test func storedBundleCopyAndReloadVerifyTheOriginalBytesWithoutSourceAccess() async throws {
        let f = try InputRepository(); defer { f.remove() }
        try f.write("ok.swift", Data("let 값 = 1\r\n".utf8)); try f.commit()
        let prepared = try await f.builder.prepare(f.request(["ok.swift"]))
        let destination = f.root.appendingPathComponent("stored-input")
        let copied = try prepared.copy(to: destination)
        try FileManager.default.removeItem(at: f.repository)
        let loaded = try PreparedComparisonInput.load(from: destination)
        #expect(loaded.prompt == prepared.prompt)
        #expect(try loaded.readVerifiedInput().inputID == copied.input.inputID)
        #expect(throws: (any Error).self) { try prepared.copy(to: destination) }
        try Data("damaged".utf8).write(to: destination.appendingPathComponent("common-prompt.utf8"))
        #expect(throws: (any Error).self) { try PreparedComparisonInput.load(from: destination) }
    }
    @Test func committedBytesSurviveDirtyIndexUntrackedAndIgnoredChangesWithoutSourceWrites() async throws {
        let fixture = try InputRepository(); defer { fixture.remove() }
        try fixture.write("한글 name.swift", Data("첫 줄\r\n둘째 줄\n".utf8))
        try fixture.write("AGENTS.md", Data("참고 규칙".utf8))
        try fixture.write(".gitignore", Data("ignored.txt\n".utf8))
        let oid = try fixture.commit()
        let request = fixture.request(["한글 name.swift", "AGENTS.md"], rules: ["AGENTS.md"])
        let original = try await fixture.builder.prepare(request)
        try fixture.write("한글 name.swift", Data("staged".utf8)); try fixture.git(["add", "."])
        try fixture.write("한글 name.swift", Data("dirty".utf8))
        try fixture.write("untracked.txt", Data("not selected".utf8))
        try fixture.write("ignored.txt", Data("not selected either".utf8))
        let before = try fixture.sourceHashes()
        let prepared = try await fixture.builder.prepare(request)
        #expect(try fixture.sourceHashes() == before)
        #expect(prepared.input.commitOID == oid)
        #expect(prepared.input.snapshotID == original.input.snapshotID)
        #expect(prepared.input.inputID == original.input.inputID)
        #expect(prepared.prompt == original.prompt)
        #expect(prepared.input.files.first { $0.path == "한글 name.swift" }?.bytes == Data("첫 줄\r\n둘째 줄\n".utf8))
        #expect(prepared.input.referenceRulePaths == ["AGENTS.md"])
        #expect(try prepared.readVerifiedInput().inputID == prepared.input.inputID)
        #expect(!String(decoding: prepared.prompt, as: UTF8.self).contains(fixture.repository.path))
        let sourceLease = try WorkspaceLease(directory: fixture.repository, lockDirectory: fixture.locks)
        sourceLease.release() // Capture lease must already have been released after publish.
        let newOID = try fixture.commit()
        let next = try await fixture.builder.prepare(request)
        #expect(next.input.commitOID == newOID)
        #expect(next.input.snapshotID != prepared.input.snapshotID)
    }

    @Test func leaseConflictAndInvalidRefCannotPublishAPartialBundle() async throws {
        let f = try InputRepository(); defer { f.remove() }
        try f.write("a.swift", Data("a".utf8)); try f.commit()
        let lease = try WorkspaceLease(directory: f.repository, lockDirectory: f.locks)
        await #expect(throws: (any Error).self) { try await f.builder.prepare(f.request(["a.swift"])) }
        lease.release()
        for ref in ["--help", "HEAD\0bad", "does-not-exist"] {
            await #expect(throws: (any Error).self) { try await f.builder.prepare(f.request(["a.swift"], ref: ref)) }
        }
        #expect(!FileManager.default.fileExists(atPath: f.bundles.path))
    }

    @Test func pathPolicyRejectsUnsafeSensitiveAndCollidingPaths() throws {
        for path in ["", "/tmp/outside", "a//b", "a/./b", "../a", "a/../b", "a\\b", "a\nb", ".git/config",
                     "nested/.env.prod", "credentials.json", "nested/.mcp.json", "a/.ssh/key", ".aws/config",
                     ".claude/settings.local.json", ".codex/config.toml", ".npmrc", "key.pem", "key.p12",
                     "nested/.ENV.prod", "Auth.JSON", ".AWS/config", ".CLAUDE/Settings.local.JSON", "certificate.crt"] {
            #expect(throws: (any Error).self) { try ComparisonPathPolicy.validate([path]) }
        }
        for paths in [["A.swift", "a.swift"], ["é.swift", "e\u{301}.swift"], ["a", "a"]] {
            #expect(throws: (any Error).self) { try ComparisonPathPolicy.validate(paths) }
        }
        try ComparisonPathPolicy.validate(["space 한글.swift", "AGENTS.md"])
    }

    @Test func rejectsUnsupportedBlobsMissingPathsAndAllOrNothingSelection() async throws {
        let f = try InputRepository(); defer { f.remove() }
        try f.write("ok.swift", Data("ok".utf8))
        try f.write("nul", Data([65, 0, 66]))
        try f.write("invalid", Data([0xff, 0xfe]))
        try f.write("large", Data(repeating: 97, count: 16 * 1_024 + 1))
        try f.write("lfs", Data("version https://git-lfs.github.com/spec/v1\noid sha256:abc\nsize 4\n".utf8))
        let sentinel = f.root.appendingPathComponent("sentinel")
        try Data("OUTSIDE_NEVER_INCLUDED".utf8).write(to: sentinel)
        try FileManager.default.createSymbolicLink(atPath: f.repository.appendingPathComponent("link").path, withDestinationPath: sentinel.path)
        try f.commit()
        for path in ["nul", "invalid", "large", "lfs", "link", "missing", ".env"] {
            await #expect(throws: (any Error).self) { try await f.builder.prepare(f.request(["ok.swift", path])) }
        }
        #expect(try Data(contentsOf: sentinel) == Data("OUTSIDE_NEVER_INCLUDED".utf8))
        #expect(!FileManager.default.fileExists(atPath: f.bundles.path))
    }

    @Test func rejectsGitlinkSubmoduleAndExecutableExtensionsWithoutRunningThem() async throws {
        let f = try InputRepository(); defer { f.remove() }
        try f.write("ok", Data("ok".utf8)); let oid = try f.commit()
        try f.git(["update-index", "--add", "--cacheinfo", "160000," + oid + ",module"])
        try f.git(["commit", "-qm", "synthetic gitlink"])
        await #expect(throws: (any Error).self) { try await f.builder.prepare(f.request(["ok"])) }
        let clean = try InputRepository(); defer { clean.remove() }
        try clean.write("ok", Data("ok".utf8)); try clean.commit()
        for key in ["filter.synthetic.clean", "merge.synthetic.driver", "remote.synthetic.promisor", "extensions.partialClone"] {
            try clean.git(["config", key, "SHOULD_NOT_EXECUTE"])
            let before = try clean.sourceHashes()
            await #expect(throws: (any Error).self) { try await clean.builder.prepare(clean.request(["ok"])) }
            #expect(try clean.sourceHashes() == before)
            try clean.git(["config", "--unset", key])
        }
    }

    @Test func resolvesRefOnceEvenWhenHeadMovesDuringCapture() async throws {
        let f = try InputRepository(); defer { f.remove() }
        try f.write("ok", Data("original".utf8)); let oid = try f.commit()
        let builder = ComparisonInputBuilder(bundleDirectory: f.bundles, lockDirectory: f.locks, afterResolve: { _ in
            try f.write("ok", Data("newer".utf8)); try f.commit()
        })
        let prepared = try await builder.prepare(f.request(["ok"]))
        #expect(prepared.input.commitOID == oid)
        #expect(prepared.input.files[0].bytes == Data("original".utf8))
    }

    @Test func enforcesInputFileAggregateAndPromptLimitsWithoutTruncating() async throws {
        let f = try InputRepository(); defer { f.remove() }
        for i in 0..<33 { try f.write("file\(i)", Data(repeating: 97, count: 16 * 1_024)) }
        try f.commit()
        for paths in [[], (0..<33).map { "file\($0)" }, (0..<5).map { "file\($0)" }] {
            await #expect(throws: (any Error).self) { try await f.builder.prepare(f.request(paths)) }
        }
        for request in [f.request(["file0"], question: "  "), f.request(["file0"], question: String(repeating: "x", count: 8 * 1_024 + 1)),
                        f.request(["file0"], criteria: "\n"), f.request(["file0"], rules: ["not-selected"])] {
            await #expect(throws: (any Error).self) { try await f.builder.prepare(request) }
        }
        let small = ComparisonInputBuilder(bundleDirectory: f.bundles, lockDirectory: f.locks, limits: .init(promptBytes: 128))
        await #expect(throws: (any Error).self) { try await small.prepare(f.request(["file0"])) }
    }

    @Test func bundleIsPrivateAndRejectsTamperingLinksAndSourceOverlap() async throws {
        let f = try InputRepository(); defer { f.remove() }
        try f.write("ok", Data("original".utf8)); try f.commit()
        let prepared = try await f.builder.prepare(f.request(["ok"]))
        let blob = prepared.bundleDirectory.appendingPathComponent("blobs/" + prepared.input.files[0].hash + ".utf8")
        #expect((try FileManager.default.attributesOfItem(atPath: blob.path)[.posixPermissions] as? Int) == 0o600)
        try Data("tampered".utf8).write(to: blob)
        #expect(throws: (any Error).self) { try prepared.readVerifiedInput() }
        let overlap = ComparisonInputBuilder(bundleDirectory: f.repository.appendingPathComponent("bundles"), lockDirectory: f.locks)
        await #expect(throws: (any Error).self) { try await overlap.prepare(f.request(["ok"])) }
        let linked = f.root.appendingPathComponent("linked-bundles")
        try FileManager.default.createSymbolicLink(at: linked, withDestinationURL: f.bundles)
        let unsafe = ComparisonInputBuilder(bundleDirectory: linked, lockDirectory: f.locks)
        await #expect(throws: (any Error).self) { try await unsafe.prepare(f.request(["ok"])) }
        let second = try await f.builder.prepare(f.request(["ok"]))
        let secondBlob = second.bundleDirectory.appendingPathComponent("blobs/" + second.input.files[0].hash + ".utf8")
        try FileManager.default.linkItem(at: secondBlob, to: f.root.appendingPathComponent("hardlink"))
        #expect(throws: (any Error).self) { try second.readVerifiedInput() }
    }

    @Test func exactLineIndexPreservesCRLFUnicodeAndDoesNotInventTrailingLines() {
        let bytes = Data("한글\r\nsecond\nlast".utf8)
        let index = ComparisonLineIndex(bytes: bytes)
        #expect(index.lineCount == 3)
        #expect(index.excerpt(start: 1, end: 2) == Data("한글\r\nsecond".utf8))
        #expect(index.excerpt(start: 3, end: 3) == Data("last".utf8))
        #expect(ComparisonLineIndex(bytes: Data("a\n".utf8)).lineCount == 1)
        #expect(ComparisonLineIndex(bytes: Data("\n".utf8)).excerpt(start: 1, end: 1) == Data())
        #expect(ComparisonLineIndex(bytes: Data()).lineCount == 0)
        #expect(index.excerpt(start: 0, end: 2) == nil)
        #expect(index.excerpt(start: 2, end: 1) == nil)
        #expect(index.excerpt(start: 1, end: 4) == nil)
    }

    @Test func verificationRefusesRelaxedBundlePermissionsAndChangedSourceIdentity() async throws {
        let f = try InputRepository(); defer { f.remove() }
        try f.write("ok", Data("ok".utf8)); try f.commit()
        let prepared = try await f.builder.prepare(f.request(["ok"]))
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: prepared.bundleDirectory.path)
        #expect(throws: (any Error).self) { try prepared.readVerifiedInput() }
        let changed = ComparisonInputBuilder(bundleDirectory: f.bundles, lockDirectory: f.locks, afterResolve: { _ in
            try FileManager.default.moveItem(at: f.repository.appendingPathComponent(".git"), to: f.root.appendingPathComponent("moved-git"))
            try FileManager.default.createSymbolicLink(at: f.repository.appendingPathComponent(".git"), withDestinationURL: f.root.appendingPathComponent("moved-git"))
        })
        await #expect(throws: (any Error).self) { try await changed.prepare(f.request(["ok"])) }
    }
}

private struct InputRepository: @unchecked Sendable {
    let root: URL
    var repository: URL { root.appendingPathComponent("repo") }
    var locks: URL { root.appendingPathComponent("locks") }
    var bundles: URL { root.appendingPathComponent("bundles") }
    var builder: ComparisonInputBuilder { .init(bundleDirectory: bundles, lockDirectory: locks) }
    init() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("ploc-comparison-input-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: repository, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try git(["init", "-q"]); try git(["config", "user.email", "synthetic@example.invalid"])
        try git(["config", "user.name", "Synthetic"]); try git(["config", "commit.gpgsign", "false"])
    }
    func remove() { try? FileManager.default.removeItem(at: root) }
    func write(_ path: String, _ data: Data) throws { try data.write(to: repository.appendingPathComponent(path)) }
    func request(_ paths: [String], ref: String = "HEAD", question: String = "실패 조건?", criteria: String = "정확한 인용", rules: [String] = []) -> ComparisonInputRequest {
        .init(repository: repository, ref: ref, paths: paths, question: question, criteria: criteria, referenceRulePaths: rules)
    }
    @discardableResult func git(_ args: [String]) throws -> String {
        let p = Process(), out = Pipe(), err = Pipe()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/git"); p.arguments = args
        p.currentDirectoryURL = repository
        p.environment = ["PATH": "/usr/bin:/bin", "GIT_CONFIG_NOSYSTEM": "1", "GIT_CONFIG_GLOBAL": "/dev/null", "LC_ALL": "C"]
        p.standardOutput = out; p.standardError = err
        try p.run(); let bytes = out.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit()
        guard p.terminationStatus == 0 else { throw AgentRuntimeError.message(String(decoding: err.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)) }
        return String(decoding: bytes, as: UTF8.self).trimmingCharacters(in: .newlines)
    }
    @discardableResult func commit() throws -> String {
        try git(["add", "."]); try git(["commit", "-qm", "synthetic input"]); return try git(["rev-parse", "HEAD"])
    }
    func sourceHashes() throws -> [String: String] {
        var result: [String: String] = [:]
        let enumerator = FileManager.default.enumerator(at: repository, includingPropertiesForKeys: [.isRegularFileKey])!
        for case let file as URL in enumerator where try file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true {
            result[String(file.path.dropFirst(repository.path.count))] = ComparisonDigest.hash(try Data(contentsOf: file))
        }
        return result
    }
}
