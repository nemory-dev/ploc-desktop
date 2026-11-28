import Darwin
import Foundation
import PlocCore
@testable import PlocRuntime

/// No installed CLI paths, credentials, or network are available to this fixture.
final class ComparisonFixture: @unchecked Sendable {
    let files: ComparisonStoreFixture
    let store: ComparisonStore
    let codex = ComparisonScriptedExecution()
    let claude = ComparisonScriptedExecution()
    let clock = ComparisonTestClock()
    init(fault: ComparisonStoreFault = .init()) async throws {
        files = try await .init()
        store = try .open(directory: files.directory, fault: fault.hit)
    }
    func engine() -> ComparisonEngine {
        ComparisonEngine(store: store, codex: codex, claude: claude, now: clock.now)
    }
    func preview(_ engine: ComparisonEngine) async throws -> ComparisonPreview {
        let input = try await files.prepare()
        codex.child.setResponse(inputID: input.input.inputID, summary: "Codex synthetic")
        claude.child.setResponse(inputID: input.input.inputID, summary: "Claude synthetic")
        return try await engine.preview(prepared: input)
    }
    func remove() {
        codex.holdPreparation(false); claude.holdPreparation(false)
        for child in [codex.child, claude.child] { child.holdStop(false); child.holdPrompt(false); child.finish() }
        store.close(); files.remove()
    }
}

final class ComparisonTestClock: @unchecked Sendable {
    private let lock = NSLock()
    private var value = Duration.zero
    func now() -> Duration { lock.withLock { value } }
    func advance(_ seconds: Int) { lock.withLock { value += .seconds(seconds) } }
}

final class ComparisonScriptedExecution: ComparisonCandidateExecution, @unchecked Sendable {
    let child = ComparisonScriptedCandidate()
    private let lock = NSLock()
    private var preparations = 0
    private var held = false
    var supported = true
    var prepareCount: Int { lock.withLock { preparations } }
    func holdPreparation(_ value: Bool) { lock.withLock { held = value } }
    func validate(spec: ComparisonCandidateSpec) throws {
        if !supported { throw ComparisonExecutionError(.unsupportedCapability) }
    }
    func prepare(spec: ComparisonCandidateSpec) async throws -> any ComparisonPreparedCandidate {
        lock.withLock { preparations += 1 }
        while lock.withLock({ held }) { try await Task.sleep(for: .milliseconds(2)) }
        return child
    }
}

final class ComparisonScriptedCandidate: ComparisonPreparedCandidate, @unchecked Sendable {
    let identity: ComparisonProcessEvidence? = nil
    private let lock = NSLock()
    private var starts = 0, prompts: [Data] = [], stops = 0
    private var complete = false, response = Data(), chunks: [Data] = []
    private var stopped = false, heldStop = false, heldPrompt = false
    var confirmsStop = true
    var attested = true
    var failsPromptWrite = false
    var preflightModel: String?
    var reportedModel: String?
    var startCount: Int { lock.withLock { starts } }
    var promptBytes: [Data] { lock.withLock { prompts } }
    var stopCount: Int { lock.withLock { stops } }
    func holdStop(_ value: Bool) { lock.withLock { heldStop = value } }
    func holdPrompt(_ value: Bool) { lock.withLock { heldPrompt = value } }
    func setResponse(inputID: String, summary: String) {
        lock.withLock {
            response = try! JSONSerialization.data(withJSONObject: ["schema_version": 1, "input_id": inputID,
                "outcome": "no_findings", "summary": summary, "claims": [], "unknowns": []], options: [.sortedKeys])
        }
    }
    func setRaw(_ bytes: Data) { lock.withLock { response = bytes } }
    func emit(_ bytes: Data) { lock.withLock { chunks.append(bytes) } }
    func finish() { lock.withLock { complete = true } }
    func nextRun() { lock.withLock { complete = false; stopped = false; prompts = []; chunks = [] } }
    func breakTransport() { lock.withLock { stopped = true } }
    func start() throws { lock.withLock { starts += 1 } }
    func attestBeforePrompt(spec: ComparisonCandidateSpec) async throws -> ComparisonAttestation {
        if !attested { throw ComparisonExecutionError(.unsupportedCapability) }
        return .init(identity: "synthetic-tool0-v1", effectiveModel: preflightModel, effectiveEffort: nil)
    }
    func sendPrompt(_ bytes: Data) async throws {
        lock.withLock { prompts.append(bytes) }
        if failsPromptWrite { throw ComparisonExecutionError(.providerUnknown) }
        while lock.withLock({ heldPrompt }) { try await Task.sleep(for: .milliseconds(2)) }
    }
    func collect(output: @escaping @Sendable (Data) async throws -> Void) async throws -> ComparisonCompletion {
        while true {
            let snapshot = lock.withLock { () -> ([Data], Bool, Bool, Data) in
                let pending = chunks; chunks = []
                return (pending, complete, stopped, response)
            }
            for chunk in snapshot.0 { try await output(chunk) }
            if snapshot.2 { throw ComparisonExecutionError(.providerUnknown) }
            if snapshot.1 { return .init(response: snapshot.3, exitCode: 0, protocolComplete: true, processExited: true, effectiveModel: reportedModel) }
            try await Task.sleep(for: .milliseconds(2))
        }
    }
    func interrupt() async {}
    func stop() async -> Bool {
        lock.withLock { stops += 1 }
        while lock.withLock({ heldStop }) { try? await Task.sleep(for: .milliseconds(2)) }
        return lock.withLock { stopped = true; return confirmsStop }
    }
}

