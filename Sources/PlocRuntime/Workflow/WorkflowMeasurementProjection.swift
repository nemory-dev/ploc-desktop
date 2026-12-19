import Foundation
import PlocCore

/// Read-only bridge from existing verified synthetic collectors to numeric comparison input.
/// Registration, evaluation, full human-time coverage and external-call reconciliation are separate gates.
public enum WorkflowMeasurementProjection {
    public static func observation(summary: WorkflowUsageSummary, trialID: UUID,
                                   humanLedger: WorkflowHumanLedger? = nil) throws -> WorkflowMetricObservation {
        guard summary.source == .synthetic, summary.providers.count == 2,
              Set(summary.providers.map(\.provider)) == Set([WorkflowProvider.codex, .claude])
        else { throw WorkflowAdapterError.invalidBinding }
        let human = try humanLedger?.projection()
        var callIDs = Set<UUID>()
        var records: [(WorkflowProvider, WorkflowUsageReport?)] = []
        func append(id: UUID, provider: WorkflowProvider, report: WorkflowUsageReport?, failed: Bool) throws {
            guard callIDs.insert(id).inserted, !(failed && report != nil) else { throw WorkflowAdapterError.invalidBinding }
            if let report {
                let dispatch = report.record.attribution.dispatch
                guard dispatch.workflowID == summary.workflowID, dispatch.projectID == summary.projectID,
                      dispatch.attempt.id == id, dispatch.attempt.commandID == id, dispatch.attempt.provider == provider,
                      report.record.source == summary.source, report == (try report.record.report())
                else { throw WorkflowAdapterError.invalidBinding }
            }
            records.append((provider, report))
        }
        for value in summary.attempts {
            // Execution attempt IDs and command IDs are separate identities.
            guard callIDs.insert(value.attempt.id).inserted, !(value.error != nil && value.report != nil)
            else { throw WorkflowAdapterError.invalidBinding }
            if let report = value.report {
                let dispatch = report.record.attribution.dispatch
                guard dispatch.workflowID == summary.workflowID, dispatch.projectID == summary.projectID,
                      dispatch.attempt.id == value.attempt.id, dispatch.attempt.commandID == value.attempt.commandID,
                      dispatch.attempt.provider == value.attempt.provider, report.record.source == summary.source,
                      report == (try report.record.report()) else { throw WorkflowAdapterError.invalidBinding }
            }
            records.append((value.attempt.provider, value.report))
        }
        for value in summary.planningCalls {
            try append(id: value.invocation.id, provider: value.invocation.role == .review ? .claude : .codex,
                report: value.report, failed: value.error != nil)
        }
        for value in summary.retrospectiveCalls {
            try append(id: value.call.id, provider: .codex, report: value.report, failed: value.error != nil)
        }
        let usage = try [WorkflowProvider.codex, .claude].map { provider -> WorkflowMetricUsage in
            let values = records.filter { $0.0 == provider }.map(\.1)
            let tokens = try sum(values.map { $0?.observedInputTokens }), output = try sum(values.map { $0?.outputTokens })
            let complete = values.filter { $0?.coverage == .complete }.count
            guard let original = summary.providers.first(where: { $0.provider == provider }),
                  original.attemptCount == values.count, original.completeAttemptCount == complete,
                  original.observedInputTokens == tokens else { throw WorkflowAdapterError.invalidBinding }
            return .init(provider: provider, inputTokens: tokens, outputTokens: output,
                expectedCalls: values.count, completeCalls: complete, ledgerComplete: false,
                // The synthetic collector defines the scope; missing calls reduce completeCalls,
                // not the known coverage of other calls. Whole-trial ledger confirmation stays false.
                scopeVerified: true, configurationDigest: nil, source: summary.source)
        }
        let minutes = human?.minutes(for: summary.workflowID, kind: .work)
        return .init(trialID: trialID, outcome: .unknown, humanMinutes: minutes,
            humanCoverage: minutes == nil ? .unknown : .partial, isSettled: false, usage: usage,
            survey: human?.survey(for: summary.workflowID) ?? .init())
    }

    private static func sum(_ values: [Int64?]) throws -> Int64? {
        let present = values.compactMap { $0 }; guard !present.isEmpty else { return nil }
        return try present.reduce(0) { total, value in
            let (next, overflow) = total.addingReportingOverflow(value)
            guard !overflow else { throw WorkflowError.invalidValue }; return next
        }
    }
}
