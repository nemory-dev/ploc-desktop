import Foundation
import PlocCore
import PlocRuntimeProtocol

public struct WorkflowWorkspaceIssue: Sendable {
    public let workflowID: UUID
    public let attemptID: UUID?
    public let operation: String
    public let message: String
}

public struct WorkflowWorkspaceSnapshot: Sendable {
    public let workflows: [WorkflowRecord]
    public let commands: [WorkflowCommandIntent]
    public let issues: [WorkflowWorkspaceIssue]
    public let sampledAt: Date
    public var archivedWorkflowIDs: Set<UUID> = []
    public var activeWorkflows: [WorkflowRecord] { workflows.filter { !archivedWorkflowIDs.contains($0.id) } }
    public var requests: [WorkflowProviderRequest] = []
    public var eventSequence: UInt64? = nil
    public var events: [WorkflowEvent] = []
}

public enum WorkflowWorkspaceRecovery: Sendable {
    case code(WorkflowFinalizationRecoverySnapshot, WorkflowFinalizationAbandonment?, releasedValidationIDs: Set<UUID> = [])
    case candidate(WorkflowCandidateRecoverySnapshot, WorkflowCandidateAbandonment?, releasedValidationIDs: Set<UUID> = [])
    public var attemptID: UUID {
        switch self { case .code(let s, _, _): s.attemptID; case .candidate(let s, _, _): s.attemptID }
    }
    public var workflowID: UUID {
        switch self { case .code(let s, _, _): s.workflowID; case .candidate(let s, _, _): s.workflowID }
    }
    public var confirmation: WorkflowTerminationConfirmation? {
        switch self { case .code(_, let a, _): a?.confirmation; case .candidate(_, let a, _): a?.confirmation }
    }
    public var canConfirm: Bool {
        switch self {
        case .code(let s, _, _): s.validations.allSatisfy { $0.observation != .alive && !$0.liveGroupObserved }
        case .candidate(let s, _, _): s.validations.allSatisfy { $0.observation != .alive && !$0.liveGroupObserved }
        }
    }
    public var releasesSettled: Bool {
        switch self {
        case .code(let s, _, let ids): s.validations.allSatisfy { $0.resolved || ids.contains($0.id) }
        case .candidate(let s, _, let ids): s.validations.allSatisfy { $0.resolved || ids.contains($0.id) }
        }
    }
    public var allResolved: Bool {
        switch self { case .code(let s, _, _): s.validations.allSatisfy(\.resolved); case .candidate(let s, _, _): s.validations.allSatisfy(\.resolved) }
    }
}

public struct WorkflowWorkspaceReview: Sendable {
    public let dispatch: WorkflowDispatch
    public let request: WorkflowCandidateReviewRequest?
    public let recovery: WorkflowReviewDecisionRecovery?
    public var planPreparation: WorkflowManualPlanReviewPreparation? = nil
    public var preservedPlanReview: WorkflowClaudeReview? = nil
    public var purpose: WorkflowManualReviewPurpose { request?.purpose ?? recovery?.decision.purpose ?? (planPreparation == nil ? .candidate : .plan) }
}

public struct WorkflowWorkspaceDetail: Sendable {
    public let workflow: WorkflowRecord
    public let usage: WorkflowUsageSummary?
    public let recoveries: [WorkflowWorkspaceRecovery]
    public let reviews: [WorkflowWorkspaceReview]
    public let requests: [WorkflowProviderRequest]
    public let issues: [WorkflowWorkspaceIssue]
    public let sampledAt: Date
    public var planningRecovery: WorkflowPlanningRecovery? = nil
    public var planStartRecovery: WorkflowPlanStartRecovery? = nil
    public var delivery: WorkflowDeliveryProgress? = nil
}

