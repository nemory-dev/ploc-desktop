import Foundation
import PlocCore
import Testing
@testable import PlocRuntime
@testable import PlocDesktop

@MainActor struct WorkflowMetricsViewTests {
    @Test func metricsEmptyWorkspaceNeverCreatesExampleDataOrCommands() async throws {
        let f = try MetricsUIFixture(); defer { f.remove() }
        let workspace = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.root))
        let model = WorkflowMetricsModel(engine: workspace)
        await model.loadUsage(); await model.loadStudies()
        #expect(model.usageLoaded && model.studiesLoaded)
        #expect(model.rows.isEmpty && model.studies.isEmpty)
        #expect(model.comparison == nil && !model.canExport)
        #expect(try await workspace.snapshot(observing: false).commands.isEmpty)
        await workspace.close()
    }

    @Test func metricsUsagePreservesZeroMissingFailuresAndDateUnknowns() async throws {
        let f = try MetricsUIFixture(); defer { f.remove() }
        let manifest = try f.registerStudy(), first = manifest.assignments[0], second = manifest.assignments[1]
        let store = try WorkflowStore.open(storageDirectory: f.root)
        let interval = UUID()
        _ = try store.recordHumanMeasurement(.init(workflowID: first.workflowID, expectedRevision: 0, action: .start(intervalID: interval, kind: .work)))
        _ = try store.recordHumanMeasurement(.init(workflowID: first.workflowID, expectedRevision: 1, action: .stop(intervalID: interval)))
        let date = Date()
        _ = try store.recordHumanMeasurement(.init(workflowID: first.workflowID, expectedRevision: 2, action: .correct(intervalID: interval, start: date, end: date, reason: "명시 0 보정")))
        store.close()
        let workspace = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.root))
        let engine = MetricsControlledEngine(workspace: workspace)
        await engine.failUsage(second.workflowID)
        let model = WorkflowMetricsModel(engine: engine)
        await model.loadUsage()
        #expect(model.usageLoaded && model.rows.count == 2)
        #expect(model.rows.first { $0.id == first.workflowID }?.workMinutes == 0)
        let missing = try #require(model.rows.first { $0.id == second.workflowID })
        #expect(missing.workMinutes == nil && missing.usage == nil && !missing.issues.isEmpty)
        model.since = Date().addingTimeInterval(60)
        #expect(model.filteredRows.map(\.id) == [second.workflowID])
        model.until = Date()
        #expect(model.filteredRows.isEmpty)
        model.until = nil; model.includesUndated = false
        #expect(model.filteredRows.isEmpty)
        model.since = nil; model.projectID = first.projectID
        #expect(model.filteredRows.map(\.id) == [first.workflowID])
        #expect(WorkflowMetricsText.number(nil) == "미확인")
        #expect(WorkflowMetricsText.sum([nil, 0]) == 0)
        #expect(WorkflowMetricsText.sum([nil]) == nil)
        #expect(WorkflowMetricsText.tokenSum([Int64.max, 1]) == nil)
        await workspace.close()
    }

    @Test func metricsUsageRejectsEarlierHumanRecordChangingDuringLaterRow() async throws {
        let f = try MetricsUIFixture(); defer { f.remove() }
        _ = try f.registerStudy()
        let workspace = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.root))
        let workflows = try await workspace.snapshot(observing: false).workflows
        let engine = MetricsControlledEngine(workspace: workspace), model = WorkflowMetricsModel(engine: engine)
        await engine.changeEarlierHuman(whenReading: workflows[1].id, affected: workflows[0].id)
        await model.loadUsage()
        #expect(!model.usageLoaded && model.rows.isEmpty && model.usageError != nil)
        await workspace.close()
    }

    @Test func metricsExportRejectsChangedSourceAndSelectionWithoutWriting() async throws {
        let f = try MetricsUIFixture(); defer { f.remove() }
        let manifest = try f.registerStudy()
        let workspace = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.root))
        let engine = MetricsControlledEngine(workspace: workspace), model = WorkflowMetricsModel(engine: engine)
        await model.loadStudies(); await model.selectStudy(manifest.id)
        try #require(model.canExport)
        await engine.changeDataset()
        let destination = f.root.appendingPathComponent("must-not-exist")
        await model.exportSelected(toNewDirectory: destination)
        #expect(!FileManager.default.fileExists(atPath: destination.path))
        #expect(model.error != nil && !model.canExport)
        await model.selectStudy(manifest.id)
        try #require(model.canExport)
        await engine.holdDataset()
        let export = Task { await model.exportSelected(toNewDirectory: destination) }
        await engine.waitUntilHeld()
        await model.selectStudy(nil)
        await engine.releaseDataset(); await export.value
        #expect(!FileManager.default.fileExists(atPath: destination.path))
        #expect(model.exportedURL == nil && model.comparison == nil)
        await workspace.close()
    }

    @Test func metricsExportRejectsStudyRevisionChangeWithSameNumericDataset() async throws {
        let f = try MetricsUIFixture(); defer { f.remove() }
        let manifest = try f.registerStudy()
        let workspace = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.root))
        let model = WorkflowMetricsModel(engine: workspace)
        await model.loadStudies(); await model.selectStudy(manifest.id)
        let shown = try #require(model.dataset)
        _ = try await workspace.startMeasurementBlock(studyID: manifest.id, blockID: manifest.blocks[0].id,
            requestID: UUID(), expectedRevision: 0)
        #expect(try await workspace.measurementDataset(studyID: manifest.id) == shown)
        let destination = f.root.appendingPathComponent("changed-study")
        await model.exportSelected(toNewDirectory: destination)
        #expect(model.error != nil && !model.canExport)
        #expect(!FileManager.default.fileExists(atPath: destination.path))
        await workspace.close()
    }

    @Test func metricsIgnoresLateSelectionAndCancelledRead() async throws {
        let f = try MetricsUIFixture(); defer { f.remove() }
        let manifest = try f.registerStudy()
        let workspace = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.root))
        let engine = MetricsControlledEngine(workspace: workspace), model = WorkflowMetricsModel(engine: engine)
        await model.loadStudies(); await engine.holdDataset()
        let reading = Task { await model.selectStudy(manifest.id) }
        await engine.waitUntilHeld(); await model.selectStudy(nil)
        await engine.releaseDataset(); await reading.value
        #expect(model.selectedID == nil && model.comparison == nil && !model.loadingComparison)
        await engine.holdDataset()
        let cancelled = Task { await model.selectStudy(manifest.id) }
        await engine.waitUntilHeld(); cancelled.cancel()
        await engine.releaseDataset(); await cancelled.value
        #expect(model.comparison == nil && !model.canExport && !model.loadingComparison)
        await workspace.close()
    }

    @Test func metricsStudyFailureClearsStaleExportAndForeignDatasetIsRejected() async throws {
        let f = try MetricsUIFixture(); defer { f.remove() }
        let manifest = try f.registerStudy()
        let workspace = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.root))
        let engine = MetricsControlledEngine(workspace: workspace), model = WorkflowMetricsModel(engine: engine)
        await model.loadStudies(); await model.selectStudy(manifest.id)
        try #require(model.canExport)
        await engine.failStudies()
        await model.loadStudies()
        #expect(!model.studiesLoaded && model.studiesError != nil && !model.canExport)
        await engine.restoreStudies(); await model.loadStudies(); await engine.foreignDataset()
        await model.selectStudy(manifest.id)
        #expect(model.error != nil && model.comparison == nil)
        await workspace.close()
    }

    @Test func metricsAppSelectionReturnsToWorkWithoutSubmitting() async throws {
        let f = try MetricsUIFixture(); defer { f.remove() }
        let manifest = try f.registerStudy()
        let workspace = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.root))
        let app = WorkflowAppModel(engine: workspace, interval: .seconds(60))
        await app.open()
        #expect(app.metricsEngine != nil)
        app.showsMetrics = true
        app.select(manifest.assignments[0].workflowID)
        #expect(!app.showsMetrics && !app.showsInbox && !app.showsRetrospectives)
        #expect(try await workspace.snapshot(observing: false).commands.isEmpty)
        #expect(await app.prepareToQuit())
    }

    @Test func metricsStudyKeepsAssignedUnknownsAndExportsOnlyShownPublicDataset() async throws {
        let f = try MetricsUIFixture(); defer { f.remove() }
        let manifest = try f.registerStudy()
        let workspace = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.root))
        let model = WorkflowMetricsModel(engine: workspace)
        await model.loadStudies(); await model.selectStudy(manifest.id)
        #expect(model.comparison?.conditions.map(\.assigned) == [1, 1])
        #expect(model.comparison?.conditions.map(\.unknown) == [1, 1])
        #expect(model.comparison?.humanReductionPercent == nil)
        #expect(model.comparison?.providerComparisons.allSatisfy { $0.reductionPercent == nil } == true)
        #expect(model.audits.count == 2 && model.canExport)
        model.projectID = manifest.assignments[0].projectID
        model.since = Date().addingTimeInterval(60)
        #expect(model.comparison?.trials.count == 2)
        let destination = f.root.appendingPathComponent("public-measurement")
        await model.exportSelected(toNewDirectory: destination)
        #expect(model.exportedURL == destination && model.error == nil)
        var files: [String: Data] = [:]
        for file in try FileManager.default.contentsOfDirectory(at: destination, includingPropertiesForKeys: nil) {
            files[file.lastPathComponent] = try Data(contentsOf: file)
        }
        let exported = try WorkflowMeasurementExport.verify(.init(files: files))
        #expect(exported.assignments.count == 2 && exported.studyID != manifest.id)
        let text = files.values.map { String(decoding: $0, as: UTF8.self) }.joined()
        #expect(!text.contains(manifest.protocolText) && !text.contains(manifest.assignments[0].baseOID))
        #expect(!text.contains(manifest.assignments[0].workflowID.uuidString))
        await model.exportSelected(toNewDirectory: destination)
        #expect(model.exportedURL == nil && model.error != nil)
        #expect(try await workspace.snapshot(observing: false).commands.isEmpty)
        await workspace.close()
    }
}

