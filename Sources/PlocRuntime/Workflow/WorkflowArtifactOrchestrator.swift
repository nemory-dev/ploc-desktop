import Foundation
import PlocCore

public struct WorkflowFinalizationReport: Sendable {
    public struct Failure: Sendable {
        public let attemptID: UUID
        public let error: any Error
    }
    /// Includes failed steps whose exact evidence was recorded, not only successful steps.
    public var completedAttemptIDs: [UUID] = []
    public var pendingAttemptIDs: [UUID] = []
    public var failures: [Failure] = []
}

enum WorkflowFinalizationCheckpoint: Sendable {
    case selectionSaved, intentSaved, submissionStarted(UUID), validationSaved(UUID), beforeCompletion
    case abandonmentSaved, terminationReleased(UUID), validationReturned(UUID), preparationSaved
}

struct WorkflowFinalizationRecord: Codable, Equatable {
    struct Validation: Codable, Equatable {
        let id: UUID
        let validationID: String
        var submissionStarted = false
        var resultDigest: String?
    }
    let dispatch: WorkflowDispatch
    let runtime: WorkflowRuntimeReference
    let preparationDigest: String
    let artifact: WorkflowCodeArtifact
    var validations: [Validation]
    var selection: Self {
        var initial = self
        for index in initial.validations.indices {
            initial.validations[index].submissionStarted = false
            initial.validations[index].resultDigest = nil
        }
        return initial
    }
}

