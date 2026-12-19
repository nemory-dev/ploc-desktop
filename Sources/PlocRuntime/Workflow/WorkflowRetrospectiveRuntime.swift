import Foundation
import PlocCore
import PlocRuntimeProtocol

enum WorkflowRetrospectiveCheckpoint: Sendable { case beforeSubmission, afterCompletion }

/// Owns synthetic read-only retrospective calls. Persisted calls never replay.
actor WorkflowRetrospectiveRuntime: WorkflowRetrospectiveProvider {
    let directory: URL
    let registrations: [WorkflowRegistration]
    private var hosts: [UUID: InProcessRuntimeHost] = [:]
    private var closed = false
    private let checkpoint: @Sendable (WorkflowRetrospectiveCheckpoint) throws -> Void
    private struct Binding: Codable {
        let invocation: WorkflowRetrospectiveInvocation
        let registration: WorkflowRegistration
        let root: RuntimeFileIdentity
        let journal: WorkflowJournalFileIdentity
        let command: RuntimeCommand
        let task: AgentTask
    }
    private struct SavedResult: Codable {
        let bindingDigest: String
        let output: WorkflowRetrospectiveDraft
    }
    init(directory: URL, registrations: [WorkflowRegistration], checkpoint: @escaping @Sendable (WorkflowRetrospectiveCheckpoint) throws -> Void = { _ in }) {
        self.directory = directory; self.registrations = registrations; self.checkpoint = checkpoint
    }
    func run(_ invocation: WorkflowRetrospectiveInvocation) async throws {
        guard !closed, hosts.isEmpty, let registration = registrations.first(where: {
            $0.projectID == invocation.projectID && $0.role == .retrospective
        }) else { throw WorkflowAdapterError.unsupportedCapability }
        try registration.validate()
        let context = try invocation.context()
        guard registration.provider == .codex, Date() < invocation.call.deadline else { throw WorkflowError.invalidTransition }
        let launch = try WorkflowCodexAdapter.launch(registration: registration, context: context)
        let parent = directory.appendingPathComponent(invocation.id.uuidString), root = parent.appendingPathComponent("runtime")
        try RuntimeStoragePolicy.privateDirectory(directory)
        // A crash before the binding/result still consumes this ID. No absence-based resubmission.
        guard try !RuntimeStoragePolicy.exists(parent) else { throw WorkflowError.conflict }
        try RuntimeStoragePolicy.privateDirectory(parent); try RuntimeStoragePolicy.privateDirectory(root)
        let identity = try RuntimeFileIdentity.capture(parent, directory: true, privateDirectory: true)
        let initialCheck: @Sendable () throws -> Void = {
            try identity.validate(directory: true, privateDirectory: true); try registration.validate()
        }
        let host = try InProcessRuntimeHost(localDirectory: root, sourceCheck: initialCheck)
        hosts[invocation.id] = host
        do {
            let snapshot = try await host.snapshot()
            guard let storageID = snapshot.storageID, let workspaceID = snapshot.workspaceID, !closed else { throw RuntimeFailure.notReady }
            let task = AgentTask(workspace: registration.directory.path, goal: launch.prompt,
                                 provider: .codex)
            let command = RuntimeCommand(commandID: invocation.id, kind: .startTask, storageID: storageID, serviceEpoch: host.serviceEpoch,
                workspaceID: workspaceID, expectedRevision: snapshot.revision, startTask: .init(goal: launch.prompt))
            let binding = Binding(invocation: invocation, registration: registration, root: identity,
                journal: try .capture(root.appendingPathComponent("runtime.sqlite")), command: command, task: task)
            let bindingURL = parent.appendingPathComponent("binding.json"), encoded = try WorkflowDigest.encode(binding)
            try WorkflowRuntimeRecordStorage.write(binding, at: bindingURL)
            let check: @Sendable () throws -> Void = {
                try initialCheck(); try binding.journal.validate()
                guard try WorkflowDigest.encode(WorkflowRuntimeRecordStorage.read(Binding.self, at: bindingURL)) == encoded else { throw RuntimeFailure.storageBlocked }
            }
            try await host.bindLocalSourceCheck(check)
            let dispatch = invocation.dispatch()
            let usage = WorkflowUsageCollector(attribution: .init(dispatch: dispatch, storageID: storageID, serviceEpoch: host.serviceEpoch,
                runtime: nil, bindingDigest: WorkflowDigest.hash(encoded)), scope: .codexSessionCumulative,
                configurationEvidence: try .init(registration: registration, context: context, reviewBinding: nil,
                    instructionScope: .retrospectiveContract, reservation: dispatch.reservation))
            let persist: @Sendable () throws -> Void = { try usage.persist(at: parent.appendingPathComponent("usage.json"), validate: check) }
            try persist()
            let execution = WorkflowCodexAdapter(registration: registration, usage: usage)
            let tracked = WorkflowTrackedExecution(base: WorkflowUsageExecution(base: execution, collector: usage, persist: persist),
                childURL: parent.appendingPathComponent("child.json"), validate: check, checkpoint: { _ in })
            try checkpoint(.beforeSubmission)
            guard !closed, Date() < invocation.call.deadline else { throw WorkflowError.invalidTransition }
            _ = try await host.beginWorkspaceRun(task: task, runID: task.runs[0].id, prompt: launch.prompt, execution: tracked, command: command)
            let deadline = ContinuousClock.now.advanced(by: .seconds(min(600, max(0, invocation.call.deadline.timeIntervalSinceNow))))
            while true {
                try Task.checkCancellation(); try check()
                let value = try await host.snapshot()
                if let run = value.runs.first(where: { $0.commandID == invocation.id }), !run.state.isActive { break }
                guard !closed, ContinuousClock.now < deadline else { throw RuntimeFailure.notReady }
                try await Task.sleep(for: .milliseconds(50))
            }
            try persist()
            let output = try await readOutput(binding, host: host)
            try check()
            try checkpoint(.afterCompletion)
            try RuntimeStoragePolicy.write(SavedResult(bindingDigest: WorkflowDigest.hash(encoded), output: output), at: parent.appendingPathComponent("result.json"))
            await host.shutdown(); hosts.removeValue(forKey: invocation.id)
            return
        } catch {
            await host.shutdown(); hosts.removeValue(forKey: invocation.id)
            throw error
        }
    }
    private func binding(_ invocation: WorkflowRetrospectiveInvocation) throws -> Binding {
        guard !closed else { throw RuntimeFailure.notReady }
        let parent = directory.appendingPathComponent(invocation.id.uuidString)
        let binding = try WorkflowRuntimeRecordStorage.read(Binding.self, at: parent.appendingPathComponent("binding.json"))
        try binding.root.validate(directory: true, privateDirectory: true); try binding.registration.validate(); try binding.journal.validate()
        guard binding.invocation == invocation, binding.root.path == parent.path,
              binding.journal.path == parent.appendingPathComponent("runtime/runtime.sqlite").path,
              registrations.contains(binding.registration) else { throw WorkflowAdapterError.invalidBinding }
        return binding
    }
    func observe(_ invocation: WorkflowRetrospectiveInvocation) async throws -> WorkflowRetrospectiveObservationResult {
        guard !closed else { throw RuntimeFailure.notReady }
        let parent = directory.appendingPathComponent(invocation.id.uuidString)
        let invocationDigest = try WorkflowDigest.hash(WorkflowDigest.encode(invocation))
        if hosts[invocation.id] != nil {
            return .init(status: .alive, draft: nil, evidenceDigest: invocationDigest, message: "현재 소유자가 호출을 처리 중입니다.")
        }
        guard try RuntimeStoragePolicy.exists(parent.appendingPathComponent("binding.json")) else {
            return .init(status: .unknown, draft: nil, evidenceDigest: invocationDigest, message: "원래 실행 등록을 확인할 수 없습니다. 파일 부재만으로 미접수를 확정하지 않습니다.")
        }
        let binding = try binding(invocation)
        // Read durable terminal evidence, not a saved UI success flag. Never attach a process controller here.
        let journal = try RuntimeJournal(directory: parent.appendingPathComponent("runtime")); defer { journal.close() }
        let snapshot = try journal.snapshot()
        guard snapshot.storageID == binding.command.storageID, snapshot.workspaceID == binding.command.workspaceID else { throw WorkflowAdapterError.invalidBinding }
        var receipt: RuntimeReceipt?
        do { receipt = try journal.receipt(invocation.id) } catch RuntimeFailure.notFound { }
        let childURL = parent.appendingPathComponent("child.json")
        let child = try RuntimeStoragePolicy.exists(childURL) ? RuntimeStoragePolicy.read(WorkflowRuntimeChildRecord.self, at: childURL) : nil
        let tasks = try journal.workspaceTasks()
        var bytes = try WorkflowDigest.encode(binding)
        bytes.append(try WorkflowDigest.encode(snapshot)); bytes.append(try WorkflowDigest.encode(receipt)); bytes.append(try WorkflowDigest.encode(child))
        bytes.append(try WorkflowDigest.encode(tasks))
        func result(_ status: WorkflowPlanningRecoveryStatus, output: WorkflowRetrospectiveDraft? = nil, _ message: String) throws -> WorkflowRetrospectiveObservationResult {
            var evidence = bytes
            evidence.append(try WorkflowDigest.encode(output))
            try binding.journal.validate(); try binding.root.validate(directory: true, privateDirectory: true)
            return .init(status: status, draft: output, evidenceDigest: WorkflowDigest.hash(evidence), message: message)
        }
        guard let receipt else {
            if snapshot.runs.isEmpty && snapshot.eventSequence == 0 && child == nil {
                return try result(.notAccepted, "원래 journal에서 접수·실행·자식 생성이 없음을 확인했습니다.")
            }
            return try result(.unknown, "원래 접수와 실행 기록을 대조할 수 없습니다.")
        }
        guard receipt.payloadHash == (try WorkflowRuntimeRecovery.hash(binding.command)), receipt.payloadHashScheme == .sha256,
              receipt.commandKind == .startTask, receipt.acceptedServiceEpoch == binding.command.serviceEpoch,
              receipt.runID == binding.task.runs[0].id, receipt.eventSequence <= snapshot.eventSequence,
              let run = snapshot.runs.first(where: { $0.commandID == invocation.id }), run.id == receipt.runID,
              snapshot.runs.count == 1 else { throw WorkflowAdapterError.invalidBinding }
        guard let child else { return try result(.unknown, "접수는 확인됐지만 자식 종료 근거가 없습니다.") }
        guard child.runID == run.id, child.generation == run.generation, run.process == nil || child.process == run.process else { throw WorkflowAdapterError.invalidBinding }
        let childState = child.terminated ? WorkflowRecoveryEvidence.Child.exited : WorkflowRuntimeProcessProbe.observe(child.process)
        if childState == .alive { return try result(.alive, "원래 프로세스가 아직 실행 중입니다.") }
        guard childState == .exited, !run.state.isActive, run.state != .unknown else {
            return try result(.unknown, "원래 실행 결과는 미확인입니다. 자동 재시도하지 않으며 복원 PID에 신호를 보내지 않습니다.")
        }
        guard run.state == .exited, run.exitCode == 0, !run.outputTruncated, run.assistantResponseTruncated != true else {
            return try result(.failed, "원래 실행이 실패했거나 응답이 잘렸습니다.")
        }
        // A durable complete response can survive a crash before result.json or aggregate publication.
        let savedURL = parent.appendingPathComponent("result.json")
        let saved = try RuntimeStoragePolicy.exists(savedURL) ? RuntimeStoragePolicy.read(SavedResult.self, at: savedURL) : nil
        let output: WorkflowRetrospectiveDraft
        do {
            guard let text = tasks.first(where: { $0.id == binding.task.id })?.runs.first(where: { $0.id == run.id })?.assistantResponse else { throw RuntimeFailure.malformed }
            output = try decode(binding, text: text)
        } catch {
            if saved != nil { throw error }
            return try result(.failed, "원래 회고 응답의 형식·근거 인용 검증에 실패했습니다.")
        }
        if let saved {
            guard saved.output == output, try saved.bindingDigest == WorkflowDigest.hash(WorkflowDigest.encode(binding)) else { throw WorkflowAdapterError.invalidBinding }
        }
        return try result(.completed, output: output, "원래 호출의 완료·응답·범위를 대조했습니다. 새 호출 없이 결과만 반영합니다.")
    }
    private func readOutput(_ binding: Binding, host: InProcessRuntimeHost) async throws -> WorkflowRetrospectiveDraft {
        let snapshot = try await host.snapshot(), parent = URL(fileURLWithPath: binding.root.path)
        guard let run = snapshot.runs.first(where: { $0.commandID == binding.invocation.id }) else { throw WorkflowAdapterError.invalidBinding }
        try validateTerminal(run, parent: parent)
        let tasks = try await host.workspaceTasks()
        guard let text = tasks.first(where: { $0.id == binding.task.id })?.runs.first(where: { $0.id == run.id })?.assistantResponse else { throw RuntimeFailure.malformed }
        return try decode(binding, text: text)
    }
    func retrospectiveUsage(_ invocation: WorkflowRetrospectiveInvocation) async throws -> WorkflowUsageReport? {
        let parent = directory.appendingPathComponent(invocation.id.uuidString)
        guard try RuntimeStoragePolicy.exists(parent.appendingPathComponent("binding.json")) else { return nil }
        let binding = try binding(invocation), url = parent.appendingPathComponent("usage.json")
        guard try RuntimeStoragePolicy.exists(url) else { return nil }
        let value = try WorkflowUsageCollector.read(at: url), attribution = value.attribution, dispatch = attribution.dispatch
        guard attribution.bindingDigest == (try WorkflowDigest.hash(WorkflowDigest.encode(binding))),
              attribution.storageID == binding.command.storageID, attribution.serviceEpoch == binding.command.serviceEpoch,
              dispatch == invocation.dispatch() else { throw WorkflowAdapterError.invalidBinding }
        let journal = try RuntimeJournal(directory: parent.appendingPathComponent("runtime")); defer { journal.close() }
        let snapshot = try journal.snapshot()
        guard snapshot.storageID == binding.command.storageID, snapshot.workspaceID == binding.command.workspaceID else { throw WorkflowAdapterError.invalidBinding }
        if let runtime = attribution.runtime {
            guard let run = snapshot.runs.first(where: { $0.id == runtime.runID }), runtime.runID == binding.task.runs[0].id,
                  runtime.workspaceID == snapshot.workspaceID, runtime.generation == run.generation, run.commandID == invocation.id,
                  value.sessionID == nil || value.sessionID == run.providerSessionID else { throw WorkflowAdapterError.invalidBinding }
        } else if value.sessionID != nil || !value.samples.isEmpty { throw WorkflowAdapterError.invalidBinding }
        try value.validateModelRequest(registration: binding.registration)
        try value.validateEffectiveModel(responseURL: parent.appendingPathComponent("provider-response.json"))
        if let evidence = value.configurationEvidence {
            guard evidence == (try WorkflowConfigurationEvidence(registration: binding.registration, context: invocation.context(),
                reviewBinding: nil, instructionScope: .retrospectiveContract,
                reservation: evidence.callBounds == nil ? nil : invocation.dispatch().reservation)) else { throw WorkflowAdapterError.invalidBinding }
        }
        try binding.journal.validate(); try binding.root.validate(directory: true, privateDirectory: true)
        return try value.report()
    }
    private func validateTerminal(_ run: RuntimeRunSnapshot, parent: URL) throws {
        let child = try RuntimeStoragePolicy.read(WorkflowRuntimeChildRecord.self, at: parent.appendingPathComponent("child.json"))
        guard run.state == .exited, run.exitCode == 0, !run.outputTruncated, run.assistantResponseTruncated != true,
              child.runID == run.id, child.generation == run.generation, child.process == run.process, child.terminated
        else { throw WorkflowArtifactError.incomplete }
    }
    private func decode(_ binding: Binding, text: String) throws -> WorkflowRetrospectiveDraft {
        guard !text.isEmpty, text.utf8.count <= 131_072 else { throw RuntimeFailure.malformed }
        let draft = try JSONDecoder().decode(WorkflowRetrospectiveDraft.self, from: Data(text.utf8))
        try draft.validate(request: binding.invocation.call.request, record: binding.invocation.record)
        return draft
    }
    func close() async {
        closed = true
        for host in hosts.values { await host.shutdown() }
        hosts.removeAll()
    }
}