private struct MetricsUIFixture {
    let root: URL
    init() throws {
        root = URL(fileURLWithPath: RuntimePath.canonical(FileManager.default.temporaryDirectory.appendingPathComponent("metrics-ui-\(UUID())")))
        try WorkflowStore.open(storageDirectory: root).close()
    }
    func registerStudy() throws -> WorkflowStudyManifest {
        let store = try WorkflowStore.open(storageDirectory: root); defer { store.close() }
        let pair = UUID(), a = WorkflowStudyBlock(pairID: pair, condition: .manual, durationSeconds: 1200)
        let b = WorkflowStudyBlock(pairID: pair, condition: .workflow, durationSeconds: 1200)
        var assignments: [WorkflowStudyAssignment] = []
        for block in [a, b] {
            let project = WorkflowProject(repositoryIdentity: "metrics-synthetic-\(block.id)", targetRef: "refs/heads/main", isSynthetic: true)
            let workflow = WorkflowRecord(projectID: project.id, goal: "비공개 합성 작업")
            try store.saveProject(project); try store.createWorkflow(workflow)
            assignments.append(.init(blockID: block.id, workflowID: workflow.id, projectID: project.id,
                baseOID: String(repeating: "a", count: 40), requirements: ["고정 평가 조건"], rubricVersion: 1,
                checks: [.init(validationID: "check", commandDigest: WorkflowDigest.hash(Data("check".utf8)), fixedFiles: [:])]))
        }
        let manifest = WorkflowStudyManifest(protocolVersion: 1, protocolText: "비공개 사전 조건", assignmentSeed: 3,
            appVersion: "synthetic-ui", blocks: [a, b], assignments: assignments)
        _ = try store.registerMeasurementStudy(manifest); return manifest
    }
    func remove() { try? FileManager.default.removeItem(at: root) }
}

