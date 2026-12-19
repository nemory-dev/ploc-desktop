import Darwin
import Foundation
import PlocCore
import PlocRuntimeProtocol
import Testing
@testable import PlocRuntime

@Suite(.serialized) struct WorkflowOwnerTests {
    @Test func workflowSuccessorParentSIGKILLNeverReplaysOriginalCommand() async throws {
        let environment = ProcessInfo.processInfo.environment
        if let file = environment["PLOC_OWNER_CRASH_MANIFEST"] {
            let manifest = try RuntimeStoragePolicy.read(OwnerCrashManifest.self, at: URL(fileURLWithPath: file))
            let project = manifest.project, boundary = OwnerCrashBoundary()
            let allowed = [project.planner.executable.path, project.reviewer.executable.path, project.implementation.executable.path,
                           project.implementation.launcher.path, "/usr/bin/sandbox-exec"] + project.commands.map { $0.executable.path }
            try await CommandExecutionPolicy.$allowedTestExecutables.withValue(Set(allowed)) {
                let store = try WorkflowStore.open(storageDirectory: manifest.storage), launches = WorkflowWorkspaceLaunches()
                let runtime = try WorkflowRuntimeBinding(store: store, launch: { try launches.get($0.attempt.id) }, fault: { point in
                    if ["beforeGO", "afterGO"].contains(manifest.point), String(describing: point) == manifest.point { boundary.hit() }
                }, decorateExecution: { OwnerFixtureExecution(base: $0, registration: $1, projects: [project]) })
                let planning = WorkflowPlanningService(store: store, provider: WorkflowPlanningRuntime(
                    directory: store.directory.appendingPathComponent("planning-calls"), registrations: [project.planner, project.reviewer]))
                let workspace = WorkflowWorkspace(store: store, runtime: runtime, coordinator: try WorkflowCoordinator(store: store, driver: runtime),
                    planning: planning, projects: [project], launches: launches, checkpoint: { point in
                        if String(describing: point) == manifest.point { boundary.hit() }
                    })
                do {
                    let approval = try await workspace.planApproval(manifest.workflowID, dispositions: [])
                    try await workspace.approvePlan(approval)
                    while true {
                        _ = try await workspace.snapshot()
                        try await Task.sleep(for: .milliseconds(50))
                    }
                } catch { await workspace.close(); throw error }
            }
            return
        }
        let runner = URL(fileURLWithPath: CommandLine.arguments[0])
        let bundle = try #require(Bundle(for: OwnerCrashBundleToken.self).executableURL)
        for point in ["afterReservation", "afterPreparation", "afterSubmissionStarted", "beforeGO", "afterGO"] {
            let f = try await PlanningWorkspaceFixture.make(reviewStep: true); defer { f.git.remove() }
            let workspace = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.storage, syntheticConfiguration: f.config))
            let id: UUID
            do {
                id = try await workspace.createWorkflow(projectID: f.project.id, goal: "후속 검토 부모 중단")
                try await f.grant { try await workspace.generatePlan(id, revision: 0) }
                await workspace.close()
            } catch { await workspace.close(); throw error }
            let manifest = OwnerCrashManifest(storage: f.storage, project: f.project, workflowID: id, point: point)
            let file = f.git.root.appendingPathComponent("owner-crash.json")
            try RuntimeStoragePolicy.write(manifest, at: file)
            var childEnvironment = environment.filter { ["DYLD_FRAMEWORK_PATH", "DYLD_LIBRARY_PATH"].contains($0.key) }
            childEnvironment["PLOC_TEST_MODE"] = "1"; childEnvironment["PLOC_OWNER_CRASH_MANIFEST"] = file.path
            let killed = try await CommandExecutionPolicy.$allowedTestExecutables.withValue([RuntimePath.canonical(runner)]) {
                try await BoundedCommand.run(executable: runner,
                    arguments: ["--test-bundle-path", bundle.path, "--testing-library", "swift-testing", "--filter", "workflowSuccessorParentSIGKILLNeverReplaysOriginalCommand"],
                    directory: f.git.root, environment: childEnvironment, timeout: 45, limit: 65_536)
            }
            try #require(killed.exitCode == SIGKILL && !killed.truncated, "\(point): \(killed.exitCode), \(killed.stdout), \(killed.stderr)")
            let restored = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.storage, syntheticConfiguration: f.config))
            do {
                let before = try await restored.snapshot(), record = try #require(before.workflows.first)
                #expect(before.commands.count == 2 && record.execution?.results.count == 1)
                #expect(record.execution?.control == .paused && record.state != .completed)
                let successor = try #require(before.commands.first { command in
                    record.attempts.contains { $0.commandID == command.id && $0.role == .review }
                })
                if ["afterReservation", "afterPreparation"].contains(point) {
                    #expect(!successor.submissionStarted)
                    await #expect(throws: (any Error).self) { try await restored.resume(id, revision: record.revision) }
                } else { #expect(successor.submissionStarted) }
                for _ in 0..<3 { _ = try await restored.snapshot() }
                let after = try await restored.snapshot(observing: false)
                #expect(after.commands.map(\.id) == before.commands.map(\.id))
                #expect(after.workflows.first?.execution?.results.count == 1)
                #expect(try await restored.inspect(id).planStartRecovery == nil)
                await restored.close()
            } catch { await restored.close(); throw error }
            #expect(try await f.git.git(["status", "--porcelain"]).isEmpty)
        }
    }

    @Test(arguments: [false, true]) func workflowOwnerStopAndCloseDrainActiveChildWithoutSuccessor(close: Bool) async throws {
        let f = try await PlanningWorkspaceFixture.make(reviewStep: true, waitsForCompletion: true)
        defer { f.git.remove() }
        try await f.grant {
            let workspace = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.storage, syntheticConfiguration: f.config))
            do {
                let id = try await workspace.createWorkflow(projectID: f.project.id, goal: "실행 중 중단")
                try await workspace.generatePlan(id, revision: 0)
                let approval = try await workspace.planApproval(id, dispositions: [])
                let dispatch = try #require(try await workspace.prepareApprovedPlan(approval).first)
                let preparation = try RuntimeStoragePolicy.read(WorkflowArtifactPreparation.self,
                    at: f.storage.appendingPathComponent("Workflows/v1/artifacts/preparation-\(dispatch.attempt.id).json"))
                try await CommandExecutionPolicy.$allowedTestExecutables.withValue(CommandExecutionPolicy.allowedTestExecutables.union([preparation.space.directory.appendingPathComponent("provider.py").path])) {
                    try await workspace.submitPrepared(dispatch)
                    let childFile = f.storage.appendingPathComponent("Workflows/v1/runtimes/\(dispatch.attempt.id)/child.json")
                    try await Self.waitForFile(childFile)
                    let child = try RuntimeStoragePolicy.read(WorkflowRuntimeChildRecord.self, at: childFile)
                    #expect(WorkflowRuntimeProcessProbe.observe(child.process) == .alive)
                    if close { await workspace.close() }
                    else {
                        let record = try #require(try await workspace.snapshot(observing: false).workflows.first)
                        try await workspace.stop(id, revision: record.revision)
                        await workspace.close()
                    }
                    #expect(WorkflowRuntimeProcessProbe.observe(child.process) == .exited)
                    let restored = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.storage, syntheticConfiguration: f.config))
                    do {
                        let snapshot = try await restored.snapshot()
                        #expect(snapshot.commands.count == 1)
                        #expect(snapshot.workflows.first?.state != .completed)
                        #expect(snapshot.workflows.first?.execution?.results.isEmpty == true)
                        #expect(snapshot.workflows.first?.execution?.control == (close ? .paused : .stopped))
                        await restored.close()
                    } catch { await restored.close(); throw error }
                }
                #expect(try await f.git.git(["status", "--porcelain"]).isEmpty)
            } catch { await workspace.close(); throw error }
        }
    }

    @Test func workflowPauseDuringCandidatePreparationRetainsUnsubmittedReview() async throws {
        let f = try await PlanningWorkspaceFixture.make(reviewStep: true, gatedCandidateValidation: true)
        defer { f.git.remove() }
        try await f.grant {
            let workspace = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.storage, syntheticConfiguration: f.config))
            do {
                let id = try await workspace.createWorkflow(projectID: f.project.id, goal: "준비 중 일시정지")
                try await workspace.generatePlan(id, revision: 0)
                let approval = try await workspace.planApproval(id, dispositions: [])
                let dispatch = try #require(try await workspace.prepareApprovedPlan(approval).first)
                let preparation = try RuntimeStoragePolicy.read(WorkflowArtifactPreparation.self,
                    at: f.storage.appendingPathComponent("Workflows/v1/artifacts/preparation-\(dispatch.attempt.id).json"))
                try await CommandExecutionPolicy.$allowedTestExecutables.withValue(CommandExecutionPolicy.allowedTestExecutables.union([preparation.space.directory.appendingPathComponent("provider.py").path])) {
                    try await workspace.submitPrepared(dispatch)
                    let root = f.git.root.appendingPathComponent("providers")
                    try await Self.waitForFile(root.appendingPathComponent("candidate-started"))
                    let current = try #require(try await workspace.snapshot(observing: false).workflows.first)
                    try await workspace.pause(id, revision: current.revision)
                    try Data().write(to: root.appendingPathComponent("candidate-continue"))
                    let deadline = ContinuousClock.now.advanced(by: .seconds(15))
                    var paused = try await workspace.snapshot(observing: false)
                    while paused.issues.isEmpty && ContinuousClock.now < deadline {
                        try await Task.sleep(for: .milliseconds(20)); paused = try await workspace.snapshot(observing: false)
                    }
                    let review = try #require(paused.commands.first { $0.id != dispatch.attempt.commandID })
                    #expect(!review.submissionStarted && paused.workflows.first?.execution?.control == .paused)
                    let next = try JSONDecoder().decode(WorkflowDispatch.self, from: review.payload)
                    let original = f.storage.appendingPathComponent("Workflows/v1/artifacts/review-preparation-\(next.attempt.id).json")
                    let bytes = try Data(contentsOf: original)
                    try await workspace.resume(id, revision: try #require(paused.workflows.first?.revision))
                    let resumed = try await workspace.snapshot(observing: false)
                    #expect(resumed.commands.count == 2 && resumed.commands.first { $0.id == review.id }?.submissionStarted == true)
                    #expect(try Data(contentsOf: original) == bytes)
                }
                await workspace.close()
                #expect(try await f.git.git(["status", "--porcelain"]).isEmpty)
            } catch { await workspace.close(); throw error }
        }
    }

    private static func waitForFile(_ file: URL) async throws {
        let deadline = ContinuousClock.now.advanced(by: .seconds(15))
        while !FileManager.default.fileExists(atPath: file.path), ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(20)) }
        try #require(FileManager.default.fileExists(atPath: file.path), "Missing fixture checkpoint: \(file.lastPathComponent)")
    }

    @Test func workflowTwoProjectDiamondUsesOneOwnerAndOriginalRequests() async throws {
        let a = try await PlanningWorkspaceFixture.make(diamond: true)
        let b = try await PlanningWorkspaceFixture.make(diamond: true)
        let diagnostic = ProcessInfo.processInfo.environment["PLOC_WORKFLOW_OWNER_DIAGNOSTICS"]
        defer { if diagnostic == nil { a.git.remove(); b.git.remove() } }
        if let diagnostic {
            try WorkflowDigest.encode(["first": a.git.root.path, "second": b.git.root.path, "storage": a.storage.path])
                .write(to: URL(fileURLWithPath: diagnostic))
        }
        let projects = [a.project, b.project]
        let originals = projects.flatMap { [$0.planner.executable.path, $0.reviewer.executable.path,
            $0.implementation.executable.path, $0.implementation.launcher.path] + $0.commands.map { $0.executable.path } }
        try await CommandExecutionPolicy.$allowedTestExecutables.withValue(Set(originals + ["/usr/bin/sandbox-exec"])) {
            let store = try WorkflowStore.open(storageDirectory: a.storage), launches = WorkflowWorkspaceLaunches()
            let runtime = try WorkflowRuntimeBinding(store: store, launch: { try launches.get($0.attempt.id) }, fault: { _ in },
                decorateExecution: { base, registration in
                    OwnerFixtureExecution(base: base, registration: registration, projects: projects)
                })
            let coordinator = try WorkflowCoordinator(store: store, driver: runtime)
            let planning = WorkflowPlanningService(store: store, provider: WorkflowPlanningRuntime(
                directory: store.directory.appendingPathComponent("planning-calls"), registrations: projects.flatMap { [$0.planner, $0.reviewer] }))
            let workspace = WorkflowWorkspace(store: store, runtime: runtime, coordinator: coordinator,
                planning: planning, projects: projects, launches: launches)
            do {
                let heads = try await [a.git.git(["rev-parse", "HEAD"]), b.git.git(["rev-parse", "HEAD"])]
                let indexes = try [a, b].map { try Data(contentsOf: $0.git.repo.appendingPathComponent(".git/index")) }
                var approvals: [WorkflowPlanApprovalRequest] = []
                for project in projects {
                    let id = try await workspace.createWorkflow(projectID: project.id, goal: "두 프로젝트 합성 diamond")
                    try await workspace.generatePlan(id, revision: 0)
                    approvals.append(try await workspace.planApproval(id, dispositions: []))
                }
                for approval in approvals { try await workspace.approvePlan(approval) }
                var answered = Set<UUID>(), reviewed = Set<UUID>()
                var lastProgress = ContinuousClock.now
                var lastCounts = ""
                while reviewed.count != 2 {
                    let snapshot = try await workspace.snapshot()
                    // Poll conflicts preserve the existing observation contract; permanent failures time out below.
                    // Immutable preparation milestones are progress too: candidate assembly and validation
                    // happen between reservation and provider submission, without changing result counts.
                    let prepared = try FileManager.default.contentsOfDirectory(atPath: store.directory.appendingPathComponent("artifacts").path).sorted()
                    let counts = "\(snapshot.commands.count)/\(snapshot.workflows.reduce(0) { $0 + ($1.execution?.results.count ?? 0) })/\(answered.count)/\(snapshot.commands.filter(\.submissionStarted).count)/\(prepared)"
                    if counts != lastCounts { lastCounts = counts; lastProgress = .now }
                    try #require(ContinuousClock.now < lastProgress.advanced(by: .seconds(20)),
                        "No phase progress: \(counts), commands=\(snapshot.commands.map { "\($0.id):submitted=\($0.submissionStarted),recovery=\($0.recovery),slot=\($0.holdsProviderSlot)" }), issues=\(snapshot.issues.map(\.message))")
                    #expect(snapshot.commands.filter(\.holdsProviderSlot).count <= 2)
                    for request in snapshot.requests where request.canAnswer && !answered.contains(request.id) {
                        let source = try await workspace.requestSource(request)
                        #expect(source.receivedAt != nil && source.approval.scope == request.approval.scope)
                        let receipt = try await workspace.answer(request, commandID: UUID(), allow: true, answers: ["q": "fixture-answer"])
                        #expect(receipt.approvalID == request.id)
                        answered.insert(request.id)
                    }
                    for record in snapshot.workflows where !reviewed.contains(record.id) && record.execution?.results.count == 4 {
                        guard snapshot.commands.filter({ $0.workflowID == record.id }).count == 5,
                              !snapshot.commands.contains(where: { $0.workflowID == record.id && $0.holdsProviderSlot }) else { continue }
                        let detail = try await workspace.inspect(record.id)
                        let review = try #require(detail.reviews.first?.request)
                        #expect(review.blockers.isEmpty)
                        try await workspace.decide(review, id: UUID(), action: .approve, dispositions: [], reason: "합성 후보 확인")
                        reviewed.insert(record.id)
                    }
                    try await Task.sleep(for: .milliseconds(30))
                }
                let final = try await workspace.snapshot()
                #expect(final.commands.count == 10 && answered.count == 8)
                #expect(final.workflows.allSatisfy { $0.execution?.results.count == 5 && $0.state != .completed })
                for record in final.workflows {
                    let attempts = Dictionary(uniqueKeysWithValues: record.attempts.map { ($0.id, $0) })
                    for result in record.execution?.results ?? [] {
                        let attempt = try #require(attempts[result.attemptID])
                        let step = try #require(record.plans.last?.steps.first { $0.id == attempt.stepID })
                        let reservation = try #require(record.execution?.reservations.first { $0.attemptID == attempt.id })
                        #expect(reservation.inputArtifactIDs.count == step.dependencies.count)
                    }
                }
                for (index, fixture) in [a, b].enumerated() {
                    #expect(try await fixture.git.git(["rev-parse", "HEAD"]) == heads[index])
                    #expect(try Data(contentsOf: fixture.git.repo.appendingPathComponent(".git/index")) == indexes[index])
                    #expect(try await fixture.git.git(["status", "--porcelain"]).isEmpty)
                }
                let config = a.storage.appendingPathComponent("two-projects.json")
                try RuntimeStoragePolicy.write(WorkflowWorkspaceLaunch(storageDirectory: a.storage, registrations: [], planningProjects: projects), at: config)
                await workspace.close()
                let reopened = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: a.storage, syntheticConfiguration: config))
                do {
                    let restored = try await reopened.snapshot()
                    #expect(restored.commands.count == 10 && restored.requests.count == 8)
                    #expect(restored.requests.allSatisfy { !$0.canAnswer && $0.receivedAt != nil })
                    #expect(restored.workflows.allSatisfy { $0.execution?.control == .paused })
                    await reopened.close()
                } catch { await reopened.close(); throw error }
            } catch { await workspace.close(); throw error }
        }
    }
}

