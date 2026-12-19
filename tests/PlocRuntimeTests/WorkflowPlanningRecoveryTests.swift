import Foundation
import PlocCore
import Testing
@testable import PlocRuntime

struct WorkflowPlanningRecoveryTests {
    @Test func unknownResultNeedsExactStoppedEvidenceAndHumanConfirmation() async throws {
        let f = try RuntimeFixture(); defer { f.remove() }
        let store = try WorkflowStore.open(storageDirectory: f.root.appendingPathComponent("workflow")); defer { store.close() }
        let provider = RecoverablePlanner(status: .unknown, stopped: true), service = WorkflowPlanningService(store: store, provider: provider)
        let record = try await service.create(project: .init(repositoryIdentity: f.root.path, targetRef: "refs/heads/main", isSynthetic: true), goal: "종료 확인", scope: planningScope())
        await #expect(throws: (any Error).self) { try await service.generate(record.id, expectedRevision: 0) }
        let request = try await service.recovery(record.id)
        #expect(request.canConfirmTermination && !request.canResolve)
        await #expect(throws: (any Error).self) { try await service.resolve(request, reason: "결과는 미확인") }
        try await service.resolve(request, reason: "원래 프로세스 종료 확인, 결과 포기", confirmStopped: true)
        let result = try store.loadWorkflow(record.id)
        #expect(result.planning?.activeCallID == nil && result.plans.isEmpty)
        #expect(result.planning?.resolutions?.last?.outcome == .abandoned)
        #expect(await provider.submissions == 1)
    }
    @Test func completedCallRecoversAggregateWithoutResubmittingOrApproving() async throws {
        let f = try RuntimeFixture(); defer { f.remove() }
        let store = try WorkflowStore.open(storageDirectory: f.root.appendingPathComponent("workflow")); defer { store.close() }
        let provider = RecoverablePlanner(), service = WorkflowPlanningService(store: store, provider: provider)
        let record = try await service.create(project: .init(repositoryIdentity: f.root.path, targetRef: "refs/heads/main", isSynthetic: true), goal: "복구", scope: planningScope())
        await #expect(throws: (any Error).self) { try await service.generate(record.id, expectedRevision: 0) }
        let original = try store.loadWorkflow(record.id)
        let recovery = try await service.recovery(record.id)
        #expect(recovery.status == .completed)
        try await service.resolve(recovery, reason: "원래 결과 반영")
        let restored = try store.loadWorkflow(record.id)
        #expect(restored.plans.count == 1 && restored.planning?.activeCallID == nil)
        #expect(restored.planning?.calls == original.planning?.calls)
        #expect(restored.execution == nil && restored.planning?.approval == nil)
        #expect(await provider.submissions == 1)
        try await service.resolve(recovery, reason: "원래 결과 반영")
        #expect(try store.loadWorkflow(record.id) == restored)
        await #expect(throws: (any Error).self) { try await service.resolve(recovery, reason: "다른 선택") }
    }

    @Test(arguments: [WorkflowPlanningRecoveryStatus.failed, .notAccepted])
    func terminalReleasePreservesCallAndRequiresFreshExplicitGeneration(status: WorkflowPlanningRecoveryStatus) async throws {
        let f = try RuntimeFixture(); defer { f.remove() }
        let store = try WorkflowStore.open(storageDirectory: f.root.appendingPathComponent("workflow")); defer { store.close() }
        let provider = RecoverablePlanner(status: status), service = WorkflowPlanningService(store: store, provider: provider)
        let record = try await service.create(project: .init(repositoryIdentity: f.root.path, targetRef: "refs/heads/main", isSynthetic: true), goal: "실패 복구", scope: planningScope())
        await #expect(throws: (any Error).self) { try await service.generate(record.id, expectedRevision: 0) }
        let recovery = try await service.recovery(record.id)
        await #expect(throws: (any Error).self) { try await service.resolve(recovery, reason: " ") }
        try await service.resolve(recovery, reason: "원래 종료 상태 확인")
        let current = try store.loadWorkflow(record.id)
        #expect(current.planning?.activeCallID == nil && current.planning?.calls.count == 1)
        #expect(current.plans.isEmpty && current.planning?.error != nil)
        #expect(await provider.submissions == 1)
    }

    @Test(arguments: [WorkflowPlanningRecoveryStatus.unknown, .alive])
    func uncertainOrAliveCallsRemainBlocked(status: WorkflowPlanningRecoveryStatus) async throws {
        let f = try RuntimeFixture(); defer { f.remove() }
        let store = try WorkflowStore.open(storageDirectory: f.root.appendingPathComponent("workflow")); defer { store.close() }
        let provider = RecoverablePlanner(status: status), service = WorkflowPlanningService(store: store, provider: provider)
        let record = try await service.create(project: .init(repositoryIdentity: f.root.path, targetRef: "refs/heads/main", isSynthetic: true), goal: "미확인 복구", scope: planningScope())
        await #expect(throws: (any Error).self) { try await service.generate(record.id, expectedRevision: 0) }
        let recovery = try await service.recovery(record.id)
        await #expect(throws: (any Error).self) { try await service.resolve(recovery, reason: "확인") }
        #expect(try store.loadWorkflow(record.id).planning?.activeCallID != nil)
        #expect(await provider.submissions == 1)
    }

    @Test func staleRecoveryCannotReleaseChangedEvidence() async throws {
        let f = try RuntimeFixture(); defer { f.remove() }
        let store = try WorkflowStore.open(storageDirectory: f.root.appendingPathComponent("workflow")); defer { store.close() }
        let provider = RecoverablePlanner(), service = WorkflowPlanningService(store: store, provider: provider)
        let record = try await service.create(project: .init(repositoryIdentity: f.root.path, targetRef: "refs/heads/main", isSynthetic: true), goal: "대조", scope: planningScope())
        await #expect(throws: (any Error).self) { try await service.generate(record.id, expectedRevision: 0) }
        let recovery = try await service.recovery(record.id)
        await provider.changeEvidence()
        await #expect(throws: (any Error).self) { try await service.resolve(recovery, reason: "대조") }
        #expect(try store.loadWorkflow(record.id).planning?.activeCallID != nil)
    }
}

private actor RecoverablePlanner: WorkflowPlanningProvider {
    var submissions = 0
    let status: WorkflowPlanningRecoveryStatus
    let stopped: Bool
    var digest = String(repeating: "a", count: 64)
    init(status: WorkflowPlanningRecoveryStatus = .completed, stopped: Bool = false) { self.status = status; self.stopped = stopped }
    func run(_ invocation: WorkflowPlanningInvocation) async throws -> WorkflowPlanningOutput { submissions += 1; throw WorkflowError.conflict }
    func validate(_ invocation: WorkflowPlanningInvocation, output: WorkflowPlanningOutput) async throws {}
    func observe(_ invocation: WorkflowPlanningInvocation) async throws -> WorkflowPlanningObservation {
        .init(status: status, output: status == .completed ? .plan([.init(role: .implementation, allowedPaths: ["src"], validationIDs: ["test"])]) : nil,
              evidenceDigest: digest, message: "합성 원래 호출 관측", canConfirmTermination: stopped)
    }
    func changeEvidence() { digest = String(repeating: "b", count: 64) }
    func close() async {}
}
