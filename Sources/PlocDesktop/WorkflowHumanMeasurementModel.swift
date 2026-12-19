import Foundation
import PlocCore
import PlocRuntime
import SwiftUI

protocol WorkflowHumanMeasurementEngine: Sendable {
    func humanMeasurement(_ workflowID: UUID) async throws -> WorkflowHumanSnapshot
    func recordHumanMeasurement(_ command: WorkflowHumanCommand) async throws -> WorkflowHumanSnapshot
}
extension WorkflowWorkspace: WorkflowHumanMeasurementEngine {}

@MainActor final class WorkflowHumanMeasurementModel: ObservableObject {
    let workflowID: UUID
    private let engine: any WorkflowHumanMeasurementEngine
    @Published private(set) var snapshot: WorkflowHumanSnapshot?
    @Published private(set) var projection: WorkflowHumanProjection?
    @Published private(set) var error: String?
    @Published private(set) var busy = false
    @Published private(set) var pending: WorkflowHumanCommand?
    @Published private(set) var status: String?
    init(workflowID: UUID, engine: any WorkflowHumanMeasurementEngine) { self.workflowID = workflowID; self.engine = engine }
    func load() async {
        guard !busy else { return }
        busy = true; defer { busy = false }
        do {
            let value = try await engine.humanMeasurement(workflowID)
            try Task.checkCancellation()
            let next = try checked(value)
            if let pending {
                if let saved = value.ledger.entries.first(where: { $0.command.id == pending.id }) {
                    guard saved.command == pending else { throw WorkflowError.conflict }
                    status = "원래 요청의 저장을 확인했습니다."
                } else { status = "원래 요청의 저장 기록이 없습니다. 내용을 확인한 뒤 다시 저장하세요." }
                self.pending = nil
            }
            snapshot = value; projection = next; error = nil
        } catch is CancellationError { }
        catch {
            snapshot = nil; projection = nil
            self.error = "사람 시간·설문을 조회하지 못했습니다. 저장소를 다시 연 뒤 조회하세요. \(error)"
        }
    }
    func submit(_ action: WorkflowHumanAction, commonBlock: WorkflowHumanCommonBlock? = nil) async {
        guard !busy, pending == nil, let snapshot else { return }
        busy = true; defer { busy = false }
        let command = WorkflowHumanCommand(workflowID: workflowID, expectedRevision: snapshot.ledger.revision,
            action: action, commonBlock: commonBlock)
        pending = command; error = nil; status = nil
        do {
            let value = try await engine.recordHumanMeasurement(command)
            try Task.checkCancellation()
            let next = try checked(value)
            guard value.ledger.entries.contains(where: { $0.command == command }) else { throw WorkflowError.invalidReference }
            self.snapshot = value; projection = next; pending = nil
            status = "사람 시간·설문 기록을 저장했습니다."
        } catch {
            self.snapshot = nil; projection = nil
            self.error = "저장 확인 필요 · 다시 조회하면 원래 요청의 저장 여부만 확인합니다. \(error)"
        }
    }
    private func checked(_ value: WorkflowHumanSnapshot) throws -> WorkflowHumanProjection {
        guard value.workflowID == workflowID, value.sampledAt.utc.timeIntervalSince1970.isFinite,
              value.sampledAt.monotonicSeconds.isFinite, value.sampledAt.monotonicSeconds >= 0
        else { throw WorkflowError.invalidReference }
        if let snapshot {
            guard value.ledger.entries.starts(with: snapshot.ledger.entries) else { throw WorkflowError.conflict }
        }
        return try value.ledger.projection()
    }
}
