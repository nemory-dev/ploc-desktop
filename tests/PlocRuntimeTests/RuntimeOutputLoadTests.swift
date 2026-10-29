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
            let control = Task { () throws -> [Double] in
                var times: [Double] = []
                for _ in 0..<32 {
                    let start = ContinuousClock.now
                    try await writer.approve()
                    times.append(Double(start.duration(to: .now).components.attoseconds) / 1e15 + Double(start.duration(to: .now).components.seconds) * 1000)
                    await Task.yield()
                }
                return times
            }
            try await withThrowingTaskGroup(of: Void.self) { group in
                for _ in 0..<producers {
                    group.addTask {
                        for _ in 0..<16 {
                            let bytes = Data(repeating: 65, count: 32 * 1024)
                            queued.add(bytes.count)
                            do { try await writer.append(bytes) }
                            catch { queued.remove(bytes.count); throw error }
                            queued.remove(bytes.count)
                            await Task.yield()
                        }
                    }
                }
                try await group.waitForAll()
            }
            let times = try await control.value.sorted()
            let metrics = (times[15], times[30], times[31])
            print("OUTPUT_LOAD producers=\(producers) approval_commit_ms p50=\(metrics.0) p95=\(metrics.1) p99=\(metrics.2) queued_output_peak=\(queued.peak)")
            #expect(metrics.2 < 250)
            #expect(queued.peak <= 8 * 1024 * 1024)
            #expect(try await writer.retained() == UInt64(producers * 16 * 32 * 1024))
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
    var peak: Int { lock.lock(); defer { lock.unlock() }; return maximum }
    func add(_ count: Int) { lock.lock(); bytes += count; maximum = max(maximum, bytes); lock.unlock() }
    func remove(_ count: Int) { lock.lock(); bytes -= count; lock.unlock() }
}
