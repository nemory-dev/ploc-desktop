import Foundation
import Testing
@testable import PlocCore

private struct ParallelFixture {
    let root: URL
    let repo: URL
    let storage: URL
    let locks: URL
    var manager: ParallelWorktreeManager { ParallelWorktreeManager(directory: storage, lockDirectory: locks) }

    static func make() async throws -> ParallelFixture {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("ploc-parallel-" + UUID().uuidString)
        let repo = root.appendingPathComponent("repo")
        try FileManager.default.createDirectory(at: repo, withIntermediateDirectories: true)
        let fixture = ParallelFixture(root: root, repo: repo, storage: root.appendingPathComponent("managed"), locks: root.appendingPathComponent("locks"))
        try await fixture.git(["init", "-q"])
        try Data("base\n".utf8).write(to: repo.appendingPathComponent("shared.txt"))
        try await fixture.git(["add", "."])
        try await fixture.git(["-c", "user.name=Fixture", "-c", "user.email=fixture@example.invalid", "-c", "core.hooksPath=/dev/null", "commit", "-qm", "baseline"])
        return fixture
    }

    @discardableResult func git(_ args: [String], at path: String? = nil) async throws -> String {
        let result = try await BoundedCommand.run(executable: URL(fileURLWithPath: "/usr/bin/git"), arguments: args,
                                                 directory: path.map { URL(fileURLWithPath: $0) } ?? repo)
        guard result.exitCode == 0 else { throw AgentRuntimeError.message(result.stderr) }
        return result.stdout
    }
    func source(_ provider: AgentProvider, in group: ParallelWorktreeGroup) async throws -> ParallelWorktreeSource {
        let path = provider == .codex ? group.codexPath : group.claudePath
        let current = try await WorkspaceReview.capture(directory: URL(fileURLWithPath: path))
        return ParallelWorktreeSource(taskID: UUID(), runID: UUID(), provider: provider, response: "완료된 합성 응답", expectedFingerprint: current.fingerprint)
    }
    func cleanup() { try? FileManager.default.removeItem(at: root) }
}

@Test func parallelWorktreesFreezeTwoLanesWithoutChangingSourceIndexOrHEAD() async throws {
    let f = try await ParallelFixture.make(); defer { f.cleanup() }
    let manager = f.manager
    let originalIndex = try Data(contentsOf: f.repo.appendingPathComponent(".git/index"))
    let originalHead = try await f.git(["rev-parse", "HEAD"])
    let group = try await manager.create(repository: f.repo, codexGoal: "Codex 목표", claudeGoal: "Claude 목표")
    #expect(group.state == .ready)
    try Data([0, 255, 17, 22]).write(to: URL(fileURLWithPath: group.codexPath).appendingPathComponent("binary.bin"))
    try Data("claude addition\n".utf8).write(to: URL(fileURLWithPath: group.claudePath).appendingPathComponent("claude.txt"))
    let codexIndex = try await f.git(["rev-parse", "--git-path", "index"], at: group.codexPath).trimmingCharacters(in: .whitespacesAndNewlines)
    let beforeLaneIndex = try Data(contentsOf: URL(fileURLWithPath: codexIndex))
    let sources = try await [f.source(.codex, in: group), f.source(.claude, in: group)]
    let integrated = try await manager.integrate(groupID: group.id, sources: sources)
    #expect(integrated.state == .needsReview)
    #expect(integrated.snapshots.count == 2)
    let integration = try #require(integrated.integrationPath)
    let integratedReview = try await WorkspaceReview.capture(directory: URL(fileURLWithPath: integration))
    #expect(integrated.integrationFingerprint == integratedReview.fingerprint)
    #expect(try Data(contentsOf: URL(fileURLWithPath: integration).appendingPathComponent("binary.bin")) == Data([0, 255, 17, 22]))
    #expect(try String(contentsOf: URL(fileURLWithPath: integration).appendingPathComponent("claude.txt"), encoding: .utf8) == "claude addition\n")
    #expect(try Data(contentsOf: URL(fileURLWithPath: codexIndex)) == beforeLaneIndex)
    #expect(try Data(contentsOf: f.repo.appendingPathComponent(".git/index")) == originalIndex)
    #expect(try await f.git(["rev-parse", "HEAD"]) == originalHead)
    #expect(try await f.git(["status", "--porcelain"]).isEmpty)
    let loaded = try await f.manager.load()
    #expect(loaded.first?.state == .needsReview)
    let permission = try FileManager.default.attributesOfItem(atPath: f.storage.appendingPathComponent("parallel-worktrees.json").path)
    #expect(permission[.posixPermissions] as? Int == 0o600)
}

