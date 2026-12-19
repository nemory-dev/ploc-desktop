import Foundation
import PlocCore
import Testing
@testable import PlocRuntime

@Suite(.serialized) struct WorkflowManualExecutionInputTests {
    @Test(arguments: [WorkflowRole.implementation, .review])
    func humanInputRoundTripsAndUsesOriginalSubmission(role: WorkflowRole) async throws {
        let f = try ManualMeasurementFixture(); defer { f.remove() }
        try await f.runtime.grant([f.codex, f.claude, URL(fileURLWithPath: "/usr/bin/sandbox-exec")]) {
            let workspace = try f.workspace()
            do {
                try await f.begin(workspace)
                let dispatch = try await f.reserve(workspace, role: role), launch = try f.launch(dispatch)
                let input = try WorkflowManualExecutionInput(dispatch: dispatch, registration: launch.registration,
                    context: #require(launch.context), reviewBinding: launch.reviewBinding)
                let decoded = try WorkflowManualExecutionInput.decode(input.encoded())
                #expect(decoded == input)
                try await workspace.submitManualMeasurement(decoded)
                try await f.wait(workspace)
                #expect(try await workspace.snapshot(observing: false).commands.count == 1)
                let usage = try await workspace.manualMeasurementEnvelope(studyID: f.manifest.id, trialID: f.trial.id)
                #expect(usage.calls.map(\.callID) == [dispatch.attempt.id])
                await #expect(throws: (any Error).self) { try await workspace.submitManualMeasurement(decoded) }
                await workspace.close()
            } catch { await workspace.close(); throw error }
        }
    }

    @Test func inputRejectsForeignContextUnknownFieldsAndOversizeBeforeSubmission() async throws {
        let f = try ManualMeasurementFixture(); defer { f.remove() }
        let workspace = try f.workspace()
        do {
            try await f.begin(workspace)
            let first = try await f.reserve(workspace), second = try await f.reserve(workspace, role: .planning)
            let launch = try f.launch(first), other = try f.launch(second)
            let input = try WorkflowManualExecutionInput(dispatch: first, registration: launch.registration, context: #require(launch.context))
            let foreign = try WorkflowManualExecutionInput(dispatch: first, registration: launch.registration, context: #require(other.context))
            #expect(throws: (any Error).self) { try WorkflowManualExecutionInput.decode(foreign.encoded()) }
            await #expect(throws: (any Error).self) { try await workspace.submitManualMeasurement(foreign) }
            var object = try #require(JSONSerialization.jsonObject(with: input.encoded()) as? [String: Any])
            object["unknown"] = "not accepted"
            #expect(throws: (any Error).self) { try WorkflowManualExecutionInput.decode(JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])) }
            #expect(throws: (any Error).self) { try WorkflowManualExecutionInput.decode(Data(repeating: 32, count: 524_289)) }
            #expect(try await workspace.snapshot(observing: false).commands.allSatisfy { !$0.submissionStarted })
            await workspace.close()
        } catch { await workspace.close(); throw error }
    }
}
