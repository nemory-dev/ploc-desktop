import Foundation
import PlocCore

extension WorkflowIntegration {
    func refine(_ preview: WorkflowIntegrationPreview, artifactID: UUID, instruction: String,
                coordinator: WorkflowCoordinator) async throws {
        guard !instruction.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              instruction.utf8.count <= 4096, !instruction.contains("\0") else { throw WorkflowError.invalidValue }
        let fresh = try await self.preview(preview.dispatch)
        guard fresh.candidate == preview.candidate, fresh.review == preview.review, fresh.decision == preview.decision,
              fresh.target == preview.target, fresh.changes == preview.changes, fresh.validations == preview.validations,
              fresh.candidate.artifactIDs.contains(artifactID) else { throw WorkflowError.conflict }
        let store = bridge.store
        let evidence = try await runtime.observe(preview.dispatch)
        guard evidence.decision == .terminationObserved,
              let command = try store.commands(workflowID: preview.dispatch.workflowID).first(where: { $0.id == preview.dispatch.attempt.commandID })
        else { throw WorkflowArtifactError.incomplete }
        try await coordinator.observe(preview.dispatch, expectedCommandRevision: command.revision, evidence: evidence)
        let record = try WorkflowArtifactBridge.current(preview.dispatch, store: store)
        guard let execution = record.execution, let plan = record.plans.first(where: { $0.id == execution.planID }) else { throw WorkflowError.invalidReference }
        let graph = try WorkflowGraph(plan: plan)
        guard let artifact = graph.satisfiedArtifacts(in: record).values.first(where: { $0.id == artifactID }),
              let source = record.attempts.first(where: { $0.id == artifact.attemptID }), source.role == .implementation,
              let original = execution.reservations.first(where: { $0.attemptID == source.id }),
              try store.commands(workflowID: record.id).allSatisfy({ !$0.holdsProviderSlot }) else { throw WorkflowError.invalidTransition }
        let affected = graph.descendants(of: source.stepID).union([source.stepID])
        for stepID in affected {
            guard record.attempts.filter({ $0.stepID == stepID && $0.planID == plan.id }).count < 1 + record.policy.maxRetries
            else { throw WorkflowArtifactError.limitExceeded }
        }
        let selection = WorkflowArtifactRefinement(artifact: artifact, dependencyArtifactIDs: original.dependencyArtifactIDs,
            reviewAttemptID: preview.dispatch.attempt.id, reviewDigest: fresh.review.rawDigest, instruction: instruction)
        let stale = Set(record.attempts.filter { affected.contains($0.stepID) && $0.id != source.id }.map(\.id))
        let retry = Set(affected.compactMap { graph.latestAttempt(for: $0, in: record)?.id })
        try await bridge.artifacts.admitRefinement {
            try store.withReviewDecisionAdmission(preview.dispatch) {
                _ = try WorkflowArtifactBridge.current(preview.dispatch, store: store)
                guard try !RuntimeStoragePolicy.exists(WorkflowMergeIntent.file(record.id, store: store)) else { throw WorkflowError.conflict }
                try store.updateWorkflow(record.id, expectedRevision: record.revision) {
                    $0.execution?.refinements = (execution.refinements ?? []) + [selection]
                    $0.execution?.retryAuthorizedAttemptIDs.formUnion(retry)
                    $0.execution?.invalidatedAttemptIDs.formUnion(stale)
                    $0.execution?.control = .paused
                    if $0.state == .running { try $0.transition(to: .paused, expectedRevision: record.revision) }
                }
            }
        }
    }
}
