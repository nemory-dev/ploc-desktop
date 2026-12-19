import Foundation
import PlocCore
import PlocRuntime
import SwiftUI

protocol WorkflowStudyReferenceEngine: Sendable {
    func measurementRegistrationReference(_ workflowID: UUID, expectedRevision: UInt64) async throws -> WorkflowStudyRegistrationReference
}
extension WorkflowWorkspace: WorkflowStudyReferenceEngine {}

@MainActor final class WorkflowStudyReferenceModel: ObservableObject {
    private let engine: any WorkflowStudyReferenceEngine
    private var generation = UUID()
    @Published private(set) var reading = false
    @Published private(set) var reference: WorkflowStudyRegistrationReference?
    @Published private(set) var error: String?
    init(engine: any WorkflowStudyReferenceEngine) { self.engine = engine }
    func clear() { generation = UUID(); reference = nil; error = nil; reading = false }
    func load(_ record: WorkflowRecord) async {
        clear()
        let request = generation; reading = true
        defer { if request == generation { reading = false } }
        do {
            let value = try await engine.measurementRegistrationReference(record.id, expectedRevision: record.revision)
            try Task.checkCancellation(); guard request == generation else { return }
            guard value.workflowID == record.id, value.project.id == record.projectID, value.revision == record.revision
            else { throw WorkflowError.invalidReference }
            reference = value
        } catch {
            if request == generation { self.error = "원래 기준 조회 실패 · 이전 값을 사용하지 않습니다. 다시 조회하세요. \(error)" }
        }
    }
}
