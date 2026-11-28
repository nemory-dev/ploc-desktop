import Darwin
import Foundation
import Testing
import PlocCore
import PlocRuntime
import PlocRuntimeProtocol
@testable import PlocRuntimeSpike

@Suite(.serialized)
struct RuntimeSpikeDrainTests {
    @Test func admissionStopsBeforeExistingConnectionReceivesDrainACK() async throws {
        let fixture = try DrainFixture()
        defer { fixture.remove() }
        let client = fixture.client()
        defer { client.invalidate() }
        let handshake = try await client.call("handshake")
        let held = try await client.call("hold-true")
        let child = try #require(await fixture.state.child)
        defer { child.close() }
        #expect(held.childPID == child.identity.pid)
        let drain = Task { try await client.call("drain") }
        defer { drain.cancel() }
        try await waitFor { fixture.gate.entered }
        let accepted = fixture.server.acceptedConnectionCount
        let late = fixture.client()
        defer { late.invalidate() }
        await #expect(throws: (any Error).self) { try await late.call("handshake", timeout: 0.2) }
        #expect(fixture.server.acceptedConnectionCount == accepted)
        #expect(kill(child.identity.pid, 0) == 0)
        #expect(child.openDescriptorCount > 0)
        #expect(!fixture.events.operations.contains("drain"))
        fixture.gate.release()
        let ack = try await drain.value
        #expect(handshake.helperLifetime != nil)
        #expect(ack.helperLifetime == handshake.helperLifetime)
        #expect(ack.helperLifetime == fixture.state.helperLifetime)
        #expect(ack.ok && ack.operation == "drain" && ack.detail == "drained-no-owned-child")
        #expect(child.openDescriptorCount == 0)
        #expect(kill(child.identity.pid, 0) == -1 && errno == ESRCH)
        #expect(fixture.events.operations.contains("drain"))
        await #expect(throws: (any Error).self) { try await client.call("handshake") }
        await #expect(throws: (any Error).self) { try await client.call("drain") }
        #expect(fixture.events.operations.filter { $0 == "drain" }.count == 1)
        fixture.server.invalidate()
        fixture.server.invalidate()
        client.invalidate()
        client.invalidate()
    }

    @Test(arguments: ["close", "evidence"])
    func drainFailureNeverReturnsSuccessAndStillReapsChild(failure: String) async throws {
        let fixture = try DrainFixture(failure: failure)
        defer { fixture.remove() }
        let client = fixture.client()
        defer { client.invalidate() }
        _ = try await client.call("handshake")
        _ = try await client.call("hold-true")
        let child = try #require(await fixture.state.child)
        defer { child.close() }
        let drain = Task { try await client.call("drain") }
        try await waitFor { fixture.gate.entered }
        fixture.gate.release()
        await #expect(throws: (any Error).self) { try await drain.value }
        #expect(child.openDescriptorCount == 0)
        #expect(kill(child.identity.pid, 0) == -1 && errno == ESRCH)
        #expect(!fixture.events.operations.contains("drain"))
    }

    @Test func clientDeadlineDoesNotFailTheHeldHelperDrain() async throws {
        let fixture = try DrainFixture()
        defer { fixture.remove() }
        let client = fixture.client()
        defer { client.invalidate() }
        _ = try await client.call("handshake")
        _ = try await client.call("hold-true")
        let child = try #require(await fixture.state.child)
        defer { child.close() }
        let events = fixture.events
        let drain = Task { try await client.call("drain", timeout: 0.1, onReply: { events.mark("late-reply") }) }
        defer { drain.cancel() }
        try await waitFor { fixture.gate.entered }
        await #expect(throws: RuntimeFailure.connectionLost) { try await drain.value }
        // Hold past the old fixture's own deadline, independently of the client's timeout.
        try await Task.sleep(for: .milliseconds(3_100))
        #expect(!events.operations.contains("late-reply"))
        #expect(!events.operations.contains("drain"))
        #expect(child.openDescriptorCount > 0)
        fixture.gate.release()
        try await waitFor { events.operations.contains("drain") && events.operations.contains("late-reply") }
        #expect(events.operations.filter { $0 == "drain" }.count == 1)
        #expect(events.operations.filter { $0 == "late-reply" }.count == 1)
        #expect(child.openDescriptorCount == 0)
        #expect(kill(child.identity.pid, 0) == -1 && errno == ESRCH)
    }

