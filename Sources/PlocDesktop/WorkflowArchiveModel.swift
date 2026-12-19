import Foundation
import PlocCore
import PlocRuntime
import SwiftUI

protocol WorkflowArchiveEngine: Sendable {
    func archives() async throws -> [WorkflowArchiveRecord]
    func archivePreview(_ recordID: UUID) async throws -> WorkflowArchivePreview
    func archive(_ shown: WorkflowArchivePreview, requestID: UUID) async throws -> WorkflowArchiveRecord
}
extension WorkflowWorkspace: WorkflowArchiveEngine {}

@MainActor final class WorkflowArchiveModel: ObservableObject {
    let record: WorkflowRetrospectiveRecord
    private let engine: any WorkflowArchiveEngine
    private var reloadRequested = false
    @Published private(set) var preview: WorkflowArchivePreview?
    @Published private(set) var saved: WorkflowArchiveRecord?
    @Published private(set) var pending: UUID?
    @Published private(set) var busy = false
    @Published private(set) var error: String?
    init(engine: any WorkflowArchiveEngine, record: WorkflowRetrospectiveRecord) { self.engine = engine; self.record = record }
    func load() async {
        guard !busy else { reloadRequested = true; return }
        busy = true; defer { busy = false }
        repeat {
            reloadRequested = false
            do {
                let values = try await engine.archives()
                try Task.checkCancellation()
                guard Set(values.map(\.workflowID)).count == values.count,
                      Set(values.map(\.id)).count == values.count,
                      values.allSatisfy({ $0.archivedAt.timeIntervalSince1970.isFinite }) else { throw WorkflowError.invalidReference }
                if let pending, let response = values.first(where: { $0.id == pending }), response.preview != preview {
                    throw WorkflowError.invalidReference
                }
                let value = values.first { $0.workflowID == record.capture.workflowID }
                if let prior = saved, prior != value { throw WorkflowError.conflict }
                if let value {
                    guard value.preview.workflow.projectID == record.projectID else { throw WorkflowError.invalidReference }
                    if pending != nil, value.preview != preview { throw WorkflowError.conflict }
                }
                saved = value; pending = nil; preview = nil; error = nil
            } catch is CancellationError { }
            catch { self.error = "보관 기록 조회 실패 · 저장소를 다시 열고 조회하세요. \(error)" }
        } while reloadRequested && !Task.isCancelled
    }
    func inspect() async {
        guard !busy, pending == nil, saved == nil else { return }
        busy = true
        preview = nil
        do {
            let value = try await engine.archivePreview(record.id)
            try Task.checkCancellation()
            guard value.recordID == record.id, value.workflow.id == record.capture.workflowID,
                  value.workflow.projectID == record.projectID, try value.recordDigest == record.digest else { throw WorkflowError.invalidReference }
            preview = value; error = nil
        } catch { self.error = "보관 조건 미충족 · 완료 결과·최신 근거의 회고 초안·모든 자식 종료를 확인해야 합니다. \(error)" }
        busy = false
        if reloadRequested { await load() }
    }
    func archive() async {
        guard !busy, pending == nil, saved == nil, let preview else { return }
        busy = true
        let id = UUID(); pending = id
        do {
            let value = try await engine.archive(preview, requestID: id)
            try Task.checkCancellation()
            guard value.preview == preview, value.archivedAt.timeIntervalSince1970.isFinite else { throw WorkflowError.invalidReference }
            saved = value; pending = nil; self.preview = nil; error = nil
        } catch { self.error = "보관 저장 확인 필요 · 다시 조회해 원래 저장 결과를 확인하세요. \(error)" }
        busy = false
        if reloadRequested { await load() }
    }
}
