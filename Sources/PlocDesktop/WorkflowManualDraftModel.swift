import Foundation
import PlocCore
import PlocRuntime
import SwiftUI

protocol WorkflowManualDraftEngine: Sendable {
    func planningProjects() async throws -> [WorkflowPlanningProject]
    func snapshot(observing: Bool) async throws -> WorkflowWorkspaceSnapshot
    func createManualMeasurementDraft(_ request: WorkflowManualDraftRequest) async throws -> WorkflowRecord
    func manualMeasurementDraft(_ request: WorkflowManualDraftRequest) async throws -> WorkflowRecord?
}
extension WorkflowWorkspace: WorkflowManualDraftEngine {}

@MainActor final class WorkflowManualDraftModel: ObservableObject {
    private let engine: any WorkflowManualDraftEngine
    @Published private(set) var loaded = false
    @Published private(set) var busy = false
    @Published private(set) var projects: [WorkflowPlanningProject] = []
    @Published private(set) var records: [WorkflowRecord] = []
    @Published private(set) var pending: WorkflowManualDraftRequest?
    @Published private(set) var saved: WorkflowRecord?
    @Published private(set) var error: String?
    @Published private(set) var status: String?
    var canSave: Bool { loaded && !busy && pending == nil && saved == nil }
    init(engine: any WorkflowManualDraftEngine) { self.engine = engine }
    func load() async {
        guard !busy else { return }
        busy = true; loaded = false; error = nil
        defer { busy = false }
        do {
            let projects = try await engine.planningProjects()
            let snapshot = try await engine.snapshot(observing: false)
            guard Set(projects.map(\.id)).count == projects.count,
                  Set(snapshot.workflows.map(\.id)).count == snapshot.workflows.count else { throw WorkflowError.conflict }
            var confirmed: WorkflowRecord?
            if let pending {
                confirmed = try await engine.manualMeasurementDraft(pending)
                guard confirmed == snapshot.workflows.first(where: { $0.id == pending.workflowID }),
                      confirmed == nil || confirmed == pending.record() else { throw WorkflowError.conflict }
            }
            try Task.checkCancellation()
            if pending != nil {
                saved = confirmed; pending = nil
                status = confirmed == nil ? "원래 초안의 저장 기록이 없습니다. 내용을 확인한 뒤 명시적으로 다시 저장하세요." : "원래 ID·계획의 초안 저장을 확인했습니다."
            }
            self.projects = projects.filter { $0.project.isSynthetic }
            records = snapshot.workflows.filter { $0.planning == nil && !$0.plans.isEmpty }
            loaded = true
        } catch {
            self.error = "초안 조회 실패 · 이전 자료만 표시합니다. 저장소를 다시 연 뒤 원래 ID·계획을 확인하세요. \(error)"
        }
    }
    func save(_ request: WorkflowManualDraftRequest) async {
        guard canSave else { return }
        busy = true; pending = request; error = nil; status = nil
        defer { busy = false }
        do {
            let value = try await engine.createManualMeasurementDraft(request)
            try Task.checkCancellation()
            guard value == request.record() else { throw WorkflowError.conflict }
            saved = value; pending = nil
            records.removeAll { $0.id == value.id }; records.append(value)
            status = "사람 지정 초안을 저장했습니다. 비교 측정 등록에서 이 작업을 수동 A에 배정하세요."
        } catch {
            self.error = "초안 저장 확인 필요 · 재전송하지 않습니다. 다시 조회하여 원래 ID·계획의 저장 여부를 확인하세요. \(error)"
        }
    }
}
