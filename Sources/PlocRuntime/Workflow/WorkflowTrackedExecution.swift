import Foundation
import PlocRuntimeProtocol

/// Persists the prepared child's identity before the host can dispatch GO. This closes the
/// workflow observation gap without changing runtime schema 6 or its READY/GO ordering.
struct WorkflowTrackedExecution: RuntimeExecution {
    let base: any RuntimeExecution
    let childURL: URL
    let validate: @Sendable () throws -> Void
    let checkpoint: @Sendable (WorkflowRuntimeCheckpoint) throws -> Void
    func prepare(runID: UUID, generation: UUID) async throws -> any PreparedRuntimeExecution { throw RuntimeFailure.invalidScope }
    func prepare(context: RuntimeExecutionContext) async throws -> any PreparedRuntimeExecution {
        try validate()
        let prepared = try await base.prepare(context: context)
        do {
            try validate()
            guard try !RuntimeStoragePolicy.exists(childURL) else { throw RuntimeFailure.conflict }
            let record = WorkflowRuntimeChildRecord(runID: context.run.id, generation: context.run.generation,
                                                     process: prepared.identity, terminated: false)
            try RuntimeStoragePolicy.write(record, at: childURL)
            try checkpoint(.afterChildPrepared)
            return WorkflowTrackedPrepared(base: prepared, childURL: childURL, record: record, validate: validate, checkpoint: checkpoint)
        } catch { _ = prepared.stop(); throw error }
    }
}

private final class WorkflowTrackedPrepared: PreparedRuntimeExecution, @unchecked Sendable {
    private let base: any PreparedRuntimeExecution
    private let childURL: URL
    private let validate: @Sendable () throws -> Void
    private let checkpoint: @Sendable (WorkflowRuntimeCheckpoint) throws -> Void
    private let lock = NSLock()
    private var record: WorkflowRuntimeChildRecord
    init(base: any PreparedRuntimeExecution, childURL: URL, record: WorkflowRuntimeChildRecord,
         validate: @escaping @Sendable () throws -> Void,
         checkpoint: @escaping @Sendable (WorkflowRuntimeCheckpoint) throws -> Void) {
        self.base = base; self.childURL = childURL; self.record = record; self.validate = validate; self.checkpoint = checkpoint
    }
    var identity: RuntimeProcessRecord { base.identity }
    var sessionID: String? { base.sessionID }
    var responseCursor: RuntimeResponseCursor? { base.responseCursor }
    var terminal: (any RuntimeTerminalController)? { base.terminal }
    func start() throws {
        try validate(); try checkpoint(.beforeGO); try base.start(); try checkpoint(.afterGO)
    }
    func collect() async throws -> RuntimeExecutionResult {
        let result = try await base.collect()
        if WorkflowRuntimeProcessProbe.observe(base.identity) == .exited { try recordTermination() }
        return result
    }
    func interrupt() async { await base.interrupt() }
    func stop() -> Bool {
        guard base.stop() else { return false }
        do { try recordTermination(); return true } catch { return false }
    }
    private func recordTermination() throws {
        lock.lock(); defer { lock.unlock() }
        try validate()
        let prior = try RuntimeStoragePolicy.read(WorkflowRuntimeChildRecord.self, at: childURL)
        guard prior.runID == record.runID, prior.generation == record.generation, prior.process == record.process
        else { throw RuntimeFailure.storageBlocked }
        guard !prior.terminated else { record = prior; return }
        var next = prior; next.terminated = true
        try RuntimeStoragePolicy.write(next, at: childURL); record = next
    }
}
