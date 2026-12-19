import Foundation
import PlocCore
import Testing
@testable import PlocRuntime

struct WorkflowArtifactTests {
    @Test func workflowChildReceivesExactAncestorArtifact() async throws {
        let f = try await WorkflowArtifactFixture.make(); defer { f.remove() }
        let manager = try await f.manager()
        let sourceIndex = try Data(contentsOf: f.repo.appendingPathComponent(".git/index"))
        let first = f.dispatch(0)
        let space = try await manager.prepare(first)
        try Data("ancestor\n".utf8).write(to: space.directory.appendingPathComponent("a.txt"))
        let artifact = try await manager.finalize(attemptID: first.attempt.id)
        #expect(artifact.inputOID == f.base)
        #expect(try await f.git(["rev-list", "--parents", "-n", "1", artifact.commitOID]) == "\(artifact.commitOID) \(f.base)")
        let child = f.dispatch(1, parents: [artifact.id])
        let next = try await manager.prepare(child)
        #expect(next.inputOID == artifact.commitOID)
        #expect(try String(contentsOf: next.directory.appendingPathComponent("a.txt"), encoding: .utf8) == "ancestor\n")
        #expect(try Data(contentsOf: f.repo.appendingPathComponent(".git/index")) == sourceIndex)
        #expect(try await f.git(["rev-parse", "HEAD"]) == f.base)
        #expect(try await f.git(["status", "--porcelain"]).isEmpty)
        #expect(artifact.reference.parentArtifactIDs.isEmpty)
    }

