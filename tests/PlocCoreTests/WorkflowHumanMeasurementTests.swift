import Foundation
import Testing
@testable import PlocCore

struct WorkflowHumanMeasurementTests {
    let workflow = UUID(), epoch = UUID()
    func clock(_ seconds: Double, epoch: UUID? = nil) -> WorkflowClockSample {
        .init(utc: Date(timeIntervalSince1970: seconds), epoch: epoch ?? self.epoch, monotonicSeconds: seconds)
    }
    func append(_ ledger: inout WorkflowHumanLedger, _ action: WorkflowHumanAction, at seconds: Double,
                workflowID: UUID? = nil, epoch: UUID? = nil) throws {
        ledger = try ledger.appending(.init(workflowID: workflowID ?? workflow, expectedRevision: ledger.revision, action: action),
                                      at: clock(seconds, epoch: epoch))
    }

    @Test func workflowSurveyMissingDoesNotBecomeZero() throws {
        var ledger = WorkflowHumanLedger()
        #expect(try ledger.projection().survey(for: workflow) == nil)
        try append(&ledger, .survey(.init(satisfaction: 4)), at: 10)
        let survey = try #require(try ledger.projection().survey(for: workflow))
        #expect(survey.satisfaction == 4 && survey.managementBurden == nil && survey.reuse == nil)
        #expect(try ledger.projection().minutes(for: workflow, kind: .work) == nil)
        #expect(throws: WorkflowError.invalidValue) { try append(&ledger, .survey(.init(satisfaction: 0)), at: 20) }
    }