private actor MetricsControlledEngine: WorkflowMetricsEngine {
    let workspace: WorkflowWorkspace
    var failedUsageID: UUID?
    var studiesFail = false
    var humanMutation: (trigger: UUID, affected: UUID)?
    var changed = false
    var foreign = false
    var hold = false
    var held: CheckedContinuation<Void, Never>?
    init(workspace: WorkflowWorkspace) { self.workspace = workspace }
    func changeEarlierHuman(whenReading id: UUID, affected: UUID) { humanMutation = (id, affected) }
    func failUsage(_ id: UUID) { failedUsageID = id }
    func failStudies() { studiesFail = true }
    func restoreStudies() { studiesFail = false }
    func changeDataset() { changed = true }
    func foreignDataset() { foreign = true }
    func holdDataset() { hold = true }
    func waitUntilHeld() async { while held == nil { await Task.yield() } }
    func releaseDataset() { held?.resume(); held = nil }
    func snapshot(observing: Bool) async throws -> WorkflowWorkspaceSnapshot { try await workspace.snapshot(observing: observing) }
    func humanMeasurement(_ id: UUID) async throws -> WorkflowHumanSnapshot {
        if let mutation = humanMutation, mutation.trigger == id {
            humanMutation = nil
            let before = try await workspace.humanMeasurement(mutation.affected)
            _ = try await workspace.recordHumanMeasurement(.init(workflowID: mutation.affected,
                expectedRevision: before.ledger.revision, action: .survey(.init(satisfaction: 5))))
        }
        return try await workspace.humanMeasurement(id)
    }
    func measurementUsage(_ id: UUID) async throws -> WorkflowUsageSummary {
        if id == failedUsageID { throw WorkflowError.conflict }
        return try await workspace.measurementUsage(id)
    }
    func measurementStudies() async throws -> [WorkflowMeasurementStudy] {
        if studiesFail { throw WorkflowError.conflict }
        return try await workspace.measurementStudies()
    }
    func measurementDataset(studyID: UUID) async throws -> WorkflowMeasurementDataset {
        if hold { hold = false; await withCheckedContinuation { held = $0 } }
        var value = try await workspace.measurementDataset(studyID: studyID)
        if changed { value.observations[0].humanMinutes = 12; value.observations[0].humanCoverage = .partial }
        if foreign { value.studyID = UUID() }
        return value
    }
    func measurementConfigurationAudits(studyID: UUID) async throws -> [WorkflowStudyConfigurationAudit] {
        try await workspace.measurementConfigurationAudits(studyID: studyID)
    }
}
