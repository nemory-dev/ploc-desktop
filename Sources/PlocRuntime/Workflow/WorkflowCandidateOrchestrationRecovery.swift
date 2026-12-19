import Foundation
import PlocCore

public struct WorkflowCandidateRecoverySnapshot: Codable, Equatable, Sendable {
    public let workflowID: UUID
    public let attemptID: UUID
    public let selectionDigest: String
    public let progressDigest: String?
    public let validations: [WorkflowCandidateValidationRecovery]
    func matchesRecords(_ other: Self) -> Bool {
        workflowID == other.workflowID && attemptID == other.attemptID && selectionDigest == other.selectionDigest &&
        progressDigest == other.progressDigest && validations.count == other.validations.count &&
        zip(validations, other.validations).allSatisfy { $0.matchesRecord($1) }
    }
}

public struct WorkflowCandidateAbandonment: Codable, Equatable, Sendable {
    public let snapshot: WorkflowCandidateRecoverySnapshot
    public let confirmation: WorkflowTerminationConfirmation
    public let confirmedAt: Date
}

extension WorkflowArtifactOrchestrator {
    public func candidateRecovery(workflowID: UUID, attemptID: UUID) async throws -> WorkflowCandidateRecoverySnapshot {
        guard !busy else { throw WorkflowError.conflict }
        let (_, lease, identity) = try recoveryLease(workflowID)
        busy = true; defer { busy = false; lease.release() }
        return try await candidateRecoverySnapshot(workflowID: workflowID, attemptID: attemptID, identity: identity)
    }
    /// Explicit local human attestation. Retires this selection without changing its results or provider slot.
    public func confirmAbandonment(_ snapshot: WorkflowCandidateRecoverySnapshot,
                                   confirmation: WorkflowTerminationConfirmation) async throws -> WorkflowCandidateAbandonment {
        guard !busy else { throw WorkflowError.conflict }
        try confirmation.validate()
        let (_, lease, identity) = try recoveryLease(snapshot.workflowID)
        busy = true; defer { busy = false; lease.release() }
        let current = try await candidateRecoverySnapshot(workflowID: snapshot.workflowID, attemptID: snapshot.attemptID, identity: identity)
        guard current.matchesRecords(snapshot), current.validations.allSatisfy({ $0.observation != .alive && !$0.liveGroupObserved })
        else { throw WorkflowValidationError.invalidBinding }
        let abandonment: WorkflowCandidateAbandonment
        if let saved = try readCandidateAbandonment(current) {
            guard saved.snapshot == snapshot, saved.confirmation == confirmation else { throw WorkflowValidationError.invalidBinding }
            abandonment = saved
        } else {
            let selection = try RuntimeStoragePolicy.read(WorkflowCandidateValidationSelection.self, at: candidateSelectionFile(snapshot.attemptID))
            abandonment = .init(snapshot: snapshot, confirmation: confirmation, confirmedAt: Date())
            try await bridge.preserveCandidateAbandonment(abandonment, dispatch: selection.dispatch)
            try await checkpoint(.abandonmentSaved)
        }
        for validation in snapshot.validations where !validation.resolved {
            if let release = try await bridge.runner.candidateTerminationRelease(id: validation.id) {
                guard release.snapshot.matchesRecord(validation) else { throw WorkflowValidationError.invalidBinding }
            } else {
                _ = try await bridge.runner.confirmTermination(validation, confirmation: confirmation)
                try await checkpoint(.terminationReleased(validation.id))
            }
        }
        try identity.validate(directory: true, privateDirectory: true)
        return abandonment
    }
    /// Returns the original decision even when the subsequent runner releases are incomplete.
    public func candidateAbandonment(workflowID: UUID, attemptID: UUID) async throws -> WorkflowCandidateAbandonment? {
        guard !busy else { throw WorkflowError.conflict }
        let (_, lease, identity) = try recoveryLease(workflowID)
        busy = true; defer { busy = false; lease.release() }
        let snapshot = try await candidateRecoverySnapshot(workflowID: workflowID, attemptID: attemptID, identity: identity)
        return try readCandidateAbandonment(snapshot)
    }

    func candidateAbandonmentFile(_ id: UUID) -> URL { bridge.store.directory.appendingPathComponent("artifacts/candidate-abandonment-\(id).json") }
    func readCandidateAbandonment(_ current: WorkflowCandidateRecoverySnapshot) throws -> WorkflowCandidateAbandonment? {
        let file = candidateAbandonmentFile(current.attemptID)
        guard try RuntimeStoragePolicy.exists(file) else { return nil }
        let value = try RuntimeStoragePolicy.read(WorkflowCandidateAbandonment.self, at: file)
        try value.confirmation.validate()
        guard current.matchesRecords(value.snapshot), value.confirmedAt.timeIntervalSince1970.isFinite
        else { throw WorkflowValidationError.invalidBinding }
        return value
    }

