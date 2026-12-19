import Foundation
import PlocCore
import PlocRuntime
import SwiftUI

protocol WorkflowImprovementEngine: Sendable {
    func improvementProjectIDs() async throws -> Set<UUID>
    func improvementHistory(_ projectID: UUID) async throws -> WorkflowImprovementHistory
    func recordImprovement(_ command: WorkflowImprovementCommand) async throws -> WorkflowImprovementEntry
}
extension WorkflowWorkspace: WorkflowImprovementEngine {}

@MainActor final class WorkflowImprovementModel: ObservableObject {
    private let engine: any WorkflowImprovementEngine
    let record: WorkflowRetrospectiveRecord
    @Published private(set) var history: WorkflowImprovementHistory?
    @Published private(set) var busy = false
    @Published private(set) var loaded = false
    @Published private(set) var supported = false
    @Published private(set) var pending: WorkflowImprovementCommand?
    @Published private(set) var error: String?
    @Published private(set) var status: String?
    @Published private(set) var selectedID: UUID?
    @Published var evidenceID: String?
    @Published var text = ""
    @Published var reason = ""
    @Published var confirmed = false
    var proposals: [WorkflowImprovementProposal] { history?.proposals.filter { $0.recordID == record.id } ?? [] }
    var selected: WorkflowImprovementProposal? { proposals.first { $0.id == selectedID } }
    var canDecide: Bool {
        guard loaded, supported, !busy, pending == nil, let selected else { return false }
        return history?.dispositions[selected.id] != .applied && history?.dispositions[selected.id] != .excluded
    }
    var canPropose: Bool {
        loaded && supported && !busy && pending == nil && (try? proposal()) != nil
    }
    var diff: String {
        guard let selected else { return "" }
        let existing = history?.applied.map(\.text) ?? []
        let lines = existing.flatMap { $0.components(separatedBy: "\n").map { "  " + $0 } }
        return (lines + selected.text.components(separatedBy: "\n").map { "+ " + $0 }).joined(separator: "\n")
    }
    init(engine: any WorkflowImprovementEngine, record: WorkflowRetrospectiveRecord) { self.engine = engine; self.record = record }
    func select(_ id: UUID) { selectedID = id; confirmed = false }
    func load() async {
        guard !busy else { return }
        busy = true; defer { busy = false }
        do {
            let next = try await engine.improvementHistory(record.projectID)
            let projects = try await engine.improvementProjectIDs()
            try Task.checkCancellation(); try validate(next)
            if let pending {
                if let entry = next.entries.first(where: { $0.id == pending.id }) {
                    guard entry.command == pending else { throw WorkflowError.conflict }
                    status = "원래 요청의 저장을 확인했습니다."
                    if case .propose(let proposal) = pending.action {
                        selectedID = proposal.id; text = ""; reason = ""
                    }
                } else { status = "원래 요청의 저장 기록이 없습니다. 최신 diff를 확인한 뒤 다시 선택하세요." }
                self.pending = nil
            }
            history = next; supported = projects.contains(record.projectID); loaded = true; error = nil; confirmed = false
        } catch {
            loaded = false
            self.error = "개선 이력 조회 실패 · 저장소를 다시 연 뒤 조회하세요. 마지막 조회 기록을 표시합니다. \(error)"
        }
    }
    func propose() async {
        guard canPropose, let history else { return }
        do {
            let value = try proposal()
            await save(.init(projectID: record.projectID, expectedRevision: history.revision, action: .propose(value)))
            if loaded { select(value.id); text = ""; reason = "" }
        } catch { self.error = "개선안을 확인하세요. \(error)" }
    }
    func decide(_ disposition: WorkflowImprovementDisposition) async {
        guard canDecide, let history, let selected, disposition != .applied || confirmed,
              history.dispositions[selected.id] != disposition else { return }
        await save(.init(projectID: record.projectID, expectedRevision: history.revision, action: .decide(selected.id, disposition)))
    }
    private func proposal() throws -> WorkflowImprovementProposal {
        guard let evidenceID else { throw WorkflowError.invalidReference }
        return try .init(record: record, evidenceID: evidenceID, text: text, reason: reason)
    }
    private func save(_ command: WorkflowImprovementCommand) async {
        busy = true; pending = command; error = nil; status = nil
        defer { busy = false; confirmed = false }
        do {
            let entry = try await engine.recordImprovement(command)
            try Task.checkCancellation()
            guard entry.command == command, var next = history else { throw WorkflowError.invalidReference }
            try next.append(entry); try validate(next)
            history = next; pending = nil; loaded = true
            status = "판단을 저장했습니다. 적용한 추가 절차는 이후 새 작업부터 사용합니다."
        } catch {
            loaded = false
            self.error = "저장 확인 필요 · 다시 조회하여 원래 요청의 저장 여부를 확인하세요. \(error)"
        }
    }
    private func validate(_ next: WorkflowImprovementHistory) throws {
        guard next.projectID == record.projectID, next.entries.starts(with: history?.entries ?? []) else { throw WorkflowError.invalidReference }
        let reconstructed = try WorkflowImprovementHistory(projectID: next.projectID, entries: next.entries)
        guard reconstructed == next else { throw WorkflowError.invalidValue }
        for value in next.proposals where value.recordID == record.id { try value.validate(record: record) }
    }
}
