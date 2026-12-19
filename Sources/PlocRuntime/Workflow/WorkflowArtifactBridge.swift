import Foundation
import PlocCore

/// An otherwise valid dispatch lost permission to finalize because the user stopped it.
struct WorkflowExecutionStopped: Error {}

/// Exact Git preparation and selected exports. Persisted in the runtime binding before submission.
public struct WorkflowArtifactPreparation: Codable, Equatable, Sendable {
    public let space: WorkflowArtifactSpace
    public let context: WorkflowContextPacket
    public let allowedPaths: [String]
    public var documentContracts: [WorkflowDocumentContract]?
    /// nil preserves the original automatic/legacy packet and encoding.
    public var manualPrompt: String? = nil

    func validate(dispatch: WorkflowDispatch, store: WorkflowStore, artifacts: WorkflowArtifacts, persisted: Bool = true) async throws {
        let record = try WorkflowArtifactBridge.current(dispatch, store: store)
        if persisted {
            let file = store.directory.appendingPathComponent("artifacts/preparation-\(dispatch.attempt.id).json")
            guard try RuntimeStoragePolicy.read(Self.self, at: file) == self else { throw WorkflowArtifactError.invalidBinding }
        }
        guard space.dispatch == dispatch, context.manifest.attemptID == dispatch.attempt.id else { throw WorkflowArtifactError.invalidBinding }
        try await artifacts.validatePreparedInput(space)
        let expected = try await WorkflowArtifactBridge.packet(dispatch, record: record, store: store, artifacts: artifacts,
            allowedPaths: allowedPaths, instructions: context.manifest.instructions,
            instructionVersion: context.manifest.instructionVersion, testConfigurationVersion: context.manifest.testConfigurationVersion,
            documentContracts: documentContracts ?? [], manualPrompt: manualPrompt)
        guard context == expected else { throw WorkflowArtifactError.invalidBinding }
        _ = try WorkflowArtifactBridge.current(dispatch, store: store)
    }
}

struct WorkflowArtifactCompletionRecord: Codable, Equatable {
    struct Validation: Codable, Equatable { let id: UUID; let digest: String }
    let dispatch: WorkflowDispatch
    let runtime: WorkflowRuntimeReference
    let manifestDigest: String
    let validationRuns: [Validation]
    let outcome: WorkflowAttemptOutcome
    let result: WorkflowStepResult
    var documentContracts: [WorkflowDocumentContract]?
    var responseDigest: String?
}

