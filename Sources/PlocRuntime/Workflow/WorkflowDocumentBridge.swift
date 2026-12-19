import Foundation
import PlocCore

extension WorkflowArtifactBridge {
    func documentChecks(for step: WorkflowStep) throws -> [WorkflowDocumentContract] {
        guard [.planning, .retrospective].contains(step.role) else { return [] }
        let selected = documentContracts.filter { $0.role == step.role && step.validationIDs.contains($0.id) }
        guard selected.count == step.validationIDs.count, Set(selected.map(\.id)) == Set(step.validationIDs)
        else { throw WorkflowArtifactError.invalidBinding }
        for contract in selected { try contract.validate() }
        return step.validationIDs.compactMap { id in selected.first { $0.id == id } }
    }
    /// Structural document validation is local and deterministic. It does not grant review approval.
    public func finishDocument(_ dispatch: WorkflowDispatch, runtime: WorkflowRuntimeBinding,
                               coordinator: WorkflowCoordinator, now: Date = Date()) async throws -> WorkflowStepResult {
        let initial = try Self.current(dispatch, store: store, now: now)
        guard [.planning, .retrospective].contains(dispatch.attempt.role),
              let configuredStep = initial.plans.first(where: { $0.id == dispatch.attempt.planID })?.steps.first(where: { $0.id == dispatch.attempt.stepID }),
              let terminal = try await runtime.artifactCompletion(dispatch) else { throw WorkflowArtifactError.incomplete }
        let preparation = terminal.preparation, manifest = preparation.context.manifest
        let contracts = try documentChecks(for: configuredStep)
        guard manifest.instructions == instructions, manifest.instructionVersion == instructionVersion,
              manifest.testConfigurationVersion == testConfigurationVersion, preparation.allowedPaths == allowedPaths,
              preparation.documentContracts == contracts else { throw WorkflowArtifactError.invalidBinding }
        let response = try await runtime.documentResponse(dispatch)
        // A malformed or absent provider document is a failed step, not an invented empty success.
        let document = response.flatMap { text -> WorkflowDocument? in
            do { return try WorkflowDocument.decode(Data(text.utf8)) }
            catch { return nil } // Only decoding is caught; raw response stays in the exact runtime journal.
        }
        var artifact: WorkflowArtifactReference?, validations: [WorkflowValidationEvidence] = []
        if let document, document.role == dispatch.attempt.role {
            let saved = try await artifacts.finalizeDocument(attemptID: dispatch.attempt.id, document: document)
            artifact = saved.reference
            validations = try contracts.map { try $0.evidence(document: document, artifact: saved.reference) }
        }
        let record = try Self.current(dispatch, store: store, now: max(now, Date()))
        guard let step = record.plans.first(where: { $0.id == dispatch.attempt.planID })?.steps.first(where: { $0.id == dispatch.attempt.stepID }),
              contracts.count == step.validationIDs.count, Set(contracts.map(\.id)) == Set(step.validationIDs),
              let runtimeReference = record.attempts.first(where: { $0.id == dispatch.attempt.id })?.runtime
        else { throw WorkflowArtifactError.invalidBinding }
        let result = WorkflowStepResult(attemptID: dispatch.attempt.id, artifact: artifact, validations: validations)
        let outcome: WorkflowAttemptOutcome = terminal.succeeded && result.satisfies(step, reservation: dispatch.reservation) ? .succeeded : .failed
        let completion = try WorkflowArtifactCompletionRecord(dispatch: dispatch, runtime: runtimeReference,
            manifestDigest: manifest.digest, validationRuns: [], outcome: outcome, result: result,
            documentContracts: contracts, responseDigest: WorkflowDigest.hash(Data((response ?? "").utf8)))
        try preserve(completion, dispatch: dispatch, kind: "completion")
        try await coordinator.finishArtifact(dispatch, expectedRevision: record.revision, evidence: terminal.evidence, outcome: outcome, result: result)
        return result
    }
}
