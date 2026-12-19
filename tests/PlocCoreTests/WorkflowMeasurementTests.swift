import Foundation
import Testing
@testable import PlocCore

struct WorkflowMeasurementTests {
    @Test func workflowManualNumbersCannotClaimCompleteProviderUsage() throws {
        let trial = WorkflowTrial(studyID: UUID(), workflowID: UUID(), outcome: .accepted,
            humanMinutes: 0, inputTokens: 100, coverage: .complete, source: .manual)
        let result = try WorkflowMeasurement.aggregate([trial])
        #expect(result.observedInputTokens == 100)
        #expect(result.inputTokensPerAccepted == nil)
        #expect(result.coverage == 0)
    }

    @Test func workflowMetricsRetainFailedTrialEffort() throws {
        let study = UUID()
        let trials = [
            WorkflowTrial(studyID: study, workflowID: UUID(), outcome: .accepted, humanMinutes: 10, inputTokens: 100, coverage: .complete, source: .synthetic),
            WorkflowTrial(studyID: study, workflowID: UUID(), outcome: .failed, humanMinutes: 20, inputTokens: 200, coverage: .complete, source: .synthetic),
            WorkflowTrial(studyID: study, workflowID: UUID(), outcome: .unknown, humanMinutes: 5, inputTokens: nil, coverage: .unknown)
        ]
        let result = try WorkflowMeasurement.aggregate(trials)
        #expect(result.assigned == 3 && result.accepted == 1 && result.unknown == 1)
        #expect(result.humanMinutesPerAccepted == 35)
        #expect(result.observedInputTokens == 300)
        #expect(result.inputTokensPerAccepted == nil)
        #expect(result.coverage == 2.0 / 3.0)
        #expect(result.completionRate == 1.0 / 3.0)
    }

    @Test func workflowMissingMeasurementsAreNotZero() throws {
        let trial = WorkflowTrial(studyID: UUID(), workflowID: UUID())
        let restored = try JSONDecoder().decode(WorkflowTrial.self, from: JSONEncoder().encode(trial))
        let result = try WorkflowMeasurement.aggregate([restored])
        #expect(restored.humanMinutes == nil && restored.inputTokens == nil)
        #expect(result.coverage == 0 && result.humanMinutesPerAccepted == nil)
        #expect(result.observedInputTokens == nil && result.inputTokensPerAccepted == nil)
        #expect(try WorkflowMeasurement.aggregate([]).completionRate == nil)
    }

    @Test func workflowMetricsRejectDuplicatesInvalidNumbersAndMixedStudies() throws {
        let first = WorkflowTrial(studyID: UUID(), workflowID: UUID())
        #expect(throws: WorkflowError.invalidValue) { try WorkflowMeasurement.aggregate([first, first]) }
        #expect(throws: WorkflowError.invalidReference) {
            try WorkflowMeasurement.aggregate([first, .init(studyID: UUID(), workflowID: UUID())])
        }
        #expect(throws: WorkflowError.invalidValue) {
            try WorkflowMeasurement.aggregate([.init(studyID: UUID(), workflowID: UUID(), humanMinutes: -1)])
        }
    }

    @Test func workflowMonotonicDurationNeverCrossesEpoch() {
        let epoch = UUID(), now = Date()
        let first = WorkflowClockSample(utc: now, epoch: epoch, monotonicSeconds: 10)
        #expect(first.duration(to: .init(utc: now.addingTimeInterval(5), epoch: epoch, monotonicSeconds: 15)) == 5)
        #expect(first.duration(to: .init(utc: now.addingTimeInterval(5), epoch: UUID(), monotonicSeconds: 15)) == nil)
        #expect(first.duration(to: .init(utc: now, epoch: epoch, monotonicSeconds: 9)) == nil)
    }
}