@Test func parallelWorktreeConflictsRequireResolvedStagedStateAndContinueWithoutReplay() async throws {
    let f = try await ParallelFixture.make(); defer { f.cleanup() }
    let manager = f.manager
    let group = try await manager.create(repository: f.repo, codexGoal: "A", claudeGoal: "B")
    try Data("codex\n".utf8).write(to: URL(fileURLWithPath: group.codexPath).appendingPathComponent("shared.txt"))
    try Data("claude\n".utf8).write(to: URL(fileURLWithPath: group.claudePath).appendingPathComponent("shared.txt"))
    let sources = try await [f.source(.codex, in: group), f.source(.claude, in: group)]
    let conflict = try await manager.integrate(groupID: group.id, sources: sources)
    #expect(conflict.state == .conflicted)
    #expect(conflict.conflicts == ["shared.txt"])
    await #expect(throws: Error.self) { try await manager.continueIntegration(groupID: group.id) }
    let path = try #require(conflict.integrationPath)
    try Data("user resolution\n".utf8).write(to: URL(fileURLWithPath: path).appendingPathComponent("shared.txt"))
    await #expect(throws: Error.self) { try await manager.continueIntegration(groupID: group.id) }
    try await f.git(["add", "shared.txt"], at: path)
    let resumed = try await manager.continueIntegration(groupID: group.id)
    #expect(resumed.state == .needsReview)
    #expect(try String(contentsOf: URL(fileURLWithPath: path).appendingPathComponent("shared.txt"), encoding: .utf8) == "user resolution\n")
}

@Test func parallelWorktreeDirtySourceAndActiveLeaseAreRejectedWithoutMutation() async throws {
    let f = try await ParallelFixture.make(); defer { f.cleanup() }
    let manager = f.manager
    try Data("user work\n".utf8).write(to: f.repo.appendingPathComponent("shared.txt"))
    let index = try Data(contentsOf: f.repo.appendingPathComponent(".git/index"))
    await #expect(throws: Error.self) { try await manager.create(repository: f.repo, codexGoal: "A", claudeGoal: "B") }
    #expect(try Data(contentsOf: f.repo.appendingPathComponent(".git/index")) == index)
    #expect(try String(contentsOf: f.repo.appendingPathComponent("shared.txt"), encoding: .utf8) == "user work\n")
    try Data("base\n".utf8).write(to: f.repo.appendingPathComponent("shared.txt"))
    let lease = try WorkspaceLease(directory: f.repo, lockDirectory: f.locks)
    await #expect(throws: Error.self) { try await manager.create(repository: f.repo, codexGoal: "A", claudeGoal: "B") }
    lease.release()
    let group = try await manager.create(repository: f.repo, codexGoal: "A", claudeGoal: "B")
    let laneLease = try WorkspaceLease(directory: URL(fileURLWithPath: group.codexPath), lockDirectory: f.locks)
    let sources = try await [f.source(.codex, in: group), f.source(.claude, in: group)]
    await #expect(throws: Error.self) { try await manager.integrate(groupID: group.id, sources: sources) }
    laneLease.release()
}

