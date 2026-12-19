import Foundation

/// Numeric measurement input, not a study registration or an authority to accept work.
/// Missing observations remain in the assignment denominator. No source text belongs here.
public struct WorkflowMeasurementDataset: Codable, Equatable, Sendable {
    public var metricVersion: Int
    public var studyID: UUID
    public var source: WorkflowEvidenceSource
    public var expectedProviders: [WorkflowProvider]
    public var blocks: [WorkflowMetricBlock]
    public var assignments: [WorkflowMetricAssignment]
    public var observations: [WorkflowMetricObservation]
    public init(metricVersion: Int = 1, studyID: UUID, source: WorkflowEvidenceSource,
                expectedProviders: [WorkflowProvider] = [.codex, .claude],
                blocks: [WorkflowMetricBlock] = [], assignments: [WorkflowMetricAssignment] = [],
                observations: [WorkflowMetricObservation] = []) {
        self.metricVersion = metricVersion; self.studyID = studyID; self.source = source; self.expectedProviders = expectedProviders
        self.blocks = blocks; self.assignments = assignments; self.observations = observations
    }
}

public struct WorkflowMetricBlock: Codable, Equatable, Sendable {
    public var id: UUID
    public var pairID: UUID
    public var condition: WorkflowStudyCondition
    public var commonHumanMinutes: Double?
    public var humanCoverage: WorkflowCoverage
    /// Equal allocation is the sole metric-v1 rule. Persistence must attest this before execution.
    public var allocationFixedBeforeStart: Bool
    public init(id: UUID, pairID: UUID, condition: WorkflowStudyCondition, commonHumanMinutes: Double? = nil,
                humanCoverage: WorkflowCoverage = .unknown, allocationFixedBeforeStart: Bool = false) {
        self.id = id; self.pairID = pairID; self.condition = condition; self.commonHumanMinutes = commonHumanMinutes
        self.humanCoverage = humanCoverage; self.allocationFixedBeforeStart = allocationFixedBeforeStart
    }
}

public struct WorkflowMetricAssignment: Codable, Equatable, Sendable {
    public var id: UUID
    public var blockID: UUID
    public init(id: UUID, blockID: UUID) { self.id = id; self.blockID = blockID }
}

public struct WorkflowMetricUsage: Codable, Equatable, Sendable {
    public var provider: WorkflowProvider
    public var inputTokens: Int64?
    public var outputTokens: Int64?
    /// Known attempted/unknown-dispatch calls only. Pre-dispatch rejection is separate.
    public var expectedCalls: Int
    public var completeCalls: Int
    public var preDispatchRejections: Int
    public var ledgerComplete: Bool
    public var scopeVerified: Bool
    /// Digest of the pinned model/effort/CLI and usage semantics, not a model name.
    public var configurationDigest: String?
    public var source: WorkflowEvidenceSource
    public init(provider: WorkflowProvider, inputTokens: Int64? = nil, outputTokens: Int64? = nil,
                expectedCalls: Int = 0, completeCalls: Int = 0, preDispatchRejections: Int = 0,
                ledgerComplete: Bool = false, scopeVerified: Bool = false, configurationDigest: String? = nil,
                source: WorkflowEvidenceSource = .manual) {
        self.provider = provider; self.inputTokens = inputTokens; self.outputTokens = outputTokens
        self.expectedCalls = expectedCalls; self.completeCalls = completeCalls; self.preDispatchRejections = preDispatchRejections
        self.ledgerComplete = ledgerComplete; self.scopeVerified = scopeVerified; self.configurationDigest = configurationDigest; self.source = source
    }
    public var isComplete: Bool {
        source != .manual && ledgerComplete && scopeVerified && expectedCalls == completeCalls && inputTokens != nil
    }
}

public struct WorkflowMetricQuality: Codable, Equatable, Sendable {
    public var observedDays: Int?
    public var exposed: Bool?
    public var severeDefects: Int?
    public var regressions: Int?
    public var reopenings: Int?
    public init(observedDays: Int? = nil, exposed: Bool? = nil, severeDefects: Int? = nil,
                regressions: Int? = nil, reopenings: Int? = nil) {
        self.observedDays = observedDays; self.exposed = exposed; self.severeDefects = severeDefects
        self.regressions = regressions; self.reopenings = reopenings
    }
    public var isMature: Bool {
        observedDays == 7 && exposed == true && severeDefects != nil && regressions != nil && reopenings != nil
    }
}

