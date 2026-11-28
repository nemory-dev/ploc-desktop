import Foundation
import Testing
import PlocRuntimeProtocol
@testable import PlocRuntime

@Suite(.serialized) struct RuntimeOutputLoadTests {
    @Test func approvalCommitsStayResponsiveDuringOneFourEightProducerBursts() async throws {
        for producers in [1, 4, 8] {
            let fixture = try RuntimeFixture(); defer { fixture.remove() }
            let writer = try OutputLoadWriter(directory: fixture.root)
            let queued = OutputLoadQueue()
            let burst = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
            // Model RuntimeXPCClient's interactive control QoS. The measured round trip
            // still includes the journal actor wait; output producers keep normal priority.
            let control = Task(priority: .userInitiated) { () throws -> [Double] in
                // Start measuring after output has committed and another chunk is queued.
                // Otherwise the interactive task can finish before normal-priority producers start.
                var started = burst.stream.makeAsyncIterator()
                guard await started.next() != nil else { throw RuntimeFailure.notReady }
                var times: [Double] = []
                var overlappingApprovals = 0
                var progressingApprovals = 0
                for _ in 0..<32 {
                    try Task.checkCancellation()
                    let start = ContinuousClock.now
                    if queued.current > 0 { overlappingApprovals += 1 }
                    if queued.completed > 0 && queued.completed < producers * 16 { progressingApprovals += 1 }
                    try await writer.approve()
                    let elapsed = start.duration(to: .now).components
                    times.append(Double(elapsed.attoseconds) / 1e15 + Double(elapsed.seconds) * 1000)
                    await Task.yield()
                }
                #expect(overlappingApprovals > 0)
                #expect(progressingApprovals > 0)
                print("OUTPUT_OVERLAP producers=\(producers) queued=\(overlappingApprovals) progressing=\(progressingApprovals)")
                return times
            }
            do {
                try await withThrowingTaskGroup(of: Void.self) { group in
                    for _ in 0..<producers {
                        group.addTask {
                            for _ in 0..<16 {
                                let bytes = Data(repeating: 65, count: 32 * 1024)
                                queued.add(bytes.count)
                                if queued.completed > 0 { burst.continuation.yield(()) }
                                do { try await writer.append(bytes) }
                                catch { queued.remove(bytes.count, committed: false); throw error }
                                queued.remove(bytes.count, committed: true)
                                await Task.yield()
                            }
                        }
                    }
                    try await group.waitForAll()
                }
                burst.continuation.finish()
                let times = try await control.value.sorted()
                let metrics = (times[15], times[30], times[31])
                print("OUTPUT_LOAD producers=\(producers) approval_commit_ms p50=\(metrics.0) p95=\(metrics.1) p99=\(metrics.2) queued_output_peak=\(queued.peak)")
                #expect(metrics.2 < 250)
                #expect(queued.peak <= 8 * 1024 * 1024)
                #expect(try await writer.retained() == UInt64(producers * 16 * 32 * 1024))
            } catch {
                burst.continuation.finish()
                control.cancel()
                _ = try? await control.value
                await writer.close()
                throw error
            }
            await writer.close()
        }
    }
}

private actor OutputLoadWriter {
    let journal: RuntimeJournal
    let run: RuntimeRunSnapshot
    init(directory: URL) throws {
        journal = try RuntimeJournal(directory: directory)
        let start = RuntimeCommand(kind: .startTask)
        run = .init(commandID: start.commandID, goal: "synthetic load")
        _ = try journal.accept(start, hash: "start", run: run, isNew: true)
    }
    func append(_ bytes: Data) throws { try journal.appendProviderOutput(runID: run.id, bytes: bytes) }
    func approve() throws {
        let (base, _) = try approvalForTest()
        var scope = base.scope; scope.runID = run.id; scope.runGeneration = run.generation
        let approval = RuntimeApproval(scope: scope, detail: "synthetic load", expiresAt: base.expiresAt)
        try journal.insertApproval(approval)
        let answer = RuntimeCommand(kind: .answerApproval, runID: run.id,
            approvalAnswer: .init(approvalID: approval.id, scope: scope, allow: true))
        _ = try journal.claimApproval(answer, hash: "redacted", record: journal.approvalRecord(approval.id), digest: "epoch-hmac", claimID: UUID())
    }
    func retained() throws -> UInt64 { try journal.outputStatus(run.id).retainedBytes }
    func close() { journal.close() }
}

private final class OutputLoadQueue: @unchecked Sendable {
    private let lock = NSLock()
    private var bytes = 0
    private var maximum = 0
    private var completedCount = 0
    var current: Int { lock.withLock { bytes } }
    var completed: Int { lock.withLock { completedCount } }
    var peak: Int { lock.lock(); defer { lock.unlock() }; return maximum }
    func add(_ count: Int) { lock.lock(); bytes += count; maximum = max(maximum, bytes); lock.unlock() }
    func remove(_ count: Int, committed: Bool) {
        lock.lock(); defer { lock.unlock() }
        bytes -= count
        if committed { completedCount += 1 }
    }
}
