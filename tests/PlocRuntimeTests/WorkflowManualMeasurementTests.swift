import Foundation
import PlocCore
import Testing
@testable import PlocRuntime

@Suite(.serialized) struct WorkflowManualMeasurementTests {
    @Test(arguments: [false, true])
    func manualRetrospectiveCannotStartOutsideRegisteredBlock(started: Bool) throws {
        let f = try ManualMeasurementFixture(); defer { f.remove() }
        if started {
            _ = try f.scheduling.store.startMeasurementBlock(studyID: f.manifest.id, blockID: f.trial.blockID,
                requestID: UUID(), expectedRevision: 0)
        }
        let source = try f.scheduling.store.retrospectiveSource(f.workflow.id)
        let record = try WorkflowRetrospectiveService.collect(.init(workflowID: f.workflow.id, expectedRevision: source.workflow.revision), source: source,
            detail: .init(workflow: source.workflow, usage: nil, recoveries: [], reviews: [], requests: [], issues: [], sampledAt: Date()))
        _ = try f.scheduling.store.saveRetrospective(record, source: source)
        let start = started ? try #require(f.scheduling.store.measurementStudies().first?.startedAt(blockID: f.trial.blockID)).addingTimeInterval(7000) : Date()
        let call = WorkflowRetrospectiveCall(request: try .init(record: record), workflowID: f.workflow.id, projectID: f.workflow.projectID, startedAt: start)
        #expect(throws: WorkflowError.invalidTransition) { try f.scheduling.store.reserveRetrospectiveCall(call) }
        #expect(try f.scheduling.store.retrospectiveCalls().isEmpty)
    }

