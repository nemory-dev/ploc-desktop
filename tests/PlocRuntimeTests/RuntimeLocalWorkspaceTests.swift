import Foundation
import PlocCore
import PlocRuntimeProtocol
import Testing
@testable import PlocRuntime

@Suite(.serialized) struct RuntimeLocalWorkspaceTests {
    @Test func freshRegistrationPreservesProjectPermissionsAndReopensSameJournal() async throws {
        let f = try ConnectedWorkspaceFixture(); defer { f.remove() }
        try await f.initializeGit()
        let executable = try f.runtime.script("exit 0\n")
        let legacy = f.runtime.root.appendingPathComponent("tasks.json")
        try Data("legacy-must-not-be-read".utf8).write(to: legacy)
        let config = RuntimeLocalWorkspace(storageDirectory: f.storage, repository: f.project,
            launcher: f.runtime.launcher, codex: executable, lockDirectory: f.locks)
        let engine = try await config.open()
        let first = try await engine.state()
        #expect(first.tasks.isEmpty)
        #expect(first.snapshot.runs.isEmpty)
        #expect(FileManager.default.fileExists(atPath: f.storage.appendingPathComponent("workspace.json").path))
        #expect((try FileManager.default.attributesOfItem(atPath: f.project.path)[.posixPermissions] as? Int) == 0o755)
        await #expect(throws: (any Error).self) { try await config.open() }
        #expect(await engine.shutdown())
        let reopened = try await config.open()
        #expect(try await reopened.state().snapshot.storageID == first.snapshot.storageID)
        #expect(try await reopened.state().snapshot.workspaceID == first.snapshot.workspaceID)
        #expect(try Data(contentsOf: legacy) == Data("legacy-must-not-be-read".utf8))
        #expect(await reopened.shutdown())
    }