    @Test func humanTimerCountsWorkAndSetupSeparatelyAndRejectsConcurrentWork() throws {
        var ledger = WorkflowHumanLedger()
        let first = UUID(), second = UUID()
        try append(&ledger, .start(intervalID: first, kind: .work), at: 60)
        #expect(throws: WorkflowError.invalidTransition) {
            try append(&ledger, .start(intervalID: UUID(), kind: .work), at: 90, workflowID: UUID())
        }
        try append(&ledger, .stop(intervalID: first), at: 180)
        try append(&ledger, .start(intervalID: second, kind: .setup), at: 180)
        try append(&ledger, .stop(intervalID: second), at: 240)
        let result = try ledger.projection()
        #expect(result.minutes(for: workflow, kind: .work) == 2)
        #expect(result.minutes(for: workflow, kind: .setup) == 1)
        #expect(result.active == nil)
    }

    @Test func humanTimerRestartIsUnknownUntilExplicitCorrectionAndKeepsOriginal() throws {
        var ledger = WorkflowHumanLedger()
        let id = UUID()
        try append(&ledger, .start(intervalID: id, kind: .work), at: 60)
        try append(&ledger, .stop(intervalID: id), at: 180, epoch: UUID())
        #expect(try ledger.projection().minutes(for: workflow, kind: .work) == nil)
        #expect(throws: WorkflowError.invalidTransition) {
            try append(&ledger, .start(intervalID: UUID(), kind: .work), at: 200)
        }
        let original = ledger.entries
        try append(&ledger, .correct(intervalID: id, start: clock(70).utc, end: clock(130).utc, reason: "재시작 전 실제 작업"), at: 220)
        #expect(Array(ledger.entries.prefix(2)) == original)
        #expect(try ledger.projection().minutes(for: workflow, kind: .work) == 1)
        #expect(try ledger.projection().intervals.first?.corrections.count == 1)
        let restored = try JSONDecoder().decode(WorkflowHumanLedger.self, from: JSONEncoder().encode(ledger))
        #expect(try restored.projection() == ledger.projection())
    }

    @Test func humanCorrectionsRejectOverlapForeignIDsAndMissingReasons() throws {
        var ledger = WorkflowHumanLedger()
        let first = UUID(), second = UUID(), other = UUID()
        try append(&ledger, .start(intervalID: first, kind: .work), at: 10)
        try append(&ledger, .stop(intervalID: first), at: 50)
        try append(&ledger, .start(intervalID: second, kind: .work), at: 60, workflowID: other)
        try append(&ledger, .stop(intervalID: second), at: 100, workflowID: other)
        #expect(throws: WorkflowError.invalidValue) {
            try append(&ledger, .correct(intervalID: first, start: clock(20).utc, end: clock(80).utc, reason: "겹침"), at: 110)
        }
        #expect(throws: WorkflowError.invalidReference) { try append(&ledger, .stop(intervalID: first), at: 110, workflowID: other) }
        #expect(throws: WorkflowError.invalidValue) {
            try append(&ledger, .correct(intervalID: first, start: clock(20).utc, end: clock(40).utc, reason: " "), at: 110)
        }
        try append(&ledger, .correct(intervalID: first, start: clock(20).utc, end: clock(20).utc, reason: "잘못 켠 타이머"), at: 110)
        #expect(try ledger.projection().minutes(for: workflow, kind: .work) == 0)
    }

    @Test func humanCommandsAreIdempotentAndStaleRevisionsCannotOverwrite() throws {
        let request = WorkflowHumanCommand(workflowID: workflow, expectedRevision: 0, action: .survey(.init(reuse: .undecided)))
        let ledger = try WorkflowHumanLedger().appending(request, at: clock(10))
        #expect(try ledger.appending(request, at: clock(20)) == ledger)
        #expect(throws: WorkflowError.conflict) {
            try ledger.appending(.init(workflowID: workflow, expectedRevision: 0, action: .survey(.init(satisfaction: 5))), at: clock(30))
        }
    }

    @Test func humanWallClockJumpAndFutureCorrectionStayUnconfirmed() throws {
        var ledger = WorkflowHumanLedger()
        let id = UUID()
        try append(&ledger, .start(intervalID: id, kind: .work), at: 100)
        ledger = try ledger.appending(.init(workflowID: workflow, expectedRevision: 1, action: .stop(intervalID: id)),
            at: .init(utc: clock(300).utc, epoch: epoch, monotonicSeconds: 120))
        #expect(try ledger.projection().minutes(for: workflow, kind: .work) == nil)
        #expect(throws: WorkflowError.invalidValue) {
            try append(&ledger, .correct(intervalID: id, start: clock(100).utc, end: clock(500).utc, reason: "미래 구간"), at: 400)
        }
        #expect(throws: WorkflowError.invalidValue) {
            try append(&ledger, .correct(intervalID: id, start: clock(200).utc, end: clock(100).utc, reason: "역전"), at: 400)
        }
        try append(&ledger, .correct(intervalID: id, start: clock(100).utc, end: clock(120).utc, reason: "시계 변경 중 실제 작업"), at: 400)
        #expect(try ledger.projection().minutes(for: workflow, kind: .work) == 1.0 / 3.0)
    }

    @Test func humanCorrectionDoesNotOverlapAnActiveTimerAndSurveyHistoryIsImmutable() throws {
        var ledger = WorkflowHumanLedger()
        let id = UUID()
        try append(&ledger, .start(intervalID: id, kind: .work), at: 10)
        try append(&ledger, .stop(intervalID: id), at: 20)
        try append(&ledger, .start(intervalID: UUID(), kind: .work), at: 30, workflowID: UUID())
        #expect(throws: WorkflowError.invalidValue) {
            try append(&ledger, .correct(intervalID: id, start: clock(10).utc, end: clock(40).utc, reason: "겹친 작업"), at: 50)
        }
        try append(&ledger, .survey(.init(satisfaction: 5, managementBurden: 1, reuse: .yes)), at: 60)
        let original = ledger.entries.last
        try append(&ledger, .survey(.init()), at: 70)
        #expect(try ledger.projection().surveys.first == original)
        #expect(try ledger.projection().survey(for: workflow) == .init())
        #expect(throws: WorkflowError.conflict) {
            try ledger.appending(.init(id: original!.command.id, workflowID: workflow, expectedRevision: 3,
                action: .survey(.init(satisfaction: 2))), at: clock(80))
        }
        let corrupt = WorkflowHumanLedger(entries: Array(ledger.entries.dropFirst()))
        #expect(throws: WorkflowError.invalidValue) { try corrupt.projection() }
    }
}