    @Test func manualSettlementCannotBypassOriginalArtifactAndValidationEvidence() async throws {
        let f = try ManualMeasurementFixture(); defer { f.remove() }
        try await f.runtime.grant([f.codex]) {
            let workspace = try f.workspace(); try await f.begin(workspace)
            let dispatch = try await f.reserve(workspace)
            try await workspace.submitManualMeasurement(dispatch, launch: f.launch(dispatch)); try await f.wait(workspace)
            let coordinator = try WorkflowCoordinator(store: f.scheduling.store, driver: WorkflowSyntheticDriver())
            try await f.scheduling.finish(coordinator, dispatch)
            try await workspace.stop(f.workflow.id, revision: f.scheduling.store.loadWorkflow(f.workflow.id).revision)
            let envelope = try await workspace.manualMeasurementEnvelope(studyID: f.manifest.id, trialID: f.trial.id)
            _ = try await workspace.importManualMeasurementUsage(envelope.encoded(), studyID: f.manifest.id, trialID: f.trial.id,
                requestID: UUID(), expectedRevision: 1)
            await #expect(throws: WorkflowArtifactError.incomplete) {
                try await workspace.settleMeasurementTrial(studyID: f.manifest.id, trialID: f.trial.id,
                    requestID: UUID(), expectedRevision: 2, externalCalls: .registeredOnly)
            }
            #expect(try await workspace.measurementDataset(studyID: f.manifest.id).observations.first { $0.trialID == f.trial.id }?.isSettled == false)
            await workspace.close()
        }
    }

    @Test func manualAdmissionRequiresStartedManualBlockAndOriginalDeadline() throws {
        let f = try ManualMeasurementFixture(); defer { f.remove() }
        #expect(throws: WorkflowError.invalidTransition) {
            try f.scheduling.store.beginManualMeasurement(studyID: f.manifest.id, trialID: f.trial.id,
                planID: f.workflow.plans[0].id, expectedRevision: 0, now: Date())
        }
        let study = try f.scheduling.store.startMeasurementBlock(studyID: f.manifest.id, blockID: f.trial.blockID,
            requestID: UUID(), expectedRevision: 0)
        let start = try #require(study.startedAt(blockID: f.trial.blockID))
        try f.scheduling.store.beginManualMeasurement(studyID: f.manifest.id, trialID: f.trial.id,
            planID: f.workflow.plans[0].id, expectedRevision: 0, now: start.addingTimeInterval(10))
        let current = try f.scheduling.store.loadWorkflow(f.workflow.id), id = UUID(), step = f.workflow.plans[0].steps[0]
        for now in [start.addingTimeInterval(-1), start.addingTimeInterval(7200)] {
            #expect(throws: WorkflowError.invalidTransition) {
                try f.scheduling.store.reserveManualMeasurement(studyID: f.manifest.id, trialID: f.trial.id,
                    stepID: step.id, inputArtifactIDs: [], callID: id, expectedRevision: current.revision, now: now)
            }
        }
        #expect(throws: WorkflowError.invalidTransition) {
            try f.scheduling.store.reserveManualMeasurement(studyID: f.manifest.id, trialID: f.manifest.assignments[1].id,
                stepID: step.id, inputArtifactIDs: [], callID: id, expectedRevision: current.revision, now: start.addingTimeInterval(10))
        }
        let dispatch = try f.scheduling.store.reserveManualMeasurement(studyID: f.manifest.id, trialID: f.trial.id,
            stepID: step.id, inputArtifactIDs: [], callID: id, expectedRevision: current.revision, now: start.addingTimeInterval(7199))
        #expect(dispatch.reservation.deadline == start.addingTimeInterval(7200))
        #expect(dispatch.manualMeasurement?.blockDeadline == dispatch.reservation.deadline)
        #expect(current.execution?.deadline == start.addingTimeInterval(7210))
    }

    @Test(arguments: [false, true])
    func manualQuestionAndApprovalUseOriginalAnswerBoundary(question: Bool) async throws {
        var source = WorkflowProviderRequestTests.provider
        if question {
            source = source.replacingOccurrences(of: "'item/commandExecution/requestApproval'", with: "'item/tool/requestUserInput'")
                .replacingOccurrences(of: "'command':'printf SYNTHETIC'", with: "'questions':[{'id':'q','question':'Synthetic question','isSecret':True}]")
                .replacingOccurrences(of: "  send({'method':'item/started'", with: "  #send({'method':'item/started'")
        }
        let f = try ManualMeasurementFixture(codexSource: source); defer { f.remove() }
        try await f.runtime.grant([f.codex]) {
            let workspace = try f.workspace(); try await f.begin(workspace)
            let dispatch = try await f.reserve(workspace)
            try await workspace.submitManualMeasurement(dispatch, launch: f.launch(dispatch))
            let deadline = ContinuousClock.now.advanced(by: .seconds(8))
            var request: WorkflowProviderRequest?
            while ContinuousClock.now < deadline {
                request = try await workspace.snapshot().requests.first
                if request?.canAnswer == true { break }
                try await Task.sleep(for: .milliseconds(20))
            }
            let shown = try #require(request), secret = "manual-synthetic-secret", id = UUID()
            #expect(shown.dispatch == dispatch && shown.canAnswer)
            _ = try await workspace.answer(shown, commandID: id, allow: true, answers: question ? ["q": secret] : [:])
            try await f.wait(workspace)
            #expect(try String(contentsOf: f.runtime.root.appendingPathComponent("answer-count"), encoding: .utf8) == "answer\n")
            await #expect(throws: (any Error).self) {
                try await workspace.answer(shown, commandID: UUID(), allow: true, answers: question ? ["q": secret] : [:])
            }
            let envelope = try await workspace.manualMeasurementEnvelope(studyID: f.manifest.id, trialID: f.trial.id)
            #expect(envelope.calls.count == 1 && envelope.calls[0].samples.isEmpty)
            #expect(!String(decoding: try envelope.encoded(), as: UTF8.self).contains(secret))
            #expect(try await workspace.snapshot(observing: false).commands.count == 1)
            await workspace.close()
        }
    }

    @Test func manualLaunchRejectsWrongContextBeforeSubmissionAndMissingOriginalUsageStaysVisible() async throws {
        let f = try ManualMeasurementFixture(); defer { f.remove() }
        try await f.runtime.grant([f.codex]) {
            let workspace = try f.workspace(); try await f.begin(workspace)
            let dispatch = try await f.reserve(workspace), launch = try f.launch(dispatch)
            var object = try #require(JSONSerialization.jsonObject(with: WorkflowDigest.encode(launch.context!)) as? [String: Any])
            var manifest = try #require(object["manifest"] as? [String: Any]); manifest["goal"] = "foreign-goal"; object["manifest"] = manifest
            let foreign = try JSONDecoder().decode(WorkflowContextPacket.self, from: JSONSerialization.data(withJSONObject: object))
            let badLaunch = try WorkflowCodexAdapter.launch(registration: launch.registration, context: foreign)
            await #expect(throws: (any Error).self) { try await workspace.submitManualMeasurement(dispatch, launch: badLaunch) }
            #expect(try await workspace.snapshot(observing: false).commands.first?.submissionStarted == false)
            try await workspace.submitManualMeasurement(dispatch, launch: launch); try await f.wait(workspace)
            try await workspace.stop(f.workflow.id, revision: f.scheduling.store.loadWorkflow(f.workflow.id).revision)
            let original = try await workspace.manualMeasurementEnvelope(studyID: f.manifest.id, trialID: f.trial.id)
            _ = try await workspace.importManualMeasurementUsage(original.encoded(), studyID: f.manifest.id, trialID: f.trial.id,
                requestID: UUID(), expectedRevision: 1)
            _ = try await workspace.settleMeasurementTrial(studyID: f.manifest.id, trialID: f.trial.id,
                requestID: UUID(), expectedRevision: 2, externalCalls: .registeredOnly)
            await workspace.close()
            let file = f.scheduling.store.directory.appendingPathComponent("runtimes/\(dispatch.attempt.id)/usage.json")
            try FileManager.default.moveItem(at: file, to: file.appendingPathExtension("saved"))
            let reopened = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.scheduling.root))
            await #expect(throws: WorkflowError.invalidReference) {
                try await reopened.manualMeasurementEnvelope(studyID: f.manifest.id, trialID: f.trial.id)
            }
            let data = try await reopened.measurementDataset(studyID: f.manifest.id)
            let value = try #require(data.observations.first { $0.trialID == f.trial.id })
            #expect(!value.isSettled && value.usage.first { $0.provider == .codex }?.expectedCalls == 1)
            #expect(value.usage.first { $0.provider == .codex }?.inputTokens == nil)
            #expect(!FileManager.default.fileExists(atPath: file.path))
            await reopened.close()
        }
    }

    @Test(arguments: [WorkflowRuntimeCheckpoint.afterPrepared, .afterSubmissionStarted, .afterRuntimeAccepted])
    func manualInterruptedSubmissionCannotRepeatAfterReopen(point: WorkflowRuntimeCheckpoint) async throws {
        let f = try ManualMeasurementFixture(); defer { f.remove() }
        try await f.runtime.grant([f.codex]) {
            let workspace = try f.workspace(fault: { if $0 == point { throw WorkflowStoreError.storageBlocked } })
            try await f.begin(workspace)
            let dispatch = try await f.reserve(workspace), launch = try f.launch(dispatch)
            await #expect(throws: WorkflowStoreError.storageBlocked) { try await workspace.submitManualMeasurement(dispatch, launch: launch) }
            await workspace.close()
            let reopened = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.scheduling.root))
            let before = try await reopened.snapshot(observing: false)
            await #expect(throws: (any Error).self) { try await reopened.submitManualMeasurement(dispatch, launch: launch) }
            let after = try await reopened.snapshot(observing: false)
            #expect(before.commands == after.commands && after.commands.count == 1)
            await reopened.close()
        }
    }

    @Test(arguments: [WorkflowStoreFaultPoint.afterRecordWrite, .beforeCommit, .afterCommit])
    func manualImportFailurePreservesOriginalCollectorAndRecoversOneReceipt(point: WorkflowStoreFaultPoint) async throws {
        let f = try ManualMeasurementFixture(); defer { f.remove() }
        try await f.runtime.grant([f.codex]) {
            let workspace = try f.workspace(); try await f.begin(workspace)
            let dispatch = try await f.reserve(workspace)
            try await workspace.submitManualMeasurement(dispatch, launch: f.launch(dispatch)); try await f.wait(workspace)
            let summary = try #require(try await workspace.inspect(f.workflow.id).usage)
            let reader = ManualReportReader(report: try #require(summary.attempts[0].report))
            let envelope = try await workspace.manualMeasurementEnvelope(studyID: f.manifest.id, trialID: f.trial.id)
            let usageURL = f.scheduling.store.directory.appendingPathComponent("runtimes/\(dispatch.attempt.id)/usage.json")
            let usageBytes = try Data(contentsOf: usageURL), id = UUID()
            // Closing pauses an active workflow on reopen. Capture/import against the current source.
            await workspace.close()
            let faulty = try WorkflowStore.open(storageDirectory: f.scheduling.root,
                fault: { if $0 == point { throw WorkflowStoreError.storageBlocked } })
            await #expect(throws: WorkflowStoreError.storageBlocked) {
                try await WorkflowManualMeasurement(store: faulty, reader: reader).importUsage(envelope.encoded(),
                    studyID: f.manifest.id, trialID: f.trial.id, requestID: id, expectedRevision: 1)
            }
            faulty.close()
            let reopened = try WorkflowStore.open(storageDirectory: f.scheduling.root); defer { reopened.close() }
            #expect(try reopened.measurementStudies().first?.revision == (point == .afterCommit ? 2 : 1))
            let service = WorkflowManualMeasurement(store: reopened, reader: reader)
            let saved = try await service.importUsage(envelope.encoded(), studyID: f.manifest.id, trialID: f.trial.id,
                requestID: id, expectedRevision: 1)
            #expect(saved.manualUsageImports(trialID: f.trial.id).count == 1)
            #expect(try Data(contentsOf: usageURL) == usageBytes)
        }
    }

    @Test func manualImportDetectsStudyMutationDuringReadAndCallerCancellation() async throws {
        let f = try ManualMeasurementFixture(); defer { f.remove() }
        try await f.runtime.grant([f.codex]) {
            let workspace = try f.workspace(); try await f.begin(workspace)
            let dispatch = try await f.reserve(workspace)
            try await workspace.submitManualMeasurement(dispatch, launch: f.launch(dispatch)); try await f.wait(workspace)
            let summary = try #require(try await workspace.inspect(f.workflow.id).usage)
            let report = try #require(summary.attempts[0].report)
            let reader = ManualReportReader(report: report, beforeReturn: {
                _ = try f.scheduling.store.startMeasurementBlock(studyID: f.manifest.id, blockID: f.manifest.blocks[1].id,
                    requestID: UUID(), expectedRevision: 1)
            })
            await #expect(throws: WorkflowError.conflict) {
                try await WorkflowManualMeasurement(store: f.scheduling.store, reader: reader).envelope(studyID: f.manifest.id, trialID: f.trial.id)
            }
            let cancelledReader = ManualReportReader(report: report, beforeReturn: { throw CancellationError() })
            await #expect(throws: CancellationError.self) {
                try await WorkflowManualMeasurement(store: f.scheduling.store, reader: cancelledReader).envelope(studyID: f.manifest.id, trialID: f.trial.id)
            }
            #expect(try await workspace.measurementStudies().first?.manualUsageImports(trialID: f.trial.id).isEmpty == true)
            await workspace.close()
        }
    }

    @Test func reopenedManualReservationCannotBeSubmittedOrBecomeAnUnknownNewStart() async throws {
        let f = try ManualMeasurementFixture(); defer { f.remove() }
        let original = try f.workspace(); try await f.begin(original)
        let dispatch = try await f.reserve(original), launch = try f.launch(dispatch)
        await original.close()
        let reopened = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.scheduling.root))
        let paused = try #require(try await reopened.snapshot(observing: false).workflows.first { $0.id == f.workflow.id })
        try await reopened.resume(f.workflow.id, revision: paused.revision)
        let before = try await reopened.snapshot(observing: false)
        await #expect(throws: (any Error).self) { try await reopened.submitManualMeasurement(dispatch, launch: launch) }
        let after = try await reopened.snapshot(observing: false)
        #expect(before.commands == after.commands)
        #expect(after.commands.first?.submissionStarted == false)
        #expect(!FileManager.default.fileExists(atPath: f.scheduling.store.directory.appendingPathComponent("runtimes/\(dispatch.attempt.id)").path))
        await reopened.close()
    }

    @Test func manualAndAutomaticCallsShareCapacityAndManualCallsNeverAutoRetry() async throws {
        let f = try WorkflowSchedulingFixture(); defer { f.remove() }
        let setup = try studyExecutionSetup(f)
        _ = try f.store.startMeasurementBlock(studyID: setup.manifest.id, blockID: setup.manifest.blocks[1].id,
            requestID: UUID(), expectedRevision: 1)
        for index in 2...3 {
            let workflow = setup.workflows[index], assignment = setup.manifest.assignments[index]
            try f.store.beginManualMeasurement(studyID: setup.manifest.id, trialID: assignment.id,
                planID: workflow.plans[0].id, expectedRevision: 0, now: Date())
            _ = try f.store.reserveManualMeasurement(studyID: setup.manifest.id, trialID: assignment.id,
                stepID: workflow.plans[0].steps[0].id, inputArtifactIDs: [], callID: UUID(),
                expectedRevision: f.store.loadWorkflow(workflow.id).revision, now: Date())
        }
        let coordinator = try WorkflowCoordinator(store: f.store, driver: WorkflowSyntheticDriver()), workflow = setup.workflows[0]
        try f.store.transitionWorkflow(workflow.id, to: .planning, expectedRevision: 0)
        try f.store.transitionWorkflow(workflow.id, to: .awaitingPlanApproval, expectedRevision: 1)
        try await coordinator.activateSynthetic(workflow.id, planID: workflow.plans[0].id, expectedRevision: 2, now: Date())
        #expect(try f.store.reserveNext(now: Date()) == nil)
        #expect(try f.store.workflows().flatMap(\.attempts).count == 2)
        let oracle = PlanningOracle()
        let planner = WorkflowPlanningService(store: f.store, provider: oracle)
        await #expect(throws: WorkflowError.invalidTransition) {
            try await planner.generate(setup.workflows[2].id, expectedRevision: f.store.loadWorkflow(setup.workflows[2].id).revision)
        }
        #expect(await oracle.roles.isEmpty)
    }

    @Test(arguments: [WorkflowStoreFaultPoint.afterRecordWrite, .beforeCommit, .afterCommit])
    func manualReservationFailureReopensWithoutLosingOrDuplicatingCall(point: WorkflowStoreFaultPoint) throws {
        let f = try ManualMeasurementFixture(); defer { f.remove() }
        _ = try f.scheduling.store.startMeasurementBlock(studyID: f.manifest.id, blockID: f.trial.blockID,
            requestID: UUID(), expectedRevision: 0)
        try f.scheduling.store.beginManualMeasurement(studyID: f.manifest.id, trialID: f.trial.id,
            planID: f.workflow.plans[0].id, expectedRevision: 0, now: Date())
        let revision = try f.scheduling.store.loadWorkflow(f.workflow.id).revision, callID = UUID()
        f.scheduling.store.close()
        let faulty = try WorkflowStore.open(storageDirectory: f.scheduling.root,
            fault: { if $0 == point { throw WorkflowStoreError.storageBlocked } })
        #expect(throws: WorkflowStoreError.storageBlocked) {
            try faulty.reserveManualMeasurement(studyID: f.manifest.id, trialID: f.trial.id,
                stepID: f.workflow.plans[0].steps[0].id, inputArtifactIDs: [], callID: callID, expectedRevision: revision, now: Date())
        }
        faulty.close()
        let reopened = try WorkflowStore.open(storageDirectory: f.scheduling.root); defer { reopened.close() }
        #expect(try reopened.commands(workflowID: f.workflow.id).count == (point == .afterCommit ? 1 : 0))
        let dispatch = try reopened.reserveManualMeasurement(studyID: f.manifest.id, trialID: f.trial.id,
            stepID: f.workflow.plans[0].steps[0].id, inputArtifactIDs: [], callID: callID, expectedRevision: revision, now: Date())
        #expect(dispatch.attempt.id == callID)
        #expect(try reopened.commands(workflowID: f.workflow.id).count == 1)
    }

    @Test func partialManualUsageCannotSettleAndMissingCallCannotDisappearFromImport() async throws {
        let f = try ManualMeasurementFixture(codexSource: WorkflowUsageTests.codex.replacingOccurrences(of: "'status':'completed'", with: "'status':'interrupted'"))
        defer { f.remove() }
        try await f.runtime.grant([f.codex]) {
            let workspace = try f.workspace(); try await f.begin(workspace)
            let dispatch = try await f.reserve(workspace)
            try await workspace.submitManualMeasurement(dispatch, launch: f.launch(dispatch)); try await f.wait(workspace)
            let envelope = try await workspace.manualMeasurementEnvelope(studyID: f.manifest.id, trialID: f.trial.id)
            #expect(envelope.calls[0].finalBoundary == false)
            _ = try await f.reserve(workspace, role: .planning)
            // Stabilize the new command's first observation before testing population/usage.
            // A concurrent command-only change is separately required to reject the read.
            _ = try await workspace.snapshot()
            await #expect(throws: WorkflowError.invalidReference) {
                try await workspace.importManualMeasurementUsage(envelope.encoded(), studyID: f.manifest.id, trialID: f.trial.id,
                    requestID: UUID(), expectedRevision: 1)
            }
            let dataset = try await workspace.measurementDataset(studyID: f.manifest.id)
            let usage = try #require(dataset.observations.first { $0.trialID == f.trial.id }?.usage.first { $0.provider == .codex })
            #expect(usage.expectedCalls == 2 && usage.completeCalls == 0 && usage.inputTokens == 150 && !usage.ledgerComplete)
            await workspace.close()
        }
    }

    @Test func manualWorkspaceCollectsAllRolesImportsExactLedgerAndReopensWithoutLaunching() async throws {
        let f = try ManualMeasurementFixture(); defer { f.remove() }
        try await f.runtime.grant([f.codex, f.claude, URL(fileURLWithPath: "/usr/bin/sandbox-exec")]) {
            let workspace = try f.workspace()
            try await f.begin(workspace)
            var contexts: [UUID: String] = [:]
            for role in [WorkflowRole.retrospective, .implementation, .planning, .review] {
                let dispatch = try await f.reserve(workspace, role: role)
                let launch = try f.launch(dispatch)
                contexts[dispatch.attempt.id] = try launch.context?.manifest.digest
                try await workspace.submitManualMeasurement(dispatch, launch: launch)
                try await f.wait(workspace)
                await #expect(throws: (any Error).self) { try await workspace.submitManualMeasurement(dispatch, launch: launch) }
                #expect(try await workspace.snapshot(observing: false).commands.count == contexts.count)
            }
            let summary = try #require(try await workspace.inspect(f.workflow.id).usage)
            #expect(summary.attempts.count == 4 && summary.planningCalls.isEmpty && summary.retrospectiveCalls.isEmpty)
            #expect(summary.providers.first { $0.provider == .codex }?.inputTokens == 450)
            #expect(summary.providers.first { $0.provider == .claude }?.inputTokens == 100)
            for call in summary.attempts {
                #expect(call.report?.record.configurationEvidence?.contextManifestDigest == contexts[call.attempt.id])
                if call.attempt.role == .retrospective { #expect(call.report?.record.configurationEvidence?.instructionScope == .retrospectiveContract) }
            }
            let source = try f.scheduling.store.measurementStudySource(f.workflow.id)
            for limit in [600, 400] {
                let evidence = try #require(summary.attempts[0].report?.record.configurationEvidence)
                let configuration = WorkflowStudyConfiguration(providers: try summary.attempts.map { call in
                    .init(role: call.attempt.role, provider: call.attempt.provider,
                        requestedModel: call.attempt.role == .review ? "synthetic-review" : "synthetic-model", effort: "high", cliVersion: "synthetic",
                        executableDigest: try #require(call.report?.record.configurationEvidence?.executableDigest))
                }, policy: source.workflow.policy, instructionVersion: evidence.instructionVersion, instructionsDigest: evidence.instructionsDigest,
                    reviewCheckpoints: [.plan, .candidate], cacheState: .unobserved,
                    executionBounds: .init(planningCallTimeoutSeconds: limit, retrospectiveCallTimeoutSeconds: limit),
                    retrospectiveInstructions: .init(version: evidence.instructionVersion, digest: evidence.instructionsDigest))
                let assignment = WorkflowStudyAssignment(id: f.trial.id, blockID: f.trial.blockID,
                    workflowID: f.workflow.id, projectID: f.workflow.projectID, baseOID: f.trial.baseOID,
                    requirements: f.trial.requirements, rubricVersion: f.trial.rubricVersion, checks: f.trial.checks, configuration: configuration)
                let audit = try WorkflowStudyConfigurationAudit.inspect(assignment: assignment, source: source, summary: summary)
                #expect(audit.findings.filter { $0.issue == .callBoundsMismatch }.count == (limit == 600 ? 0 : 3))
            }
            try await workspace.stop(f.workflow.id, revision: f.scheduling.store.loadWorkflow(f.workflow.id).revision)
            let envelope = try await workspace.manualMeasurementEnvelope(studyID: f.manifest.id, trialID: f.trial.id)
            let bytes = try envelope.encoded(), id = UUID()
            let saved = try await workspace.importManualMeasurementUsage(bytes, studyID: f.manifest.id, trialID: f.trial.id,
                requestID: id, expectedRevision: 1)
            #expect(saved.manualUsageImports(trialID: f.trial.id).last?.matchesOriginalCollector == true)
            #expect(try await workspace.importManualMeasurementUsage(bytes, studyID: f.manifest.id, trialID: f.trial.id,
                requestID: id, expectedRevision: 1) == saved)
            let before = try await workspace.measurementDataset(studyID: f.manifest.id)
            #expect(before.observations.first { $0.trialID == f.trial.id }?.isSettled == false)
            _ = try await workspace.settleMeasurementTrial(studyID: f.manifest.id, trialID: f.trial.id,
                requestID: UUID(), expectedRevision: 2, externalCalls: .registeredOnly)
            let data = try await workspace.measurementDataset(studyID: f.manifest.id)
            #expect(data.observations.first { $0.trialID == f.trial.id }?.isSettled == true)
            #expect(data.observations.first { $0.trialID == f.trial.id }?.outcome == .cancelled)
            #expect(data.observations.flatMap(\.usage).allSatisfy { $0.configurationDigest == nil })
            let package = try WorkflowMeasurementExport.make(data), exported = package.files.values.map { String(decoding: $0, as: UTF8.self) }.joined()
            for privateText in [f.runtime.root.path, f.workflow.goal, f.trial.id.uuidString, envelope.calls[0].bindingDigest, "same-thread", "manual-private-instruction"] {
                #expect(!exported.contains(privateText))
            }
            await workspace.close()
            let reopened = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.scheduling.root))
            #expect(try await reopened.manualMeasurementEnvelope(studyID: f.manifest.id, trialID: f.trial.id).encoded() == bytes)
            #expect(try await reopened.measurementDataset(studyID: f.manifest.id) == data)
            #expect(try await reopened.snapshot(observing: false).commands.count == 4)
            await reopened.close()
        }
    }

    @Test func manualImportRejectsMissingDuplicateForeignUnknownAndChangedProviderNumbers() async throws {
        let f = try ManualMeasurementFixture(); defer { f.remove() }
        try await f.runtime.grant([f.codex]) {
            let workspace = try f.workspace(); try await f.begin(workspace)
            let dispatch = try await f.reserve(workspace)
            try await workspace.submitManualMeasurement(dispatch, launch: f.launch(dispatch)); try await f.wait(workspace)
            let envelope = try await workspace.manualMeasurementEnvelope(studyID: f.manifest.id, trialID: f.trial.id)
            let original = try envelope.encoded(), originalSource = try f.scheduling.store.loadWorkflow(f.workflow.id)
            for mutation in ["missing", "duplicate", "foreignTrial", "foreignCall", "number", "unknown", "duplicateKey", "version"] {
                let bytes: Data
                if mutation == "duplicateKey" {
                    bytes = Data(String(decoding: original, as: UTF8.self).replacingOccurrences(of: "\"version\":1", with: "\"version\":1,\"version\":1").utf8)
                } else {
                    var object = try #require(JSONSerialization.jsonObject(with: original) as? [String: Any])
                    var calls = try #require(object["calls"] as? [[String: Any]])
                    switch mutation {
                    case "missing": calls = []
                    case "duplicate": calls += calls
                    case "foreignTrial": object["trialID"] = UUID().uuidString
                    case "foreignCall": calls[0]["callID"] = UUID().uuidString
                    case "number":
                        var samples = try #require(calls[0]["samples"] as? [[String: Any]])
                        var totals = try #require(samples[0]["total"] as? [String: Any])
                        totals["inputTokens"] = 999; totals["totalTokens"] = 1019; samples[0]["total"] = totals; calls[0]["samples"] = samples
                    case "unknown": calls[0]["prompt"] = "never import raw input"
                    default: object["version"] = 2
                    }
                    object["calls"] = calls
                    let edited = try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys, .withoutEscapingSlashes])
                    // Use the canonical typed encoding except when testing an unknown field.
                    bytes = mutation == "unknown" ? edited : try WorkflowDigest.encode(JSONDecoder().decode(WorkflowManualUsageEnvelope.self, from: edited))
                }
                await #expect(throws: (any Error).self) {
                    try await workspace.importManualMeasurementUsage(bytes, studyID: f.manifest.id, trialID: f.trial.id,
                        requestID: UUID(), expectedRevision: 1)
                }
            }
            #expect(try f.scheduling.store.loadWorkflow(f.workflow.id) == originalSource)
            #expect(try await workspace.measurementStudies().first?.revision == 1)
            #expect(try await workspace.manualMeasurementEnvelope(studyID: f.manifest.id, trialID: f.trial.id) == envelope)
            await workspace.close()
        }
    }

    @Test func manualNumbersStayManualAndCannotSettleOrReplaceProviderUsage() async throws {
        let f = try ManualMeasurementFixture(); defer { f.remove() }
        try await f.runtime.grant([f.codex]) {
            let workspace = try f.workspace(); try await f.begin(workspace)
            let dispatch = try await f.reserve(workspace)
            try await workspace.submitManualMeasurement(dispatch, launch: f.launch(dispatch)); try await f.wait(workspace)
            try await workspace.stop(f.workflow.id, revision: f.scheduling.store.loadWorkflow(f.workflow.id).revision)
            let original = try await workspace.manualMeasurementEnvelope(studyID: f.manifest.id, trialID: f.trial.id)
            let manual = WorkflowManualUsageEnvelope(version: 1, studyID: original.studyID, trialID: original.trialID,
                workflowID: original.workflowID, projectID: original.projectID, source: .manual, calls: original.calls)
            var object = try #require(JSONSerialization.jsonObject(with: manual.encoded()) as? [String: Any])
            var calls = try #require(object["calls"] as? [[String: Any]])
            var samples = try #require(calls[0]["samples"] as? [[String: Any]])
            for index in samples.indices {
                var counts = try #require(samples[index]["total"] as? [String: Any])
                counts["inputTokens"] = 999; counts["totalTokens"] = 1019; samples[index]["total"] = counts
            }
            calls[0]["samples"] = samples; object["calls"] = calls
            let entered = try JSONDecoder().decode(WorkflowManualUsageEnvelope.self, from: JSONSerialization.data(withJSONObject: object))
            let saved = try await workspace.importManualMeasurementUsage(entered.encoded(), studyID: f.manifest.id, trialID: f.trial.id,
                requestID: UUID(), expectedRevision: 1)
            #expect(saved.manualUsageImports(trialID: f.trial.id).last?.matchesOriginalCollector == false)
            await #expect(throws: WorkflowError.invalidTransition) {
                try await workspace.settleMeasurementTrial(studyID: f.manifest.id, trialID: f.trial.id,
                    requestID: UUID(), expectedRevision: 2, externalCalls: .registeredOnly)
            }
            let data = try await workspace.measurementDataset(studyID: f.manifest.id)
            #expect(data.observations.first { $0.trialID == f.trial.id }?.usage.first { $0.provider == .codex }?.inputTokens == 150)
            #expect(try await workspace.manualMeasurementEnvelope(studyID: f.manifest.id, trialID: f.trial.id) == original)
            await workspace.close()
        }
    }

    @Test func manualReservationUsesOnlyExplicitStepInputsAndRetainsUnknownSlots() async throws {
        let f = try WorkflowSchedulingFixture(); defer { f.remove() }
        let setup = try studyExecutionSetup(f), workflow = setup.workflows[2]
        let assignment = setup.manifest.assignments[2]
        _ = try f.store.startMeasurementBlock(studyID: setup.manifest.id, blockID: assignment.blockID,
            requestID: UUID(), expectedRevision: 1)
        try f.store.beginManualMeasurement(studyID: setup.manifest.id, trialID: assignment.id,
            planID: workflow.plans[0].id, expectedRevision: 0, now: Date())
        let current = try f.store.loadWorkflow(workflow.id), callID = UUID()
        #expect(throws: WorkflowError.invalidReference) {
            try f.store.reserveManualMeasurement(studyID: setup.manifest.id, trialID: assignment.id,
                stepID: UUID(), inputArtifactIDs: [], callID: callID, expectedRevision: current.revision, now: Date())
        }
        #expect(throws: WorkflowError.invalidReference) {
            try f.store.reserveManualMeasurement(studyID: setup.manifest.id, trialID: assignment.id,
                stepID: workflow.plans[0].steps[0].id, inputArtifactIDs: [UUID()], callID: callID,
                expectedRevision: current.revision, now: Date())
        }
        let dispatch = try f.store.reserveManualMeasurement(studyID: setup.manifest.id, trialID: assignment.id,
            stepID: workflow.plans[0].steps[0].id, inputArtifactIDs: [], callID: callID,
            expectedRevision: current.revision, now: Date())
        #expect(dispatch.manualMeasurement?.trialID == assignment.id)
        #expect(try f.store.reserveManualMeasurement(studyID: setup.manifest.id, trialID: assignment.id,
            stepID: dispatch.attempt.stepID, inputArtifactIDs: [], callID: callID,
            expectedRevision: current.revision, now: Date()) == dispatch)
        #expect(throws: WorkflowError.conflict) {
            try f.store.reserveManualMeasurement(studyID: setup.manifest.id, trialID: assignment.id,
                stepID: dispatch.attempt.stepID, inputArtifactIDs: [], callID: UUID(),
                expectedRevision: f.store.loadWorkflow(workflow.id).revision, now: Date())
        }
        #expect(try f.store.commands(workflowID: workflow.id).count == 1)
    }

    @Test func manualAssignmentIsNeverSelectedByAutomaticScheduler() async throws {
        let f = try WorkflowSchedulingFixture(); defer { f.remove() }
        let setup = try studyExecutionSetup(f), workflow = setup.workflows[2]
        _ = try f.store.startMeasurementBlock(studyID: setup.manifest.id, blockID: setup.manifest.blocks[1].id,
            requestID: UUID(), expectedRevision: 1)
        let coordinator = try WorkflowCoordinator(store: f.store, driver: WorkflowSyntheticDriver())
        try f.store.transitionWorkflow(workflow.id, to: .planning, expectedRevision: 0)
        try f.store.transitionWorkflow(workflow.id, to: .awaitingPlanApproval, expectedRevision: 1)
        try await coordinator.activateSynthetic(workflow.id, planID: workflow.plans[0].id, expectedRevision: 2, now: Date())
        #expect(try f.store.reserveNext(now: Date(), workflowID: workflow.id) == nil)
        #expect(try f.store.commands(workflowID: workflow.id).isEmpty)
    }
}

