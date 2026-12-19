import CSQLite
import Foundation
import PlocCore
import Testing
@testable import PlocRuntime

struct WorkflowCommonHumanMeasurementStoreTests {
    @Test func commonTimerRequiresAnAlreadyStartedRegisteredBlock() throws {
        let f = try HumanMeasurementFixture(); defer { f.remove() }
        let store = try f.open(); defer { store.close() }
        let manifest = studyManifest(f)
        _ = try store.registerMeasurementStudy(manifest)
        let original = WorkflowHumanCommand(workflowID: f.first.id, expectedRevision: 0,
            action: .start(intervalID: UUID(), kind: .work))
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(original)) as? [String: Any])
        json["commonBlock"] = ["studyID": manifest.id.uuidString, "blockID": manifest.blocks[0].id.uuidString]
        let command = try JSONDecoder().decode(WorkflowHumanCommand.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(throws: WorkflowError.invalidReference) { try store.recordHumanMeasurement(command) }
        #expect(try store.humanMeasurements().entries.isEmpty)
    }

    @Test func commonTimerRejectsForeignScopeAndCorrectionBeforeBlockStart() throws {
        let f = try HumanMeasurementFixture(); defer { f.remove() }
        let store = try f.open(); defer { store.close() }
        let manifest = studyManifest(f), block = manifest.blocks[0].id
        _ = try store.registerMeasurementStudy(manifest)
        #expect(try store.humanMeasurement(f.first.id).commonBlock == nil)
        let study = try store.startMeasurementBlock(studyID: manifest.id, blockID: block, requestID: UUID(), expectedRevision: 0)
        let scope = WorkflowHumanCommonBlock(studyID: manifest.id, blockID: block)
        #expect(try store.humanMeasurement(f.first.id).commonBlock == scope)
        for invalid in [WorkflowHumanCommonBlock(studyID: UUID(), blockID: block),
                        .init(studyID: manifest.id, blockID: manifest.blocks[1].id)] {
            #expect(throws: WorkflowError.invalidReference) {
                try store.recordHumanMeasurement(.init(workflowID: f.first.id, expectedRevision: 0,
                    action: .start(intervalID: UUID(), kind: .work), commonBlock: invalid))
            }
        }
        #expect(throws: WorkflowError.invalidReference) {
            try store.recordHumanMeasurement(.init(workflowID: f.second.id, expectedRevision: 0,
                action: .start(intervalID: UUID(), kind: .work), commonBlock: scope))
        }
        let id = UUID(), command = WorkflowHumanCommand(workflowID: f.first.id, expectedRevision: 0,
            action: .start(intervalID: id, kind: .work), commonBlock: scope)
        let saved = try store.recordHumanMeasurement(command)
        #expect(try store.recordHumanMeasurement(command) == saved)
        _ = try store.recordHumanMeasurement(.init(workflowID: f.first.id, expectedRevision: 1, action: .stop(intervalID: id)))
        let before = try #require(study.startedAt(blockID: block)).addingTimeInterval(-1)
        #expect(throws: WorkflowError.invalidReference) {
            try store.recordHumanMeasurement(.init(workflowID: f.first.id, expectedRevision: 2,
                action: .correct(intervalID: id, start: before, end: before, reason: "등록 전 시간")))
        }
        #expect(try store.humanMeasurements().revision == 2)
        #expect(try store.loadWorkflow(f.first.id) == f.first)
        #expect(try store.commands(workflowID: f.first.id).isEmpty)
    }

    @Test func commonTimeProjectsOnceAndDividesByAllPreregisteredAssignments() async throws {
        let f = try WorkflowSchedulingFixture(); defer { f.remove() }
        let setup = try studyExecutionSetup(f), first = setup.workflows[0].id
        let scope = WorkflowHumanCommonBlock(studyID: setup.manifest.id, blockID: setup.manifest.blocks[0].id), id = UUID()
        _ = try f.store.recordHumanMeasurement(.init(workflowID: first, expectedRevision: 0,
            action: .start(intervalID: id, kind: .work), commonBlock: scope))
        let ledger = try f.store.recordHumanMeasurement(.init(workflowID: first, expectedRevision: 1, action: .stop(intervalID: id)))
        let minutes = try #require(try ledger.projection().commonMinutes(for: scope))
        let source = try f.store.measurementStudySource(first)
        let data = try await WorkflowStudyMeasurement(store: f.store).dataset(studyID: setup.manifest.id,
            measurement: .init(store: f.store, reader: StudyUsageReader()), terminationEvidence: { _ in throw WorkflowError.invalidTransition })
        #expect(data.blocks[0].commonHumanMinutes == minutes && data.blocks[0].humanCoverage == .partial)
        #expect(data.blocks[1].commonHumanMinutes == nil && data.blocks[1].humanCoverage == .unknown)
        #expect(data.observations.allSatisfy { $0.humanMinutes == nil && $0.humanCoverage == .unknown && !$0.isSettled })
        let report = try WorkflowComparison.calculate(data)
        #expect(report.trials.filter { $0.blockID == scope.blockID }.map(\.allocatedCommonMinutes) == [minutes / 2, minutes / 2])
        #expect(report.conditions.first { $0.condition == .workflow }?.observedHumanMinutes == minutes)
        #expect(report.humanReductionPercent == nil)
        #expect(try f.store.measurementStudySource(first) == source)
        let package = try WorkflowMeasurementExport.make(data)
        _ = try WorkflowMeasurementExport.verify(package)
        let text = package.files.values.map { String(decoding: $0, as: UTF8.self) }.joined()
        #expect(!text.contains(scope.blockID.uuidString) && !text.contains(scope.studyID.uuidString) && !text.contains(id.uuidString))
    }

    @Test func commonWorkspaceReopenNeedsCorrectionAndKeepsZeroDistinctFromMissing() async throws {
        let f = try HumanMeasurementFixture(); defer { f.remove() }
        let store = try f.open(), manifest = studyManifest(f)
        _ = try store.registerMeasurementStudy(manifest)
        _ = try store.startMeasurementBlock(studyID: manifest.id, blockID: manifest.blocks[0].id, requestID: UUID(), expectedRevision: 0)
        store.close()
        let workspace = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.root))
        let scope = try #require(try await workspace.humanMeasurement(f.first.id).commonBlock), id = UUID()
        let original = try await workspace.recordHumanMeasurement(.init(workflowID: f.first.id, expectedRevision: 0,
            action: .start(intervalID: id, kind: .work), commonBlock: scope))
        let start = try #require(try original.ledger.projection().active?.start.utc)
        await workspace.close()
        let reopened = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.root))
        let stopped = try await reopened.recordHumanMeasurement(.init(workflowID: f.first.id, expectedRevision: 1, action: .stop(intervalID: id)))
        #expect(try stopped.ledger.projection().commonMinutes(for: scope) == nil)
        let corrected = try await reopened.recordHumanMeasurement(.init(workflowID: f.first.id, expectedRevision: 2,
            action: .correct(intervalID: id, start: start, end: start, reason: "합성 보정 비공개 메모")))
        #expect(corrected.ledger.entries.first == original.ledger.entries.first)
        let data = try await reopened.measurementDataset(studyID: manifest.id)
        #expect(data.blocks[0].commonHumanMinutes == 0 && data.blocks[0].humanCoverage == .partial)
        #expect(data.blocks[1].commonHumanMinutes == nil)
        #expect(data.observations.allSatisfy { $0.humanMinutes == nil })
        let package = try WorkflowMeasurementExport.make(data)
        #expect(!package.files.values.contains { String(decoding: $0, as: UTF8.self).contains("합성 보정 비공개 메모") })
        #expect(try await reopened.snapshot(observing: false).commands.isEmpty)
        await reopened.close()
    }

    @Test(arguments: [WorkflowStoreFaultPoint.afterRecordWrite, .beforeCommit, .afterCommit])
    func commonTimerSaveAndEventAreAtomicAndRetryDoesNotDoubleCount(point: WorkflowStoreFaultPoint) throws {
        let f = try HumanMeasurementFixture(); defer { f.remove() }
        let setup = try f.open(), manifest = studyManifest(f)
        _ = try setup.registerMeasurementStudy(manifest)
        _ = try setup.startMeasurementBlock(studyID: manifest.id, blockID: manifest.blocks[0].id, requestID: UUID(), expectedRevision: 0)
        setup.close()
        let command = WorkflowHumanCommand(workflowID: f.first.id, expectedRevision: 0,
            action: .start(intervalID: UUID(), kind: .work), commonBlock: .init(studyID: manifest.id, blockID: manifest.blocks[0].id))
        let store = try WorkflowStore.open(storageDirectory: f.root, fault: { if $0 == point { throw WorkflowStoreError.storageBlocked } })
        #expect(throws: WorkflowStoreError.storageBlocked) { try store.recordHumanMeasurement(command) }
        store.close()
        let reopened = try WorkflowStore.open(storageDirectory: f.root); defer { reopened.close() }
        #expect(try reopened.humanMeasurements().revision == (point == .afterCommit ? 1 : 0))
        let saved = try reopened.recordHumanMeasurement(command)
        #expect(saved.revision == 1 && saved.entries[0].command == command)
        #expect(try reopened.events(workflowID: f.first.id).filter { $0.kind == .humanMeasurementRecorded }.count == 1)
    }

    @Test func commonAndP7ConcurrentStartsHaveOneWinner() async throws {
        let f = try WorkflowSchedulingFixture(); defer { f.remove() }
        let setup = try studyExecutionSetup(f)
        let commands = [WorkflowHumanCommand(workflowID: setup.workflows[0].id, expectedRevision: 0,
            action: .start(intervalID: UUID(), kind: .work), commonBlock: .init(studyID: setup.manifest.id, blockID: setup.manifest.blocks[0].id)),
            WorkflowHumanCommand(workflowID: setup.workflows[1].id, expectedRevision: 0, action: .start(intervalID: UUID(), kind: .work))]
        let winners = await withTaskGroup(of: Int.self) { group in
            for command in commands { group.addTask {
                do { _ = try f.store.recordHumanMeasurement(command); return 1 } catch { return 0 }
            } }
            var result = 0; for await value in group { result += value }; return result
        }
        #expect(winners == 1)
        #expect(try f.store.humanMeasurements().revision == 1)
    }

    @Test(arguments: ["missing-scope", "foreign-block"])
    func commonScopeDamageCannotSilentlyBecomeExclusiveTime(mode: String) throws {
        let f = try HumanMeasurementFixture(); defer { f.remove() }
        let store = try f.open(), manifest = studyManifest(f)
        _ = try store.registerMeasurementStudy(manifest)
        _ = try store.startMeasurementBlock(studyID: manifest.id, blockID: manifest.blocks[0].id, requestID: UUID(), expectedRevision: 0)
        _ = try store.recordHumanMeasurement(.init(workflowID: f.first.id, expectedRevision: 0,
            action: .start(intervalID: UUID(), kind: .work), commonBlock: .init(studyID: manifest.id, blockID: manifest.blocks[0].id)))
        store.close()
        var db: OpaquePointer?
        try #require(sqlite3_open(f.root.appendingPathComponent("Workflows/v1/workflow.sqlite").path, &db) == SQLITE_OK)
        let expression = mode == "missing-scope" ? "json_remove(payload, '$.command.commonBlock')" :
            "json_set(payload, '$.command.commonBlock.blockID', '\(UUID().uuidString)')"
        let result = sqlite3_exec(db, "UPDATE metadata SET payload=CAST(\(expression) AS BLOB) WHERE key='humanMeasurement:00000000'", nil, nil, nil)
        sqlite3_close(db)
        try #require(result == SQLITE_OK)
        #expect(throws: WorkflowStoreError.corrupt) { try WorkflowStore.open(storageDirectory: f.root) }
    }

    @Test func commonCleanupAfterDeadlineRemainsCostWithoutChangingOutcome() async throws {
        let f = try HumanMeasurementFixture(); defer { f.remove() }
        let store = try f.open(); defer { store.close() }
        let original = studyManifest(f)
        let manifest = WorkflowStudyManifest(protocolVersion: original.protocolVersion, protocolText: original.protocolText,
            assignmentSeed: original.assignmentSeed, appVersion: original.appVersion,
            blocks: original.blocks.map { .init(id: $0.id, pairID: $0.pairID, condition: $0.condition, durationSeconds: 0.000001) },
            assignments: original.assignments)
        _ = try store.registerMeasurementStudy(manifest)
        let started = try store.startMeasurementBlock(studyID: manifest.id, blockID: manifest.blocks[0].id, requestID: UUID(), expectedRevision: 0)
        let deadline = try #require(started.startedAt(blockID: manifest.blocks[0].id)).addingTimeInterval(0.000001)
        try #require(Date() > deadline)
        let id = UUID(), scope = WorkflowHumanCommonBlock(studyID: manifest.id, blockID: manifest.blocks[0].id)
        _ = try store.recordHumanMeasurement(.init(workflowID: f.first.id, expectedRevision: 0,
            action: .start(intervalID: id, kind: .work), commonBlock: scope))
        _ = try store.recordHumanMeasurement(.init(workflowID: f.first.id, expectedRevision: 1, action: .stop(intervalID: id)))
        let data = try await WorkflowStudyMeasurement(store: store).dataset(studyID: manifest.id,
            measurement: .init(store: store, reader: StudyUsageReader()), terminationEvidence: { _ in throw WorkflowError.invalidTransition })
        #expect(try #require(data.blocks[0].commonHumanMinutes) > 0)
        #expect(data.observations.allSatisfy { $0.outcome == .unknown && !$0.isSettled })
        #expect(try store.loadWorkflow(f.first.id) == f.first)
        #expect(try store.measurementStudies() == [started])
    }

    @Test func commonLedgerChangeDuringUsageReadRejectsMixedDataset() async throws {
        let f = try WorkflowSchedulingFixture(); defer { f.remove() }
        let setup = try studyExecutionSetup(f), workflow = setup.workflows[0]
        let coordinator = try WorkflowCoordinator(store: f.store, driver: WorkflowSyntheticDriver())
        try f.store.transitionWorkflow(workflow.id, to: .planning, expectedRevision: 0)
        try f.store.transitionWorkflow(workflow.id, to: .awaitingPlanApproval, expectedRevision: 1)
        try await coordinator.activateSynthetic(workflow.id, planID: workflow.plans[0].id, expectedRevision: 2, now: Date())
        _ = try await coordinator.dispatchReady(now: Date())
        let command = WorkflowHumanCommand(workflowID: workflow.id, expectedRevision: 0,
            action: .start(intervalID: UUID(), kind: .work),
            commonBlock: .init(studyID: setup.manifest.id, blockID: setup.manifest.blocks[0].id))
        let reader = StudyUsageReader(onRead: { _ in _ = try f.store.recordHumanMeasurement(command) })
        await #expect(throws: WorkflowError.conflict) {
            try await WorkflowStudyMeasurement(store: f.store).dataset(studyID: setup.manifest.id,
                measurement: .init(store: f.store, reader: reader), terminationEvidence: { _ in throw WorkflowError.invalidTransition })
        }
    }
}
