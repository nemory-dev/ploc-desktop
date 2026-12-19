import Foundation
import PlocCore
import PlocRuntimeProtocol

enum WorkflowAdapterKind: String, Codable, Sendable { case codex, claudeReview }

public struct WorkflowRuntimeLaunch: Sendable {
    public let registration: WorkflowRegistration
    public let capabilities: WorkflowProviderCapabilities
    public let prompt: String
    let adapter: WorkflowAdapterKind?
    let context: WorkflowContextPacket?
    let reviewBinding: WorkflowReviewBinding?
    let artifactPreparation: WorkflowArtifactPreparation?
    let candidatePreparation: WorkflowCandidateReviewPreparation?
    let planReviewPreparation: WorkflowManualPlanReviewPreparation?
    let artifactManager: WorkflowArtifacts?
    let candidateBridge: WorkflowArtifactBridge?
    public init(registration: WorkflowRegistration, capabilities: WorkflowProviderCapabilities, prompt: String) {
        self.registration = registration; self.capabilities = capabilities; self.prompt = prompt
        adapter = nil; context = nil; reviewBinding = nil; artifactPreparation = nil; candidatePreparation = nil; planReviewPreparation = nil
        artifactManager = nil; candidateBridge = nil
    }
    init(registration: WorkflowRegistration, capabilities: WorkflowProviderCapabilities, prompt: String,
         adapter: WorkflowAdapterKind, context: WorkflowContextPacket, reviewBinding: WorkflowReviewBinding?,
         artifactPreparation: WorkflowArtifactPreparation? = nil, candidatePreparation: WorkflowCandidateReviewPreparation? = nil,
         planReviewPreparation: WorkflowManualPlanReviewPreparation? = nil,
         artifactManager: WorkflowArtifacts? = nil, candidateBridge: WorkflowArtifactBridge? = nil) {
        self.registration = registration; self.capabilities = capabilities; self.prompt = prompt
        self.adapter = adapter; self.context = context; self.reviewBinding = reviewBinding; self.artifactPreparation = artifactPreparation
        self.candidatePreparation = candidatePreparation
        self.planReviewPreparation = planReviewPreparation
        self.artifactManager = artifactManager
        self.candidateBridge = candidateBridge
    }
}

enum WorkflowRuntimeCheckpoint: Equatable, Sendable {
    case afterPrepared, afterSubmissionStarted, afterRuntimeAccepted, afterChildPrepared, beforeGO, afterGO
    case approval(RuntimeApprovalCheckpoint)
}