/// Opening/observing never activates plans or submits work. New synthetic work requires explicit commands.
/// Heavy Git/review inspection is explicit and separate from periodic process observation.
public actor WorkflowWorkspace {
    private let store: WorkflowStore
    private let runtime: WorkflowRuntimeBinding
    private let coordinator: WorkflowCoordinator
    private var bridges: [UUID: WorkflowArtifactBridge]
    private let planning: WorkflowPlanningService?
    private let retrospective: WorkflowRetrospectiveGenerator?
    private let retrospectiveProjects: Set<UUID>
    private let projects: [WorkflowPlanningProject]
    private let launches: WorkflowWorkspaceLaunches
    private var planningBusy = false
    private var mergeTask: Task<WorkflowMergeSnapshot, Error>?
    private var e2eTask: Task<WorkflowE2ESnapshot, Error>?
    private var refinementTask: Task<Void, Error>?
    private var manualFinalizationTask: Task<Bool, Error>?
    private var manualReviewPreparationTask: Task<WorkflowCandidateReviewPreparation, Error>?
    private var manualPlanDecisionTask: Task<WorkflowCandidateReviewDecision, Error>?
    private var prepared: [UUID: WorkflowDispatch] = [:]
    private var closed = false
    private var inspecting = false
    private var progressing = false
    private var progressionWaiters: [CheckedContinuation<Void, Never>] = []
    private var progression: Task<Void, Never>?
    private var manualObservation: Task<Void, Never>?
    private var runtimePoll: Task<WorkflowObservationReport, Error>?
    private var manualObservationIssues: [WorkflowWorkspaceIssue] = []
    private var manuallyObservedWorkflows = Set<UUID>()
    private var managedWorkflows = Set<UUID>()
    private var progressionIssues: [UUID: [WorkflowWorkspaceIssue]] = [:]
    private var automaticArchiveIssues: [UUID: WorkflowWorkspaceIssue] = [:]
    private let checkpoint: @Sendable (WorkflowWorkspaceCheckpoint) throws -> Void

    init(store: WorkflowStore, runtime: WorkflowRuntimeBinding, coordinator: WorkflowCoordinator,
         bridges: [UUID: WorkflowArtifactBridge] = [:], planning: WorkflowPlanningService? = nil,
         projects: [WorkflowPlanningProject] = [], launches: WorkflowWorkspaceLaunches = .init(),
         retrospective: WorkflowRetrospectiveGenerator? = nil, retrospectiveProjects: Set<UUID> = [],
         checkpoint: @escaping @Sendable (WorkflowWorkspaceCheckpoint) throws -> Void = { _ in }) {
        self.store = store; self.runtime = runtime; self.coordinator = coordinator; self.bridges = bridges
        self.planning = planning; self.projects = projects; self.launches = launches
        self.retrospective = retrospective; self.retrospectiveProjects = retrospectiveProjects
        self.checkpoint = checkpoint
    }

    public func snapshot(observing: Bool = true) async throws -> WorkflowWorkspaceSnapshot {
        let feed = try await feed(after: nil, observing: observing)
        return .init(workflows: feed.workflows, commands: feed.commands, issues: feed.issues,
            sampledAt: feed.sampledAt, archivedWorkflowIDs: feed.archivedWorkflowIDs, requests: feed.requests, eventSequence: feed.sequence, events: feed.events)
    }
    public func archives() throws -> [WorkflowArchiveRecord] {
        try requireOpen(); return try store.archives()
    }
    public func archivePreview(_ recordID: UUID) async throws -> WorkflowArchivePreview {
        try requireOpen()
        guard !planningBusy, !inspecting, !progressing else { throw WorkflowError.conflict }
        planningBusy = true; defer { planningBusy = false }
        return try await readArchivePreview(recordID)
    }
    public func archive(_ shown: WorkflowArchivePreview, requestID: UUID) async throws -> WorkflowArchiveRecord {
        try requireOpen()
        guard !planningBusy, !inspecting, !progressing else { throw WorkflowError.conflict }
        planningBusy = true; defer { planningBusy = false }
        return try await saveArchive(shown, requestID: requestID)
    }
    private func saveArchive(_ shown: WorkflowArchivePreview, requestID: UUID) async throws -> WorkflowArchiveRecord {
        if let saved = try store.archives().first(where: { $0.workflowID == shown.workflow.id }) {
            guard saved.preview == shown else { throw WorkflowError.conflict }
            automaticArchiveIssues[shown.workflow.id] = nil
            return saved
        }
        guard try await readArchivePreview(shown.recordID) == shown else { throw WorkflowError.conflict }
        try Task.checkCancellation(); try requireOpen()
        let saved = try store.saveArchive(.init(id: requestID, preview: shown))
        managedWorkflows.remove(shown.workflow.id)
        automaticArchiveIssues[shown.workflow.id] = nil
        return saved
    }
    private func archiveCompletedRetrospective(_ call: WorkflowRetrospectiveCall) async {
        guard call.resolution?.outcome == .completed else { return }
        do {
            try Task.checkCancellation(); try requireOpen()
            if try store.archives().contains(where: { $0.workflowID == call.workflowID }) {
                automaticArchiveIssues[call.workflowID] = nil
                return
            }
            let preview = try await readArchivePreview(call.request.recordID)
            _ = try await saveArchive(preview, requestID: call.id)
        } catch {
            // The retrospective was already durably resolved. Archival failure must not
            // rewrite it, repeat the provider call, or turn the saved result into failure.
            automaticArchiveIssues[call.workflowID] = .init(workflowID: call.workflowID, attemptID: nil,
                operation: "회고 저장 후 자동 보관",
                message: "회고 초안은 저장되었습니다. 보관은 확인이 필요합니다. 회고 상세에서 보관 기록을 조회하고 조건을 확인하세요. \(error)")
        }
    }
    private func readArchivePreview(_ recordID: UUID) async throws -> WorkflowArchivePreview {
        guard let record = try store.retrospectives().first(where: { $0.id == recordID }),
              let bridge = bridges[record.capture.workflowID], let retrospective,
              let call = try store.retrospectiveCalls().first(where: { $0.request.recordID == recordID && $0.resolution?.outcome == .completed })
        else { throw WorkflowArtifactError.incomplete }
        let source = try store.retrospectiveSource(record.capture.workflowID)
        guard source.project.isSynthetic, source.workflow.planning?.activeCallID == nil,
              try !store.archives().contains(where: { $0.workflowID == source.workflow.id }) else { throw WorkflowError.invalidTransition }
        let calls = try store.retrospectiveCalls().filter { $0.workflowID == source.workflow.id }
        var proofs = [try await retrospective.archiveEvidence(calls)]
        if !(source.workflow.planning?.calls.isEmpty ?? true) {
            guard let planning else { throw WorkflowArtifactError.incomplete }
            proofs.append(try await planning.archiveEvidence(source.workflow))
        }
        proofs.append(try await WorkflowArchiveEvidence.read(source: source, bridge: bridge, runtime: runtime))
        let intent = try RuntimeStoragePolicy.read(WorkflowMergeIntent.self, at: WorkflowMergeIntent.file(source.workflow.id, store: store))
        guard let merge = try await WorkflowIntegration(bridge: bridge, runtime: runtime).mergeStatus(intent.dispatch) else { throw WorkflowArtifactError.incomplete }
        proofs.append(try WorkflowArchiveEvidence.mergeHistory(intent, store: store))
        let e2e = try await bridge.runner.e2eStatus(intent, store: store)
        guard WorkflowDeliveryProgress(merge: merge, e2e: e2e).state == .completed else { throw WorkflowArtifactError.incomplete }
        let preview = try WorkflowArchivePreview(workflow: source.workflow, recordID: record.id, recordDigest: record.digest,
            callID: call.id, callDigest: WorkflowDigest.hash(WorkflowDigest.encode(call)), sourceDigest: source.digest,
            terminationDigest: WorkflowDigest.hash(WorkflowDigest.encode(proofs)), merge: merge.intent, mergeJournalDigest: merge.journalDigest, e2e: e2e)
        try preview.validate(record: record, call: call)
        guard try store.retrospectiveSource(source.workflow.id) == source,
              try store.retrospectiveCalls().filter({ $0.workflowID == source.workflow.id }) == calls else { throw WorkflowError.conflict }
        return preview
    }
    public func humanMeasurement(_ workflowID: UUID) throws -> WorkflowHumanSnapshot {
        try requireOpen(); return try store.humanMeasurement(workflowID)
    }
    /// Read-only usage projection for the performance screen; never submits or selects work.
    public func measurementUsage(_ workflowID: UUID) async throws -> WorkflowUsageSummary {
        try requireOpen()
        return try await measurementReader().summary(workflowID: workflowID)
    }
    public func measurementRegistrationReference(_ workflowID: UUID, expectedRevision: UInt64) async throws -> WorkflowStudyRegistrationReference {
        try requireOpen(); try Task.checkCancellation()
        guard !planningBusy, !progressing, !inspecting else { throw WorkflowError.conflict }
        planningBusy = true; defer { planningBusy = false }
        let record = try store.loadWorkflow(workflowID)
        guard record.revision == expectedRevision, record.state == .draft, record.execution == nil,
              record.attempts.isEmpty, record.planning?.approval == nil, (record.planning?.calls.isEmpty ?? true),
              try store.commands(workflowID: workflowID).isEmpty,
              let project = projects.first(where: { $0.id == record.projectID }),
              try store.project(record.projectID) == project.project else { throw WorkflowError.conflict }
        let current = try await project.scope()
        let scope: WorkflowPlanningScope
        if let original = record.planning?.scope {
            guard try store.improvementHistory(project.id).scope(current, version: original.improvementVersion) == original
            else { throw WorkflowAdapterError.invalidBinding }
            scope = original
        } else {
            // Human drafts deliberately have no automatic planning scope. This is an observation,
            // not a backfilled/frozen base; only explicit study registration can pin it.
            scope = current
        }
        let checks = try project.commands.map { command in
            let registered = try WorkflowValidationRunner.registeredCommand(command)
            return try WorkflowStudyCheck(validationID: command.id,
                commandDigest: WorkflowDigest.hash(WorkflowDigest.encode(registered)), fixedFiles: [:])
        }
        guard try await project.scope() == current else { throw WorkflowError.conflict }
        try requireOpen(); try Task.checkCancellation()
        guard try store.loadWorkflow(workflowID) == record, try store.commands(workflowID: workflowID).isEmpty
        else { throw WorkflowError.conflict }
        return .init(workflowID: workflowID, revision: expectedRevision, project: project.project,
            scope: scope, baseWasFrozen: record.planning != nil, commands: project.commands, checks: checks)
    }
    public func measurementStudies() throws -> [WorkflowMeasurementStudy] {
        try requireOpen(); return try store.measurementStudies()
    }
    /// Fixed evaluation history is readable after integration without granting a new merge or assessment.
    public func measurementCandidates(studyID: UUID, trialID: UUID) async throws -> [WorkflowStudyCandidate] {
        try requireOpen(); try Task.checkCancellation()
        let service = WorkflowStudyMeasurement(store: store), study = try service.load(studyID)
        let assignment = try service.assignment(trialID, in: study)
        if let entry = study.assessment(trialID: trialID), case .assess(let assessment) = entry.action,
           let evaluation = study.evaluation(trialID: trialID) {
            for proof in evaluation.validations { try proof.validate() }
            try Task.checkCancellation()
            return [.init(target: assessment.target, validations: evaluation.validations.map(\.result))]
        }
        let original = try store.loadWorkflow(assignment.workflowID), commands = try store.commands(workflowID: assignment.workflowID)
        let detail = try await inspect(assignment.workflowID)
        var values: [WorkflowStudyCandidate] = []
        for review in detail.reviews where review.request != nil || review.recovery?.applied == true {
            let preview = try await changes(review.dispatch)
            let target = WorkflowCandidateValidationTarget(candidate: preview.candidate,
                stepID: preview.dispatch.attempt.stepID, attemptID: preview.dispatch.attempt.id)
            guard preview.candidate.workflowID == assignment.workflowID, preview.candidate.projectID == assignment.projectID,
                  preview.candidate.baseOID == assignment.baseOID else { throw WorkflowError.invalidReference }
            let validations = try assignment.checks.map { check in
                guard let result = preview.validations.first(where: { $0.validationID == check.validationID }),
                      result.commandDigest == check.commandDigest, result.artifact == target else { throw WorkflowError.invalidReference }
                return result
            }
            values.append(.init(target: target, validations: validations))
        }
        try requireOpen(); try Task.checkCancellation()
        guard try service.load(studyID) == study, try store.loadWorkflow(assignment.workflowID) == original,
              try store.commands(workflowID: assignment.workflowID) == commands else { throw WorkflowError.conflict }
        return values
    }
    public func registerMeasurementStudy(_ manifest: WorkflowStudyManifest) throws -> WorkflowMeasurementStudy {
        try requireOpen(); return try store.registerMeasurementStudy(manifest)
    }
    public func startMeasurementBlock(studyID: UUID, blockID: UUID, requestID: UUID, expectedRevision: Int) throws -> WorkflowMeasurementStudy {
        try requireOpen()
        return try store.startMeasurementBlock(studyID: studyID, blockID: blockID, requestID: requestID, expectedRevision: expectedRevision)
    }
    public func manualExecutionResources(_ workflowID: UUID) throws -> WorkflowManualExecutionResources? {
        try requireOpen()
        return try WorkflowManualExecutionResources.read(workflowID, store: store)
    }
    /// Explicit resource registration only; never plans, reserves a call or submits a provider.
    public func prepareManualExecutionResources(_ workflowID: UUID, expectedRevision: UInt64,
                                                documentContracts: [WorkflowDocumentContract]) async throws -> WorkflowManualExecutionResources {
        try requireOpen(); try Task.checkCancellation()
        guard !planningBusy, !progressing, !inspecting else { throw WorkflowError.conflict }
        let record = try store.loadWorkflow(workflowID)
        try WorkflowManualExecutionResources.validatePreparation(record, expectedRevision: expectedRevision, now: Date())
        guard let project = projects.first(where: { $0.id == record.projectID }),
              let plan = record.plans.first(where: { $0.id == record.execution?.planID }),
              let study = try store.measurementStudies().first(where: { $0.isManual(workflowID) }),
              let trial = study.manifest.assignments.first(where: { $0.workflowID == workflowID })
        else { throw WorkflowError.conflict }
        planningBusy = true; defer { planningBusy = false }
        _ = try store.manualAssignment(studyID: study.id, trialID: trial.id, now: Date())
        let scope = try await project.scope()
        try requireOpen(); try Task.checkCancellation()
        guard try store.loadWorkflow(workflowID) == record else { throw WorkflowError.conflict }
        try WorkflowManualExecutionResources.validatePreparation(record, expectedRevision: expectedRevision, now: Date())
        _ = try store.manualAssignment(studyID: study.id, trialID: trial.id, now: Date())
        var result = WorkflowManualExecutionResources(workflowID: workflowID, projectID: project.id,
            planID: plan.id, planDigest: plan.digest, studyID: study.id, trialID: trial.id,
            manifestDigest: try study.manifest.digest, scope: scope, documentContracts: documentContracts, ready: false)
        try result.validate(store: store)
        let config = try result.registration(project: project, store: store)
        if let original = try manualExecutionResources(workflowID) {
            result.ready = original.ready
            guard result == original else { throw WorkflowError.conflict }
            if original.ready {
                guard bridges[workflowID] != nil else { throw WorkflowArtifactError.incomplete }
                return original
            }
        } else {
            guard bridges[workflowID] == nil,
                  try store.commands(workflowID: workflowID).allSatisfy({ !$0.submissionStarted })
            else { throw WorkflowError.conflict }
            try requireOpen(); try Task.checkCancellation()
            guard try store.loadWorkflow(workflowID) == record else { throw WorkflowError.conflict }
            try WorkflowManualExecutionResources.validatePreparation(record, expectedRevision: expectedRevision, now: Date())
            try RuntimeStoragePolicy.privateDirectory(store.directory.appendingPathComponent("execution"))
            try RuntimeStoragePolicy.privateDirectory(config.artifacts.deletingLastPathComponent())
            try RuntimeStoragePolicy.write(result, at: WorkflowManualExecutionResources.file(workflowID, store: store))
            try checkpoint(.afterManualResourceIntent)
        }
        let artifacts = try await WorkflowArtifacts.openSynthetic(project: project.project, plan: plan,
            repository: URL(fileURLWithPath: project.project.repositoryIdentity), directory: config.artifacts, lockDirectory: config.locks)
        let runner = try WorkflowValidationRunner.openSynthetic(project: project.project, plan: plan, commands: config.commands,
            launcher: config.launcher, directory: config.runner, lockDirectory: config.locks, e2eCommand: config.e2eCommand)
        try WorkflowManualExecutionResources.requireFiles(workflowID, store: store)
        try checkpoint(.afterManualResourceFiles)
        guard try await project.scope() == scope else { throw WorkflowError.conflict }
        try requireOpen(); try Task.checkCancellation()
        guard try store.loadWorkflow(workflowID) == record else { throw WorkflowError.conflict }
        try WorkflowManualExecutionResources.validatePreparation(record, expectedRevision: expectedRevision, now: Date())
        _ = try store.manualAssignment(studyID: study.id, trialID: trial.id, now: Date())
        guard try manualExecutionResources(workflowID) == result else { throw WorkflowError.conflict }
        result.ready = true
        try RuntimeStoragePolicy.write(result, at: WorkflowManualExecutionResources.file(workflowID, store: store))
        bridges[workflowID] = WorkflowArtifactBridge(store: store, artifacts: artifacts, runner: runner,
            allowedPaths: config.allowedPaths, instructions: config.instructions, instructionVersion: config.instructionVersion,
            testConfigurationVersion: config.testConfigurationVersion, documentContracts: config.documentContracts)
        try checkpoint(.afterManualResourceReady)
        return result
    }
    public func prepareManualReviewInput(_ dispatch: WorkflowDispatch, expectedRevision: UInt64,
                                        prompt: String, purpose: WorkflowManualReviewPurpose) async throws -> WorkflowManualInputPreparation {
        try await prepareManualInput(dispatch, expectedRevision: expectedRevision, prompt: prompt, purpose: purpose)
    }
    public func manualInputPreparation(_ dispatch: WorkflowDispatch) throws -> WorkflowManualInputPreparation? {
        try requireOpen()
        guard let value = try WorkflowManualInputPreparation.read(dispatch, store: store) else { return nil }
        guard let project = projects.first(where: { $0.id == dispatch.projectID }),
              let resources = try manualExecutionResources(dispatch.workflowID) else { throw WorkflowArtifactError.invalidBinding }
        _ = try resources.registration(project: project, store: store)
        if let input = value.input, let preparation = input.artifactPreparation {
            guard try WorkflowManualInputPreparation.registration(preparation, project: project) == input.registration
            else { throw WorkflowArtifactError.invalidBinding }
        }
        if let input = value.input, dispatch.attempt.role == .review {
            guard input.registration == project.reviewer else { throw WorkflowArtifactError.invalidBinding }
        }
        return value
    }
    /// Explicit producer preparation only. The human reservation fixes every dependency;
    /// this does not run a provider or validation, reserve a call, or choose a next step.
    public func prepareManualExecutionInput(_ dispatch: WorkflowDispatch, expectedRevision: UInt64,
                                             prompt: String) async throws -> WorkflowManualInputPreparation {
        try await prepareManualInput(dispatch, expectedRevision: expectedRevision, prompt: prompt, purpose: nil)
    }
    private func prepareManualInput(_ dispatch: WorkflowDispatch, expectedRevision: UInt64,
                                   prompt: String, purpose: WorkflowManualReviewPurpose?) async throws -> WorkflowManualInputPreparation {
        try requireOpen(); try Task.checkCancellation()
        guard !planningBusy, !progressing, !inspecting else { throw WorkflowError.conflict }
        try WorkflowManualInputPreparation.validatePrompt(prompt, dispatch: dispatch)
        guard (dispatch.attempt.role == .review) == (purpose != nil) else { throw WorkflowError.invalidReference }
        guard let project = projects.first(where: { $0.id == dispatch.projectID }),
              let resources = try manualExecutionResources(dispatch.workflowID), resources.ready,
              let bridge = bridges[dispatch.workflowID] else { throw WorkflowArtifactError.incomplete }
        guard purpose != .candidate || project.reviewEnabled == true else { throw WorkflowAdapterError.unsupportedCapability }
        _ = try resources.registration(project: project, store: store)
        func current() throws {
            try requireOpen(); try Task.checkCancellation()
            let record = try WorkflowArtifactBridge.current(dispatch, store: store)
            try WorkflowManualExecutionResources.validatePreparation(record, expectedRevision: expectedRevision, now: Date())
            guard let manual = dispatch.manualMeasurement,
                  manual.studyID == resources.studyID, manual.trialID == resources.trialID,
                  manual.manifestDigest == resources.manifestDigest,
                  try store.commands(workflowID: dispatch.workflowID).first(where: { $0.id == dispatch.attempt.commandID })?.submissionStarted == false
            else { throw WorkflowError.conflict }
            _ = try store.manualAssignment(studyID: manual.studyID, trialID: manual.trialID, now: Date())
        }
        try current()
        planningBusy = true; defer { planningBusy = false }
        var value = WorkflowManualInputPreparation(dispatch: dispatch, prompt: prompt, reviewPurpose: purpose)
        if let original = try manualInputPreparation(dispatch) {
            guard original.prompt == prompt, original.reviewPurpose == purpose else { throw WorkflowError.conflict }
            value = original
        }
        // Check the complete packet limit before fixing an immutable intent or creating an attempt checkout.
        switch purpose {
        case nil: _ = try await bridge.context(dispatch, manualPrompt: prompt)
        case .plan:
            let preview = try await bridge.makeManualPlanReview(dispatch, prompt: prompt)
            _ = try WorkflowClaudeReviewer.launch(registration: project.reviewer, context: preview.context, binding: preview.binding)
        case .candidate:
            let preview = try await bridge.makeReview(dispatch, manualPrompt: prompt)
            _ = try WorkflowClaudeReviewer.launch(registration: project.reviewer, preparation: preview)
        }
        try current()
        if let input = value.input {
            if let preparation = input.artifactPreparation { try await preparation.validate(dispatch: dispatch, store: store, artifacts: bridge.artifacts) }
            if let preparation = input.planReviewPreparation { try await bridge.validateManualPlanReview(preparation, dispatch: dispatch) }
            if let preparation = input.candidatePreparation { try await bridge.validateReview(preparation, dispatch: dispatch) }
            try current(); return value
        }
        let file = WorkflowManualInputPreparation.file(dispatch, store: store)
        try RuntimeStoragePolicy.privateDirectory(file.deletingLastPathComponent())
        try RuntimeStoragePolicy.write(value, at: file)
        try checkpoint(.afterManualInputIntent)
        let input: WorkflowManualExecutionInput
        switch purpose {
        case nil:
            let preparation = try await bridge.prepare(dispatch, manualPrompt: prompt)
            let registration = try WorkflowManualInputPreparation.registration(preparation, project: project)
            input = .init(dispatch: dispatch, registration: registration, context: preparation.context, artifactPreparation: preparation)
        case .plan:
            let preparation = try await bridge.prepareManualPlanReview(dispatch, prompt: prompt)
            input = .init(dispatch: dispatch, registration: project.reviewer, context: preparation.context,
                reviewBinding: preparation.binding, planReviewPreparation: preparation)
        case .candidate:
            let orchestrator = WorkflowArtifactOrchestrator(bridge: bridge, runtime: runtime, coordinator: coordinator)
            let task = Task { try await orchestrator.prepareCandidateReview(dispatch, manualPrompt: prompt) }
            manualReviewPreparationTask = task
            defer { manualReviewPreparationTask = nil }
            let preparation = try await withTaskCancellationHandler { try await task.value } onCancel: { task.cancel() }
            input = .init(dispatch: dispatch, registration: project.reviewer, context: preparation.context,
                reviewBinding: preparation.binding, candidatePreparation: preparation)
        }
        try checkpoint(.afterManualInputArtifacts)
        try current()
        _ = try input.encoded()
        guard try await project.scope() == resources.scope else { throw WorkflowError.conflict }
        try current()
        guard try manualInputPreparation(dispatch) == value else { throw WorkflowError.conflict }
        value.input = input
        try RuntimeStoragePolicy.write(value, at: file)
        try checkpoint(.afterManualInputReady)
        return value
    }
    public func finalizeManualExecutionInput(_ dispatch: WorkflowDispatch, expectedRevision: UInt64) async throws -> WorkflowStepResult {
        try requireOpen(); try Task.checkCancellation()
        guard !planningBusy, !progressing, !inspecting, manualFinalizationTask == nil,
              let manual = dispatch.manualMeasurement,
              dispatch.attempt.role != .review,
              let prepared = try manualInputPreparation(dispatch), prepared.input != nil,
              let bridge = bridges[dispatch.workflowID],
              let command = try store.commands(workflowID: dispatch.workflowID).first(where: { $0.id == dispatch.attempt.commandID }),
              command.submissionStarted, command.evidence?.decision == .terminationObserved
        else { throw WorkflowError.invalidTransition }
        let record = try WorkflowArtifactBridge.current(dispatch, store: store)
        try WorkflowManualExecutionResources.validatePreparation(record, expectedRevision: expectedRevision, now: Date())
        _ = try store.manualAssignment(studyID: manual.studyID, trialID: manual.trialID, now: Date())
        planningBusy = true; defer { manualFinalizationTask = nil; planningBusy = false }
        let orchestrator = WorkflowArtifactOrchestrator(bridge: bridge, runtime: runtime, coordinator: coordinator)
        let task = Task { try await orchestrator.finalizeSelected(dispatch) }
        manualFinalizationTask = task
        let completed = try await withTaskCancellationHandler { try await task.value } onCancel: { task.cancel() }
        try requireOpen(); try Task.checkCancellation()
        guard completed, let result = try store.loadWorkflow(dispatch.workflowID).execution?.results.first(where: { $0.attemptID == dispatch.attempt.id })
        else { throw WorkflowArtifactError.incomplete }
        return result
    }
    public func beginManualMeasurement(studyID: UUID, trialID: UUID, planID: UUID, expectedRevision: UInt64) throws {
        try requireOpen()
        guard !planningBusy, !progressing else { throw WorkflowError.conflict }
        try store.beginManualMeasurement(studyID: studyID, trialID: trialID, planID: planID, expectedRevision: expectedRevision, now: Date())
    }
    public func reserveManualMeasurement(studyID: UUID, trialID: UUID, stepID: UUID, inputArtifactIDs: [UUID],
                                         callID: UUID, expectedRevision: UInt64) throws -> WorkflowDispatch {
        try requireOpen()
        guard !planningBusy, !progressing else { throw WorkflowError.conflict }
        return try store.reserveManualMeasurement(studyID: studyID, trialID: trialID, stepID: stepID,
            inputArtifactIDs: inputArtifactIDs, callID: callID, expectedRevision: expectedRevision, now: Date())
    }
    /// The caller supplies the entire input/registration, including any verified artifact preparation.
    /// No context selection, follow-up step, automatic retry or result acceptance occurs here.
    public func submitManualMeasurement(_ dispatch: WorkflowDispatch, launch: WorkflowRuntimeLaunch) async throws {
        try requireOpen(); try Task.checkCancellation()
        guard !planningBusy, !progressing, dispatch.manualMeasurement != nil,
              try store.isManualMeasurement(dispatch.workflowID), launch.adapter != nil,
              let context = launch.context, context.manifest.attemptID == dispatch.attempt.id,
              context.manifest.workflowID == dispatch.workflowID, context.manifest.projectID == dispatch.projectID,
              context.manifest.planDigest == dispatch.planDigest, launch.registration.role == dispatch.attempt.role,
              launch.registration.provider == dispatch.attempt.provider,
              launch.registration.projectID == dispatch.projectID else { throw WorkflowError.invalidReference }
        try launch.registration.validate(); _ = try context.validatedPrompt()
        try await runtime.validateManualSubmission(dispatch, launch: launch)
        try requireOpen(); try Task.checkCancellation()
        guard !planningBusy, !progressing, Date() < dispatch.reservation.deadline,
              try store.loadWorkflow(dispatch.workflowID).execution?.control == .running,
              try store.workflows().allSatisfy({ $0.planning?.activeCallID == nil }),
              let command = try store.commands(workflowID: dispatch.workflowID).first(where: { $0.id == dispatch.attempt.commandID })
        else { throw WorkflowError.invalidTransition }
        try launches.set(launch, for: dispatch.attempt.id)
        try store.markSubmissionStarted(command.id, expectedRevision: command.revision)
        // A cancelled/failed caller may still leave an owned child. Observation belongs to
        // this workspace lifetime and never grants permission to prepare or submit another call.
        manuallyObservedWorkflows.insert(dispatch.workflowID)
        defer { startManualObservation() }
        let evidence = try await runtime.start(dispatch)
        try requireOpen()
        guard let current = try store.commands(workflowID: dispatch.workflowID).first(where: { $0.id == command.id })
        else { throw WorkflowError.invalidReference }
        try await coordinator.observe(dispatch, expectedCommandRevision: current.revision, evidence: evidence)
    }
    public func submitManualMeasurement(_ input: WorkflowManualExecutionInput) async throws {
        try requireOpen(); try Task.checkCancellation()
        guard try store.project(input.dispatch.projectID).isSynthetic else { throw WorkflowAdapterError.actualGateClosed }
        if let prepared = try manualInputPreparation(input.dispatch) {
            guard prepared.input == input else { throw WorkflowArtifactError.invalidBinding }
        }
        let launch = try input.launch(bridge: bridges[input.dispatch.workflowID])
        try await submitManualMeasurement(input.dispatch, launch: launch)
    }
    public func manualMeasurementEnvelope(studyID: UUID, trialID: UUID) async throws -> WorkflowManualUsageEnvelope {
        try requireOpen()
        return try await WorkflowManualMeasurement(store: store, reader: runtime, retrospectiveReader: retrospective).envelope(studyID: studyID, trialID: trialID)
    }
    public func importManualMeasurementUsage(_ bytes: Data, studyID: UUID, trialID: UUID, requestID: UUID,
                                             expectedRevision: Int) async throws -> WorkflowMeasurementStudy {
        try requireOpen()
        return try await WorkflowManualMeasurement(store: store, reader: runtime, retrospectiveReader: retrospective).importUsage(bytes, studyID: studyID, trialID: trialID,
            requestID: requestID, expectedRevision: expectedRevision)
    }
    public func assessMeasurementTrial(studyID: UUID, trialID: UUID, requestID: UUID, expectedRevision: Int,
                                       target: WorkflowCandidateValidationTarget, criteria: [Bool], acceptsResult: Bool) async throws -> WorkflowMeasurementStudy {
        try requireOpen()
        guard let bridge = bridges[target.candidate.workflowID] else { throw WorkflowArtifactError.incomplete }
        return try await WorkflowStudyMeasurement(store: store).assess(studyID: studyID, trialID: trialID, requestID: requestID,
            expectedRevision: expectedRevision, target: target, criteria: criteria, acceptsResult: acceptsResult, artifacts: bridge.artifacts)
    }
    public func evaluateMeasurementTrial(studyID: UUID, trialID: UUID, requestID: UUID, expectedRevision: Int,
                                         resultIDs: [UUID]) async throws -> WorkflowMeasurementStudy {
        try requireOpen()
        let service = WorkflowStudyMeasurement(store: store), study = try service.load(studyID)
        let assignment = try service.assignment(trialID, in: study)
        guard let bridge = bridges[assignment.workflowID] else { throw WorkflowArtifactError.incomplete }
        return try await service.evaluate(studyID: studyID, trialID: trialID, requestID: requestID,
            expectedRevision: expectedRevision, resultIDs: resultIDs, runner: bridge.runner, artifacts: bridge.artifacts)
    }
    public func settleMeasurementTrial(studyID: UUID, trialID: UUID, requestID: UUID, expectedRevision: Int,
                                       externalCalls: WorkflowStudyExternalCalls) async throws -> WorkflowMeasurementStudy {
        try requireOpen()
        let service = WorkflowStudyMeasurement(store: store), study = try service.load(studyID)
        let assignment = try service.assignment(trialID, in: study)
        return try await service.settle(studyID: studyID, trialID: trialID, requestID: requestID, expectedRevision: expectedRevision,
            externalCalls: externalCalls, measurement: measurementReader(), terminationEvidence: {
                try await self.measurementTerminationEvidence(assignment.workflowID)
            })
    }
    public func measurementDataset(studyID: UUID) async throws -> WorkflowMeasurementDataset {
        try requireOpen()
        return try await WorkflowStudyMeasurement(store: store).dataset(studyID: studyID, measurement: measurementReader(),
            terminationEvidence: { try await self.measurementTerminationEvidence($0) })
    }
    public func measurementConfigurationAudits(studyID: UUID) async throws -> [WorkflowStudyConfigurationAudit] {
        try requireOpen()
        return try await WorkflowStudyMeasurement(store: store).configurationAudits(studyID: studyID, measurement: measurementReader())
    }
    private func measurementReader() -> WorkflowUsageMeasurement {
        .init(store: store, reader: runtime, planningReader: planning, retrospectiveReader: retrospective)
    }
    private func measurementTerminationEvidence(_ workflowID: UUID) async throws -> String {
        try requireOpen()
        if try store.isManualMeasurement(workflowID) {
            let source = try store.measurementStudySource(workflowID)
            guard source.workflow.planning == nil, !source.commands.isEmpty,
                  source.commands.allSatisfy({ !$0.holdsProviderSlot }),
                  Set(source.commands.map(\.id)) == Set(source.workflow.attempts.map(\.commandID))
            else { throw WorkflowArtifactError.incomplete }
            var proof = try WorkflowDigest.encode(source.commands)
            var needsArtifacts = !(source.workflow.execution?.results.isEmpty ?? true)
            for command in source.commands {
                let dispatch = try JSONDecoder().decode(WorkflowDispatch.self, from: command.payload)
                guard dispatch.manualMeasurement != nil else { throw WorkflowArtifactError.incomplete }
                let evidence = try await runtime.observe(dispatch)
                guard evidence.decision == .terminationObserved else { throw WorkflowArtifactError.incomplete }
                if try await runtime.manualArtifactEvidenceRequired(dispatch) { needsArtifacts = true }
                proof.append(try WorkflowDigest.encode(evidence))
            }
            if needsArtifacts || bridges[workflowID] != nil {
                guard let bridge = bridges[workflowID] else { throw WorkflowArtifactError.incomplete }
                var proofs: [String] = []
                if !source.retrospectiveCalls.isEmpty {
                    guard let retrospective else { throw WorkflowArtifactError.incomplete }
                    proofs.append(try await retrospective.archiveEvidence(source.retrospectiveCalls))
                }
                proofs.append(try await WorkflowArchiveEvidence.read(source: store.retrospectiveSource(workflowID), bridge: bridge, runtime: runtime))
                if try RuntimeStoragePolicy.exists(WorkflowMergeIntent.file(workflowID, store: store)) {
                    let intent = try RuntimeStoragePolicy.read(WorkflowMergeIntent.self, at: WorkflowMergeIntent.file(workflowID, store: store))
                    proofs.append(try WorkflowArchiveEvidence.mergeHistory(intent, store: store))
                }
                try Task.checkCancellation(); try requireOpen()
                guard source == (try store.measurementStudySource(workflowID)) else { throw WorkflowError.conflict }
                return try WorkflowDigest.hash(WorkflowDigest.encode(proofs))
            }
            if !source.retrospectiveCalls.isEmpty {
                guard let retrospective else { throw WorkflowArtifactError.incomplete }
                proof.append(Data(try await retrospective.archiveEvidence(source.retrospectiveCalls).utf8))
            }
            if try RuntimeStoragePolicy.exists(WorkflowMergeIntent.file(workflowID, store: store)) {
                let intent = try RuntimeStoragePolicy.read(WorkflowMergeIntent.self, at: WorkflowMergeIntent.file(workflowID, store: store))
                proof.append(Data(try WorkflowArchiveEvidence.mergeHistory(intent, store: store).utf8))
            }
            try Task.checkCancellation(); try requireOpen()
            guard source == (try store.measurementStudySource(workflowID)) else { throw WorkflowError.conflict }
            return WorkflowDigest.hash(proof)
        }
        let source = try store.retrospectiveSource(workflowID)
        let calls = try store.retrospectiveCalls().filter { $0.workflowID == workflowID }
        guard let bridge = bridges[workflowID] else { throw WorkflowArtifactError.incomplete }
        var proofs: [String] = []
        if !calls.isEmpty {
            guard let retrospective else { throw WorkflowArtifactError.incomplete }
            proofs.append(try await retrospective.archiveEvidence(calls))
        }
        if !(source.workflow.planning?.calls.isEmpty ?? true) {
            guard let planning else { throw WorkflowArtifactError.incomplete }
            proofs.append(try await planning.archiveEvidence(source.workflow))
        }
        proofs.append(try await WorkflowArchiveEvidence.read(source: source, bridge: bridge, runtime: runtime))
        if try RuntimeStoragePolicy.exists(WorkflowMergeIntent.file(workflowID, store: store)) {
            let intent = try RuntimeStoragePolicy.read(WorkflowMergeIntent.self, at: WorkflowMergeIntent.file(workflowID, store: store))
            proofs.append(try WorkflowArchiveEvidence.mergeHistory(intent, store: store))
        }
        try requireOpen(); try Task.checkCancellation()
        guard try store.retrospectiveSource(workflowID) == source,
              try store.retrospectiveCalls().filter({ $0.workflowID == workflowID }) == calls else { throw WorkflowError.conflict }
        return try WorkflowDigest.hash(WorkflowDigest.encode(proofs))
    }
    public func improvementProjectIDs() throws -> Set<UUID> {
        try requireOpen(); return Set(projects.map(\.id))
    }
    public func improvementHistory(_ projectID: UUID) throws -> WorkflowImprovementHistory {
        try requireOpen(); return try store.improvementHistory(projectID)
    }
    public func recordImprovement(_ command: WorkflowImprovementCommand) throws -> WorkflowImprovementEntry {
        try requireOpen()
        guard !planningBusy, projects.contains(where: { $0.id == command.projectID }) else { throw WorkflowError.conflict }
        return try store.recordImprovement(command)
    }
    private func newPlanningScope(_ project: WorkflowPlanningProject) async throws -> WorkflowPlanningScope {
        let base = try await project.scope(); try requireOpen()
        try store.saveProject(project.project)
        let history = try store.improvementHistory(project.id)
        return try history.scope(base, version: history.applied.isEmpty ? nil : history.applied.count)
    }
    public func retrospectives() throws -> [WorkflowRetrospectiveRecord] {
        try requireOpen(); return try store.retrospectives()
    }
    public func retrospectiveCalls() throws -> [WorkflowRetrospectiveCall] {
        try requireOpen(); return try store.retrospectiveCalls()
    }
    public func retrospectiveProjectIDs() throws -> Set<UUID> {
        try requireOpen(); return retrospectiveProjects
    }
    public func generateRetrospective(_ request: WorkflowRetrospectiveDraftRequest) async throws -> WorkflowRetrospectiveCall {
        try requireOpen()
        guard !planningBusy, !inspecting, !progressing, let retrospective,
              let record = try store.retrospectives().first(where: { $0.id == request.recordID }),
              retrospectiveProjects.contains(record.projectID) else { throw WorkflowAdapterError.unsupportedCapability }
        planningBusy = true; defer { planningBusy = false }
        let call = try await retrospective.generate(request)
        await archiveCompletedRetrospective(call)
        return call
    }
    public func refreshRetrospective(_ id: UUID) async throws -> WorkflowRetrospectiveCall {
        try requireOpen()
        guard !planningBusy, !inspecting, !progressing, let retrospective else { throw WorkflowError.conflict }
        planningBusy = true; defer { planningBusy = false }
        let call = try await retrospective.refresh(id)
        await archiveCompletedRetrospective(call)
        return call
    }
    public func captureRetrospective(_ capture: WorkflowRetrospectiveCapture) async throws -> WorkflowRetrospectiveRecord {
        try requireOpen(); try Task.checkCancellation()
        if let saved = try store.retrospectives().first(where: { $0.id == capture.id }) {
            guard saved.capture == capture else { throw WorkflowError.conflict }; return saved
        }
        let source = try store.retrospectiveSource(capture.workflowID)
        guard source.workflow.revision == capture.expectedRevision else { throw WorkflowError.conflict }
        guard source.project.isSynthetic else { throw WorkflowAdapterError.actualGateClosed }
        let detail = try await inspect(capture.workflowID)
        var contexts: [UUID: WorkflowContextManifest] = [:], issues: [WorkflowRetrospectiveIssue] = []
        for command in source.commands {
            try Task.checkCancellation()
            do {
                let dispatch = try JSONDecoder().decode(WorkflowDispatch.self, from: command.payload)
                if let manifest = try await runtime.retrospectiveManifest(dispatch) { contexts[dispatch.attempt.id] = manifest }
                else { issues.append(.init(sourceID: "context:\(dispatch.attempt.id)", message: "원래 전달 manifest를 확인하지 못했습니다.")) }
            } catch is CancellationError { throw CancellationError() }
            catch { issues.append(.init(sourceID: "command:\(command.id)", message: "원래 전달 manifest 조회 실패: \(error)")) }
        }
        try requireOpen(); try Task.checkCancellation()
        let record = try WorkflowRetrospectiveService.collect(capture, source: source, detail: detail, contexts: contexts, contextIssues: issues)
        return try store.saveRetrospective(record, source: source)
    }
    public func recordHumanMeasurement(_ command: WorkflowHumanCommand) throws -> WorkflowHumanSnapshot {
        try requireOpen(); try Task.checkCancellation()
        _ = try store.recordHumanMeasurement(command)
        return try store.humanMeasurement(command.workflowID)
    }
    public func updates(after sequence: UInt64?) async throws -> WorkflowWorkspaceFeed {
        try await feed(after: sequence, observing: true)
    }
    private func feed(after sequence: UInt64?, observing: Bool) async throws -> WorkflowWorkspaceFeed {
        try requireOpen()
        var issues: [WorkflowWorkspaceIssue] = []
        if observing {
            let report = try await observeRuntime()
            issues = report.failures.map { .init(workflowID: $0.workflowID, attemptID: nil, operation: "실행 관측", message: String(describing: $0.error)) }
        }
        let requests = try await WorkflowRequestRouter(store: store, runtime: runtime).refresh()
        issues += requests.failures.map { .init(workflowID: $0.workflowID, attemptID: nil,
            operation: "제공자 요청 조회", message: String(describing: $0.error)) }
        try requireOpen()
        var feed = try store.workspaceFeed(after: sequence)
        feed.requests = requests.requests
        feed.issues = issues + manualObservationIssues + progressionIssues.values.flatMap { $0 } + automaticArchiveIssues.values.sorted { $0.workflowID.uuidString < $1.workflowID.uuidString }
        feed.sampledAt = Date()
        return feed
    }
    public func requestSource(_ request: WorkflowProviderRequest) async throws -> WorkflowProviderRequest {
        try requireOpen()
        let source = try await runtime.providerRequestSource(request)
        try requireOpen(); try Task.checkCancellation()
        return source
    }
    public func answer(_ request: WorkflowProviderRequest, commandID: UUID,
                       allow: Bool, answers: [String: String] = [:]) async throws -> RuntimeReceipt {
        try requireOpen()
        return try await WorkflowRequestRouter(store: store, runtime: runtime)
            .answer(request, commandID: commandID, allow: allow, answers: answers)
    }
    public func answerReceipt(_ request: WorkflowProviderRequest, commandID: UUID) async throws -> RuntimeReceipt? {
        try requireOpen()
        return try await WorkflowRequestRouter(store: store, runtime: runtime).receipt(request, commandID: commandID)
    }
    public func inspect(_ workflowID: UUID) async throws -> WorkflowWorkspaceDetail {
        try requireOpen()
        guard !inspecting, !planningBusy else { throw WorkflowError.conflict }
        inspecting = true; defer { inspecting = false }
        let workflow = try store.loadWorkflow(workflowID), commands = try store.commands(workflowID: workflowID)
        var issues: [WorkflowWorkspaceIssue] = []
        func issue(_ operation: String, _ error: any Error, attemptID: UUID? = nil) {
            issues.append(.init(workflowID: workflowID, attemptID: attemptID, operation: operation, message: String(describing: error)))
        }
        var usage: WorkflowUsageSummary?
        do { usage = try await WorkflowUsageMeasurement(store: store, reader: runtime, planningReader: planning, retrospectiveReader: retrospective).summary(workflowID: workflowID) }
        catch is CancellationError { throw CancellationError() }
        catch { issue("사용량 조회", error) }
        var planningRecovery: WorkflowPlanningRecovery?
        if workflow.planning?.activeCallID != nil, let planning {
            do { planningRecovery = try await planning.recovery(workflowID) }
            catch is CancellationError { throw CancellationError() }
            catch { issue("계획 호출 복구 조회", error) }
        }
        var planStartRecovery: WorkflowPlanStartRecovery?
        if workflow.planning?.approval != nil && commands.allSatisfy({ !$0.submissionStarted }) {
            do { planStartRecovery = try await initialStartRecovery(workflowID) }
            catch is CancellationError { throw CancellationError() }
            catch { issue("승인 후 제출 준비 복구 조회", error) }
        }
        var recoveries: [WorkflowWorkspaceRecovery] = [], reviews: [WorkflowWorkspaceReview] = [], requests: [WorkflowProviderRequest] = []
        for command in commands {
            try Task.checkCancellation()
            let dispatch = try JSONDecoder().decode(WorkflowDispatch.self, from: command.payload)
            do { requests += try await runtime.providerRequests(dispatch) }
            catch is CancellationError { throw CancellationError() }
            catch { issue("제공자 요청 조회", error, attemptID: dispatch.attempt.id) }
            let id = dispatch.attempt.id, directory = store.directory.appendingPathComponent("artifacts")
            // Retired completed evidence remains in the aggregate/usage history. It must
            // not be offered again as a current review or finalization recovery.
            let retiredResult = workflow.execution?.results.contains(where: { $0.attemptID == id }) == true &&
                (workflow.execution?.invalidatedAttemptIDs.contains(id) == true || workflow.execution?.retryAuthorizedAttemptIDs.contains(id) == true)
            if retiredResult || workflow.execution?.refinements?.contains(where: { $0.reviewAttemptID == id }) == true { continue }
            let codeFiles = ["finalization-selection", "finalization-abandonment"]
            let candidateFiles = ["candidate-selection", "candidate-abandonment"]
            func exists(_ names: [String]) throws -> Bool {
                try names.contains { try RuntimeStoragePolicy.exists(directory.appendingPathComponent("\($0)-\(id).json")) }
            }
            do {
                let code = try exists(codeFiles) || RuntimeStoragePolicy.exists(store.directory.appendingPathComponent("finalization/\(id).json"))
                let candidate = try exists(candidateFiles) || RuntimeStoragePolicy.exists(store.directory.appendingPathComponent("finalization/candidate-\(id).json"))
                let review = try dispatch.attempt.role == .review && exists(["plan-review-preparation", "review-preparation", "review-request", "review-decision-intent", "review-decision"])
                guard code || candidate || review else { continue }
                guard let bridge = bridges[workflowID] else { throw WorkflowAdapterError.unsupportedCapability }
                let orchestrator = WorkflowArtifactOrchestrator(bridge: bridge, runtime: runtime, coordinator: coordinator)
                // Completed merge evidence has a separate historical boundary. Rebuilding
                // the pre-merge candidate here would require the original target HEAD and
                // hide the very review row needed to observe/recover a partial application.
                var integratedReview = false, integratedProducer = false
                let mergeFile = WorkflowMergeIntent.file(workflowID, store: store)
                if try RuntimeStoragePolicy.exists(mergeFile) {
                    let intent = try RuntimeStoragePolicy.read(WorkflowMergeIntent.self, at: mergeFile)
                    try intent.validate(store: store)
                    integratedReview = intent.dispatch == dispatch
                    integratedProducer = intent.candidate.artifactIDs.contains(id) &&
                        workflow.execution?.results.contains(where: { $0.attemptID == id && $0.artifact?.id == id }) == true
                }
                if code && !integratedProducer {
                    let snapshot = try await orchestrator.recovery(workflowID: workflowID, attemptID: id)
                    let saved = try await orchestrator.abandonment(workflowID: workflowID, attemptID: id)
                    // Completed checks without abandonment are history, not a request to retire a successful step.
                    if saved != nil || workflow.execution?.results.contains(where: { $0.attemptID == id }) != true {
                        var released = Set<UUID>()
                        for validation in snapshot.validations where !validation.resolved {
                            if try await bridge.runner.terminationRelease(id: validation.id) != nil { released.insert(validation.id) }
                        }
                        recoveries.append(.code(snapshot, saved, releasedValidationIDs: released))
                    }
                }
                if candidate && !integratedReview {
                    let snapshot = try await orchestrator.candidateRecovery(workflowID: workflowID, attemptID: id)
                    let saved = try await orchestrator.candidateAbandonment(workflowID: workflowID, attemptID: id)
                    if try saved != nil || !exists(["review-preparation"]) {
                        var released = Set<UUID>()
                        for validation in snapshot.validations where !validation.resolved {
                            if try await bridge.runner.candidateTerminationRelease(id: validation.id) != nil { released.insert(validation.id) }
                        }
                        recoveries.append(.candidate(snapshot, saved, releasedValidationIDs: released))
                    }
                }
                if review {
                    let router = WorkflowReviewRouter(store: store, bridge: bridge, runtime: runtime, coordinator: coordinator)
                    let recovery = try await router.recovery(dispatch)
                    var request: WorkflowCandidateReviewRequest?
                    if recovery?.applied != true {
                        do { request = try await router.request(dispatch) }
                        catch is CancellationError { throw CancellationError() }
                        catch { issue("현재 검토 자격 확인", error, attemptID: id) }
                    }
                    var item = WorkflowWorkspaceReview(dispatch: dispatch, request: request, recovery: recovery)
                    if try exists(["plan-review-preparation"]) {
                        let preparation = try RuntimeStoragePolicy.read(WorkflowManualPlanReviewPreparation.self,
                            at: WorkflowManualPlanReviewPreparation.file(dispatch, store: store))
                        try preparation.validateEvidence(store: store, record: workflow)
                        guard try WorkflowManualInputPreparation.read(dispatch, store: store)?.input?.planReviewPreparation == preparation
                        else { throw WorkflowArtifactError.invalidBinding }
                        item.planPreparation = preparation
                        if let decision = recovery?.decision { item.preservedPlanReview = try decision.planReviewResult() }
                    }
                    reviews.append(item)
                }
            } catch is CancellationError { throw CancellationError() }
            catch { issue("검토·복구 원본 조회", error, attemptID: id) }
        }
        var delivery: WorkflowDeliveryProgress?
        do {
            let file = WorkflowMergeIntent.file(workflowID, store: store)
            if try RuntimeStoragePolicy.exists(file) {
                let intent = try RuntimeStoragePolicy.read(WorkflowMergeIntent.self, at: file)
                guard intent.dispatch.workflowID == workflowID, let bridge = bridges[workflowID],
                      let merge = try await WorkflowIntegration(bridge: bridge, runtime: runtime).mergeStatus(intent.dispatch)
                else { throw WorkflowArtifactError.invalidBinding }
                var e2e: WorkflowE2ESnapshot?, followUpID: UUID?
                do { e2e = try await bridge.runner.e2eStatus(intent, store: store) }
                catch is CancellationError { throw CancellationError() }
                catch { issue("E2E 결과 조회", error) }
                if let e2e, e2e.canCreateFailureFollowUp {
                    do {
                        let evidence = try await bridge.runner.e2eFailureEvidence(intent, expected: e2e, store: store)
                        followUpID = try store.failureFollowUp(evidence.origin)?.id
                    } catch is CancellationError { throw CancellationError() }
                    catch { issue("실패 후속 작업 조회", error) }
                }
                delivery = .init(merge: merge, e2e: e2e, followUpID: followUpID)
            } else { delivery = .init(merge: nil, e2e: nil, followUpID: nil) }
        } catch is CancellationError { throw CancellationError() }
        catch { issue("전체 진행 결과 조회", error) }
        try requireOpen(); try Task.checkCancellation()
        guard try store.loadWorkflow(workflowID) == workflow else { throw WorkflowError.conflict }
        return .init(workflow: workflow, usage: usage, recoveries: recoveries, reviews: reviews, requests: requests, issues: issues,
                     sampledAt: Date(), planningRecovery: planningRecovery, planStartRecovery: planStartRecovery, delivery: delivery)
    }
    public func changes(_ dispatch: WorkflowDispatch) async throws -> WorkflowIntegrationPreview {
        try requireOpen()
        guard let bridge = bridges[dispatch.workflowID] else { throw WorkflowAdapterError.unsupportedCapability }
        let result = try await WorkflowIntegration(bridge: bridge, runtime: runtime).preview(dispatch)
        try requireOpen(); try Task.checkCancellation()
        return result
    }
    public func refineChanges(_ preview: WorkflowIntegrationPreview, artifactID: UUID, instruction: String) async throws {
        try requireOpen()
        guard !planningBusy, !inspecting, refinementTask == nil,
              let bridge = bridges[preview.dispatch.workflowID] else { throw WorkflowError.conflict }
        planningBusy = true; defer { refinementTask = nil; planningBusy = false }
        await waitForProgression(); try requireOpen(); try Task.checkCancellation()
        let service = WorkflowIntegration(bridge: bridge, runtime: runtime)
        let task = Task { try await service.refine(preview, artifactID: artifactID, instruction: instruction, coordinator: coordinator) }
        refinementTask = task
        try await withTaskCancellationHandler { try await task.value } onCancel: { task.cancel() }
        managedWorkflows.remove(preview.dispatch.workflowID)
        progressionIssues[preview.dispatch.workflowID] = nil
    }
    public func mergeStatus(_ dispatch: WorkflowDispatch) async throws -> WorkflowMergeSnapshot? {
        try requireOpen()
        guard let bridge = bridges[dispatch.workflowID] else { throw WorkflowAdapterError.unsupportedCapability }
        let result = try await WorkflowIntegration(bridge: bridge, runtime: runtime).mergeStatus(dispatch)
        try requireOpen(); return result
    }
    public func e2eStatus(_ merge: WorkflowMergeIntent) async throws -> WorkflowE2ESnapshot {
        try requireOpen()
        guard let bridge = bridges[merge.dispatch.workflowID] else { throw WorkflowAdapterError.unsupportedCapability }
        let result = try await bridge.runner.e2eStatus(merge, store: store)
        try requireOpen(); return result
    }
    public func initialDelivery(_ dispatch: WorkflowDispatch) async throws -> WorkflowInitialDeliveryPreview {
        try requireOpen()
        guard !planningBusy, !inspecting, let bridge = bridges[dispatch.workflowID] else { throw WorkflowError.conflict }
        planningBusy = true; defer { planningBusy = false }
        await waitForProgression(); try requireOpen(); try Task.checkCancellation()
        let result = try await WorkflowIntegration(bridge: bridge, runtime: runtime).initialDelivery(dispatch)
        try requireOpen(); return result
    }
    public func applyInitialDelivery(_ shown: WorkflowInitialDeliveryPreview, reason: String, durationSeconds: Int) async throws -> WorkflowMergeSnapshot {
        try await applyInitialDelivery(shown, reason: reason, durationSeconds: durationSeconds, checkpoint: { _ in })
    }
    func applyInitialDelivery(_ shown: WorkflowInitialDeliveryPreview, reason: String, durationSeconds: Int,
                              checkpoint: @escaping @Sendable (WorkflowMergeCheckpoint) async throws -> Void) async throws -> WorkflowMergeSnapshot {
        try requireOpen()
        guard !planningBusy, !inspecting, mergeTask == nil, e2eTask == nil,
              let bridge = bridges[shown.candidate.dispatch.workflowID] else { throw WorkflowError.conflict }
        planningBusy = true; defer { planningBusy = false; mergeTask = nil }
        await waitForProgression(); try requireOpen(); try Task.checkCancellation()
        let task = Task {
            try await WorkflowIntegration(bridge: bridge, runtime: runtime, checkpoint: checkpoint)
                .applyInitialDelivery(shown, reason: reason, durationSeconds: durationSeconds)
        }
        mergeTask = task
        return try await withTaskCancellationHandler { try await task.value } onCancel: { task.cancel() }
    }
    public func deliveryContinuation(_ merge: WorkflowMergeSnapshot) async throws -> WorkflowDeliveryContinuationPreview {
        try requireOpen()
        guard !planningBusy, !inspecting, let bridge = bridges[merge.intent.dispatch.workflowID] else { throw WorkflowError.conflict }
        planningBusy = true; defer { planningBusy = false }
        await waitForProgression(); try requireOpen(); try Task.checkCancellation()
        return try await continuationPreview(merge, bridge: bridge)
    }
    private func continuationPreview(_ merge: WorkflowMergeSnapshot, bridge: WorkflowArtifactBridge) async throws -> WorkflowDeliveryContinuationPreview {
        let e2e = merge.state == .applied ? try await bridge.runner.e2eStatus(merge.intent, store: store) : nil
        let result = try await bridge.artifacts.deliveryContinuation(merge, e2e: e2e, store: store)
        try requireOpen(); return result
    }
    public func continueDelivery(_ shown: WorkflowDeliveryContinuationPreview, reason: String,
                                 durationSeconds: Int) async throws -> WorkflowMergeSnapshot {
        try requireOpen()
        guard !planningBusy, !inspecting, mergeTask == nil, e2eTask == nil,
              let bridge = bridges[shown.merge.intent.dispatch.workflowID] else { throw WorkflowError.conflict }
        planningBusy = true; defer { planningBusy = false; mergeTask = nil }
        await waitForProgression(); try requireOpen(); try Task.checkCancellation()
        guard try await continuationPreview(shown.merge, bridge: bridge) == shown else { throw WorkflowError.conflict }
        let continuation = try WorkflowDeliveryContinuation(shown, reason: reason, durationSeconds: durationSeconds, store: store)
        let task = Task {
            switch shown.action {
            case .apply:
                let original = shown.merge.intent
                let launcher = try await bridge.runner.integrationLauncher(), git = try await WorkflowGit.mutationExecutable()
                let intent = try WorkflowMergeIntent(id: continuation.executionID, dispatch: original.dispatch, candidate: original.candidate,
                    target: original.target, decision: original.decision, approvedAt: continuation.approvedAt, launcher: launcher,
                    launcherDigest: WorkflowRegistration.digest(launcher), gitExecutable: git, gitDigest: WorkflowRegistration.digest(git),
                    supersedesIntentID: original.id, continuation: continuation)
                return try await bridge.artifacts.applyIntegration(intent, store: store, checkpoint: { _ in })
            case .completeFiles:
                return try await bridge.artifacts.completeIntegrationFiles(shown.merge, reason: reason, store: store,
                    continuation: continuation, checkpoint: { _ in })
            case .e2e:
                _ = try await bridge.runner.runE2E(shown.merge, artifacts: bridge.artifacts, store: store,
                    previous: shown.e2e?.state == .incomplete ? shown.e2e : nil, continuation: continuation, checkpoint: { _ in })
                return try await bridge.artifacts.observeIntegration(shown.merge.intent, store: store)
            }
        }
        mergeTask = task
        return try await withTaskCancellationHandler { try await task.value } onCancel: { task.cancel() }
    }
    public func runE2E(_ merge: WorkflowMergeSnapshot) async throws -> WorkflowE2ESnapshot {
        try await executeE2E(merge, previous: nil)
    }
    public func restartE2E(_ merge: WorkflowMergeSnapshot, previous: WorkflowE2ESnapshot) async throws -> WorkflowE2ESnapshot {
        try await executeE2E(merge, previous: previous)
    }
    private func executeE2E(_ merge: WorkflowMergeSnapshot, previous: WorkflowE2ESnapshot?) async throws -> WorkflowE2ESnapshot {
        try requireOpen()
        guard !planningBusy, !inspecting, e2eTask == nil,
              let bridge = bridges[merge.intent.dispatch.workflowID] else { throw WorkflowError.conflict }
        planningBusy = true; defer { e2eTask = nil; planningBusy = false }
        await waitForProgression(); try requireOpen(); try Task.checkCancellation()
        let task = Task {
            if let previous { return try await bridge.runner.restartE2E(merge, previous: previous, artifacts: bridge.artifacts, store: store) }
            return try await bridge.runner.runE2E(merge, artifacts: bridge.artifacts, store: store)
        }
        e2eTask = task
        return try await withTaskCancellationHandler { try await task.value } onCancel: { task.cancel() }
    }
    public func restartDraftPreview(_ workflowID: UUID) async throws -> WorkflowRestartDraftPreview {
        try requireOpen()
        guard !planningBusy, !inspecting else { throw WorkflowError.conflict }
        planningBusy = true; defer { planningBusy = false }
        await waitForProgression(); try requireOpen(); try Task.checkCancellation()
        return try await readRestartDraftPreview(workflowID)
    }
    public func createRestartDraft(_ shown: WorkflowRestartDraftPreview, goal: String) async throws -> UUID {
        try requireOpen()
        guard !planningBusy, !inspecting else { throw WorkflowError.conflict }
        planningBusy = true; defer { planningBusy = false }
        await waitForProgression(); try requireOpen(); try Task.checkCancellation()
        let fresh = try await readRestartDraftPreview(shown.source.id)
        guard fresh == shown else { throw WorkflowError.conflict }
        try requireOpen(); try Task.checkCancellation()
        return try store.createRestartDraft(fresh.draft(goal: goal), source: fresh.source).id
    }
    private func readRestartDraftPreview(_ id: UUID) async throws -> WorkflowRestartDraftPreview {
        let source = try store.loadWorkflow(id)
        guard let project = projects.first(where: { $0.id == source.projectID }), planning != nil,
              let bridge = bridges[id] else { throw WorkflowAdapterError.unsupportedCapability }
        let evidence = try await WorkflowRestartEvidence.read(source: source, store: store, runtime: runtime, bridge: bridge)
        let scope = try await newPlanningScope(project)
        guard try await WorkflowRestartEvidence.read(source: source, store: store, runtime: runtime, bridge: bridge) == evidence,
              try await newPlanningScope(project) == scope else { throw WorkflowError.conflict }
        try requireOpen(); try Task.checkCancellation()
        return .init(source: source, scope: scope, evidenceDigest: evidence)
    }
    public func createFailureFollowUp(_ merge: WorkflowMergeIntent, evidence: WorkflowE2ESnapshot) async throws -> UUID {
        try requireOpen()
        guard !planningBusy, !inspecting, let bridge = bridges[merge.dispatch.workflowID],
              let project = projects.first(where: { $0.id == merge.dispatch.projectID }), planning != nil
        else { throw WorkflowError.conflict }
        planningBusy = true; defer { planningBusy = false }
        await waitForProgression(); try requireOpen(); try Task.checkCancellation()
        let failure = try await bridge.runner.e2eFailureEvidence(merge, expected: evidence, store: store)
        try requireOpen(); try Task.checkCancellation()
        if let existing = try store.failureFollowUp(failure.origin) { return existing.id }
        let source = try store.loadWorkflow(merge.dispatch.workflowID)
        guard try store.commands(workflowID: source.id).allSatisfy({ !$0.holdsProviderSlot }),
              source.planning?.activeCallID == nil else { throw WorkflowError.conflict }
        let scope = try await newPlanningScope(project)
        guard scope.baseOID == merge.candidate.commitOID,
              try await WorkflowIntegration(bridge: bridge, runtime: runtime).mergeStatus(merge.dispatch)?.state == .applied
        else { throw WorkflowArtifactError.changedRepository }
        let fresh = try await bridge.runner.e2eFailureEvidence(merge, expected: evidence, store: store)
        try requireOpen(); try Task.checkCancellation()
        guard fresh.origin == failure.origin else { throw WorkflowError.conflict }
        return try store.createFailureFollowUp(failure.draft(source: source, scope: scope), source: source).id
    }
    public func applyChanges(_ preview: WorkflowIntegrationPreview) async throws -> WorkflowMergeSnapshot {
        try await applyChanges(preview, checkpoint: { _ in })
    }
    func applyChanges(_ preview: WorkflowIntegrationPreview,
                      checkpoint: @escaping @Sendable (WorkflowMergeCheckpoint) async throws -> Void) async throws -> WorkflowMergeSnapshot {
        try requireOpen()
        guard !planningBusy, !inspecting, mergeTask == nil,
              let bridge = bridges[preview.dispatch.workflowID] else { throw WorkflowError.conflict }
        planningBusy = true
        defer { mergeTask = nil; planningBusy = false }
        await waitForProgression(); try requireOpen(); try Task.checkCancellation()
        let service = WorkflowIntegration(bridge: bridge, runtime: runtime, checkpoint: checkpoint)
        let task = Task { try await service.apply(preview) }; mergeTask = task
        return try await withTaskCancellationHandler { try await task.value } onCancel: { task.cancel() }
    }
    public func completeMergeFiles(_ snapshot: WorkflowMergeSnapshot, reason: String) async throws -> WorkflowMergeSnapshot {
        try requireOpen()
        guard !planningBusy, !inspecting, mergeTask == nil,
              let bridge = bridges[snapshot.intent.dispatch.workflowID] else { throw WorkflowError.conflict }
        planningBusy = true
        defer { mergeTask = nil; planningBusy = false }
        await waitForProgression(); try requireOpen(); try Task.checkCancellation()
        let service = WorkflowIntegration(bridge: bridge, runtime: runtime)
        let task = Task { try await service.completeFiles(snapshot, reason: reason) }; mergeTask = task
        return try await withTaskCancellationHandler { try await task.value } onCancel: { task.cancel() }
    }
    public func cancelMerge(_ snapshot: WorkflowMergeSnapshot, reason: String) async throws -> WorkflowMergeSnapshot {
        try requireOpen()
        guard !planningBusy, !inspecting, mergeTask == nil,
              let bridge = bridges[snapshot.intent.dispatch.workflowID] else { throw WorkflowError.conflict }
        planningBusy = true; defer { mergeTask = nil; planningBusy = false }
        await waitForProgression(); try requireOpen(); try Task.checkCancellation()
        let service = WorkflowIntegration(bridge: bridge, runtime: runtime)
        let task = Task { try await service.cancel(snapshot, reason: reason) }; mergeTask = task
        return try await withTaskCancellationHandler { try await task.value } onCancel: { task.cancel() }
    }
    public func confirm(_ recovery: WorkflowWorkspaceRecovery, confirmation: WorkflowTerminationConfirmation) async throws {
        try requireOpen()
        guard recovery.confirmation == nil || recovery.confirmation == confirmation else { throw WorkflowValidationError.invalidBinding }
        guard let bridge = bridges[recovery.workflowID] else { throw WorkflowAdapterError.unsupportedCapability }
        let orchestrator = WorkflowArtifactOrchestrator(bridge: bridge, runtime: runtime, coordinator: coordinator)
        switch recovery {
        case .code(let current, let original, _):
            _ = try await orchestrator.confirmAbandonment(original?.snapshot ?? current, confirmation: original?.confirmation ?? confirmation)
        case .candidate(let current, let original, _):
            _ = try await orchestrator.confirmAbandonment(original?.snapshot ?? current, confirmation: original?.confirmation ?? confirmation)
        }
    }
    public func deliveryRecoveries(_ intent: WorkflowMergeIntent) async throws -> [WorkflowDeliveryRecovery] {
        try requireOpen()
        guard let bridge = bridges[intent.dispatch.workflowID] else { throw WorkflowError.invalidReference }
        var result = try await bridge.artifacts.mergeRecoveries(intent, store: store)
        if let e2e = try await bridge.runner.e2eRecovery(intent, store: store) { result.append(e2e) }
        try requireOpen(); return result
    }
    public func confirmDeliveryTermination(_ intent: WorkflowMergeIntent, recovery: WorkflowDeliveryRecovery,
                                            confirmation: WorkflowTerminationConfirmation) async throws {
        try requireOpen()
        guard !planningBusy, !inspecting, recovery.mergeID == intent.id,
              let bridge = bridges[intent.dispatch.workflowID] else { throw WorkflowError.conflict }
        planningBusy = true; defer { planningBusy = false }
        await waitForProgression(); try requireOpen(); try Task.checkCancellation()
        switch recovery.kind {
        case .merge: try await bridge.artifacts.confirmMergeTermination(intent, recovery: recovery, confirmation: confirmation, store: store)
        case .e2e: try await bridge.runner.confirmE2ETermination(intent, recovery: recovery, confirmation: confirmation, store: store)
        }
    }
    public func decide(_ request: WorkflowCandidateReviewRequest, id: UUID, action: WorkflowCandidateReviewDecision.Action,
                       dispositions: [WorkflowReviewDisposition], reason: String) async throws {
        try requireOpen()
        guard let bridge = bridges[request.dispatch.workflowID] else { throw WorkflowAdapterError.unsupportedCapability }
        if request.purpose == .plan {
            guard !planningBusy, !inspecting, manualPlanDecisionTask == nil else { throw WorkflowError.conflict }
            planningBusy = true
            let task = Task { [store, runtime, coordinator] in
                try await WorkflowReviewRouter(store: store, bridge: bridge, runtime: runtime, coordinator: coordinator)
                    .decide(request, id: id, action: action, dispositions: dispositions, reason: reason)
            }
            manualPlanDecisionTask = task
            defer { manualPlanDecisionTask = nil; planningBusy = false }
            _ = try await withTaskCancellationHandler { try await task.value } onCancel: { task.cancel() }
            try requireOpen(); return
        }
        _ = try await WorkflowReviewRouter(store: store, bridge: bridge, runtime: runtime, coordinator: coordinator)
            .decide(request, id: id, action: action, dispositions: dispositions, reason: reason)
    }
    public func pause(_ workflowID: UUID, revision: UInt64) async throws {
        try requireImplementationControl(workflowID)
        planningBusy = true; defer { planningBusy = false }
        try await coordinator.pause(workflowID, expectedRevision: revision)
    }
    public func resume(_ workflowID: UUID, revision: UInt64) async throws {
        try requireImplementationControl(workflowID)
        if try store.isManualMeasurement(workflowID) {
            planningBusy = true; defer { planningBusy = false }
            try await coordinator.resume(workflowID, expectedRevision: revision, now: Date())
            return
        }
        guard let planning else { throw WorkflowError.conflict }
        planningBusy = true; defer { planningBusy = false }
        let record = try store.loadWorkflow(workflowID)
        guard record.revision == revision, record.execution?.control == .paused,
              let approval = record.planning?.approval else { throw WorkflowError.invalidTransition }
        _ = try await currentPlanningProject(workflowID)
        try await planning.validateAcceptedPlan(approval)
        var originals: [WorkflowDispatch] = []
        for command in try store.commands(workflowID: workflowID) where !command.submissionStarted {
            let dispatch = try JSONDecoder().decode(WorkflowDispatch.self, from: command.payload)
            // A reopened partial preparation must use its dedicated recovery path, never regenerate here.
            guard prepared[dispatch.attempt.id] == dispatch else { throw WorkflowError.conflict }
            try await runtime.validateNeverSubmitted(dispatch); originals.append(dispatch)
        }
        try requireOpen(); try Task.checkCancellation()
        try await coordinator.resume(workflowID, expectedRevision: revision, now: Date())
        for dispatch in originals { try await submitPrepared(dispatch) }
        progressionIssues[workflowID] = nil; managedWorkflows.insert(workflowID); startProgression()
    }
    public func stop(_ workflowID: UUID, revision: UInt64) async throws {
        try requireImplementationControl(workflowID)
        planningBusy = true; defer { planningBusy = false }
        try await coordinator.stop(workflowID, expectedRevision: revision)
        managedWorkflows.remove(workflowID)
    }
    private func requireImplementationControl(_ workflowID: UUID) throws {
        try requireOpen()
        guard !planningBusy, !inspecting,
              try !RuntimeStoragePolicy.exists(WorkflowMergeIntent.file(workflowID, store: store))
        else { throw WorkflowError.invalidTransition }
    }
    public func close() async {
        closed = true
        let task = progression; progression = nil; task?.cancel()
        let observation = manualObservation; manualObservation = nil; observation?.cancel()
        let poll = runtimePoll; poll?.cancel()
        let merging = mergeTask; merging?.cancel()
        let verifying = e2eTask; verifying?.cancel()
        let refining = refinementTask; refining?.cancel()
        let finalizing = manualFinalizationTask; finalizing?.cancel()
        let preparingReview = manualReviewPreparationTask; preparingReview?.cancel()
        let decidingPlan = manualPlanDecisionTask; decidingPlan?.cancel()
        _ = await merging?.result; _ = await verifying?.result; _ = await refining?.result; _ = await finalizing?.result
        _ = await preparingReview?.result
        _ = await decidingPlan?.result
        await retrospective?.close(); await planning?.close(); await task?.value
        await observation?.value; _ = await poll?.result
        await runtime.shutdown(); store.close()
    }
    public func planningProjects() throws -> [WorkflowPlanningProject] { try requireOpen(); return projects }
    public func manualMeasurementDraft(_ request: WorkflowManualDraftRequest) throws -> WorkflowRecord? {
        try requireOpen(); try Task.checkCancellation()
        guard let saved = try store.workflows().first(where: { $0.id == request.workflowID }) else { return nil }
        guard saved == request.record() else { throw WorkflowError.conflict }
        return saved
    }
    public func createManualMeasurementDraft(_ request: WorkflowManualDraftRequest) async throws -> WorkflowRecord {
        try requireOpen(); try Task.checkCancellation()
        guard !planningBusy, !progressing, !inspecting,
              let project = projects.first(where: { $0.id == request.projectID }) else { throw WorkflowError.conflict }
        guard project.project.isSynthetic else { throw WorkflowAdapterError.actualGateClosed }
        if let saved = try manualMeasurementDraft(request) { return saved }
        planningBusy = true; defer { planningBusy = false }
        let scope = try await project.scope()
        try requireOpen(); try Task.checkCancellation()
        let record = request.record()
        try record.validate(project: project.project)
        // A human may specify planning/review/retrospective nodes as well as code nodes.
        // Reuse registered path/check authority without applying the automatic planner's topology.
        guard request.plan.steps.allSatisfy({ step in
            Set(step.validationIDs).isSubset(of: Set(scope.validationIDs)) &&
            step.allowedPaths.allSatisfy { path in scope.allowedPaths.contains { path == $0 || path.hasPrefix($0 + "/") } }
        }) else { throw WorkflowError.invalidValue }
        try store.saveProject(project.project)
        try store.createWorkflow(record)
        return try store.loadWorkflow(record.id)
    }
    public func createWorkflow(projectID: UUID, goal: String) async throws -> UUID {
        try requireOpen()
        guard !planningBusy, let planning, let project = projects.first(where: { $0.id == projectID }) else { throw WorkflowAdapterError.unsupportedCapability }
        planningBusy = true; defer { planningBusy = false }
        let scope = try await newPlanningScope(project); try requireOpen()
        return try await planning.create(project: project.project, goal: goal, scope: scope).id
    }
    public func generatePlan(_ id: UUID, revision: UInt64) async throws {
        try requireOpen()
        guard !planningBusy, !progressing, let planning,
              try store.workflows().allSatisfy({ try store.commands(workflowID: $0.id).allSatisfy { !$0.holdsProviderSlot } })
        else { throw WorkflowError.conflict }
        planningBusy = true; defer { planningBusy = false }
        _ = try await currentPlanningProject(id)
        try await planning.generate(id, expectedRevision: revision)
        _ = try await currentPlanningProject(id)
    }
    public func replacePlanSteps(_ id: UUID, revision: UInt64, steps: [WorkflowStep]) async throws {
        try requireOpen(); guard !planningBusy, let planning else { throw WorkflowError.conflict }
        try await planning.replaceSteps(id, revision: revision, steps: steps)
    }
    public func planApproval(_ id: UUID, dispositions: [WorkflowReviewDisposition]) async throws -> WorkflowPlanApprovalRequest {
        try requireOpen(); guard !planningBusy, let planning else { throw WorkflowError.conflict }
        planningBusy = true; defer { planningBusy = false }
        _ = try await currentPlanningProject(id)
        return try await planning.approval(id, dispositions: dispositions)
    }
    public func approvePlan(_ request: WorkflowPlanApprovalRequest) async throws {
        try requireOpen(); guard !planningBusy else { throw WorkflowError.conflict }
        planningBusy = true; defer { planningBusy = false }
        let alreadyApproved = try store.loadWorkflow(request.workflowID).planning?.approval != nil
        let dispatches = try await prepareApprovedPlan(request)
        for dispatch in dispatches { try await submitPrepared(dispatch) }
        if !alreadyApproved {
            managedWorkflows.insert(request.workflowID); startProgression()
        }
    }
    public func planApprovalReceipt(_ request: WorkflowPlanApprovalRequest) throws -> WorkflowPlanApprovalReceipt {
        try requireOpen(); guard !planningBusy else { throw WorkflowError.conflict }
        let record = try store.loadWorkflow(request.workflowID)
        guard let state = record.planning else { throw WorkflowError.invalidReference }
        if let original = state.approval {
            guard original == request, record.execution?.planID == request.planID else { throw WorkflowError.conflict }
            return .accepted
        }
        guard record.execution == nil else { throw WorkflowError.conflict }
        return .notAccepted
    }
    public func resolvePlanningRecovery(_ request: WorkflowPlanningRecovery, reason: String) async throws {
        try requireOpen(); guard !planningBusy, let planning else { throw WorkflowError.conflict }
        planningBusy = true; defer { planningBusy = false }
        try await planning.resolve(request, reason: reason)
    }
    public func confirmPlanningTermination(_ request: WorkflowPlanningRecovery, confirmation: WorkflowTerminationConfirmation) async throws {
        try requireOpen(); guard !planningBusy, let planning, confirmation.processesStopped else { throw WorkflowError.conflict }
        planningBusy = true; defer { planningBusy = false }
        try await planning.resolve(request, reason: confirmation.note, confirmStopped: true)
    }
    private func initialStartRecovery(_ id: UUID) async throws -> WorkflowPlanStartRecovery {
        try requireOpen()
        let record = try store.loadWorkflow(id), commands = try store.commands(workflowID: id)
        guard let approval = record.planning?.approval, let execution = record.execution,
              [.running, .paused].contains(execution.control), execution.results.isEmpty,
              execution.deadline > Date(), commands.allSatisfy({ !$0.submissionStarted }),
              Set(commands.map(\.id)) == Set(record.attempts.map(\.commandID)) else { throw WorkflowError.invalidTransition }
        for command in commands {
            let dispatch = try JSONDecoder().decode(WorkflowDispatch.self, from: command.payload)
            guard dispatch.reservation.deadline > Date() else { throw WorkflowError.invalidTransition }
            try await runtime.validateNeverSubmitted(dispatch)
        }
        guard try store.loadWorkflow(id) == record, try store.commands(workflowID: id) == commands else { throw WorkflowError.conflict }
        return .init(approval: approval, workflowRevision: record.revision, commands: commands)
    }
    public func resumeApprovedPlan(_ request: WorkflowPlanStartRecovery) async throws {
        try requireOpen(); guard !planningBusy else { throw WorkflowError.conflict }
        planningBusy = true; defer { planningBusy = false }
        for dispatch in try await prepareResumedPlan(request) { try await submitPrepared(dispatch) }
        progressionIssues[request.approval.workflowID] = nil
        managedWorkflows.insert(request.approval.workflowID); startProgression()
    }
    func prepareResumedPlan(_ request: WorkflowPlanStartRecovery) async throws -> [WorkflowDispatch] {
        try requireOpen(); guard let planning, try await initialStartRecovery(request.approval.workflowID) == request,
              try store.workflows().allSatisfy({ record in
                  guard record.planning?.activeCallID == nil else { return false }
                  if record.id == request.approval.workflowID { return true }
                  return try store.commands(workflowID: record.id).allSatisfy { !$0.holdsProviderSlot }
              })
        else { throw WorkflowError.conflict }
        _ = try await currentPlanningProject(request.approval.workflowID)
        try await planning.validateAcceptedPlan(request.approval)
        guard try await initialStartRecovery(request.approval.workflowID) == request else { throw WorkflowError.conflict }
        let record = try store.loadWorkflow(request.approval.workflowID)
        if record.execution?.control == .paused { try await coordinator.resume(record.id, expectedRevision: record.revision, now: Date()) }
        var dispatches: [WorkflowDispatch] = []
        for command in request.commands {
            let dispatch = try JSONDecoder().decode(WorkflowDispatch.self, from: command.payload)
            try await prepare(dispatch)
            try await runtime.authorizeNeverSubmitted(dispatch)
            dispatches.append(dispatch)
        }
        dispatches += try await prepareReady(workflowID: record.id)
        return dispatches
    }
    func prepareApprovedPlan(_ request: WorkflowPlanApprovalRequest) async throws -> [WorkflowDispatch] {
        try requireOpen(); guard let planning else { throw WorkflowAdapterError.unsupportedCapability }
        let record = try store.loadWorkflow(request.workflowID)
        if let original = record.planning?.approval {
            guard original == request, record.execution?.planID == request.planID else { throw WorkflowError.conflict }
            // Acknowledging the original durable approval is not permission to submit another step.
            return []
        }
        guard try store.workflows().allSatisfy({ $0.planning?.activeCallID == nil }) else { throw WorkflowError.conflict }
        let project = try await currentPlanningProject(request.workflowID)
        try await planning.validateApproval(request)
        guard let plan = record.plans.last, let scope = record.planning?.scope, plan.id == request.planID else { throw WorkflowError.conflict }
        if bridges[record.id] == nil {
            let root = store.directory.appendingPathComponent("execution/\(record.id)")
            try RuntimeStoragePolicy.privateDirectory(store.directory.appendingPathComponent("execution"))
            try RuntimeStoragePolicy.privateDirectory(root)
            let locks = root.appendingPathComponent("locks")
            let artifacts = try await WorkflowArtifacts.openSynthetic(project: project.project, plan: plan,
                repository: URL(fileURLWithPath: project.project.repositoryIdentity), directory: root.appendingPathComponent("artifacts"), lockDirectory: locks)
            let runner = try WorkflowValidationRunner.openSynthetic(project: project.project, plan: plan, commands: project.commands,
                launcher: URL(fileURLWithPath: project.implementation.launcher.path), directory: root.appendingPathComponent("runner"), lockDirectory: locks, e2eCommand: project.e2eCommand)
            bridges[record.id] = WorkflowArtifactBridge(store: store, artifacts: artifacts, runner: runner, allowedPaths: project.allowedPaths,
                instructions: scope.instructions, instructionVersion: scope.instructionVersion, testConfigurationVersion: project.testConfigurationVersion)
        }
        _ = try await currentPlanningProject(request.workflowID)
        try requireOpen(); try await planning.activate(request, now: Date())
        try checkpoint(.afterApproval)
        return try await prepareReady(workflowID: request.workflowID)
    }
    private func currentPlanningProject(_ id: UUID) async throws -> WorkflowPlanningProject {
        let record = try store.loadWorkflow(id)
        guard let project = projects.first(where: { $0.id == record.projectID }), let original = record.planning?.scope else { throw WorkflowAdapterError.invalidBinding }
        let base = try await project.scope()
        guard try store.improvementHistory(project.id).scope(base, version: original.improvementVersion) == original
        else { throw WorkflowAdapterError.invalidBinding }
        try requireOpen(); return project
    }
    // Preparation and submission stay distinct so a failed preparation never crosses the runtime boundary.
    func prepareReady(workflowID: UUID? = nil) async throws -> [WorkflowDispatch] {
        try requireOpen()
        var result: [WorkflowDispatch] = []
        while let dispatch = try store.reserveNext(now: Date(), workflowID: workflowID) {
            try checkpoint(.afterReservation)
            try await prepare(dispatch)
            result.append(dispatch)
        }
        return result
    }
    private func prepare(_ dispatch: WorkflowDispatch) async throws {
        try requireOpen()
        if prepared[dispatch.attempt.id] == dispatch { return }
        guard let bridge = bridges[dispatch.workflowID], let project = projects.first(where: { $0.id == dispatch.projectID }),
              try store.loadWorkflow(dispatch.workflowID).planning?.approval != nil else { throw WorkflowError.invalidTransition }
        if dispatch.attempt.role == .review {
            guard project.reviewEnabled == true else { throw WorkflowAdapterError.unsupportedCapability }
            let preparation = try await WorkflowArtifactOrchestrator(bridge: bridge, runtime: runtime, coordinator: coordinator)
                .prepareCandidateReview(dispatch)
            let launch = try WorkflowClaudeReviewer.launch(registration: project.reviewer, preparation: preparation)
            try launches.set(.init(registration: launch.registration, capabilities: launch.capabilities, prompt: launch.prompt,
                adapter: .claudeReview, context: preparation.context, reviewBinding: preparation.binding,
                candidatePreparation: preparation, candidateBridge: bridge), for: dispatch.attempt.id)
            prepared[dispatch.attempt.id] = dispatch
            try checkpoint(.afterPreparation)
            return
        }
        let preparation = try await bridge.prepare(dispatch)
        let relative = String(project.implementation.executable.path.dropFirst(project.implementation.directory.path.count + 1))
        let registration = try WorkflowRegistration(project: project.project, provider: .codex, role: .implementation,
            directory: preparation.space.directory, executable: preparation.space.directory.appendingPathComponent(relative),
            launcher: URL(fileURLWithPath: project.implementation.launcher.path), modelRequest: project.implementation.modelRequest,
            cliVersionEvidence: project.implementation.cliVersionEvidence)
        guard try WorkflowRegistration.digest(registration.executable) == WorkflowRegistration.digest(project.implementation.executable) else { throw WorkflowAdapterError.invalidBinding }
        let launch = try WorkflowCodexAdapter.launch(registration: registration, preparation: preparation, artifacts: bridge.artifacts)
        try launches.set(launch, for: dispatch.attempt.id); prepared[dispatch.attempt.id] = dispatch
        try checkpoint(.afterPreparation)
    }
    func submitPrepared(_ dispatch: WorkflowDispatch) async throws {
        try requireOpen()
        guard prepared[dispatch.attempt.id] == dispatch,
              let original = try store.commands(workflowID: dispatch.workflowID).first(where: { $0.id == dispatch.attempt.commandID }) else { throw WorkflowError.conflict }
        try await runtime.validateNeverSubmitted(dispatch)
        _ = try await currentPlanningProject(dispatch.workflowID)
        try requireOpen()
        try Task.checkCancellation()
        guard try store.loadWorkflow(dispatch.workflowID).execution?.control == .running,
              try store.workflows().allSatisfy({ $0.planning?.activeCallID == nil }) else { throw WorkflowError.invalidTransition }
        try store.markSubmissionStarted(dispatch.attempt.commandID, expectedRevision: original.revision)
        prepared.removeValue(forKey: dispatch.attempt.id)
        try checkpoint(.afterSubmissionStarted)
        let evidence = try await runtime.start(dispatch)
        let command = try store.commands(workflowID: dispatch.workflowID).first { $0.id == dispatch.attempt.commandID }
        guard let command else { throw WorkflowError.invalidReference }
        try await coordinator.observe(dispatch, expectedCommandRevision: command.revision, evidence: evidence)
        managedWorkflows.insert(dispatch.workflowID)
        startProgression()
    }
    private func waitForProgression() async {
        if progressing { await withCheckedContinuation { progressionWaiters.append($0) } }
    }
    /// Screen polling and background observation share one original-runtime query.
    private func observeRuntime() async throws -> WorkflowObservationReport {
        try requireOpen()
        if let runtimePoll { return try await runtimePoll.value }
        let coordinator = coordinator
        let task = Task { try await coordinator.pollRuntime(now: Date()) }
        runtimePoll = task; defer { runtimePoll = nil }
        return try await task.value
    }
    private func startManualObservation() {
        guard manualObservation == nil, !closed else { return }
        manualObservation = Task { [weak self] in
            while !Task.isCancelled {
                guard await self?.observeManualWorkflows() != nil else { return }
                do { try await Task.sleep(for: .milliseconds(500)) } catch { return }
            }
        }
    }
    private func observeManualWorkflows() async {
        guard !closed else { return }
        do {
            let report = try await observeRuntime()
            guard !closed, !Task.isCancelled else { return }
            manualObservationIssues = report.failures.map { .init(workflowID: $0.workflowID, attemptID: nil,
                operation: "수동 실행 관측", message: String(describing: $0.error)) }
        } catch is CancellationError { return }
        catch {
            guard !closed else { return }
            manualObservationIssues = manuallyObservedWorkflows.sorted { $0.uuidString < $1.uuidString }.map {
                .init(workflowID: $0, attemptID: nil, operation: "수동 실행 관측", message: String(describing: error))
            }
        }
    }
    private func startProgression() {
        guard progression == nil, !closed else { return }
        progression = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                await self.advanceManagedWorkflows()
                do { try await Task.sleep(for: .milliseconds(500)) } catch { return }
            }
        }
    }
    /// Only workflows explicitly submitted in this owner lifetime advance. Reopened work remains paused.
    private func advanceManagedWorkflows() async {
        guard !closed, !progressing, !planningBusy, !inspecting else { return }
        progressing = true
        defer {
            progressing = false
            let waiting = progressionWaiters; progressionWaiters.removeAll()
            waiting.forEach { $0.resume() }
        }
        for id in managedWorkflows.sorted(by: { $0.uuidString < $1.uuidString }) {
            do {
                try Task.checkCancellation(); try requireOpen()
                let mergeFile = WorkflowMergeIntent.file(id, store: store)
                if try RuntimeStoragePolicy.exists(mergeFile) {
                    let intent = try RuntimeStoragePolicy.read(WorkflowMergeIntent.self, at: mergeFile)
                    try intent.validate(store: store)
                    managedWorkflows.remove(id); continue
                }
                guard let bridge = bridges[id],
                      [.running, .paused].contains(try store.loadWorkflow(id).execution?.control) else { continue }
                let report = try await WorkflowArtifactOrchestrator(bridge: bridge, runtime: runtime, coordinator: coordinator)
                    .finalizePending(workflowID: id)
                // Only a verified stop is expected. Preserve binding, validation and storage failures.
                let failures = report.failures.filter { !($0.error is WorkflowExecutionStopped) }
                if !failures.isEmpty {
                    progressionIssues[id] = failures.map { .init(workflowID: id, attemptID: $0.attemptID,
                        operation: "단계 결과 확정 실패", message: String(describing: $0.error)) }
                    managedWorkflows.remove(id); continue
                }
            } catch is CancellationError { return }
            catch {
                guard !closed else { return }
                progressionIssues[id] = [.init(workflowID: id, attemptID: nil, operation: "후속 단계 진행", message: String(describing: error))]
                managedWorkflows.remove(id)
            }
        }
        // Retain the scheduler's project fairness and count every project's held slots.
        do {
            while !planningBusy && !closed {
                try Task.checkCancellation()
                guard let dispatch = try store.reserveNext(now: Date(), eligibleWorkflowIDs: managedWorkflows) else { break }
                do {
                    try checkpoint(.afterReservation)
                    try await prepare(dispatch)
                    try await submitPrepared(dispatch)
                } catch is CancellationError { return }
                catch {
                    progressionIssues[dispatch.workflowID] = [.init(workflowID: dispatch.workflowID, attemptID: dispatch.attempt.id,
                        operation: "후속 단계 진행", message: String(describing: error))]
                    managedWorkflows.remove(dispatch.workflowID)
                }
            }
        } catch is CancellationError { return }
        catch {
            for id in managedWorkflows {
                progressionIssues[id] = [.init(workflowID: id, attemptID: nil, operation: "실행 예약 조회", message: String(describing: error))]
            }
            managedWorkflows.removeAll()
        }
    }
    private func requireOpen() throws { guard !closed else { throw WorkflowStoreError.storageBlocked } }
}
