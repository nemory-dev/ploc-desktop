import Foundation
import PlocCore
import Testing
@testable import PlocRuntime

struct WorkflowPlanningServiceTests {
    @Test func workflowUncertainPlanningCallBlocksAnotherProject() async throws {
        let f = try RuntimeFixture(); defer { f.remove() }
        let store = try WorkflowStore.open(storageDirectory: f.root.appendingPathComponent("workflow")); defer { store.close() }
        let provider = PlanningOracle(fail: true), service = WorkflowPlanningService(store: store, provider: provider)
        let first = try await service.create(project: .init(repositoryIdentity: "first", targetRef: "refs/heads/main", isSynthetic: true), goal: "첫 작업", scope: planningScope())
        let second = try await service.create(project: .init(repositoryIdentity: "second", targetRef: "refs/heads/main", isSynthetic: true), goal: "다른 작업", scope: planningScope())
        await #expect(throws: (any Error).self) { try await service.generate(first.id, expectedRevision: 0) }
        await #expect(throws: (any Error).self) { try await service.generate(second.id, expectedRevision: 0) }
        #expect(await provider.roles.count == 1)
        #expect(try store.loadWorkflow(second.id).revision == 0)
    }
    @Test func workflowApprovalActivationCannotBypassReviewOrStartTwice() async throws {
        let f = try RuntimeFixture(); defer { f.remove() }
        let store = try WorkflowStore.open(storageDirectory: f.root.appendingPathComponent("workflow")); defer { store.close() }
        let service = WorkflowPlanningService(store: store, provider: PlanningOracle())
        let record = try await service.create(project: .init(repositoryIdentity: f.root.path, targetRef: "refs/heads/main", isSynthetic: true), goal: "명시 승인", scope: planningScope())
        try await service.generate(record.id, expectedRevision: record.revision)
        let request = try await service.approval(record.id, dispositions: [])
        #expect(throws: (any Error).self) { try store.activateSynthetic(record.id, planID: request.planID, expectedRevision: request.workflowRevision, now: Date()) }
        try await service.activate(request, now: Date())
        let activated = try store.loadWorkflow(record.id)
        #expect(activated.planning?.approval == request && activated.execution != nil)
        try await service.activate(request, now: Date())
        #expect(try store.loadWorkflow(record.id) == activated)
        let a = try store.reserveNext(now: Date()), b = try store.reserveNext(now: Date())
        #expect(a != nil && b == nil)
    }
    @Test func workflowReviewLoopStopsAfterTwoCorrectionsAndReviewsFinalPlan() async throws {
        let f = try RuntimeFixture(); defer { f.remove() }
        let store = try WorkflowStore.open(storageDirectory: f.root.appendingPathComponent("workflow")); defer { store.close() }
        let project = WorkflowProject(repositoryIdentity: f.root.path, targetRef: "refs/heads/main", isSynthetic: true)
        let provider = PlanningOracle(revise: true)
        let service = WorkflowPlanningService(store: store, provider: provider)
        let record = try await service.create(project: project, goal: "합성 기능", scope: planningScope())
        try await service.generate(record.id, expectedRevision: record.revision)
        let result = try store.loadWorkflow(record.id)
        #expect(result.plans.count == 3)
        #expect(result.planning?.corrections == 2)
        #expect(result.planning?.reviews.count == 3)
        #expect(result.planning?.reviews.last?.planID == result.plans.last?.id)
        #expect(await provider.roles == [.planning, .review, .planning, .review, .planning, .review])
        #expect(result.execution == nil && result.acceptedPlanID == nil)
        await #expect(throws: (any Error).self) { try await service.approval(record.id, dispositions: []) }
    }
    @Test func workflowEditInvalidatesApprovalAndRejectsScopeExpansion() async throws {
        let f = try RuntimeFixture(); defer { f.remove() }
        let store = try WorkflowStore.open(storageDirectory: f.root.appendingPathComponent("workflow")); defer { store.close() }
        let provider = PlanningOracle(), service = WorkflowPlanningService(store: store, provider: provider)
        let project = WorkflowProject(repositoryIdentity: f.root.path, targetRef: "refs/heads/main", isSynthetic: true)
        let record = try await service.create(project: project, goal: "입력 목표", scope: planningScope())
        try await service.generate(record.id, expectedRevision: record.revision)
        let request = try await service.approval(record.id, dispositions: [])
        let current = try store.loadWorkflow(record.id), plan = try #require(current.plans.last)
        await #expect(throws: (any Error).self) {
            try await service.replaceSteps(record.id, revision: current.revision,
                steps: [.init(role: .implementation, allowedPaths: ["outside"], validationIDs: ["test"])])
        }
        try await service.replaceSteps(record.id, revision: current.revision, steps: plan.steps)
        await #expect(throws: (any Error).self) { try await service.validateApproval(request) }
        await #expect(throws: (any Error).self) { try await service.approval(record.id, dispositions: []) }
        #expect(try store.loadWorkflow(record.id).planning?.reviews.count == 1)
    }
    @Test func workflowPlanningFailurePreservesUnknownCallAndNeverReplaysOnOpen() async throws {
        let f = try RuntimeFixture(); defer { f.remove() }
        let store = try WorkflowStore.open(storageDirectory: f.root.appendingPathComponent("workflow")); defer { store.close() }
        let provider = PlanningOracle(fail: true), service = WorkflowPlanningService(store: store, provider: provider)
        let record = try await service.create(project: .init(repositoryIdentity: f.root.path, targetRef: "refs/heads/main", isSynthetic: true), goal: "목표", scope: planningScope())
        await #expect(throws: (any Error).self) { try await service.generate(record.id, expectedRevision: record.revision) }
        let value = try store.loadWorkflow(record.id)
        #expect(value.planning?.activeCallID != nil && value.planning?.error != nil)
        let reopened = WorkflowPlanningService(store: store, provider: provider)
        await #expect(throws: (any Error).self) { try await reopened.generate(record.id, expectedRevision: value.revision) }
        #expect(await provider.roles.count == 1)
        #expect(value.execution == nil)
    }
    @Test func workflowPlanningRejectsEmptyCyclicAndForeignValidation() async throws {
        let f = try RuntimeFixture(); defer { f.remove() }
        let store = try WorkflowStore.open(storageDirectory: f.root.appendingPathComponent("workflow")); defer { store.close() }
        let a = UUID(), b = UUID()
        for steps in [[], [WorkflowStep(id: a, role: .implementation, dependencies: [b], allowedPaths: ["src"], validationIDs: ["test"]),
                           WorkflowStep(id: b, role: .implementation, dependencies: [a], allowedPaths: ["src"], validationIDs: ["test"])],
                      [.init(role: .implementation, allowedPaths: ["src"], validationIDs: ["unregistered"])]] {
            let provider = PlanningOracle(steps: steps), service = WorkflowPlanningService(store: store, provider: provider)
            let record = try await service.create(project: .init(repositoryIdentity: f.root.path, targetRef: "refs/heads/main", isSynthetic: true), goal: "목표", scope: planningScope())
            await #expect(throws: (any Error).self) { try await service.generate(record.id, expectedRevision: record.revision) }
            #expect(try store.loadWorkflow(record.id).plans.isEmpty)
        }
    }
}