public struct WorkflowMetricObservation: Codable, Equatable, Sendable {
    public var trialID: UUID
    public var outcome: WorkflowTrialOutcome
    /// Exclusive time only. The equal common-time share is added by the calculator.
    public var humanMinutes: Double?
    public var humanCoverage: WorkflowCoverage
    public var isSettled: Bool
    public var usage: [WorkflowMetricUsage]
    public var survey: WorkflowHumanSurvey
    public var quality: WorkflowMetricQuality
    public init(trialID: UUID, outcome: WorkflowTrialOutcome = .unknown, humanMinutes: Double? = nil,
                humanCoverage: WorkflowCoverage = .unknown, isSettled: Bool = false,
                usage: [WorkflowMetricUsage] = [], survey: WorkflowHumanSurvey = .init(), quality: WorkflowMetricQuality = .init()) {
        self.trialID = trialID; self.outcome = outcome; self.humanMinutes = humanMinutes; self.humanCoverage = humanCoverage
        self.isSettled = isSettled; self.usage = usage; self.survey = survey; self.quality = quality
    }
}

public struct WorkflowMetricDistribution: Codable, Equatable, Sendable {
    public let count: Int
    public let minimum: Double?
    public let lowerQuartile: Double?
    public let median: Double?
    public let upperQuartile: Double?
    public let maximum: Double?
    /// Linear interpolation at (n-1)*p, including singleton and empty populations.
    public init(_ values: [Double]) {
        let sorted = values.sorted(); count = sorted.count
        func quantile(_ p: Double) -> Double? {
            guard !sorted.isEmpty else { return nil }
            let position = Double(sorted.count - 1) * p, lower = Int(position), fraction = position - Double(lower)
            let upper = min(lower + 1, sorted.count - 1)
            return sorted[lower] * (1 - fraction) + sorted[upper] * fraction
        }
        minimum = sorted.first; lowerQuartile = quantile(0.25); median = quantile(0.5)
        upperQuartile = quantile(0.75); maximum = sorted.last
    }
}

public struct WorkflowMetricSurveySummary: Codable, Equatable, Sendable {
    public let eligible: Int
    public let responded: Int
    public let distribution: [Int]
    public let median: Double?
    init(_ values: [Int], eligible: Int) {
        self.eligible = eligible; responded = values.count
        distribution = (1...5).map { rating in values.filter { $0 == rating }.count }
        median = WorkflowMetricDistribution(values.map(Double.init)).median
    }
}

public struct WorkflowMetricTrialRow: Codable, Equatable, Sendable {
    public let trialID: UUID
    public let blockID: UUID
    public let condition: WorkflowStudyCondition
    public let outcome: WorkflowTrialOutcome
    public let exclusiveHumanMinutes: Double?
    public let allocatedCommonMinutes: Double?
    public let humanMinutes: Double?
    public let humanComplete: Bool
    public let isSettled: Bool
}

public struct WorkflowMetricProviderSummary: Codable, Equatable, Sendable {
    public let provider: WorkflowProvider
    public let observedInputTokens: Int64?
    public let observedOutputTokens: Int64?
    public let expectedCalls: Int
    public let completeCalls: Int
    public let preDispatchRejections: Int
    public let incompleteTrialLedgers: Int
    public let inputTokensPerAccepted: Double?
    public let configurationDigest: String?
    public let trialInputDistribution: WorkflowMetricDistribution
    public var callCoverage: Double? { expectedCalls == 0 ? nil : Double(completeCalls) / Double(expectedCalls) }
}

public struct WorkflowMetricConditionSummary: Codable, Equatable, Sendable {
    public let condition: WorkflowStudyCondition
    public let assigned: Int
    public let accepted: Int
    public let failed: Int
    public let cancelled: Int
    public let deadlineExceeded: Int
    public let unknown: Int
    public let unsettled: Int
    public let observedHumanMinutes: Double?
    public let humanCompleteTrials: Int
    public let humanMinutesPerAccepted: Double?
    public let trialHumanDistribution: WorkflowMetricDistribution
    public let satisfaction: WorkflowMetricSurveySummary
    public let managementBurden: WorkflowMetricSurveySummary
    public let reuseYes: Int
    public let reuseNo: Int
    public let reuseUndecided: Int
    public let reuseMissing: Int
    public let qualityMature: Int
    public let qualityUnexposed: Int
    public let qualityUnknown: Int
    public let observedSevereDefects: Int?
    public let observedRegressions: Int?
    public let observedReopenings: Int?
    public let providers: [WorkflowMetricProviderSummary]
    public var completionRate: Double? { assigned == 0 ? nil : Double(accepted) / Double(assigned) }
}

