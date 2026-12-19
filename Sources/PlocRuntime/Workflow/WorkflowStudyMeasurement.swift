import Foundation
import PlocCore

/// Explicit local evaluation. Reads original candidate/validation evidence; never schedules execution.
public struct WorkflowStudyMeasurement: Sendable {
    let store: WorkflowStore
    public init(store: WorkflowStore) { self.store = store }

    public func assess(studyID: UUID, trialID: UUID, requestID: UUID, expectedRevision: Int,
                       target: WorkflowCandidateValidationTarget, criteria: [Bool], acceptsResult: Bool,
                       artifacts: WorkflowArtifacts) async throws -> WorkflowMeasurementStudy {
        try Task.checkCancellation()
        let study = try load(studyID), assignment = try assignment(trialID, in: study)
        let source = try store.loadWorkflow(assignment.workflowID)
        guard criteria.count == assignment.requirements.count,
              target.candidate.workflowID == assignment.workflowID, target.candidate.projectID == assignment.projectID,
              target.candidate.baseOID == assignment.baseOID else { throw WorkflowError.invalidReference }
        try await validateFixedFiles(assignment, target: target, artifacts: artifacts)
        try Task.checkCancellation()
        return try store.recordMeasurementStudyAction(studyID: studyID, requestID: requestID, expectedRevision: expectedRevision,
            action: .assess(.init(trialID: trialID, target: target, criteria: criteria, acceptsResult: acceptsResult)), source: source)
    }

    public func evaluate(studyID: UUID, trialID: UUID, requestID: UUID, expectedRevision: Int,
                         resultIDs: [UUID], runner: WorkflowValidationRunner,
                         artifacts: WorkflowArtifacts) async throws -> WorkflowMeasurementStudy {
        try Task.checkCancellation()
        let study = try load(studyID), assignment = try assignment(trialID, in: study)
        let source = try store.loadWorkflow(assignment.workflowID)
        guard let assessmentEntry = study.assessment(trialID: trialID), case .assess(let assessment) = assessmentEntry.action,
              resultIDs.count == assignment.checks.count, Set(resultIDs).count == resultIDs.count
        else { throw WorkflowError.invalidReference }
        try await validateFixedFiles(assignment, target: assessment.target, artifacts: artifacts)
        var proofs: [WorkflowStudyValidationProof] = []
        for id in resultIDs {
            try Task.checkCancellation()
            guard let result = try await runner.candidateResult(id: id) else { throw WorkflowError.invalidReference }
            proofs.append(try await .init(result: result, snapshot: runner.candidateRecordSnapshot(result)))
        }
        proofs.sort { $0.result.validationID < $1.result.validationID }
        try Task.checkCancellation()
        return try store.recordMeasurementStudyAction(studyID: studyID, requestID: requestID, expectedRevision: expectedRevision,
            action: .evaluate(.init(trialID: trialID, assessmentID: assessmentEntry.requestID, validations: proofs)), source: source)
    }

    func load(_ id: UUID) throws -> WorkflowMeasurementStudy {
        guard let value = try store.measurementStudies().first(where: { $0.id == id }) else { throw WorkflowError.invalidReference }; return value
    }
    /// Samples original bindings/collectors without scheduling, changing evaluation, or exporting private conditions.
    func configurationAudits(studyID: UUID, measurement: WorkflowUsageMeasurement) async throws -> [WorkflowStudyConfigurationAudit] {
        try Task.checkCancellation()
        let study = try load(studyID)
        var sources: [WorkflowStudySource] = [], audits: [WorkflowStudyConfigurationAudit] = []
        for assignment in study.manifest.assignments {
            let source = try store.measurementStudySource(assignment.workflowID)
            let summary = try await measurement.summary(workflowID: assignment.workflowID)
            try Task.checkCancellation()
            audits.append(try .inspect(assignment: assignment, source: source, summary: summary))
            sources.append(source)
        }
        guard study == (try load(studyID)) else { throw WorkflowError.conflict }
        for source in sources {
            guard source == (try store.measurementStudySource(source.workflow.id)) else { throw WorkflowError.conflict }
        }
        try Task.checkCancellation()
        return audits
    }
    func settle(studyID: UUID, trialID: UUID, requestID: UUID, expectedRevision: Int,
                externalCalls: WorkflowStudyExternalCalls, measurement: WorkflowUsageMeasurement,
                terminationEvidence: @Sendable () async throws -> String) async throws -> WorkflowMeasurementStudy {
        try Task.checkCancellation()
        let study = try load(studyID), assignment = try assignment(trialID, in: study)
        let source = try store.measurementStudySource(assignment.workflowID)
        guard externalCalls == .registeredOnly, study.startedAt(blockID: assignment.blockID) != nil else { throw WorkflowError.invalidTransition }
        let summary = try await measurement.summary(workflowID: assignment.workflowID)
        // The archive gate preserves execution state. Its original receipt and current termination
        // proof are checked by settlement.validate; every recorded call must still have full usage.
        guard summary.isFinal || source.archive != nil else { throw WorkflowError.invalidTransition }
        _ = try WorkflowMeasurementProjection.observation(summary: summary, trialID: trialID)
        guard try study.manualUsageIsCurrent(assignment: assignment, source: source, summary: summary)
        else { throw WorkflowError.invalidTransition }
        let records = usageRecords(summary)
        let proof = try await terminationEvidence()
        try Task.checkCancellation()
        let settlement = WorkflowStudySettlement(trialID: trialID, source: source, usageRecords: records,
            terminationDigest: proof, externalCalls: externalCalls)
        try settlement.validate(assignment: assignment)
        return try store.recordMeasurementStudyAction(studyID: studyID, requestID: requestID, expectedRevision: expectedRevision,
            action: .settle(settlement), source: source.workflow)
    }