func planningScope() -> WorkflowPlanningScope {
    .init(baseOID: String(repeating: "b", count: 40), configurationDigest: String(repeating: "a", count: 64),
          instructionVersion: 1, testConfigurationVersion: 1,
          instructions: [.init(id: "scope", version: 1, text: "등록한 범위만 사용")], allowedPaths: ["src"], validationIDs: ["test"])
}
actor PlanningOracle: WorkflowPlanningProvider {
    var roles: [WorkflowRole] = []
    let revise: Bool, fail: Bool
    let steps: [WorkflowStep]
    init(revise: Bool = false, fail: Bool = false, steps: [WorkflowStep] = [.init(role: .implementation, allowedPaths: ["src"], validationIDs: ["test"])]) {
        self.revise = revise; self.fail = fail; self.steps = steps
    }
    func run(_ invocation: WorkflowPlanningInvocation) async throws -> WorkflowPlanningOutput {
        roles.append(invocation.role)
        if fail { throw WorkflowError.conflict }
        if invocation.role == .planning { return .plan(steps) }
        let result = try WorkflowReviewResult(schemaVersion: 1, binding: invocation.binding(), coverage: .init(complete: true, omissions: []),
            findings: revise ? [.init(id: "risk", severity: .high, location: "plan", evidence: "합성 근거", impact: "누락", suggestion: "범위 내 보완")] : [], verdict: revise ? .revise : .accept)
        return .review(result)
    }
    func validate(_ invocation: WorkflowPlanningInvocation, output: WorkflowPlanningOutput) async throws {}
    func close() async {}
}
