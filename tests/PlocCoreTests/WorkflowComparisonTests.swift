import Foundation
import Testing
@testable import PlocCore

struct WorkflowComparisonTests {
    @Test func workflowComparisonKeepsAnEntirelyMissingProviderVisible() throws {
        var data = ComparisonFixture().dataset()
        data.observations.forEach { #expect($0.usage.allSatisfy { $0.provider == .codex }) }
        let result = try WorkflowComparison.calculate(data)
        #expect(result.conditions[0].providers.count == 2)
        let claude = try #require(result.conditions[0].providers.first { $0.provider == .claude })
        #expect(claude.observedInputTokens == nil && claude.incompleteTrialLedgers == 3)
        #expect(claude.callCoverage == nil && claude.inputTokensPerAccepted == nil)
        data.source = .runtime
        #expect(throws: WorkflowError.invalidValue) { try WorkflowComparison.calculate(data) }
    }

    @Test func workflowMetricsIncludeAllAssignedTrials() throws {
        let f = ComparisonFixture()
        let result = try WorkflowComparison.calculate(f.dataset())
        let a = try #require(result.conditions.first { $0.condition == .manual })
        #expect(a.assigned == 3 && a.accepted == 1 && a.failed == 1 && a.unknown == 1)
        #expect(a.observedHumanMinutes == 42) // 10 + 20 + 6 common + 6 unknown trial effort
        #expect(a.humanMinutesPerAccepted == 42)
        #expect(a.completionRate == 1.0 / 3)
        #expect(a.providers.first?.observedInputTokens == 350)
        #expect(a.providers.first?.inputTokensPerAccepted == 350)
        #expect(result.trials.map(\.humanMinutes) == [12, 22, 8, 11])
        #expect(result.completionDifferencePercentagePoints == 100 * (1 - 1.0 / 3))
        #expect(result.humanReductionPercent == 100 * (42.0 - 11) / 42)
        #expect(result.providerComparisons.first?.reductionPercent == 100 * (350.0 - 200) / 350)
    }

    @Test func workflowUsageCoverageSuppressesReductionClaim() throws {
        let f = ComparisonFixture()
        var data = f.dataset()
        data.observations[1].usage[0].completeCalls = 0
        let result = try WorkflowComparison.calculate(data)
        #expect(result.conditions[0].providers[0].observedInputTokens == 350)
        #expect(result.conditions[0].providers[0].completeCalls == 2)
        #expect(result.conditions[0].providers[0].expectedCalls == 3)
        #expect(result.conditions[0].providers[0].inputTokensPerAccepted == nil)
        #expect(result.providerComparisons[0].reductionPercent == nil)
        data = f.dataset(); data.observations[0].usage[0].source = .manual
        #expect(try WorkflowComparison.calculate(data).providerComparisons[0].reductionPercent == nil)
        data = f.dataset(); data.observations[0].usage[0].configurationDigest = String(repeating: "b", count: 64)
        #expect(try WorkflowComparison.calculate(data).providerComparisons[0].reductionPercent == nil)
        data = f.dataset(); data.observations[0].isSettled = false
        #expect(try WorkflowComparison.calculate(data).providerComparisons[0].reductionPercent == nil)
    }

    @Test func workflowQualityDenominatorIncludesFailures() throws {
        let f = ComparisonFixture()
        var data = f.dataset()
        data.observations.remove(at: 2)
        data.observations[0].survey = .init(satisfaction: 4, managementBurden: 3)
        data.observations[1].survey = .init(satisfaction: 1)
        data.observations[0].quality = .init(observedDays: 7, exposed: true, severeDefects: 0, regressions: 1, reopenings: 1)
        data.observations[1].quality = .init(observedDays: 7, exposed: false, severeDefects: 0, regressions: 0, reopenings: 0)
        let a = try WorkflowComparison.calculate(data).conditions[0]
        #expect(a.assigned == 3 && a.unknown == 1 && a.completionRate == 1.0 / 3)
        #expect(a.satisfaction.responded == 2 && a.satisfaction.eligible == 3)
        #expect(a.satisfaction.distribution == [1, 0, 0, 1, 0])
        #expect(a.satisfaction.median == 2.5)
        #expect(a.qualityMature == 1 && a.qualityUnexposed == 1 && a.qualityUnknown == 1)
        #expect(a.humanMinutesPerAccepted == nil && a.providers[0].inputTokensPerAccepted == nil)
    }

    @Test func workflowComparisonZeroAndEmptyDoNotInventImprovement() throws {
        let f = ComparisonFixture()
        var data = f.dataset()
        for i in data.observations.indices { data.observations[i].outcome = .failed }
        let failed = try WorkflowComparison.calculate(data)
        #expect(failed.conditions.allSatisfy { $0.accepted == 0 && $0.humanMinutesPerAccepted == nil })
        #expect(failed.conditions[0].observedHumanMinutes == 42)
        #expect(failed.providerComparisons.allSatisfy { $0.reductionPercent == nil })
        data = f.dataset()
        for i in data.observations.indices { data.observations[i].humanMinutes = 0 }
        for i in data.blocks.indices { data.blocks[i].commonHumanMinutes = 0 }
        let zero = try WorkflowComparison.calculate(data)
        #expect(zero.conditions[0].humanMinutesPerAccepted == 0 && zero.humanReductionPercent == nil)
        let empty = try WorkflowComparison.calculate(.init(studyID: UUID(), source: .synthetic))
        #expect(empty.trials.isEmpty && empty.conditions.allSatisfy { $0.completionRate == nil })
        #expect(empty.humanReductionPercent == nil && empty.completionDifferencePercentagePoints == nil)
    }

    @Test func workflowComparisonRejectsDuplicatesVersionsAndForeignRecords() throws {
        let f = ComparisonFixture()
        var data = f.dataset(); data.metricVersion = 2
        #expect(throws: WorkflowError.invalidValue) { try WorkflowComparison.calculate(data) }
        data = f.dataset(); data.assignments.append(data.assignments[0])
        #expect(throws: WorkflowError.invalidReference) { try WorkflowComparison.calculate(data) }
        data = f.dataset(); data.observations.append(data.observations[0])
        #expect(throws: WorkflowError.invalidReference) { try WorkflowComparison.calculate(data) }
        data = f.dataset(); data.observations[0].trialID = UUID()
        #expect(throws: WorkflowError.invalidReference) { try WorkflowComparison.calculate(data) }
        data = f.dataset(); data.blocks[0].allocationFixedBeforeStart = false
        #expect(throws: WorkflowError.invalidValue) { try WorkflowComparison.calculate(data) }
        data = f.dataset(); data.observations[0].humanMinutes = -.infinity
        #expect(throws: WorkflowError.invalidValue) { try WorkflowComparison.calculate(data) }
        data = f.dataset(); data.observations[0].usage[0].inputTokens = .max
        #expect(throws: WorkflowError.invalidValue) { try WorkflowComparison.calculate(data) }
    }

    @Test func workflowComparisonProviderCoverageAndPreDispatchRejectionsStaySeparate() throws {
        let f = ComparisonFixture()
        var data = f.dataset()
        data.observations[0].usage[0].preDispatchRejections = 2
        data.observations[1].usage[0].ledgerComplete = false
        let a = try WorkflowComparison.calculate(data).conditions[0].providers[0]
        #expect(a.expectedCalls == 3 && a.completeCalls == 3 && a.preDispatchRejections == 2)
        #expect(a.incompleteTrialLedgers == 1 && a.inputTokensPerAccepted == nil)
        data = f.dataset(); data.observations[0].usage = []
        let missing = try WorkflowComparison.calculate(data).conditions[0].providers[0]
        #expect(missing.expectedCalls == 2 && missing.incompleteTrialLedgers == 1)
        #expect(missing.observedInputTokens == 250 && missing.inputTokensPerAccepted == nil)
    }

    @Test func workflowComparisonDistributionsAndSourceChecksDoNotHideMissingValues() throws {
        let distribution = WorkflowMetricDistribution([0, 10, 20, 30])
        #expect(distribution.lowerQuartile == 7.5 && distribution.median == 15 && distribution.upperQuartile == 22.5)
        #expect(WorkflowMetricDistribution([4]).median == 4 && WorkflowMetricDistribution([]).median == nil)
        var data = ComparisonFixture().dataset()
        data.observations[0].usage[0].scopeVerified = false
        #expect(try WorkflowComparison.calculate(data).conditions[0].providers[0].completeCalls == 2)
        data = ComparisonFixture().dataset(); data.observations[0].usage[0].source = .runtime
        #expect(throws: WorkflowError.invalidValue) { try WorkflowComparison.calculate(data) }
        data = ComparisonFixture().dataset(); data.expectedProviders = [.codex, .codex]
        #expect(throws: WorkflowError.invalidValue) { try WorkflowComparison.calculate(data) }
        data = ComparisonFixture().dataset(); data.observations[0].usage[0].completeCalls = 2
        #expect(throws: WorkflowError.invalidValue) { try WorkflowComparison.calculate(data) }
    }
}

private struct ComparisonFixture {
    let studyID = UUID(), aBlock = UUID(), bBlock = UUID(), pairID = UUID()
    let ids = [UUID(), UUID(), UUID(), UUID()]
    func dataset() -> WorkflowMeasurementDataset {
        .init(studyID: studyID, source: .synthetic,
            blocks: [.init(id: aBlock, pairID: pairID, condition: .manual, commonHumanMinutes: 6,
                           humanCoverage: .complete, allocationFixedBeforeStart: true),
                     .init(id: bBlock, pairID: pairID, condition: .workflow, commonHumanMinutes: 2,
                           humanCoverage: .complete, allocationFixedBeforeStart: true)],
            assignments: ids.enumerated().map { .init(id: $0.element, blockID: $0.offset < 3 ? aBlock : bBlock) },
            observations: ids.enumerated().map { i, id in
                .init(trialID: id, outcome: [.accepted, .failed, .unknown, .accepted][i],
                    humanMinutes: [10, 20, 6, 9][i], humanCoverage: .complete, isSettled: true,
                    usage: [.init(provider: .codex, inputTokens: [100, 200, 50, 200][i], outputTokens: 10,
                        expectedCalls: 1, completeCalls: 1, ledgerComplete: true, scopeVerified: true,
                        configurationDigest: String(repeating: "a", count: 64), source: .synthetic)])
            })
    }
}