    /// Reconcile saved gates with current original records after every await. No numeric import is accepted.
    func dataset(studyID: UUID, measurement: WorkflowUsageMeasurement,
                 terminationEvidence: @Sendable (UUID) async throws -> String) async throws -> WorkflowMeasurementDataset {
        try Task.checkCancellation()
        let study = try load(studyID)
        var dataset = try study.dataset()
        let humanLedger = try store.humanMeasurements(), human = try humanLedger.projection()
        for index in dataset.blocks.indices {
            let minutes = human.commonMinutes(for: .init(studyID: studyID, blockID: dataset.blocks[index].id))
            dataset.blocks[index].commonHumanMinutes = minutes
            dataset.blocks[index].humanCoverage = minutes == nil ? .unknown : .partial
        }
        var sources: [WorkflowStudySource] = []
        for assignment in study.manifest.assignments {
            try Task.checkCancellation()
            let source = try store.measurementStudySource(assignment.workflowID)
            guard source.human == humanLedger else { throw WorkflowError.conflict }
            sources.append(source)
            let summary = try await measurement.summary(workflowID: assignment.workflowID)
            var observation = try WorkflowMeasurementProjection.observation(summary: summary, trialID: assignment.id, humanLedger: source.human)
            observation.outcome = dataset.observations.first(where: { $0.trialID == assignment.id })?.outcome ?? .unknown
            // Cancellation is an observed disposition, never acceptance or a quality failure.
            if observation.outcome == .unknown, source.workflow.state == .cancelled { observation.outcome = .cancelled }
            let settlements = study.entries.compactMap { entry -> WorkflowStudySettlement? in
                if case .settle(let value) = entry.action, value.trialID == assignment.id { return value }; return nil
            }
            if let saved = settlements.last, saved.source == source, saved.usageRecords == usageRecords(summary),
               try study.manualUsageIsCurrent(assignment: assignment, source: source, summary: summary),
               summary.isFinal || source.archive != nil,
               saved.terminationDigest == (try await terminationEvidence(assignment.workflowID)) {
                try saved.validate(assignment: assignment)
                observation.isSettled = true
                for index in observation.usage.indices { observation.usage[index].ledgerComplete = true }
                // Model/effort/CLI parity and full human-time capture remain separate attestations.
            }
            guard source == (try store.measurementStudySource(assignment.workflowID)) else { throw WorkflowError.conflict }
            dataset.observations.removeAll { $0.trialID == assignment.id }; dataset.observations.append(observation)
        }
        guard study == (try load(studyID)) else { throw WorkflowError.conflict }
        for source in sources {
            guard source == (try store.measurementStudySource(source.workflow.id)) else { throw WorkflowError.conflict }
        }
        // Recheck evaluation files after all asynchronous usage/termination reads as well.
        _ = try study.dataset()
        try Task.checkCancellation()
        _ = try WorkflowComparison.calculate(dataset)
        return dataset
    }
    private func usageRecords(_ summary: WorkflowUsageSummary) -> [WorkflowUsageRecord] {
        (summary.attempts.compactMap { $0.report?.record } + summary.planningCalls.compactMap { $0.report?.record } +
            summary.retrospectiveCalls.compactMap { $0.report?.record }).sorted {
                $0.attribution.dispatch.attempt.id.uuidString < $1.attribution.dispatch.attempt.id.uuidString
            }
    }
    func assignment(_ id: UUID, in study: WorkflowMeasurementStudy) throws -> WorkflowStudyAssignment {
        guard let value = study.manifest.assignments.first(where: { $0.id == id }) else { throw WorkflowError.invalidReference }; return value
    }
    private func validateFixedFiles(_ assignment: WorkflowStudyAssignment, target: WorkflowCandidateValidationTarget,
                                    artifacts: WorkflowArtifacts) async throws {
        for check in assignment.checks {
            let input = try await artifacts.validationInput(candidate: target, validationID: check.validationID)
            for (path, digest) in check.fixedFiles {
                guard let file = input.files.first(where: { $0.path == path }), WorkflowDigest.hash(file.bytes) == digest
                else { throw WorkflowError.conflict }
            }
        }
    }
}