private struct ManualReportReader: WorkflowUsageReader {
    let report: WorkflowUsageReport
    var beforeReturn: @Sendable () throws -> Void = {}
    func usage(_ dispatch: WorkflowDispatch) async throws -> WorkflowUsageReport? {
        try beforeReturn(); return report
    }
}

final class ManualMeasurementFixture: @unchecked Sendable {
    let scheduling: WorkflowSchedulingFixture
    let runtime: RuntimeFixture
    let workflow: WorkflowRecord
    let manifest: WorkflowStudyManifest
    let codex: URL
    let claude: URL
    var trial: WorkflowStudyAssignment { manifest.assignments[0] }
    init(codexSource: String = WorkflowUsageTests.codex, policy: WorkflowPolicy = .init()) throws {
        let scheduling = try WorkflowSchedulingFixture()
        self.scheduling = scheduling; runtime = try .init()
        let project = scheduling.project(); try scheduling.store.saveProject(project)
        var workflow = WorkflowRecord(projectID: project.id, goal: "manual-private-goal", policy: policy)
        workflow.plans = [try .init(workflowID: workflow.id, version: 1,
            steps: [WorkflowRole.planning, .implementation, .review, .retrospective].map { scheduling.step(role: $0) })]
        try scheduling.store.createWorkflow(workflow); self.workflow = workflow
        let otherProject = scheduling.project(); try scheduling.store.saveProject(otherProject)
        let other = WorkflowRecord(projectID: otherProject.id, goal: "B")
        try scheduling.store.createWorkflow(other)
        let pair = UUID(), a = UUID(), b = UUID()
        manifest = .init(protocolVersion: 1, protocolText: "human selects all calls and inputs", assignmentSeed: 4, appVersion: "synthetic",
            blocks: [.init(id: a, pairID: pair, condition: .manual, durationSeconds: 7200),
                .init(id: b, pairID: pair, condition: .workflow, durationSeconds: 7200)],
            assignments: [workflow, other].enumerated().map { index, record in
                .init(blockID: index == 0 ? a : b, workflowID: record.id, projectID: record.projectID,
                    baseOID: String(repeating: "a", count: 40), requirements: ["fixed"], rubricVersion: 1,
                    checks: [.init(validationID: "unit", commandDigest: WorkflowDigest.hash(Data("unit".utf8)), fixedFiles: [:])])
            })
        _ = try scheduling.store.registerMeasurementStudy(manifest)
        codex = runtime.root.appendingPathComponent("manual-codex.py")
        claude = runtime.root.appendingPathComponent("manual-claude.py")
        let readOnlySource = codexSource.replacingOccurrences(of: " elif method=='thread/start':",
            with: " elif method=='config/read': send({'id':ident,'result':{'config':{'features':{'apps':False,'hooks':False,'plugins':False,'enable_mcp_apps':False}}}})\n elif method=='mcpServerStatus/list': send({'id':ident,'result':{'data':[]}})\n elif method=='thread/start':")
            .replacingOccurrences(of: "'model':'synthetic-model'", with: "'model':'synthetic-model','sandbox':{'type':'readOnly'},'approvalPolicy':'never'")
        try Data(readOnlySource.utf8).write(to: codex)
        try Data(Self.claudeSource.utf8).write(to: claude)
        for script in [codex, claude] { try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: script.path) }
    }
    func workspace(fault: @escaping @Sendable (WorkflowRuntimeCheckpoint) throws -> Void = { _ in }) throws -> WorkflowWorkspace {
        let launches = WorkflowWorkspaceLaunches(), store = scheduling.store
        let binding = try WorkflowRuntimeBinding(store: store, launch: { try launches.get($0.attempt.id) }, fault: fault)
        return try WorkflowWorkspace(store: store, runtime: binding, coordinator: .init(store: store, driver: binding), launches: launches)
    }
    func begin(_ workspace: WorkflowWorkspace) async throws {
        _ = try await workspace.startMeasurementBlock(studyID: manifest.id, blockID: trial.blockID, requestID: UUID(), expectedRevision: 0)
        try await workspace.beginManualMeasurement(studyID: manifest.id, trialID: trial.id,
            planID: workflow.plans[0].id, expectedRevision: 0)
    }
    func reserve(_ workspace: WorkflowWorkspace, role: WorkflowRole = .implementation) async throws -> WorkflowDispatch {
        try await workspace.reserveManualMeasurement(studyID: manifest.id, trialID: trial.id,
            stepID: #require(workflow.plans[0].steps.first { $0.role == role }).id, inputArtifactIDs: [], callID: UUID(),
            expectedRevision: scheduling.store.loadWorkflow(workflow.id).revision)
    }
    func launch(_ dispatch: WorkflowDispatch) throws -> WorkflowRuntimeLaunch {
        let project = try scheduling.store.project(workflow.projectID), plan = workflow.plans[0]
        let registration = try WorkflowRegistration(project: project, provider: dispatch.attempt.provider, role: dispatch.attempt.role,
            directory: runtime.root, executable: dispatch.attempt.role == .review ? claude : codex, launcher: runtime.launcher)
        let input = WorkflowContextInput(id: "human-plan", projectID: project.id, text: String(decoding: try WorkflowDigest.encode(plan), as: UTF8.self))
        let context = try WorkflowContextPacket(projectID: project.id, workflowID: workflow.id, attemptID: dispatch.attempt.id,
            role: dispatch.attempt.role, planDigest: plan.digest, goal: workflow.goal, instructionVersion: 1, testConfigurationVersion: 1,
            instructions: [.init(id: "human", version: 1, text: "manual-private-instruction")], artifacts: [],
            requirements: [.init(input: input, kind: .plan, required: true)], inputs: [input])
        if dispatch.attempt.role == .review {
            return try WorkflowClaudeReviewer.launch(registration: registration, context: context,
                binding: .init(planHash: plan.digest, baseOID: trial.baseOID, instructionVersion: 1,
                    testConfigurationVersion: 1, manifestDigest: context.manifest.digest))
        }
        return try WorkflowCodexAdapter.launch(registration: registration, context: context)
    }
    func wait(_ workspace: WorkflowWorkspace) async throws {
        let deadline = ContinuousClock.now.advanced(by: .seconds(8))
        while ContinuousClock.now < deadline {
            if try await workspace.snapshot().commands.allSatisfy({ !$0.holdsProviderSlot }) { return }
            try await Task.sleep(for: .milliseconds(20))
        }
        let snapshot = try await workspace.snapshot()
        Issue.record("manual call did not terminate; issues: \(snapshot.issues.map(\.operation))")
        await workspace.close()
        throw WorkflowError.invalidTransition
    }
    func remove() { scheduling.remove(); runtime.remove() }
    static let claudeSource = #"""
#!/Library/Developer/CommandLineTools/usr/bin/python3
import json,sys
args=sys.argv[1:]; session=args[args.index('--session-id')+1]
body=json.loads(sys.stdin.read())
result={'schemaVersion':1,'binding':body['reviewBinding'],'coverage':{'complete':True,'omissions':[]},'findings':[],'verdict':'accept'}
print(json.dumps({'type':'result','subtype':'success','is_error':False,'session_id':session,'model':'synthetic-review','permission_denials':[],'structured_output':result,'usage':{'input_tokens':20,'cache_creation_input_tokens':30,'cache_read_input_tokens':50,'output_tokens':40}}),flush=True)
"""#
}
