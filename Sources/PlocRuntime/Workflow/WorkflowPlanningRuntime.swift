import Foundation
import PlocCore
import PlocRuntimeProtocol

enum WorkflowPlanningCheckpoint: Sendable { case beforeSubmission, afterCompletion }

/// Owns read-only planning/review calls before implementation approval. Persisted calls never replay.
actor WorkflowPlanningRuntime: WorkflowPlanningProvider {
    let directory: URL
    let registrations: [WorkflowRegistration]
    private var hosts: [UUID: InProcessRuntimeHost] = [:]
    private var closed = false
    private let checkpoint: @Sendable (WorkflowPlanningCheckpoint) throws -> Void
    private struct Binding: Codable {
        let invocation: WorkflowPlanningInvocation
        let registration: WorkflowRegistration
        let root: RuntimeFileIdentity
        let journal: WorkflowJournalFileIdentity
        let command: RuntimeCommand
        let task: AgentTask
        let reservation: WorkflowReservation?
    }
    private struct SavedResult: Codable {
        let bindingDigest: String
        let output: WorkflowPlanningOutput
    }
    private struct PlanResponse: Decodable { let steps: [WorkflowStep] }
    init(directory: URL, registrations: [WorkflowRegistration], checkpoint: @escaping @Sendable (WorkflowPlanningCheckpoint) throws -> Void = { _ in }) {
        self.directory = directory; self.registrations = registrations; self.checkpoint = checkpoint
    }
    func run(_ invocation: WorkflowPlanningInvocation) async throws -> WorkflowPlanningOutput {
        guard !closed, hosts.isEmpty, let registration = registrations.first(where: {
            $0.projectID == invocation.projectID && $0.role == invocation.role
        }) else { throw WorkflowAdapterError.unsupportedCapability }
        try registration.validate()
        let context = try invocation.context()
        let launch = try invocation.role == .review ? WorkflowClaudeReviewer.launch(registration: registration, context: context, binding: invocation.binding()) :
            WorkflowCodexAdapter.launch(registration: registration, context: context)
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
                                 provider: invocation.role == .review ? .claude : .codex)
            let command = RuntimeCommand(commandID: invocation.id, kind: .startTask, storageID: storageID, serviceEpoch: host.serviceEpoch,
                workspaceID: workspaceID, expectedRevision: snapshot.revision, startTask: .init(goal: launch.prompt))
            let now = Date()
            let reservation = WorkflowReservation(attemptID: invocation.id, inputArtifactIDs: [], scheduledAt: now,
                deadline: now.addingTimeInterval(600), ordinal: 1)
            let binding = Binding(invocation: invocation, registration: registration, root: identity,
                journal: try .capture(root.appendingPathComponent("runtime.sqlite")), command: command, task: task, reservation: reservation)
            let bindingURL = parent.appendingPathComponent("binding.json"), encoded = try WorkflowDigest.encode(binding)
            try WorkflowRuntimeRecordStorage.write(binding, at: bindingURL)
            let check: @Sendable () throws -> Void = {
                try initialCheck(); try binding.journal.validate()
                guard try WorkflowDigest.encode(WorkflowRuntimeRecordStorage.read(Binding.self, at: bindingURL)) == encoded else { throw RuntimeFailure.storageBlocked }
            }
            try await host.bindLocalSourceCheck(check)
            let attempt = WorkflowAttempt(id: invocation.id, stepID: invocation.id, planID: invocation.plan?.id ?? invocation.id,
                commandID: invocation.id, provider: registration.provider, role: invocation.role)
            let dispatch = WorkflowDispatch(workflowID: invocation.workflowID, projectID: invocation.projectID,
                planDigest: context.manifest.planDigest, attempt: attempt,
                reservation: reservation)
            let usage = WorkflowUsageCollector(attribution: .init(dispatch: dispatch, storageID: storageID, serviceEpoch: host.serviceEpoch,
                runtime: nil, bindingDigest: WorkflowDigest.hash(encoded)), scope: invocation.role == .review ? .claudeFinal : .codexSessionCumulative,
                configurationEvidence: try .init(registration: registration, context: context, reviewBinding: launch.reviewBinding,
                    reservation: reservation))
            let persist: @Sendable () throws -> Void = { try usage.persist(at: parent.appendingPathComponent("usage.json"), validate: check) }
            try persist()
            let execution: any RuntimeExecution
            if invocation.role == .review {
                execution = WorkflowClaudeReviewer(registration: registration, prompt: launch.prompt, sessionID: invocation.id.uuidString,
                    binding: try invocation.binding(), validate: check, saveResponse: { response in
                        try check()
                        let file = parent.appendingPathComponent("provider-response.json")
                        guard try !RuntimeStoragePolicy.exists(file) else { throw WorkflowError.conflict }
                        try RuntimeStoragePolicy.write(response, at: file)
                    }, usage: usage)
            } else { execution = WorkflowCodexAdapter(registration: registration, usage: usage) }
            let tracked = WorkflowTrackedExecution(base: WorkflowUsageExecution(base: execution, collector: usage, persist: persist),
                childURL: parent.appendingPathComponent("child.json"), validate: check, checkpoint: { _ in })
            try checkpoint(.beforeSubmission)
            _ = try await host.beginWorkspaceRun(task: task, runID: task.runs[0].id, prompt: launch.prompt, execution: tracked, command: command)
            let deadline = ContinuousClock.now.advanced(by: .seconds(600))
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
            return output
        } catch {
            await host.shutdown(); hosts.removeValue(forKey: invocation.id)
            throw error
        }
    }
    func validate(_ invocation: WorkflowPlanningInvocation, output: WorkflowPlanningOutput) async throws {
        let observed = try await observe(invocation)
        guard observed.status == .completed, observed.output == output else { throw WorkflowAdapterError.invalidBinding }
    }
    private func binding(_ invocation: WorkflowPlanningInvocation) throws -> Binding {
        guard !closed else { throw RuntimeFailure.notReady }
        let parent = directory.appendingPathComponent(invocation.id.uuidString)
        let binding = try WorkflowRuntimeRecordStorage.read(Binding.self, at: parent.appendingPathComponent("binding.json"))
        try binding.root.validate(directory: true, privateDirectory: true); try binding.registration.validate(); try binding.journal.validate()
        guard binding.invocation == invocation, binding.root.path == parent.path,
              binding.journal.path == parent.appendingPathComponent("runtime/runtime.sqlite").path,
              registrations.contains(binding.registration) else { throw WorkflowAdapterError.invalidBinding }
        return binding
    }
    func observe(_ invocation: WorkflowPlanningInvocation) async throws -> WorkflowPlanningObservation {
        guard !closed else { throw RuntimeFailure.notReady }
        let parent = directory.appendingPathComponent(invocation.id.uuidString)
        let invocationDigest = try WorkflowDigest.hash(WorkflowDigest.encode(invocation))
        if hosts[invocation.id] != nil {
            return .init(status: .alive, output: nil, evidenceDigest: invocationDigest, message: "현재 소유자가 호출을 처리 중입니다.")
        }
        guard try RuntimeStoragePolicy.exists(parent.appendingPathComponent("binding.json")) else {
            return .init(status: .unknown, output: nil, evidenceDigest: invocationDigest, message: "원래 실행 등록을 확인할 수 없습니다. 파일 부재만으로 미접수를 확정하지 않습니다.")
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
        let responseURL = parent.appendingPathComponent("provider-response.json")
        if try RuntimeStoragePolicy.exists(responseURL) {
            bytes.append(try WorkflowDigest.encode(RuntimeStoragePolicy.read(WorkflowProviderResponse.self, at: responseURL)))
        }
        func result(_ status: WorkflowPlanningRecoveryStatus, output: WorkflowPlanningOutput? = nil, stopped: Bool = false, _ message: String) throws -> WorkflowPlanningObservation {
            var evidence = bytes
            evidence.append(try WorkflowDigest.encode(output))
            try binding.journal.validate(); try binding.root.validate(directory: true, privateDirectory: true)
            return .init(status: status, output: output, evidenceDigest: WorkflowDigest.hash(evidence), message: message, canConfirmTermination: stopped)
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
            return try result(.unknown, stopped: childState == .exited, "원래 실행 결과는 미확인입니다. 종료 근거와 사람 확인이 있어야 결과를 포기할 수 있습니다. 복원 PID에 신호를 보내지 않습니다.")
        }
        guard run.state == .exited, run.exitCode == 0, !run.outputTruncated, run.assistantResponseTruncated != true else {
            return try result(.failed, "원래 실행이 실패했거나 응답이 잘렸습니다.")
        }
        // A durable complete response can survive a crash before result.json or aggregate publication.
        let savedURL = parent.appendingPathComponent("result.json")
        let saved = try RuntimeStoragePolicy.exists(savedURL) ? RuntimeStoragePolicy.read(SavedResult.self, at: savedURL) : nil
        let output: WorkflowPlanningOutput
        do {
            guard let text = tasks.first(where: { $0.id == binding.task.id })?.runs.first(where: { $0.id == run.id })?.assistantResponse else { throw RuntimeFailure.malformed }
            output = try decode(binding, text: text)
        } catch {
            if saved != nil { throw error }
            return try result(.failed, "원래 응답이 계획·검토 형식 또는 허용 범위를 충족하지 않습니다.")
        }
        if let saved {
            guard saved.output == output, try saved.bindingDigest == WorkflowDigest.hash(WorkflowDigest.encode(binding)) else { throw WorkflowAdapterError.invalidBinding }
        }
        if case .plan(let steps) = output {
            do { try invocation.scope.validate(WorkflowPlanVersion(workflowID: invocation.workflowID, version: (invocation.plan?.version ?? 0) + 1, steps: steps)) }
            catch { return try result(.failed, output: output, "원래 계획이 허용 경로·검증·단계 구조를 충족하지 않습니다.") }
        }
        return try result(.completed, output: output, "원래 호출의 완료·응답·범위를 대조했습니다. 새 호출 없이 결과만 반영합니다.")
    }
    private func readOutput(_ binding: Binding, host: InProcessRuntimeHost) async throws -> WorkflowPlanningOutput {
        let snapshot = try await host.snapshot(), parent = URL(fileURLWithPath: binding.root.path)
        guard let run = snapshot.runs.first(where: { $0.commandID == binding.invocation.id }) else { throw WorkflowAdapterError.invalidBinding }
        try validateTerminal(run, parent: parent)
        let tasks = try await host.workspaceTasks()
        guard let text = tasks.first(where: { $0.id == binding.task.id })?.runs.first(where: { $0.id == run.id })?.assistantResponse else { throw RuntimeFailure.malformed }
        return try decode(binding, text: text)
    }
    func planningUsage(_ invocation: WorkflowPlanningInvocation) async throws -> WorkflowUsageReport? {
        let parent = directory.appendingPathComponent(invocation.id.uuidString)
        guard try RuntimeStoragePolicy.exists(parent.appendingPathComponent("binding.json")) else { return nil }
        let binding = try binding(invocation), url = parent.appendingPathComponent("usage.json")
        guard try RuntimeStoragePolicy.exists(url) else { return nil }
        let value = try WorkflowUsageCollector.read(at: url), attribution = value.attribution, dispatch = attribution.dispatch
        let context = try invocation.context()
        guard attribution.bindingDigest == (try WorkflowDigest.hash(WorkflowDigest.encode(binding))),
              attribution.storageID == binding.command.storageID, attribution.serviceEpoch == binding.command.serviceEpoch,
              dispatch.workflowID == invocation.workflowID, dispatch.projectID == invocation.projectID,
              dispatch.attempt.id == invocation.id, dispatch.attempt.commandID == invocation.id, dispatch.attempt.stepID == invocation.id,
              dispatch.attempt.planID == (invocation.plan?.id ?? invocation.id), dispatch.attempt.role == invocation.role,
              dispatch.attempt.provider == binding.registration.provider, dispatch.planDigest == context.manifest.planDigest,
              dispatch.reservation.attemptID == invocation.id else { throw WorkflowAdapterError.invalidBinding }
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
        if let reservation = binding.reservation {
            guard dispatch.reservation == reservation else { throw WorkflowAdapterError.invalidBinding }
        }
        if let evidence = value.configurationEvidence {
            guard evidence == (try WorkflowConfigurationEvidence(registration: binding.registration, context: context,
                reviewBinding: invocation.role == .review ? invocation.binding() : nil,
                reservation: binding.reservation)) else { throw WorkflowAdapterError.invalidBinding }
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
    private func decode(_ binding: Binding, text: String) throws -> WorkflowPlanningOutput {
        guard !text.isEmpty, text.utf8.count <= 1_048_576 else { throw RuntimeFailure.malformed }
        if binding.invocation.role == .planning {
            return .plan(try JSONDecoder().decode(PlanResponse.self, from: Data(text.utf8)).steps)
        }
        let response = try RuntimeStoragePolicy.read(WorkflowProviderResponse.self,
            at: URL(fileURLWithPath: binding.root.path).appendingPathComponent("provider-response.json"))
        guard response.exitCode == 0, !response.truncated else { throw RuntimeFailure.malformed }
        let review = try WorkflowClaudeReviewer.decodeSynthetic(response.stdout, expected: binding.invocation.binding(), expectedSessionID: binding.invocation.id.uuidString)
        guard text == String(decoding: try WorkflowDigest.encode(review.result), as: UTF8.self) else { throw WorkflowAdapterError.invalidBinding }
        return .review(review.result)
    }
    func close() async {
        closed = true
        for host in hosts.values { await host.shutdown() }
        hosts.removeAll()
    }
}
