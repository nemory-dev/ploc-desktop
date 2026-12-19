import Foundation
import Testing
@testable import PlocCore

struct WorkflowCommonHumanMeasurementTests {
    let epoch = UUID(), workflow = UUID()
    let block = WorkflowHumanCommonBlock(studyID: UUID(), blockID: UUID())
    func clock(_ seconds: Double, epoch: UUID? = nil) -> WorkflowClockSample {
        .init(utc: Date(timeIntervalSince1970: seconds), epoch: epoch ?? self.epoch, monotonicSeconds: seconds)
    }
    func append(_ ledger: inout WorkflowHumanLedger, _ action: WorkflowHumanAction, at seconds: Double,
                common: Bool = false, workflowID: UUID? = nil, epoch: UUID? = nil) throws {
        ledger = try ledger.appending(.init(workflowID: workflowID ?? workflow, expectedRevision: ledger.revision,
            action: action, commonBlock: common ? block : nil), at: clock(seconds, epoch: epoch))
    }
    @Test func commonTimeDoesNotBecomeP7ExclusiveWorkAndPreservesScope() throws {
        let workflow = UUID(), study = UUID(), block = UUID(), interval = UUID(), epoch = UUID()
        let original = WorkflowHumanCommand(workflowID: workflow, expectedRevision: 0,
            action: .start(intervalID: interval, kind: .work))
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(original)) as? [String: Any])
        json["commonBlock"] = ["studyID": study.uuidString, "blockID": block.uuidString]
        let scoped = try JSONDecoder().decode(WorkflowHumanCommand.self, from: JSONSerialization.data(withJSONObject: json))
        let start = WorkflowClockSample(utc: Date(timeIntervalSince1970: 60), epoch: epoch, monotonicSeconds: 60)
        let end = WorkflowClockSample(utc: Date(timeIntervalSince1970: 180), epoch: epoch, monotonicSeconds: 180)
        let ledger = try WorkflowHumanLedger().appending(scoped, at: start).appending(
            .init(workflowID: workflow, expectedRevision: 1, action: .stop(intervalID: interval)), at: end)
        #expect(try ledger.projection().minutes(for: workflow, kind: .work) == nil)
        let encoded = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(scoped)) as? [String: Any])
        #expect((encoded["commonBlock"] as? [String: String])?["blockID"] == block.uuidString)
    }

    @Test func commonAndExclusiveTimersShareOneOverlapGuardIncludingCorrections() throws {
        var ledger = WorkflowHumanLedger()
        let common = UUID(), exclusive = UUID(), other = UUID()
        try append(&ledger, .start(intervalID: common, kind: .work), at: 60, common: true)
        #expect(throws: WorkflowError.invalidTransition) {
            try append(&ledger, .start(intervalID: exclusive, kind: .work), at: 90, workflowID: other)
        }
        try append(&ledger, .stop(intervalID: common), at: 180)
        try append(&ledger, .start(intervalID: exclusive, kind: .work), at: 180, workflowID: other)
        #expect(throws: WorkflowError.invalidValue) {
            try append(&ledger, .correct(intervalID: common, start: clock(60).utc, end: clock(200).utc, reason: "겹침"), at: 220)
        }
        try append(&ledger, .stop(intervalID: exclusive), at: 240, workflowID: other)
        #expect(throws: WorkflowError.invalidValue) {
            try append(&ledger, .correct(intervalID: exclusive, start: clock(120).utc, end: clock(240).utc, reason: "공통과 겹침"),
                at: 250, workflowID: other)
        }
        let projection = try ledger.projection()
        #expect(projection.commonMinutes(for: block) == 2)
        #expect(projection.minutes(for: workflow, kind: .work) == nil)
        #expect(projection.minutes(for: other, kind: .work) == 1)
        #expect(projection.commonMinutes(for: .init(studyID: UUID(), blockID: block.blockID)) == nil)
    }

    @Test func commonTimerRestartNeedsCorrectionAndDoesNotReclassifyOriginalTime() throws {
        var ledger = WorkflowHumanLedger()
        let id = UUID()
        try append(&ledger, .start(intervalID: id, kind: .work), at: 60, common: true)
        try append(&ledger, .stop(intervalID: id), at: 180, epoch: UUID())
        #expect(try ledger.projection().commonMinutes(for: block) == nil)
        #expect(throws: WorkflowError.invalidTransition) {
            try append(&ledger, .start(intervalID: UUID(), kind: .work), at: 190)
        }
        let original = ledger.entries
        try append(&ledger, .correct(intervalID: id, start: clock(70).utc, end: clock(130).utc, reason: "재시작 보정"), at: 200)
        #expect(Array(ledger.entries.prefix(2)) == original)
        let restored = try JSONDecoder().decode(WorkflowHumanLedger.self, from: JSONEncoder().encode(ledger))
        #expect(try restored.projection().commonMinutes(for: block) == 1)
        #expect(try restored.projection().minutes(for: workflow, kind: .work) == nil)
        #expect(try restored.projection().intervals.first?.commonBlock == block)
    }

    @Test func scopeCannotBeAddedToSetupStopCorrectionOrSurveyAndLegacyEncodingStaysAbsent() throws {
        let actions: [WorkflowHumanAction] = [.start(intervalID: UUID(), kind: .setup), .stop(intervalID: UUID()),
            .correct(intervalID: UUID(), start: clock(10).utc, end: clock(20).utc, reason: "변경"), .survey(.init())]
        for action in actions {
            #expect(throws: WorkflowError.invalidValue) {
                try WorkflowHumanLedger().appending(.init(workflowID: workflow, expectedRevision: 0,
                    action: action, commonBlock: block), at: clock(60))
            }
        }
        let legacy = WorkflowHumanCommand(workflowID: workflow, expectedRevision: 0, action: .survey(.init()))
        let encoded = try WorkflowDigest.encode(legacy)
        #expect(!String(decoding: encoded, as: UTF8.self).contains("commonBlock"))
        #expect(try WorkflowDigest.encode(JSONDecoder().decode(WorkflowHumanCommand.self, from: encoded)) == encoded)
    }
}
