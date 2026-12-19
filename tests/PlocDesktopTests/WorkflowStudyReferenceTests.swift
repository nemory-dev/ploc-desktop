import Foundation
import PlocCore
import Testing
@testable import PlocRuntime
@testable import PlocDesktop

@MainActor struct WorkflowStudyReferenceTests {
    @Test func referenceReadRequiresExactWorkAndDoesNotSelectChecks() async throws {
        let engine = ReferenceUIEngine(), model = WorkflowStudyReferenceModel(engine: engine)
        await model.load(engine.record)
        #expect(model.reference == engine.value && model.error == nil && !model.reading)
        await engine.failReads()
        await model.load(engine.record)
        #expect(model.reference == nil && model.error != nil && !model.reading)
    }
    @Test func lateReferenceCannotReplaceChangedSelection() async throws {
        let engine = ReferenceUIEngine(), model = WorkflowStudyReferenceModel(engine: engine)
        await engine.suspendNext()
        let read = Task { await model.load(engine.record) }
        await engine.waitUntilReading()
        model.clear()
        await engine.release()
        await read.value
        #expect(model.reference == nil && model.error == nil && !model.reading)
    }
    @Test func referenceForAnotherWorkIsRejected() async throws {
        let engine = ReferenceUIEngine(), model = WorkflowStudyReferenceModel(engine: engine)
        await model.load(WorkflowRecord(projectID: engine.record.projectID, goal: "다른 작업"))
        #expect(model.reference == nil && model.error != nil)
    }
}

private actor ReferenceUIEngine: WorkflowStudyReferenceEngine {
    nonisolated let record: WorkflowRecord
    nonisolated let value: WorkflowStudyRegistrationReference
    private var fail = false, suspend = false, entered = false
    private var waiter: CheckedContinuation<Void, Never>?, releaseRead: CheckedContinuation<Void, Never>?
    init() {
        let project = WorkflowProject(repositoryIdentity: "/private/tmp/reference-ui", targetRef: "refs/heads/main", isSynthetic: true)
        let record = WorkflowRecord(projectID: project.id, goal: "선택 작업")
        self.record = record
        value = .init(workflowID: record.id, revision: 0, project: project,
            scope: .init(baseOID: String(repeating: "a", count: 40), configurationDigest: String(repeating: "b", count: 64),
                instructionVersion: 1, testConfigurationVersion: 1, instructions: [], allowedPaths: ["src"], validationIDs: ["test"]),
            baseWasFrozen: false, commands: [], checks: [.init(validationID: "test", commandDigest: String(repeating: "c", count: 64), fixedFiles: [:])])
    }
    func failReads() { fail = true }
    func suspendNext() { suspend = true }
    func waitUntilReading() async {
        if entered { return }
        await withCheckedContinuation { waiter = $0 }
    }
    func release() { releaseRead?.resume(); releaseRead = nil }
    func measurementRegistrationReference(_ id: UUID, expectedRevision: UInt64) async throws -> WorkflowStudyRegistrationReference {
        if suspend {
            entered = true; waiter?.resume(); waiter = nil
            await withCheckedContinuation { releaseRead = $0 }
        }
        if fail { throw WorkflowError.conflict }
        return value
    }
}
