import CSQLite
import Foundation
import PlocCore
import Testing
@testable import PlocRuntime

struct WorkflowRetrospectiveGenerationTests {
    @Test func retrospectivePendingCallBlocksNewDispatchUntilResolved() async throws {
        let f = try WorkflowSchedulingFixture(); defer { f.remove() }
        let coordinator = try WorkflowCoordinator(store: f.store, driver: WorkflowSyntheticDriver())
        let workflow = try await f.activate(coordinator, steps: [f.step()])
        let source = try f.store.retrospectiveSource(workflow.id)
        let record = try f.store.saveRetrospective(WorkflowRetrospectiveService.collect(.init(workflowID: workflow.id, expectedRevision: workflow.revision), source: source,
            detail: .init(workflow: workflow, usage: nil, recoveries: [], reviews: [], requests: [], issues: [], sampledAt: Date())), source: source)
        let call = try f.store.reserveRetrospectiveCall(.init(request: .init(record: record), workflowID: workflow.id, projectID: workflow.projectID, startedAt: Date()))
        #expect(try await coordinator.dispatchReady(now: f.now).isEmpty)
        #expect(try f.store.loadWorkflow(workflow.id) == workflow)
        _ = try f.store.resolveRetrospectiveCall(call, resolution: .init(outcome: .failed, evidenceDigest: record.digest, message: "합성 종료 근거", draft: nil))
        let dispatched = try await coordinator.dispatchReady(now: f.now)
        #expect(dispatched.count == 1)
        let retry = WorkflowRetrospectiveCall(request: try .init(record: record, retryOf: call.id), workflowID: workflow.id, projectID: workflow.projectID, startedAt: Date())
        #expect(throws: WorkflowError.conflict) { try f.store.reserveRetrospectiveCall(retry) }
    }
    @Test func retrospectiveOversizedEvidenceFailsBeforeReservationWithoutTruncation() async throws {
        let f = try RetrospectiveFixture(); defer { f.remove() }
        let store = try f.open(); defer { store.close() }
        let source = try store.retrospectiveSource(f.workflow.id)
        let record = WorkflowRetrospectiveRecord(capture: .init(workflowID: f.workflow.id, expectedRevision: 0), projectID: f.project.id,
            goal: f.workflow.goal, workflowState: f.workflow.state, capturedAt: Date(), sourceDigest: try source.digest,
            evidence: [try .init(id: "large", kind: .context, sourceIDs: ["large"], title: "큰 근거", value: String(repeating: "가", count: 12_000))], issues: [])
        _ = try store.saveRetrospective(record, source: source)
        let provider = RetrospectiveProviderFixture(), service = WorkflowRetrospectiveGenerator(store: store, provider: provider)
        await #expect(throws: WorkflowError.invalidValue) { try await service.generate(.init(record: record)) }
        #expect(try store.retrospectiveCalls().isEmpty)
        #expect(try store.retrospectives() == [record])
        #expect(await provider.count() == 0)
    }
    @Test(arguments: [WorkflowStoreFaultPoint.afterRecordWrite, .beforeCommit, .afterCommit])
    func retrospectiveResolutionFailurePreservesOriginalAndCanReconcile(point: WorkflowStoreFaultPoint) throws {
        let f = try RetrospectiveFixture(); defer { f.remove() }
        let initial = try f.open(), source = try initial.retrospectiveSource(f.workflow.id)
        let record = try initial.saveRetrospective(f.record(source), source: source)
        let call = try initial.reserveRetrospectiveCall(.init(request: .init(record: record), workflowID: f.workflow.id, projectID: f.project.id, startedAt: Date()))
        initial.close()
        let resolution = WorkflowRetrospectiveResolution(outcome: .failed, evidenceDigest: try record.digest, message: "종료 확인된 실패", draft: nil)
        let store = try WorkflowStore.open(storageDirectory: f.root, fault: { if $0 == point { throw WorkflowStoreError.storageBlocked } })
        #expect(throws: WorkflowStoreError.storageBlocked) { try store.resolveRetrospectiveCall(call, resolution: resolution) }
        store.close()
        let reopened = try WorkflowStore.open(storageDirectory: f.root); defer { reopened.close() }
        #expect(try reopened.retrospectiveCalls().first?.resolution == (point == .afterCommit ? resolution : nil))
        #expect(try reopened.resolveRetrospectiveCall(call, resolution: resolution).resolution == resolution)
        #expect(try reopened.loadWorkflow(f.workflow.id) == f.workflow)
    }
    @Test(arguments: ["payload", "missing-event", "missing-call"])
    func retrospectiveCallCorruptionBlocksReopen(kind: String) throws {
        let f = try RetrospectiveFixture(); defer { f.remove() }
        let store = try f.open(), source = try store.retrospectiveSource(f.workflow.id)
        let record = try store.saveRetrospective(f.record(source), source: source)
        _ = try store.reserveRetrospectiveCall(.init(request: .init(record: record), workflowID: f.workflow.id, projectID: f.project.id, startedAt: Date()))
        store.close()
        var db: OpaquePointer?
        try #require(sqlite3_open(f.root.appendingPathComponent("Workflows/v1/workflow.sqlite").path, &db) == SQLITE_OK)
        let sql = kind == "payload" ? "UPDATE metadata SET payload=x'00' WHERE key LIKE 'retrospectiveCall:%'" :
            kind == "missing-event" ? "DELETE FROM events WHERE source_event_id LIKE 'retrospectiveCall:%'" :
            "DELETE FROM metadata WHERE key LIKE 'retrospectiveCall:%'"
        let code = sqlite3_exec(db, sql, nil, nil, nil); sqlite3_close(db)
        try #require(code == SQLITE_OK)
        #expect(throws: WorkflowStoreError.corrupt) { try WorkflowStore.open(storageDirectory: f.root) }
    }
    @Test func retrospectiveWorkspaceGeneratesAndReopensWithRegisteredSyntheticProvider() async throws {
        let f = try await PlanningWorkspaceFixture.make(); defer { f.git.remove() }
        try await f.grant {
            let workspace = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.storage, syntheticConfiguration: f.config))
            let id = try await workspace.createWorkflow(projectID: f.project.id, goal: "회고 화면의 합성 초안")
            let original = try #require(try await workspace.snapshot(observing: false).workflows.first { $0.id == id })
            let record = try await workspace.captureRetrospective(.init(workflowID: id, expectedRevision: original.revision))
            let request = try WorkflowRetrospectiveDraftRequest(record: record)
            let call = try await workspace.generateRetrospective(request)
            #expect(call.resolution?.outcome == .completed)
            #expect(try await workspace.retrospectiveCalls() == [call])
            #expect(try await workspace.inspect(id).usage?.retrospectiveCalls.count == 1)
            #expect(try await workspace.snapshot(observing: false).workflows == [original])
            await workspace.close()
            let reopened = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.storage, syntheticConfiguration: f.config))
            #expect(try await reopened.generateRetrospective(request) == call)
            #expect(try await reopened.retrospectiveCalls() == [call])
            #expect(try await reopened.inspect(id).usage?.providers.first { $0.provider == .codex }?.inputTokens == 120)
            await reopened.close()
        }
    }
    @Test func workflowRetrospectiveFailureRetriesOnlySummary() async throws {
        let f = try RetrospectiveFixture(); defer { f.remove() }
        let store = try f.open(); defer { store.close() }
        let source = try store.retrospectiveSource(f.workflow.id), record = try store.saveRetrospective(f.record(source), source: source)
        let provider = RetrospectiveProviderFixture(failFirst: true)
        let service = WorkflowRetrospectiveGenerator(store: store, provider: provider)
        let request = try WorkflowRetrospectiveDraftRequest(record: record)
        let failed = try await service.generate(request)
        #expect(failed.resolution?.outcome == .failed)
        #expect(try await service.generate(request) == failed)
        let retry = try WorkflowRetrospectiveDraftRequest(record: record, retryOf: failed.id)
        let completed = try await service.generate(retry)
        #expect(completed.resolution?.draft?.observations.count == 1)
        #expect(await provider.count() == 2)
        #expect(try store.loadWorkflow(f.workflow.id) == f.workflow)
        #expect(try store.commands(workflowID: f.workflow.id).isEmpty)
        #expect(try store.retrospectives() == [record])
        await #expect(throws: WorkflowError.conflict) { try await service.generate(.init(record: record, retryOf: failed.id)) }
        #expect(try store.retrospectiveCalls().count == 2)
    }
    @Test func retrospectiveUnknownNeverReplaysAndCanRecoverOriginalCompletion() async throws {
        let f = try RetrospectiveFixture(); defer { f.remove() }
        let store = try f.open(); defer { store.close() }
        let source = try store.retrospectiveSource(f.workflow.id), record = try store.saveRetrospective(f.record(source), source: source)
        let provider = RetrospectiveProviderFixture(unknown: true), service = WorkflowRetrospectiveGenerator(store: store, provider: provider)
        let request = try WorkflowRetrospectiveDraftRequest(record: record)
        let call = try await service.generate(request)
        #expect(call.resolution == nil)
        #expect(try await service.generate(request) == call)
        await #expect(throws: WorkflowError.conflict) { try await service.generate(.init(record: record, retryOf: call.id)) }
        #expect(await provider.count() == 1)
        await provider.complete()
        let recovered = try await service.refresh(call.id)
        #expect(recovered.resolution?.outcome == .completed)
        #expect(await provider.count() == 1)
    }
    @Test(arguments: [WorkflowStoreFaultPoint.afterRecordWrite, .beforeCommit, .afterCommit])
    func retrospectiveCallReservationAndResolutionAreAtomic(point: WorkflowStoreFaultPoint) throws {
        let f = try RetrospectiveFixture(); defer { f.remove() }
        let initial = try f.open(), source = try initial.retrospectiveSource(f.workflow.id)
        let record = try initial.saveRetrospective(f.record(source), source: source)
        initial.close()
        let store = try WorkflowStore.open(storageDirectory: f.root, fault: { if $0 == point { throw WorkflowStoreError.storageBlocked } })
        let call = WorkflowRetrospectiveCall(request: try .init(record: record), workflowID: f.workflow.id, projectID: f.project.id, startedAt: Date())
        #expect(throws: WorkflowStoreError.storageBlocked) { try store.reserveRetrospectiveCall(call) }
        store.close()
        let reopened = try WorkflowStore.open(storageDirectory: f.root); defer { reopened.close() }
        #expect(try reopened.retrospectiveCalls().count == (point == .afterCommit ? 1 : 0))
        #expect(try reopened.reserveRetrospectiveCall(call) == call)
        #expect(try reopened.retrospectiveCalls().count == 1)
    }
}

