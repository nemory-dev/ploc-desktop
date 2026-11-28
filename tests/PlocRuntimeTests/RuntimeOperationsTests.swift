import CSQLite
import Darwin
import Foundation
import PlocCore
import PlocRuntimeProtocol
import Testing
@testable import PlocRuntime

@Suite(.serialized) struct RuntimeOperationsTests {
    @Test func eachLostReplyKeepsItsOwnIDAfterAnotherExplicitCommand() async throws {
        let f = try await OperationsFixture(); defer { f.runtime.remove() }
        var task = AgentTask(workspace: f.repo.path, goal: "synthetic", provider: .codex)
        task.runs[0].state = .needsReview
        try await AgentTaskStore(directory: f.legacy).save([task])
        let engine = try await f.open()
        let client = RuntimeWorkspaceClient(host: RuntimeClientFaultHost(base:
            RuntimeOperationsHost(workspace: engine, repositories: [:]), loseReply: true))
        var failures: [RuntimeWorkspaceCommandFailure] = []
        for _ in 0..<2 {
            do { _ = try await client.perform(.refresh(taskID: task.id, runID: task.runs[0].id)) }
            catch let error as RuntimeWorkspaceCommandFailure { failures.append(error) }
        }
        #expect(failures.count == 2)
        let first = try #require(failures.first); let second = try #require(failures.last)
        #expect(first.commandID != second.commandID)
        #expect(await client.lastCommandID == second.commandID)
        #expect(try await client.host.queryReceipt(first.commandID).delivery == .observed)
        #expect(try await client.host.queryReceipt(second.commandID).delivery == .observed)
        #expect(try await engine.state().snapshot.runs.isEmpty)
        #expect(await engine.shutdown())
    }
    @Test func largeRuntimeSnapshotCannotBlockPagedUIOrNewCommandScope() async throws {
        let f = try await OperationsFixture(); defer { f.runtime.remove() }
        let journal = try RuntimeJournal(directory: f.store)
        for _ in 0..<12 {
            let command = RuntimeCommand(kind: .startTask)
            var run = RuntimeRunSnapshot(commandID: command.commandID, goal: String(repeating: "g", count: 100_000))
            _ = try journal.accept(command, hash: "synthetic", run: run, isNew: true)
            run.state = .exited; try journal.transition(run, delivery: .observed)
        }
        journal.close()
        let selected = f.repo.appendingPathComponent("nested", isDirectory: true)
        try FileManager.default.createDirectory(at: selected, withIntermediateDirectories: false,
            attributes: [.posixPermissions: 0o700])
        let evidence = f.repo.appendingPathComponent("root-evidence.txt")
        try Data("root-only synthetic evidence\n".utf8).write(to: evidence)
        let engine = try await f.open()
        let facade = RuntimeOperationsHost(workspace: engine, repositories: [f.repositoryID: selected])
        let listener = RuntimeXPCListener(host: facade, policy: .init(expectedUID: getuid(), signatureCheck: { _ in true }))
        defer { listener.invalidate() }
        let transport = RuntimeXPCClient(endpoint: listener.endpoint); defer { transport.invalidate() }
        _ = try await transport.handshake(protocolMajor: RuntimeLimits.protocolMajor)
        await #expect(throws: RuntimeFailure.payloadTooLarge) { try await transport.snapshot() }
        let client = RuntimeWorkspaceClient(host: transport)
        #expect(try await client.state().snapshot.runs.count == 12)
        let receipt = try await client.perform(.start(repositoryID: f.repositoryID, goal: "synthetic", provider: .codex, excluding: []))
        let finished = try await f.finished(engine)
        #expect(try await client.queryLastReceipt().commandID == receipt.commandID)
        #expect(finished.snapshot.runs.filter { $0.goal.utf8.count == 100_000 }.count == 12)
        let task = try #require(finished.tasks.first { $0.runs.contains { $0.id == receipt.runID } })
        #expect(task.workspace == f.repo.path)
        #expect(task.runs.first?.before?.diff.contains("root-only synthetic evidence") == true)
        #expect(try String(contentsOf: f.repo.appendingPathComponent("effect"), encoding: .utf8) == "x")
        #expect(await engine.shutdown())
    }
    @Test func scopedClientsShareOneHandshakeAndRegistrationRemainsLocal() async throws {
        let f = try await OperationsFixture(); defer { f.runtime.remove() }
        let engine = try await f.open()
        let facade = RuntimeOperationsHost(workspace: engine, repositories: [:])
        let registered = try await facade.registerRepository(f.repo)
        #expect(try await facade.registerRepository(f.repo) == registered)
        let alias = f.runtime.root.appendingPathComponent("alias")
        try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: f.repo)
        await #expect(throws: RuntimeFailure.invalidScope) { try await facade.registerRepository(alias) }
        let transport = RuntimeClientFaultHost(base: facade)
        let root = RuntimeWorkspaceClient(host: transport)
        _ = try await root.state()
        let first = await root.scoped(.single); let second = await root.scoped(.single)
        _ = try await first.state(); _ = try await second.state()
        #expect(await transport.handshakes == 1)
        #expect(await engine.shutdown())
    }
    @Test func clientLostReplyOnlyQueriesOriginalReceiptAndNeverExecutesTwice() async throws {
        let f = try await OperationsFixture(); defer { f.runtime.remove() }
        let engine = try await f.open()
        let facade = RuntimeOperationsHost(workspace: engine, repositories: [f.repositoryID: f.repo])
        let fault = RuntimeClientFaultHost(base: facade, loseReply: true)
        let client = RuntimeWorkspaceClient(host: fault)
        var failedID: UUID?
        do { _ = try await client.perform(.start(repositoryID: f.repositoryID, goal: "synthetic", provider: .codex, excluding: [])) }
        catch let error as RuntimeWorkspaceCommandFailure {
            failedID = error.commandID; #expect(error.failure == .connectionLost)
        }
        catch { Issue.record("failure must carry the original command ID, got: \(error)") }
        #expect(failedID != nil)
        _ = try await f.finished(engine)
        let receipt = try await client.queryLastReceipt()
        let sentID = await client.lastCommandID
        #expect(receipt.commandID == sentID)
        #expect(receipt.commandID == failedID)
        #expect(await fault.commands == [receipt.commandID])
        #expect(try await client.state().tasks.count == 1)
        #expect(try String(contentsOf: f.repo.appendingPathComponent("effect"), encoding: .utf8) == "x")
        #expect(await engine.shutdown())
    }
    @Test func clientRejectsNonProgressingPagesWithoutPublishingPartialDocuments() async throws {
        let f = try await OperationsFixture(); defer { f.runtime.remove() }
        var task = AgentTask(workspace: f.repo.path, goal: "synthetic", provider: .codex)
        task.runs[0].state = .needsReview; task.runs[0].output = String(repeating: "x", count: 900_000)
        try await AgentTaskStore(directory: f.legacy).save([task])
        let engine = try await f.open()
        let facade = RuntimeOperationsHost(workspace: engine, repositories: [:])
        let client = RuntimeWorkspaceClient(host: RuntimeClientFaultHost(base: facade, repeatPage: true))
        await #expect(throws: RuntimeFailure.malformed) { try await client.state() }
        #expect(await engine.shutdown())
    }
    @Test(arguments: [false, true]) func workspaceClientReadsExactLargeDocumentsAndKeepsOriginalCommand(useXPC: Bool) async throws {
        let f = try await OperationsFixture(); defer { f.runtime.remove() }
        var task = AgentTask(workspace: f.repo.path, goal: "client", provider: .codex)
        task.runs[0].state = .needsReview; task.runs[0].output = String(repeating: "증거/", count: 150_000)
        ExperienceLearning.prepare(task: &task, runID: task.runs[0].id)
        try await AgentTaskStore(directory: f.legacy).save([task])
        let engine = try await f.open()
        let facade = RuntimeOperationsHost(workspace: engine, repositories: [f.repositoryID: f.repo])
        let listener = useXPC ? RuntimeXPCListener(host: facade, policy: .init(expectedUID: getuid(), signatureCheck: { _ in true })) : nil
        defer { listener?.invalidate() }
        let transport = listener.map { RuntimeXPCClient(endpoint: $0.endpoint) }; defer { transport?.invalidate() }
        let client = RuntimeWorkspaceClient(host: transport.map { $0 as any RuntimeHost } ?? facade)
        let state = try await client.state()
        #expect(state.tasks[0].runs[0].output == task.runs[0].output)
        let draft = try #require(task.experiences?.first)
        let receipt = try await client.perform(.dismiss(taskID: task.id, experienceID: draft.id))
        #expect(await client.lastCommandID == receipt.commandID)
        #expect(try await client.queryLastReceipt() == receipt)
        #expect(try await client.state().tasks[0].experiences?[0].state == .dismissed)
        #expect(await engine.shutdown())
    }
    @Test func pagedWorkspacePreservesLargeUTF8EvidenceAndRejectsStaleOrForeignCursors() async throws {
        let f = try await OperationsFixture(); defer { f.runtime.remove() }
        var task = AgentTask(workspace: f.repo.path, goal: "large exact projection", provider: .codex)
        task.runs[0].state = .needsReview
        task.runs[0].output = String(repeating: "한글/\u{1b}[0m", count: 100_000)
        ExperienceLearning.prepare(task: &task, runID: task.runs[0].id)
        try await AgentTaskStore(directory: f.legacy).save([task])
        let engine = try await f.open()
        let host = RuntimeOperationsHost(workspace: engine, repositories: [f.repositoryID: f.repo])
        var page = try await host.workspacePage(.single, cursor: nil)
        let originalCursor = try #require(page.nextCursor)
        var bytes = page.bytes
        while let cursor = page.nextCursor {
            page = try await host.workspacePage(.single, cursor: cursor)
            #expect(try JSONEncoder().encode(page).count < RuntimeLimits.maxPayload)
            bytes.append(page.bytes)
        }
        let decoded = try JSONDecoder().decode(AgentTask.self, from: bytes)
        #expect(decoded.runs[0].output == task.runs[0].output)
        var foreign = originalCursor; foreign.route = .lane(groupID: UUID(), lane: .codex)
        await #expect(throws: RuntimeFailure.invalidScope) { try await host.workspacePage(.single, cursor: foreign) }
        var invalid = originalCursor; invalid.offset = -1
        await #expect(throws: RuntimeFailure.malformed) { try await host.workspacePage(.single, cursor: invalid) }
        let changed = try await f.command(host, .refresh(taskID: task.id, runID: task.runs[0].id))
        _ = try await host.execute(changed)
        await #expect(throws: RuntimeFailure.staleRevision) { try await host.workspacePage(.single, cursor: originalCursor) }
        #expect(try await engine.state().tasks[0].runs[0].output == task.runs[0].output)
        #expect(await engine.shutdown())
    }
    @Test func oversizedWorkspaceProjectionFailsExplicitlyWithoutTruncatingEvidence() async throws {
        let f = try await OperationsFixture(); defer { f.runtime.remove() }
        var task = AgentTask(workspace: f.repo.path, goal: "large synthetic evidence", provider: .codex)
        task.runs[0].state = .needsReview; task.runs[0].output = String(repeating: "x", count: 900_000)
        try await AgentTaskStore(directory: f.legacy).save([task])
        let engine = try await f.open()
        let host = RuntimeOperationsHost(workspace: engine, repositories: [f.repositoryID: f.repo])
        await #expect(throws: RuntimeFailure.payloadTooLarge) { try await host.workspaceState(.single) }
        let wire = RuntimeWireSession(host: host)
        _ = try await f.call(wire, .init(operation: .handshake))
        #expect(try await f.call(wire, .init(operation: .workspaceState)).failure == .payloadTooLarge)
        #expect(try await engine.state().tasks[0].runs[0].output.utf8.count == 900_000)
        #expect(await engine.shutdown())
    }

    @Test func schemaFiveMigrationPreservesCursorsAndInterruptedOperationIsQueryOnly() async throws {
        let f = try await OperationsFixture(); defer { f.runtime.remove() }
        let journal = try RuntimeJournal(directory: f.store)
        let lowLevel = RuntimeCommand(kind: .startTask)
        var run = RuntimeRunSnapshot(commandID: lowLevel.commandID, goal: "synthetic")
        _ = try journal.accept(lowLevel, hash: "original", run: run, isNew: true)
        run.state = .exited
        try journal.transition(run, delivery: .observed, output: [(.stdout, Data("한글\u{1b}[0m".utf8))])
        let cursor = try journal.snapshot().eventSequence
        journal.close()
        try f.sql("""
            CREATE TABLE events_v5(sequence INTEGER PRIMARY KEY AUTOINCREMENT, run_id TEXT NOT NULL REFERENCES runs(id), payload BLOB NOT NULL);
            INSERT INTO events_v5 SELECT sequence,run_id,payload FROM events;
            DROP TABLE events; ALTER TABLE events_v5 RENAME TO events; CREATE INDEX events_run ON events(run_id);
            DROP TABLE operation_receipts; DROP TABLE parallel_confirmations; PRAGMA user_version=5;
            """)
        let host = try InProcessRuntimeHost(syntheticDirectory: f.store,
            execution: SyntheticRuntimeExecution(launcher: f.runtime.launcher, executable: f.script, directory: f.repo))
        #expect(try await host.snapshot().eventSequence == cursor)
        let bytes = try await host.events(after: 0).events.compactMap(\.bytes).reduce(into: Data()) { $0.append($1) }
        #expect(bytes == Data("한글\u{1b}[0m".utf8))
        #expect(try await host.queryReceipt(lowLevel.commandID).payloadHash == "original")
        let snapshot = try await host.snapshot()
        let command = RuntimeCommand(kind: .parallelOperation, storageID: snapshot.storageID, serviceEpoch: host.serviceEpoch,
            workspaceID: snapshot.workspaceID, expectedRevision: snapshot.revision,
            parallelMutation: .create(repositoryID: f.repositoryID, codexGoal: "A", claudeGoal: "B"))
        let accepted = try await host.beginParallelOperation(command, groupID: command.commandID)
        #expect(accepted.delivery == .dispatching && accepted.eventSequence > cursor)
        await host.shutdown()
        let reopened = try InProcessRuntimeHost(syntheticDirectory: f.store,
            execution: SyntheticRuntimeExecution(launcher: f.runtime.launcher, executable: f.script, directory: f.repo))
        let uncertain = try await reopened.queryReceipt(command.commandID)
        #expect(uncertain.delivery == .unknown)
        #expect(uncertain.acceptedRevision == accepted.acceptedRevision && uncertain.groupID == command.commandID)
        #expect(try await reopened.inspectOperation(command).receipt == uncertain)
        #expect(try await reopened.snapshot().runs.count == 1)
        #expect(!FileManager.default.fileExists(atPath: f.repo.appendingPathComponent("effect").path))
        await reopened.shutdown()
    }

    @Test(arguments: [false, true]) func wireResumeReviewFixAndFeedbackKeepExactTaskAndSessionBindings(useXPC: Bool) async throws {
        let f = try await OperationsFixture(); defer { f.runtime.remove() }
        try await f.runtime.grant([f.script]) {
            let engine = try await f.open(sessions: true)
            let facade = RuntimeOperationsHost(workspace: engine, repositories: [f.repositoryID: f.repo])
            let listener = useXPC ? RuntimeXPCListener(host: facade, policy: .init(expectedUID: getuid(), signatureCheck: { _ in true })) : nil
            defer { listener?.invalidate() }
            let client = listener.map { RuntimeXPCClient(endpoint: $0.endpoint) }
            defer { client?.invalidate() }
            if let client { _ = try await client.handshake(protocolMajor: RuntimeLimits.protocolMajor) }
            let host: any RuntimeHost = client.map { $0 as any RuntimeHost } ?? facade
            func perform(_ mutation: RuntimeWorkspaceMutation) async throws -> RuntimeReceipt {
                do { return try await host.execute(f.command(host, mutation)) }
                catch { Issue.record("\(mutation.kind.rawValue) via XPC=\(useXPC): \(error)"); throw error }
            }
            let first = try await perform(.start(repositoryID: f.repositoryID, goal: "synthetic", provider: .codex, excluding: []))
            var state = try await f.finished(engine)
            #expect(state.snapshot.runs[0].state == .exited, "fixture preparation: \(state.snapshot.runs[0].responseNotice ?? "no notice")")
            let taskID = try #require(first.taskID)
            let session = state.tasks[0].runs[0].sessionID
            let resumed = try await perform(.resume(taskID: taskID, runID: first.runID, request: "synthetic follow-up"))
            state = try await f.finished(engine)
            #expect(state.tasks[0].runs.last?.sessionID == session)
            let review = try await perform(.review(taskID: taskID, runID: resumed.runID))
            state = try await f.finished(engine)
            #expect(state.tasks[0].runs.last?.effectivePurpose == .review)
            #expect(state.tasks[0].runs.last?.provider == .claude)
            let unconfirmed = try await f.command(host, .fix(taskID: taskID, runID: review.runID, feedback: "", confirmed: false))
            await #expect(throws: RuntimeFailure.notReady) { try await host.execute(unconfirmed) }
            let fixed = try await perform(.fix(taskID: taskID, runID: review.runID, feedback: "synthetic", confirmed: true))
            state = try await f.finished(engine)
            #expect(state.tasks[0].runs.count == 4)
            #expect(state.tasks[0].runs.last?.effectivePurpose == .fix && state.tasks[0].runs.last?.sessionID == session)
            let refresh = try await f.command(host, .refresh(taskID: taskID, runID: fixed.runID))
            _ = try await host.execute(refresh)
            #expect(try await host.execute(refresh).delivery == .observed)
            let draft = try #require(state.tasks[0].experiences?.first)
            _ = try await perform(.confirm(taskID: taskID, experienceID: draft.id, judgment: "synthetic", condition: "synthetic", reason: "evidence"))
            let second = try await perform(.start(repositoryID: f.repositoryID, goal: "synthetic", provider: .codex, excluding: []))
            state = try await f.finished(engine)
            let reuse = try #require(state.tasks.first(where: { $0.id == second.taskID })?.runs[0].experienceContext?.uses.first)
            _ = try await perform(.resume(taskID: try #require(second.taskID), runID: second.runID, request: "synthetic next run"))
            _ = try await f.finished(engine)
            let feedback = try await f.command(host, .feedback(taskID: try #require(second.taskID), runID: second.runID, experienceID: reuse.id, value: .notApplicable))
            let feedbackReceipt = try await host.execute(feedback)
            #expect(feedbackReceipt.runID == second.runID)
            #expect(try await host.execute(feedback) == feedbackReceipt)
            state = try await engine.state()
            #expect(state.tasks.first(where: { $0.id == second.taskID })?.runs[0].experienceContext?.uses.first?.feedback == .notApplicable)
            #expect(try await host.snapshot().runs.count == 6)
            #expect(await engine.shutdown())
        }
    }

    @Test func importedExperienceMutationCommitsWithReceiptAndReplayDoesNotEditTwice() async throws {
        let f = try await OperationsFixture(); defer { f.runtime.remove() }
        var task = AgentTask(workspace: f.repo.path, goal: "synthetic", provider: .codex)
        task.runs[0].state = .needsReview; task.runs[0].appendOutput("synthetic evidence")
        ExperienceLearning.prepare(task: &task, runID: task.runs[0].id)
        let draft = try #require(task.experiences?.first)
        var later = AgentRun(provider: .claude); later.state = .needsReview; later.appendOutput("later evidence")
        task.runs.append(later)
        try await AgentTaskStore(directory: f.legacy).save([task])
        let original = try Data(contentsOf: f.legacy.appendingPathComponent("tasks.json"))
        let engine = try await f.open()
        let host = RuntimeOperationsHost(workspace: engine, repositories: [f.repositoryID: f.repo])
        let command = try await f.command(host, .confirm(taskID: task.id, experienceID: draft.id,
            judgment: "판단", condition: "조건", reason: "근거"))
        do {
            let receipt = try await host.execute(command)
            #expect(receipt.commandID == command.commandID && receipt.taskID == task.id)
            #expect(receipt.runID == task.runs[0].id && receipt.delivery == .observed)
            #expect(try await host.execute(command) == receipt)
            #expect(try await engine.state().tasks[0].experiences?[0].revision == 1)
            #expect(try await host.snapshot().runs.isEmpty) // Imported evidence is not a fabricated execution.
            let before = try await host.snapshot()
            let rejected = try await f.command(host, .dismiss(taskID: task.id, experienceID: draft.id))
            try f.sql("CREATE TRIGGER reject_edit BEFORE INSERT ON workspace_tasks BEGIN SELECT RAISE(ABORT,'synthetic'); END")
            await #expect(throws: RuntimeFailure.storageBlocked) { try await host.execute(rejected) }
            #expect(try await engine.state().tasks[0].experiences?[0].state == .confirmed)
            #expect(try await host.snapshot().revision == before.revision)
            #expect(try await host.snapshot().eventSequence == before.eventSequence)
            await #expect(throws: RuntimeFailure.notFound) { try await host.queryReceipt(rejected.commandID) }
        } catch { _ = await engine.shutdown(); throw error }
        #expect(try Data(contentsOf: f.legacy.appendingPathComponent("tasks.json")) == original)
        #expect(await engine.shutdown())
    }

    @Test func wireStartBindsOriginalCommandAndRetryAcrossRestartDoesNotExecuteAgain() async throws {
        let f = try await OperationsFixture(); defer { f.runtime.remove() }
        try await f.runtime.grant([f.script]) {
            let engine = try await f.open()
            let host = RuntimeOperationsHost(workspace: engine, repositories: [f.repositoryID: f.repo])
            let wire = RuntimeWireSession(host: host)
            _ = try await f.call(wire, .init(operation: .handshake))
            let command = try await f.command(host, .start(repositoryID: f.repositoryID, goal: "synthetic", provider: .codex, excluding: []))
            let reply = try await f.call(wire, .init(operation: .execute, command: command))
            #expect(reply.failure == nil)
            guard let receipt = reply.receipt else { #expect(Bool(false), "high-level start must produce a receipt"); _ = await engine.shutdown(); return }
            #expect(receipt.commandID == command.commandID)
            let state = try await f.finished(engine)
            #expect(state.tasks.count == 1 && state.tasks[0].runs[0].id == receipt.runID)
            #expect(state.snapshot.runs[0].commandID == command.commandID)
            let replay = try await f.call(wire, .init(operation: .execute, command: command))
            #expect(replay.receipt?.commandID == receipt.commandID && replay.receipt?.runID == receipt.runID)
            #expect(replay.receipt?.acceptedRevision == receipt.acceptedRevision)
            var changed = command
            changed.workspaceMutation = .start(repositoryID: f.repositoryID, goal: "changed", provider: .codex, excluding: [])
            #expect(try await f.call(wire, .init(operation: .execute, command: changed)).failure == .conflict)
            let projection = try await f.call(wire, .init(operation: .workspaceState))
            #expect(projection.workspace?.tasks.count == 1)
            #expect(await engine.shutdown())
            let reopened = try await f.open()
            let next = RuntimeOperationsHost(workspace: reopened, repositories: [f.repositoryID: f.repo])
            #expect(try await next.execute(command).runID == receipt.runID)
            #expect(try await next.snapshot().runs.count == 1)
            #expect(try String(contentsOf: f.repo.appendingPathComponent("effect"), encoding: .utf8) == "x")
            #expect(await reopened.shutdown())
        }
    }

    @Test func staleScopeAndStorageFailureBeforeAcceptanceNeverSendGO() async throws {
        let f = try await OperationsFixture(); defer { f.runtime.remove() }
        try await f.runtime.grant([f.script]) {
            let engine = try await f.open()
            let host = RuntimeOperationsHost(workspace: engine, repositories: [f.repositoryID: f.repo])
            let command = try await f.command(host, .start(repositoryID: f.repositoryID, goal: "atomic", provider: .codex, excluding: []))
            var stale = command; stale.expectedRevision = 999
            await #expect(throws: RuntimeFailure.staleRevision) { try await host.execute(stale) }
            stale = command; stale.workspaceID = UUID()
            await #expect(throws: RuntimeFailure.invalidScope) { try await host.execute(stale) }
            stale = command; stale.workspaceMutation = .start(repositoryID: UUID(), goal: "unregistered", provider: .codex, excluding: [])
            await #expect(throws: RuntimeFailure.invalidScope) { try await host.execute(stale) }
            try f.sql("CREATE TRIGGER fail_binding BEFORE INSERT ON workspace_runs BEGIN SELECT RAISE(ABORT,'synthetic disk failure'); END")
            await #expect(throws: RuntimeFailure.storageBlocked) { try await host.execute(command) }
            #expect(try await host.snapshot().runs.isEmpty)
            #expect(try await engine.state().tasks.isEmpty)
            #expect(try await host.events(after: 0).events.isEmpty)
            await #expect(throws: RuntimeFailure.notFound) { try await host.queryReceipt(command.commandID) }
            #expect(!FileManager.default.fileExists(atPath: f.repo.appendingPathComponent("effect").path))
            #expect(await engine.shutdown())
        }
    }

    @Test func anonymousXPCUsesSameWorkspaceContractAndCannotChooseAFile() async throws {
        let f = try await OperationsFixture(); defer { f.runtime.remove() }
        let engine = try await f.open()
        let host = RuntimeOperationsHost(workspace: engine, repositories: [f.repositoryID: f.repo])
        let listener = RuntimeXPCListener(host: host, policy: .init(expectedUID: getuid(), signatureCheck: { _ in true }))
        defer { listener.invalidate() }
        let client = RuntimeXPCClient(endpoint: listener.endpoint); defer { client.invalidate() }
        let handshake = try await client.handshake(protocolMajor: RuntimeLimits.protocolMajor)
        #expect(handshake.capabilities.contains(.workspaceOperations))
        #expect(!handshake.capabilities.contains(.syntheticExecution))
        #expect(try await client.workspaceState(.single).tasks.isEmpty)
        await #expect(throws: RuntimeFailure.invalidScope) { try await client.workspaceState(.lane(groupID: UUID(), lane: .codex)) }
        #expect(await engine.shutdown())
    }
}

struct OperationsFixture {
    let runtime: RuntimeFixture
    let repo: URL; let legacy: URL; let store: URL; let locks: URL; let script: URL
    let repositoryID = UUID()
    init() async throws {
        runtime = try RuntimeFixture()
        repo = runtime.root.appendingPathComponent("repo"); legacy = runtime.root.appendingPathComponent("legacy")
        store = runtime.root.appendingPathComponent("store"); locks = runtime.root.appendingPathComponent("shared-locks")
        for url in [repo, legacy, store] { try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700]) }
        script = repo.appendingPathComponent("fixture.sh")
        try Data("#!/bin/sh\nprintf x >> effect\nprintf 'synthetic response\\n'\n".utf8).write(to: script)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: script.path)
        try Data("effect\n".utf8).write(to: repo.appendingPathComponent(".gitignore"))
        _ = try await BoundedCommand.run(executable: URL(fileURLWithPath: "/usr/bin/git"), arguments: ["init", "-q"], directory: repo)
    }
    func open(sessions: Bool = false) async throws -> RuntimeWorkspaceEngine {
        let launcher = runtime.launcher; let script = script
        return try await RuntimeWorkspaceEngine(syntheticDirectory: store, legacyDirectory: legacy, lockDirectory: locks) { path, run, _ in
            OperationsExecution(base: .init(launcher: launcher, executable: script, directory: URL(fileURLWithPath: path)),
                session: sessions ? (run.sessionID ?? run.provider.rawValue + "-synthetic-session") : nil,
                allowed: Set([launcher, script].map { RuntimePath.canonical($0) }))
        }
    }
    func command(_ host: any RuntimeHost, _ mutation: RuntimeWorkspaceMutation) async throws -> RuntimeCommand {
        let snapshot = try await host.snapshot(); let health = try await host.health()
        return .init(kind: mutation.kind, storageID: snapshot.storageID, serviceEpoch: health.serviceEpoch,
            workspaceID: snapshot.workspaceID, expectedRevision: snapshot.revision, workspaceMutation: mutation)
    }
    func call(_ wire: RuntimeWireSession, _ request: RuntimeRequest) async throws -> RuntimeReply {
        try JSONDecoder().decode(RuntimeReply.self, from: await wire.respond(JSONEncoder().encode(request)))
    }
    func finished(_ engine: RuntimeWorkspaceEngine) async throws -> RuntimeWorkspaceState {
        for _ in 0..<500 {
            let state = try await engine.state()
            if state.activeRunID == nil && !state.busy { return state }
            try await Task.sleep(for: .milliseconds(10))
        }
        throw RuntimeFailure.notReady
    }
    func sql(_ statement: String) throws {
        var db: OpaquePointer?
        guard sqlite3_open(store.appendingPathComponent("runtime.sqlite").path, &db) == SQLITE_OK else { throw RuntimeFailure.storageBlocked }
        defer { sqlite3_close(db) }
        guard sqlite3_exec(db, statement, nil, nil, nil) == SQLITE_OK else { throw RuntimeFailure.storageBlocked }
    }
}

private struct OperationsExecution: RuntimeExecution {
    let base: SyntheticRuntimeExecution; let session: String?
    let allowed: Set<String>
    func prepare(runID: UUID, generation: UUID) async throws -> any PreparedRuntimeExecution {
        // XPC handlers do not inherit a test caller's TaskLocal. Grant only these local fixture
        // paths inside the injected synthetic adapter; no capability arrives from the wire.
        try await CommandExecutionPolicy.$allowedTestExecutables.withValue(allowed) {
            OperationsPrepared(base: try await base.prepare(runID: runID, generation: generation), sessionID: session)
        }
    }
}
private struct OperationsPrepared: PreparedRuntimeExecution {
    let base: any PreparedRuntimeExecution; let sessionID: String?
    var identity: RuntimeProcessRecord { base.identity }
    func start() throws { try base.start() }
    func collect() async throws -> RuntimeExecutionResult { try await base.collect() }
    func stop() -> Bool { base.stop() }
}

private actor RuntimeClientFaultHost: RuntimeHost {
    let base: any RuntimeHost
    let loseReply: Bool
    let repeatPage: Bool
    var commands: [UUID] = []
    var handshakes = 0
    init(base: any RuntimeHost, loseReply: Bool = false, repeatPage: Bool = false) {
        self.base = base; self.loseReply = loseReply; self.repeatPage = repeatPage
    }
    func handshake(protocolMajor: Int) async throws -> RuntimeHandshake {
        handshakes += 1; return try await base.handshake(protocolMajor: protocolMajor)
    }
    func health() async throws -> RuntimeHealth { try await base.health() }
    func execute(_ command: RuntimeCommand) async throws -> RuntimeReceipt {
        commands.append(command.commandID)
        let receipt = try await base.execute(command)
        if loseReply { throw RuntimeFailure.connectionLost }
        return receipt
    }
    func queryReceipt(_ commandID: UUID) async throws -> RuntimeReceipt { try await base.queryReceipt(commandID) }
    func snapshot() async throws -> RuntimeSnapshot { try await base.snapshot() }
    func workspaceScope() async throws -> RuntimeWorkspaceScope { try await base.workspaceScope() }
    func events(after sequence: UInt64) async throws -> RuntimeEventPage { try await base.events(after: sequence) }
    func attachTerminal(runID: UUID) async throws -> RuntimeTerminalLease { try await base.attachTerminal(runID: runID) }
    func releaseTerminal(leaseID: UUID) async throws { try await base.releaseTerminal(leaseID: leaseID) }
    func workspacePage(_ route: RuntimeWorkspaceRoute, cursor: RuntimeWorkspaceCursor?) async throws -> RuntimeWorkspacePage {
        let page = try await base.workspacePage(route, cursor: cursor)
        guard repeatPage else { return page }
        return .init(cursor: page.cursor, nextCursor: page.cursor, bytes: page.bytes, documentComplete: false,
            taskCount: page.taskCount, groupCount: page.groupCount, activeRunID: page.activeRunID,
            healthy: page.healthy, busy: page.busy, notice: page.notice)
    }
}
