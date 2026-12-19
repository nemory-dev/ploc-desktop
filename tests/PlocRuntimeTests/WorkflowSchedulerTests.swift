import Foundation
import Testing
import PlocCore
@testable import PlocRuntime

struct WorkflowSchedulerTests {
    @Test func workflowProjectFairnessSurvivesNewWorkflow() async throws {
        let f = try WorkflowSchedulingFixture(); defer { f.remove() }
        let c = try WorkflowCoordinator(store: f.store, driver: WorkflowSyntheticDriver())
        let a = WorkflowProject(id: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!, repositoryIdentity: "synthetic-a",
                                targetRef: "refs/heads/main", isSynthetic: true)
        let b = WorkflowProject(id: UUID(uuidString: "00000000-0000-0000-0000-000000000002")!, repositoryIdentity: "synthetic-b",
                                targetRef: "refs/heads/main", isSynthetic: true)
        let old = try await f.activate(c, steps: [f.step(role: .review)], project: a)
        let start = try #require(try await c.dispatchReady(now: f.now).first); try await f.finish(c, start)
        try f.store.transitionWorkflow(old.id, to: .failed, expectedRevision: f.store.loadWorkflow(old.id).revision)
        let waiting = try await f.activate(c, steps: [f.step(role: .review)], project: b)
        _ = try await f.activate(c, steps: [f.step(role: .review)], project: a)
        #expect(try await c.dispatchReady(now: f.now).first?.workflowID == waiting.id)
    }

    @Test func workflowTwoProjectDiamondsRecoverWithoutDuplicateJoins() async throws {
        let f = try WorkflowSchedulingFixture(); defer { f.remove() }
        let driver = WorkflowSyntheticDriver()
        var c = try WorkflowCoordinator(store: f.store, driver: driver)
        let a = try await f.activate(c, steps: f.diamond()), b = try await f.activate(c, steps: f.diamond())
        let roots = try await c.dispatchReady(now: f.now)
        #expect(Set(roots.map(\.workflowID)) == Set([a.id, b.id]))
        for root in roots.reversed() { try await f.finish(c, root) }
        let branches = try await c.dispatchReady(now: f.now)
        #expect(Set(branches.map(\.workflowID)) == Set([a.id, b.id]))
        try await f.finish(c, branches[1], outcome: .failed)
        try await f.finish(c, branches[0])
        try f.reopen(); c = try WorkflowCoordinator(store: f.store, driver: driver)
        #expect(try await c.dispatchReady(now: f.now).isEmpty)
        for id in [a.id, b.id] { try await c.resume(id, expectedRevision: f.store.loadWorkflow(id).revision, now: f.now) }
        for _ in 0..<8 {
            let batch = try await c.dispatchReady(now: f.now)
            if batch.isEmpty { break }
            #expect(batch.count <= 2)
            for dispatch in batch.reversed() {
                try await f.finish(c, dispatch); try await f.finish(c, dispatch)
            }
        }
        for id in [a.id, b.id] {
            let record = try f.store.loadWorkflow(id), plan = try #require(record.plans.first)
            #expect(try WorkflowGraph(plan: plan).satisfiedArtifacts(in: record).count == 4)
            let join = try #require(plan.steps.last)
            #expect(record.attempts.filter { $0.stepID == join.id }.count == 1)
        }
        #expect(await driver.starts.count == 9)
    }

    @Test func workflowConcurrentReservationsCannotOverbookOrDuplicate() async throws {
        let f = try WorkflowSchedulingFixture(); defer { f.remove() }
        let c = try WorkflowCoordinator(store: f.store, driver: WorkflowSyntheticDriver())
        let w = try await f.activate(c, steps: (0..<8).map { _ in f.step() })
        let reservations = try await withThrowingTaskGroup(of: WorkflowDispatch?.self) { group in
            for _ in 0..<8 { group.addTask { try f.store.reserveNext(now: f.now) } }
            var result: [WorkflowDispatch] = []
            for try await dispatch in group { if let dispatch { result.append(dispatch) } }
            return result
        }
        #expect(reservations.count == 2 && Set(reservations.map { $0.attempt.stepID }).count == 2)
        #expect(try f.store.commands(workflowID: w.id).count == 2)
    }