@Test func parallelWorktreeRebuildUsesImmutableSnapshotsAndPreservesPriorAttempt() async throws {
    let f = try await ParallelFixture.make(); defer { f.cleanup() }
    let manager = f.manager
    let group = try await manager.create(repository: f.repo, codexGoal: "A", claudeGoal: "B")
    try Data("frozen\n".utf8).write(to: URL(fileURLWithPath: group.codexPath).appendingPathComponent("new.txt"))
    let sources = try await [f.source(.codex, in: group), f.source(.claude, in: group)]
    let first = try await manager.integrate(groupID: group.id, sources: sources)
    let oldPath = try #require(first.integrationPath)
    try Data("after freeze\n".utf8).write(to: URL(fileURLWithPath: group.codexPath).appendingPathComponent("new.txt"))
    let rebuilt = try await manager.rebuildIntegration(groupID: group.id)
    let fresh = try #require(rebuilt.integrationPath)
    #expect(fresh != oldPath)
    #expect(rebuilt.previousIntegrationPaths == [oldPath])
    #expect(FileManager.default.fileExists(atPath: oldPath))
    #expect(try String(contentsOf: URL(fileURLWithPath: fresh).appendingPathComponent("new.txt"), encoding: .utf8) == "frozen\n")
    #expect(rebuilt.snapshots.map(\.patchHash) == first.snapshots.map(\.patchHash))
}

@Test func parallelWorktreeStaleFingerprintAndSymlinkStorageAreRejected() async throws {
    let f = try await ParallelFixture.make(); defer { f.cleanup() }
    let manager = f.manager
    let group = try await manager.create(repository: f.repo, codexGoal: "A", claudeGoal: "B")
    let sources = try await [f.source(.codex, in: group), f.source(.claude, in: group)]
    try Data("changed since confirmation\n".utf8).write(to: URL(fileURLWithPath: group.codexPath).appendingPathComponent("shared.txt"))
    await #expect(throws: Error.self) { try await manager.integrate(groupID: group.id, sources: sources) }
    #expect(try await manager.load().first?.snapshots.isEmpty == true)
    let alias = f.root.appendingPathComponent("storage-alias")
    try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: f.storage)
    let aliasManager = ParallelWorktreeManager(directory: alias, lockDirectory: f.locks)
    await #expect(throws: Error.self) { try await aliasManager.load() }
}

@Test func parallelWorktreeLoadRecoversPartialAndInterruptedManifestWithoutMutatingTrees() async throws {
    let f = try await ParallelFixture.make(); defer { f.cleanup() }
    let group = try await f.manager.create(repository: f.repo, codexGoal: "A", claudeGoal: "B")
    let file = f.storage.appendingPathComponent("parallel-worktrees.json")
    var value = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
    var groups = try #require(value["groups"] as? [[String: Any]])
    groups[0]["state"] = "integrating"
    groups[0].removeValue(forKey: "nextSnapshotIndex")
    value["groups"] = groups
    try JSONSerialization.data(withJSONObject: value).write(to: file)
    let recovered = try await f.manager.load()
    #expect(recovered.first?.state == .attention)
    #expect(FileManager.default.fileExists(atPath: group.codexPath))
    try FileManager.default.removeItem(at: URL(fileURLWithPath: group.claudePath))
    let partial = try await f.manager.load()
    #expect(partial.first?.state == .attention)
    #expect(partial.first?.notice.isEmpty == false)
}