public struct WorkflowMetricProviderComparison: Codable, Equatable, Sendable {
    public let provider: WorkflowProvider
    public let reductionPercent: Double?
    public let absoluteDifference: Double?
}
public struct WorkflowMetricBlockSummary: Codable, Equatable, Sendable {
    public let blockID: UUID
    public let pairID: UUID
    public let condition: WorkflowStudyCondition
    public let assigned: Int
    public let accepted: Int
    public let observedHumanMinutes: Double?
    public let humanComplete: Bool
}
public struct WorkflowMetricComparison: Codable, Equatable, Sendable {
    public let metricVersion: Int
    public let conditions: [WorkflowMetricConditionSummary]
    public let trials: [WorkflowMetricTrialRow]
    public let blocks: [WorkflowMetricBlockSummary]
    public let humanReductionPercent: Double?
    public let humanAbsoluteDifference: Double?
    public let completionDifferencePercentagePoints: Double?
    public let providerComparisons: [WorkflowMetricProviderComparison]
}

public enum WorkflowComparison {
    public static func calculate(_ dataset: WorkflowMeasurementDataset) throws -> WorkflowMetricComparison {
        try validate(dataset)
        let observations = Dictionary(uniqueKeysWithValues: dataset.observations.map { ($0.trialID, $0) })
        let blocks = Dictionary(uniqueKeysWithValues: dataset.blocks.map { ($0.id, $0) })
        let populations = Dictionary(grouping: dataset.assignments, by: \.blockID)
        var rows: [WorkflowMetricTrialRow] = []
        for assignment in dataset.assignments {
            guard let block = blocks[assignment.blockID], let population = populations[block.id] else { throw WorkflowError.invalidReference }
            let observation = observations[assignment.id]
            let common = block.commonHumanMinutes.map { $0 / Double(population.count) }
            let total = try optionalSum([observation?.humanMinutes, common], requireAll: true)
            rows.append(.init(trialID: assignment.id, blockID: block.id, condition: block.condition,
                outcome: observation?.outcome ?? .unknown, exclusiveHumanMinutes: observation?.humanMinutes,
                allocatedCommonMinutes: common, humanMinutes: total,
                humanComplete: total != nil && observation?.humanCoverage == .complete && block.humanCoverage == .complete,
                isSettled: observation?.isSettled ?? false))
        }
        let blockSummaries = try dataset.blocks.map { block -> WorkflowMetricBlockSummary in
            let selected = rows.filter { $0.blockID == block.id }
            return .init(blockID: block.id, pairID: block.pairID, condition: block.condition, assigned: selected.count,
                accepted: selected.filter { $0.outcome == .accepted }.count,
                observedHumanMinutes: try optionalSum(selected.map(\.exclusiveHumanMinutes) + [block.commonHumanMinutes]),
                humanComplete: selected.allSatisfy { $0.humanComplete && $0.isSettled })
        }
        let providers = [WorkflowProvider.codex, .claude].filter(dataset.expectedProviders.contains)
        let conditions = try [WorkflowStudyCondition.manual, .workflow].map { condition in
            try summarize(condition, rows: rows.filter { $0.condition == condition },
                blocks: blockSummaries.filter { $0.condition == condition }, observations: observations, providers: providers)
        }
        let a = conditions[0], b = conditions[1]
        let comparisons = zip(a.providers, b.providers).map { left, right -> WorkflowMetricProviderComparison in
            let sameConfiguration = left.configurationDigest != nil && left.configurationDigest == right.configurationDigest
            return .init(provider: left.provider,
                reductionPercent: sameConfiguration ? reduction(left.inputTokensPerAccepted, right.inputTokensPerAccepted) : nil,
                absoluteDifference: sameConfiguration ? difference(left.inputTokensPerAccepted, right.inputTokensPerAccepted) : nil)
        }
        return .init(metricVersion: dataset.metricVersion, conditions: conditions, trials: rows, blocks: blockSummaries,
            humanReductionPercent: reduction(a.humanMinutesPerAccepted, b.humanMinutesPerAccepted),
            humanAbsoluteDifference: difference(a.humanMinutesPerAccepted, b.humanMinutesPerAccepted),
            completionDifferencePercentagePoints: difference(a.completionRate, b.completionRate).map { $0 * 100 },
            providerComparisons: comparisons)
    }

