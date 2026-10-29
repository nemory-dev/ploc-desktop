import CSQLite
import Darwin
import Foundation
import PlocCore
import PlocRuntimeProtocol
import Testing
@testable import PlocRuntime

@Suite(.serialized) struct RemoteAdmissionTests {
    @Test func sameIDAsLocalStartInFlightNeverClaimsAuthoritativeNonacceptance() async throws {
        let f = try ConnectedWorkspaceFixture(); defer { f.remove() }
        try await f.initializeGit()
        let executable = try f.runtime.script("exit 0\n")
        let execution = AdmissionExecution()
        let gate = AdmissionFactoryGate()
        let engine = try await RuntimeLocalWorkspace(storageDirectory: f.storage, repository: f.project,
            launcher: f.runtime.launcher, codex: executable, lockDirectory: f.locks).open(executionFactory: { _, _, _ in
                await gate.wait(); return execution
            })
        let facade = RuntimeOperationsHost(workspace: engine, repositories: [:])
        let repositoryID = try await facade.registerRepository(f.project)
        let scope = try await facade.workspaceScope()
        let command = RuntimeCommand(kind: .startTask, storageID: scope.storageID, serviceEpoch: scope.serviceEpoch,
            workspaceID: scope.workspaceID, expectedRevision: scope.revision,
            workspaceMutation: .start(repositoryID: repositoryID, goal: "synthetic in flight", provider: .codex, excluding: []))
        let local = Task { try await facade.execute(command) }
        try await gate.waitUntilEntered()
        do { _ = try await facade.execute(command, admission: AdmissionProbe()); Issue.record("must reject") }
        catch let failure as RuntimeCommandFailure {
            #expect(failure.code == "workspaceBusy")
            #expect(failure.acceptance == .uncertain)
            #expect(failure.commandID == command.commandID)
        }
        await gate.release()
        let receipt = try await local.value
        #expect(receipt.commandID == command.commandID)
        #expect(try await facade.queryReceipt(command.commandID).commandID == command.commandID)
        #expect(await engine.shutdown())
    }
    @Test func staleSecretEpochAndExistingIDConflictRemainUncertain() async throws {
        try await withRunningHost { host, facade, _, _ in
            var command = try await interruptCommand(host)
            command.kind = .answerApproval; command.serviceEpoch = UUID()
            let (base, _) = try approvalForTest()
            command.approvalAnswer = .init(approvalID: UUID(), scope: base.scope, allow: true, answers: ["secret": "synthetic"])
            do { _ = try await facade.execute(command, admission: AdmissionProbe()); Issue.record("must reject") }
            catch let failure as RuntimeCommandFailure { #expect(failure.code == "staleEpoch"); #expect(failure.acceptance == .uncertain) }
            command = try await interruptCommand(host)
            command.commandID = try #require(try await host.snapshot().runs.first?.commandID)
            do { _ = try await facade.execute(command, admission: AdmissionProbe()); Issue.record("must reject") }
            catch let failure as RuntimeCommandFailure { #expect(failure.code == "conflict"); #expect(failure.acceptance == .uncertain) }
        }
    }
    @Test func deniedInterruptNeverCallsBodyOrStopsOwnedRun() async throws {
        try await withRunningHost { host, facade, execution, _ in
            let command = try await interruptCommand(host)
            let gate = AdmissionProbe(denied: true)
            do { _ = try await facade.execute(command, admission: gate); Issue.record("must reject") }
            catch let failure as RuntimeCommandFailure {
                #expect(failure.code == "accessChanged")
                #expect(failure.acceptance == .rejectedBeforeCommit)
            }
            #expect(gate.bodyCalls == 0)
            #expect(execution.interrupts == 0)
            #expect(execution.stops == 0)
            #expect(try await host.snapshot().runs.first?.state == .running)
            await #expect(throws: RuntimeFailure.notFound) { try await host.queryReceipt(command.commandID) }
        }
    }
    @Test func actualInterruptTransactionFailureIsUncertainAndStopsOwnedRun() async throws {
        try await withRunningHost { host, facade, execution, f in
            let command = try await interruptCommand(host)
            try executeSQL(f.root.appendingPathComponent("runtime.sqlite"), "CREATE TRIGGER refuse_receipt BEFORE INSERT ON receipts BEGIN SELECT RAISE(ABORT,'synthetic'); END")
            let gate = AdmissionProbe()
            do { _ = try await facade.execute(command, admission: gate); Issue.record("must reject") }
            catch let failure as RuntimeCommandFailure {
                #expect(failure.code == "storageBlocked")
                #expect(failure.acceptance == .uncertain)
            }
            #expect(gate.bodyCalls == 1)
            #expect(execution.stops > 0)
        }
    }
    @Test func approvalAdmissionAndAlreadyDecidedReturnCurrentCommandProof() async throws {
        try await withRunningHost { host, facade, _, _ in
            let snapshot = try await host.snapshot()
            let run = try #require(snapshot.runs.first)
            let (base, _) = try approvalForTest()
            var scope = base.scope
            scope.storageID = try #require(snapshot.storageID); scope.workspaceID = try #require(snapshot.workspaceID)
            scope.serviceEpoch = host.serviceEpoch; scope.runID = run.id; scope.runGeneration = run.generation
            let approval = RuntimeApproval(scope: scope, detail: "synthetic", expiresAt: Date().addingTimeInterval(120))
            let writer = AdmissionWriter()
            try await host.registerApproval(approval, writer: writer)
            var command = try await interruptCommand(host)
            command.kind = .answerApproval
            command.approvalAnswer = .init(approvalID: approval.id, scope: scope, allow: true)
            let denied = AdmissionProbe(denied: true)
            do { _ = try await facade.execute(command, admission: denied); Issue.record("must reject") }
            catch let failure as RuntimeCommandFailure { #expect(failure.code == "accessChanged"); #expect(failure.acceptance == .rejectedBeforeCommit) }
            #expect(denied.bodyCalls == 0)
            #expect(await writer.count == 0)
            let admitted = AdmissionProbe()
            let receipt = try await facade.execute(command, admission: admitted)
            #expect(admitted.bodyCalls == 1)
            #expect(receipt.commandID == command.commandID)
            #expect(receipt.commandKind == .answerApproval)
            #expect(receipt.payloadHashScheme == .sha256)
            #expect(receipt.acceptedServiceEpoch == host.serviceEpoch)
            #expect(await writer.count == 1)
            #expect(try await facade.execute(command, admission: AdmissionProbe(denied: true)).commandID == command.commandID)
            var other = command; other.commandID = UUID(); other.expectedRevision = try await host.snapshot().revision
            do { _ = try await facade.execute(other, admission: AdmissionProbe()); Issue.record("must reject") }
            catch let failure as RuntimeCommandFailure {
                #expect(failure.code == "alreadyDecided"); #expect(failure.commandID == other.commandID)
                #expect(failure.acceptance == .rejectedBeforeCommit)
            }
            #expect(await writer.count == 1)
        }
    }
    private func interruptCommand(_ host: InProcessRuntimeHost) async throws -> RuntimeCommand {
        let snapshot = try await host.snapshot()
        return .init(kind: .interruptRun, storageID: snapshot.storageID, serviceEpoch: host.serviceEpoch,
            workspaceID: snapshot.workspaceID, expectedRevision: snapshot.revision, runID: snapshot.runs.first?.id)
    }
    private func withRunningHost(_ body: (InProcessRuntimeHost, RuntimeOperationsHost, AdmissionExecution, RuntimeFixture) async throws -> Void) async throws {
        let f = try RuntimeFixture(); defer { f.remove() }
        let execution = AdmissionExecution()
        let host = try InProcessRuntimeHost(syntheticDirectory: f.root, execution: execution)
        let engine = RuntimeWorkspaceEngine(host: host, workspace: f.root.path, legacyDirectory: f.root,
            lockDirectory: f.root.appendingPathComponent("external-locks"), executionFactory: { _, _, _ in execution }, validateSource: {})
        let facade = RuntimeOperationsHost(workspace: engine, repositories: [:])
        let snapshot = try await host.snapshot()
        _ = try await host.execute(.init(kind: .startTask, storageID: snapshot.storageID, serviceEpoch: host.serviceEpoch,
            workspaceID: snapshot.workspaceID, expectedRevision: snapshot.revision, startTask: .init(goal: "synthetic admission")))
        for _ in 0..<100 {
            if try await host.snapshot().runs.first?.state == .running { break }
            try await Task.sleep(for: .milliseconds(5))
        }
        #expect(try await host.snapshot().runs.first?.state == .running)
        do { try await body(host, facade, execution, f) }
        catch { await host.shutdown(); throw error }
        await host.shutdown()
    }
    @Test func unsupportedRemoteStartHasAuthoritativeBeforeCommitProof() async throws {
        let f = try RuntimeFixture(); defer { f.remove() }
        let host = try InProcessRuntimeHost(syntheticDirectory: f.root,
            execution: SyntheticRuntimeExecution(launcher: f.launcher, executable: URL(fileURLWithPath: "/usr/bin/true"), directory: f.root))
        let engine = RuntimeWorkspaceEngine(host: host, workspace: f.root.path, legacyDirectory: f.root,
            lockDirectory: f.root.appendingPathComponent("external-locks"), executionFactory: { _, _, _ in
                SyntheticRuntimeExecution(launcher: f.launcher, executable: URL(fileURLWithPath: "/usr/bin/true"), directory: f.root)
            }, validateSource: {})
        let facade = RuntimeOperationsHost(workspace: engine, repositories: [:])
        let snapshot = try await host.snapshot()
        let command = RuntimeCommand(kind: .startTask, storageID: snapshot.storageID, serviceEpoch: host.serviceEpoch,
            workspaceID: snapshot.workspaceID, expectedRevision: snapshot.revision, startTask: .init(goal: "blocked"))
        do { _ = try await facade.execute(command, admission: AdmissionFixture()); Issue.record("must reject") }
        catch let failure as RuntimeCommandFailure {
            #expect(failure.code == RuntimeFailure.unsupported.rawValue)
            #expect(failure.commandID == command.commandID)
            #expect(failure.acceptance == .rejectedBeforeCommit)
        }
        #expect(try await host.snapshot().runs.isEmpty)
        await host.shutdown()
    }
}

struct AdmissionFixture: RuntimeCommandAdmission {
    var denied = false
    func commit(_ body: () throws -> RuntimeReceipt) throws -> RuntimeReceipt {
        if denied { throw RuntimeAdmissionDenied.accessChanged }
        return try body()
    }
}

final class AdmissionProbe: RuntimeCommandAdmission, @unchecked Sendable {
    private let lock = NSLock()
    private var calls = 0
    let denied: Bool
    init(denied: Bool = false) { self.denied = denied }
    var bodyCalls: Int { lock.withLock { calls } }
    func commit(_ body: () throws -> RuntimeReceipt) throws -> RuntimeReceipt {
        try lock.withLock {
            if denied { throw RuntimeAdmissionDenied.accessChanged }
            calls += 1
            return try body()
        }
    }
}
final class AdmissionExecution: RuntimeExecution, PreparedRuntimeExecution, @unchecked Sendable {
    private let lock = NSLock()
    private var stopCount = 0
    private var interruptCount = 0
    private var done = false
    var interrupts: Int { lock.withLock { interruptCount } }
    var stops: Int { lock.withLock { stopCount } }
    var identity: RuntimeProcessRecord { .init(pid: 0, pgid: 0, uid: getuid(), startSeconds: 1, startMicroseconds: 0, bootID: "synthetic") }
    func prepare(runID: UUID, generation: UUID) async throws -> any PreparedRuntimeExecution { self }
    func start() throws {}
    func collect() async throws -> RuntimeExecutionResult {
        while !lock.withLock({ done }) { try await Task.sleep(for: .milliseconds(5)) }
        return .init(stdout: Data(), stderr: Data(), exitCode: 0, truncated: false, interrupted: true)
    }
    func interrupt() async { lock.withLock { interruptCount += 1; done = true } }
    func stop() -> Bool { lock.withLock { stopCount += 1; done = true }; return true }
}
actor AdmissionWriter: RuntimeApprovalWriter {
    private(set) var count = 0
    func writeIfCurrent(_ answer: RuntimeApprovalAnswer, approval: RuntimeApproval, claimID: UUID) -> RuntimeReceipt.Delivery { count += 1; return .written }
    func invalidate(runID: UUID, generation: UUID) {}
}
func executeSQL(_ url: URL, _ statement: String) throws {
    var db: OpaquePointer?
    guard sqlite3_open(url.path, &db) == SQLITE_OK else { throw RuntimeFailure.storageBlocked }
    defer { sqlite3_close(db) }
    guard sqlite3_exec(db, statement, nil, nil, nil) == SQLITE_OK else { throw RuntimeFailure.storageBlocked }
}

private actor AdmissionFactoryGate {
    private var entered = false
    private var continuation: CheckedContinuation<Void, Never>?
    func wait() async {
        entered = true
        await withCheckedContinuation { continuation = $0 }
    }
    func waitUntilEntered() async throws {
        for _ in 0..<500 {
            if entered { return }
            try await Task.sleep(for: .milliseconds(5))
        }
        throw RuntimeFailure.notReady
    }
    func release() { continuation?.resume(); continuation = nil }
}
