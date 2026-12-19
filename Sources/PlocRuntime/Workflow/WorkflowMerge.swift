import Foundation
import PlocCore
import PlocRuntimeProtocol

public enum WorkflowMergeState: String, Codable, Sendable {
    case notApplied, branchOnly, applied, needsAttention, unknown
}
enum WorkflowMergeCheckpoint: Sendable {
    case intentSaved, commandSaved, childPrepared, beforeGO, afterGO, resultSaved, afterCAS, afterFiles
}
public struct WorkflowMergeIntent: Codable, Equatable, Sendable {
    public let id: UUID
    public let dispatch: WorkflowDispatch
    public let candidate: WorkflowGitCandidate
    public let target: WorkflowIntegrationTarget
    public let decision: WorkflowCandidateReviewDecision
    public let approvedAt: Date
    let launcher: RuntimeFileIdentity
    let launcherDigest: String
    let gitExecutable: RuntimeFileIdentity
    let gitDigest: String
    public var supersedesIntentID: UUID? = nil
    public var continuation: WorkflowDeliveryContinuation? = nil
    public var initialApproval: WorkflowInitialDeliveryApproval? = nil

    static func file(_ workflowID: UUID, store: WorkflowStore) -> URL {
        store.directory.appendingPathComponent("artifacts/merge-intent-\(workflowID).json")
    }
    static func archive(_ intent: Self, store: WorkflowStore) -> URL {
        store.directory.appendingPathComponent("artifacts/merge-intent-history-\(intent.id).json")
    }
    func validateExecutables() throws {
        try launcher.validate(directory: false); try gitExecutable.validate(directory: false)
        guard try WorkflowRegistration.digest(launcher) == launcherDigest,
              try WorkflowRegistration.digest(gitExecutable) == gitDigest else { throw WorkflowArtifactError.invalidBinding }
    }
    func validate(store: WorkflowStore, current: Bool = false) throws {
        guard try RuntimeStoragePolicy.read(Self.self, at: Self.file(dispatch.workflowID, store: store)) == self,
              candidate.workflowID == dispatch.workflowID, candidate.projectID == dispatch.projectID,
              candidate.planDigest == dispatch.planDigest, candidate.baseOID == target.expectedOID,
              decision.dispatch == dispatch, decision.action == .approve,
              approvedAt.timeIntervalSince1970.isFinite,
              try store.project(dispatch.projectID).isSynthetic else { throw WorkflowArtifactError.invalidBinding }
        let record = try store.loadWorkflow(dispatch.workflowID)
        guard record.execution?.results.contains(decision.result) == true,
              try RuntimeStoragePolicy.read(WorkflowCandidateReviewDecision.self,
                at: decision.snapshot.file("review-decision", store: store)) == decision,
              try RuntimeStoragePolicy.read(WorkflowCandidateReviewDecision.self,
                at: decision.snapshot.file("review-decision-intent", store: store)) == decision,
              try RuntimeStoragePolicy.read(WorkflowReviewRequestSnapshot.self,
                at: decision.snapshot.file("review-request", store: store)) == decision.snapshot
        else { throw WorkflowArtifactError.invalidBinding }
        try decision.snapshot.directory.validate(directory: true, privateDirectory: true)
        guard decision.snapshot.directory.path == store.directory.appendingPathComponent("artifacts").path
        else { throw WorkflowArtifactError.invalidBinding }
        let preparation = try RuntimeStoragePolicy.read(WorkflowCandidateReviewPreparation.self,
            at: decision.snapshot.file("review-preparation", store: store))
        guard preparation.candidate == candidate, preparation.dispatch == dispatch,
              try WorkflowDigest.hash(WorkflowDigest.encode(preparation)) == decision.snapshot.preparationDigest
        else { throw WorkflowArtifactError.invalidBinding }
        try decision.snapshot.source.validate()
        guard preparation.results.count == preparation.completionDigests.count,
              preparation.candidate.artifactIDs == preparation.results.compactMap({ $0.artifact?.id })
        else { throw WorkflowArtifactError.invalidBinding }
        for (index, result) in preparation.results.enumerated() {
            let completion = try RuntimeStoragePolicy.read(WorkflowArtifactCompletionRecord.self,
                at: store.directory.appendingPathComponent("artifacts/completion-\(result.attemptID).json"))
            guard record.execution?.results.contains(result) == true, completion.result == result,
                  try WorkflowDigest.hash(WorkflowDigest.encode(completion)) == preparation.completionDigests[index]
            else { throw WorkflowArtifactError.invalidBinding }
        }
        for evidence in preparation.candidateValidationRecords ?? [] { try evidence.validate() }
        if let supersedesIntentID {
            let previous = try RuntimeStoragePolicy.read(Self.self,
                at: store.directory.appendingPathComponent("artifacts/merge-intent-history-\(supersedesIntentID).json"))
            guard previous.id == supersedesIntentID, previous.id != id,
                  previous.dispatch == dispatch, previous.candidate == candidate,
                  previous.target == target, previous.decision == decision,
                  try WorkflowMergeCancellation.read(previous, store: store) != nil
            else { throw WorkflowArtifactError.invalidBinding }
        }
        if let continuation {
            try continuation.validate(self, store: store, action: .apply, executionID: id, active: false)
        }
        if let initialApproval { try initialApproval.validate(self, store: store, active: false) }
        if current {
            guard try WorkflowMergeCancellation.read(self, store: store) == nil else { throw WorkflowArtifactError.conflict }
            _ = try decision.snapshot.validateCurrent(store: store)
        }
    }
}
public struct WorkflowMergeSnapshot: Equatable, Sendable {
    public let intent: WorkflowMergeIntent
    public let state: WorkflowMergeState
    public let journalDigest: String
    public let message: String
    public var cancellation: WorkflowMergeCancellation? = nil
    public var terminationReleases: [WorkflowDeliveryTerminationRelease] = []
    public var continuations: [WorkflowDeliveryContinuation] = []
}

