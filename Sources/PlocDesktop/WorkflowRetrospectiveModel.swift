import Foundation
import PlocCore
import PlocRuntime
import SwiftUI

protocol WorkflowRetrospectiveEngine: Sendable {
    func retrospectives() async throws -> [WorkflowRetrospectiveRecord]
    func captureRetrospective(_ capture: WorkflowRetrospectiveCapture) async throws -> WorkflowRetrospectiveRecord
}
extension WorkflowWorkspace: WorkflowRetrospectiveEngine {}

@MainActor final class WorkflowRetrospectiveModel: ObservableObject {
    private let engine: any WorkflowRetrospectiveEngine
    private var pendingWorkflow: WorkflowRecord?
    @Published private(set) var records: [WorkflowRetrospectiveRecord] = []
    @Published private(set) var busy = false
    @Published private(set) var loaded = false
    @Published private(set) var pending: WorkflowRetrospectiveCapture?
    @Published private(set) var error: String?
    @Published private(set) var status: String?
    @Published var selectedID: UUID?
    @Published var query = ""
    @Published var onlyIssues = false
    @Published var stateFilter: WorkflowState?
    @Published var since: Date?
    var selected: WorkflowRetrospectiveRecord? { records.first { $0.id == selectedID } }
    var filtered: [WorkflowRetrospectiveRecord] {
        records.filter {
            (!onlyIssues || !$0.issues.isEmpty) && (query.isEmpty || $0.goal.localizedCaseInsensitiveContains(query)) &&
            (stateFilter == nil || $0.workflowState == stateFilter) && (since == nil || $0.capturedAt >= since!)
        }
    }
    init(engine: any WorkflowRetrospectiveEngine) { self.engine = engine }
    func load() async {
        guard !busy else { return }
        busy = true; defer { busy = false }
        do {
            let values = try await engine.retrospectives()
            try Task.checkCancellation(); try validate(values)
            if let pending {
                if let saved = values.first(where: { $0.id == pending.id }) {
                    guard let workflow = pendingWorkflow else { throw WorkflowError.conflict }
                    try validate(saved, request: pending, workflow: workflow)
                    selectedID = saved.id; status = "원래 요청의 저장을 확인했습니다."
                } else { status = "원래 요청의 저장 기록이 없습니다. 작업을 새로 조회한 뒤 다시 수집할 수 있습니다." }
                self.pending = nil
                pendingWorkflow = nil
            }
            records = sorted(values); loaded = true; error = nil
        } catch is CancellationError { }
        catch {
            loaded = false
            self.error = "회고 근거 조회 실패 · 표시 중인 기록은 마지막 조회 시점입니다. 저장소를 다시 연 뒤 조회하세요. \(error)"
        }
    }
    func capture(_ workflow: WorkflowRecord) async {
        guard loaded, !busy, pending == nil else { return }
        busy = true; defer { busy = false }
        let request = WorkflowRetrospectiveCapture(workflowID: workflow.id, expectedRevision: workflow.revision)
        pending = request; pendingWorkflow = workflow; error = nil; status = nil
        do {
            let saved = try await engine.captureRetrospective(request)
            try Task.checkCancellation(); try saved.validate()
            try validate(saved, request: request, workflow: workflow)
            var next = records
            if let prior = next.first(where: { $0.id == saved.id }) {
                guard prior == saved else { throw WorkflowError.conflict }
            } else { next.append(saved) }
            try validate(next)
            records = sorted(next); selectedID = saved.id; pending = nil; pendingWorkflow = nil
            status = "현재 관측한 근거를 저장했습니다. 회고 초안은 아직 생성하지 않았습니다."
        } catch {
            loaded = false
            self.error = "저장 확인 필요 · 다시 조회하면 원래 요청의 저장 여부만 확인합니다. \(error)"
        }
    }
    private func validate(_ saved: WorkflowRetrospectiveRecord, request: WorkflowRetrospectiveCapture, workflow: WorkflowRecord) throws {
        guard saved.capture == request, saved.projectID == workflow.projectID, saved.goal == workflow.goal,
              saved.workflowState == workflow.state else { throw WorkflowError.invalidReference }
    }
    private func validate(_ values: [WorkflowRetrospectiveRecord]) throws {
        guard Set(values.map(\.id)).count == values.count else { throw WorkflowError.invalidReference }
        for value in values { try value.validate() }
        guard records.allSatisfy({ prior in values.contains(prior) }) else { throw WorkflowError.conflict }
    }
    private func sorted(_ values: [WorkflowRetrospectiveRecord]) -> [WorkflowRetrospectiveRecord] {
        values.sorted { $0.capturedAt == $1.capturedAt ? $0.id.uuidString < $1.id.uuidString : $0.capturedAt > $1.capturedAt }
    }
}
