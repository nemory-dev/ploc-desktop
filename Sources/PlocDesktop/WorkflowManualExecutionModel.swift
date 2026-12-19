import Foundation
import PlocCore
import PlocRuntime
import SwiftUI

protocol WorkflowManualExecutionEngine: Sendable {
    func manualInputPreparation(_ dispatch: WorkflowDispatch) async throws -> WorkflowManualInputPreparation?
    func prepareManualExecutionInput(_ dispatch: WorkflowDispatch, expectedRevision: UInt64, prompt: String) async throws -> WorkflowManualInputPreparation
    func prepareManualReviewInput(_ dispatch: WorkflowDispatch, expectedRevision: UInt64, prompt: String, purpose: WorkflowManualReviewPurpose) async throws -> WorkflowManualInputPreparation
    func finalizeManualExecutionInput(_ dispatch: WorkflowDispatch, expectedRevision: UInt64) async throws -> WorkflowStepResult
    func manualExecutionResources(_ workflowID: UUID) async throws -> WorkflowManualExecutionResources?
    func prepareManualExecutionResources(_ workflowID: UUID, expectedRevision: UInt64, documentContracts: [WorkflowDocumentContract]) async throws -> WorkflowManualExecutionResources
    func measurementStudies() async throws -> [WorkflowMeasurementStudy]
    func snapshot(observing: Bool) async throws -> WorkflowWorkspaceSnapshot
    func beginManualMeasurement(studyID: UUID, trialID: UUID, planID: UUID, expectedRevision: UInt64) async throws
    func reserveManualMeasurement(studyID: UUID, trialID: UUID, stepID: UUID, inputArtifactIDs: [UUID], callID: UUID, expectedRevision: UInt64) async throws -> WorkflowDispatch
    func submitManualMeasurement(_ input: WorkflowManualExecutionInput) async throws
}
extension WorkflowWorkspace: WorkflowManualExecutionEngine {}