/// Grant only the exact immutable copy of an already allowed fixture executable.
/// The production adapter, process owner, provider protocol and cancellation stay unchanged.
struct OwnerFixtureExecution: RuntimeExecution {
    let base: any RuntimeExecution
    let registration: WorkflowRegistration
    let projects: [WorkflowPlanningProject]
    func prepare(runID: UUID, generation: UUID) async throws -> any PreparedRuntimeExecution { throw RuntimeFailure.invalidScope }
    func prepare(context: RuntimeExecutionContext) async throws -> any PreparedRuntimeExecution {
        guard registration.role == .implementation else { return try await base.prepare(context: context) }
        let project = try #require(projects.first { $0.id == registration.projectID })
        try CommandExecutionPolicy.validateCLI(URL(fileURLWithPath: project.implementation.executable.path))
        try registration.validate(); try project.implementation.validate()
        _ = try OwnedProcess.validateSyntheticRoot(URL(fileURLWithPath: registration.directory.path))
        try #require(try WorkflowRegistration.digest(registration.executable) == WorkflowRegistration.digest(project.implementation.executable))
        return try await CommandExecutionPolicy.$allowedTestExecutables.withValue(
            CommandExecutionPolicy.allowedTestExecutables.union([registration.executable.path])) {
                try await base.prepare(context: context)
            }
    }
}

private struct OwnerCrashManifest: Codable {
    let storage: URL
    let project: WorkflowPlanningProject
    let workflowID: UUID
    let point: String
}
private final class OwnerCrashBoundary: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    func hit() {
        lock.withLock {
            count += 1
            if count == 2 { kill(getpid(), SIGKILL) }
        }
    }
}
private final class OwnerCrashBundleToken: NSObject {}