/// Retires only an unapplied approval. The original intent, journal and implementation remain evidence.
public struct WorkflowMergeCancellation: Codable, Equatable, Sendable {
    public let intent: WorkflowMergeIntent
    public let journalDigest: String
    public let reason: String
    public let cancelledAt: Date

    static func file(_ intent: WorkflowMergeIntent, store: WorkflowStore) -> URL {
        store.directory.appendingPathComponent("artifacts/merge-cancellation-\(intent.id).json")
    }
    static func read(_ intent: WorkflowMergeIntent, store: WorkflowStore) throws -> Self? {
        let file = file(intent, store: store)
        guard try RuntimeStoragePolicy.exists(file) else { return nil }
        let value = try RuntimeStoragePolicy.read(Self.self, at: file)
        try validateReason(value.reason)
        guard value.intent == intent, value.cancelledAt.timeIntervalSince1970.isFinite,
              value.cancelledAt >= intent.approvedAt,
              try WorkflowMergeJournal.read(intent, store: store).digest == value.journalDigest,
              try RuntimeStoragePolicy.read(WorkflowMergeIntent.self, at: WorkflowMergeIntent.archive(intent, store: store)) == intent
        else { throw WorkflowArtifactError.invalidBinding }
        return value
    }
    static func validateReason(_ reason: String) throws {
        guard !reason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              reason.utf8.count <= 4096, !reason.contains("\0") else { throw WorkflowArtifactError.invalidBinding }
    }
}