    private static func summarize(_ condition: WorkflowStudyCondition, rows: [WorkflowMetricTrialRow],
                                  blocks: [WorkflowMetricBlockSummary], observations: [UUID: WorkflowMetricObservation],
                                  providers: [WorkflowProvider]) throws -> WorkflowMetricConditionSummary {
        let values = rows.compactMap { observations[$0.trialID] }, accepted = rows.filter { $0.outcome == .accepted }.count
        let human = try optionalSum(blocks.map(\.observedHumanMinutes))
        let humanComplete = !rows.isEmpty && rows.allSatisfy { $0.humanComplete && $0.isSettled }
        let providerSummaries = try providers.map { provider -> WorkflowMetricProviderSummary in
            let records = values.compactMap { $0.usage.first { $0.provider == provider } }
            let tokens = try integerSum(records.map(\.inputTokens)), outputs = try integerSum(records.map(\.outputTokens))
            let expected = try countSum(records.map(\.expectedCalls)), complete = try countSum(records.filter { $0.source != .manual && $0.scopeVerified }.map(\.completeCalls))
            let preDispatch = try countSum(records.map(\.preDispatchRejections))
            let missing = rows.count - records.filter(\.ledgerComplete).count
            let allComplete = !rows.isEmpty && records.count == rows.count && records.allSatisfy(\.isComplete) && rows.allSatisfy(\.isSettled)
            let signatures = Set(records.compactMap(\.configurationDigest))
            let signature = records.count == rows.count && records.allSatisfy { $0.configurationDigest != nil } && signatures.count == 1 ? signatures.first : nil
            return .init(provider: provider, observedInputTokens: tokens, observedOutputTokens: outputs,
                expectedCalls: expected, completeCalls: complete, preDispatchRejections: preDispatch,
                incompleteTrialLedgers: missing, inputTokensPerAccepted: accepted > 0 && allComplete ? tokens.map { Double($0) / Double(accepted) } : nil,
                configurationDigest: signature, trialInputDistribution: .init(records.compactMap(\.inputTokens).map(Double.init)))
        }
        let quality = values.map(\.quality)
        return .init(condition: condition, assigned: rows.count, accepted: accepted,
            failed: rows.filter { $0.outcome == .failed }.count, cancelled: rows.filter { $0.outcome == .cancelled }.count,
            deadlineExceeded: rows.filter { $0.outcome == .deadlineExceeded }.count, unknown: rows.filter { $0.outcome == .unknown }.count,
            unsettled: rows.filter { !$0.isSettled }.count, observedHumanMinutes: human,
            humanCompleteTrials: rows.filter(\.humanComplete).count, humanMinutesPerAccepted: accepted > 0 && humanComplete ? human.map { $0 / Double(accepted) } : nil,
            trialHumanDistribution: .init(rows.compactMap(\.humanMinutes)),
            satisfaction: .init(values.compactMap { $0.survey.satisfaction }, eligible: rows.count),
            managementBurden: .init(values.compactMap { $0.survey.managementBurden }, eligible: rows.count),
            reuseYes: values.filter { $0.survey.reuse == .yes }.count, reuseNo: values.filter { $0.survey.reuse == .no }.count,
            reuseUndecided: values.filter { $0.survey.reuse == .undecided }.count,
            reuseMissing: rows.count - values.compactMap { $0.survey.reuse }.count,
            qualityMature: quality.filter(\.isMature).count, qualityUnexposed: quality.filter { $0.exposed == false }.count,
            qualityUnknown: rows.count - quality.filter { $0.isMature || $0.exposed == false }.count,
            observedSevereDefects: try optionalCountSum(quality.map(\.severeDefects)),
            observedRegressions: try optionalCountSum(quality.map(\.regressions)),
            observedReopenings: try optionalCountSum(quality.map(\.reopenings)), providers: providerSummaries)
    }