    @Test func workflowDiamondIsDeterministicAndRetainedAfterGC() async throws {
        let f = try await WorkflowArtifactFixture.make(); defer { f.remove() }
        let m = try await f.manager()
        let a = try await f.complete(m, index: 0, path: "a.txt", text: "ancestor\n")
        let b = try await f.complete(m, index: 1, parents: [a.id], path: "b.txt", text: "left\n")
        let c = try await f.complete(m, index: 2, parents: [a.id], path: "c.txt", text: "right\n")
        let join = try await m.prepare(f.dispatch(3, parents: [c.id, b.id]))
        let again = try await m.prepare(f.dispatch(3, parents: [b.id, c.id]))
        #expect(join.inputOID == again.inputOID)
        for path in ["a.txt", "b.txt", "c.txt"] { #expect(FileManager.default.fileExists(atPath: join.directory.appendingPathComponent(path).path)) }
        let count = try await f.git(["rev-list", join.inputOID]).split(separator: "\n").filter { $0 == a.commitOID }.count
        #expect(count == 1)
        try await f.git(["gc", "--prune=now"])
        let restored = try await f.manager()
        #expect(try await restored.artifact(id: b.id) == b)
        #expect(try await f.git(["rev-parse", b.ref]) == b.commitOID)
    }

    @Test func workflowExportUsesCommittedBytesAndRequiresEveryChangedPath() async throws {
        let f = try await WorkflowArtifactFixture.make(); defer { f.remove() }
        let m = try await f.manager()
        let a = try await f.complete(m, index: 0, path: "a.txt", text: "committed\n")
        await #expect(throws: WorkflowArtifactError.invalidBinding) { try await m.export(id: a.id, allowedPaths: []) }
        try Data("private dirty source\n".utf8).write(to: f.repo.appendingPathComponent("secret.txt"))
        // Source dirtiness also closes export, even when only committed bytes would be read.
        await #expect(throws: (any Error).self) { try await m.export(id: a.id, allowedPaths: ["a.txt"]) }
        try FileManager.default.removeItem(at: f.repo.appendingPathComponent("secret.txt"))
        let exported = try await m.export(id: a.id, allowedPaths: ["a.txt"])
        #expect(exported.candidateOID == a.commitOID && exported.baseOID == f.base && exported.targetOID == f.base)
        #expect(exported.files.first?.after == "committed\n")
        #expect(exported.diff.contains("+committed"))
        #expect(try exported.contextInput.projectID == f.project.id)
        #expect(try exported.requirement.kind == .diff && exported.requirement.required)
    }

    @Test func workflowFlattensWorkerCommitsOntoRecordedInput() async throws {
        let f = try await WorkflowArtifactFixture.make(); defer { f.remove() }
        let m = try await f.manager(), d = f.dispatch(0), space = try await m.prepare(d)
        try Data("worker\n".utf8).write(to: space.directory.appendingPathComponent("a.txt"))
        try await f.git(["add", "."], at: space.directory)
        try await f.git(["-c", "user.name=Worker", "-c", "user.email=worker@example.invalid", "commit", "-qm", "arbitrary worker history"], at: space.directory)
        let worker = try await f.git(["rev-parse", "HEAD"], at: space.directory)
        let artifact = try await m.finalize(attemptID: d.attempt.id)
        #expect(artifact.commitOID != worker)
        #expect(try await f.git(["rev-list", "--parents", "-n", "1", artifact.commitOID]) == "\(artifact.commitOID) \(f.base)")
        #expect(try await m.finalize(attemptID: d.attempt.id) == artifact)
    }

    @Test func workflowRejectsMixedVersionsOfSharedAncestor() async throws {
        let f = try await WorkflowArtifactFixture.make(); defer { f.remove() }
        let m = try await f.manager()
        let a1 = try await f.complete(m, index: 0, path: "a.txt", text: "same tree\n")
        let a2 = try await f.complete(m, index: 0, path: "a.txt", text: "same tree\n")
        let b = try await f.complete(m, index: 1, parents: [a1.id], path: "b.txt", text: "b\n")
        let c = try await f.complete(m, index: 2, parents: [a2.id], path: "c.txt", text: "c\n")
        await #expect(throws: WorkflowArtifactError.invalidBinding) { try await m.prepare(f.dispatch(3, parents: [b.id, c.id])) }
    }

    @Test func workflowCommonLeaseAndForeignProjectStaySeparate() async throws {
        let f = try await WorkflowArtifactFixture.make(), other = try await WorkflowArtifactFixture.make()
        defer { f.remove(); other.remove() }
        let m = try await f.manager(), otherManager = try await other.manager()
        let lease = try WorkspaceLease(directory: f.repo.appendingPathComponent(".git"), lockDirectory: f.locks)
        await #expect(throws: (any Error).self) { try await m.prepare(f.dispatch(0)) }
        let otherSpace = try await otherManager.prepare(other.dispatch(0))
        #expect(otherSpace.directory.path.hasPrefix(other.storage.path + "/"))
        lease.release()
        await #expect(throws: (any Error).self) { try await m.prepare(other.dispatch(0)) }
        _ = try await m.prepare(f.dispatch(0))
    }

    @Test func workflowConflictsAndScopeViolationsPreserveOriginal() async throws {
        let f = try await WorkflowArtifactFixture.make(); defer { f.remove() }
        let m = try await f.manager()
        let a = try await f.complete(m, index: 0, path: "a.txt", text: "a\n")
        let b = try await f.complete(m, index: 1, parents: [a.id], path: "shared.txt", text: "left\n")
        let c = try await f.complete(m, index: 2, parents: [a.id], path: "shared.txt", text: "right\n")
        await #expect(throws: WorkflowArtifactError.conflict) { try await m.prepare(f.dispatch(3, parents: [b.id, c.id])) }
        let d = f.dispatch(0), space = try await m.prepare(d)
        try Data("outside scope\n".utf8).write(to: space.directory.appendingPathComponent("forbidden.txt"))
        await #expect(throws: WorkflowArtifactError.invalidBinding) { try await m.finalize(attemptID: d.attempt.id) }
        #expect(try await f.git(["rev-parse", "HEAD"]) == f.base)
        #expect(try String(contentsOf: f.repo.appendingPathComponent("shared.txt"), encoding: .utf8) == "base\n")
    }

    @Test func workflowRejectsDirtyConfigFiltersAndAttributes() async throws {
        for kind in ["dirty", "filter", "attributes", "skip", "symlink"] {
            let f = try await WorkflowArtifactFixture.make(); defer { f.remove() }
            switch kind {
            case "dirty": try Data("dirty\n".utf8).write(to: f.repo.appendingPathComponent("shared.txt"))
            case "filter": try await f.git(["config", "filter.bad.clean", "touch SHOULD_NOT_EXIST"])
            case "attributes": try Data("*.txt filter=bad\n".utf8).write(to: f.repo.appendingPathComponent(".gitattributes"))
            case "skip": try await f.git(["update-index", "--skip-worktree", "shared.txt"])
            default: try FileManager.default.createSymbolicLink(atPath: f.repo.appendingPathComponent("link").path, withDestinationPath: "/etc/passwd")
            }
            await #expect(throws: (any Error).self) { try await f.manager() }
            #expect(!FileManager.default.fileExists(atPath: f.repo.appendingPathComponent("SHOULD_NOT_EXIST").path))
        }
    }

    @Test func workflowRejectsReplacedWorktreeAndGitLink() async throws {
        for replaceDirectory in [false, true] {
            let f = try await WorkflowArtifactFixture.make(); defer { f.remove() }
            let m = try await f.manager(), d = f.dispatch(0), space = try await m.prepare(d)
            if replaceDirectory {
                try FileManager.default.moveItem(at: space.directory, to: f.root.appendingPathComponent("old-worktree"))
                try FileManager.default.createDirectory(at: space.directory, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
            } else {
                let other = try await m.prepare(f.dispatch(0))
                try Data(contentsOf: other.directory.appendingPathComponent(".git")).write(to: space.directory.appendingPathComponent(".git"))
            }
            await #expect(throws: (any Error).self) { try await m.finalize(attemptID: d.attempt.id) }
            #expect(try await f.git(["rev-parse", "HEAD"]) == f.base)
        }
    }

    @Test func workflowExportRejectsBinaryOversizeAndMovedRefs() async throws {
        for text in ["binary\0bytes", String(repeating: "x", count: 30_000)] {
            let f = try await WorkflowArtifactFixture.make(); defer { f.remove() }
            let m = try await f.manager(), a = try await f.complete(m, index: 0, path: "a.txt", text: text)
            await #expect(throws: (any Error).self) { try await m.export(id: a.id, allowedPaths: ["a.txt"]) }
            try await f.git(["update-ref", a.ref, f.base, a.commitOID])
            await #expect(throws: (any Error).self) { try await m.artifact(id: a.id) }
            await #expect(throws: (any Error).self) { try await m.finalize(attemptID: a.attemptID) }
            #expect(try await f.git(["rev-parse", a.ref]) == f.base)
        }
    }

    @Test func workflowStoredMetadataCannotChangeArtifactLineage() async throws {
        let f = try await WorkflowArtifactFixture.make(); defer { f.remove() }
        let m = try await f.manager()
        let a = try await f.complete(m, index: 0, path: "a.txt", text: "a\n")
        let b = try await f.complete(m, index: 1, parents: [a.id], path: "b.txt", text: "b\n")
        let file = f.storage.appendingPathComponent("artifact-\(b.id).json")
        var record = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        record["parentArtifactIDs"] = []
        try JSONSerialization.data(withJSONObject: record).write(to: file)
        await #expect(throws: (any Error).self) { try await m.artifact(id: b.id) }
    }

    @Test func workflowDuplicatePrepareRevalidatesParentRefs() async throws {
        let f = try await WorkflowArtifactFixture.make(); defer { f.remove() }
        let m = try await f.manager(), a = try await f.complete(m, index: 0, path: "a.txt", text: "a\n")
        let d = f.dispatch(1, parents: [a.id])
        _ = try await m.prepare(d)
        try await f.git(["update-ref", a.ref, f.base, a.commitOID])
        await #expect(throws: (any Error).self) { try await m.prepare(d) }
    }

    @Test func workflowInterruptedArtifactAndPreparationAreNotReplayed() async throws {
        let f = try await WorkflowArtifactFixture.make(); defer { f.remove() }
        let m = try await f.manager(), a = try await f.complete(m, index: 0, path: "a.txt", text: "a\n")
        try await f.git(["update-ref", "-d", a.ref, a.commitOID])
        let restored = try await f.manager()
        await #expect(throws: (any Error).self) { try await restored.finalize(attemptID: a.attemptID) }
        let d = f.dispatch(0)
        try RuntimeStoragePolicy.write(d, at: f.storage.appendingPathComponent("prepare-\(d.attempt.id).json"))
        await #expect(throws: WorkflowArtifactError.incomplete) { try await restored.prepare(d) }
        #expect(!FileManager.default.fileExists(atPath: f.storage.appendingPathComponent("attempt-\(d.attempt.id)").path))
    }

    @Test func workflowRejectsActualRegistrationAndMovedTarget() async throws {
        let f = try await WorkflowArtifactFixture.make(); defer { f.remove() }
        let actual = WorkflowProject(repositoryIdentity: f.repo.path, targetRef: "refs/heads/main")
        await #expect(throws: WorkflowAdapterError.actualGateClosed) {
            try await WorkflowArtifacts.openSynthetic(project: actual, plan: f.plan, repository: f.repo, directory: f.storage, lockDirectory: f.locks)
        }
        let m = try await f.manager()
        try await f.git(["-c", "user.name=External", "-c", "user.email=external@example.invalid", "commit", "--allow-empty", "-qm", "external move"])
        let moved = try await f.git(["rev-parse", "HEAD"])
        await #expect(throws: WorkflowArtifactError.changedRepository) { try await m.prepare(f.dispatch(0)) }
        #expect(try await f.git(["rev-parse", "HEAD"]) == moved)
    }

    @Test func workflowCandidateUsesOnlySinksAndKeepsExactArtifactSet() async throws {
        let f = try await WorkflowArtifactFixture.make(); defer { f.remove() }
        let m = try await f.manager()
        let a = try await f.complete(m, index: 0, path: "a.txt", text: "a\n")
        let b = try await f.complete(m, index: 1, parents: [a.id], path: "b.txt", text: "b\n")
        let c = try await f.complete(m, index: 2, parents: [a.id], path: "c.txt", text: "c\n")
        await #expect(throws: WorkflowArtifactError.incomplete) { try await m.candidate(artifactIDs: [a.id, b.id, c.id]) }
        let d = try await f.complete(m, index: 3, parents: [b.id, c.id], path: "d.txt", text: "d\n")
        let candidate = try await m.candidate(artifactIDs: [d.id, c.id, a.id, b.id])
        let duplicate = try await m.candidate(artifactIDs: [a.id, b.id, c.id, d.id])
        #expect(candidate == duplicate && candidate.commitOID == d.commitOID)
        #expect(candidate.sinkArtifactIDs == [d.id])
        let exported = try await m.exportCandidate(candidate, allowedPaths: ["a.txt", "b.txt", "c.txt", "d.txt"])
        #expect(exported.candidateOID == d.commitOID && exported.files.count == 4)
        try await f.git(["gc", "--prune=now"])
        #expect(try await f.git(["rev-parse", candidate.ref]) == candidate.commitOID)
    }

    @Test func workflowCommitRecipeReproducesOID() async throws {
        let f = try await WorkflowArtifactFixture.make(); defer { f.remove() }
        let m = try await f.manager(), a = try await f.complete(m, index: 0, path: "a.txt", text: "a\n")
        let repeated = try await WorkflowGit.oid(["commit-tree", a.treeOID, "-p", a.inputOID, "-m", "Ploc workflow artifact \(a.attemptID)"], at: f.repo,
            environment: ["GIT_AUTHOR_NAME": "Ploc", "GIT_AUTHOR_EMAIL": "workflow@example.invalid", "GIT_COMMITTER_NAME": "Ploc",
                "GIT_COMMITTER_EMAIL": "workflow@example.invalid", "GIT_AUTHOR_DATE": "2000-01-01T00:00:00Z", "GIT_COMMITTER_DATE": "2000-01-01T00:00:00Z"])
        #expect(repeated == a.commitOID)
        let registration = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: f.storage.appendingPathComponent("registration.json"))) as? [String: Any])
        #expect(registration["gitOptions"] != nil && registration["commitEnvironment"] != nil)
    }

    @Test func workflowMultipleSinksComposeOnceWithPersistedMergeBases() async throws {
        let f = try await WorkflowArtifactFixture.make(includeJoin: false); defer { f.remove() }
        let m = try await f.manager(), a = try await f.complete(m, index: 0, path: "a.txt", text: "a\n")
        let b = try await f.complete(m, index: 1, parents: [a.id], path: "b.txt", text: "b\n")
        let c = try await f.complete(m, index: 2, parents: [a.id], path: "c.txt", text: "c\n")
        let candidate = try await m.candidate(artifactIDs: [c.id, a.id, b.id])
        #expect(Set(candidate.sinkArtifactIDs) == Set([b.id, c.id]))
        let merge = try #require(candidate.composition.last)
        #expect(merge.mergeBases == [a.commitOID] && merge.strategy == "merge-tree-ort")
        let parents = try await f.git(["rev-list", "--parents", "-n", "1", candidate.commitOID]).split(separator: " ").dropFirst().map(String.init)
        #expect(Set(parents) == Set([b.commitOID, c.commitOID]))
        #expect(try await m.candidate(artifactIDs: [a.id, b.id, c.id]) == candidate)
        let export = try await m.exportCandidate(candidate, allowedPaths: ["a.txt", "b.txt", "c.txt"])
        #expect(export.files.count == 3 && export.artifact == nil)
    }

    @Test func workflowGitObjectDirectoryCannotBeRedirected() async throws {
        let f = try await WorkflowArtifactFixture.make(); defer { f.remove() }
        let m = try await f.manager()
        let objects = f.repo.appendingPathComponent(".git/objects"), moved = f.root.appendingPathComponent("redirected-objects")
        try FileManager.default.moveItem(at: objects, to: moved)
        try FileManager.default.createSymbolicLink(at: objects, withDestinationURL: moved)
        await #expect(throws: (any Error).self) { try await m.prepare(f.dispatch(0)) }
    }

    @Test func workflowLinkedCheckoutUsesSameCommonGitLease() async throws {
        let f = try await WorkflowArtifactFixture.make(); defer { f.remove() }
        let linked = f.root.appendingPathComponent("linked")
        try await f.git(["worktree", "add", "-b", "linked", linked.path, f.base])
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: linked.path)
        let project = WorkflowProject(repositoryIdentity: linked.path, targetRef: "refs/heads/linked", isSynthetic: true)
        let m = try await WorkflowArtifacts.openSynthetic(project: project, plan: f.plan, repository: linked,
            directory: f.root.appendingPathComponent("linked-artifacts"), lockDirectory: f.locks)
        let original = f.dispatch(0)
        let d = WorkflowDispatch(workflowID: original.workflowID, projectID: project.id, planDigest: original.planDigest,
            attempt: original.attempt, reservation: original.reservation)
        let lease = try WorkspaceLease(directory: f.repo.appendingPathComponent(".git"), lockDirectory: f.locks)
        await #expect(throws: (any Error).self) { try await m.prepare(d) }
        lease.release()
        let space = try await m.prepare(d)
        #expect(try await f.git(["rev-parse", "--path-format=absolute", "--git-common-dir"], at: space.directory) == f.repo.appendingPathComponent(".git").path)
    }

    @Test func workflowExportIncludesDeletedAndAddedSidesWithoutTruncation() async throws {
        let f = try await WorkflowArtifactFixture.make(); defer { f.remove() }
        let m = try await f.manager(), d = f.dispatch(0), space = try await m.prepare(d)
        try FileManager.default.moveItem(at: space.directory.appendingPathComponent("shared.txt"), to: space.directory.appendingPathComponent("a.txt"))
        let a = try await m.finalize(attemptID: d.attempt.id)
        await #expect(throws: WorkflowArtifactError.invalidBinding) { try await m.export(id: a.id, allowedPaths: ["a.txt"]) }
        let export = try await m.export(id: a.id, allowedPaths: ["shared.txt", "a.txt"])
        #expect(export.files.first?.path == "a.txt" && export.files.first?.before == nil && export.files.first?.after == "base\n")
        #expect(export.files.last?.path == "shared.txt" && export.files.last?.before == "base\n" && export.files.last?.after == nil)
        let plan = WorkflowContextInput(id: "plan", projectID: f.project.id, text: String(decoding: try WorkflowDigest.encode(f.plan), as: UTF8.self))
        let input = try export.contextInput
        let packet = try WorkflowContextPacket(projectID: f.project.id, workflowID: f.plan.workflowID, attemptID: UUID(), role: .review,
            planDigest: f.plan.digest, goal: "synthetic review", instructionVersion: 1, testConfigurationVersion: 1,
            instructions: [.init(id: "required", version: 1, text: "Review every changed path")], artifacts: [a.reference],
            requirements: [.init(input: plan, kind: .plan, required: true), try export.requirement], inputs: [plan, input])
        #expect(try packet.validatedPrompt().contains(a.commitOID))
    }
}