    func candidateRecoverySnapshot(workflowID: UUID, attemptID: UUID,
                                   identity: RuntimeFileIdentity) async throws -> WorkflowCandidateRecoverySnapshot {
        let store = bridge.store, workflow = try store.loadWorkflow(workflowID)
        let selection = try RuntimeStoragePolicy.read(WorkflowCandidateValidationSelection.self, at: candidateSelectionFile(attemptID))
        let preparation = selection.preparation, dispatch = selection.dispatch
        guard selection == selection.selection, dispatch.workflowID == workflowID, dispatch.projectID == workflow.projectID,
              try await bridge.runner.registrationDigest() == selection.registrationDigest,
              dispatch.attempt.id == attemptID, preparation.candidateValidations == nil, preparation.candidateValidationRecords == nil,
              preparation.candidateSelection == nil,
              let attempt = workflow.attempts.first(where: { $0.id == attemptID }),
              let command = try store.commands(workflowID: workflowID).first(where: { $0.id == attempt.commandID }),
              try JSONDecoder().decode(WorkflowDispatch.self, from: command.payload) == dispatch,
              let plan = workflow.plans.first(where: { $0.id == attempt.planID }), plan.digest == dispatch.planDigest,
              let step = plan.steps.first(where: { $0.id == attempt.stepID }), step.role == .review,
              !selection.validations.isEmpty, selection.validations.map(\.validationID) == step.validationIDs.sorted(),
              Set(selection.validations.map(\.id)).count == selection.validations.count,
              preparation.results.count == preparation.completionDigests.count,
              preparation.candidate.artifactIDs == preparation.results.compactMap({ $0.artifact?.id }),
              try await bridge.artifacts.candidate(artifactIDs: preparation.candidate.artifactIDs) == preparation.candidate
        else { throw WorkflowValidationError.invalidBinding }
        for (index, result) in preparation.results.enumerated() {
            let completion = try RuntimeStoragePolicy.read(WorkflowArtifactCompletionRecord.self,
                at: store.directory.appendingPathComponent("artifacts/completion-\(result.attemptID).json"))
            guard completion.result == result,
                  try WorkflowDigest.hash(WorkflowDigest.encode(completion)) == preparation.completionDigests[index]
            else { throw WorkflowValidationError.invalidBinding }
        }
        try identity.validate(directory: true, privateDirectory: true)
        let file = candidateProgressFile(attemptID)
        let progress = try RuntimeStoragePolicy.exists(file) ? RuntimeStoragePolicy.read(WorkflowCandidateValidationSelection.self, at: file) : nil
        if let progress { try checkCandidateRecords(progress, identity: identity) }
        var validations: [WorkflowCandidateValidationRecovery] = []
        for (index, selected) in selection.validations.enumerated() {
            let snapshot = try await bridge.runner.recovery(id: selected.id, candidate: selection.target, validationID: selected.validationID)
            guard snapshot.registrationDigest == selection.registrationDigest else { throw WorkflowValidationError.invalidBinding }
            if let progress {
                guard progress.validations[index].submissionStarted || snapshot.recordDigest == nil else { throw WorkflowValidationError.invalidBinding }
                if let digest = progress.validations[index].resultDigest {
                    guard let result = try await bridge.runner.candidateResult(id: selected.id),
                          try WorkflowDigest.hash(WorkflowDigest.encode(result)) == digest else { throw WorkflowValidationError.invalidBinding }
                }
            }
            validations.append(snapshot)
        }
        try identity.validate(directory: true, privateDirectory: true)
        guard try RuntimeStoragePolicy.read(WorkflowCandidateValidationSelection.self, at: candidateSelectionFile(attemptID)) == selection,
              (try RuntimeStoragePolicy.exists(file) ? RuntimeStoragePolicy.read(WorkflowCandidateValidationSelection.self, at: file) : nil) == progress
        else { throw WorkflowValidationError.invalidBinding }
        return try .init(workflowID: workflowID, attemptID: attemptID, selectionDigest: WorkflowDigest.hash(WorkflowDigest.encode(selection)),
            progressDigest: progress.map { WorkflowDigest.hash(try WorkflowDigest.encode($0)) }, validations: validations)
    }
}