@MainActor final class WorkflowManualExecutionModel: ObservableObject {
    let studyID: UUID
    let trialID: UUID
    private let engine: any WorkflowManualExecutionEngine
    private struct Reservation {
        let workflowID: UUID
        let projectID: UUID
        let plan: WorkflowPlanVersion
        let revision: UInt64
        let stepID: UUID
        let inputs: [UUID]
        let callID: UUID
        func matches(_ dispatch: WorkflowDispatch) -> Bool {
            dispatch.workflowID == workflowID && dispatch.projectID == projectID && dispatch.planDigest == plan.digest &&
                dispatch.attempt.planID == plan.id && dispatch.attempt.stepID == stepID &&
                dispatch.attempt.id == callID && dispatch.attempt.commandID == callID &&
                dispatch.reservation.inputArtifactIDs == inputs && dispatch.manualMeasurement?.workflowRevision == revision
        }
    }
    private enum Operation {
        case begin(WorkflowPlanVersion)
        case reserve(Reservation)
        case submit(WorkflowDispatch)
        case resources([WorkflowDocumentContract], WorkflowManualExecutionResources?)
        case input(WorkflowDispatch, String, WorkflowManualReviewPurpose?, WorkflowManualInputPreparation?)
        case finalize(WorkflowDispatch, WorkflowStepResult?)
    }
    private var operation: Operation?
    private var localReservations = Set<UUID>()
    private var attemptedSubmissions = Set<UUID>()
    private var attemptedFinalizations = Set<UUID>()
    @Published private(set) var loaded = false
    @Published private(set) var busy = false
    @Published private(set) var workflow: WorkflowRecord?
    @Published private(set) var study: WorkflowMeasurementStudy?
    @Published private(set) var dispatches: [WorkflowDispatch] = []
    @Published private(set) var commands: [WorkflowCommandIntent] = []
    @Published private(set) var pending = false
    @Published private(set) var error: String?
    @Published private(set) var status: String?
    @Published private(set) var selected: WorkflowDispatch?
    @Published private(set) var inputPreparation: WorkflowManualInputPreparation?
    @Published private(set) var inputPreparationLoaded = false
    var selectedResult: WorkflowStepResult? {
        workflow?.execution?.results.first { $0.attemptID == selected?.attempt.id }
    }
    var canFinalizeInput: Bool {
        guard canWrite, let selected, inputPreparation?.input != nil, selectedResult == nil,
              selected.attempt.role != .review,
              !attemptedFinalizations.contains(selected.attempt.id), selected.reservation.deadline > Date(),
              [.running, .paused].contains(workflow?.execution?.control),
              let command = commands.first(where: { $0.id == selected.attempt.commandID }),
              command.submissionStarted, command.evidence?.decision == .terminationObserved else { return false }
        return true
    }
    func finalizeInput() async {
        guard canFinalizeInput, let selected, let workflow else { return }
        attemptedFinalizations.insert(selected.attempt.id)
        busy = true; pending = true; operation = .finalize(selected, nil); error = nil; status = nil
        defer { busy = false }
        do {
            let response = try await engine.finalizeManualExecutionInput(selected, expectedRevision: workflow.revision)
            try Task.checkCancellation()
            guard response.attemptID == selected.attempt.id else { throw WorkflowError.invalidReference }
            operation = .finalize(selected, response)
            try await read()
        } catch { self.error = "산출물 확정 확인 필요 · 같은 검증을 재실행하지 않습니다. 원래 기록을 조회하고 작업 상세의 복구 상태를 확인하세요. \(error)" }
    }
    var canPrepareInput: Bool {
        guard canWrite, inputPreparationLoaded, resources?.ready == true, let selected,
              [.planning, .implementation, .retrospective, .review].contains(selected.attempt.role),
              localReservations.contains(selected.attempt.id), !attemptedSubmissions.contains(selected.attempt.id),
              commands.first(where: { $0.id == selected.attempt.commandID })?.submissionStarted == false,
              workflow?.execution?.control == .running, selected.reservation.deadline > Date()
        else { return false }
        return inputPreparation?.input == nil
    }
    func prepareInput(prompt: String) async {
        await prepareInput(prompt: prompt, purpose: nil)
    }
    func prepareReviewInput(prompt: String, purpose: WorkflowManualReviewPurpose) async {
        await prepareInput(prompt: prompt, purpose: purpose)
    }
    private func prepareInput(prompt: String, purpose: WorkflowManualReviewPurpose?) async {
        guard canPrepareInput, let selected, let workflow,
              (selected.attempt.role == .review) == (purpose != nil),
              inputPreparation == nil || (inputPreparation?.prompt == prompt && inputPreparation?.reviewPurpose == purpose) else { return }
        busy = true; pending = true; operation = .input(selected, prompt, purpose, nil); error = nil; status = nil
        defer { busy = false }
        do {
            let response: WorkflowManualInputPreparation
            if let purpose {
                response = try await engine.prepareManualReviewInput(selected, expectedRevision: workflow.revision, prompt: prompt, purpose: purpose)
            } else {
                response = try await engine.prepareManualExecutionInput(selected, expectedRevision: workflow.revision, prompt: prompt)
            }
            try Task.checkCancellation(); try validateInputPreparation(response, dispatch: selected, resources: resources)
            guard response.prompt == prompt, response.reviewPurpose == purpose, response.input != nil else { throw WorkflowError.conflict }
            operation = .input(selected, prompt, purpose, response)
            try await read()
        } catch { self.error = "입력 준비 확인 필요 · 다시 조회하여 원래 지시문과 준비 상태를 확인하세요. \(error)" }
    }
    var pendingID: UUID? {
        switch operation {
        case .finalize(let dispatch, _): dispatch.attempt.id
        case .input(let dispatch, _, _, _): dispatch.attempt.id
        case .resources: workflow?.id
        case .begin(let plan): plan.id
        case .reserve(let request): request.callID
        case .submit(let dispatch): dispatch.attempt.id
        case nil: nil
        }
    }
    var deadline: Date? {
        guard let study, let trial = study.manifest.assignments.first(where: { $0.id == trialID }),
              let block = study.manifest.blocks.first(where: { $0.id == trial.blockID }),
              let start = study.startedBlocks[block.id] else { return nil }
        return start.addingTimeInterval(block.durationSeconds)
    }
    var canWrite: Bool { loaded && !busy && !pending && deadline.map { Date() < $0 } == true }
    init(engine: any WorkflowManualExecutionEngine, studyID: UUID, trialID: UUID) {
        self.engine = engine; self.studyID = studyID; self.trialID = trialID
    }
    func load() async {
        guard !busy else { return }
        busy = true; loaded = false; error = nil
        defer { busy = false }
        do { try await read() }
        catch { self.error = "실행 기록 조회 실패 · 조작을 차단합니다. 원래 작업과 호출 ID를 다시 확인하세요. \(error)" }
    }
    private func read() async throws {
        let studies = try await engine.measurementStudies()
        let snapshot = try await engine.snapshot(observing: false)
        let current = try await engine.measurementStudies()
        try Task.checkCancellation()
        guard studies == current, Set(studies.map(\.id)).count == studies.count,
              Set(snapshot.workflows.map(\.id)).count == snapshot.workflows.count,
              Set(snapshot.commands.map(\.id)).count == snapshot.commands.count,
              let study = studies.first(where: { $0.id == studyID }),
              let trial = study.manifest.assignments.first(where: { $0.id == trialID }),
              study.manifest.blocks.first(where: { $0.id == trial.blockID })?.condition == .manual,
              let record = snapshot.workflows.first(where: { $0.id == trial.workflowID }),
              record.projectID == trial.projectID, record.planning == nil,
              !snapshot.issues.contains(where: { $0.workflowID == record.id }) else { throw WorkflowError.invalidReference }
        let resources = try await engine.manualExecutionResources(record.id)
        try Task.checkCancellation()
        if let resources { try validateResources(resources, record: record, study: study) }
        if let old = self.resources {
            guard let resources, resources.scope == old.scope, resources.documentContracts == old.documentContracts,
                  !old.ready || resources.ready else { throw WorkflowError.conflict }
        }
        if let old = self.study { guard old.manifest == study.manifest, study.revision >= old.revision else { throw WorkflowError.conflict } }
        if let old = workflow {
            guard old.id == record.id, old.projectID == record.projectID, old.goal == record.goal,
                  old.plans == record.plans, record.revision >= old.revision else { throw WorkflowError.conflict }
        }
        let commands = snapshot.commands.filter { $0.workflowID == record.id }
        for old in self.commands {
            guard let current = commands.first(where: { $0.id == old.id }), current.payload == old.payload,
                  current.revision >= old.revision, !old.submissionStarted || current.submissionStarted
            else { throw WorkflowError.conflict }
        }
        let dispatches = try commands.map { command -> WorkflowDispatch in
            let d = try JSONDecoder().decode(WorkflowDispatch.self, from: command.payload)
            guard d.workflowID == record.id, d.projectID == record.projectID,
                  d.attempt.commandID == command.id, d.attempt.id == command.id,
                  d.manualMeasurement?.studyID == studyID, d.manualMeasurement?.trialID == trialID,
                  d.manualMeasurement?.manifestDigest == (try study.manifest.digest),
                  let plan = record.plans.first(where: { $0.id == d.attempt.planID }), plan.digest == d.planDigest,
                  plan.steps.contains(where: { $0.id == d.attempt.stepID && $0.role == d.attempt.role }),
                  record.execution?.reservations.contains(d.reservation) == true,
                  record.attempts.contains(where: { $0.id == d.attempt.id && $0.commandID == command.id &&
                      $0.stepID == d.attempt.stepID && $0.planID == d.attempt.planID && $0.provider == d.attempt.provider && $0.role == d.attempt.role })
            else { throw WorkflowError.invalidReference }
            return d
        }
        guard Set(commands.map(\.id)) == Set(record.attempts.map(\.commandID)) else { throw WorkflowError.conflict }
        var selected = self.selected.flatMap { old in dispatches.first { $0 == old } }
        switch operation {
        case .finalize(let dispatch, let response):
            guard selected == dispatch, dispatches.contains(dispatch) else { throw WorkflowError.conflict }
            let result = record.execution?.results.first { $0.attemptID == dispatch.attempt.id }
            guard response == nil || response == result else { throw WorkflowError.conflict }
            status = result == nil
                ? "산출물 확정 기록이 없습니다. 작업 상세에서 원래 검증과 종료·복구 상태를 확인하세요. 같은 검증을 재실행하지 않습니다."
                : "선택한 호출의 산출물·검증 결과를 확인했습니다. 통과 여부는 작업 상세에서 확인하고 다음 단계는 직접 예약하세요."
        case .input: break
        case .resources(let contracts, let response):
            if let resources {
                guard resources.documentContracts == contracts, response == nil || resources == response else { throw WorkflowError.conflict }
                status = resources.ready ? "실행 자원 준비 기록을 확인했습니다. 호출 예약·입력 작성·제출은 별도입니다." : "원래 준비 조건을 보존했습니다. 미완료 자원은 명시적으로 준비를 계속하세요."
            } else {
                guard response == nil else { throw WorkflowError.conflict }
                status = "저장된 자원 준비 기록이 없습니다. 조건을 확인한 뒤 명시적으로 다시 준비하세요."
            }
        case .begin(let plan):
            guard record.plans.contains(plan), record.execution == nil || record.execution?.planID == plan.id else { throw WorkflowError.conflict }
            status = record.execution == nil ? "계획 활성화가 완료되지 않았습니다. 현재 상태를 확인한 뒤 명시적으로 다시 시작하세요." : "사람이 지정한 계획을 활성화했습니다. 호출은 별도로 예약·제출하세요."
        case .reserve(let request):
            if let dispatch = dispatches.first(where: { $0.attempt.id == request.callID }) {
                guard request.matches(dispatch) else { throw WorkflowError.conflict }
                localReservations.insert(request.callID); selected = dispatch
                status = "원래 호출 예약을 확인했습니다. 실행 입력을 지정하고 별도로 제출하세요."
            } else { status = "원래 호출 예약이 없습니다. 현재 계획·단계를 확인한 뒤 명시적으로 다시 예약하세요." }
        case .submit(let dispatch):
            guard dispatches.contains(dispatch), let command = commands.first(where: { $0.id == dispatch.attempt.commandID })
            else { throw WorkflowError.conflict }
            status = command.submissionStarted
                ? "원래 제출 시작 기록을 확인했습니다. 접수·실행 결과는 작업 상세에서 확인하세요. 재제출하지 않습니다."
                : "제출 시작 기록이 없습니다. 이 화면에서 같은 호출을 재제출하지 않습니다. 작업 상세에서 원래 호출의 복구 상태를 확인하세요."
        case nil: break
        }
        let preparation: WorkflowManualInputPreparation?
        if let selected {
            preparation = try await engine.manualInputPreparation(selected)
            try Task.checkCancellation()
            if let preparation { try validateInputPreparation(preparation, dispatch: selected, resources: resources) }
            if let old = inputPreparation, old.dispatch == selected {
                guard let preparation, preparation.prompt == old.prompt, preparation.reviewPurpose == old.reviewPurpose,
                      old.input == nil || preparation.input == old.input else { throw WorkflowError.conflict }
            }
        } else { preparation = nil }
        if case .input(let dispatch, let prompt, let purpose, let response) = operation {
            guard selected == dispatch else { throw WorkflowError.conflict }
            if let preparation {
                guard preparation.prompt == prompt, preparation.reviewPurpose == purpose,
                      response == nil || response == preparation else { throw WorkflowError.conflict }
                status = preparation.input == nil
                    ? "원래 지시문을 보존했습니다. 같은 지시로 입력 준비를 명시적으로 계속하세요."
                    : "원래 실행 입력을 확인했습니다. 지시문·의존 근거를 검토한 뒤 별도로 제출하세요."
            } else {
                guard response == nil else { throw WorkflowError.conflict }
                status = "저장된 입력 준비가 없습니다. 지시문과 현재 예약을 확인한 뒤 명시적으로 다시 준비하세요."
            }
        }
        self.inputPreparation = preparation; inputPreparationLoaded = selected != nil
        self.resources = resources; self.study = study; workflow = record; self.commands = commands; self.dispatches = dispatches; self.selected = selected
        operation = nil; pending = false; loaded = true; error = nil
    }
    @Published private(set) var resources: WorkflowManualExecutionResources?
    private func validateInputPreparation(_ preparation: WorkflowManualInputPreparation, dispatch: WorkflowDispatch,
                                          resources: WorkflowManualExecutionResources?) throws {
        try preparation.validate()
        guard preparation.dispatch == dispatch, let resources, resources.ready else { throw WorkflowError.invalidReference }
        if let input = preparation.input {
            guard input.context.manifest.instructions == resources.scope.instructions,
                  input.context.manifest.instructionVersion == resources.scope.instructionVersion,
                  input.context.manifest.testConfigurationVersion == resources.scope.testConfigurationVersion,
                  input.artifactPreparation == nil || input.artifactPreparation?.allowedPaths == resources.scope.allowedPaths,
                  input.reviewBinding == nil || input.reviewBinding?.baseOID == resources.scope.baseOID
            else { throw WorkflowError.invalidReference }
        }
    }
    private func validateResources(_ resources: WorkflowManualExecutionResources, record: WorkflowRecord,
                                   study: WorkflowMeasurementStudy) throws {
        guard resources.workflowID == record.id, resources.projectID == record.projectID,
              resources.studyID == studyID, resources.trialID == trialID,
              resources.manifestDigest == (try study.manifest.digest),
              resources.scope.baseOID == study.manifest.assignments.first(where: { $0.id == trialID })?.baseOID,
              resources.planID == record.execution?.planID,
              record.plans.contains(where: { $0.id == resources.planID && $0.digest == resources.planDigest })
        else { throw WorkflowError.invalidReference }
        try resources.scope.validate()
        for contract in resources.documentContracts { try contract.validate() }
    }
    var canPrepareResources: Bool {
        guard canWrite, resources?.ready != true, let execution = workflow?.execution else { return false }
        return [.running, .paused].contains(execution.control) && Date() >= execution.startedAt && Date() < execution.deadline
    }
    func prepareResources(documentContracts: [WorkflowDocumentContract]) async {
        guard canPrepareResources, let workflow, let study else { return }
        busy = true; pending = true; operation = .resources(documentContracts, nil); error = nil; status = nil
        defer { busy = false }
        do {
            let response = try await engine.prepareManualExecutionResources(workflow.id,
                expectedRevision: workflow.revision, documentContracts: documentContracts)
            try Task.checkCancellation()
            try validateResources(response, record: workflow, study: study)
            guard response.ready, response.documentContracts == documentContracts else { throw WorkflowError.conflict }
            operation = .resources(documentContracts, response)
            try await read()
        } catch { self.error = "실행 자원 준비 확인 필요 · 다시 조회하여 원래 준비 조건과 상태를 확인하세요. \(error)" }
    }
    func begin(planID: UUID) async {
        guard canWrite, let workflow, workflow.execution == nil, workflow.attempts.isEmpty,
              let plan = workflow.plans.first(where: { $0.id == planID }) else { return }
        busy = true; pending = true; operation = .begin(plan); error = nil; status = nil
        defer { busy = false }
        do {
            try await engine.beginManualMeasurement(studyID: studyID, trialID: trialID, planID: planID, expectedRevision: workflow.revision)
            try await read()
        } catch { self.error = "계획 활성화 확인 필요 · 다시 조회 전 다른 조작을 막습니다. \(error)" }
    }
    func reserve(stepID: UUID, inputArtifactIDs: [UUID], callID: UUID) async {
        guard canWrite, let workflow, let execution = workflow.execution, execution.control == .running,
              let plan = workflow.plans.first(where: { $0.id == execution.planID }), plan.steps.contains(where: { $0.id == stepID }),
              Set(inputArtifactIDs).count == inputArtifactIDs.count,
              !commands.contains(where: { $0.id == callID }) else { return }
        let request = Reservation(workflowID: workflow.id, projectID: workflow.projectID, plan: plan,
            revision: workflow.revision, stepID: stepID, inputs: inputArtifactIDs, callID: callID)
        busy = true; pending = true; operation = .reserve(request); error = nil; status = nil
        defer { busy = false }
        do {
            let dispatch = try await engine.reserveManualMeasurement(studyID: studyID, trialID: trialID, stepID: stepID,
                inputArtifactIDs: inputArtifactIDs, callID: callID, expectedRevision: workflow.revision)
            try Task.checkCancellation()
            guard request.matches(dispatch), dispatch.manualMeasurement?.studyID == studyID,
                  dispatch.manualMeasurement?.trialID == trialID,
                  dispatch.manualMeasurement?.manifestDigest == (try study?.manifest.digest) else { throw WorkflowError.conflict }
            try await read()
        } catch { self.error = "호출 예약 확인 필요 · 재전송하지 않습니다. 다시 조회하여 원래 호출 ID를 확인하세요. \(error)" }
    }
    func select(_ id: UUID?) {
        guard loaded, !busy, !pending else { return }
        if selected?.attempt.id != id { inputPreparation = nil; inputPreparationLoaded = false }
        selected = dispatches.first { $0.attempt.id == id }
    }
    func canSubmit(_ input: WorkflowManualExecutionInput) -> Bool {
        canWrite && selected == input.dispatch && localReservations.contains(input.dispatch.attempt.id) &&
            !attemptedSubmissions.contains(input.dispatch.attempt.id) && workflow?.execution?.control == .running &&
            input.dispatch.reservation.deadline > Date() && commands.first(where: { $0.id == input.dispatch.attempt.commandID })?.submissionStarted == false &&
            (inputPreparation == nil || inputPreparation?.input == input) &&
            (try? input.encoded()) != nil
    }
    func submit(_ input: WorkflowManualExecutionInput) async {
        guard canSubmit(input) else { return }
        attemptedSubmissions.insert(input.dispatch.attempt.id)
        busy = true; pending = true; operation = .submit(input.dispatch); error = nil; status = nil
        defer { busy = false }
        do {
            try await engine.submitManualMeasurement(input)
            try await read()
        } catch { self.error = "실행 제출 확인 필요 · 같은 호출을 재전송하지 않습니다. 다시 조회한 뒤 작업 상세의 원래 요청·복구 기록을 확인하세요. \(error)" }
    }
}
