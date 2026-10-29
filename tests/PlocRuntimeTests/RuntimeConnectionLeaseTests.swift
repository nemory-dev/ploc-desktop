import CSQLite
import Foundation
@testable import PlocRuntime
import PlocRuntimeProtocol
import Testing

@Suite(.serialized) struct RuntimeConnectionLeaseTests {
    @Test func disconnectWhileRehandshakeReleasesLeaseCannotReconnectTheOldCall() async throws {
        let host = LeaseReleaseGate()
        let wire = RuntimeWireSession(host: host)
        let handshake = try JSONEncoder().encode(RuntimeRequest(operation: .handshake))
        _ = await wire.respond(handshake)
        _ = await wire.respond(try JSONEncoder().encode(RuntimeRequest(operation: .attachTerminal, identifier: UUID())))
        let pending = Task { await wire.respond(handshake) }
        try await host.waitForRelease()
        await wire.disconnect()
        await host.finishRelease()
        let reply = try JSONDecoder().decode(RuntimeReply.self, from: await pending.value)
        #expect(reply.failure == .connectionLost)
        let health = try JSONDecoder().decode(RuntimeReply.self, from: await wire.respond(
            JSONEncoder().encode(RuntimeRequest(operation: .health))))
        #expect(health.failure == .handshakeRequired)
    }
    @Test func attachStorageFailureReleasesTheUnpublishedLease() async throws {
        let f = try RuntimeFixture(); defer { f.remove() }
        let gate = AttachGate()
        let host = try InProcessRuntimeHost(syntheticDirectory: f.root, execution: AttachExecution(gate: gate))
        let s = try await host.snapshot()
        let receipt = try await host.execute(.init(kind: .startTask, storageID: s.storageID, serviceEpoch: host.serviceEpoch,
            workspaceID: s.workspaceID, expectedRevision: s.revision, startTask: .init(goal: "memory only")))
        for _ in 0..<500 {
            if try await host.snapshot().runs.first?.state == .running { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        let pending = Task { try await host.attachTerminal(runID: receipt.runID) }
        try await gate.waitUntilAttaching()
        var db: OpaquePointer?
        #expect(sqlite3_open(f.root.appendingPathComponent("runtime.sqlite").path, &db) == SQLITE_OK)
        #expect(sqlite3_exec(db, "UPDATE runs SET payload=x'00'", nil, nil, nil) == SQLITE_OK)
        sqlite3_close(db)
        await gate.finishAttach()
        await #expect(throws: RuntimeFailure.storageBlocked) { try await pending.value }
        #expect(await gate.releases == 1)
        #expect(await host.health().state == .storageBlocked)
        await host.shutdown()
    }

}

private actor LeaseReleaseGate: RuntimeHost {
    let epoch = UUID()
    private var releaseStarted = false
    private var releaseWaiter: CheckedContinuation<Void, Never>?
    func handshake(protocolMajor: Int) -> RuntimeHandshake {
        .init(serviceEpoch: epoch, capabilities: [.health, .terminalLeases])
    }
    func health() -> RuntimeHealth { .init(serviceEpoch: epoch, state: .ready) }
    func execute(_ command: RuntimeCommand) throws -> RuntimeReceipt { throw RuntimeFailure.unsupported }
    func queryReceipt(_ commandID: UUID) throws -> RuntimeReceipt { throw RuntimeFailure.unsupported }
    func snapshot() throws -> RuntimeSnapshot { throw RuntimeFailure.unsupported }
    func events(after sequence: UInt64) throws -> RuntimeEventPage { throw RuntimeFailure.unsupported }
    func attachTerminal(runID: UUID) -> RuntimeTerminalLease { .init() }
    func releaseTerminal(leaseID: UUID) async {
        releaseStarted = true
        await withCheckedContinuation { releaseWaiter = $0 }
    }
    func waitForRelease() async throws {
        for _ in 0..<500 {
            if releaseStarted, releaseWaiter != nil { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        throw RuntimeFailure.notReady
    }
    func finishRelease() { releaseWaiter?.resume(); releaseWaiter = nil }
}

// Memory-only adapter to hold the actor hop precisely; no OS PID is signalled.
private struct AttachExecution: RuntimeExecution {
    let gate: AttachGate
    func prepare(runID: UUID, generation: UUID) async throws -> any PreparedRuntimeExecution { AttachPrepared(gate: gate) }
}
private struct AttachPrepared: PreparedRuntimeExecution {
    let gate: AttachGate
    var identity: RuntimeProcessRecord { .init(pid: 0, pgid: 0, uid: 0, startSeconds: 0, startMicroseconds: 0, bootID: "memory-only") }
    var terminal: (any RuntimeTerminalController)? { gate }
    func start() throws {}
    func collect() async throws -> RuntimeExecutionResult {
        try await Task.sleep(for: .seconds(3600))
        throw RuntimeFailure.connectionLost
    }
    func stop() -> Bool { true }
}
private actor AttachGate: RuntimeTerminalController {
    private var attaching = false
    private var waiter: CheckedContinuation<Void, Never>?
    private(set) var releases = 0
    func attach() async -> RuntimeTerminalLease {
        attaching = true
        await withCheckedContinuation { waiter = $0 }
        return .init()
    }
    func release(_ leaseID: UUID) { releases += 1 }
    func validate(_ input: RuntimeTerminalInput) throws { throw RuntimeFailure.unsupported }
    func deliver(_ input: RuntimeTerminalInput) -> RuntimeReceipt.Delivery { .notDispatched }
    func waitUntilAttaching() async throws {
        for _ in 0..<500 {
            if attaching, waiter != nil { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        throw RuntimeFailure.notReady
    }
    func finishAttach() { waiter?.resume(); waiter = nil }
}
