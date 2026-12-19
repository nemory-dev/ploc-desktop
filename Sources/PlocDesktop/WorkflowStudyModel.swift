import Foundation
import PlocCore
import PlocRuntime
import SwiftUI

protocol WorkflowStudyEngine: Sendable {
    func snapshot(observing: Bool) async throws -> WorkflowWorkspaceSnapshot
    func measurementStudies() async throws -> [WorkflowMeasurementStudy]
    func performMeasurementCommand(_ command: WorkflowStudyCommand) async throws -> WorkflowMeasurementStudy
    func measurementCandidates(studyID: UUID, trialID: UUID) async throws -> [WorkflowStudyCandidate]
    func manualMeasurementEnvelope(studyID: UUID, trialID: UUID) async throws -> WorkflowManualUsageEnvelope
}
extension WorkflowWorkspace: WorkflowStudyEngine {}

@MainActor final class WorkflowStudyModel: ObservableObject {
    private let engine: any WorkflowStudyEngine
    private var generation = UUID()
    @Published private(set) var loaded = false
    @Published private(set) var busy = false
    @Published private(set) var studies: [WorkflowMeasurementStudy] = []
    @Published private(set) var workflows: [WorkflowRecord] = []
    @Published private(set) var selectedID: UUID?
    @Published private(set) var trialID: UUID?
    @Published private(set) var pending: WorkflowStudyCommand?
    @Published private(set) var error: String?
    @Published private(set) var status: String?
    @Published private(set) var candidates: [WorkflowStudyCandidate] = []
    @Published private(set) var candidatesLoaded = false
    @Published private(set) var reading = false
    @Published var candidateID: UUID? {
        didSet {
            if candidateID != oldValue {
                criteria = Array(repeating: nil, count: trial?.requirements.count ?? 0); acceptsResult = nil
            }
        }
    }
    @Published var criteria: [Bool?] = []
    @Published var acceptsResult: Bool?
    @Published var externalCalls: WorkflowStudyExternalCalls = .untrackedOrUnknown
    @Published var importText = ""
    var selected: WorkflowMeasurementStudy? { studies.first { $0.id == selectedID } }
    var trial: WorkflowStudyAssignment? { selected?.manifest.assignments.first { $0.id == trialID } }
    var candidate: WorkflowStudyCandidate? { candidates.first { $0.target.attemptID == candidateID } }
    var canWrite: Bool { loaded && !busy && !reading && pending == nil }
    var availableWorkflows: [WorkflowRecord] {
        let assigned = Set(studies.flatMap { $0.manifest.assignments.map(\.workflowID) })
        return workflows.filter { !assigned.contains($0.id) && $0.state == .draft && $0.execution == nil &&
            $0.attempts.isEmpty && ($0.planning?.calls.isEmpty ?? true) && $0.planning?.approval == nil }
    }
    init(engine: any WorkflowStudyEngine) { self.engine = engine }

