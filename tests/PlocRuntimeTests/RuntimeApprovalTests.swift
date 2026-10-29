import CSQLite
import Foundation
import Testing
import PlocCore
import PlocRuntimeProtocol
@testable import PlocRuntime

@Suite(.serialized) struct RuntimeApprovalTests {
    @Test func approvalReachesOnlyItsOwnedSyntheticChildOnce() async throws {
        let fixture = try RuntimeFixture(); defer { fixture.remove() }
        let executable = try fixture.script("IFS= read -r line\nprintf '%s' \"$line\" > approval-observed.json\nprintf 'SEEN\\n'\n")
        try await fixture.grant([executable]) {
            let execution = ApprovalExecutionFixture(fixture: fixture, executable: executable)
            let host = try InProcessRuntimeHost(syntheticDirectory: fixture.root, execution: execution)
            let initial = try await host.snapshot()
            _ = try await host.execute(.init(kind: .startTask, storageID: initial.storageID, serviceEpoch: host.serviceEpoch,
                workspaceID: initial.workspaceID, expectedRevision: initial.revision, startTask: .init(goal: "owned approval")))
            var snapshot = try await host.snapshot()
            for _ in 0..<500 {
                if snapshot.runs.first?.state == .running { break }
                try await Task.sleep(for: .milliseconds(10)); snapshot = try await host.snapshot()
            }
            let run = try #require(snapshot.runs.first)
            let process = try #require(execution.process)
            let (base, params) = try approvalForTest()
            var scope = base.scope
            scope.storageID = try #require(snapshot.storageID); scope.workspaceID = try #require(snapshot.workspaceID)
            scope.serviceEpoch = host.serviceEpoch; scope.runID = run.id; scope.runGeneration = run.generation
            let approval = RuntimeApproval(scope: scope, detail: base.detail, expiresAt: base.expiresAt)
            let writer = CodexApprovalWriter(sink: OwnedProcessApprovalSink(process: process))
            try await writer.register(approval, canonicalParams: params)
            try await host.registerApproval(approval, writer: writer)
            let command = try await answerCommand(host, approval)
            let receipt = try await host.execute(command)
            for _ in 0..<500 {
                if try await host.snapshot().runs.first?.state.isActive == false { break }
                try await Task.sleep(for: .milliseconds(10))
            }
            #expect(try await host.snapshot().runs.first?.state == .exited)
            let bytes = try Data(contentsOf: fixture.root.appendingPathComponent("approval-observed.json"))
            let observed = try #require(JSONSerialization.jsonObject(with: bytes) as? [String: Any])
            #expect(observed["id"] as? Int == 0)
            #expect((observed["result"] as? [String: Any])?["decision"] as? String == "accept")
            #expect(try await host.execute(command).commandID == receipt.commandID)
            #expect(try await host.queryReceipt(command.commandID).delivery == .written)
            #expect(execution.spawnCount == 1)
            await host.shutdown()
        }
    }
    @Test func concurrentAnswersHaveOneDurableDecisionAndOneFrame() async throws {
        try await withApprovalHost { host, _, sink, _, approval in
            let command = try await answerCommand(host, approval)
            let receipts = try await withThrowingTaskGroup(of: RuntimeReceipt.self) { group in
                for _ in 0..<12 { group.addTask { try await host.execute(command) } }
                var values: [RuntimeReceipt] = []
                for try await value in group { values.append(value) }
                return values
            }
            #expect(Set(receipts.map(\.commandID)).count == 1)
            #expect(sink.output.filter { $0 == 10 }.count == 1)
            #expect(try await host.queryReceipt(command.commandID).delivery == .written)
            var changed = command
            changed.approvalAnswer = .init(approvalID: approval.id, scope: approval.scope, allow: false)
            await #expect(throws: RuntimeFailure.conflict) { try await host.execute(changed) }
            var repeatChoice = command; repeatChoice.commandID = UUID()
            repeatChoice.expectedRevision = try await host.snapshot().revision
            await #expect(throws: RuntimeFailure.alreadyDecided) { try await host.execute(repeatChoice) }
            #expect(sink.output.filter { $0 == 10 }.count == 1)
        }
    }

