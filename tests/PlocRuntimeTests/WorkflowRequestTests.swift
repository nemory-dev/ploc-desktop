import Foundation
import PlocCore
import PlocRuntimeProtocol
import Testing
@testable import PlocRuntime

@Suite(.serialized) struct WorkflowRequestTests {
    @Test func workflowAnswerTargetsOriginalRunGeneration() async throws {
        let f = try WorkflowUsageFixture(); defer { f.remove() }
        let script = try f.python(WorkflowProviderRequestTests.provider)
        try await f.runtime.grant([script]) {
            let runtime = try f.binding(script)
            let coordinator = try WorkflowCoordinator(store: f.scheduling.store, driver: runtime)
            let workspace = WorkflowWorkspace(store: f.scheduling.store, runtime: runtime, coordinator: coordinator)
            let dispatch = try await f.reserve()
            _ = try await runtime.start(dispatch)
            _ = try await WorkflowProviderRequestTests.wait(runtime, dispatch)
            let snapshot = try await workspace.snapshot()
            let request = try #require(snapshot.requests.first)
            #expect(request.approval.scope.runGeneration == request.projection.runtime?.generation)
            let commandID = UUID()
            let receipt = try await workspace.answer(request, commandID: commandID, allow: true)
            #expect(receipt.approvalID == request.id)
            try await f.wait(runtime, dispatch)
            #expect(try await workspace.answerReceipt(request, commandID: commandID)?.delivery == .observed)
            let history = try #require(try await workspace.snapshot().requests.first)
            #expect(!history.canAnswer && history.projection.state == .resolved)
            #expect(try String(contentsOf: f.runtime.root.appendingPathComponent("answer-count"), encoding: .utf8) == "answer\n")
            await workspace.close()
        }
    }

    @Test func workflowPauseDoesNotStopRunningChildren() async throws {
        let f = try WorkflowUsageFixture(); defer { f.remove() }
        let script = try f.python(WorkflowProviderRequestTests.provider)
        try await f.runtime.grant([script]) {
            let runtime = try f.binding(script)
            let coordinator = try WorkflowCoordinator(store: f.scheduling.store, driver: runtime)
            let workspace = WorkflowWorkspace(store: f.scheduling.store, runtime: runtime, coordinator: coordinator)
            let dispatch = try await f.reserve()
            _ = try await runtime.start(dispatch)
            _ = try await WorkflowProviderRequestTests.wait(runtime, dispatch)
            let record = try #require(try await workspace.snapshot().workflows.first)
            try await workspace.pause(record.id, revision: record.revision)
            let paused = try await workspace.snapshot()
            #expect(paused.workflows.first?.execution?.control == .paused)
            #expect(paused.commands.first?.holdsProviderSlot == true)
            let request = try #require(paused.requests.first)
            #expect(request.canAnswer)
            _ = try await workspace.answer(request, commandID: UUID(), allow: false)
            try await f.wait(runtime, dispatch)
            await workspace.close()
        }
    }

    @Test func workflowExpiredRequestCannotResume() async throws {
        let f = try WorkflowUsageFixture(); defer { f.remove() }
        let script = try f.python(WorkflowProviderRequestTests.provider)
        try await f.runtime.grant([script]) {
            let runtime = try f.binding(script)
            let coordinator = try WorkflowCoordinator(store: f.scheduling.store, driver: runtime)
            let workspace = WorkflowWorkspace(store: f.scheduling.store, runtime: runtime, coordinator: coordinator)
            let dispatch = try await f.reserve()
            _ = try await runtime.start(dispatch)
            let request = try await WorkflowProviderRequestTests.wait(runtime, dispatch)
            _ = try await coordinator.pollRuntime(now: dispatch.reservation.deadline.addingTimeInterval(1))
            await #expect(throws: (any Error).self) { try await workspace.answer(request, commandID: UUID(), allow: true) }
            #expect(!FileManager.default.fileExists(atPath: f.runtime.root.appendingPathComponent("answer-count").path))
            await workspace.close()
        }
    }

    @Test func workflowInboxSourceFailureIsNotAnEmptySuccess() async throws {
        let f = try WorkflowUsageFixture(); defer { f.remove() }
        let script = try f.python(WorkflowProviderRequestTests.provider)
        try await f.runtime.grant([script]) {
            let runtime = try f.binding(script)
            let coordinator = try WorkflowCoordinator(store: f.scheduling.store, driver: runtime)
            let workspace = WorkflowWorkspace(store: f.scheduling.store, runtime: runtime, coordinator: coordinator)
            let dispatch = try await f.reserve()
            _ = try await runtime.start(dispatch)
            _ = try await WorkflowProviderRequestTests.wait(runtime, dispatch)
            try WorkflowProviderRequestTests.sql(f, dispatch, "DELETE FROM approvals")
            let snapshot = try await workspace.snapshot()
            #expect(snapshot.requests.isEmpty)
            #expect(snapshot.issues.contains { $0.operation == "제공자 요청 조회" && $0.workflowID == dispatch.workflowID })
            await workspace.close()
        }
    }
}
