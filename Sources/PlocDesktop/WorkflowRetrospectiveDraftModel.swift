import Foundation
import PlocCore
import PlocRuntime
import SwiftUI

protocol WorkflowRetrospectiveDraftEngine: Sendable {
    func retrospectiveCalls() async throws -> [WorkflowRetrospectiveCall]
    func retrospectiveProjectIDs() async throws -> Set<UUID>
    func generateRetrospective(_ request: WorkflowRetrospectiveDraftRequest) async throws -> WorkflowRetrospectiveCall
    func refreshRetrospective(_ id: UUID) async throws -> WorkflowRetrospectiveCall
}
extension WorkflowWorkspace: WorkflowRetrospectiveDraftEngine {}

@MainActor final class WorkflowRetrospectiveDraftModel: ObservableObject {
    let record: WorkflowRetrospectiveRecord
    private let engine: any WorkflowRetrospectiveDraftEngine
    let archive: WorkflowArchiveModel?
    @Published private(set) var calls: [WorkflowRetrospectiveCall] = []
    @Published private(set) var loaded = false
    @Published private(set) var supported = false
    @Published private(set) var busy = false
    @Published private(set) var pending: WorkflowRetrospectiveDraftRequest?
    @Published private(set) var error: String?
    @Published private(set) var selectsEvidence = false
    @Published private(set) var selectedEvidenceIDs: Set<String> = []
    @Published private(set) var inputByteCount: Int?
    @Published private(set) var inputIssue: String?
    var latest: WorkflowRetrospectiveCall? { calls.last }
    var canEditSelection: Bool { loaded && supported && !busy && pending == nil && (latest == nil || latest?.resolution?.outcome == .failed) }
    var canGenerate: Bool { canEditSelection && inputByteCount != nil }
    init(engine: any WorkflowRetrospectiveDraftEngine, record: WorkflowRetrospectiveRecord) {
        self.engine = engine; self.record = record
        archive = (engine as? any WorkflowArchiveEngine).map { WorkflowArchiveModel(engine: $0, record: record) }
        updateInputPreview()
    }
    func setSelectsEvidence(_ value: Bool) {
        guard canEditSelection else { return }
        selectsEvidence = value; selectedEvidenceIDs = []; updateInputPreview()
    }
    func setEvidence(_ id: String, selected: Bool) {
        guard canEditSelection, selectsEvidence, record.evidence.contains(where: { $0.id == id }) else { return }
        if selected { selectedEvidenceIDs.insert(id) } else { selectedEvidenceIDs.remove(id) }
        updateInputPreview()
    }
    private func request() throws -> WorkflowRetrospectiveDraftRequest {
        try .init(record: record, retryOf: latest?.id, selectedEvidenceIDs: selectsEvidence ? selectedEvidenceIDs.sorted() : nil)
    }
    private func updateInputPreview() {
        do {
            let inputRequest: WorkflowRetrospectiveDraftRequest
            if let latest, latest.resolution?.outcome != .failed { inputRequest = latest.request }
            else { inputRequest = try request() }
            let call = WorkflowRetrospectiveCall(request: inputRequest, workflowID: record.capture.workflowID,
                projectID: record.projectID, startedAt: Date())
            inputByteCount = try call.context(record: record).validatedPrompt().utf8.count
            inputIssue = nil
        } catch {
            inputByteCount = nil
            inputIssue = selectsEvidence && selectedEvidenceIDs.isEmpty ? "전달할 근거를 직접 선택하세요. 자동으로 선택하지 않습니다." :
                "입력을 구성할 수 없습니다(32KiB 한도 또는 근거 검증 실패). 원기록을 보존한 채 전달할 근거를 직접 선택하세요. \(error)"
        }
    }
    func evidence(_ id: String) -> WorkflowRetrospectiveEvidence? { record.evidence.first { $0.id == id } }
    func load() async {
        guard !busy else { return }
        busy = true; defer { busy = false }
        do {
            let all = try await engine.retrospectiveCalls(), projects = try await engine.retrospectiveProjectIDs()
            try Task.checkCancellation()
            let values = all.filter { $0.request.recordID == record.id }
            try validate(values)
            if let pending, let saved = all.first(where: { $0.id == pending.id }) {
                try saved.validate(record: record)
                guard saved.request == pending else { throw WorkflowError.invalidReference }
            }
            calls = sorted(values); supported = projects.contains(record.projectID); loaded = true; pending = nil; error = nil
            if let latest {
                selectsEvidence = latest.request.selectedEvidenceIDs != nil
                selectedEvidenceIDs = Set(latest.request.selectedEvidenceIDs ?? [])
            }
            updateInputPreview()
            await archive?.load()
        } catch is CancellationError { }
        catch { loaded = false; self.error = "회고 호출 조회 실패 · 마지막 조회 기록을 표시합니다. \(error)" }
    }
    func generate() async {
        guard canGenerate else { return }
        let request: WorkflowRetrospectiveDraftRequest
        do {
            request = try self.request()
            _ = try WorkflowRetrospectiveCall(request: request, workflowID: record.capture.workflowID,
                projectID: record.projectID, startedAt: Date()).context(record: record)
        } catch {
            updateInputPreview()
            return
        }
        busy = true; defer { busy = false }
        do {
            pending = request; error = nil
            let call = try await engine.generateRetrospective(request)
            try Task.checkCancellation(); try call.validate(record: record)
            guard call.request == request else { throw WorkflowError.invalidReference }
            try accept(call); pending = nil
            await archive?.load()
        } catch {
            loaded = false
            self.error = "회고 호출 확인 필요 · 다시 조회해 원래 요청의 저장 여부를 확인하세요. \(error)"
        }
    }
    func refresh() async {
        guard loaded, !busy, pending == nil, let latest, latest.resolution == nil else { return }
        busy = true; defer { busy = false }
        do {
            let call = try await engine.refreshRetrospective(latest.id)
            try Task.checkCancellation(); try call.validate(record: record)
            guard call.id == latest.id else { throw WorkflowError.invalidReference }
            try accept(call); error = nil
            await archive?.load()
        } catch { loaded = false; self.error = "원래 회고 호출 확인 실패 · 새 호출은 시작하지 않았습니다. \(error)" }
    }
    private func accept(_ call: WorkflowRetrospectiveCall) throws {
        var next = calls.filter { $0.id != call.id }; next.append(call)
        try validate(next); calls = sorted(next)
        updateInputPreview()
    }
    private func validate(_ values: [WorkflowRetrospectiveCall]) throws {
        guard Set(values.map(\.id)).count == values.count else { throw WorkflowError.invalidReference }
        for value in values { try value.validate(record: record) }
        for prior in calls {
            guard var next = values.first(where: { $0.id == prior.id }) else { throw WorkflowError.conflict }
            if prior.resolution == nil { next.resolution = nil }
            guard prior == next else { throw WorkflowError.conflict }
        }
        let ordered = sorted(values)
        for (index, value) in ordered.enumerated() {
            guard index == 0 ? value.request.retryOf == nil :
                value.request.retryOf == ordered[index - 1].id && ordered[index - 1].resolution?.outcome == .failed else { throw WorkflowError.invalidReference }
        }
    }
    private func sorted(_ values: [WorkflowRetrospectiveCall]) -> [WorkflowRetrospectiveCall] {
        values.sorted { $0.startedAt == $1.startedAt ? $0.id.uuidString < $1.id.uuidString : $0.startedAt < $1.startedAt }
    }
}