/// Joins immutable artifact/runner evidence with the current workflow. It never runs validation
/// commands, replays runtime commands, approves review, or marks the entire workflow complete.
public actor WorkflowArtifactBridge {
    let store: WorkflowStore
    let artifacts: WorkflowArtifacts
    let runner: WorkflowValidationRunner
    let allowedPaths: [String]
    let instructions: [WorkflowContextInstruction]
    let instructionVersion: Int
    let testConfigurationVersion: Int
    let documentContracts: [WorkflowDocumentContract]

    public init(store: WorkflowStore, artifacts: WorkflowArtifacts, runner: WorkflowValidationRunner,
                allowedPaths: [String], instructions: [WorkflowContextInstruction],
                instructionVersion: Int = 1, testConfigurationVersion: Int = 1,
                documentContracts: [WorkflowDocumentContract] = []) {
        self.store = store; self.artifacts = artifacts; self.runner = runner; self.allowedPaths = allowedPaths
        self.instructions = instructions; self.instructionVersion = instructionVersion
        self.testConfigurationVersion = testConfigurationVersion
        self.documentContracts = documentContracts
    }

    func context(_ dispatch: WorkflowDispatch, manualPrompt: String? = nil) async throws -> WorkflowContextPacket {
        let record = try Self.current(dispatch, store: store)
        guard let step = record.plans.first(where: { $0.id == dispatch.attempt.planID })?.steps.first(where: { $0.id == dispatch.attempt.stepID })
        else { throw WorkflowArtifactError.invalidBinding }
        let contracts = try documentChecks(for: step)
        return try await Self.packet(dispatch, record: record, store: store, artifacts: artifacts, allowedPaths: allowedPaths,
            instructions: instructions, instructionVersion: instructionVersion, testConfigurationVersion: testConfigurationVersion,
            documentContracts: contracts, manualPrompt: manualPrompt)
    }
    public func prepare(_ dispatch: WorkflowDispatch, manualPrompt: String? = nil) async throws -> WorkflowArtifactPreparation {
        let file = store.directory.appendingPathComponent("artifacts/preparation-\(dispatch.attempt.id).json")
        if try RuntimeStoragePolicy.exists(file) {
            let existing = try RuntimeStoragePolicy.read(WorkflowArtifactPreparation.self, at: file)
            guard existing.manualPrompt == manualPrompt else { throw WorkflowArtifactError.invalidBinding }
        }
        let context = try await context(dispatch, manualPrompt: manualPrompt)
        let record = try Self.current(dispatch, store: store)
        guard let step = record.plans.first(where: { $0.id == dispatch.attempt.planID })?.steps.first(where: { $0.id == dispatch.attempt.stepID })
        else { throw WorkflowArtifactError.invalidBinding }
        let contracts = try documentChecks(for: step)
        let space = try await artifacts.prepare(dispatch)
        let result = WorkflowArtifactPreparation(space: space, context: context, allowedPaths: allowedPaths,
            documentContracts: contracts.isEmpty ? nil : contracts, manualPrompt: manualPrompt)
        try await result.validate(dispatch: dispatch, store: store, artifacts: artifacts, persisted: false)
        try preserve(result, dispatch: dispatch, kind: "preparation")
        return result
    }

    /// Reads exact saved runs. Missing, duplicate, foreign, or unfinished evidence cannot release an attempt.
    /// Failed fixed checks produce a failed result with their original evidence, never a successful artifact.
    public func finish(_ dispatch: WorkflowDispatch, runtime: WorkflowRuntimeBinding, coordinator: WorkflowCoordinator,
                       validationRunIDs: [UUID], now: Date = Date()) async throws -> WorkflowStepResult {
        _ = try Self.current(dispatch, store: store, now: now)
        let terminal = try await runtime.artifactCompletion(dispatch)
        guard let terminal else { throw WorkflowArtifactError.incomplete }
        let manifest = terminal.preparation.context.manifest
        guard manifest.instructions == instructions, manifest.instructionVersion == instructionVersion,
              manifest.testConfigurationVersion == testConfigurationVersion, terminal.preparation.allowedPaths == allowedPaths
        else { throw WorkflowArtifactError.invalidBinding }
        let artifact = try await artifacts.completionArtifact(terminal.preparation.space)
        guard artifact.projectID == dispatch.projectID, artifact.workflowID == dispatch.workflowID,
              artifact.planDigest == dispatch.planDigest, artifact.stepID == dispatch.attempt.stepID,
              artifact.parentArtifactIDs == dispatch.reservation.inputArtifactIDs else { throw WorkflowArtifactError.invalidBinding }
        guard Set(validationRunIDs).count == validationRunIDs.count else { throw WorkflowArtifactError.invalidBinding }
        var results: [WorkflowValidationResult] = []
        for id in validationRunIDs {
            guard let result = try await runner.result(id: id), result.artifact == artifact, result.terminationConfirmed
            else { throw WorkflowArtifactError.incomplete }
            results.append(result)
        }
        // All awaits precede the revision captured for the coordinator's atomic aggregate update.
        _ = try await artifacts.completionArtifact(terminal.preparation.space)
        let record = try Self.current(dispatch, store: store, now: max(now, Date()))
        guard let step = record.plans.first(where: { $0.id == dispatch.attempt.planID })?.steps.first(where: { $0.id == dispatch.attempt.stepID }),
              Set(results.map(\.validationID)) == Set(step.validationIDs), results.count == step.validationIDs.count
        else { throw WorkflowArtifactError.incomplete }
        results.sort { $0.validationID < $1.validationID }
        let result = WorkflowStepResult(attemptID: dispatch.attempt.id, artifact: artifact.reference, validations: results.map(\.evidence))
        let outcome: WorkflowAttemptOutcome = terminal.succeeded && result.satisfies(step, reservation: dispatch.reservation) ? .succeeded : .failed
        guard let runtimeReference = record.attempts.first(where: { $0.id == dispatch.attempt.id })?.runtime else { throw WorkflowArtifactError.invalidBinding }
        let completion = try WorkflowArtifactCompletionRecord(dispatch: dispatch, runtime: runtimeReference,
            manifestDigest: manifest.digest, validationRuns: results.map { .init(id: $0.id, digest: WorkflowDigest.hash(try WorkflowDigest.encode($0))) },
            outcome: outcome, result: result)
        try preserve(completion, dispatch: dispatch, kind: "completion")
        try await coordinator.finishArtifact(dispatch, expectedRevision: record.revision, evidence: terminal.evidence, outcome: outcome, result: result)
        return result
    }

    func preserveAbandonment(_ value: WorkflowFinalizationAbandonment, dispatch: WorkflowDispatch) throws {
        let record = try store.loadWorkflow(dispatch.workflowID)
        guard record.execution?.results.contains(where: { $0.attemptID == dispatch.attempt.id }) != true,
              try !RuntimeStoragePolicy.exists(store.directory.appendingPathComponent("artifacts/completion-\(dispatch.attempt.id).json"))
        else { throw WorkflowValidationError.invalidBinding }
        try preserve(value, dispatch: dispatch, kind: "finalization-abandonment")
    }

    func preserveCandidateAbandonment(_ value: WorkflowCandidateAbandonment, dispatch: WorkflowDispatch) throws {
        let record = try store.loadWorkflow(dispatch.workflowID)
        guard dispatch.attempt.role == .review,
              record.execution?.results.contains(where: { $0.attemptID == dispatch.attempt.id }) != true,
              record.attempts.first(where: { $0.id == dispatch.attempt.id })?.runtime == nil,
              let command = try store.commands(workflowID: record.id).first(where: { $0.id == dispatch.attempt.commandID }),
              !command.submissionStarted else { throw WorkflowValidationError.invalidBinding }
        try preserve(value, dispatch: dispatch, kind: "candidate-abandonment")
    }

    func preserve<Value: Codable & Equatable>(_ value: Value, dispatch: WorkflowDispatch, kind: String,
                                             validating: (() throws -> Void)? = nil) throws {
        // The sidecar owns both directories. A short shared lease also serializes distinct bridge instances.
        _ = try store.loadWorkflow(dispatch.workflowID)
        let directory = store.directory.appendingPathComponent("artifacts")
        let locks = store.directory.deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("locks")
        let lease = try WorkspaceLease(directory: directory, lockDirectory: locks); defer { lease.release() }
        if kind == "review-preparation" || kind == "candidate-abandonment" || kind == "candidate-selection" {
            let excluded = kind == "review-preparation" ? "candidate-abandonment" : "review-preparation"
            guard try !RuntimeStoragePolicy.exists(directory.appendingPathComponent("\(excluded)-\(dispatch.attempt.id).json"))
            else { throw WorkflowValidationError.invalidBinding }
        }
        try validating?()
        let file = directory.appendingPathComponent("\(kind)-\(dispatch.attempt.id).json")
        if try RuntimeStoragePolicy.exists(file) {
            guard try RuntimeStoragePolicy.read(Value.self, at: file) == value
            else { throw WorkflowArtifactError.invalidBinding }
        } else {
            try RuntimeStoragePolicy.write(value, at: file)
        }
        _ = try store.loadWorkflow(dispatch.workflowID)
    }

    static func current(_ dispatch: WorkflowDispatch, store: WorkflowStore, now: Date = Date()) throws -> WorkflowRecord {
        let record = try currentEvidence(dispatch, store: store)
        guard now.timeIntervalSince1970.isFinite, now < dispatch.reservation.deadline,
              let execution = record.execution, now < execution.deadline else { throw WorkflowArtifactError.invalidBinding }
        if execution.control == .stopping || (execution.control == .stopped && record.state == .cancelled) {
            throw WorkflowExecutionStopped()
        }
        guard [.running, .paused].contains(execution.control) else { throw WorkflowArtifactError.invalidBinding }
        return record
    }

    /// Structural currentness shared with a separately authorized delivery execution.
    /// This does not authorize a provider, validation child, or mutation by itself.
    static func currentEvidence(_ dispatch: WorkflowDispatch, store: WorkflowStore) throws -> WorkflowRecord {
        let record = try store.loadWorkflow(dispatch.workflowID)
        guard try !RuntimeStoragePolicy.exists(store.directory.appendingPathComponent("artifacts/finalization-abandonment-\(dispatch.attempt.id).json"))
        else { throw WorkflowValidationError.incomplete }
        guard try !RuntimeStoragePolicy.exists(store.directory.appendingPathComponent("artifacts/candidate-abandonment-\(dispatch.attempt.id).json"))
        else { throw WorkflowValidationError.incomplete }
        guard record.projectID == dispatch.projectID, try store.project(record.projectID).isSynthetic,
              record.acceptedPlanID == dispatch.attempt.planID, let execution = record.execution,
              execution.planID == dispatch.attempt.planID,
              !execution.invalidatedAttemptIDs.contains(dispatch.attempt.id),
              !execution.retryAuthorizedAttemptIDs.contains(dispatch.attempt.id),
              !execution.timedOutAttemptIDs.contains(dispatch.attempt.id),
              execution.reservations.contains(dispatch.reservation),
              let plan = record.plans.first(where: { $0.id == dispatch.attempt.planID }), plan.digest == dispatch.planDigest,
              let command = try store.commands(workflowID: record.id).first(where: { $0.id == dispatch.attempt.commandID }),
              try JSONDecoder().decode(WorkflowDispatch.self, from: command.payload) == dispatch,
              [.planning, .implementation, .retrospective, .review].contains(dispatch.attempt.role),
              let step = plan.steps.first(where: { $0.id == dispatch.attempt.stepID })
        else { throw WorkflowArtifactError.invalidBinding }
        let graph = try WorkflowGraph(plan: plan), parents = graph.satisfiedArtifacts(in: record)
        guard graph.latestAttempt(for: step.id, in: record)?.id == dispatch.attempt.id,
              step.dependencies.count == dispatch.reservation.dependencyArtifactIDs.count,
              step.dependencies.compactMap({ parents[$0]?.id }).sorted(by: { $0.uuidString < $1.uuidString }) == dispatch.reservation.dependencyArtifactIDs
        else { throw WorkflowArtifactError.invalidBinding }
        return record
    }

    static func packet(_ dispatch: WorkflowDispatch, record: WorkflowRecord, store: WorkflowStore, artifacts: WorkflowArtifacts,
                       allowedPaths: [String], instructions: [WorkflowContextInstruction],
                       instructionVersion: Int, testConfigurationVersion: Int,
                       documentContracts: [WorkflowDocumentContract] = [], manualPrompt: String? = nil) async throws -> WorkflowContextPacket {
        guard let plan = record.plans.first(where: { $0.id == dispatch.attempt.planID }),
              Set(allowedPaths).count == allowedPaths.count,
              allowedPaths.allSatisfy(WorkflowValidationCommand.safePath) else { throw WorkflowArtifactError.invalidBinding }
        let manualResources = try manualPrompt == nil ? nil : WorkflowManualExecutionResources.read(record.id, store: store)
        if let manualResources {
            guard manualResources.ready, manualResources.scope.allowedPaths == allowedPaths,
                  manualResources.studyID == dispatch.manualMeasurement?.studyID,
                  manualResources.trialID == dispatch.manualMeasurement?.trialID,
                  manualResources.manifestDigest == dispatch.manualMeasurement?.manifestDigest
            else { throw WorkflowArtifactError.invalidBinding }
        }
        let planInput = WorkflowContextInput(id: "plan", projectID: record.projectID, text: String(decoding: try WorkflowDigest.encode(plan), as: UTF8.self))
        var references: [WorkflowArtifactReference] = [], inputs = [planInput]
        var requirements = [WorkflowContextRequirement(input: planInput, kind: .plan, required: true)]
        if let manualPrompt {
            try WorkflowManualInputPreparation.validatePrompt(manualPrompt, dispatch: dispatch)
            let input = WorkflowContextInput(id: "manual-prompt", projectID: record.projectID, text: manualPrompt)
            inputs.append(input); requirements.append(.init(input: input, kind: .evidence, required: true))
        }
        if let refinement = dispatch.reservation.refinement {
            let input = WorkflowContextInput(id: "artifact-refinement", projectID: record.projectID,
                text: String(decoding: try WorkflowDigest.encode(refinement), as: UTF8.self))
            inputs.append(input); requirements.append(.init(input: input, kind: .evidence, required: true))
        }
        if [.planning, .retrospective].contains(dispatch.attempt.role) {
            guard let step = plan.steps.first(where: { $0.id == dispatch.attempt.stepID }),
                  documentContracts.count == step.validationIDs.count,
                  Set(documentContracts.map(\.id)) == Set(step.validationIDs),
                  documentContracts.allSatisfy({ $0.role == step.role }) else { throw WorkflowArtifactError.invalidBinding }
            for contract in documentContracts { try contract.validate() }
            let input = WorkflowContextInput(id: "document-contracts", projectID: record.projectID,
                text: String(decoding: try WorkflowDigest.encode(documentContracts), as: UTF8.self))
            inputs.append(input); requirements.append(.init(input: input, kind: .validation, required: true))
            let format = try WorkflowContextInput(id: "document-format", projectID: record.projectID,
                text: WorkflowDocument.responseSchema(role: step.role))
            inputs.append(format); requirements.append(.init(input: format, kind: .validation, required: true))
        } else if !documentContracts.isEmpty { throw WorkflowArtifactError.invalidBinding }
        for id in dispatch.reservation.inputArtifactIDs {
            let exported: WorkflowArtifactExport
            if let scope = record.planning?.scope ?? manualResources?.scope {
                guard scope.allowedPaths == allowedPaths else { throw WorkflowArtifactError.invalidBinding }
                exported = try await artifacts.export(id: id, withinScopes: scope.allowedPaths)
            } else { exported = try await artifacts.export(id: id, allowedPaths: allowedPaths) }
            guard let reference = exported.artifact,
                  record.execution?.results.contains(where: { $0.artifact == reference }) == true else { throw WorkflowArtifactError.invalidBinding }
            references.append(reference)
            if record.attempts.first(where: { $0.id == reference.attemptID })?.role == .review {
                let review = try await artifacts.planReview(id: id)
                _ = try Self.currentEvidence(review.decision.dispatch, store: store)
                guard review.reference == reference,
                      record.attempts.first(where: { $0.id == reference.attemptID })?.outcome == .succeeded,
                      record.execution?.results.contains(review.decision.result) == true
                else { throw WorkflowArtifactError.invalidBinding }
                let input = try review.contextInput
                inputs.append(input); requirements.append(.init(input: input, kind: .evidence, required: true))
                let code = WorkflowContextInput(id: "plan-review-code-\(id)", projectID: record.projectID,
                    text: String(decoding: try WorkflowDigest.encode(exported), as: UTF8.self))
                inputs.append(code); requirements.append(.init(input: code, kind: .diff, required: true))
            } else if record.attempts.first(where: { $0.id == reference.attemptID })?.role != .implementation {
                let document = try await artifacts.document(id: id), input = try document.contextInput
                guard document.reference == reference else { throw WorkflowArtifactError.invalidBinding }
                inputs.append(input); requirements.append(.init(input: input, kind: .evidence, required: true))
                let code = WorkflowContextInput(id: "document-code-\(id)", projectID: record.projectID,
                    text: String(decoding: try WorkflowDigest.encode(exported), as: UTF8.self))
                inputs.append(code); requirements.append(.init(input: code, kind: .diff, required: true))
            } else {
                inputs.append(try exported.contextInput); requirements.append(try exported.requirement)
            }
        }
        return try WorkflowContextPacket(projectID: record.projectID, workflowID: record.id, attemptID: dispatch.attempt.id,
            role: dispatch.attempt.role, planDigest: plan.digest, goal: record.goal, instructionVersion: instructionVersion,
            testConfigurationVersion: testConfigurationVersion, instructions: instructions, artifacts: references,
            requirements: requirements, inputs: inputs)
    }
}