/// Finalizes producer attempts and prepares candidate checks. It never submits provider work, approves reviews,
/// retries a submitted validation, or completes the entire workflow.
public actor WorkflowArtifactOrchestrator {
    let bridge: WorkflowArtifactBridge
    private let runtime: WorkflowRuntimeBinding
    private let coordinator: WorkflowCoordinator
    let checkpoint: @Sendable (WorkflowFinalizationCheckpoint) async throws -> Void
    var busy = false

    public init(bridge: WorkflowArtifactBridge, runtime: WorkflowRuntimeBinding, coordinator: WorkflowCoordinator) {
        self.bridge = bridge; self.runtime = runtime; self.coordinator = coordinator; checkpoint = { _ in }
    }
    init(bridge: WorkflowArtifactBridge, runtime: WorkflowRuntimeBinding, coordinator: WorkflowCoordinator,
         checkpoint: @escaping @Sendable (WorkflowFinalizationCheckpoint) async throws -> Void) {
        self.bridge = bridge; self.runtime = runtime; self.coordinator = coordinator; self.checkpoint = checkpoint
    }

    public func finalizePending(workflowID: UUID, now: Date = Date()) async throws -> WorkflowFinalizationReport {
        guard now.timeIntervalSince1970.isFinite else { throw WorkflowError.invalidValue }
        guard !busy else { throw WorkflowError.conflict }
        let store = bridge.store, record = try store.loadWorkflow(workflowID)
        guard let execution = record.execution, let plan = record.plans.first(where: { $0.id == execution.planID })
        else { throw WorkflowArtifactError.invalidBinding }
        let directory = store.directory.appendingPathComponent("finalization")
        try RuntimeStoragePolicy.privateDirectory(directory)
        let locks = store.directory.deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("locks")
        let lease = try WorkspaceLease(directory: directory, lockDirectory: locks)
        busy = true; defer { busy = false; lease.release() }
        let identity = try RuntimeFileIdentity.capture(directory, directory: true, privateDirectory: true)
        let graph = try WorkflowGraph(plan: plan)
        var report = WorkflowFinalizationReport()
        for step in graph.orderedSteps where step.role != .review {
            try Task.checkCancellation()
            let current = try store.loadWorkflow(workflowID)
            guard let attempt = graph.latestAttempt(for: step.id, in: current),
                  current.execution?.results.contains(where: { $0.attemptID == attempt.id }) == false else { continue }
            do {
                guard let command = try store.commands(workflowID: workflowID).first(where: { $0.id == attempt.commandID }),
                      command.submissionStarted else { throw WorkflowArtifactError.incomplete }
                let dispatch = try JSONDecoder().decode(WorkflowDispatch.self, from: command.payload)
                if try await finalize(dispatch, now: now, directory: directory, identity: identity) {
                    report.completedAttemptIDs.append(attempt.id)
                } else { report.pendingAttemptIDs.append(attempt.id) }
            } catch is CancellationError { throw CancellationError() }
            catch {
                try Task.checkCancellation()
                report.failures.append(.init(attemptID: attempt.id, error: error))
            }
        }
        return report
    }

    /// Explicitly finalize one human-selected call; never scan or advance other manual steps.
    func finalizeSelected(_ dispatch: WorkflowDispatch, now: Date = Date()) async throws -> Bool {
        guard !busy, now.timeIntervalSince1970.isFinite else { throw WorkflowError.conflict }
        _ = try WorkflowArtifactBridge.current(dispatch, store: bridge.store, now: now)
        let (directory, lease, identity) = try recoveryLease(dispatch.workflowID)
        busy = true; defer { busy = false; lease.release() }
        return try await finalize(dispatch, now: now, directory: directory, identity: identity)
    }

    public func recovery(workflowID: UUID, attemptID: UUID) async throws -> WorkflowFinalizationRecoverySnapshot {
        guard !busy else { throw WorkflowError.conflict }
        let (directory, lease, identity) = try recoveryLease(workflowID)
        busy = true; defer { busy = false; lease.release() }
        return try await recoverySnapshot(workflowID: workflowID, attemptID: attemptID, directory: directory, identity: identity)
    }
    public func abandonment(workflowID: UUID, attemptID: UUID) async throws -> WorkflowFinalizationAbandonment? {
        guard !busy else { throw WorkflowError.conflict }
        let (directory, lease, identity) = try recoveryLease(workflowID)
        busy = true; defer { busy = false; lease.release() }
        let current = try await recoverySnapshot(workflowID: workflowID, attemptID: attemptID, directory: directory, identity: identity)
        let file = abandonmentFile(attemptID)
        guard try RuntimeStoragePolicy.exists(file) else { return nil }
        let value = try RuntimeStoragePolicy.read(WorkflowFinalizationAbandonment.self, at: file)
        try value.confirmation.validate()
        guard current.matchesRecords(value.snapshot), value.confirmedAt.timeIntervalSince1970.isFinite
        else { throw WorkflowValidationError.invalidBinding }
        return value
    }
    /// Retires the original selection. It never creates a result, retries the attempt,
    /// or interprets a human attestation as process/validation evidence.
    public func confirmAbandonment(_ snapshot: WorkflowFinalizationRecoverySnapshot,
                                   confirmation: WorkflowTerminationConfirmation) async throws -> WorkflowFinalizationAbandonment {
        guard !busy else { throw WorkflowError.conflict }
        try confirmation.validate()
        let (directory, lease, identity) = try recoveryLease(snapshot.workflowID)
        busy = true; defer { busy = false; lease.release() }
        let current = try await recoverySnapshot(workflowID: snapshot.workflowID, attemptID: snapshot.attemptID,
                                                 directory: directory, identity: identity)
        guard current.matchesRecords(snapshot),
              current.validations.allSatisfy({ $0.observation != .alive && !$0.liveGroupObserved })
        else { throw WorkflowValidationError.invalidBinding }
        let file = abandonmentFile(snapshot.attemptID)
        let abandonment: WorkflowFinalizationAbandonment
        if try RuntimeStoragePolicy.exists(file) {
            abandonment = try RuntimeStoragePolicy.read(WorkflowFinalizationAbandonment.self, at: file)
            guard abandonment.snapshot == snapshot, abandonment.confirmation == confirmation else { throw WorkflowValidationError.invalidBinding }
        } else {
            abandonment = .init(snapshot: snapshot, confirmation: confirmation, confirmedAt: Date())
            // Persist the decision before touching the other store. A partial release still
            // retires this attempt but keeps every unresolved run blocking future submissions.
            let selection = try RuntimeStoragePolicy.read(WorkflowFinalizationRecord.self, at: selectionFile(snapshot.attemptID))
            try await bridge.preserveAbandonment(abandonment, dispatch: selection.dispatch)
            try await checkpoint(.abandonmentSaved)
        }
        for validation in snapshot.validations where !validation.resolved {
            if let release = try await bridge.runner.terminationRelease(id: validation.id) {
                guard release.snapshot.matchesRecord(validation) else { throw WorkflowValidationError.invalidBinding }
            } else {
                _ = try await bridge.runner.confirmTermination(validation, confirmation: confirmation)
                try await checkpoint(.terminationReleased(validation.id))
            }
        }
        try identity.validate(directory: true, privateDirectory: true)
        return abandonment
    }

    private func selectionFile(_ id: UUID) -> URL { bridge.store.directory.appendingPathComponent("artifacts/finalization-selection-\(id).json") }
    private func abandonmentFile(_ id: UUID) -> URL { bridge.store.directory.appendingPathComponent("artifacts/finalization-abandonment-\(id).json") }
    func recoveryLease(_ workflowID: UUID) throws -> (URL, WorkspaceLease, RuntimeFileIdentity) {
        _ = try bridge.store.loadWorkflow(workflowID)
        let directory = bridge.store.directory.appendingPathComponent("finalization")
        try RuntimeStoragePolicy.privateDirectory(directory)
        let locks = bridge.store.directory.deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("locks")
        let lease = try WorkspaceLease(directory: directory, lockDirectory: locks)
        do { return (directory, lease, try RuntimeFileIdentity.capture(directory, directory: true, privateDirectory: true)) }
        catch { lease.release(); throw error }
    }
    private func recoverySnapshot(workflowID: UUID, attemptID: UUID, directory: URL,
                                  identity: RuntimeFileIdentity) async throws -> WorkflowFinalizationRecoverySnapshot {
        let store = bridge.store, workflow = try store.loadWorkflow(workflowID)
        let selection = try RuntimeStoragePolicy.read(WorkflowFinalizationRecord.self, at: selectionFile(attemptID))
        guard selection == selection.selection, selection.dispatch.workflowID == workflowID,
              selection.dispatch.projectID == workflow.projectID, selection.dispatch.attempt.id == attemptID,
              let attempt = workflow.attempts.first(where: { $0.id == attemptID }), attempt.runtime == selection.runtime,
              let command = try store.commands(workflowID: workflowID).first(where: { $0.id == attempt.commandID }),
              try JSONDecoder().decode(WorkflowDispatch.self, from: command.payload) == selection.dispatch,
              let plan = workflow.plans.first(where: { $0.id == attempt.planID }), plan.digest == selection.dispatch.planDigest,
              let step = plan.steps.first(where: { $0.id == attempt.stepID }), step.role == .implementation,
              selection.validations.map(\.validationID) == step.validationIDs.sorted(),
              Set(selection.validations.map(\.id)).count == selection.validations.count,
              selection.artifact.attemptID == attemptID,
              try await bridge.artifacts.artifact(id: selection.artifact.id) == selection.artifact
        else { throw WorkflowValidationError.invalidBinding }
        let preparation = try RuntimeStoragePolicy.read(WorkflowArtifactPreparation.self,
            at: store.directory.appendingPathComponent("artifacts/preparation-\(attemptID).json"))
        guard preparation.space.dispatch == selection.dispatch,
              try WorkflowDigest.hash(WorkflowDigest.encode(preparation)) == selection.preparationDigest
        else { throw WorkflowValidationError.invalidBinding }
        try identity.validate(directory: true, privateDirectory: true)
        let file = directory.appendingPathComponent("\(attemptID).json")
        let progress = try RuntimeStoragePolicy.exists(file) ? RuntimeStoragePolicy.read(WorkflowFinalizationRecord.self, at: file) : nil
        if let progress {
            guard progress.selection == selection, progress.validations.allSatisfy({ $0.resultDigest == nil || $0.submissionStarted })
            else { throw WorkflowValidationError.invalidBinding }
        }
        var validations: [WorkflowValidationRecoverySnapshot] = []
        for selected in selection.validations {
            let snapshot = try await bridge.runner.recovery(id: selected.id, artifact: selection.artifact, validationID: selected.validationID)
            if let digest = progress?.validations.first(where: { $0.id == selected.id })?.resultDigest {
                guard let result = try await bridge.runner.result(id: selected.id),
                      try WorkflowDigest.hash(WorkflowDigest.encode(result)) == digest else { throw WorkflowValidationError.invalidBinding }
            }
            validations.append(snapshot)
        }
        try identity.validate(directory: true, privateDirectory: true)
        return try .init(workflowID: workflowID, attemptID: attemptID, selectionDigest: WorkflowDigest.hash(WorkflowDigest.encode(selection)),
                         progressDigest: progress.map { WorkflowDigest.hash(try WorkflowDigest.encode($0)) }, validations: validations)
    }

    private func finalize(_ dispatch: WorkflowDispatch, now: Date, directory: URL, identity: RuntimeFileIdentity) async throws -> Bool {
        let store = bridge.store
        let initial = try WorkflowArtifactBridge.current(dispatch, store: store, now: max(now, Date()))
        guard let terminal = try await runtime.artifactCompletion(dispatch) else { return false }
        try Task.checkCancellation()
        if dispatch.attempt.role != .implementation {
            _ = try await bridge.finishDocument(dispatch, runtime: runtime, coordinator: coordinator, now: now)
            return true
        }
        let preparation = terminal.preparation, manifest = preparation.context.manifest
        guard manifest.instructions == bridge.instructions, manifest.instructionVersion == bridge.instructionVersion,
              manifest.testConfigurationVersion == bridge.testConfigurationVersion, preparation.allowedPaths == bridge.allowedPaths,
              try RuntimeStoragePolicy.read(WorkflowArtifactPreparation.self,
                at: store.directory.appendingPathComponent("artifacts/preparation-\(dispatch.attempt.id).json")) == preparation,
              let reference = initial.attempts.first(where: { $0.id == dispatch.attempt.id })?.runtime,
              let step = initial.plans.first(where: { $0.id == dispatch.attempt.planID })?.steps.first(where: { $0.id == dispatch.attempt.stepID })
        else { throw WorkflowArtifactError.invalidBinding }
        // A completion saved before the aggregate CAS keeps its original selection, including
        // a selection made by the lower-level bridge before this orchestrator was introduced.
        let completionFile = store.directory.appendingPathComponent("artifacts/completion-\(dispatch.attempt.id).json")
        if try RuntimeStoragePolicy.exists(completionFile) {
            let completion = try RuntimeStoragePolicy.read(WorkflowArtifactCompletionRecord.self, at: completionFile)
            _ = try await bridge.finish(dispatch, runtime: runtime, coordinator: coordinator,
                                        validationRunIDs: completion.validationRuns.map(\.id), now: now)
            return true
        }
        _ = try WorkflowArtifactBridge.current(dispatch, store: store, now: max(now, Date()))
        let artifact = try await bridge.artifacts.finalize(attemptID: dispatch.attempt.id)
        _ = try await bridge.artifacts.completionArtifact(preparation.space)
        _ = try WorkflowArtifactBridge.current(dispatch, store: store, now: max(now, Date()))
        let file = directory.appendingPathComponent("\(dispatch.attempt.id).json")
        let selectionFile = store.directory.appendingPathComponent("artifacts/finalization-selection-\(dispatch.attempt.id).json")
        let preparationDigest = try WorkflowDigest.hash(WorkflowDigest.encode(preparation))
        try identity.validate(directory: true, privateDirectory: true)
        var record: WorkflowFinalizationRecord
        if try RuntimeStoragePolicy.exists(file) {
            record = try RuntimeStoragePolicy.read(WorkflowFinalizationRecord.self, at: file)
            guard record.dispatch == dispatch, record.runtime == reference, record.preparationDigest == preparationDigest,
                  record.artifact == artifact, record.validations.map(\.validationID) == step.validationIDs.sorted(),
                  Set(record.validations.map(\.id)).count == record.validations.count,
                  record.validations.allSatisfy({ validation in
                      validation.resultDigest.map { validation.submissionStarted && WorkflowDigest.isValid($0) } ?? true
                  }),
                  try RuntimeStoragePolicy.read(WorkflowFinalizationRecord.self, at: selectionFile) == record.selection
            else { throw WorkflowArtifactError.invalidBinding }
        } else {
            // The immutable selection survives a missing mutable progress record. Never
            // invent replacement run IDs after that cross-file boundary was entered.
            guard try !RuntimeStoragePolicy.exists(selectionFile) else { throw WorkflowValidationError.incomplete }
            record = .init(dispatch: dispatch, runtime: reference, preparationDigest: preparationDigest, artifact: artifact,
                           validations: step.validationIDs.sorted().map { .init(id: UUID(), validationID: $0) })
            try await bridge.preserve(record, dispatch: dispatch, kind: "finalization-selection")
            try await checkpoint(.selectionSaved)
            try identity.validate(directory: true, privateDirectory: true)
            try RuntimeStoragePolicy.write(record, at: file)
            try await checkpoint(.intentSaved)
        }
        for index in record.validations.indices {
            try Task.checkCancellation()
            _ = try WorkflowArtifactBridge.current(dispatch, store: store, now: max(now, Date()))
            let selected = record.validations[index]
            let result: WorkflowValidationResult
            if selected.submissionStarted {
                // Absence of a result after submission is ambiguous, even if the runner has no file.
                guard let saved = try await bridge.runner.result(id: selected.id) else { throw WorkflowValidationError.incomplete }
                result = saved
            } else {
                try await requireResolvedSubmissions(workflowID: dispatch.workflowID, directory: directory, identity: identity)
                guard try await bridge.runner.state(id: selected.id) == nil else { throw WorkflowValidationError.invalidBinding }
                _ = try WorkflowArtifactBridge.current(dispatch, store: store, now: max(now, Date()))
                record.validations[index].submissionStarted = true
                try identity.validate(directory: true, privateDirectory: true)
                try RuntimeStoragePolicy.write(record, at: file)
                try await checkpoint(.submissionStarted(selected.id))
                result = try await bridge.runner.run(id: selected.id, artifactID: artifact.id, validationID: selected.validationID,
                    artifacts: bridge.artifacts, validateCurrent: {
                        _ = try WorkflowArtifactBridge.current(dispatch, store: store, now: max(now, Date()))
                    })
            }
            guard result.id == selected.id, result.artifact == artifact, result.validationID == selected.validationID,
                  result.terminationConfirmed else { throw WorkflowValidationError.incomplete }
            let digest = try WorkflowDigest.hash(WorkflowDigest.encode(result))
            guard selected.resultDigest == nil || selected.resultDigest == digest else { throw WorkflowValidationError.invalidBinding }
            record.validations[index].resultDigest = digest
            try identity.validate(directory: true, privateDirectory: true)
            try RuntimeStoragePolicy.write(record, at: file)
            try await checkpoint(.validationSaved(selected.id))
        }
        try Task.checkCancellation()
        try await checkpoint(.beforeCompletion)
        try Task.checkCancellation()
        _ = try await bridge.finish(dispatch, runtime: runtime, coordinator: coordinator, validationRunIDs: record.validations.map(\.id), now: now)
        return true
    }

    /// A submitted call with no runner record is still ambiguous. Preserve its validation
    /// slot across invalidation/retry as well as across reopen, including other attempt IDs.
    func requireResolvedSubmissions(workflowID: UUID, directory: URL, identity: RuntimeFileIdentity) async throws {
        let store = bridge.store, workflow = try store.loadWorkflow(workflowID)
        for attempt in workflow.attempts where attempt.role == .implementation {
            try identity.validate(directory: true, privateDirectory: true)
            if try RuntimeStoragePolicy.exists(abandonmentFile(attempt.id)) {
                let abandonment = try RuntimeStoragePolicy.read(WorkflowFinalizationAbandonment.self, at: abandonmentFile(attempt.id))
                try abandonment.confirmation.validate()
                let current = try await recoverySnapshot(workflowID: workflowID, attemptID: attempt.id, directory: directory, identity: identity)
                guard current.matchesRecords(abandonment.snapshot), abandonment.confirmedAt.timeIntervalSince1970.isFinite
                else { throw WorkflowValidationError.invalidBinding }
                for selected in current.validations where !selected.resolved {
                    guard let release = try await bridge.runner.terminationRelease(id: selected.id),
                          release.snapshot.matchesRecord(selected) else { throw WorkflowValidationError.incomplete }
                }
                continue
            }
            let file = directory.appendingPathComponent("\(attempt.id).json")
            let selectionFile = store.directory.appendingPathComponent("artifacts/finalization-selection-\(attempt.id).json")
            let hasRecord = try RuntimeStoragePolicy.exists(file), hasSelection = try RuntimeStoragePolicy.exists(selectionFile)
            if !hasRecord && !hasSelection { continue }
            guard hasRecord && hasSelection else { throw WorkflowValidationError.incomplete }
            let record = try RuntimeStoragePolicy.read(WorkflowFinalizationRecord.self, at: file)
            guard record.dispatch.workflowID == workflowID, record.dispatch.attempt.id == attempt.id,
                  try RuntimeStoragePolicy.read(WorkflowFinalizationRecord.self, at: selectionFile) == record.selection
            else { throw WorkflowValidationError.invalidBinding }
            for selected in record.validations where selected.submissionStarted {
                guard let result = try await bridge.runner.result(id: selected.id), result.terminationConfirmed,
                      result.artifact == record.artifact, result.validationID == selected.validationID
                else { throw WorkflowValidationError.incomplete }
                let digest = try WorkflowDigest.hash(WorkflowDigest.encode(result))
                guard selected.resultDigest == nil || selected.resultDigest == digest else { throw WorkflowValidationError.invalidBinding }
            }
        }
        try await requireResolvedCandidateSubmissions(workflowID: workflowID, identity: identity)
    }
}
