import Foundation
import PlocCore
import PlocRuntime
import SwiftUI

protocol WorkflowMetricsEngine: Sendable {
    func snapshot(observing: Bool) async throws -> WorkflowWorkspaceSnapshot
    func measurementUsage(_ workflowID: UUID) async throws -> WorkflowUsageSummary
    func humanMeasurement(_ workflowID: UUID) async throws -> WorkflowHumanSnapshot
    func measurementStudies() async throws -> [WorkflowMeasurementStudy]
    func measurementDataset(studyID: UUID) async throws -> WorkflowMeasurementDataset
    func measurementConfigurationAudits(studyID: UUID) async throws -> [WorkflowStudyConfigurationAudit]
}
extension WorkflowWorkspace: WorkflowMetricsEngine {}

struct WorkflowMetricsUsageRow: Identifiable {
    let workflow: WorkflowRecord
    let lastActivity: Date?
    let workMinutes: Double?
    let setupMinutes: Double?
    let survey: WorkflowHumanSurvey
    let usage: [WorkflowMetricUsage]?
    let issues: [String]
    var id: UUID { workflow.id }
}

@MainActor final class WorkflowMetricsModel: ObservableObject {
    private let engine: any WorkflowMetricsEngine
    private var generation = UUID()
    @Published private(set) var usageLoaded = false
    @Published private(set) var studiesLoaded = false
    @Published private(set) var loadingUsage = false
    @Published private(set) var loadingStudies = false
    @Published private(set) var loadingComparison = false
    @Published private(set) var exporting = false
    @Published private(set) var rows: [WorkflowMetricsUsageRow] = []
    @Published private(set) var studies: [WorkflowMeasurementStudy] = []
    @Published private(set) var selectedID: UUID?
    @Published private(set) var dataset: WorkflowMeasurementDataset?
    @Published private(set) var comparison: WorkflowMetricComparison?
    @Published private(set) var audits: [WorkflowStudyConfigurationAudit] = []
    @Published private(set) var sampledAt: Date?
    @Published private(set) var exportedURL: URL?
    @Published private(set) var error: String?
    @Published private(set) var usageError: String?
    @Published private(set) var studiesError: String?
    @Published var projectID: UUID?
    @Published var since: Date?
    @Published var until: Date?
    @Published var includesUndated = true
    var selectedStudy: WorkflowMeasurementStudy? { studies.first { $0.id == selectedID } }
    var canExport: Bool { comparison != nil && dataset != nil && selectedStudy != nil && !loadingComparison && !loadingStudies && !exporting }
    var filteredRows: [WorkflowMetricsUsageRow] {
        if let since, let until, since > until { return [] }
        return rows.filter { row in
            guard projectID == nil || row.workflow.projectID == projectID else { return false }
            if since == nil && until == nil { return true }
            guard let date = row.lastActivity else { return includesUndated }
            return (since.map { date >= $0 } ?? true) && (until.map { date <= $0 } ?? true)
        }
    }
    init(engine: any WorkflowMetricsEngine) { self.engine = engine }