    func load() async {
        guard !busy else { return }
        generation = UUID(); candidates = []; candidatesLoaded = false; candidateID = nil; reading = false
        busy = true; loaded = false
        defer { busy = false }
        do {
            let values = try await engine.measurementStudies()
            let snapshot = try await engine.snapshot(observing: false)
            let current = try await engine.measurementStudies()
            try Task.checkCancellation()
            guard values == current, Set(values.map(\.id)).count == values.count,
                  Set(snapshot.workflows.map(\.id)).count == snapshot.workflows.count else { throw WorkflowError.conflict }
            for old in studies {
                guard let next = values.first(where: { $0.id == old.id }), next.manifest == old.manifest,
                      next.revision >= old.revision else { throw WorkflowError.conflict }
            }
            if let pending {
                let saved = values.first { $0.id == pending.studyID }
                if let saved, try pending.isRecorded(in: saved) {
                    status = "원래 요청의 저장을 확인했습니다."; selectedID = saved.id
                } else { status = "원래 요청의 저장 기록이 없습니다. 현재 내용을 확인한 뒤 다시 선택하세요." }
                self.pending = nil
            }
            studies = values; workflows = snapshot.workflows; loaded = true; error = nil
            if selected == nil { selectedID = nil; trialID = nil }
            resetTrialInput()
        } catch {
            self.error = "측정 조회 실패 · 저장소를 다시 연 뒤 조회하세요. 이전 조회만 표시하며 조작은 차단합니다. \(error)"
        }
    }
    func selectStudy(_ id: UUID?) {
        guard !busy, pending == nil else { return }
        generation = UUID(); selectedID = id; trialID = nil; reading = false
        resetTrialInput(); error = nil; status = nil
    }
    func selectTrial(_ id: UUID?) {
        guard !busy, pending == nil else { return }
        generation = UUID(); trialID = id; reading = false; resetTrialInput(); error = nil; status = nil
    }
    private func resetTrialInput() {
        candidates = []; candidatesLoaded = false; candidateID = nil; criteria = Array(repeating: nil, count: trial?.requirements.count ?? 0)
        acceptsResult = nil; externalCalls = .untrackedOrUnknown; importText = ""
    }
    func register(_ manifest: WorkflowStudyManifest) async {
        guard canWrite else { return }
        await save(.init(studyID: manifest.id, expectedRevision: 0, action: .register(manifest)))
    }
    func start(blockID: UUID) async { await submit(.start(blockID: blockID)) }
    func readImportFile(_ url: URL) {
        guard canWrite else { return }
        do {
            let info = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
            guard info.isRegularFile == true, let size = info.fileSize, size > 0, size <= 524_288 else { throw WorkflowError.invalidValue }
            let handle = try FileHandle(forReadingFrom: url); defer { try? handle.close() }
            let bytes = try handle.read(upToCount: 524_289) ?? Data()
            _ = try WorkflowManualUsageEnvelope.decode(bytes)
            guard let text = String(data: bytes, encoding: .utf8) else { throw WorkflowError.invalidValue }
            importText = text; error = nil
        } catch { importText = ""; self.error = "계측 파일 읽기 실패 · 512KiB 이내의 로컬 계측 JSON이 필요합니다. \(error)" }
    }
    func markInputAsManual() {
        guard canWrite else { return }
        do {
            let value = try WorkflowManualUsageEnvelope.decode(Data(importText.utf8))
            let manual = try value.forManualEntry()
            importText = String(decoding: try manual.encoded(), as: UTF8.self); error = nil
        } catch { self.error = "먼저 원래 호출 계측을 불러오세요. \(error)" }
    }
    func importUsage() async {
        guard canWrite, let trial else { return }
        do {
            let bytes = Data(importText.utf8), value = try WorkflowManualUsageEnvelope.decode(bytes)
            guard value.studyID == selectedID, value.trialID == trial.id, value.workflowID == trial.workflowID,
                  value.projectID == trial.projectID else { throw WorkflowError.invalidReference }
            await submit(.importUsage(trialID: trial.id, bytes: bytes))
        } catch { self.error = "계측 입력을 확인하세요. canonical JSON·512KiB 이내·현재 수동 배정의 전체 호출이 필요합니다. \(error)" }
    }
    func readOriginalUsage() async {
        guard canWrite, let study = selected, let trial else { return }
        let request = generation; reading = true; importText = ""; error = nil
        defer { if request == generation { reading = false } }
        do {
            let value = try await engine.manualMeasurementEnvelope(studyID: study.id, trialID: trial.id)
            try Task.checkCancellation(); guard request == generation else { return }
            guard value.studyID == study.id, value.trialID == trial.id, value.workflowID == trial.workflowID,
                  value.projectID == trial.projectID else { throw WorkflowError.invalidReference }
            importText = String(decoding: try value.encoded(), as: UTF8.self)
        } catch { if request == generation { self.error = "원래 계측 조회 실패 · 입력하지 않았습니다. \(error)" } }
    }
    func readCandidates() async {
        guard canWrite, let study = selected, let trial else { return }
        let request = generation; reading = true; candidates = []; candidatesLoaded = false; candidateID = nil; error = nil
        defer { if request == generation { reading = false } }
        do {
            let values = try await engine.measurementCandidates(studyID: study.id, trialID: trial.id)
            guard Set(values.map(\.target.attemptID)).count == values.count else { throw WorkflowError.invalidReference }
            for value in values {
                guard value.target.candidate.workflowID == trial.workflowID, value.target.candidate.projectID == trial.projectID,
                      value.target.candidate.baseOID == trial.baseOID, value.validations.count == trial.checks.count,
                      Set(value.validations.map(\.validationID)) == Set(trial.checks.map(\.validationID)),
                      value.validations.allSatisfy({ result in result.artifact == value.target &&
                        trial.checks.contains { $0.validationID == result.validationID && $0.commandDigest == result.commandDigest } })
                else { throw WorkflowError.invalidReference }
            }
            try Task.checkCancellation(); guard request == generation else { return }
            candidates = values; candidatesLoaded = true
        } catch { if request == generation { self.error = "후보·검증 조회 실패 · 평가를 저장하지 않았습니다. \(error)" } }
    }
    func assess() async {
        guard let trial, let candidate, criteria.count == trial.requirements.count,
              criteria.allSatisfy({ $0 != nil }), let acceptsResult else { return }
        await submit(.assess(trialID: trial.id, target: candidate.target,
            criteria: criteria.compactMap { $0 }, acceptsResult: acceptsResult))
    }
    func evaluate() async {
        guard let trial, let candidate, let saved = selected?.recordedAssessment(for: trial.id),
              saved.target == candidate.target else { return }
        await submit(.evaluate(trialID: trial.id, resultIDs: candidate.validations.map(\.id)))
    }
    func settle() async {
        guard let trial, externalCalls == .registeredOnly else { return }
        await submit(.settle(trialID: trial.id, externalCalls: externalCalls))
    }
    private func submit(_ action: WorkflowStudyCommand.Action) async {
        guard canWrite, let selected else { return }
        await save(.init(studyID: selected.id, expectedRevision: selected.revision, action: action))
    }
    private func save(_ command: WorkflowStudyCommand) async {
        busy = true; pending = command; error = nil; status = nil
        defer { busy = false }
        do {
            let value = try await engine.performMeasurementCommand(command)
            try Task.checkCancellation()
            guard try command.isRecorded(in: value) else { throw WorkflowError.invalidReference }
            if let previous = studies.first(where: { $0.id == value.id }) {
                guard previous.manifest == value.manifest, value.revision >= previous.revision else { throw WorkflowError.conflict }
            }
            studies.removeAll { $0.id == value.id }; studies.append(value); selectedID = value.id
            pending = nil; loaded = true; status = "요청한 측정 기록을 저장했습니다. 정산·coverage의 현재성은 비교 화면에서 다시 확인하세요."
        } catch {
            loaded = false
            self.error = "저장 확인 필요 · 재조회로 원래 요청을 확인하기 전에는 새 요청을 보내지 않습니다. \(error)"
        }
    }
}
