import Foundation
import PlocCore

public enum WorkflowConfigurationIssue: String, Sendable {
    case declarationMissing, roleUnobserved, reviewCheckpointUnobserved, usageMissing, usageUnreadable, callEvidenceMissing
    case requestedModelUnobserved, effortUnobserved, cliVersionUnobserved, effectiveModelUnobserved, instructionScopeUnverified
    case executableMismatch, instructionsMismatch, policyMismatch, effectiveModelMismatch, requestedModelMismatch, effortMismatch, cliVersionMismatch
    case effectiveEffortUnobserved, executionLimitsUnverified, callBoundsUnobserved, callLimitDeclarationMissing
    case retrospectiveInstructionDeclarationMissing, callBoundsMismatch

    var isMismatch: Bool {
        [.executableMismatch, .instructionsMismatch, .policyMismatch, .effectiveModelMismatch, .requestedModelMismatch, .effortMismatch, .cliVersionMismatch, .callBoundsMismatch].contains(self)
    }
}

public struct WorkflowConfigurationFinding: Equatable, Sendable {
    public let callID: UUID?
    public let role: WorkflowRole?
    public let checkpoint: WorkflowStudyReviewCheckpoint?
    public let issue: WorkflowConfigurationIssue
}

public struct WorkflowCallConfiguration: Equatable, Sendable {
    public let callID: UUID
    public let provider: WorkflowProvider
    public let role: WorkflowRole
    public let evidence: WorkflowConfigurationEvidence?
    public let modelRequest: WorkflowModelRequest?
    public let reportedModel: String?
    public let effectiveModel: String?
}

/// A local, read-only diagnostic. Missing evidence is distinct from a proven mismatch.
/// It cannot authorize comparison: effective effort and whole-execution limit enforcement
/// lack complete evidence. Numeric exports continue to use a nil configurationDigest.
public struct WorkflowStudyConfigurationAudit: Equatable, Sendable {
    public let trialID: UUID
    public let workflowID: UUID
    public let calls: [WorkflowCallConfiguration]
    public let findings: [WorkflowConfigurationFinding]
    public var hasMismatch: Bool { findings.contains { $0.issue.isMismatch } }

