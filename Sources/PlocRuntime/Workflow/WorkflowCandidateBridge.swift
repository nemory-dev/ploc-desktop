import Foundation
import PlocCore

public struct WorkflowCandidateReviewAssessment: Sendable {
    public let review: WorkflowClaudeReview
    public let blockers: Set<WorkflowReviewBlocker>
}

public struct WorkflowCandidateReviewPreparation: Codable, Equatable, Sendable {
    public let candidate: WorkflowGitCandidate
    public let context: WorkflowContextPacket
    public let binding: WorkflowReviewBinding
    let dispatch: WorkflowDispatch
    let results: [WorkflowStepResult]
    let completionDigests: [String]
    /// nil identifies legacy preparation without integrated candidate validation.
    public var candidateValidations: [WorkflowCandidateValidationResult]?
    var candidateValidationRecords: [WorkflowValidationRecordSnapshot]?
    var candidateSelection: WorkflowCandidateSelectionSnapshot? = nil
    public var manualPrompt: String? = nil

    /// No awaits: used immediately before GO. Historical evidence never restores a stale selection.
    func validateCurrent(store: WorkflowStore) throws {
        try validateEvidence(store: store, record: WorkflowArtifactBridge.current(dispatch, store: store))
    }
    func validateEvidence(store: WorkflowStore, record: WorkflowRecord) throws {
        guard dispatch.attempt.role == .review,
              let plan = record.plans.first(where: { $0.id == dispatch.attempt.planID }) else { throw WorkflowArtifactError.invalidBinding }
        let graph = try WorkflowGraph(plan: plan), current = graph.satisfiedArtifacts(in: record)
        let producerIDs = graph.orderedSteps.filter { $0.role != .review }.map(\.id)
        guard results.count == producerIDs.count, completionDigests.count == results.count,
              results.compactMap(\.artifact) == producerIDs.compactMap({ current[$0] }),
              candidate.artifactIDs == results.compactMap({ $0.artifact?.id }) else { throw WorkflowArtifactError.invalidBinding }
        for (index, result) in results.enumerated() {
            guard record.execution?.results.contains(result) == true,
                  record.execution?.timedOutAttemptIDs.contains(result.attemptID) == false else { throw WorkflowArtifactError.invalidBinding }
            let completion = try RuntimeStoragePolicy.read(WorkflowArtifactCompletionRecord.self,
                at: store.directory.appendingPathComponent("artifacts/completion-\(result.attemptID).json"))
            guard try WorkflowDigest.hash(WorkflowDigest.encode(completion)) == completionDigests[index]
            else { throw WorkflowArtifactError.invalidBinding }
        }
        guard candidateValidations?.map(\.id) == candidateValidationRecords?.map(\.id)
        else { throw WorkflowArtifactError.invalidBinding }
        for snapshot in candidateValidationRecords ?? [] { try snapshot.validate() }
        if let candidateSelection { try candidateSelection.validate(store: store, attemptID: dispatch.attempt.id) }
    }

    func validateSelectedRecords(store: WorkflowStore) throws {
        if let candidateSelection { try candidateSelection.validate(store: store, attemptID: dispatch.attempt.id) }
        else {
            guard try !RuntimeStoragePolicy.exists(store.directory.appendingPathComponent("artifacts/candidate-selection-\(dispatch.attempt.id).json")),
                  try !RuntimeStoragePolicy.exists(store.directory.appendingPathComponent("finalization/candidate-\(dispatch.attempt.id).json"))
            else { throw WorkflowValidationError.invalidBinding }
        }
    }
}