    private static func validate(_ d: WorkflowMeasurementDataset) throws {
        guard d.metricVersion == 1, d.assignments.count <= 10_000, d.blocks.count <= 10_000, d.observations.count <= 10_000,
              !d.expectedProviders.isEmpty, Set(d.expectedProviders).count == d.expectedProviders.count
        else { throw WorkflowError.invalidValue }
        let ids = Set(d.assignments.map(\.id)), blockIDs = Set(d.blocks.map(\.id))
        guard ids.count == d.assignments.count, blockIDs.count == d.blocks.count,
              Set(d.observations.map(\.trialID)).count == d.observations.count,
              d.assignments.allSatisfy({ blockIDs.contains($0.blockID) }), d.observations.allSatisfy({ ids.contains($0.trialID) }),
              d.blocks.allSatisfy({ block in d.assignments.contains { $0.blockID == block.id } }),
              Set(d.blocks.map { "\($0.pairID):\($0.condition.rawValue)" }).count == d.blocks.count
        else { throw WorkflowError.invalidReference }
        for block in d.blocks {
            try checkMinutes(block.commonHumanMinutes)
            guard block.allocationFixedBeforeStart, block.humanCoverage != .complete || block.commonHumanMinutes != nil
            else { throw WorkflowError.invalidValue }
        }
        for value in d.observations {
            try checkMinutes(value.humanMinutes)
            guard value.humanCoverage != .complete || value.humanMinutes != nil,
                  [value.survey.satisfaction, value.survey.managementBurden].compactMap({ $0 }).allSatisfy({ (1...5).contains($0) }),
                  value.quality.observedDays.map({ (0...7).contains($0) }) ?? true,
                  [value.quality.severeDefects, value.quality.regressions, value.quality.reopenings].compactMap({ $0 }).allSatisfy({ $0 >= 0 }),
                  Set(value.usage.map(\.provider)).count == value.usage.count
            else { throw WorkflowError.invalidValue }
            for usage in value.usage {
                guard usage.expectedCalls >= 0, usage.completeCalls >= 0, usage.completeCalls <= usage.expectedCalls,
                      d.expectedProviders.contains(usage.provider),
                      usage.preDispatchRejections >= 0, [usage.inputTokens, usage.outputTokens].compactMap({ $0 }).allSatisfy({ $0 >= 0 }),
                      usage.configurationDigest.map(WorkflowDigest.isValid) ?? true,
                      usage.expectedCalls > 0 || (usage.inputTokens ?? 0) == 0 && (usage.outputTokens ?? 0) == 0,
                      usage.completeCalls == 0 || usage.inputTokens != nil,
                      usage.source == d.source || usage.source == .manual
                else { throw WorkflowError.invalidValue }
            }
        }
    }
    private static func checkMinutes(_ value: Double?) throws {
        if let value, !value.isFinite || value < 0 { throw WorkflowError.invalidValue }
    }
    private static func optionalSum(_ values: [Double?], requireAll: Bool = false) throws -> Double? {
        if requireAll && values.contains(nil) { return nil }
        let present = values.compactMap { $0 }; guard !present.isEmpty else { return nil }
        let sum = present.reduce(0, +); guard sum.isFinite else { throw WorkflowError.invalidValue }; return sum
    }
    private static func integerSum(_ values: [Int64?]) throws -> Int64? {
        let present = values.compactMap { $0 }; guard !present.isEmpty else { return nil }
        return try present.reduce(0) { result, value in
            let (sum, overflow) = result.addingReportingOverflow(value)
            guard !overflow else { throw WorkflowError.invalidValue }; return sum
        }
    }
    private static func countSum(_ values: [Int]) throws -> Int {
        try values.reduce(0) { result, value in
            let (sum, overflow) = result.addingReportingOverflow(value)
            guard !overflow else { throw WorkflowError.invalidValue }; return sum
        }
    }
    private static func optionalCountSum(_ values: [Int?]) throws -> Int? {
        let present = values.compactMap { $0 }; return present.isEmpty ? nil : try countSum(present)
    }
    private static func reduction(_ a: Double?, _ b: Double?) -> Double? {
        guard let a, let b, a > 0 else { return nil }
        let value = ((a - b) / a) * 100; return value.isFinite ? value : nil
    }
    private static func difference(_ a: Double?, _ b: Double?) -> Double? {
        guard let a, let b else { return nil }
        let value = b - a; return value.isFinite ? value : nil
    }
}
