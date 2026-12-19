import Foundation

/// Local attribution only. The store verifies the immutable preregistration and block start.
public struct WorkflowHumanCommonBlock: Codable, Equatable, Sendable {
    public let studyID: UUID
    public let blockID: UUID
    public init(studyID: UUID, blockID: UUID) { self.studyID = studyID; self.blockID = blockID }
}

public struct WorkflowHumanSnapshot: Equatable, Sendable {
    public let workflowID: UUID
    public let ledger: WorkflowHumanLedger
    public let sampledAt: WorkflowClockSample
    public let commonBlock: WorkflowHumanCommonBlock?
    public init(workflowID: UUID, ledger: WorkflowHumanLedger, sampledAt: WorkflowClockSample,
                commonBlock: WorkflowHumanCommonBlock? = nil) {
        self.workflowID = workflowID; self.ledger = ledger; self.sampledAt = sampledAt
        self.commonBlock = commonBlock
    }
}

public enum WorkflowHumanTimeKind: String, Codable, Sendable { case work, setup }
public enum WorkflowReuseIntention: String, Codable, Sendable { case yes, no, undecided }
public struct WorkflowHumanSurvey: Codable, Equatable, Sendable {
    public let satisfaction: Int?
    public let managementBurden: Int?
    public let reuse: WorkflowReuseIntention?
    public init(satisfaction: Int? = nil, managementBurden: Int? = nil, reuse: WorkflowReuseIntention? = nil) {
        self.satisfaction = satisfaction; self.managementBurden = managementBurden; self.reuse = reuse
    }
}
public enum WorkflowHumanAction: Codable, Equatable, Sendable {
    case start(intervalID: UUID, kind: WorkflowHumanTimeKind)
    case stop(intervalID: UUID)
    case correct(intervalID: UUID, start: Date, end: Date, reason: String)
    case survey(WorkflowHumanSurvey)
}
public struct WorkflowHumanCommand: Codable, Equatable, Sendable {
    public let id: UUID
    public let workflowID: UUID
    public let expectedRevision: Int
    public let action: WorkflowHumanAction
    /// Set only on a common work interval's start. Stop/correction retain the original scope.
    public let commonBlock: WorkflowHumanCommonBlock?
    public init(id: UUID = UUID(), workflowID: UUID, expectedRevision: Int, action: WorkflowHumanAction,
                commonBlock: WorkflowHumanCommonBlock? = nil) {
        self.id = id; self.workflowID = workflowID; self.expectedRevision = expectedRevision; self.action = action
        self.commonBlock = commonBlock
    }
}
public struct WorkflowHumanEntry: Codable, Equatable, Sendable {
    public let command: WorkflowHumanCommand
    public let timestamp: WorkflowClockSample
    public let actor: String
}
public struct WorkflowHumanInterval: Equatable, Sendable, Identifiable {
    public let id: UUID
    public let workflowID: UUID
    public let kind: WorkflowHumanTimeKind
    public let start: WorkflowClockSample
    public var commonBlock: WorkflowHumanCommonBlock? = nil
    public var end: WorkflowClockSample?
    public var corrections: [WorkflowHumanEntry] = []
    public var effectiveStart: Date
    public var effectiveEnd: Date?
    public var seconds: Double?
}
public struct WorkflowHumanProjection: Equatable, Sendable {
    public var intervals: [WorkflowHumanInterval] = []
    public var surveys: [WorkflowHumanEntry] = []
    public var active: WorkflowHumanInterval? { intervals.first { $0.end == nil } }
    public func survey(for id: UUID) -> WorkflowHumanSurvey? {
        guard let entry = surveys.last(where: { $0.command.workflowID == id }), case .survey(let value) = entry.command.action else { return nil }
        return value
    }
    /// Recorded intervals only. This is not an assertion that the user captured every minute.
    public func minutes(for id: UUID, kind: WorkflowHumanTimeKind) -> Double? {
        minutes(intervals.filter { $0.workflowID == id && $0.kind == kind && $0.commonBlock == nil })
    }
    public func commonMinutes(for block: WorkflowHumanCommonBlock) -> Double? {
        minutes(intervals.filter { $0.commonBlock == block })
    }
    private func minutes(_ values: [WorkflowHumanInterval]) -> Double? {
        guard !values.isEmpty, values.allSatisfy({ $0.seconds != nil }) else { return nil }
        let seconds = values.compactMap(\.seconds).reduce(0, +)
        return seconds.isFinite ? seconds / 60 : nil
    }
}
public struct WorkflowHumanLedger: Codable, Equatable, Sendable {
    public let entries: [WorkflowHumanEntry]
    public var revision: Int { entries.count }
    public init(entries: [WorkflowHumanEntry] = []) { self.entries = entries }
    public func projection() throws -> WorkflowHumanProjection {
        var result = WorkflowHumanProjection(), ids = Set<UUID>()
        for (index, entry) in entries.enumerated() {
            let command = entry.command, clock = entry.timestamp
            guard command.expectedRevision == index, ids.insert(command.id).inserted, entry.actor == "localUser",
                  clock.utc.timeIntervalSince1970.isFinite, clock.monotonicSeconds.isFinite, clock.monotonicSeconds >= 0
            else { throw WorkflowError.invalidValue }
            if command.commonBlock != nil {
                guard case .start(_, .work) = command.action else { throw WorkflowError.invalidValue }
            }
            switch command.action {
            case .survey(let survey):
                guard [survey.satisfaction, survey.managementBurden].compactMap({ $0 }).allSatisfy({ (1...5).contains($0) })
                else { throw WorkflowError.invalidValue }
                result.surveys.append(entry)
            case .start(let id, let kind):
                guard result.active == nil, result.intervals.allSatisfy({ $0.seconds != nil }) else { throw WorkflowError.invalidTransition }
                guard !result.intervals.contains(where: { $0.id == id }) else { throw WorkflowError.invalidReference }
                guard result.intervals.allSatisfy({ $0.effectiveEnd.map { $0 <= clock.utc } == true }) else { throw WorkflowError.invalidValue }
                result.intervals.append(.init(id: id, workflowID: command.workflowID, kind: kind, start: clock,
                    commonBlock: command.commonBlock, effectiveStart: clock.utc))
            case .stop(let id):
                guard let i = result.intervals.firstIndex(where: { $0.id == id && $0.workflowID == command.workflowID })
                else { throw WorkflowError.invalidReference }
                guard result.intervals[i].end == nil else { throw WorkflowError.invalidTransition }
                result.intervals[i].end = clock
                let start = result.intervals[i].start
                // Cross-process epochs and wall-clock jumps cannot silently become human effort.
                if let duration = start.duration(to: clock), clock.utc >= start.utc,
                   abs(clock.utc.timeIntervalSince(start.utc) - duration) <= 2,
                   !Self.overlaps(start.utc, clock.utc, in: result.intervals, excluding: id) {
                    result.intervals[i].effectiveEnd = clock.utc
                    result.intervals[i].seconds = duration
                }
            case .correct(let id, let start, let end, let reason):
                guard let i = result.intervals.firstIndex(where: { $0.id == id && $0.workflowID == command.workflowID })
                else { throw WorkflowError.invalidReference }
                guard result.intervals[i].end != nil else { throw WorkflowError.invalidTransition }
                guard start.timeIntervalSince1970.isFinite, end.timeIntervalSince1970.isFinite,
                      start <= end, end <= clock.utc, end.timeIntervalSince(start).isFinite,
                      !reason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                      reason.utf8.count <= 4096, !reason.contains("\0"),
                      !Self.overlaps(start, end, in: result.intervals, excluding: id)
                else { throw WorkflowError.invalidValue }
                result.intervals[i].corrections.append(entry)
                result.intervals[i].effectiveStart = start; result.intervals[i].effectiveEnd = end
                result.intervals[i].seconds = end.timeIntervalSince(start)
            }
        }
        return result
    }
    public func appending(_ command: WorkflowHumanCommand, at timestamp: WorkflowClockSample) throws -> Self {
        _ = try projection()
        if let prior = entries.first(where: { $0.command.id == command.id }) {
            guard prior.command == command else { throw WorkflowError.conflict }
            return self
        }
        guard command.expectedRevision == revision else { throw WorkflowError.conflict }
        let next = Self(entries: entries + [.init(command: command, timestamp: timestamp, actor: "localUser")])
        _ = try next.projection()
        return next
    }
    private static func overlaps(_ start: Date, _ end: Date, in intervals: [WorkflowHumanInterval], excluding id: UUID) -> Bool {
        guard end > start else { return false }
        return intervals.contains {
            guard $0.id != id else { return false }
            if $0.end == nil { return end > $0.effectiveStart }
            guard let otherEnd = $0.effectiveEnd, otherEnd > $0.effectiveStart else { return false }
            return start < otherEnd && $0.effectiveStart < end
        }
    }
}