    @Test(arguments: ["workspace.json", "workspace-initializing.json"])
    func danglingRegistrationMarkersAreNeverReplaced(_ name: String) async throws {
        let f = try ConnectedWorkspaceFixture(); defer { f.remove() }
        try await f.initializeGit()
        let executable = try f.runtime.script("exit 0\n")
        let marker = f.storage.appendingPathComponent(name)
        try FileManager.default.createSymbolicLink(atPath: marker.path, withDestinationPath: "missing-private-file")
        await #expect(throws: RuntimeFailure.storageBlocked) {
            try await RuntimeLocalWorkspace(storageDirectory: f.storage, repository: f.project,
                launcher: f.runtime.launcher, codex: executable, lockDirectory: f.locks).open()
        }
        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: marker.path) == "missing-private-file")
        #expect(!FileManager.default.fileExists(atPath: f.storage.appendingPathComponent("runtime/runtime.sqlite").path))
    }
    @Test func metadataIDsAndDirectoryIdentityMustMatchOnRestore() async throws {
        let f = try ConnectedWorkspaceFixture(); defer { f.remove() }
        try await f.initializeGit()
        let executable = try f.runtime.script("exit 0\n")
        let config = RuntimeLocalWorkspace(storageDirectory: f.storage, repository: f.project,
            launcher: f.runtime.launcher, codex: executable, lockDirectory: f.locks)
        let engine = try await config.open()
        #expect(await engine.shutdown())
        let restored = try RuntimeLocalWorkspace.restore(storageDirectory: f.storage, lockDirectory: f.locks)
        #expect(restored.repository.path == f.project.path)
        let marker = f.storage.appendingPathComponent("workspace.json")
        let bytes = try Data(contentsOf: marker)
        var metadata = try #require(JSONSerialization.jsonObject(with: bytes) as? [String: Any])
        metadata["workspaceID"] = UUID().uuidString
        try JSONSerialization.data(withJSONObject: metadata).write(to: marker)
        await #expect(throws: RuntimeFailure.storageBlocked) { try await config.open() }
        try bytes.write(to: marker)
        let moved = f.runtime.root.appendingPathComponent("replaced-project")
        try FileManager.default.moveItem(at: f.project, to: moved)
        try FileManager.default.createDirectory(at: f.project, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o755])
        #expect(throws: RuntimeFailure.storageBlocked) {
            try RuntimeLocalWorkspace.restore(storageDirectory: f.storage, lockDirectory: f.locks)
        }
        await #expect(throws: RuntimeFailure.storageBlocked) { try await config.open() }
    }
    @Test func localGoalAndProviderPolicyIsEnforcedBeforeFactoryOrReceipt() async throws {
        let f = try ConnectedWorkspaceFixture(); defer { f.remove() }
        try await f.initializeGit()
        let executable = try f.runtime.script("exit 0\n")
        let execution = AdmissionExecution()
        let engine = try await RuntimeLocalWorkspace(storageDirectory: f.storage, repository: f.project,
            launcher: f.runtime.launcher, codex: executable, lockDirectory: f.locks)
            .open(executionFactory: { _, _, _ in execution })
        await #expect(throws: RuntimeFailure.malformed) {
            try await engine.start(workspace: f.project.path, goal: String(repeating: "x", count: 4097), provider: .codex)
        }
        await #expect(throws: RuntimeFailure.unsupported) {
            try await engine.start(workspace: f.project.path, goal: "synthetic", provider: .claude)
        }
        #expect(try await engine.state().snapshot.runs.isEmpty)
        let facade = RuntimeOperationsHost(workspace: engine, repositories: [:])
        _ = try await facade.registerRepository(f.project)
        await #expect(throws: RuntimeFailure.invalidScope) { try await facade.registerRepository(f.gateway) }
        let id = try await engine.start(workspace: f.project.path, goal: String(repeating: "x", count: 4096), provider: .codex)
        let task = try #require(try await engine.state().tasks.first)
        #expect(task.runs.first?.id == id)
        #expect(task.runs.first?.experienceContext?.uses.isEmpty != false)
        #expect(task.goal.utf8.count == 4096)
        #expect(await engine.shutdown())
    }
    @Test(arguments: [RuntimeLocalWorkspace.InitializationStage.beforeJournal, .beforeMetadata])
    func interruptedInitializationPreservesIntentAndNeverAdoptsPartialStore(_ stage: RuntimeLocalWorkspace.InitializationStage) async throws {
        let f = try ConnectedWorkspaceFixture(); defer { f.remove() }
        try await f.initializeGit()
        let executable = try f.runtime.script("exit 0\n")
        let config = RuntimeLocalWorkspace(storageDirectory: f.storage, repository: f.project,
            launcher: f.runtime.launcher, codex: executable, lockDirectory: f.locks)
        await RuntimeLocalWorkspace.$initializationCheckpoint.withValue({ point in
            if point == stage { throw RuntimeFailure.storageBlocked }
        }) {
            await #expect(throws: RuntimeFailure.storageBlocked) { try await config.open() }
        }
        #expect(FileManager.default.fileExists(atPath: f.storage.appendingPathComponent("workspace-initializing.json").path))
        #expect(!FileManager.default.fileExists(atPath: f.storage.appendingPathComponent("workspace.json").path))
        let database = f.storage.appendingPathComponent("runtime/runtime.sqlite")
        let before = try? Data(contentsOf: database)
        await #expect(throws: RuntimeFailure.storageBlocked) { try await config.open() }
        #expect((try? Data(contentsOf: database)) == before)
    }
    @Test func changedMarkerIDsBlockInputsInAlreadyOpenedEngine() async throws {
        let f = try ConnectedWorkspaceFixture(); defer { f.remove() }
        try await f.initializeGit()
        let executable = try f.runtime.script("exit 0\n")
        let config = RuntimeLocalWorkspace(storageDirectory: f.storage, repository: f.project,
            launcher: f.runtime.launcher, codex: executable, lockDirectory: f.locks)
        let engine = try await config.open()
        let marker = f.storage.appendingPathComponent("workspace.json")
        let bytes = try Data(contentsOf: marker)
        var metadata = try #require(JSONSerialization.jsonObject(with: bytes) as? [String: Any])
        metadata["storageID"] = UUID().uuidString
        try JSONSerialization.data(withJSONObject: metadata).write(to: marker)
        await #expect(throws: RuntimeFailure.storageBlocked) { try await engine.validateSource() }
        try bytes.write(to: marker)
        #expect(await engine.shutdown())
    }
    @Test func replacedProjectBlocksTrustedAndRemoteAnswersButOwnedStopRemainsAvailable() async throws {
        let f = try ConnectedWorkspaceFixture(); defer { f.remove() }
        try await f.initializeGit()
        let executable = try f.runtime.script("exit 0\n")
        let execution = AdmissionExecution()
        let engine = try await RuntimeLocalWorkspace(storageDirectory: f.storage, repository: f.project,
            launcher: f.runtime.launcher, codex: executable, lockDirectory: f.locks).open(executionFactory: { _, _, _ in execution })
        let host = await engine.host
        let id = try await engine.start(workspace: f.project.path, goal: "synthetic source", provider: .codex)
        for _ in 0..<100 {
            if try await engine.state().snapshot.runs.first?.state == .running { break }
            try await Task.sleep(for: .milliseconds(5))
        }
        let state = try await engine.state()
        let run = try #require(state.snapshot.runs.first)
        let (base, _) = try approvalForTest()
        var scope = base.scope
        scope.storageID = try #require(state.snapshot.storageID); scope.workspaceID = try #require(state.snapshot.workspaceID)
        scope.serviceEpoch = host.serviceEpoch; scope.runID = id; scope.runGeneration = run.generation
        let approval = RuntimeApproval(scope: scope, detail: "synthetic", expiresAt: Date().addingTimeInterval(120))
        let writer = AdmissionWriter()
        try await host.registerApproval(approval, writer: writer)
        let facade = RuntimeOperationsHost(workspace: engine, repositories: [:])
        let snapshot = try await host.snapshot()
        let command = RuntimeCommand(kind: .answerApproval, storageID: snapshot.storageID, serviceEpoch: host.serviceEpoch,
            workspaceID: snapshot.workspaceID, expectedRevision: snapshot.revision, runID: id,
            approvalAnswer: .init(approvalID: approval.id, scope: scope, allow: true))
        let original = f.runtime.root.appendingPathComponent("original-project")
        try FileManager.default.moveItem(at: f.project, to: original)
        try FileManager.default.createDirectory(at: f.project, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o755])
        await #expect(throws: RuntimeFailure.storageBlocked) { try await facade.execute(command) }
        do { _ = try await facade.execute(command, admission: AdmissionProbe()); Issue.record("must reject") }
        catch let failure as RuntimeCommandFailure { #expect(failure.code == "storageBlocked"); #expect(failure.acceptance == .rejectedBeforeCommit) }
        #expect(await writer.count == 0)
        #expect(try await host.snapshot().runs.first?.state == .running)
        try await engine.stop()
        #expect(execution.interrupts == 1)
        // Restore the selected path for finalization without importing any replacement data.
        try FileManager.default.removeItem(at: f.project)
        try FileManager.default.moveItem(at: original, to: f.project)
        #expect(await engine.shutdown())
    }
    @Test func existingUnmarkedJournalIsNeverAdoptedAsFreshStorage() async throws {
        let f = try ConnectedWorkspaceFixture(); defer { f.remove() }
        try await f.initializeGit()
        let executable = try f.runtime.script("exit 0\n")
        let directory = f.storage.appendingPathComponent("runtime")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        let journal = try RuntimeJournal(directory: directory); journal.close()
        let before = try Data(contentsOf: directory.appendingPathComponent("runtime.sqlite"))
        await #expect(throws: RuntimeFailure.storageBlocked) {
            try await RuntimeLocalWorkspace(storageDirectory: f.storage, repository: f.project,
                launcher: f.runtime.launcher, codex: executable, lockDirectory: f.locks).open()
        }
        #expect(try Data(contentsOf: directory.appendingPathComponent("runtime.sqlite")) == before)
    }
}