@Test func parallelWorktreeLoadDetectsChangedLaneHEADAndFrozenReadyJournal() async throws {
    let f = try await ParallelFixture.make(); defer { f.cleanup() }
    let manager = f.manager
    let group = try await manager.create(repository: f.repo, codexGoal: "A", claudeGoal: "B")
    let sources = try await [f.source(.codex, in: group), f.source(.claude, in: group)]
    _ = try await manager.integrate(groupID: group.id, sources: sources)
    let file = f.storage.appendingPathComponent("parallel-worktrees.json")
    var value = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
    var groups = try #require(value["groups"] as? [[String: Any]])
    groups[0]["state"] = "ready"
    value["groups"] = groups
    try JSONSerialization.data(withJSONObject: value).write(to: file)
    #expect(try await f.manager.load().first?.state == .attention)
    // A detached lane can be changed by another tool. Loading must not authorize another CLI in it.
    try await f.git(["-c", "user.name=Fixture", "-c", "user.email=fixture@example.invalid", "-c", "core.hooksPath=/dev/null", "commit", "--allow-empty", "-qm", "outside change"], at: group.codexPath)
    value["groups"] = try #require((JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])?["groups"])
    groups = try #require(value["groups"] as? [[String: Any]])
    groups[0]["state"] = "ready"; groups[0]["snapshots"] = []
    value["groups"] = groups
    try JSONSerialization.data(withJSONObject: value).write(to: file)
    #expect(try await f.manager.load().first?.state == .attention)
}

@Test func parallelWorktreeRejectsExecutableGitFiltersBeforeReviewOrCheckout() async throws {
    let f = try await ParallelFixture.make(); defer { f.cleanup() }
    try await f.git(["config", "filter.fixture.clean", "touch SHOULD_NEVER_EXIST; cat"])
    try await f.git(["config", "filter.fixture.smudge", "touch SHOULD_NEVER_EXIST; cat"])
    try Data("*.txt filter=fixture\n".utf8).write(to: f.repo.appendingPathComponent(".gitattributes"))
    // Commit attributes without invoking the configured filter in this disposable fixture.
    try await f.git(["-c", "filter.fixture.clean=", "-c", "filter.fixture.smudge=", "add", ".gitattributes"])
    try await f.git(["-c", "filter.fixture.clean=", "-c", "filter.fixture.smudge=", "-c", "user.name=Fixture", "-c", "user.email=fixture@example.invalid", "-c", "core.hooksPath=/dev/null", "commit", "-qm", "attributes"])
    await #expect(throws: Error.self) { try await f.manager.create(repository: f.repo, codexGoal: "A", claudeGoal: "B") }
    #expect(!FileManager.default.fileExists(atPath: f.repo.appendingPathComponent("SHOULD_NEVER_EXIST").path))
}

@Test func parallelWorktreeIntegrationHonorsOriginalProjectLease() async throws {
    let f = try await ParallelFixture.make(); defer { f.cleanup() }
    let manager = f.manager
    let group = try await manager.create(repository: f.repo, codexGoal: "A", claudeGoal: "B")
    let sources = try await [f.source(.codex, in: group), f.source(.claude, in: group)]
    let lease = try WorkspaceLease(directory: f.repo, lockDirectory: f.locks)
    defer { lease.release() }
    await #expect(throws: Error.self) { try await manager.integrate(groupID: group.id, sources: sources) }
}

@Test func parallelWorktreeRejectsStorageInsideSourceBeforeCreatingAnyFiles() async throws {
    let f = try await ParallelFixture.make(); defer { f.cleanup() }
    let originalIndex = try Data(contentsOf: f.repo.appendingPathComponent(".git/index"))
    let storage = f.repo.appendingPathComponent("app-storage")
    let manager = ParallelWorktreeManager(directory: storage, lockDirectory: f.locks)
    await #expect(throws: Error.self) { try await manager.create(repository: f.repo, codexGoal: "A", claudeGoal: "B") }
    #expect(!FileManager.default.fileExists(atPath: storage.path))
    #expect(try Data(contentsOf: f.repo.appendingPathComponent(".git/index")) == originalIndex)
    let inSourceLocks = f.repo.appendingPathComponent("locks")
    let second = ParallelWorktreeManager(directory: f.storage, lockDirectory: inSourceLocks)
    await #expect(throws: Error.self) { try await second.create(repository: f.repo, codexGoal: "A", claudeGoal: "B") }
    #expect(!FileManager.default.fileExists(atPath: inSourceLocks.path))
}

