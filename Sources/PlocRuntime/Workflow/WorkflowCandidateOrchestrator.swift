import Foundation
import PlocCore

struct WorkflowCandidateValidationSelection: Codable, Equatable, Sendable {
    struct Validation: Codable, Equatable, Sendable {
        let id: UUID
        let validationID: String
        var submissionStarted = false
        var resultDigest: String?
    }
    let preparation: WorkflowCandidateReviewPreparation
    let registrationDigest: String
    var validations: [Validation]
    var dispatch: WorkflowDispatch { preparation.dispatch }
    var target: WorkflowCandidateValidationTarget {
        .init(candidate: preparation.candidate, stepID: dispatch.attempt.stepID, attemptID: dispatch.attempt.id)
    }
    var selection: Self {
        var initial = self
        for index in initial.validations.indices {
            initial.validations[index].submissionStarted = false
            initial.validations[index].resultDigest = nil
        }
        return initial
    }
}

struct WorkflowCandidateSelectionSnapshot: Codable, Equatable, Sendable {
    let directory: RuntimeFileIdentity
    let selectionDigest: String
    let progressDigest: String

    static func capture(preparation: WorkflowCandidateReviewPreparation, store: WorkflowStore,
                        registrationDigest: String) throws -> Self? {
        let id = preparation.dispatch.attempt.id
        let selectionFile = store.directory.appendingPathComponent("artifacts/candidate-selection-\(id).json")
        let directory = store.directory.appendingPathComponent("finalization")
        let progressFile = directory.appendingPathComponent("candidate-\(id).json")
        let hasSelection = try RuntimeStoragePolicy.exists(selectionFile), hasProgress = try RuntimeStoragePolicy.exists(progressFile)
        if !hasSelection && !hasProgress { return nil }
        guard hasSelection && hasProgress, let runs = preparation.candidateValidations else { throw WorkflowValidationError.incomplete }
        let identity = try RuntimeFileIdentity.capture(directory, directory: true, privateDirectory: true)
        let selection = try RuntimeStoragePolicy.read(WorkflowCandidateValidationSelection.self, at: selectionFile)
        let progress = try RuntimeStoragePolicy.read(WorkflowCandidateValidationSelection.self, at: progressFile)
        let m = preparation.context.manifest, omitted = Set(runs.map { "candidate-validation-\($0.id)" })
        let context = try WorkflowContextPacket(projectID: m.projectID, workflowID: m.workflowID, attemptID: m.attemptID,
            role: m.role, planDigest: m.planDigest, goal: m.goal, instructionVersion: m.instructionVersion,
            testConfigurationVersion: m.testConfigurationVersion, instructions: m.instructions, artifacts: m.artifacts,
            requirements: m.inputs.filter { !omitted.contains($0.id) }, inputs: preparation.context.inputs.filter { !omitted.contains($0.id) })
        let b = preparation.binding
        let baseline = try WorkflowCandidateReviewPreparation(candidate: preparation.candidate, context: context,
            binding: .init(planHash: b.planHash, baseOID: b.baseOID, instructionVersion: b.instructionVersion,
                testConfigurationVersion: b.testConfigurationVersion, manifestDigest: context.manifest.digest,
                candidateOID: b.candidateOID, targetExpectedOID: b.targetExpectedOID), dispatch: preparation.dispatch,
            results: preparation.results, completionDigests: preparation.completionDigests, manualPrompt: preparation.manualPrompt)
        guard selection == progress.selection, selection.preparation == baseline, selection.registrationDigest == registrationDigest,
              progress.validations.count == runs.count, progress.validations.map(\.id) == runs.map(\.id),
              Set(progress.validations.map(\.id)).count == runs.count else { throw WorkflowValidationError.invalidBinding }
        for (selected, result) in zip(progress.validations, runs) {
            guard selected.submissionStarted, selected.validationID == result.validationID, result.artifact == selection.target,
                  selected.resultDigest == (try WorkflowDigest.hash(WorkflowDigest.encode(result))) else { throw WorkflowValidationError.invalidBinding }
        }
        return try .init(directory: identity, selectionDigest: WorkflowDigest.hash(WorkflowDigest.encode(selection)),
            progressDigest: WorkflowDigest.hash(WorkflowDigest.encode(progress)))
    }

    func validate(store: WorkflowStore, attemptID: UUID) throws {
        try directory.validate(directory: true, privateDirectory: true)
        guard directory.path == store.directory.appendingPathComponent("finalization").path else { throw WorkflowValidationError.invalidBinding }
        let selection = try RuntimeStoragePolicy.read(WorkflowCandidateValidationSelection.self,
            at: store.directory.appendingPathComponent("artifacts/candidate-selection-\(attemptID).json"))
        _ = try store.loadWorkflow(selection.dispatch.workflowID)
        let progress = try RuntimeStoragePolicy.read(WorkflowCandidateValidationSelection.self,
            at: URL(fileURLWithPath: directory.path).appendingPathComponent("candidate-\(attemptID).json"))
        guard selection.dispatch.attempt.id == attemptID, selection == progress.selection,
              try WorkflowDigest.hash(WorkflowDigest.encode(selection)) == selectionDigest,
              try WorkflowDigest.hash(WorkflowDigest.encode(progress)) == progressDigest else { throw WorkflowValidationError.invalidBinding }
        try directory.validate(directory: true, privateDirectory: true)
    }
}