    @Test func workflowGitResourceUsesLegacyCommonDirectoryLeaseAndReleasesOnFailure() async throws {
        let f = try WorkflowSchedulingFixture(); defer { f.remove() }
        let common = f.root.appendingPathComponent("common-git"), locks = f.root.appendingPathComponent("locks")
        try await WorkflowScheduler.withGitResource(commonDirectory: common, lockDirectory: locks) {
            #expect(throws: (any Error).self) { try WorkspaceLease(directory: common, lockDirectory: locks) }
            await #expect(throws: (any Error).self) {
                try await WorkflowScheduler.withGitResource(commonDirectory: common, lockDirectory: locks) { true }
            }
            let other = try WorkspaceLease(directory: f.root.appendingPathComponent("other-git"), lockDirectory: locks)
            other.release()
        }
        await #expect(throws: WorkflowError.invalidValue) {
            try await WorkflowScheduler.withGitResource(commonDirectory: common, lockDirectory: locks) { throw WorkflowError.invalidValue }
        }
        let released = try WorkspaceLease(directory: common, lockDirectory: locks); released.release()
    }

    @Test func workflowStartsDiamondJoinOnce() async throws {
        let f = try WorkflowSchedulingFixture(); defer { f.remove() }
        let driver = WorkflowSyntheticDriver()
        let coordinator = try WorkflowCoordinator(store: f.store, driver: driver)
        let w = try await f.activate(coordinator, steps: f.diamond())
        let first = try await coordinator.dispatchReady(now: f.now)
        #expect(first.count == 1)
        try await f.finish(coordinator, first[0])
        let branches = try await coordinator.dispatchReady(now: f.now)
        #expect(branches.count == 2)
        try await f.finish(coordinator, branches[1])
        #expect(try await coordinator.dispatchReady(now: f.now).isEmpty)
        try await f.finish(coordinator, branches[0])
        try await f.finish(coordinator, branches[0])
        let join = try await coordinator.dispatchReady(now: f.now)
        #expect(join.count == 1 && join[0].reservation.inputArtifactIDs.count == 2)
        #expect(try await coordinator.dispatchReady(now: f.now).isEmpty)
        try await f.finish(coordinator, join[0])
        #expect(try f.store.loadWorkflow(w.id).attempts.count == 4)
        #expect(await driver.starts.count == 4)
    }

    @Test func workflowHonorsGlobalProviderLimits() async throws {
        let f = try WorkflowSchedulingFixture(); defer { f.remove() }
        let driver = WorkflowSyntheticDriver(), c = try WorkflowCoordinator(store: f.store, driver: driver)
        for _ in 0..<3 {
            _ = try await f.activate(c, steps: [f.step(), f.step(), f.step(role: .review)])
        }
        let starts = try await c.dispatchReady(now: f.now)
        #expect(starts.filter { $0.attempt.provider == .codex }.count == 2)
        #expect(starts.filter { $0.attempt.provider == .claude }.count == 1)
        // A live execution waiting for a human answer still occupies its provider slot.
        for start in starts {
            try f.store.saveRequest(.init(workflowID: start.workflowID, kind: .question,
                targetDigest: WorkflowDigest.hash(Data()), state: .pending))
        }
        #expect(try await c.dispatchReady(now: f.now).isEmpty)
    }

    @Test func workflowRotatesProjects() async throws {
        let f = try WorkflowSchedulingFixture(); defer { f.remove() }
        let c = try WorkflowCoordinator(store: f.store, driver: WorkflowSyntheticDriver())
        let a = try await f.activate(c, steps: [f.step(role: .review), f.step(role: .review)])
        let b = try await f.activate(c, steps: [f.step(role: .review), f.step(role: .review)])
        var order: [UUID] = []
        for _ in 0..<4 {
            let start = try #require(try await c.dispatchReady(now: f.now).first)
            order.append(start.workflowID); try await f.finish(c, start)
        }
        #expect(Set(order.prefix(2)) == Set([a.id, b.id]))
        #expect(order[0] == order[2] && order[1] == order[3])
    }

    @Test func workflowProjectAllowsOnlyOneActiveWorkflow() async throws {
        let f = try WorkflowSchedulingFixture(); defer { f.remove() }
        let c = try WorkflowCoordinator(store: f.store, driver: WorkflowSyntheticDriver())
        let project = f.project()
        _ = try await f.activate(c, steps: [f.step()], project: project)
        await #expect(throws: WorkflowError.conflict) {
            try await f.activate(c, steps: [f.step()], project: project)
        }
    }

    @Test func workflowRequiresExactArtifactAndValidations() async throws {
        let f = try WorkflowSchedulingFixture(); defer { f.remove() }
        let c = try WorkflowCoordinator(store: f.store, driver: WorkflowSyntheticDriver())
        let steps = f.diamond(); _ = try await f.activate(c, steps: steps)
        let first = try #require(try await c.dispatchReady(now: f.now).first)
        let revision = try f.store.loadWorkflow(first.workflowID).revision
        await #expect(throws: WorkflowError.invalidValue) {
            try await c.finish(first, expectedRevision: revision, evidence: f.terminated(), outcome: .succeeded,
                result: .init(attemptID: first.attempt.id, artifact: nil, validations: []))
        }
        #expect(try await c.dispatchReady(now: f.now).isEmpty)
        let artifact = f.artifact(first)
        await #expect(throws: WorkflowError.invalidValue) {
            try await c.finish(first, expectedRevision: revision, evidence: f.terminated(), outcome: .succeeded,
                result: .init(attemptID: first.attempt.id, artifact: artifact, validations: [
                    .init(attemptID: first.attempt.id, targetDigest: WorkflowDigest.hash(Data("wrong".utf8)),
                          validationID: "unit", source: .synthetic, exitCode: 0, timedOut: false)
                ]))
        }
        try await f.finish(c, first)
        #expect(try await c.dispatchReady(now: f.now).count == 2)
    }

    @Test func workflowFailureBlocksOnlyDependentBranch() async throws {
        let f = try WorkflowSchedulingFixture(); defer { f.remove() }
        let c = try WorkflowCoordinator(store: f.store, driver: WorkflowSyntheticDriver())
        let root = f.step(), independent = f.step()
        _ = try await f.activate(c, steps: [root, f.step(dependencies: [root.id]), independent], policy: .init(maxRetries: 0))
        let starts = try await c.dispatchReady(now: f.now)
        let failed = try #require(starts.first { $0.attempt.stepID == root.id })
        try await f.finish(c, failed, outcome: .failed)
        let other = try #require(starts.first { $0.attempt.stepID == independent.id })
        try await f.finish(c, other)
        #expect(try await c.dispatchReady(now: f.now).isEmpty)
        #expect(try f.store.loadWorkflow(other.workflowID).attempts.last { $0.id == other.attempt.id }?.outcome == .succeeded)
    }
}

