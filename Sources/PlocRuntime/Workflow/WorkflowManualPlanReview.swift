import Foundation
import PlocCore

/// A plan/document review has no integrated code candidate or candidate-validation authority.
public struct WorkflowManualPlanReviewPreparation: Codable, Equatable, Sendable {
    public let dispatch: WorkflowDispatch
    public let context: WorkflowContextPacket
    public let binding: WorkflowReviewBinding
    public let manualPrompt: String

    func validateCurrent(store: WorkflowStore) throws {
        try validateEvidence(store: store, record: WorkflowArtifactBridge.current(dispatch, store: store))
    }
    func validateEvidence(store: WorkflowStore, record: WorkflowRecord) throws {
        let resources = try Self.resources(dispatch, record: record, store: store)
        guard context.manifest.instructions == resources.scope.instructions,
              context.manifest.instructionVersion == resources.scope.instructionVersion,
              context.manifest.testConfigurationVersion == resources.scope.testConfigurationVersion,
              binding == (try Self.binding(context, resources: resources)),
              try RuntimeStoragePolicy.read(Self.self, at: Self.file(dispatch, store: store)) == self
        else { throw WorkflowArtifactError.invalidBinding }
    }
    static func resources(_ dispatch: WorkflowDispatch, record: WorkflowRecord, store: WorkflowStore) throws -> WorkflowManualExecutionResources {
        guard dispatch.manualMeasurement != nil, dispatch.attempt.role == .review, dispatch.attempt.provider == .claude,
              let resources = try WorkflowManualExecutionResources.read(record.id, store: store), resources.ready,
              resources.studyID == dispatch.manualMeasurement?.studyID, resources.trialID == dispatch.manualMeasurement?.trialID,
              resources.manifestDigest == dispatch.manualMeasurement?.manifestDigest,
              let plan = record.plans.first(where: { $0.id == dispatch.attempt.planID }),
              let step = plan.steps.first(where: { $0.id == dispatch.attempt.stepID }),
              step.dependencies.allSatisfy({ id in plan.steps.contains { $0.id == id && $0.role == .planning } }),
              dispatch.reservation.refinement == nil,
              dispatch.reservation.inputArtifactIDs.allSatisfy({ id in
                  guard let reference = record.execution?.results.compactMap(\.artifact).first(where: { $0.id == id }) else { return false }
                  return record.attempts.contains { $0.id == reference.attemptID && $0.role == .planning }
              }) else { throw WorkflowArtifactError.invalidBinding }
        return resources
    }
    static func binding(_ context: WorkflowContextPacket, resources: WorkflowManualExecutionResources) throws -> WorkflowReviewBinding {
        try .init(planHash: context.manifest.planDigest, baseOID: resources.scope.baseOID,
            instructionVersion: resources.scope.instructionVersion, testConfigurationVersion: resources.scope.testConfigurationVersion,
            manifestDigest: context.manifest.digest)
    }
    static func file(_ dispatch: WorkflowDispatch, store: WorkflowStore) -> URL {
        store.directory.appendingPathComponent("artifacts/plan-review-preparation-\(dispatch.attempt.id).json")
    }
}

extension WorkflowArtifactBridge {
    func makeManualPlanReview(_ dispatch: WorkflowDispatch, prompt: String) async throws -> WorkflowManualPlanReviewPreparation {
        let record = try Self.current(dispatch, store: store)
        let resources = try WorkflowManualPlanReviewPreparation.resources(dispatch, record: record, store: store)
        try await artifacts.validateReviewBase(resources.scope.baseOID)
        let context = try await Self.packet(dispatch, record: record, store: store, artifacts: artifacts,
            allowedPaths: allowedPaths, instructions: instructions, instructionVersion: instructionVersion,
            testConfigurationVersion: testConfigurationVersion, manualPrompt: prompt)
        _ = try Self.current(dispatch, store: store)
        return try .init(dispatch: dispatch, context: context,
            binding: WorkflowManualPlanReviewPreparation.binding(context, resources: resources), manualPrompt: prompt)
    }
    func prepareManualPlanReview(_ dispatch: WorkflowDispatch, prompt: String) async throws -> WorkflowManualPlanReviewPreparation {
        let result = try await makeManualPlanReview(dispatch, prompt: prompt)
        try preserve(result, dispatch: dispatch, kind: "plan-review-preparation")
        try result.validateCurrent(store: store)
        return result
    }
    func validateManualPlanReview(_ preparation: WorkflowManualPlanReviewPreparation, dispatch: WorkflowDispatch) async throws {
        guard preparation.dispatch == dispatch,
              try await makeManualPlanReview(dispatch, prompt: preparation.manualPrompt) == preparation
        else { throw WorkflowArtifactError.invalidBinding }
        try preparation.validateCurrent(store: store)
    }
}
