import Darwin
import Foundation
import PlocCore
import Testing
@testable import PlocRuntime

@Suite(.serialized) struct WorkflowPlanningCrashTests {
    @Test func workflowPlanningParentSIGKILLPreservesOriginalSubmissionBoundaries() async throws {
        let environment = ProcessInfo.processInfo.environment
        if let file = environment["PLOC_PLANNING_CRASH_MANIFEST"] {
            let manifest = try RuntimeStoragePolicy.read(PlanningCrashManifest.self, at: URL(fileURLWithPath: file))
            if manifest.point.hasPrefix("call-") {
                let store = try WorkflowStore.open(storageDirectory: manifest.storage)
                let runtime = WorkflowPlanningRuntime(directory: store.directory.appendingPathComponent("planning-calls"), registrations: manifest.registrations, checkpoint: { point in
                    if (point == .beforeSubmission && manifest.point == "call-beforeSubmission") || (point == .afterCompletion && manifest.point == "call-afterCompletion") { kill(getpid(), SIGKILL) }
                })
                let service = WorkflowPlanningService(store: store, provider: runtime)
                try await CommandExecutionPolicy.$allowedTestExecutables.withValue(Set(manifest.registrations.flatMap { [$0.executable.path, $0.launcher.path] } + ["/usr/bin/sandbox-exec"])) {
                    try await service.generate(manifest.workflowID, expectedRevision: store.loadWorkflow(manifest.workflowID).revision)
                }
            } else {
                let workspace = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: manifest.storage, syntheticConfiguration: manifest.configuration, checkpoint: { point in
                    if String(describing: point) == manifest.point { kill(getpid(), SIGKILL) }
                }))
                let approval = try await workspace.planApproval(manifest.workflowID, dispositions: [])
                try await workspace.approvePlan(approval)
            }
            Issue.record("Isolated parent did not reach its selected SIGKILL boundary")
            return
        }
        let runner = URL(fileURLWithPath: CommandLine.arguments[0])
        let bundle = try #require(Bundle(for: PlanningCrashBundleToken.self).executableURL)
        for point in ["call-beforeSubmission", "call-afterCompletion", "afterApproval", "afterReservation", "afterPreparation", "afterSubmissionStarted"] {
            let f = try await PlanningWorkspaceFixture.make(); defer { f.git.remove() }
            let workspace = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.storage, syntheticConfiguration: f.config))
            let id = try await workspace.createWorkflow(projectID: f.project.id, goal: "중단 경계 합성")
            if !point.hasPrefix("call-") { try await f.grant { try await workspace.generatePlan(id, revision: 0) } }
            await workspace.close()
            let manifest = PlanningCrashManifest(storage: f.storage, configuration: f.config, workflowID: id, point: point, registrations: [f.project.planner, f.project.reviewer])
            let file = f.git.root.appendingPathComponent("crash.json")
            try RuntimeStoragePolicy.write(manifest, at: file)
            var childEnvironment = environment.filter { ["DYLD_FRAMEWORK_PATH", "DYLD_LIBRARY_PATH"].contains($0.key) }
            childEnvironment["PLOC_TEST_MODE"] = "1"; childEnvironment["PLOC_PLANNING_CRASH_MANIFEST"] = file.path
            let result = try await CommandExecutionPolicy.$allowedTestExecutables.withValue([RuntimePath.canonical(runner)]) {
                try await BoundedCommand.run(executable: runner,
                    arguments: ["--test-bundle-path", bundle.path, "--testing-library", "swift-testing", "--filter", "workflowPlanningParentSIGKILLPreservesOriginalSubmissionBoundaries"],
                    directory: f.git.root, environment: childEnvironment, timeout: 30, limit: 65_536)
            }
            try #require(result.exitCode == SIGKILL, "\(point): \(result.exitCode) \(result.stdout) \(result.stderr)")
            #expect(!result.truncated)
            let restored = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.storage, syntheticConfiguration: f.config))
            let detail = try await restored.inspect(id)
            if point.hasPrefix("call-") {
                let recovery = try #require(detail.planningRecovery)
                #expect(recovery.status == (point == "call-beforeSubmission" ? .notAccepted : .completed))
                try await restored.resolvePlanningRecovery(recovery, reason: "원래 부모 중단 경계 복구")
                let value = try #require(try await restored.snapshot(observing: false).workflows.first)
                #expect(value.planning?.calls.count == 1 && value.planning?.activeCallID == nil && value.execution == nil)
                #expect(value.plans.count == (point == "call-beforeSubmission" ? 0 : 1))
            } else if point == "afterSubmissionStarted" {
                #expect(detail.planStartRecovery == nil)
                let commands = try await restored.snapshot(observing: false).commands
                #expect(commands.count == 1 && commands[0].submissionStarted && commands[0].holdsProviderSlot)
                #expect(commands[0].recovery != .terminationObserved)
            } else {
                let recovery = try #require(detail.planStartRecovery)
                let prepared = try await restored.prepareResumedPlan(recovery)
                #expect(prepared.count == 1)
                if let original = recovery.commands.first { #expect(prepared[0].attempt.commandID == original.id) }
                #expect(try await restored.snapshot(observing: false).commands.allSatisfy { !$0.submissionStarted })
            }
            await restored.close()
            #expect(try await f.git.git(["status", "--porcelain"]).isEmpty)
        }
    }
}

private struct PlanningCrashManifest: Codable {
    let storage: URL
    let configuration: URL
    let workflowID: UUID
    let point: String
    let registrations: [WorkflowRegistration]
}
private final class PlanningCrashBundleToken: NSObject {}