struct WorkflowMergeCommand: Codable, Equatable, Sendable {
    enum Operation: String, Codable { case compareAndSwap, updateFiles }
    let id: UUID
    let operation: Operation
    let arguments: [String]
    let approvedRecovery: String?
    var process: WorkflowValidationProcess?
    var goRequested = false
    var terminationConfirmed = false
    var exitCode: Int32?
    var failure: String?
    var stdout = Data(), stderr = Data()
    var truncated = false
    var timedOut = false
    var cancelled = false
    var continuation: WorkflowDeliveryContinuation? = nil
    var stopped: Bool {
        if terminationConfirmed { return true }
        guard let p = process else { return false }
        return WorkflowRuntimeProcessProbe.observe(.init(pid: p.pid, pgid: p.pgid, uid: p.uid,
            startSeconds: p.startSeconds, startMicroseconds: p.startMicroseconds, bootID: p.bootID)) == .exited
    }
    var succeeded: Bool { terminationConfirmed && exitCode == 0 && failure == nil && !truncated && !timedOut && !cancelled }
    static func arguments(_ operation: Operation, intent: WorkflowMergeIntent) -> [String] {
        switch operation {
        case .compareAndSwap: ["update-ref", intent.target.targetRef, intent.candidate.commitOID, intent.target.expectedOID]
        case .updateFiles: ["read-tree", "-m", "-u", intent.target.expectedOID, intent.candidate.commitOID]
        }
    }
}
struct WorkflowMergeJournal: Codable, Equatable, Sendable {
    let intentID: UUID
    var commands: [WorkflowMergeCommand] = []
    static func file(_ intent: WorkflowMergeIntent, store: WorkflowStore) -> URL {
        store.directory.appendingPathComponent("artifacts/merge-journal-\(intent.id).json")
    }
    static func read(_ intent: WorkflowMergeIntent, store: WorkflowStore) throws -> Self {
        let result = try RuntimeStoragePolicy.read(Self.self, at: file(intent, store: store))
        guard result.intentID == intent.id, result.commands.count <= 8,
              Set(result.commands.map(\.id)).count == result.commands.count,
              result.commands.enumerated().allSatisfy({ index, command in
                  command.arguments == WorkflowMergeCommand.arguments(command.operation, intent: intent) &&
                  (index == 0 ? command.operation == .compareAndSwap : command.operation == .updateFiles) &&
                  (!command.goRequested || command.process != nil)
              }) else { throw WorkflowArtifactError.invalidBinding }
        for command in result.commands {
            if let continuation = command.continuation {
                guard command.operation == .updateFiles else { throw WorkflowError.invalidReference }
                try continuation.validate(intent, store: store, action: .completeFiles, executionID: command.id, active: false)
            }
        }
        return result
    }
    var digest: String { get throws { try WorkflowDigest.hash(WorkflowDigest.encode(self)) } }

    mutating func execute(_ operation: WorkflowMergeCommand.Operation, intent: WorkflowMergeIntent, store: WorkflowStore,
                          recovery: String? = nil, continuation recoveryContinuation: WorkflowDeliveryContinuation? = nil,
                          checkpoint: @Sendable (WorkflowMergeCheckpoint) async throws -> Void,
                          beforeGO: @Sendable () async throws -> Void) async throws -> Bool {
        guard commands.count < 8, try commands.allSatisfy({ try $0.stopped || $0.terminationReleased(intent, store: store) }) else { throw WorkflowArtifactError.incomplete }
        let continuation = recoveryContinuation ?? intent.continuation
        let action: WorkflowDeliveryContinuationAction = recoveryContinuation == nil ? .apply : .completeFiles
        let executionID = recoveryContinuation?.executionID ?? intent.id
        if let recoveryContinuation {
            guard operation == .updateFiles, !commands.contains(where: { $0.id == recoveryContinuation.executionID }) else { throw WorkflowError.conflict }
        }
        try Task.checkCancellation()
        try intent.validateDelivery(store: store, continuation: continuation, action: action, executionID: executionID)
        try intent.launcher.validate(directory: false); try intent.gitExecutable.validate(directory: false)
        guard try WorkflowRegistration.digest(intent.gitExecutable) == intent.gitDigest,
              try WorkflowRegistration.digest(intent.launcher) == intent.launcherDigest else { throw WorkflowArtifactError.invalidBinding }
        let ordinal = commands.count
        commands.append(.init(id: recoveryContinuation?.executionID ?? UUID(), operation: operation,
            arguments: WorkflowMergeCommand.arguments(operation, intent: intent), approvedRecovery: recovery, continuation: recoveryContinuation))
        let file = Self.file(intent, store: store)
        try RuntimeStoragePolicy.write(self, at: file); try await checkpoint(.commandSaved)
        let child: OwnedProcess
        do {
            child = try OwnedProcess.prepareWorkflowGit(launcher: URL(fileURLWithPath: intent.launcher.path),
                executable: intent.gitExecutable, arguments: commands[ordinal].arguments, directory: URL(fileURLWithPath: intent.target.checkout))
        } catch {
            // A thrown preparation has synchronously retired the child. A crashed parent
            // before this write leaves an unknown command and is never retried automatically.
            commands[ordinal].terminationConfirmed = true
            commands[ordinal].failure = String(describing: error)
            try RuntimeStoragePolicy.write(self, at: file); throw error
        }
        defer { child.close() }
        commands[ordinal].process = .init(child.identity)
        try RuntimeStoragePolicy.write(self, at: file); try await checkpoint(.childPrepared)
        try await beforeGO(); try intent.validateDelivery(store: store, continuation: continuation, action: action, executionID: executionID)
        commands[ordinal].goRequested = true
        try RuntimeStoragePolicy.write(self, at: file); try await checkpoint(.beforeGO)
        try await beforeGO(); try intent.validateDelivery(store: store, continuation: continuation, action: action, executionID: executionID)
        guard try Self.read(intent, store: store) == self else { throw WorkflowArtifactError.invalidBinding }
        guard try commands.prefix(ordinal).allSatisfy({ try $0.stopped || $0.terminationReleased(intent, store: store) })
        else { throw WorkflowArtifactError.incomplete }
        try intent.validateExecutables()
        try Task.checkCancellation(); try child.sendGO(); try child.finishProviderInput()
        try await checkpoint(.afterGO)
        let cancellation = WorkflowValidationCancellation()
        let capture = await withTaskCancellationHandler {
            await child.collectValidation(deadline: ContinuousClock.now.advanced(by: .seconds(30)), cancellation: cancellation,
                validateCurrent: {
                    if let continuation { try continuation.validate(intent, store: store, action: action, executionID: executionID) }
                    else if action == .apply, let approval = intent.initialApproval { try approval.validate(intent, store: store) }
                })
        } onCancel: { cancellation.cancel() }
        commands[ordinal].terminationConfirmed = capture.terminationConfirmed
        commands[ordinal].exitCode = capture.exitCode; commands[ordinal].failure = capture.failure
        commands[ordinal].stdout = capture.stdout; commands[ordinal].stderr = capture.stderr
        commands[ordinal].truncated = capture.truncated; commands[ordinal].timedOut = capture.timedOut
        commands[ordinal].cancelled = capture.cancelled
        try RuntimeStoragePolicy.write(self, at: file); try await checkpoint(.resultSaved)
        return commands[ordinal].succeeded
    }
}