func comparisonWait(_ condition: @escaping @Sendable () async throws -> Bool) async throws {
    let limit = ContinuousClock.now.advanced(by: .seconds(5))
    while try await !condition() {
        guard ContinuousClock.now < limit else { throw AgentRuntimeError.message("합성 비교 상태 대기 초과") }
        try await Task.sleep(for: .milliseconds(5))
    }
}

final class ComparisonOwnedFixtureExecution: ComparisonCandidateExecution, @unchecked Sendable {
    let launcher: URL, executable: URL, directory: URL
    private let lock = NSLock()
    private var saved: ComparisonOwnedFixtureCandidate?
    private var preparationError: (any Error)?
    private var held = false
    var candidate: ComparisonOwnedFixtureCandidate? { lock.withLock { saved } }
    func checkPreparation() throws -> Bool {
        try lock.withLock { if let preparationError { throw preparationError }; return saved != nil }
    }
    init(_ fixture: RuntimeFixture, executable: URL) {
        launcher = fixture.launcher; self.executable = executable; directory = fixture.root
    }
    func holdPreparation(_ value: Bool) { lock.withLock { held = value } }
    func validate(spec: ComparisonCandidateSpec) throws {}
    func prepare(spec: ComparisonCandidateSpec) async throws -> any ComparisonPreparedCandidate {
        let process: OwnedProcess
        do { process = try OwnedProcess.prepareSynthetic(launcher: launcher, executable: executable, directory: directory, mode: .stdio) }
        catch { lock.withLock { preparationError = error }; throw error }
        let child = ComparisonOwnedFixtureCandidate(process)
        lock.withLock { saved = child }
        while lock.withLock({ held }) { try await Task.sleep(for: .milliseconds(2)) }
        return child
    }
}

final class ComparisonOwnedFixtureCandidate: ComparisonPreparedCandidate, @unchecked Sendable {
    let process: OwnedProcess
    var identity: ComparisonProcessEvidence? { ComparisonProcessEvidence(process.identity) }
    private let lock = NSLock()
    private var drained = false
    init(_ process: OwnedProcess) { self.process = process }
    func start() throws { try process.sendGO() }
    func attestBeforePrompt(spec: ComparisonCandidateSpec) async throws -> ComparisonAttestation {
        .init(identity: "allowlisted-synthetic-child-v1", effectiveModel: nil, effectiveEffort: nil)
    }
    func sendPrompt(_ bytes: Data) async throws {
        let envelope = bytes + Data([10])
        var offset = 0
        while offset < envelope.count {
            offset += try process.writeProviderInput(Data(envelope.dropFirst(offset)))
            if offset < envelope.count { try await Task.sleep(for: .milliseconds(2)) }
        }
    }
    func collect(output: @escaping @Sendable (Data) async throws -> Void) async throws -> ComparisonCompletion {
        while true {
            let next = try process.readProviderOutput()
            for start in stride(from: 0, to: next.count, by: 32 * 1_024) {
                try await output(next.subdata(in: start..<min(start + 32 * 1_024, next.count)))
            }
            if let code = try process.terminalExitCode() {
                return .init(response: nil, exitCode: code, protocolComplete: false, processExited: true)
            }
            try await Task.sleep(for: .milliseconds(2))
        }
    }
    func interrupt() async { _ = process.signalOwned(SIGINT) }
    func stop() async -> Bool {
        if lock.withLock({ drained }) { return true }
        for signal in [SIGINT, SIGTERM, SIGKILL] {
            _ = process.signalOwned(signal)
            for _ in 0..<50 {
                if (try? process.terminalExitCode()) != nil {
                    let closed = process.close()
                    let absent = kill(-process.identity.pgid, 0) == -1 && errno == ESRCH
                    let confirmed = closed && absent
                    lock.withLock { drained = confirmed }
                    return confirmed
                }
                try? await Task.sleep(for: .milliseconds(10))
            }
        }
        let closed = process.close()
        let absent = kill(-process.identity.pgid, 0) == -1 && errno == ESRCH
        return closed && absent
    }
}
