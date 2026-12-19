import Foundation
import PlocCore
import Testing
@testable import PlocRuntime

struct WorkflowIntegrationTests {
    @Test func workflowIntegrationFreezesReviewedCandidate() async throws {
        let f = try await ReviewDecisionFixture.make(); defer { f.remove() }
        let git = f.base.base.git, original = try await git.git(["status", "--porcelain=v1"])
        let index = try Data(contentsOf: git.repo.appendingPathComponent(".git/index"))
        let workspace = WorkflowWorkspace(store: f.base.base.store, runtime: f.runtime, coordinator: f.coordinator,
            bridges: [f.base.review.workflowID: f.base.bridge])
        let before = try await workspace.changes(f.base.review)
        #expect(!before.reviewApproved && before.decision == nil)
        #expect(before.candidate == f.prepared.candidate)
        #expect(before.review.result.binding == f.prepared.binding)
        #expect(before.changes.diff.contains("a.txt"))
        #expect(before.validations == f.prepared.candidateValidations)
        #expect(before.target.expectedOID == git.base)
        let request = try #require(try await f.router().request(f.base.review))
        let decision = try await f.router().decide(request, id: UUID(), action: .approve, dispositions: [], reason: "원래 후보 확인")
        let after = try await workspace.changes(f.base.review)
        #expect(after.reviewApproved && after.decision == decision)
        #expect(before.target == after.target && before.changes == after.changes)
        #expect(try await git.git(["rev-parse", "HEAD"]) == git.base)
        #expect(try await git.git(["status", "--porcelain=v1"]) == original)
        #expect(try Data(contentsOf: git.repo.appendingPathComponent(".git/index")) == index)
        #expect(try String(contentsOf: f.base.count, encoding: .utf8) == "run\n")
        await workspace.close()
        await #expect(throws: (any Error).self) { try await workspace.changes(f.base.review) }
    }

    @Test func workflowIntegrationPreservesFailedCandidateValidationWithoutRerunning() async throws {
        let f = try await ReviewDecisionFixture.make(fail: true); defer { f.remove() }
        let preview = try await WorkflowIntegration(bridge: f.base.bridge, runtime: f.runtime).preview(f.base.review)
        #expect(preview.validations.count == 1 && preview.validations.first?.outcome == .failed)
        #expect(preview.validations.first?.exitCode == 7 && !preview.reviewApproved)
        #expect(try String(contentsOf: f.base.count, encoding: .utf8) == "run\n")
        await f.runtime.shutdown()
    }

    @Test(arguments: ["dirty", "moved", "retry", "duplicate-checkout", "skip-worktree", "assume-unchanged", "filter", "sparse", "detached"])
    func workflowIntegrationRejectsChangedReviewOrTarget(change: String) async throws {
        let f = try await ReviewDecisionFixture.make(); defer { f.remove() }
        let git = f.base.base.git
        let integration = WorkflowIntegration(bridge: f.base.bridge, runtime: f.runtime)
        _ = try await integration.preview(f.base.review)
        switch change {
        case "dirty": try Data("user edit\n".utf8).write(to: git.repo.appendingPathComponent("shared.txt"))
        case "moved": try await git.git(["update-ref", "refs/heads/main", f.prepared.candidate.commitOID, git.base])
        case "retry":
            let record = try f.base.base.store.loadWorkflow(f.base.review.workflowID)
            try await f.coordinator.retryStep(record.id, stepID: record.plans[0].steps[0].id, expectedRevision: record.revision)
        case "duplicate-checkout": try await git.git(["worktree", "add", "--force", git.root.appendingPathComponent("duplicate").path, "main"])
        case "skip-worktree": try await git.git(["update-index", "--skip-worktree", "shared.txt"])
        case "assume-unchanged": try await git.git(["update-index", "--assume-unchanged", "shared.txt"])
        case "filter": try await git.git(["config", "filter.test.clean", "false"])
        case "sparse": try await git.git(["config", "core.sparseCheckout", "true"])
        case "detached": try await git.git(["checkout", "--detach", "--quiet", git.base])
        default: Issue.record("unknown fixture")
        }
        await #expect(throws: (any Error).self) { try await integration.preview(f.base.review) }
        if change == "dirty" { #expect(try String(contentsOf: git.repo.appendingPathComponent("shared.txt"), encoding: .utf8) == "user edit\n") }
        #expect(try String(contentsOf: f.base.count, encoding: .utf8) == "run\n")
        await f.runtime.shutdown()
    }
}