    @Test func allScopeFieldsAreCheckedBeforeDecision() async throws {
        try await withApprovalHost { host, _, sink, _, approval in
            var scopes: [RuntimeApprovalScope] = []
            func change(_ edit: (inout RuntimeApprovalScope) -> Void) { var s = approval.scope; edit(&s); scopes.append(s) }
            change { $0.storageID = UUID() }; change { $0.serviceEpoch = UUID() }
            change { $0.workspaceID = UUID() }; change { $0.taskID = UUID() }
            change { $0.runID = UUID() }; change { $0.runGeneration = UUID() }
            change { $0.providerConnectionGeneration = UUID() }; change { $0.providerSessionID = "foreign" }
            change { $0.turnID = "foreign" }; change { $0.wireID = .string("0") }
            change { $0.method = "unknown" }; change { $0.targetHash = String(repeating: "b", count: 64) }
            change { $0.approvalRevision += 1 }
            for scope in scopes {
                var command = try await answerCommand(host, approval)
                command.approvalAnswer = .init(approvalID: approval.id, scope: scope, allow: true)
                await #expect(throws: RuntimeFailure.invalidScope) { try await host.execute(command) }
            }
            #expect(sink.output.isEmpty)
            #expect(try await host.snapshot().approvals?.first?.state == .pending)
        }
    }

    @Test func failedDecisionCommitHasNoWriteAndPreservesPendingState() async throws {
        try await withApprovalHost { host, fixture, sink, _, approval in
            let command = try await answerCommand(host, approval)
            try sql(fixture, "CREATE TRIGGER refuse_approval BEFORE UPDATE ON approvals BEGIN SELECT RAISE(ABORT, 'synthetic'); END")
            await #expect(throws: RuntimeFailure.storageBlocked) { try await host.execute(command) }
            #expect(sink.output.isEmpty)
            await #expect(throws: RuntimeFailure.notFound) { try await host.queryReceipt(command.commandID) }
            #expect(try await host.snapshot().approvals?.first?.state == .pending)
        }
    }

    @Test func storageReadFailureStillRevokesBlockedWriterDuringShutdown() async throws {
        try await withApprovalHost { host, fixture, sink, writer, approval in
            sink.limit(0)
            let command = try await answerCommand(host, approval)
            let answer = Task { try await host.execute(command) }
            while await writer.pendingCount == 0 { await Task.yield() }
            try sql(fixture, "DROP TABLE approvals")
            let shutdown = Task { await host.shutdown() }
            try await Task.sleep(for: .milliseconds(40))
            #expect(await writer.pendingCount == 0)
            // Always release a broken implementation so this regression cannot hang the suite.
            await writer.invalidate(runID: approval.scope.runID, generation: approval.scope.runGeneration)
            _ = try? await answer.value
            await shutdown.value
            #expect(sink.output.isEmpty)
            #expect(await host.health().state == .closed)
        }
    }