actor RetrospectiveProviderFixture: WorkflowRetrospectiveProvider {
    private var calls = 0
    private let failFirst: Bool
    private var unknown: Bool
    init(failFirst: Bool = false, unknown: Bool = false) { self.failFirst = failFirst; self.unknown = unknown }
    func count() -> Int { calls }
    func complete() { unknown = false }
    func run(_ invocation: WorkflowRetrospectiveInvocation) async throws { calls += 1 }
    func observe(_ invocation: WorkflowRetrospectiveInvocation) async throws -> WorkflowRetrospectiveObservationResult {
        if unknown { return .init(status: .unknown, draft: nil, evidenceDigest: invocation.call.request.recordDigest, message: "미확인") }
        if failFirst && calls == 1 { return .init(status: .failed, draft: nil, evidenceDigest: invocation.call.request.recordDigest, message: "실패") }
        let item = invocation.record.evidence[0]
        let draft = WorkflowRetrospectiveDraft(requestID: invocation.call.id, recordDigest: invocation.call.request.recordDigest,
            observations: [.init(id: "o1", text: "수집한 작업 상태를 관찰했다.", citations: [.init(evidenceID: item.id, digest: item.digest, quote: String(item.body.prefix(20)))])],
            hypotheses: [], limitations: ["합성 응답"])
        return .init(status: .completed, draft: draft, evidenceDigest: invocation.call.request.recordDigest, message: "완료")
    }
    func retrospectiveUsage(_ invocation: WorkflowRetrospectiveInvocation) async throws -> WorkflowUsageReport? { nil }
    func close() async { }
}
