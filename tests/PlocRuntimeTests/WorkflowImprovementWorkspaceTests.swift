import Foundation
import PlocCore
import Testing
@testable import PlocRuntime

struct WorkflowImprovementWorkspaceTests {
    @Test func workflowImprovementAppliesOnlyToFutureWork() async throws {
        let f = try await PlanningWorkspaceFixture.make(); defer { f.git.remove() }
        try await f.grant {
            let workspace = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.storage, syntheticConfiguration: f.config))
            let oldID = try await workspace.createWorkflow(projectID: f.project.id, goal: "기존 작업")
            let old = try #require(try await workspace.snapshot(observing: false).workflows.first)
            let record = try await workspace.captureRetrospective(.init(workflowID: oldID, expectedRevision: 0))
            await workspace.close()
            let store = try WorkflowStore.open(storageDirectory: f.storage)
            let proposal = try improvementProposal(record)
            _ = try store.recordImprovement(.init(projectID: f.project.id, expectedRevision: 0, action: .propose(proposal)))
            _ = try store.recordImprovement(.init(projectID: f.project.id, expectedRevision: 1, action: .decide(proposal.id, .applied)))
            #expect(try store.loadWorkflow(oldID) == old)
            store.close()
            let next = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.storage, syntheticConfiguration: f.config))
            let futureID = try await next.createWorkflow(projectID: f.project.id, goal: "다음 작업")
            let future = try #require(try await next.snapshot(observing: false).workflows.first { $0.id == futureID })
            let scope = try #require(future.planning?.scope)
            #expect(scope.instructions.last?.text.contains(proposal.text) == true)
            #expect(scope.instructionVersion == f.project.instructionVersion + 1)
            #expect(scope.allowedPaths == old.planning?.scope.allowedPaths)
            #expect(scope.validationIDs == old.planning?.scope.validationIDs)
            #expect(scope.configurationDigest == old.planning?.scope.configurationDigest)
            try await next.generatePlan(oldID, revision: 0)
            #expect(try await next.inspect(oldID).workflow.planning?.scope == old.planning?.scope)
            try await next.generatePlan(futureID, revision: 0)
            let approval = try await next.planApproval(futureID, dispositions: [])
            let dispatch = try #require(try await next.prepareApprovedPlan(approval).first)
            let preparation = try RuntimeStoragePolicy.read(WorkflowArtifactPreparation.self,
                at: f.storage.appendingPathComponent("Workflows/v1/artifacts/preparation-\(dispatch.attempt.id).json"))
            #expect(preparation.context.manifest.instructions == scope.instructions)
            #expect(preparation.context.manifest.instructionVersion == scope.instructionVersion)
            let bytes = try WorkflowDigest.encode(preparation.context.manifest)
            let second = try WorkflowImprovementProposal(record: record, evidenceID: record.evidence[0].id,
                text: "검증 결과의 누락 여부도 확인한다.", reason: "두 번째 명시 개선")
            _ = try await next.recordImprovement(.init(projectID: f.project.id, expectedRevision: 2, action: .propose(second)))
            _ = try await next.recordImprovement(.init(projectID: f.project.id, expectedRevision: 3, action: .decide(second.id, .applied)))
            #expect(try await next.improvementHistory(f.project.id).applied.count == 2)
            let newestID = try await next.createWorkflow(projectID: f.project.id, goal: "두 번째 개선 후 작업")
            #expect(try await next.inspect(newestID).workflow.planning?.scope.instructionVersion == 3)
            #expect(try await next.inspect(futureID).workflow.planning?.scope == scope)
            await next.close()
            let reopened = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.storage, syntheticConfiguration: f.config))
            #expect(try await reopened.inspect(futureID).workflow.planning?.scope == scope)
            let restored = try RuntimeStoragePolicy.read(WorkflowArtifactPreparation.self,
                at: f.storage.appendingPathComponent("Workflows/v1/artifacts/preparation-\(dispatch.attempt.id).json"))
            #expect(try WorkflowDigest.encode(restored.context.manifest) == bytes)
            await reopened.close()
        }
    }
}