public actor WorkflowRuntimeBinding: WorkflowObservationDriver {
    /// Original runtime files, rechecked without an await at decision admission.
    struct ReviewSourceSnapshot: Codable, Equatable, Sendable {
        let root: RuntimeFileIdentity
        let parent: RuntimeFileIdentity
        let bindingDigest: String
        let responseDigest: String
        func validate() throws {
            try root.validate(directory: true, privateDirectory: true)
            try parent.validate(directory: true, privateDirectory: true)
            let directory = URL(fileURLWithPath: parent.path)
            let record = try WorkflowRuntimeRecordStorage.read(Record.self, at: directory.appendingPathComponent("binding.json"))
            try record.runtimeDirectory.validate(directory: true, privateDirectory: true)
            try record.journalFile.validate(); try record.registration.validate()
            let response = try RuntimeStoragePolicy.read(WorkflowProviderResponse.self, at: directory.appendingPathComponent("provider-response.json"))
            guard try WorkflowDigest.hash(WorkflowDigest.encode(record)) == bindingDigest,
                  try WorkflowDigest.hash(WorkflowDigest.encode(response)) == responseDigest
            else { throw WorkflowArtifactError.invalidBinding }
        }
    }

    private struct Record: Codable, Sendable {
        let version: Int
        let dispatch: WorkflowDispatch
        let registration: WorkflowRegistration
        let runtimeDirectory: RuntimeFileIdentity
        let journalFile: WorkflowJournalFileIdentity
        let command: RuntimeCommand
        let task: AgentTask
        // Optional fields preserve observation of P3-A/B schema-1 fixture bindings.
        let adapter: WorkflowAdapterKind?
        let context: WorkflowContextPacket?
        let reviewBinding: WorkflowReviewBinding?
        let artifactPreparation: WorkflowArtifactPreparation?
        let candidatePreparation: WorkflowCandidateReviewPreparation?
        let planReviewPreparation: WorkflowManualPlanReviewPreparation?
    }
    private struct Submission: Codable { let commandHash: String }
    private struct Entry: Sendable {
        let host: InProcessRuntimeHost
        let record: Record
        let validate: @Sendable () throws -> Void
        var usage: WorkflowUsageCollector? = nil
    }
    private let store: WorkflowStore
    private let artifacts: WorkflowArtifacts?
    private let candidateBridge: WorkflowArtifactBridge?
    private let root: URL
    private let rootIdentity: RuntimeFileIdentity
    private let lease: WorkspaceLease
    private let launch: @Sendable (WorkflowDispatch) throws -> WorkflowRuntimeLaunch
    private let fault: @Sendable (WorkflowRuntimeCheckpoint) throws -> Void
    private let decorateExecution: @Sendable (any RuntimeExecution, WorkflowRegistration) -> any RuntimeExecution
    private var entries: [UUID: Entry] = [:]
    private var pending: Set<UUID> = []
    private var stopRequested: Set<UUID> = []
    private var attemptedCommands: Set<UUID>
    private var observationOnlyCommands: Set<UUID>
    private var closing = false
    private var closed = false
    private var shutdownWaiters: [CheckedContinuation<Void, Never>] = []

    /// Open before reserving new attempts. Commands already present at open are observation-only.
    public init(store: WorkflowStore, artifacts: WorkflowArtifacts? = nil, candidateBridge: WorkflowArtifactBridge? = nil,
                launch: @escaping @Sendable (WorkflowDispatch) throws -> WorkflowRuntimeLaunch) throws {
        try self.init(store: store, artifacts: artifacts, candidateBridge: candidateBridge, launch: launch, fault: { _ in })
    }
    init(store: WorkflowStore, artifacts: WorkflowArtifacts? = nil, candidateBridge: WorkflowArtifactBridge? = nil,
         launch: @escaping @Sendable (WorkflowDispatch) throws -> WorkflowRuntimeLaunch,
         fault: @escaping @Sendable (WorkflowRuntimeCheckpoint) throws -> Void,
         decorateExecution: @escaping @Sendable (any RuntimeExecution, WorkflowRegistration) -> any RuntimeExecution = { base, _ in base }) throws {
        let restored = try store.workflows()
        attemptedCommands = Set(try restored.flatMap { try store.commands(workflowID: $0.id).map(\.id) })
        observationOnlyCommands = attemptedCommands
        self.store = store; self.artifacts = artifacts; self.launch = launch; self.fault = fault
        self.candidateBridge = candidateBridge
        self.decorateExecution = decorateExecution
        root = store.directory.appendingPathComponent("runtimes", isDirectory: true)
        try RuntimeStoragePolicy.privateDirectory(root)
        rootIdentity = try .capture(root, directory: true, privateDirectory: true)
        let locks = root.appendingPathComponent("locks", isDirectory: true)
        try RuntimeStoragePolicy.privateDirectory(locks)
        lease = try WorkspaceLease(directory: root, lockDirectory: locks)
    }

    /// A persisted binding is observation-only, including an interrupted pre-submission binding.
    /// No restored epoch/revision is substituted into an old command to make a replay acceptable.
    public func start(_ dispatch: WorkflowDispatch) async throws -> WorkflowRecoveryEvidence {
        let intent = try validate(dispatch)
        guard intent.submissionStarted else { throw WorkflowAdapterError.invalidBinding }
        let id = dispatch.attempt.id
        if pending.contains(id) { return .init() }
        if try RuntimeStoragePolicy.exists(directory(dispatch)) { return try await observe(dispatch) }
        // Absence of a binding after restart is not proof of an unsubmitted command.
        guard attemptedCommands.insert(dispatch.attempt.commandID).inserted else { return .init() }
        pending.insert(id); defer { pending.remove(id) }
        let request = try launch(dispatch)
        try request.registration.validate()
        guard request.registration.projectID == dispatch.projectID,
              request.registration.provider == dispatch.attempt.provider,
              request.registration.role == dispatch.attempt.role,
              request.capabilities.provider == dispatch.attempt.provider else { throw WorkflowAdapterError.invalidBinding }
        try request.capabilities.require(role: dispatch.attempt.role)
        if request.adapter == nil {
            guard dispatch.attempt.role == .implementation else { throw WorkflowAdapterError.unsupportedCapability }
        } else {
            try validateContext(request.context, dispatch: dispatch)
        }
        if let preparation = request.artifactPreparation {
            guard request.candidatePreparation == nil, request.planReviewPreparation == nil, let artifacts = artifacts ?? request.artifactManager,
                  request.adapter == .codex, request.context == preparation.context,
                  request.registration.directory.path == preparation.space.directory.path else { throw WorkflowAdapterError.invalidBinding }
            try await preparation.validate(dispatch: dispatch, store: store, artifacts: artifacts)
            try request.registration.validate()
        } else if let preparation = request.candidatePreparation {
            guard request.planReviewPreparation == nil, let candidateBridge = candidateBridge ?? request.candidateBridge, request.adapter == .claudeReview, request.context == preparation.context,
                  request.reviewBinding == preparation.binding else { throw WorkflowAdapterError.invalidBinding }
            try await candidateBridge.validateReview(preparation, dispatch: dispatch)
            try preparation.validateCurrent(store: store)
            try request.registration.validate()
        } else if let preparation = request.planReviewPreparation {
            guard let bridge = candidateBridge ?? request.candidateBridge, request.adapter == .claudeReview,
                  request.context == preparation.context, request.reviewBinding == preparation.binding
            else { throw WorkflowAdapterError.invalidBinding }
            try await bridge.validateManualPlanReview(preparation, dispatch: dispatch)
            try request.registration.validate()
        } else if request.context?.manifest.inputs.contains(where: { $0.kind == .diff }) == true ||
                    (request.adapter == .codex && !dispatch.reservation.inputArtifactIDs.isEmpty) {
            throw WorkflowAdapterError.invalidBinding
        }
        guard !request.prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              request.prompt.utf8.count <= 32_768, !request.prompt.contains("\0") else { throw RuntimeFailure.malformed }
        let parent = directory(dispatch), runtime = parent.appendingPathComponent("runtime", isDirectory: true)
        try RuntimeStoragePolicy.privateDirectory(parent); try RuntimeStoragePolicy.privateDirectory(runtime)
        let runtimeIdentity = try RuntimeFileIdentity.capture(runtime, directory: true, privateDirectory: true)
        let initialCheck: @Sendable () throws -> Void = { [rootIdentity] in
            try rootIdentity.validate(directory: true, privateDirectory: true)
            try runtimeIdentity.validate(directory: true, privateDirectory: true)
            try request.registration.validate()
        }
        let host = try InProcessRuntimeHost(localDirectory: runtime, sourceCheck: initialCheck,
            approvalCheckpoint: { [fault] in try fault(.approval($0)) })
        do {
            let snapshot = try await host.snapshot()
            guard let storageID = snapshot.storageID, let workspaceID = snapshot.workspaceID, snapshot.runs.isEmpty,
                  !closing, !closed else { throw RuntimeFailure.notReady }
            let task = AgentTask(workspace: request.registration.directory.path, goal: request.prompt,
                                 provider: dispatch.attempt.provider == .codex ? .codex : .claude)
            let command = RuntimeCommand(commandID: dispatch.attempt.commandID, kind: .startTask, storageID: storageID,
                serviceEpoch: host.serviceEpoch, workspaceID: workspaceID, expectedRevision: snapshot.revision,
                startTask: .init(goal: request.prompt))
            let record = Record(version: 1, dispatch: dispatch, registration: request.registration,
                runtimeDirectory: runtimeIdentity, journalFile: try .capture(runtime.appendingPathComponent("runtime.sqlite")),
                command: command, task: task, adapter: request.adapter, context: request.context, reviewBinding: request.reviewBinding,
                artifactPreparation: request.artifactPreparation, candidatePreparation: request.candidatePreparation,
                planReviewPreparation: request.planReviewPreparation)
            try WorkflowRuntimeRecordStorage.write(record, at: parent.appendingPathComponent("binding.json"))
            let check = try sourceCheck(record, parent: parent)
            let usage = try request.adapter.map { adapter in
                WorkflowUsageCollector(attribution: try usageAttribution(record),
                    scope: adapter == .codex ? .codexSessionCumulative : .claudeFinal,
                    configurationEvidence: try request.context.map {
                        try .init(registration: request.registration, context: $0, reviewBinding: request.reviewBinding,
                            instructionScope: dispatch.manualMeasurement != nil && dispatch.attempt.role == .retrospective ? .retrospectiveContract : .project,
                            reservation: dispatch.reservation)
                    })
            }
            let entry = Entry(host: host, record: record, validate: check, usage: usage)
            entries[id] = entry
            try await host.bindLocalSourceCheck(check)
            let persistUsage: @Sendable () throws -> Void = {
                try usage?.persist(at: parent.appendingPathComponent("usage.json"), validate: check)
            }
            try persistUsage()
            try fault(.afterPrepared)
            if try shouldStop(dispatch) { return try await observation(entry) }
            try RuntimeStoragePolicy.write(Submission(commandHash: WorkflowRuntimeRecovery.hash(command)),
                                           at: parent.appendingPathComponent("submission.json"))
            try fault(.afterSubmissionStarted)
            let base: any RuntimeExecution
            switch request.adapter {
            case .codex: base = WorkflowCodexAdapter(registration: request.registration, usage: usage)
            case .claudeReview:
                guard let reviewBinding = request.reviewBinding else { throw WorkflowAdapterError.invalidBinding }
                base = WorkflowClaudeReviewer(registration: request.registration, prompt: request.prompt,
                    sessionID: dispatch.attempt.id.uuidString, binding: reviewBinding,
                    validate: check, saveResponse: { response in
                        try check()
                        let url = parent.appendingPathComponent("provider-response.json")
                        guard try !RuntimeStoragePolicy.exists(url) else { throw RuntimeFailure.conflict }
                        try RuntimeStoragePolicy.write(response, at: url)
                    }, usage: usage)
            case nil:
                base = SyntheticRuntimeExecution(launcher: URL(fileURLWithPath: request.registration.launcher.path),
                    executable: URL(fileURLWithPath: request.registration.executable.path),
                    directory: URL(fileURLWithPath: request.registration.directory.path))
            }
            let checkpoint: @Sendable (WorkflowRuntimeCheckpoint) throws -> Void = { [fault, store] point in
                try fault(point)
                if case .beforeGO = point, request.artifactPreparation != nil {
                    _ = try WorkflowArtifactBridge.current(dispatch, store: store)
                }
                if case .beforeGO = point, let preparation = request.candidatePreparation {
                    try preparation.validateCurrent(store: store)
                }
                if case .beforeGO = point, let preparation = request.planReviewPreparation {
                    try preparation.validateCurrent(store: store)
                }
            }
            let scoped = decorateExecution(base, request.registration)
            let measured: any RuntimeExecution = usage.map { WorkflowUsageExecution(base: scoped, collector: $0, persist: persistUsage) } ?? scoped
            let execution = WorkflowTrackedExecution(base: measured, childURL: parent.appendingPathComponent("child.json"),
                                                     validate: check, checkpoint: checkpoint)
            _ = try await host.beginWorkspaceRun(task: task, runID: task.runs[0].id, prompt: request.prompt,
                                                execution: execution, command: command)
            try fault(.afterRuntimeAccepted)
            if try shouldStop(dispatch) { await host.stopAllWorkspaceExecutions() }
            return try await observation(entry)
        } catch {
            // Keep a published host available for exact observation/stop even if submission returned an error.
            if entries[id] == nil { await host.shutdown() }
            throw error
        }
    }

    public func observe(_ dispatch: WorkflowDispatch) async throws -> WorkflowRecoveryEvidence {
        _ = try validate(dispatch)
        guard let entry = try await entry(dispatch) else { return .init() }
        return try await observation(entry)
    }
    /// The durable workflow marker precedes every runtime start; absence alone is insufficient.
    func validateNeverSubmitted(_ dispatch: WorkflowDispatch) throws {
        _ = try validate(dispatch)
        guard let command = try store.commands(workflowID: dispatch.workflowID).first(where: { $0.id == dispatch.attempt.commandID }),
              !command.submissionStarted, (!attemptedCommands.contains(command.id) || observationOnlyCommands.contains(command.id)), !pending.contains(dispatch.attempt.id),
              entries[dispatch.attempt.id] == nil, try !RuntimeStoragePolicy.exists(directory(dispatch)) else { throw WorkflowError.conflict }
    }
    /// Manual submission has no approval-recovery replay permission. Reopened IDs remain read-only.
    func validateManualSubmission(_ dispatch: WorkflowDispatch, launch: WorkflowRuntimeLaunch) throws {
        try validateNeverSubmitted(dispatch)
        guard dispatch.manualMeasurement != nil, !observationOnlyCommands.contains(dispatch.attempt.commandID),
              launch.adapter != nil else { throw WorkflowError.invalidTransition }
        try validateContext(launch.context, dispatch: dispatch)
    }
    func manualArtifactEvidenceRequired(_ dispatch: WorkflowDispatch) async throws -> Bool {
        _ = try validate(dispatch)
        guard dispatch.manualMeasurement != nil, let entry = try await entry(dispatch) else { throw WorkflowArtifactError.incomplete }
        try entry.validate()
        return entry.record.artifactPreparation != nil || entry.record.candidatePreparation != nil || entry.record.planReviewPreparation != nil
    }
    /// Only an explicit workspace recovery of the original approval may allow a first submission.
    func authorizeNeverSubmitted(_ dispatch: WorkflowDispatch) throws {
        try validateNeverSubmitted(dispatch)
        if observationOnlyCommands.remove(dispatch.attempt.commandID) != nil { attemptedCommands.remove(dispatch.attempt.commandID) }
    }
    /// Exact provider requests, including historical decisions. Missing bindings are not replayed.
    public func providerRequests(_ dispatch: WorkflowDispatch) async throws -> [WorkflowProviderRequest] {
        _ = try validate(dispatch)
        guard let entry = try await entry(dispatch) else {
            let workflow = try store.loadWorkflow(dispatch.workflowID)
            let reference = workflow.attempts.first(where: { $0.id == dispatch.attempt.id })?.runtime
            guard try !store.requests(workflowID: dispatch.workflowID).contains(where: {
                $0.approvalID != nil && reference != nil && $0.runtime == reference
            }) else { throw WorkflowAdapterError.invalidBinding }
            return []
        }
        let observed = try await entry.host.workflowProviderRequests(commandID: dispatch.attempt.commandID)
        try entry.validate(); _ = try validate(dispatch)
        let record = entry.record, snapshot = observed.snapshot
        guard let revision = snapshot.revision, snapshot.storageID == record.command.storageID, snapshot.workspaceID == record.command.workspaceID
        else { throw WorkflowAdapterError.invalidBinding }
        let known = try store.requests(workflowID: dispatch.workflowID).filter { $0.runtime?.runID == record.task.runs[0].id }
        let observedIDs = Set(observed.items.map { $0.approval.id })
        guard observedIDs.count == observed.items.count, Set(known.map(\.id)).isSubset(of: observedIDs)
        else { throw WorkflowAdapterError.invalidBinding }
        if observed.items.isEmpty { return [] }
        guard record.adapter == .codex, dispatch.attempt.role == .implementation,
              let start = observed.startReceipt, start.commandID == record.command.commandID,
              start.payloadHash == (try WorkflowRuntimeRecovery.hash(record.command)),
              start.commandKind == .startTask, start.payloadHashScheme == .sha256,
              start.acceptedServiceEpoch == record.command.serviceEpoch,
              let run = snapshot.runs.first(where: { $0.id == record.task.runs[0].id }),
              run.commandID == dispatch.attempt.commandID, start.runID == run.id,
              let workspaceID = record.command.workspaceID else { throw WorkflowAdapterError.invalidBinding }
        let reference = WorkflowRuntimeReference(workspaceID: workspaceID, runID: run.id, generation: run.generation)
        // Observation-only callers may arrive before the coordinator has projected this reference.
        let workflow = try store.loadWorkflow(dispatch.workflowID)
        guard let index = workflow.attempts.firstIndex(where: { $0.id == dispatch.attempt.id }) else { throw WorkflowAdapterError.invalidBinding }
        if let old = workflow.attempts[index].runtime {
            guard old == reference else { throw WorkflowAdapterError.invalidBinding }
        } else {
            try store.updateWorkflow(workflow.id, expectedRevision: workflow.revision) { $0.attempts[index].runtime = reference }
        }
        let digest = WorkflowDigest.hash(try WorkflowDigest.encode(record))
        let current: Bool
        do { _ = try WorkflowArtifactBridge.current(dispatch, store: store); current = !stopRequested.contains(dispatch.attempt.id) }
        // Stopping revokes answers, but observation still needs the original requests and receipts.
        catch is WorkflowExecutionStopped { current = false }
        catch is WorkflowArtifactError { current = false }
        catch is WorkflowValidationError { current = false }
        return try observed.items.map { item in
            let approval = item.approval, scope = approval.scope
            guard scope.storageID == record.command.storageID, scope.serviceEpoch == record.command.serviceEpoch,
                  scope.workspaceID == workspaceID, scope.taskID == record.task.id,
                  scope.runID == run.id, scope.runGeneration == run.generation,
                  !scope.providerSessionID.isEmpty, scope.providerSessionID == run.providerSessionID,
                  !scope.turnID.isEmpty, scope.approvalRevision > 0, WorkflowDigest.isValid(scope.targetHash),
                  ["item/commandExecution/requestApproval", "item/fileChange/requestApproval", "item/permissions/requestApproval", "item/tool/requestUserInput"].contains(scope.method)
            else { throw WorkflowAdapterError.invalidBinding }
            let live = current && entry.host.serviceEpoch == scope.serviceEpoch && run.state == .running &&
                approval.state == .pending && approval.expiresAt > Date()
            let state: WorkflowRequestState
            if let receipt = item.receipt {
                guard approval.state == .decided, receipt.approvalID == approval.id, receipt.runID == run.id,
                      receipt.commandKind == .answerApproval, receipt.acceptedServiceEpoch == scope.serviceEpoch,
                      receipt.payloadHashScheme != nil, WorkflowDigest.isValid(receipt.payloadHash),
                      receipt.eventSequence <= snapshot.eventSequence, receipt.acceptedRevision <= revision
                else { throw WorkflowAdapterError.invalidBinding }
                switch receipt.delivery {
                case .observed: state = .resolved
                case .written, .unknown: state = .unknown
                case .notDispatched: state = .expired
                case .dispatching: state = .sending
                }
            } else {
                guard approval.state != .decided else { throw WorkflowAdapterError.invalidBinding }
                state = live ? .pending : .expired
            }
            let projection = try store.projectProviderRequest(.init(id: approval.id, workflowID: dispatch.workflowID,
                kind: scope.method == "item/tool/requestUserInput" ? .question : .providerApproval,
                targetDigest: WorkflowProviderRequest.target(bindingDigest: digest, approval: approval),
                deadline: approval.expiresAt, runtime: reference, approvalID: approval.id, state: state, runtimeRevision: revision))
            return .init(dispatch: dispatch, bindingDigest: digest, runtimeRevision: revision,
                         approval: approval, receipt: item.receipt, canAnswer: live && item.receipt == nil && projection.state == .pending && projection.runtimeRevision == revision, projection: projection, receivedAt: item.receivedAt)
        }
    }

    /// Read-only, exact stored provider parameters. Revalidate identity even for historical requests.
    public func providerRequestSource(_ request: WorkflowProviderRequest) async throws -> WorkflowProviderRequest {
        let current = try await checkedProviderRequest(request)
        guard try RuntimeApprovalHash.target(method: current.approval.scope.method,
            canonicalParams: Data(current.approval.detail.utf8)) == current.approval.scope.targetHash
        else { throw WorkflowAdapterError.invalidBinding }
        return current
    }

    public func answerProviderRequest(_ request: WorkflowProviderRequest, commandID: UUID,
                                      allow: Bool, answers: [String: String] = [:]) async throws -> RuntimeReceipt {
        let current = try await checkedProviderRequest(request)
        guard let entry = try await entry(request.dispatch) else { throw WorkflowAdapterError.invalidBinding }
        // Exact already-claimed commands still go through runtime's payload check. They never reach admission/writer again.
        guard current.receipt?.commandID == commandID || current.canAnswer else { throw RuntimeFailure.notReady }
        try Task.checkCancellation()
        let scope = request.approval.scope
        let command = RuntimeCommand(commandID: commandID, kind: .answerApproval, storageID: scope.storageID,
            serviceEpoch: scope.serviceEpoch, workspaceID: scope.workspaceID, expectedRevision: request.runtimeRevision,
            runID: scope.runID, approvalAnswer: .init(approvalID: request.id, scope: scope, allow: allow, answers: answers))
        let receipt = try await entry.host.execute(command, admission: WorkflowProviderRequestAdmission(
            store: store, dispatch: request.dispatch, validate: entry.validate))
        // The caller receives the authoritative receipt even if a later projection refresh fails.
        // Poll/refresh reports that failure separately; no workflow write can turn this into a new send.
        try entry.validate()
        return receipt
    }

    /// Receipt-only recovery never supplies a new epoch, revision, answer or command ID.
    public func providerRequestReceipt(_ request: WorkflowProviderRequest, commandID: UUID) async throws -> RuntimeReceipt? {
        let current = try await checkedProviderRequest(request)
        guard let receipt = current.receipt, receipt.commandID == commandID else { return nil }
        return receipt
    }

    private func checkedProviderRequest(_ request: WorkflowProviderRequest) async throws -> WorkflowProviderRequest {
        guard let current = try await providerRequests(request.dispatch).first(where: { $0.id == request.id }),
              current.bindingDigest == request.bindingDigest,
              current.projection.targetDigest == request.projection.targetDigest,
              current.projection.workflowID == request.projection.workflowID,
              current.projection.runtime == request.projection.runtime,
              (try WorkflowProviderRequest.target(bindingDigest: request.bindingDigest, approval: request.approval)) == current.projection.targetDigest
        else { throw WorkflowAdapterError.invalidBinding }
        return current
    }

    /// Historical usage stays attributed to the original attempt, including failed/stale attempts.
    /// nil denotes a legacy/unsupported or missing observation, never zero consumption.
    public func usage(_ dispatch: WorkflowDispatch) async throws -> WorkflowUsageReport? {
        _ = try validate(dispatch)
        guard let entry = try await entry(dispatch) else { return nil }
        let url = directory(dispatch).appendingPathComponent("usage.json")
        try entry.usage?.persist(at: url, validate: entry.validate)
        guard try RuntimeStoragePolicy.exists(url) else { return nil }
        let record = try WorkflowUsageCollector.read(at: url)
        var expected = try usageAttribution(entry.record)
        let observed = try await entry.host.workflowObservation(commandID: entry.record.command.commandID)
        if let runtime = record.attribution.runtime {
            guard let run = observed.snapshot.runs.first(where: { $0.id == runtime.runID }),
                  run.id == entry.record.task.runs[0].id, run.commandID == dispatch.attempt.commandID,
                  runtime.workspaceID == entry.record.command.workspaceID, runtime.generation == run.generation,
                  record.sessionID == nil || record.sessionID == run.providerSessionID
            else { throw WorkflowAdapterError.invalidBinding }
            expected.runtime = runtime
        } else if record.sessionID != nil || !record.samples.isEmpty { throw WorkflowAdapterError.invalidBinding }
        guard record.attribution == expected else { throw WorkflowAdapterError.invalidBinding }
        try record.validateModelRequest(registration: entry.record.registration)
        try record.validateEffectiveModel(responseURL: directory(dispatch).appendingPathComponent("provider-response.json"))
        if let evidence = record.configurationEvidence {
            guard let context = entry.record.context,
                  evidence == (try WorkflowConfigurationEvidence(registration: entry.record.registration,
                    context: context, reviewBinding: entry.record.reviewBinding,
                    instructionScope: dispatch.manualMeasurement != nil && dispatch.attempt.role == .retrospective ? .retrospectiveContract : .project,
                    reservation: evidence.callBounds == nil ? nil : entry.record.dispatch.reservation)) else { throw WorkflowAdapterError.invalidBinding }
        }
        try entry.validate(); return try record.report()
    }
    /// Read the retained packet without preparing, submitting, or changing an execution.
    func retrospectiveManifest(_ dispatch: WorkflowDispatch) throws -> WorkflowContextManifest? {
        _ = try validate(dispatch)
        let parent = directory(dispatch), file = parent.appendingPathComponent("binding.json")
        guard try RuntimeStoragePolicy.exists(file) else { return nil }
        let record = try WorkflowRuntimeRecordStorage.read(Record.self, at: file)
        guard record.dispatch == dispatch else { throw WorkflowAdapterError.invalidBinding }
        try sourceCheck(record, parent: parent)()
        guard let context = record.context else { return nil }
        try validateContext(context, dispatch: dispatch)
        return context.manifest
    }
    /// A complete provider result is evidence, never automatic step completion or actual-gate approval.
    public func reviewResult(_ dispatch: WorkflowDispatch) async throws -> WorkflowClaudeReview? {
        _ = try validate(dispatch)
        guard let entry = try await entry(dispatch), entry.record.adapter == .claudeReview,
              let expected = entry.record.reviewBinding else { return nil }
        guard try await observation(entry).decision == .terminationObserved else { return nil }
        let observed = try await entry.host.workflowObservation(commandID: entry.record.command.commandID)
        guard let run = observed.snapshot.runs.first(where: { $0.id == entry.record.task.runs[0].id }),
              run.state == .exited, run.exitCode == 0, !run.outputTruncated,
              run.providerSessionID == dispatch.attempt.id.uuidString else { throw WorkflowAdapterError.invalidBinding }
        let response = try RuntimeStoragePolicy.read(WorkflowProviderResponse.self,
            at: directory(dispatch).appendingPathComponent("provider-response.json"))
        try entry.validate()
        guard response.exitCode == 0, !response.truncated else { throw RuntimeFailure.malformed }
        let review = try WorkflowClaudeReviewer.decodeSynthetic(response.stdout, expected: expected, expectedSessionID: dispatch.attempt.id.uuidString)
        let tasks = try await entry.host.workspaceTasks()
        guard let task = tasks.first(where: { $0.id == entry.record.task.id }),
              let completed = task.runs.first(where: { $0.id == run.id }),
              completed.assistantResponse == String(decoding: try WorkflowDigest.encode(review.result), as: UTF8.self)
        else { throw WorkflowAdapterError.invalidBinding }
        try entry.validate()
        return review
    }
    func reviewSource(_ dispatch: WorkflowDispatch, expected: WorkflowClaudeReview) async throws -> WorkflowReviewSourceSnapshot {
        guard try await reviewResult(dispatch) == expected, let entry = try await entry(dispatch) else { throw WorkflowArtifactError.incomplete }
        try entry.validate()
        let parent = directory(dispatch)
        let response = try RuntimeStoragePolicy.read(WorkflowProviderResponse.self, at: parent.appendingPathComponent("provider-response.json"))
        guard response.exitCode == 0, !response.truncated,
              try WorkflowClaudeReviewer.decodeSynthetic(response.stdout, expected: expected.result.binding,
                  expectedSessionID: dispatch.attempt.id.uuidString) == expected else { throw WorkflowArtifactError.invalidBinding }
        let source = try WorkflowReviewSourceSnapshot(root: rootIdentity,
            parent: .capture(parent, directory: true, privateDirectory: true),
            bindingDigest: WorkflowDigest.hash(WorkflowDigest.encode(entry.record)), responseDigest: WorkflowDigest.hash(WorkflowDigest.encode(response)))
        try source.validate()
        return source
    }
    /// Completion is read from this exact successful/failed runtime, never a caller-provided exit code.
    func artifactCompletion(_ dispatch: WorkflowDispatch) async throws -> (evidence: WorkflowRecoveryEvidence, succeeded: Bool, preparation: WorkflowArtifactPreparation)? {
        _ = try validate(dispatch)
        guard let entry = try await entry(dispatch), let preparation = entry.record.artifactPreparation,
              preparation.space.dispatch == dispatch else { throw WorkflowAdapterError.invalidBinding }
        let evidence = try await observation(entry)
        guard evidence.decision == .terminationObserved else { return nil }
        let observation = try await entry.host.workflowObservation(commandID: entry.record.command.commandID)
        guard let run = observation.snapshot.runs.first(where: { $0.id == entry.record.task.runs[0].id }),
              run.commandID == dispatch.attempt.commandID else { throw WorkflowAdapterError.invalidBinding }
        try entry.validate()
        return (evidence, run.state == .exited && run.exitCode == 0 && !run.outputTruncated, preparation)
    }
    /// Read the full journal response; the snapshot's 4 KiB preview is never a document artifact.
    func documentResponse(_ dispatch: WorkflowDispatch) async throws -> String? {
        _ = try validate(dispatch)
        guard [.planning, .retrospective].contains(dispatch.attempt.role),
              let entry = try await entry(dispatch), entry.record.adapter == .codex,
              try await observation(entry).decision == .terminationObserved else { throw WorkflowArtifactError.incomplete }
        let tasks = try await entry.host.workspaceTasks()
        guard let task = tasks.first(where: { $0.id == entry.record.task.id }),
              let run = task.runs.first(where: { $0.id == entry.record.task.runs[0].id }) else { throw WorkflowArtifactError.invalidBinding }
        try entry.validate(); return run.assistantResponse
    }
    public func interrupt(_ dispatch: WorkflowDispatch) async throws -> WorkflowRecoveryEvidence {
        // An exact in-memory binding proves ownership even when the store/root is no longer
        // readable. Stop that owned child first; observation must still surface the failure.
        if let owned = entries[dispatch.attempt.id] {
            guard owned.record.dispatch == dispatch else { throw WorkflowAdapterError.invalidBinding }
            stopRequested.insert(dispatch.attempt.id)
            await owned.host.stopAllWorkspaceExecutions()
            return try await observation(owned)
        }
        _ = try validate(dispatch)
        stopRequested.insert(dispatch.attempt.id)
        guard let entry = try await entry(dispatch) else { return .init() }
        // This host is exclusively bound to one immutable attempt. Restored unknown PIDs are never signalled.
        await entry.host.stopAllWorkspaceExecutions()
        return try await observation(entry)
    }
    public func shutdown() async {
        guard !closed else { return }
        if closing {
            await withCheckedContinuation { shutdownWaiters.append($0) }
            return
        }
        closing = true
        for entry in entries.values { await entry.host.shutdown() }
        entries.removeAll(); lease.release(); closed = true; closing = false
        let waiters = shutdownWaiters; shutdownWaiters.removeAll()
        for waiter in waiters { waiter.resume() }
    }

    private func directory(_ dispatch: WorkflowDispatch) -> URL { root.appendingPathComponent(dispatch.attempt.id.uuidString, isDirectory: true) }
    private func usageAttribution(_ record: Record) throws -> WorkflowUsageAttribution {
        guard let storageID = record.command.storageID, let epoch = record.command.serviceEpoch else { throw WorkflowAdapterError.invalidBinding }
        return .init(dispatch: record.dispatch, storageID: storageID, serviceEpoch: epoch,
                     runtime: nil, bindingDigest: WorkflowDigest.hash(try WorkflowDigest.encode(record)))
    }
    private func validate(_ dispatch: WorkflowDispatch) throws -> WorkflowCommandIntent {
        guard !closed, !closing else { throw RuntimeFailure.notReady }
        try rootIdentity.validate(directory: true, privateDirectory: true)
        let record = try store.loadWorkflow(dispatch.workflowID)
        guard record.projectID == dispatch.projectID, try store.project(record.projectID).isSynthetic,
              let intent = try store.commands(workflowID: record.id).first(where: { $0.id == dispatch.attempt.commandID }),
              try JSONDecoder().decode(WorkflowDispatch.self, from: intent.payload) == dispatch,
              record.attempts.contains(where: { $0.id == dispatch.attempt.id && $0.commandID == intent.id }),
              record.execution?.reservations.contains(dispatch.reservation) == true
        else { throw WorkflowAdapterError.invalidBinding }
        return intent
    }
    private func shouldStop(_ dispatch: WorkflowDispatch) throws -> Bool {
        if closed || closing || stopRequested.contains(dispatch.attempt.id) { return true }
        let record = try store.loadWorkflow(dispatch.workflowID)
        return record.execution?.invalidatedAttemptIDs.contains(dispatch.attempt.id) == true ||
            record.execution?.timedOutAttemptIDs.contains(dispatch.attempt.id) == true ||
            ![.running, .paused].contains(record.execution?.control)
    }
    private func validateContext(_ context: WorkflowContextPacket?, dispatch: WorkflowDispatch) throws {
        guard let context else { throw WorkflowAdapterError.invalidBinding }
        _ = try context.validatedPrompt()
        let m = context.manifest, workflow = try store.loadWorkflow(dispatch.workflowID)
        guard let plan = workflow.plans.first(where: { $0.id == dispatch.attempt.planID }), plan.digest == dispatch.planDigest
        else { throw WorkflowAdapterError.invalidBinding }
        let planData = try WorkflowDigest.encode(plan), planInputs = m.inputs.filter { $0.kind == .plan }
        guard planInputs.count <= 1, planInputs.allSatisfy({ $0.digest == WorkflowDigest.hash(planData) && $0.byteCount == planData.count })
        else { throw WorkflowAdapterError.invalidBinding }
        let artifacts = try dispatch.reservation.inputArtifactIDs.map { id in
            guard let artifact = workflow.execution?.results.compactMap(\.artifact).first(where: { $0.id == id })
            else { throw WorkflowAdapterError.invalidBinding }
            return artifact
        }
        guard m.projectID == dispatch.projectID, m.workflowID == dispatch.workflowID, m.attemptID == dispatch.attempt.id,
              m.role == dispatch.attempt.role, m.planDigest == dispatch.planDigest, m.goal == workflow.goal,
              m.artifacts == artifacts else { throw WorkflowAdapterError.invalidBinding }
    }
    private func sourceCheck(_ record: Record, parent: URL) throws -> @Sendable () throws -> Void {
        let parentIdentity = try RuntimeFileIdentity.capture(parent, directory: true, privateDirectory: true)
        let encoded = try WorkflowDigest.encode(record)
        return { [rootIdentity] in
            try rootIdentity.validate(directory: true, privateDirectory: true)
            try parentIdentity.validate(directory: true, privateDirectory: true)
            try record.runtimeDirectory.validate(directory: true, privateDirectory: true)
            try record.journalFile.validate()
            try record.registration.validate()
            let current = try WorkflowRuntimeRecordStorage.read(Record.self, at: parent.appendingPathComponent("binding.json"))
            guard try WorkflowDigest.encode(current) == encoded else { throw RuntimeFailure.storageBlocked }
        }
    }
    private func entry(_ dispatch: WorkflowDispatch) async throws -> Entry? {
        if let entry = entries[dispatch.attempt.id] { try entry.validate(); return entry }
        if pending.contains(dispatch.attempt.id) { return nil }
        let parent = directory(dispatch)
        guard try RuntimeStoragePolicy.exists(parent) else { return nil }
        pending.insert(dispatch.attempt.id); defer { pending.remove(dispatch.attempt.id) }
        let record = try WorkflowRuntimeRecordStorage.read(Record.self, at: parent.appendingPathComponent("binding.json"))
        guard record.version == 1, record.dispatch == dispatch, record.command.commandID == dispatch.attempt.commandID,
              record.command.kind == .startTask, record.command.startTask?.goal == record.task.goal,
              record.runtimeDirectory.path == parent.appendingPathComponent("runtime").path,
              record.journalFile.path == parent.appendingPathComponent("runtime/runtime.sqlite").path,
              record.task.runs.count == 1, record.task.workspace == record.registration.directory.path,
              record.registration.projectID == dispatch.projectID, record.registration.role == dispatch.attempt.role,
              record.registration.provider == dispatch.attempt.provider else { throw WorkflowAdapterError.invalidBinding }
        if let preparation = record.artifactPreparation {
            guard record.candidatePreparation == nil, record.planReviewPreparation == nil, record.adapter == .codex, record.context == preparation.context, preparation.space.dispatch == dispatch,
                  record.registration.directory.path == preparation.space.directory.path else { throw WorkflowAdapterError.invalidBinding }
        }
        if let preparation = record.candidatePreparation {
            guard record.planReviewPreparation == nil, record.adapter == .claudeReview, preparation.dispatch == dispatch,
                  record.context == preparation.context, record.reviewBinding == preparation.binding else { throw WorkflowAdapterError.invalidBinding }
        }
        if let preparation = record.planReviewPreparation {
            guard record.adapter == .claudeReview, preparation.dispatch == dispatch,
                  record.context == preparation.context, record.reviewBinding == preparation.binding
            else { throw WorkflowAdapterError.invalidBinding }
        }
        if let adapter = record.adapter {
            try validateContext(record.context, dispatch: dispatch)
            guard let context = record.context else { throw WorkflowAdapterError.invalidBinding }
            let expected: WorkflowRuntimeLaunch
            switch adapter {
            case .codex: expected = try WorkflowCodexAdapter.launch(registration: record.registration, context: context)
            case .claudeReview:
                guard let binding = record.reviewBinding else { throw WorkflowAdapterError.invalidBinding }
                expected = try WorkflowClaudeReviewer.launch(registration: record.registration, context: context, binding: binding)
            }
            guard record.task.goal == expected.prompt else { throw WorkflowAdapterError.invalidBinding }
        } else if record.context != nil || record.reviewBinding != nil { throw WorkflowAdapterError.invalidBinding }
        let check = try sourceCheck(record, parent: parent); try check()
        let host = try InProcessRuntimeHost(localDirectory: URL(fileURLWithPath: record.runtimeDirectory.path), sourceCheck: check)
        do {
            let snapshot = try await host.snapshot()
            guard snapshot.storageID == record.command.storageID, snapshot.workspaceID == record.command.workspaceID,
                  !closing, !closed else { throw WorkflowAdapterError.invalidBinding }
            let entry = Entry(host: host, record: record, validate: check)
            entries[dispatch.attempt.id] = entry
            return entry
        } catch { await host.shutdown(); throw error }
    }
    private func observation(_ entry: Entry) async throws -> WorkflowRecoveryEvidence {
        let record = entry.record, dispatch = record.dispatch, parent = directory(dispatch)
        try entry.validate(); _ = try validate(dispatch)
        let observed = try await entry.host.workflowObservation(commandID: record.command.commandID)
        try entry.usage?.persist(at: parent.appendingPathComponent("usage.json"), validate: entry.validate)
        try entry.validate(); _ = try validate(dispatch)
        let submissionURL = parent.appendingPathComponent("submission.json")
        let started = try RuntimeStoragePolicy.exists(submissionURL)
        if started {
            let submission = try RuntimeStoragePolicy.read(Submission.self, at: submissionURL)
            guard submission.commandHash == (try WorkflowRuntimeRecovery.hash(record.command)) else { throw WorkflowAdapterError.invalidBinding }
        }
        let childURL = parent.appendingPathComponent("child.json")
        let child = try RuntimeStoragePolicy.exists(childURL) ? RuntimeStoragePolicy.read(WorkflowRuntimeChildRecord.self, at: childURL) : nil
        let evidence = WorkflowRuntimeRecovery.evidence(command: record.command, snapshot: observed.snapshot,
            receipt: observed.receipt, events: observed.events, historyComplete: observed.historyComplete,
            // Until start() returns, an absent marker can still be written by this actor.
            child: child, submissionStarted: started || pending.contains(dispatch.attempt.id))
        if evidence.receiptMatches,
           let run = observed.snapshot.runs.first(where: { $0.id == record.task.runs[0].id && $0.commandID == record.command.commandID }),
           let workspaceID = observed.snapshot.workspaceID {
            let reference = WorkflowRuntimeReference(workspaceID: workspaceID, runID: run.id, generation: run.generation)
            let workflow = try store.loadWorkflow(dispatch.workflowID)
            guard let index = workflow.attempts.firstIndex(where: { $0.id == dispatch.attempt.id }) else { throw WorkflowAdapterError.invalidBinding }
            if let prior = workflow.attempts[index].runtime {
                guard prior == reference else { throw WorkflowAdapterError.invalidBinding }
            } else {
                try store.updateWorkflow(workflow.id, expectedRevision: workflow.revision) { $0.attempts[index].runtime = reference }
            }
        } else if evidence.receiptMatches { throw WorkflowAdapterError.invalidBinding }
        _ = try await providerRequests(dispatch)
        return evidence
    }
}
