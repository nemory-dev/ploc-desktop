import Foundation
import Testing
@testable import PlocCore

struct ComparisonSourceTests {
    @Test func catalogPinsCommitAndListsMetadataWithoutPublishingInput() async throws {
        let f = try ComparisonSourceFixture(); defer { f.remove() }
        try f.write("original\n"); let oid = try f.commit()
        let catalog = try await f.builder.catalog(repository: f.repository, ref: "HEAD")
        #expect(catalog.commitOID == oid)
        #expect(catalog.files.map(\.path) == ["Code.swift"])
        #expect(catalog.files.first?.byteCount == 9)
        #expect(!FileManager.default.fileExists(atPath: f.bundles.path))
        try f.write("new\n"); try f.commit()
        let input = try await f.builder.prepare(.init(repository: f.repository, ref: catalog.commitOID, paths: ["Code.swift"], question: "질문", criteria: "기준"))
        #expect(input.input.files.first?.bytes == Data("original\n".utf8))
    }

    @Test func driftSeparatesHeadFromSelectedBytesAndNeverUsesLiveBytesAsEvidence() async throws {
        let f = try ComparisonSourceFixture(); defer { f.remove() }
        try f.write("original\n"); try f.commit()
        let prepared = try await f.prepare()
        let initial = await ComparisonSourceObserver.observe(prepared.input)
        #expect(initial.drift == .unchanged && initial.headChanged == false && initial.filesChanged == false)
        try f.write("dirty\n")
        let dirty = await ComparisonSourceObserver.observe(prepared.input)
        #expect(dirty.drift == .changed && dirty.headChanged == false && dirty.filesChanged == true)
        try f.write("original\n"); try Data("outside selection".utf8).write(to: f.repository.appendingPathComponent("Other.swift"))
        try f.commit()
        let moved = await ComparisonSourceObserver.observe(prepared.input)
        #expect(moved.drift == .changed && moved.headChanged == true && moved.filesChanged == false)
        #expect(try prepared.readVerifiedInput().files.first?.bytes == Data("original\n".utf8))
    }

    @Test func missingSymlinkAndUnsafeSourceAreUnavailableWithoutFollowingLinks() async throws {
        let f = try ComparisonSourceFixture(); defer { f.remove() }
        try f.write("original\n"); try f.commit()
        let prepared = try await f.prepare()
        let code = f.repository.appendingPathComponent("Code.swift")
        try FileManager.default.removeItem(at: code)
        #expect(await ComparisonSourceObserver.observe(prepared.input).drift == .unavailable)
        let sentinel = f.root.appendingPathComponent("outside")
        try Data("outside".utf8).write(to: sentinel)
        try FileManager.default.createSymbolicLink(at: code, withDestinationURL: sentinel)
        #expect(await ComparisonSourceObserver.observe(prepared.input).drift == .unavailable)
        #expect(try Data(contentsOf: sentinel) == Data("outside".utf8))
        try FileManager.default.removeItem(at: f.repository)
        #expect(await ComparisonSourceObserver.observe(prepared.input).drift == .unavailable)
    }
}

private struct ComparisonSourceFixture {
    let root: URL
    var repository: URL { root.appendingPathComponent("repo") }
    var bundles: URL { root.appendingPathComponent("bundles") }
    var builder: ComparisonInputBuilder { .init(bundleDirectory: bundles, lockDirectory: root.appendingPathComponent("locks")) }
    init() throws {
        root = URL(fileURLWithPath: NSTemporaryDirectory()).resolvingSymlinksInPath().appendingPathComponent("comparison-source-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: repository, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try git(["init", "-q"]); try git(["config", "user.name", "Synthetic"]); try git(["config", "user.email", "synthetic@example.invalid"])
    }
    func write(_ text: String) throws { try Data(text.utf8).write(to: repository.appendingPathComponent("Code.swift")) }
    func prepare() async throws -> PreparedComparisonInput {
        try await builder.prepare(.init(repository: repository, paths: ["Code.swift"], question: "질문", criteria: "기준"))
    }
    @discardableResult func commit() throws -> String { try git(["add", "."]); try git(["-c", "commit.gpgsign=false", "commit", "-qm", "synthetic"]); return try git(["rev-parse", "HEAD"]) }
    @discardableResult func git(_ args: [String]) throws -> String {
        let p = Process(), out = Pipe(); p.executableURL = URL(fileURLWithPath: "/usr/bin/git"); p.arguments = args
        p.environment = ["PATH": "/usr/bin:/bin", "GIT_CONFIG_NOSYSTEM": "1", "GIT_CONFIG_GLOBAL": "/dev/null"]
        p.currentDirectoryURL = repository; p.standardOutput = out; p.standardError = FileHandle.nullDevice
        try p.run(); let bytes = out.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit()
        guard p.terminationStatus == 0 else { throw AgentRuntimeError.message("synthetic git failed") }
        return String(decoding: bytes, as: UTF8.self).trimmingCharacters(in: .newlines)
    }
    func remove() { try? FileManager.default.removeItem(at: root) }
}