struct WorkflowArtifactFixture {
    let root: URL
    let repo: URL
    let storage: URL
    let locks: URL
    let project: WorkflowProject
    let plan: WorkflowPlanVersion
    let base: String
    static func make(includeJoin: Bool = true) async throws -> Self {
        let root = URL(fileURLWithPath: RuntimePath.canonical(FileManager.default.temporaryDirectory))
            .appendingPathComponent("ploc-workflow-artifact-\(UUID())")
        let repo = root.appendingPathComponent("repo")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        try FileManager.default.createDirectory(at: repo, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        let workflow = UUID(), a = UUID(), b = UUID(), c = UUID(), d = UUID()
        let plan = try WorkflowPlanVersion(workflowID: workflow, version: 1, steps: [
            .init(id: a, role: .implementation, allowedPaths: ["a.txt", "shared.txt"], validationIDs: ["test"]),
            .init(id: b, role: .implementation, dependencies: [a], allowedPaths: ["b.txt", "shared.txt"], validationIDs: ["test"]),
            .init(id: c, role: .implementation, dependencies: [a], allowedPaths: ["c.txt", "shared.txt"], validationIDs: ["test"]),
            .init(id: d, role: .implementation, dependencies: [b, c], allowedPaths: ["d.txt"], validationIDs: ["test"])].prefix(includeJoin ? 4 : 3).map { $0 })
        let project = WorkflowProject(repositoryIdentity: repo.path, targetRef: "refs/heads/main", isSynthetic: true)
        let initial = Self(root: root, repo: repo, storage: root.appendingPathComponent("artifacts"), locks: root.appendingPathComponent("locks"), project: project, plan: plan, base: "")
        try await initial.git(["init", "-q", "-b", "main"])
        try Data("base\n".utf8).write(to: repo.appendingPathComponent("shared.txt"))
        try await initial.git(["add", "."])
        try await initial.git(["-c", "user.name=Fixture", "-c", "user.email=fixture@example.invalid", "-c", "core.hooksPath=/dev/null", "commit", "-qm", "base"])
        return Self(root: root, repo: repo, storage: initial.storage, locks: initial.locks, project: project, plan: plan, base: try await initial.git(["rev-parse", "HEAD"]))
    }
    func manager() async throws -> WorkflowArtifacts {
        try await WorkflowArtifacts.openSynthetic(project: project, plan: plan, repository: repo, directory: storage, lockDirectory: locks)
    }
    func dispatch(_ index: Int, parents: [UUID] = []) -> WorkflowDispatch {
        let attempt = WorkflowAttempt(stepID: plan.steps[index].id, planID: plan.id, provider: .codex, role: .implementation)
        return .init(workflowID: plan.workflowID, projectID: project.id, planDigest: plan.digest, attempt: attempt,
            reservation: .init(attemptID: attempt.id, inputArtifactIDs: parents, scheduledAt: Date(), deadline: Date().addingTimeInterval(60), ordinal: UInt64(index + 1)))
    }
    func complete(_ manager: WorkflowArtifacts, index: Int, parents: [UUID] = [], path: String, text: String) async throws -> WorkflowCodeArtifact {
        let dispatch = dispatch(index, parents: parents), space = try await manager.prepare(dispatch)
        try Data(text.utf8).write(to: space.directory.appendingPathComponent(path))
        return try await manager.finalize(attemptID: dispatch.attempt.id)
    }
    @discardableResult func git(_ args: [String], at directory: URL? = nil) async throws -> String {
        let r = try await BoundedCommand.run(executable: URL(fileURLWithPath: "/usr/bin/git"), arguments: args, directory: directory ?? repo,
            environment: ["PATH": "/usr/bin:/bin", "GIT_CONFIG_NOSYSTEM": "1", "GIT_CONFIG_GLOBAL": "/dev/null", "LC_ALL": "C"])
        guard r.exitCode == 0 && !r.truncated else { throw AgentRuntimeError.message(r.stderr) }
        return r.stdout.trimmingCharacters(in: .newlines)
    }
    func remove() { try? FileManager.default.removeItem(at: root) }
}
