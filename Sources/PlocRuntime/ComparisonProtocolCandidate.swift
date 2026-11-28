import Darwin
import Foundation
import PlocCore

/// Synthetic stdio owner only. Production factories stay closed until installed-version G-P evidence exists.
final class ComparisonProtocolCandidate: ComparisonPreparedCandidate, @unchecked Sendable {
    let process: OwnedProcess
    let slot: ComparisonSlot
    let attestation: ComparisonAttestation
    var identity: ComparisonProcessEvidence? { ComparisonProcessEvidence(process.identity) }
    private let lock = NSLock()
    private var promptSent = false, stopped = false
    private var began: ContinuousClock.Instant?
    init(process: OwnedProcess, slot: ComparisonSlot, attestation: ComparisonAttestation) {
        self.process = process; self.slot = slot; self.attestation = attestation
    }
    func start() throws { try process.sendGO() }
    func attestBeforePrompt(spec: ComparisonCandidateSpec) async throws -> ComparisonAttestation { attestation }
    func sendPrompt(_ bytes: Data) async throws {
        try lock.withLock {
            guard !promptSent, !stopped, bytes.count <= 128 * 1_024 else { throw ComparisonExecutionError(.providerUnknown) }
            promptSent = true; began = .now
        }
        // Common body remains byte-identical. Envelope is fixture-only and contains no source/sibling data.
        let envelope = try JSONSerialization.data(withJSONObject: ["prompt": String(decoding: bytes, as: UTF8.self)], options: [.sortedKeys]) + Data([10])
        var offset = 0
        while offset < envelope.count {
            guard !lock.withLock({ stopped }) else { throw ComparisonExecutionError(.providerUnknown) }
            let end = min(offset + 32 * 1_024, envelope.count)
            offset += try process.writeProviderInput(envelope.subdata(in: offset..<end))
            if offset < envelope.count { try await Task.sleep(for: .milliseconds(2)) }
        }
    }
    func collect(output: @escaping @Sendable (Data) async throws -> Void) async throws -> ComparisonCompletion {
        var codex = ComparisonCodexProtocol(), claude = ComparisonClaudeProtocol(), buffer = Data(), transportBytes = 0
        func result(_ exit: Int32?) -> ComparisonCompletion {
            let elapsed = lock.withLock { began.map { $0.duration(to: .now) } }
            let milliseconds = elapsed.map { Int($0.components.seconds * 1000 + $0.components.attoseconds / 1_000_000_000_000_000) }
            return slot == .codex ? codex.completion(exitCode: exit, duration: milliseconds) : claude.completion(exitCode: exit, duration: milliseconds)
        }
        func consume(_ bytes: Data) async throws {
            transportBytes += bytes.count
            guard transportBytes <= 1_048_576 else { throw ComparisonExecutionError(.outputLimit) }
            buffer.append(bytes)
            while let newline = buffer.firstIndex(of: 10) {
                let line = Data(buffer[..<newline]); buffer.removeSubrange(...newline)
                let assistant = try slot == .codex ? codex.consume(line) : claude.consume(line)
                if let assistant, !assistant.isEmpty {
                    for start in stride(from: 0, to: assistant.count, by: 32 * 1_024) {
                        try await output(assistant.subdata(in: start..<min(start + 32 * 1_024, assistant.count)))
                    }
                }
            }
        }
        while true {
            do {
                try await consume(process.readProviderOutput())
                if let exit = try process.terminalExitCode() {
                    try await consume(process.readProviderOutput())
                    guard buffer.isEmpty else { throw ComparisonExecutionError(.providerUnknown) }
                    return result(exit)
                }
            } catch let error as ComparisonExecutionError {
                var completion = result(nil)
                completion.failure = error.reason
                return completion
            }
            try await Task.sleep(for: .milliseconds(2))
        }
    }
    func interrupt() async { _ = process.signalOwned(SIGINT) }
    func stop() async -> Bool {
        lock.withLock { stopped = true }
        for signal in [SIGINT, SIGTERM, SIGKILL] {
            _ = process.signalOwned(signal)
            for _ in 0..<50 {
                if (try? process.terminalExitCode()) != nil {
                    let closed = process.close()
                    return closed && kill(-process.identity.pgid, 0) == -1 && errno == ESRCH
                }
                try? await Task.sleep(for: .milliseconds(10))
            }
        }
        let closed = process.close()
        return closed && kill(-process.identity.pgid, 0) == -1 && errno == ESRCH
    }
}