    static func inspect(assignment: WorkflowStudyAssignment, source: WorkflowStudySource,
                        summary: WorkflowUsageSummary) throws -> Self {
        let workflow = source.workflow
        guard assignment.workflowID == workflow.id, assignment.projectID == workflow.projectID,
              summary.workflowID == workflow.id, summary.projectID == workflow.projectID,
              summary.workflowRevision == workflow.revision else { throw WorkflowAdapterError.invalidBinding }
        _ = try WorkflowMeasurementProjection.observation(summary: summary, trialID: assignment.id)
        let configuration = assignment.configuration
        try configuration?.validate()
        var findings: [WorkflowConfigurationFinding] = []
        func add(_ issue: WorkflowConfigurationIssue, id: UUID? = nil, role: WorkflowRole? = nil,
                 checkpoint: WorkflowStudyReviewCheckpoint? = nil) {
            findings.append(.init(callID: id, role: role, checkpoint: checkpoint, issue: issue))
        }
        if configuration == nil { add(.declarationMissing) }
        // Reservation deadlines do not attest RPC/approval limits, concurrency, retry enforcement,
        // or one budget covering preparation, planning, implementation, review and retrospective.
        add(.executionLimitsUnverified)
        if let configuration, configuration.policy != workflow.policy { add(.policyMismatch) }
        let expected = workflow.attempts.map(\.id) + (workflow.planning?.calls.map(\.id) ?? []) + source.retrospectiveCalls.map(\.id)
        var calls: [WorkflowCallConfiguration] = []
        func append(id: UUID, role: WorkflowRole, provider: WorkflowProvider, report: WorkflowUsageReport?, unreadable: Bool,
                    phase: WorkflowCallPhase) throws {
            let record = report?.record, evidence = record?.configurationEvidence
            if let record {
                guard record.attribution.dispatch.attempt.role == role else { throw WorkflowAdapterError.invalidBinding }
                try evidence?.validate(role: role)
            }
            // Codex thread configuration remains a reported value, never effective-model proof.
            let modelConflicted = record?.reasons.contains { [.foreignScope, .conflictingResult].contains($0) } ?? false
            let effectiveModel = provider == .claude && !modelConflicted ? record?.effectiveModel : nil
            calls.append(.init(callID: id, provider: provider, role: role, evidence: evidence,
                modelRequest: record?.modelRequest, reportedModel: record?.reportedModel, effectiveModel: effectiveModel))
            if report == nil { add(unreadable ? .usageUnreadable : .usageMissing, id: id, role: role) }
            if effectiveModel == nil { add(.effectiveModelUnobserved, id: id, role: role) }
            add(.effectiveEffortUnobserved, id: id, role: role)
            if let bounds = evidence?.callBounds {
                try bounds.validate()
                guard let reservation = record?.attribution.dispatch.reservation, bounds == WorkflowCallBounds(reservation)
                else { throw WorkflowAdapterError.invalidBinding }
                var expectedDeadline: Date?
                if let configuration {
                    switch phase {
                    case .execution:
                        if let execution = workflow.execution {
                            expectedDeadline = min(execution.deadline, bounds.scheduledAt.addingTimeInterval(
                                TimeInterval(configuration.policy.timeoutSeconds(for: role))))
                        }
                    case .planning:
                        expectedDeadline = configuration.executionBounds.map {
                            bounds.scheduledAt.addingTimeInterval(TimeInterval($0.planningCallTimeoutSeconds))
                        }
                    case .retrospective:
                        expectedDeadline = configuration.executionBounds.map {
                            bounds.scheduledAt.addingTimeInterval(TimeInterval($0.retrospectiveCallTimeoutSeconds))
                        }
                    }
                }
                if let manual = record?.attribution.dispatch.manualMeasurement, let deadline = expectedDeadline {
                    expectedDeadline = min(deadline, manual.blockDeadline, workflow.execution?.deadline ?? deadline)
                }
                if let expectedDeadline {
                    if bounds.deadline != expectedDeadline { add(.callBoundsMismatch, id: id, role: role) }
                } else { add(.callLimitDeclarationMissing, id: id, role: role) }
            } else { add(.callBoundsUnobserved, id: id, role: role) }
            let condition = configuration?.providers.first { $0.role == role && $0.provider == provider }
            if let evidence, let version = evidence.cliVersionEvidence {
                try version.validate(projectID: workflow.projectID, provider: provider, executableDigest: evidence.executableDigest)
                if let condition, version.version != condition.cliVersion { add(.cliVersionMismatch, id: id, role: role) }
            } else { add(.cliVersionUnobserved, id: id, role: role) }
            if let request = record?.modelRequest {
                if let condition {
                    if request.model != condition.requestedModel { add(.requestedModelMismatch, id: id, role: role) }
                    if request.effort != condition.effort { add(.effortMismatch, id: id, role: role) }
                }
            } else {
                add(.requestedModelUnobserved, id: id, role: role)
                add(.effortUnobserved, id: id, role: role)
            }
            if let effectiveModel, let condition, effectiveModel != condition.requestedModel {
                add(.effectiveModelMismatch, id: id, role: role)
            }
            guard let evidence else { add(.callEvidenceMissing, id: id, role: role); return }
            guard let configuration, let condition else { return }
            if evidence.executableDigest != condition.executableDigest { add(.executableMismatch, id: id, role: role) }
            if evidence.instructionScope == .retrospectiveContract {
                if let expected = configuration.retrospectiveInstructions {
                    if evidence.instructionVersion != expected.version || evidence.instructionsDigest != expected.digest {
                        add(.instructionsMismatch, id: id, role: role)
                    }
                } else {
                    add(.retrospectiveInstructionDeclarationMissing, id: id, role: role)
                    add(.instructionScopeUnverified, id: id, role: role)
                }
            } else if evidence.instructionVersion != configuration.instructionVersion || evidence.instructionsDigest != configuration.instructionsDigest {
                add(.instructionsMismatch, id: id, role: role)
            }
        }
        for value in summary.planningCalls {
            try append(id: value.invocation.id, role: value.invocation.role, provider: value.invocation.role == .review ? .claude : .codex,
                report: value.report, unreadable: value.error != nil, phase: .planning)
        }
        for value in summary.attempts {
            var phase = WorkflowCallPhase.execution
            if value.report?.record.attribution.dispatch.manualMeasurement != nil {
                if value.attempt.role == .planning || value.report?.record.configurationEvidence?.reviewCheckpoint == .plan { phase = .planning }
                if value.attempt.role == .retrospective { phase = .retrospective }
            }
            try append(id: value.attempt.id, role: value.attempt.role, provider: value.attempt.provider,
                report: value.report, unreadable: value.error != nil, phase: phase)
        }
        for value in summary.retrospectiveCalls {
            try append(id: value.call.id, role: .retrospective, provider: .codex, report: value.report, unreadable: value.error != nil,
                phase: .retrospective)
        }
        guard Set(expected).count == expected.count, calls.count == expected.count, Set(calls.map(\.callID)) == Set(expected)
        else { throw WorkflowAdapterError.invalidBinding }
        for role in [WorkflowRole.planning, .implementation, .review, .retrospective] where !calls.contains(where: { $0.role == role }) {
            add(.roleUnobserved, role: role)
        }
        for checkpoint in [WorkflowStudyReviewCheckpoint.plan, .candidate] where !calls.contains(where: { $0.evidence?.reviewCheckpoint == checkpoint }) {
            add(.reviewCheckpointUnobserved, role: .review, checkpoint: checkpoint)
        }
        return .init(trialID: assignment.id, workflowID: workflow.id, calls: calls, findings: findings)
    }
}

private enum WorkflowCallPhase { case planning, execution, retrospective }
