import Darwin
import Foundation
import PlocCore
import PlocRuntimeProtocol

struct WorkflowRuntimeChildRecord: Codable, Equatable, Sendable {
    let runID: UUID
    let generation: UUID
    let process: RuntimeProcessRecord
    var terminated: Bool
}

enum WorkflowRuntimeRecovery {
    static func hash(_ command: RuntimeCommand) throws -> String {
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
        return try WorkflowDigest.hash(encoder.encode(command))
    }
    static func evidence(command: RuntimeCommand, snapshot: RuntimeSnapshot, receipt: RuntimeReceipt?,
                         events: [RuntimeEvent], historyComplete: Bool, child: WorkflowRuntimeChildRecord?,
                         submissionStarted: Bool) -> WorkflowRecoveryEvidence {
        var result = WorkflowRecoveryEvidence()
        guard command.storageID != nil, command.workspaceID != nil,
              command.storageID == snapshot.storageID, command.workspaceID == snapshot.workspaceID else { return result }
        result.journalIdentityMatches = true
        result.historyComplete = historyComplete && UInt64(events.count) == snapshot.eventSequence &&
            events.enumerated().allSatisfy { $0.element.sequence == UInt64($0.offset) + 1 }
        guard let receipt else {
            if !submissionStarted && snapshot.runs.isEmpty && child == nil {
                result.runtimeSubmissionNeverStarted = true; result.noSubmissionInFlight = true; result.child = .neverCreated
            }
            return result
        }
        guard receipt.commandID == command.commandID, receipt.payloadHash == (try? hash(command)),
              receipt.payloadHashScheme == .sha256, receipt.commandKind == .startTask,
              receipt.acceptedServiceEpoch == command.serviceEpoch,
              receipt.eventSequence <= snapshot.eventSequence,
              let run = snapshot.runs.first(where: { $0.id == receipt.runID && $0.commandID == command.commandID }),
              snapshot.runs.filter({ $0.commandID == command.commandID }).count == 1 else { return result }
        result.receiptMatches = true
        let history = events.filter { $0.runID == run.id }
        let accepted = history.contains { $0.kind == .commandAccepted && $0.state == .preparing }
        let dispatched = history.contains { $0.kind == .runChanged && $0.state == .running }
        if dispatched || [.dispatching, .written, .observed].contains(receipt.delivery) { result.dispatch = .reached }
        // Recovery rewrites an active run's delivery to unknown. A complete journal still
        // proves that its durable dispatch intent (running) was never written.
        let recoveredBeforeDispatch = receipt.delivery == .unknown &&
            history.contains { $0.kind == .recovery && $0.state == .unknown }
        if result.dispatch != .reached && result.historyComplete && accepted &&
            (receipt.delivery == .notDispatched || recoveredBeforeDispatch) {
            result.dispatch = .notReached
        }
        if let child, child.runID == run.id, child.generation == run.generation,
           run.process == nil || run.process == child.process {
            result.child = child.terminated ? .exited : WorkflowRuntimeProcessProbe.observe(child.process)
            // Termination is transport evidence, never successful artifact/validation evidence.
            result.terminalResultMatches = !run.state.isActive && result.dispatch == .reached
        }
        return result
    }
}

enum WorkflowRuntimeProcessProbe {
    static func observe(_ process: RuntimeProcessRecord) -> WorkflowRecoveryEvidence.Child {
        guard process.pid > 1, process.pgid == process.pid, process.uid == getuid(),
              process.startSeconds > 0, process.startMicroseconds < 1_000_000 else { return .unknown }
        var boot = [CChar](repeating: 0, count: 128), size = 128
        guard sysctlbyname("kern.bootsessionuuid", &boot, &size, nil, 0) == 0,
              String(decoding: boot.prefix(while: { $0 != 0 }).map { UInt8(bitPattern: $0) }, as: UTF8.self) == process.bootID
        else { return .unknown }
        if kill(process.pid, 0) == -1 && errno == ESRCH {
            return kill(-process.pgid, 0) == -1 && errno == ESRCH ? .exited : .unknown
        }
        guard getpgid(process.pid) == process.pgid, let identity = ProcessIdentity.capture(process.pid),
              identity.startSeconds == process.startSeconds, identity.startMicroseconds == process.startMicroseconds
        else { return .unknown }
        return .alive
    }
}

struct WorkflowRuntimeJournalObservation: Sendable {
    let snapshot: RuntimeSnapshot
    let receipt: RuntimeReceipt?
    let events: [RuntimeEvent]
    let historyComplete: Bool
}