extension WorkflowArtifactBridge {
    public func candidateValidationTarget(_ dispatch: WorkflowDispatch) async throws -> WorkflowCandidateValidationTarget {
        let preparation = try await makeReview(dispatch)
        return .init(candidate: preparation.candidate, stepID: dispatch.attempt.stepID, attemptID: dispatch.attempt.id)
    }
    public func prepareReview(_ dispatch: WorkflowDispatch, validationRunIDs: [UUID], manualPrompt: String? = nil) async throws -> WorkflowCandidateReviewPreparation {
        let result = try await makeReview(dispatch, validationRunIDs: validationRunIDs, manualPrompt: manualPrompt)
        try preserve(result, dispatch: dispatch, kind: "review-preparation", validating: { try result.validateSelectedRecords(store: self.store) })
        return result
    }
    public func assessCurrentReview(_ dispatch: WorkflowDispatch, runtime: WorkflowRuntimeBinding,
                                    dispositions: [WorkflowReviewDisposition]) async throws -> WorkflowCandidateReviewAssessment {
        let preparation = try RuntimeStoragePolicy.read(WorkflowCandidateReviewPreparation.self,
            at: store.directory.appendingPathComponent("artifacts/review-preparation-\(dispatch.attempt.id).json"))
        try await validateReview(preparation, dispatch: dispatch)
        guard let review = try await currentReviewResult(dispatch, runtime: runtime) else { throw WorkflowArtifactError.incomplete }
        let record = try Self.current(dispatch, store: store)
        guard let step = record.plans.first(where: { $0.id == dispatch.attempt.planID })?.steps.first(where: { $0.id == dispatch.attempt.stepID })
        else { throw WorkflowArtifactError.invalidBinding }
        let target = WorkflowCandidateValidationTarget(candidate: preparation.candidate, stepID: step.id, attemptID: dispatch.attempt.id)
        let blockers = try review.result.blockers(expected: preparation.binding, attemptID: dispatch.attempt.id,
            validationTargetDigest: target.digest, requiredValidationIDs: step.validationIDs,
            validations: (preparation.candidateValidations ?? []).map { try $0.evidence }, dispositions: dispositions,
            readOnlyVerified: review.source == .synthetic, inputComplete: true)
        // Eligibility only; no disposition, approval, result adoption or workflow transition is written.
        try await validateReview(preparation, dispatch: dispatch)
        return .init(review: review, blockers: blockers)
    }
    public func prepareReview(_ dispatch: WorkflowDispatch) async throws -> WorkflowCandidateReviewPreparation {
        let result = try await makeReview(dispatch)
        try preserve(result, dispatch: dispatch, kind: "review-preparation", validating: { try result.validateSelectedRecords(store: self.store) })
        return result
    }

    func validateReview(_ preparation: WorkflowCandidateReviewPreparation, dispatch: WorkflowDispatch) async throws {
        guard preparation.dispatch == dispatch,
              try RuntimeStoragePolicy.read(WorkflowCandidateReviewPreparation.self,
                at: store.directory.appendingPathComponent("artifacts/review-preparation-\(dispatch.attempt.id).json")) == preparation,
              try await makeReview(dispatch, validationRunIDs: preparation.candidateValidations?.map(\.id), manualPrompt: preparation.manualPrompt) == preparation
        else { throw WorkflowArtifactError.invalidBinding }
        try preparation.validateCurrent(store: store)
    }

    /// Returns a current, exactly bound review. Per-candidate validation, dispositions and approval
    /// are still separate gates; this does not finish the review step or the workflow.
    public func currentReviewResult(_ dispatch: WorkflowDispatch, runtime: WorkflowRuntimeBinding) async throws -> WorkflowClaudeReview? {
        let preparation = try RuntimeStoragePolicy.read(WorkflowCandidateReviewPreparation.self,
            at: store.directory.appendingPathComponent("artifacts/review-preparation-\(dispatch.attempt.id).json"))
        try await validateReview(preparation, dispatch: dispatch)
        let review = try await runtime.reviewResult(dispatch)
        if let review, review.result.binding != preparation.binding { throw WorkflowArtifactError.invalidBinding }
        try await validateReview(preparation, dispatch: dispatch)
        return review
    }

