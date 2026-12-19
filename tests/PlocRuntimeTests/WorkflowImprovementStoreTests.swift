import CSQLite
import Foundation
import PlocCore
import Testing
@testable import PlocRuntime

struct WorkflowImprovementStoreTests {
    @Test func improvementDecisionsPersistOnceWithoutChangingOriginalWork() throws {
        let f = try RetrospectiveFixture(); defer { f.remove() }
        let store = try f.open()
        let source = try store.retrospectiveSource(f.workflow.id), record = try f.record(source)
        _ = try store.saveRetrospective(record, source: source)
        let proposal = try improvementProposal(record)
        let command = WorkflowImprovementCommand(projectID: f.project.id, expectedRevision: 0, action: .propose(proposal))
        let saved = try store.recordImprovement(command)
        #expect(try store.recordImprovement(command) == saved)
        let hold = WorkflowImprovementCommand(projectID: f.project.id, expectedRevision: 1, action: .decide(proposal.id, .deferred))
        _ = try store.recordImprovement(hold)
        #expect(try store.improvementHistory(f.project.id).applied.isEmpty)
        let apply = WorkflowImprovementCommand(projectID: f.project.id, expectedRevision: 2, action: .decide(proposal.id, .applied))
        let receipt = try store.recordImprovement(apply)
        #expect(try store.recordImprovement(apply) == receipt)
        #expect(throws: WorkflowError.conflict) { try store.recordImprovement(.init(projectID: f.project.id, expectedRevision: 2, action: .decide(proposal.id, .excluded))) }
        #expect(try store.loadWorkflow(f.workflow.id) == source.workflow)
        #expect(try store.retrospectives() == [record])
        store.close()
        let restored = try WorkflowStore.open(storageDirectory: f.root); defer { restored.close() }
        let history = try restored.improvementHistory(f.project.id)
        #expect(history.revision == 3 && history.applied == [proposal])
        #expect(try restored.recordImprovement(apply) == receipt)
        #expect(try restored.loadWorkflow(f.workflow.id) == f.workflow)
    }
    @Test(arguments: [WorkflowStoreFaultPoint.afterRecordWrite, .beforeCommit, .afterCommit])
    func improvementFaultRequiresReadOnlyReceiptRecovery(checkpoint: WorkflowStoreFaultPoint) throws {
        let f = try RetrospectiveFixture(); defer { f.remove() }
        let seed = try f.open(), source = try seed.retrospectiveSource(f.workflow.id), record = try f.record(source)
        _ = try seed.saveRetrospective(record, source: source); seed.close()
        let command = try WorkflowImprovementCommand(projectID: f.project.id, expectedRevision: 0, action: .propose(improvementProposal(record)))
        let store = try WorkflowStore.open(storageDirectory: f.root, fault: { if $0 == checkpoint { throw WorkflowStoreError.storageBlocked } })
        #expect(throws: (any Error).self) { try store.recordImprovement(command) }; store.close()
        let restored = try WorkflowStore.open(storageDirectory: f.root); defer { restored.close() }
        #expect(try restored.improvementHistory(f.project.id).entries.count == (checkpoint == .afterCommit ? 1 : 0))
        #expect(try restored.loadWorkflow(f.workflow.id) == f.workflow)
    }
    @Test func improvementConcurrentCommandsUseOneRevision() async throws {
        let f = try RetrospectiveFixture(); defer { f.remove() }
        let store = try f.open(); defer { store.close() }
        let source = try store.retrospectiveSource(f.workflow.id), record = try f.record(source)
        _ = try store.saveRetrospective(record, source: source)
        let first = try WorkflowImprovementCommand(projectID: f.project.id, expectedRevision: 0, action: .propose(improvementProposal(record)))
        let second = try WorkflowImprovementCommand(projectID: f.project.id, expectedRevision: 0, action: .propose(improvementProposal(record)))
        let results = await withTaskGroup(of: Bool.self) { group in
            for command in [first, second] { group.addTask { (try? store.recordImprovement(command)) != nil } }
            var results: [Bool] = []
            for await result in group { results.append(result) }; return results
        }
        #expect(results.filter { $0 }.count == 1)
        #expect(try store.improvementHistory(f.project.id).revision == 1)
    }
    @Test func improvementRejectsForeignOrTamperedEvidenceAndCorruptLedger() throws {
        let f = try RetrospectiveFixture(); defer { f.remove() }
        let store = try f.open(), source = try store.retrospectiveSource(f.workflow.id), record = try f.record(source)
        _ = try store.saveRetrospective(record, source: source)
        let proposal = try improvementProposal(record)
        #expect(throws: (any Error).self) { try store.recordImprovement(.init(projectID: UUID(), expectedRevision: 0, action: .propose(proposal))) }
        var json = try #require(JSONSerialization.jsonObject(with: WorkflowDigest.encode(proposal)) as? [String: Any])
        json["evidenceDigest"] = String(repeating: "0", count: 64)
        let tampered = try JSONDecoder().decode(WorkflowImprovementProposal.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(throws: WorkflowError.invalidReference) { try store.recordImprovement(.init(projectID: f.project.id, expectedRevision: 0, action: .propose(tampered))) }

        _ = try store.recordImprovement(.init(projectID: f.project.id, expectedRevision: 0, action: .propose(proposal)))
        let database = store.directory.appendingPathComponent("workflow.sqlite"); store.close()
        var db: OpaquePointer?
        #expect(sqlite3_open(database.path, &db) == SQLITE_OK)
        #expect(sqlite3_exec(db, "UPDATE metadata SET payload='{}' WHERE key LIKE 'improvement:%'", nil, nil, nil) == SQLITE_OK)
        sqlite3_close(db)
        #expect(throws: (any Error).self) { try WorkflowStore.open(storageDirectory: f.root) }
    }
}

func improvementProposal(_ record: WorkflowRetrospectiveRecord) throws -> WorkflowImprovementProposal {
    let evidence = try #require(record.evidence.first)
    return try .init(record: record, evidenceID: evidence.id, text: "검증 실패 시 실행 근거를 먼저 대조한다.", reason: "수집한 결과를 다음 작업에서 확인")
}