extension WorkflowArtifactOrchestrator {
    /// Runs the registered candidate checks and preserves the review input. Does not submit a provider or approve a review.
    public func prepareCandidateReview(_ dispatch: WorkflowDispatch, manualPrompt: String? = nil) async throws -> WorkflowCandidateReviewPreparation {
        guard !busy else { throw WorkflowError.conflict }
        let (directory, lease, identity) = try recoveryLease(dispatch.workflowID)
        busy = true; defer { busy = false; lease.release() }
        try Task.checkCancellation()
        let registrationDigest = try await bridge.runner.registrationDigest()
        let input = try await bridge.makeReview(dispatch, manualPrompt: manualPrompt)
        let store = bridge.store, attemptID = dispatch.attempt.id
        let workflow = try WorkflowArtifactBridge.current(dispatch, store: store)
        guard let step = workflow.plans.first(where: { $0.id == dispatch.attempt.planID })?.steps.first(where: { $0.id == dispatch.attempt.stepID }),
              step.role == .review, !step.validationIDs.isEmpty else { throw WorkflowArtifactError.invalidBinding }
        let file = candidateProgressFile(attemptID), selectionFile = candidateSelectionFile(attemptID)
        let preparationFile = store.directory.appendingPathComponent("artifacts/review-preparation-\(attemptID).json")
        try identity.validate(directory: true, privateDirectory: true)
        var record: WorkflowCandidateValidationSelection
        if try RuntimeStoragePolicy.exists(file) {
            record = try RuntimeStoragePolicy.read(WorkflowCandidateValidationSelection.self, at: file)
            guard record.preparation == input, record.registrationDigest == registrationDigest,
                  record.validations.map(\.validationID) == step.validationIDs.sorted()
            else { throw WorkflowValidationError.invalidBinding }
            try checkCandidateRecords(record, identity: identity)
        } else {
            guard try !RuntimeStoragePolicy.exists(selectionFile), try !RuntimeStoragePolicy.exists(preparationFile)
            else { throw WorkflowValidationError.incomplete }
            try Self.requireUnsubmittedReview(dispatch, store: store)
            record = .init(preparation: input, registrationDigest: registrationDigest,
                validations: step.validationIDs.sorted().map { .init(id: UUID(), validationID: $0) })
            try await bridge.preserve(record, dispatch: dispatch, kind: "candidate-selection")
            try await checkpoint(.selectionSaved)
            try identity.validate(directory: true, privateDirectory: true)
            guard try RuntimeStoragePolicy.read(WorkflowCandidateValidationSelection.self, at: selectionFile) == record,
                  try !RuntimeStoragePolicy.exists(file) else { throw WorkflowValidationError.invalidBinding }
            try RuntimeStoragePolicy.write(record, at: file)
            try await checkpoint(.intentSaved)
        }
        for index in record.validations.indices {
            try Task.checkCancellation()
            try input.validateCurrent(store: store)
            try checkCandidateRecords(record, identity: identity)
            let selected = record.validations[index]
            let result: WorkflowCandidateValidationResult
            if selected.submissionStarted {
                guard let saved = try await bridge.runner.candidateResult(id: selected.id) else { throw WorkflowValidationError.incomplete }
                result = saved
            } else {
                try await requireResolvedSubmissions(workflowID: dispatch.workflowID, directory: directory, identity: identity)
                guard try await bridge.runner.state(id: selected.id) == nil else { throw WorkflowValidationError.invalidBinding }
                try Self.requireUnsubmittedReview(dispatch, store: store)
                try checkCandidateRecords(record, identity: identity)
                record.validations[index].submissionStarted = true
                try RuntimeStoragePolicy.write(record, at: file)
                try await checkpoint(.submissionStarted(selected.id))
                let submitted = record
                result = try await bridge.runner.runCandidate(id: selected.id, target: record.target,
                    validationID: selected.validationID, artifacts: bridge.artifacts, validateCurrent: {
                        try Self.requireUnsubmittedReview(dispatch, store: store)
                        try input.validateCurrent(store: store)
                        try identity.validate(directory: true, privateDirectory: true)
                        guard try RuntimeStoragePolicy.read(WorkflowCandidateValidationSelection.self, at: file) == submitted,
                              try RuntimeStoragePolicy.read(WorkflowCandidateValidationSelection.self, at: selectionFile) == submitted.selection
                        else { throw WorkflowValidationError.invalidBinding }
                    })
            }
            try Task.checkCancellation()
            guard result.id == selected.id, result.artifact == record.target, result.validationID == selected.validationID,
                  result.terminationConfirmed else { throw WorkflowValidationError.incomplete }
            try await checkpoint(.validationReturned(selected.id))
            let digest = try WorkflowDigest.hash(WorkflowDigest.encode(result))
            guard selected.resultDigest == nil || selected.resultDigest == digest else { throw WorkflowValidationError.invalidBinding }
            try checkCandidateRecords(record, identity: identity)
            record.validations[index].resultDigest = digest
            try RuntimeStoragePolicy.write(record, at: file)
            try await checkpoint(.validationSaved(selected.id))
        }
        try Task.checkCancellation()
        try await checkpoint(.beforeCompletion)
        try Task.checkCancellation()
        try checkCandidateRecords(record, identity: identity)
        if try !RuntimeStoragePolicy.exists(preparationFile) { try Self.requireUnsubmittedReview(dispatch, store: store) }
        let prepared = try await bridge.prepareReview(dispatch, validationRunIDs: record.validations.map(\.id), manualPrompt: manualPrompt)
        try checkCandidateRecords(record, identity: identity)
        try await checkpoint(.preparationSaved)
        return prepared
    }