actor WorkflowSyntheticDriver: WorkflowExecutionDriver {
    var starts: [WorkflowDispatch] = []
    var interrupts: [UUID] = []
    var interruptEvidence = WorkflowRecoveryEvidence()
    var failStart = false
    func configure(interrupt: WorkflowRecoveryEvidence? = nil, failStart: Bool = false) {
        if let interrupt { interruptEvidence = interrupt }; self.failStart = failStart
    }
    func start(_ dispatch: WorkflowDispatch) async throws -> WorkflowRecoveryEvidence {
        starts.append(dispatch)
        if failStart { throw WorkflowError.invalidValue }
        var evidence = WorkflowRecoveryEvidence()
        evidence.journalIdentityMatches = true; evidence.receiptMatches = true
        evidence.dispatch = .reached; evidence.child = .alive
        return evidence
    }
    func interrupt(_ dispatch: WorkflowDispatch) async throws -> WorkflowRecoveryEvidence {
        interrupts.append(dispatch.attempt.id); return interruptEvidence
    }
}

final class WorkflowSchedulingFixture: @unchecked Sendable {
    let root: URL
    var store: WorkflowStore
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    init() throws {
        root = URL(fileURLWithPath: RuntimePath.canonical(FileManager.default.temporaryDirectory.appendingPathComponent("ploc-workflow-p2-\(UUID())")))
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        store = try WorkflowStore.open(storageDirectory: root)
    }
    func project() -> WorkflowProject {
        .init(repositoryIdentity: "synthetic-\(UUID())", targetRef: "refs/heads/main", isSynthetic: true)
    }
    func step(role: WorkflowRole = .implementation, dependencies: [UUID] = []) -> WorkflowStep {
        .init(role: role, dependencies: dependencies, allowedPaths: ["Sources"], validationIDs: ["unit"])
    }
    func diamond() -> [WorkflowStep] {
        let a = step(), b = step(dependencies: [a.id]), c = step(dependencies: [a.id])
        return [a, b, c, step(dependencies: [b.id, c.id])]
    }
    func activate(_ coordinator: WorkflowCoordinator, steps: [WorkflowStep], project: WorkflowProject? = nil,
                  policy: WorkflowPolicy = .init()) async throws -> WorkflowRecord {
        let project = project ?? self.project(); try store.saveProject(project)
        var w = WorkflowRecord(projectID: project.id, goal: "Synthetic scheduling", policy: policy)
        let plan = try WorkflowPlanVersion(workflowID: w.id, version: 1, steps: steps)
        w.plans = [plan]; try store.createWorkflow(w)
        try store.transitionWorkflow(w.id, to: .planning, expectedRevision: 0)
        try store.transitionWorkflow(w.id, to: .awaitingPlanApproval, expectedRevision: 1)
        try await coordinator.activateSynthetic(w.id, planID: plan.id, expectedRevision: 2, now: now)
        return try store.loadWorkflow(w.id)
    }
    func terminated() -> WorkflowRecoveryEvidence {
        var e = WorkflowRecoveryEvidence(); e.journalIdentityMatches = true; e.receiptMatches = true
        e.child = .exited; e.terminalResultMatches = true; return e
    }
    func artifact(_ dispatch: WorkflowDispatch) -> WorkflowArtifactReference {
        .init(id: dispatch.attempt.id, attemptID: dispatch.attempt.id,
              digest: WorkflowDigest.hash(Data(dispatch.attempt.id.uuidString.utf8)),
              parentArtifactIDs: dispatch.reservation.inputArtifactIDs, source: .synthetic)
    }
    func finish(_ coordinator: WorkflowCoordinator, _ dispatch: WorkflowDispatch,
                outcome: WorkflowAttemptOutcome = .succeeded) async throws {
        let artifact = artifact(dispatch)
        let result = WorkflowStepResult(attemptID: dispatch.attempt.id, artifact: outcome == .succeeded ? artifact : nil,
            validations: outcome == .succeeded ? [
                .init(attemptID: dispatch.attempt.id, targetDigest: artifact.digest, validationID: "unit",
                      source: .synthetic, exitCode: 0, timedOut: false)
            ] : [])
        try await coordinator.finish(dispatch, expectedRevision: store.loadWorkflow(dispatch.workflowID).revision,
                                     evidence: terminated(), outcome: outcome, result: result)
    }
    func remove() { store.close(); try? FileManager.default.removeItem(at: root) }
    func reopen() throws { store.close(); store = try WorkflowStore.open(storageDirectory: root) }
    func commandRevision(_ dispatch: WorkflowDispatch) throws -> UInt64 {
        try #require(store.commands(workflowID: dispatch.workflowID).first { $0.id == dispatch.attempt.commandID }).revision
    }
}