    func loadUsage() async {
        guard !loadingUsage else { return }
        loadingUsage = true; usageLoaded = false; usageError = nil
        defer { loadingUsage = false }
        do {
            let snapshot = try await engine.snapshot(observing: false)
            guard Set(snapshot.workflows.map(\.id)).count == snapshot.workflows.count else { throw WorkflowError.invalidReference }
            var next: [WorkflowMetricsUsageRow] = []
            var humanSnapshots: [(UUID, WorkflowHumanLedger)] = []
            for workflow in snapshot.workflows {
                try Task.checkCancellation()
                var issues = snapshot.issues.filter { $0.workflowID == workflow.id }.map { "\($0.operation): \($0.message)" }
                var human: WorkflowHumanProjection?, ledger: WorkflowHumanLedger?, usage: [WorkflowMetricUsage]?
                var dates = workflow.execution.map { [$0.startedAt] } ?? []
                do {
                    let value = try await engine.humanMeasurement(workflow.id)
                    guard value.workflowID == workflow.id else { throw WorkflowError.invalidReference }
                    ledger = value.ledger; human = try value.ledger.projection()
                    dates += value.ledger.entries.filter { $0.command.workflowID == workflow.id }.map { $0.timestamp.utc }
                } catch is CancellationError { throw CancellationError() }
                catch { issues.append("사람 기록 조회 실패: \(error)") }
                do {
                    let value = try await engine.measurementUsage(workflow.id)
                    guard value.workflowID == workflow.id, value.projectID == workflow.projectID,
                          value.workflowRevision == workflow.revision else { throw WorkflowError.conflict }
                    usage = try WorkflowMeasurementProjection.observation(summary: value, trialID: workflow.id).usage
                    let records = value.attempts.compactMap { $0.report?.record } + value.planningCalls.compactMap { $0.report?.record } +
                        value.retrospectiveCalls.compactMap { $0.report?.record }
                    dates += records.map { $0.attribution.dispatch.reservation.scheduledAt }
                    dates += records.flatMap { $0.samples.map(\.timestamp) }
                    dates += value.retrospectiveCalls.map { $0.call.startedAt }
                    for call in value.attempts where call.error != nil { issues.append("호출 \(call.attempt.id): 사용량 조회 실패") }
                    for call in value.planningCalls where call.error != nil { issues.append("계획 호출 \(call.invocation.id): 사용량 조회 실패") }
                    for call in value.retrospectiveCalls where call.error != nil { issues.append("회고 호출 \(call.call.id): 사용량 조회 실패") }
                } catch is CancellationError { throw CancellationError() }
                catch { issues.append("사용량 조회 실패: \(error)") }
                // A changed timer/survey must not be mixed with an earlier displayed value.
                if let ledger {
                    humanSnapshots.append((workflow.id, ledger))
                    let current = try await engine.humanMeasurement(workflow.id)
                    guard current.workflowID == workflow.id, current.ledger == ledger else { throw WorkflowError.conflict }
                }
                next.append(.init(workflow: workflow, lastActivity: dates.max(),
                    workMinutes: human?.minutes(for: workflow.id, kind: .work), setupMinutes: human?.minutes(for: workflow.id, kind: .setup),
                    survey: human?.survey(for: workflow.id) ?? .init(), usage: usage, issues: issues))
            }
            if let first = humanSnapshots.first {
                guard humanSnapshots.allSatisfy({ $0.1 == first.1 }) else { throw WorkflowError.conflict }
                let current = try await engine.humanMeasurement(first.0)
                guard current.workflowID == first.0, current.ledger == first.1 else { throw WorkflowError.conflict }
            }
            let current = try await engine.snapshot(observing: false)
            guard current.workflows == snapshot.workflows else { throw WorkflowError.conflict }
            try Task.checkCancellation()
            rows = next; sampledAt = current.sampledAt; usageLoaded = true
        } catch is CancellationError { rows = [] }
        catch { rows = []; usageError = "사용 기록 조회 실패 · 새로고침으로 다시 확인하세요. \(error)" }
    }

    func loadStudies() async {
        guard !loadingStudies, !exporting else { return }
        generation = UUID(); clearComparison()
        loadingStudies = true; studiesLoaded = false; studiesError = nil
        defer { loadingStudies = false }
        do {
            let values = try await engine.measurementStudies()
            try Task.checkCancellation()
            guard Set(values.map(\.id)).count == values.count else { throw WorkflowError.invalidReference }
            studies = values; studiesLoaded = true
            if !values.contains(where: { $0.id == selectedID }) { selectedID = nil }
        } catch is CancellationError { studies = []; selectedID = nil }
        catch { studies = []; selectedID = nil; studiesError = "측정 목록 조회 실패 · 빈 목록과 다릅니다. \(error)" }
    }