@Test func parallelWorktreeLoadRejectsAliasedAdministrativeIndex() async throws {
    let f = try await ParallelFixture.make(); defer { f.cleanup() }
    let group = try await f.manager.create(repository: f.repo, codexGoal: "A", claudeGoal: "B")
    let codexGit = URL(fileURLWithPath: group.codexPath).appendingPathComponent(".git")
    let claudeGit = URL(fileURLWithPath: group.claudePath).appendingPathComponent(".git")
    try Data(contentsOf: claudeGit).write(to: codexGit)
    let loaded = try await f.manager.load()
    #expect(loaded.first?.state == .attention)
}

@Test func parallelWorktreeSnapshotPreservesDeletionModeFinalContentAndStagedSourceIndex() async throws {
    let f = try await ParallelFixture.make(); defer { f.cleanup() }
    try Data("delete me\n".utf8).write(to: f.repo.appendingPathComponent("deleted.txt"))
    try Data("#!/bin/sh\nexit 0\n".utf8).write(to: f.repo.appendingPathComponent("tool.sh"))
    try await f.git(["add", "."])
    try await f.git(["-c", "user.name=Fixture", "-c", "user.email=fixture@example.invalid", "-c", "core.hooksPath=/dev/null", "commit", "-qm", "files"])
    let manager = f.manager
    let group = try await manager.create(repository: f.repo, codexGoal: "A", claudeGoal: "B")
    let codex = URL(fileURLWithPath: group.codexPath)
    try FileManager.default.removeItem(at: codex.appendingPathComponent("deleted.txt"))
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: codex.appendingPathComponent("tool.sh").path)
    try Data("staged\n".utf8).write(to: codex.appendingPathComponent("shared.txt"))
    try await f.git(["add", "-A"], at: group.codexPath)
    try Data("final unstaged\n".utf8).write(to: codex.appendingPathComponent("shared.txt"))
    let indexPath = try await f.git(["rev-parse", "--git-path", "index"], at: group.codexPath).trimmingCharacters(in: .whitespacesAndNewlines)
    let index = try Data(contentsOf: URL(fileURLWithPath: indexPath))
    let sources = try await [f.source(.codex, in: group), f.source(.claude, in: group)]
    let integrated = try await manager.integrate(groupID: group.id, sources: sources)
    let path = try #require(integrated.integrationPath)
    #expect(!FileManager.default.fileExists(atPath: URL(fileURLWithPath: path).appendingPathComponent("deleted.txt").path))
    #expect(try String(contentsOf: URL(fileURLWithPath: path).appendingPathComponent("shared.txt"), encoding: .utf8) == "final unstaged\n")
    #expect(try await f.git(["ls-files", "--stage", "tool.sh"], at: path).hasPrefix("100755 "))
    #expect(try Data(contentsOf: URL(fileURLWithPath: indexPath)) == index)
}

@Test func parallelWorktreeManifestOwnershipAndPatchTamperingFailClosed() async throws {
    let f = try await ParallelFixture.make(); defer { f.cleanup() }
    let manager = f.manager
    let group = try await manager.create(repository: f.repo, codexGoal: "A", claudeGoal: "B")
    let owner = try WorkspaceLease(directory: f.storage, lockDirectory: f.locks)
    await #expect(throws: Error.self) { try await f.manager.load() }
    owner.release()
    let sources = try await [f.source(.codex, in: group), f.source(.claude, in: group)]
    _ = try await manager.integrate(groupID: group.id, sources: sources)
    let file = f.storage.appendingPathComponent("parallel-worktrees.json")
    var value = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
    var groups = try #require(value["groups"] as? [[String: Any]])
    var snapshots = try #require(groups[0]["snapshots"] as? [[String: Any]])
    snapshots[0]["patch"] = Data("altered".utf8).base64EncodedString()
    groups[0]["snapshots"] = snapshots; value["groups"] = groups
    try JSONSerialization.data(withJSONObject: value).write(to: file)
    await #expect(throws: Error.self) { try await f.manager.load() }
    await #expect(throws: Error.self) { try await manager.rebuildIntegration(groupID: group.id) }
}