    func candidateSelectionFile(_ id: UUID) -> URL { bridge.store.directory.appendingPathComponent("artifacts/candidate-selection-\(id).json") }
    func candidateProgressFile(_ id: UUID) -> URL { bridge.store.directory.appendingPathComponent("finalization/candidate-\(id).json") }

    private nonisolated static func requireUnsubmittedReview(_ dispatch: WorkflowDispatch, store: WorkflowStore) throws {
        let workflow = try WorkflowArtifactBridge.current(dispatch, store: store)
        guard dispatch.attempt.role == .review,
              workflow.attempts.first(where: { $0.id == dispatch.attempt.id })?.runtime == nil,
              let command = try store.commands(workflowID: dispatch.workflowID).first(where: { $0.id == dispatch.attempt.commandID }),
              !command.submissionStarted else { throw WorkflowValidationError.invalidBinding }
    }

    func checkCandidateRecords(_ record: WorkflowCandidateValidationSelection, identity: RuntimeFileIdentity) throws {
        try identity.validate(directory: true, privateDirectory: true)
        _ = try bridge.store.loadWorkflow(record.dispatch.workflowID)
        guard !record.validations.isEmpty, WorkflowDigest.isValid(record.registrationDigest), record.preparation.candidateValidations == nil,
              record.preparation.candidateValidationRecords == nil, record.preparation.candidateSelection == nil,
              Set(record.validations.map(\.id)).count == record.validations.count,
              record.validations.allSatisfy({ selected in
                  selected.resultDigest.map { selected.submissionStarted && WorkflowDigest.isValid($0) } ?? true
              }),
              try RuntimeStoragePolicy.read(WorkflowCandidateValidationSelection.self, at: candidateSelectionFile(record.dispatch.attempt.id)) == record.selection,
              try RuntimeStoragePolicy.read(WorkflowCandidateValidationSelection.self, at: candidateProgressFile(record.dispatch.attempt.id)) == record
        else { throw WorkflowValidationError.invalidBinding }
    }

    func requireResolvedCandidateSubmissions(workflowID: UUID, identity: RuntimeFileIdentity) async throws {
        let workflow = try bridge.store.loadWorkflow(workflowID)
        for attempt in workflow.attempts where attempt.role == .review {
            try identity.validate(directory: true, privateDirectory: true)
            if try RuntimeStoragePolicy.exists(candidateAbandonmentFile(attempt.id)) {
                let current = try await candidateRecoverySnapshot(workflowID: workflowID, attemptID: attempt.id, identity: identity)
                guard try readCandidateAbandonment(current) != nil else { throw WorkflowValidationError.invalidBinding }
                for selected in current.validations where !selected.resolved {
                    guard let release = try await bridge.runner.candidateTerminationRelease(id: selected.id),
                          release.snapshot.matchesRecord(selected) else { throw WorkflowValidationError.incomplete }
                }
                continue
            }
            let hasSelection = try RuntimeStoragePolicy.exists(candidateSelectionFile(attempt.id))
            let hasProgress = try RuntimeStoragePolicy.exists(candidateProgressFile(attempt.id))
            if !hasSelection && !hasProgress { continue }
            guard hasSelection && hasProgress else { throw WorkflowValidationError.incomplete }
            let record = try RuntimeStoragePolicy.read(WorkflowCandidateValidationSelection.self, at: candidateProgressFile(attempt.id))
            guard record.dispatch.workflowID == workflowID, record.dispatch.attempt.id == attempt.id,
                  try await bridge.runner.registrationDigest() == record.registrationDigest else { throw WorkflowValidationError.invalidBinding }
            try checkCandidateRecords(record, identity: identity)
            for selected in record.validations where selected.submissionStarted {
                guard let result = try await bridge.runner.candidateResult(id: selected.id), result.terminationConfirmed,
                      result.artifact == record.target, result.validationID == selected.validationID
                else { throw WorkflowValidationError.incomplete }
                let digest = try WorkflowDigest.hash(WorkflowDigest.encode(result))
                guard selected.resultDigest == nil || selected.resultDigest == digest else { throw WorkflowValidationError.invalidBinding }
            }
        }
    }
}