    func selectStudy(_ id: UUID?) async {
        guard !loadingStudies else { return }
        generation = UUID(); let request = generation
        selectedID = id; clearComparison(); error = nil
        guard let study = selectedStudy else { return }
        loadingComparison = true
        defer { if request == generation { loadingComparison = false } }
        do {
            let value = try await engine.measurementDataset(studyID: study.id)
            try validate(value, study: study)
            let findings = try await engine.measurementConfigurationAudits(studyID: study.id)
            guard Set(findings.map(\.trialID)) == Set(study.manifest.assignments.map(\.id)),
                  findings.count == study.manifest.assignments.count,
                  findings.allSatisfy({ audit in study.manifest.assignments.contains { $0.id == audit.trialID && $0.workflowID == audit.workflowID } })
            else { throw WorkflowError.invalidReference }
            let current = try await engine.measurementDataset(studyID: study.id)
            let currentStudies = try await engine.measurementStudies()
            guard current == value, currentStudies.first(where: { $0.id == study.id }) == study else { throw WorkflowError.conflict }
            try Task.checkCancellation(); guard request == generation else { return }
            comparison = try WorkflowComparison.calculate(value); dataset = value; audits = findings
        } catch is CancellationError { }
        catch { if request == generation { clearComparison(); self.error = "비교 자료 조회 실패 · 원자료를 새로고침하세요. \(error)" } }
    }

    func exportSelected(toNewDirectory url: URL) async {
        guard canExport, let shown = dataset, let study = selectedStudy else { return }
        let request = generation
        exporting = true; exportedURL = nil; error = nil
        defer { exporting = false }
        do {
            let current = try await engine.measurementDataset(studyID: study.id)
            let currentStudies = try await engine.measurementStudies()
            try Task.checkCancellation(); guard request == generation else { return }
            guard current == shown, currentStudies.first(where: { $0.id == study.id }) == study else {
                clearComparison(); throw WorkflowError.conflict
            }
            try validate(current, study: study)
            let package = try WorkflowMeasurementExport.make(current)
            try WorkflowMeasurementExport.write(package, toNewDirectory: url)
            exportedURL = url
        } catch {
            if request == generation {
                self.error = "내보내기 실패 · 원자료 변경 시 다시 조회하세요. 기존 폴더는 덮어쓰지 않습니다. 일부 파일이 남았다면 완성된 패키지로 사용하지 마세요. \(error)"
            }
        }
    }

    private func validate(_ value: WorkflowMeasurementDataset, study: WorkflowMeasurementStudy) throws {
        guard value.studyID == study.id, value.assignments == study.manifest.assignments.map({ .init(id: $0.id, blockID: $0.blockID) }),
              value.blocks.count == study.manifest.blocks.count,
              zip(value.blocks, study.manifest.blocks).allSatisfy({ $0.id == $1.id && $0.pairID == $1.pairID && $0.condition == $1.condition })
        else { throw WorkflowError.invalidReference }
        _ = try WorkflowComparison.calculate(value)
    }
    private func clearComparison() {
        dataset = nil; comparison = nil; audits = []; exportedURL = nil; loadingComparison = false
    }
}

enum WorkflowMetricsText {
    static func number(_ value: Double?) -> String {
        guard let value, value.isFinite else { return "미확인" }
        return value.formatted(.number.precision(.fractionLength(0...2)))
    }
    static func tokens(_ value: Int64?) -> String { value.map { $0.formatted() } ?? "미확인" }
    static func condition(_ value: WorkflowStudyCondition) -> String { value == .manual ? "A · 수동" : "B · Workflow" }
    static func outcome(_ value: WorkflowTrialOutcome) -> String {
        switch value { case .accepted: "수용"; case .failed: "실패"; case .cancelled: "취소"; case .deadlineExceeded: "기한 초과"; case .unknown: "미확인" }
    }
    static func sum(_ values: [Double?]) -> Double? {
        let present = values.compactMap { $0 }; guard !present.isEmpty else { return nil }
        let total = present.reduce(0, +); return total.isFinite ? total : nil
    }
    static func tokenSum(_ values: [Int64?]) -> Int64? {
        let present = values.compactMap { $0 }; guard !present.isEmpty else { return nil }
        var total: Int64 = 0
        for value in present { let (next, overflow) = total.addingReportingOverflow(value); if overflow { return nil }; total = next }
        return total
    }
}