extension WorkflowIntegration {
    func apply(_ shown: WorkflowIntegrationPreview) async throws -> WorkflowMergeSnapshot {
        let fresh = try await preview(shown.dispatch)
        guard let decision = fresh.decision, fresh.reviewApproved,
              fresh.candidate == shown.candidate, fresh.target == shown.target,
              fresh.decision == shown.decision, fresh.changes == shown.changes,
              fresh.review == shown.review, fresh.validations == shown.validations
        else { throw WorkflowArtifactError.invalidBinding }
        let launcher = try await bridge.runner.integrationLauncher()
        let git = try await WorkflowGit.mutationExecutable()
        var intent = try WorkflowMergeIntent(id: UUID(), dispatch: fresh.dispatch, candidate: fresh.candidate,
            target: fresh.target, decision: decision, approvedAt: Date(), launcher: launcher,
            launcherDigest: WorkflowRegistration.digest(launcher), gitExecutable: git, gitDigest: WorkflowRegistration.digest(git))
        if let previous = try await mergeStatus(fresh.dispatch) {
            guard previous.state == .notApplied, previous.cancellation != nil else { throw WorkflowArtifactError.conflict }
            intent.supersedesIntentID = previous.intent.id
        }
        return try await bridge.artifacts.applyIntegration(intent, store: bridge.store, checkpoint: checkpoint)
    }
    func mergeStatus(_ dispatch: WorkflowDispatch) async throws -> WorkflowMergeSnapshot? {
        let file = WorkflowMergeIntent.file(dispatch.workflowID, store: bridge.store)
        guard try RuntimeStoragePolicy.exists(file) else { return nil }
        let intent = try RuntimeStoragePolicy.read(WorkflowMergeIntent.self, at: file)
        guard intent.dispatch == dispatch else { throw WorkflowArtifactError.invalidBinding }
        return try await bridge.artifacts.observeIntegration(intent, store: bridge.store)
    }
    func completeFiles(_ snapshot: WorkflowMergeSnapshot, reason: String) async throws -> WorkflowMergeSnapshot {
        guard !reason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, reason.utf8.count <= 4096, !reason.contains("\0")
        else { throw WorkflowArtifactError.invalidBinding }
        return try await bridge.artifacts.completeIntegrationFiles(snapshot, reason: reason, store: bridge.store, checkpoint: checkpoint)
    }
    func cancel(_ snapshot: WorkflowMergeSnapshot, reason: String) async throws -> WorkflowMergeSnapshot {
        try WorkflowMergeCancellation.validateReason(reason)
        return try await bridge.artifacts.cancelIntegration(snapshot, reason: reason, store: bridge.store)
    }
}