    @Test(arguments: ["timeout", "cancel", "disconnect"])
    func abandonedDrainReplyCannotCompleteTheClientTwice(mode: String) async throws {
        let fixture = try DrainFixture()
        defer { fixture.remove() }
        let client = fixture.client()
        defer { client.invalidate() }
        _ = try await client.call("handshake")
        _ = try await client.call("hold-true")
        let child = try #require(await fixture.state.child)
        defer { child.close() }
        let events = fixture.events
        let drain = Task {
            try await client.call("drain", timeout: mode == "timeout" ? 0.1 : 1,
                                  onReply: { events.mark("late-reply") })
        }
        try await waitFor { fixture.gate.entered }
        if mode == "cancel" { drain.cancel() }
        if mode == "disconnect" { client.invalidate() }
        if mode == "cancel" {
            await #expect(throws: CancellationError.self) { try await drain.value }
        } else {
            await #expect(throws: (any Error).self) { try await drain.value }
        }
        fixture.gate.release()
        try await waitFor { fixture.events.operations.contains("drain") }
        if mode != "disconnect" {
            try await waitFor { events.operations.contains("late-reply") }
            #expect(events.operations.filter { $0 == "late-reply" }.count == 1)
        }
        #expect(child.openDescriptorCount == 0)
        #expect(kill(child.identity.pid, 0) == -1 && errno == ESRCH)
        #expect(fixture.events.operations.filter { $0 == "drain" }.count == 1)
    }
}

private func waitFor(_ condition: () -> Bool) async throws {
    let deadline = ContinuousClock.now.advanced(by: .seconds(3))
    while !condition() {
        guard ContinuousClock.now < deadline else { throw RuntimeFailure.connectionLost }
        try await Task.sleep(for: .milliseconds(5))
    }
}

private final class DrainGate: @unchecked Sendable {
    private let lock = NSLock()
    private var started = false
    private let releaseSignal = AsyncStream<Void>.makeStream()
    var entered: Bool { lock.lock(); defer { lock.unlock() }; return started }
    func release() { releaseSignal.continuation.finish() }
    func wait() async {
        lock.withLock { started = true }
        var iterator = releaseSignal.stream.makeAsyncIterator()
        _ = await iterator.next()
    }
}

private final class DrainEvents: @unchecked Sendable {
    private let lock = NSLock()
    private var values: [String] = []
    var operations: [String] { lock.lock(); defer { lock.unlock() }; return values }
    func record(_ response: PlocRuntimeSpike.Response) { mark(response.operation) }
    func mark(_ operation: String) { lock.lock(); values.append(operation); lock.unlock() }
}

private struct DrainFixture {
    let runtime: RuntimeFixture
    let gate = DrainGate()
    let events = DrainEvents()
    let state: SpikeState
    let server: SpikeServer
    let requirement: String
    init(failure: String = "") throws {
        let runtime = try RuntimeFixture()
        self.runtime = runtime
        do {
            requirement = try RuntimeDevelopmentIdentity(executable: URL(fileURLWithPath: CommandLine.arguments[0])).requirement
            let gate = gate, events = events
            state = try SpikeState(root: runtime.root, launcher: runtime.launcher, toolPaths: [:], record: { events.record($0) }, beforeDrain: {
                await gate.wait()
                if failure == "close" { throw RuntimeFailure.notReady }
            })
            server = SpikeServer(listener: .anonymous(), state: state, requirement: requirement, record: {
                if failure == "evidence" && $0.operation == "drain" { throw RuntimeFailure.notReady }
                events.record($0)
            })
        } catch { runtime.remove(); throw error }
    }
    func client() -> SpikeClient {
        SpikeClient(connection: NSXPCConnection(listenerEndpoint: server.listener.endpoint), requirement: requirement)
    }
    func remove() { gate.release(); server.invalidate(); runtime.remove() }
}