    @Test func secretAnswersStayOutOfDurableFilesAndEvents() async throws {
        try await withApprovalHost { host, fixture, _, _, base in
            let params = Data(#"{"questions":[{"id":"password","question":"synthetic secret","isSecret":true}],"threadId":"thread","turnId":"turn"}"#.utf8)
            var scope = base.scope
            scope.wireID = .string("secret"); scope.method = "item/tool/requestUserInput"
            scope.targetHash = try RuntimeApprovalHash.target(method: scope.method, canonicalParams: params)
            let approval = RuntimeApproval(scope: scope, detail: "synthetic question",
                questions: [.init(id: "password", text: "synthetic secret", secret: true)], expiresAt: Date().addingTimeInterval(600))
            let sink = ApprovalTestSink(); let writer = CodexApprovalWriter(sink: sink)
            try await writer.register(approval, canonicalParams: params)
            try await host.registerApproval(approval, writer: writer)
            var command = try await answerCommand(host, approval)
            let secret = "SYNTHETIC-SECRET-DO-NOT-PERSIST"
            command.approvalAnswer = .init(approvalID: approval.id, scope: scope, allow: true, answers: ["password": secret])
            let receipt = try await host.execute(command)
            #expect(receipt.delivery == .written)
            #expect(String(decoding: sink.output, as: UTF8.self).contains(secret))
            let events = try JSONEncoder().encode(await host.events(after: 0))
            #expect(!String(decoding: events, as: UTF8.self).contains(secret))
            for name in ["runtime.sqlite", "runtime.sqlite-wal", "runtime.sqlite-shm"] {
                let url = fixture.root.appendingPathComponent(name)
                if FileManager.default.fileExists(atPath: url.path) {
                    #expect(try Data(contentsOf: url).range(of: Data(secret.utf8)) == nil)
                }
            }
            #expect(try await host.execute(command).commandID == receipt.commandID)
        }
    }

    @Test(arguments: [0, 5]) func shutdownInvalidatesBlockedApprovalAndNeverFlushesTail(_ prefix: Int) async throws {
        try await withApprovalHost { host, _, sink, writer, approval in
            sink.limit(prefix)
            let command = try await answerCommand(host, approval)
            let task = Task { try await host.execute(command) }
            while await writer.pendingCount == 0 { await Task.yield() }
            await host.shutdown()
            let receipt = try await task.value
            #expect(receipt.delivery == (prefix == 0 ? .notDispatched : .unknown))
            sink.limit(10000); await writer.flush()
            #expect(sink.output.count == prefix)
        }
    }

    private func answerCommand(_ host: InProcessRuntimeHost, _ approval: RuntimeApproval) async throws -> RuntimeCommand {
        let snapshot = try await host.snapshot()
        return RuntimeCommand(kind: .answerApproval, storageID: snapshot.storageID, serviceEpoch: host.serviceEpoch,
            workspaceID: snapshot.workspaceID, expectedRevision: snapshot.revision, runID: approval.scope.runID,
            approvalAnswer: .init(approvalID: approval.id, scope: approval.scope, allow: true))
    }

    private func withApprovalHost(_ body: (InProcessRuntimeHost, RuntimeFixture, ApprovalTestSink, CodexApprovalWriter, RuntimeApproval) async throws -> Void) async throws {
        let fixture = try RuntimeFixture(); defer { fixture.remove() }
        let script = try fixture.script("exec /bin/sleep 30\n")
        try await fixture.grant([script]) {
            let host = try InProcessRuntimeHost(syntheticDirectory: fixture.root,
                execution: SyntheticRuntimeExecution(launcher: fixture.launcher, executable: script, directory: fixture.root))
            let initial = try await host.snapshot()
            _ = try await host.execute(.init(kind: .startTask, storageID: initial.storageID, serviceEpoch: host.serviceEpoch,
                workspaceID: initial.workspaceID, expectedRevision: initial.revision, startTask: .init(goal: "approval fixture")))
            var snapshot = try await host.snapshot()
            for _ in 0..<500 {
                if snapshot.runs.first?.state == .running { break }
                try await Task.sleep(for: .milliseconds(10)); snapshot = try await host.snapshot()
            }
            let run = try #require(snapshot.runs.first)
            #expect(run.state == .running)
            let (base, params) = try approvalForTest()
            var scope = base.scope
            scope.storageID = try #require(snapshot.storageID); scope.workspaceID = try #require(snapshot.workspaceID)
            scope.serviceEpoch = host.serviceEpoch; scope.runID = run.id; scope.runGeneration = run.generation
            let approval = RuntimeApproval(scope: scope, detail: base.detail, expiresAt: base.expiresAt)
            let sink = ApprovalTestSink(); let writer = CodexApprovalWriter(sink: sink)
            try await writer.register(approval, canonicalParams: params)
            try await host.registerApproval(approval, writer: writer)
            do { try await body(host, fixture, sink, writer, approval) }
            catch { await host.shutdown(); throw error }
            await host.shutdown()
        }
    }

    private func sql(_ fixture: RuntimeFixture, _ statement: String) throws {
        var db: OpaquePointer?
        guard sqlite3_open(fixture.root.appendingPathComponent("runtime.sqlite").path, &db) == SQLITE_OK else { throw RuntimeFailure.storageBlocked }
        defer { sqlite3_close(db) }
        guard sqlite3_exec(db, statement, nil, nil, nil) == SQLITE_OK else { throw RuntimeFailure.storageBlocked }
    }
}

private final class ApprovalExecutionFixture: RuntimeExecution, @unchecked Sendable {
    let fixture: RuntimeFixture
    let executable: URL
    private let lock = NSLock()
    private var child: OwnedProcess?
    private var count = 0
    var process: OwnedProcess? { lock.withLock { child } }
    var spawnCount: Int { lock.withLock { count } }
    init(fixture: RuntimeFixture, executable: URL) { self.fixture = fixture; self.executable = executable }
    func prepare(runID: UUID, generation: UUID) async throws -> any PreparedRuntimeExecution {
        let value = try OwnedProcess.prepareSynthetic(launcher: fixture.launcher, executable: executable, directory: fixture.root, mode: .stdio)
        lock.withLock { child = value; count += 1 }
        return ApprovalPreparedFixture(process: value)
    }
}

private struct ApprovalPreparedFixture: PreparedRuntimeExecution {
    let process: OwnedProcess
    var identity: RuntimeProcessRecord {
        let i = process.identity
        return .init(pid: i.pid, pgid: i.pgid, uid: i.uid, startSeconds: i.start.startSeconds,
                     startMicroseconds: i.start.startMicroseconds, bootID: i.bootID)
    }
    func start() throws { try process.sendGO() }
    func collect() async throws -> RuntimeExecutionResult {
        let output = try await process.collect(timeout: 5)
        return .init(stdout: output.stdout, stderr: output.stderr, exitCode: output.exitCode, truncated: output.truncated)
    }
    func stop() -> Bool { process.close() }
}