    func makeReview(_ dispatch: WorkflowDispatch, validationRunIDs: [UUID]? = nil, manualPrompt: String? = nil) async throws -> WorkflowCandidateReviewPreparation {
        let record = try Self.current(dispatch, store: store)
        guard dispatch.attempt.role == .review,
              let plan = record.plans.first(where: { $0.id == dispatch.attempt.planID }) else { throw WorkflowArtifactError.invalidBinding }
        let graph = try WorkflowGraph(plan: plan), current = graph.satisfiedArtifacts(in: record)
        let steps = graph.orderedSteps.filter { $0.role != .review }
        var results: [WorkflowStepResult] = [], digests: [String] = [], inputs: [WorkflowContextInput] = []
        var requirements: [WorkflowContextRequirement] = []
        func add(_ input: WorkflowContextInput, kind: WorkflowContextRequirement.Kind) {
            inputs.append(input); requirements.append(.init(input: input, kind: kind, required: true))
        }
        add(.init(id: "plan", projectID: record.projectID, text: String(decoding: try WorkflowDigest.encode(plan), as: UTF8.self)), kind: .plan)
        let manualResources = try manualPrompt == nil ? nil : WorkflowManualExecutionResources.read(record.id, store: store)
        if let manualPrompt {
            try WorkflowManualInputPreparation.validatePrompt(manualPrompt, dispatch: dispatch)
            if let manualResources {
                guard manualResources.ready, manualResources.scope.allowedPaths == allowedPaths,
                      manualResources.studyID == dispatch.manualMeasurement?.studyID,
                      manualResources.trialID == dispatch.manualMeasurement?.trialID,
                      manualResources.manifestDigest == dispatch.manualMeasurement?.manifestDigest
                else { throw WorkflowArtifactError.invalidBinding }
            }
            add(.init(id: "manual-prompt", projectID: record.projectID, text: manualPrompt), kind: .evidence)
        }
        for step in steps {
            guard let reference = current[step.id], let attempt = record.attempts.first(where: { $0.id == reference.attemptID }),
                  let runtime = attempt.runtime,
                  let result = record.execution?.results.first(where: { $0.artifact == reference }),
                  let command = try store.commands(workflowID: record.id).first(where: { $0.id == attempt.commandID }),
                  command.evidence?.decision == .terminationObserved,
                  try await artifacts.reference(id: reference.id) == reference else { throw WorkflowArtifactError.incomplete }
            let completion = try RuntimeStoragePolicy.read(WorkflowArtifactCompletionRecord.self,
                at: store.directory.appendingPathComponent("artifacts/completion-\(attempt.id).json"))
            let preparation = try RuntimeStoragePolicy.read(WorkflowArtifactPreparation.self,
                at: store.directory.appendingPathComponent("artifacts/preparation-\(attempt.id).json"))
            guard completion.dispatch == preparation.space.dispatch, completion.dispatch.attempt.id == attempt.id,
                  completion.dispatch == (try JSONDecoder().decode(WorkflowDispatch.self, from: command.payload)),
                  completion.runtime == runtime, completion.result == result, completion.outcome == .succeeded,
                  completion.manifestDigest == (try preparation.context.manifest.digest),
                  preparation.context.manifest.instructions == instructions,
                  preparation.context.manifest.instructionVersion == instructionVersion,
                  preparation.context.manifest.testConfigurationVersion == testConfigurationVersion,
                  result.satisfies(step, reservation: completion.dispatch.reservation) else { throw WorkflowArtifactError.invalidBinding }
            var runs: [WorkflowValidationResult] = []
            if step.role == .implementation {
                let artifact = try await artifacts.completionArtifact(preparation.space)
                guard artifact.reference == reference, completion.documentContracts == nil, completion.responseDigest == nil,
                      completion.validationRuns.count == step.validationIDs.count,
                      Set(completion.validationRuns.map(\.id)).count == completion.validationRuns.count else { throw WorkflowArtifactError.invalidBinding }
                for selected in completion.validationRuns {
                    guard let run = try await runner.result(id: selected.id), run.artifact == artifact, run.terminationConfirmed,
                          try WorkflowDigest.hash(WorkflowDigest.encode(run)) == selected.digest else { throw WorkflowArtifactError.invalidBinding }
                    runs.append(run)
                }
                guard runs.map(\.evidence) == result.validations else { throw WorkflowArtifactError.invalidBinding }
            } else {
                let artifact = try await artifacts.document(id: reference.id), contracts = try documentChecks(for: step)
                guard preparation.documentContracts == contracts, completion.documentContracts == contracts,
                      completion.responseDigest.map(WorkflowDigest.isValid) == true, completion.validationRuns.isEmpty,
                      try contracts.map({ try $0.evidence(document: artifact.document, artifact: reference) }) == result.validations
                else { throw WorkflowArtifactError.invalidBinding }
                add(try artifact.contextInput, kind: .evidence)
            }
            let digest = try WorkflowDigest.hash(WorkflowDigest.encode(completion))
            struct Evidence: Encodable {
                let result: WorkflowStepResult
                let runs: [WorkflowValidationResult]
                let contracts: [WorkflowDocumentContract]?
                let completionDigest: String
            }
            add(.init(id: "validation-\(attempt.id)", projectID: record.projectID,
                text: String(decoding: try WorkflowDigest.encode(Evidence(result: result, runs: runs,
                    contracts: completion.documentContracts, completionDigest: digest)), as: UTF8.self)), kind: .validation)
            results.append(result); digests.append(digest)
        }
        let candidate = try await artifacts.candidate(artifactIDs: results.compactMap { $0.artifact?.id })
        var candidateValidations: [WorkflowCandidateValidationResult]?
        var candidateValidationRecords: [WorkflowValidationRecordSnapshot]?
        if let validationRunIDs {
            guard !validationRunIDs.isEmpty, Set(validationRunIDs).count == validationRunIDs.count,
                  let step = plan.steps.first(where: { $0.id == dispatch.attempt.stepID }) else { throw WorkflowArtifactError.incomplete }
            let target = WorkflowCandidateValidationTarget(candidate: candidate, stepID: step.id, attemptID: dispatch.attempt.id)
            var runs: [WorkflowCandidateValidationResult] = []
            for id in validationRunIDs {
                guard let run = try await runner.candidateResult(id: id), run.artifact == target, run.terminationConfirmed
                else { throw WorkflowArtifactError.incomplete }
                runs.append(run)
            }
            guard runs.count == step.validationIDs.count, Set(runs.map(\.validationID)) == Set(step.validationIDs)
            else { throw WorkflowArtifactError.incomplete }
            runs.sort { $0.validationID < $1.validationID }
            var snapshots: [WorkflowValidationRecordSnapshot] = []
            for run in runs {
                snapshots.append(try await runner.candidateRecordSnapshot(run))
                add(.init(id: "candidate-validation-\(run.id)", projectID: record.projectID,
                    text: String(decoding: try WorkflowDigest.encode(run), as: UTF8.self)), kind: .validation)
            }
            candidateValidations = runs
            candidateValidationRecords = snapshots
        }
        let exported: WorkflowArtifactExport
        if let scope = record.planning?.scope ?? manualResources?.scope {
            guard scope.allowedPaths == allowedPaths else { throw WorkflowArtifactError.invalidBinding }
            exported = try await artifacts.exportCandidate(candidate, withinScopes: scope.allowedPaths)
        } else { exported = try await artifacts.exportCandidate(candidate, allowedPaths: allowedPaths) }
        add(try exported.contextInput, kind: .diff)
        let references = try dispatch.reservation.inputArtifactIDs.map { id in
            guard let reference = results.compactMap(\.artifact).first(where: { $0.id == id }) else { throw WorkflowArtifactError.invalidBinding }
            return reference
        }
        let context = try WorkflowContextPacket(projectID: record.projectID, workflowID: record.id,
            attemptID: dispatch.attempt.id, role: .review, planDigest: plan.digest, goal: record.goal,
            instructionVersion: instructionVersion, testConfigurationVersion: testConfigurationVersion, instructions: instructions,
            artifacts: references, requirements: requirements, inputs: inputs)
        let binding = try WorkflowReviewBinding(planHash: plan.digest, baseOID: candidate.baseOID,
            instructionVersion: instructionVersion, testConfigurationVersion: testConfigurationVersion,
            manifestDigest: context.manifest.digest, candidateOID: candidate.commitOID, targetExpectedOID: exported.targetOID)
        var result = WorkflowCandidateReviewPreparation(candidate: candidate, context: context, binding: binding,
            dispatch: dispatch, results: results, completionDigests: digests, candidateValidations: candidateValidations,
            candidateValidationRecords: candidateValidationRecords, manualPrompt: manualPrompt)
        if validationRunIDs != nil {
            result.candidateSelection = try WorkflowCandidateSelectionSnapshot.capture(preparation: result, store: store,
                registrationDigest: await runner.registrationDigest())
        }
        try result.validateCurrent(store: store)
        return result
    }
}
