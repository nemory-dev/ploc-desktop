import Foundation
import Testing
@testable import PlocCore

struct ComparisonModelsTests {
    @Test func digestUsesLengthFramingAndUTF8OrderingWithoutLocalProvenance() throws {
        #expect(ComparisonDigest.framed([Data("ab".utf8), Data("c".utf8)])
            != ComparisonDigest.framed([Data("a".utf8), Data("bc".utf8)]))
        let a = file("가.swift", "한글\r\n"), b = file("A.swift", "one\n")
        let first = input(files: [a, b], root: "/synthetic/first", date: .distantPast)
        let second = input(files: [b, a], root: "/synthetic/second", date: .distantFuture)
        #expect(first.snapshotID == second.snapshotID)
        #expect(first.inputID == second.inputID)
        #expect(first.inputID != input(files: [a, b], question: "다른 질문").inputID)
        #expect(first.snapshotID != input(files: [a, b], commit: String(repeating: "b", count: 40)).snapshotID)
        let base = ComparisonPlan(input: first)
        #expect(base.digest != ComparisonPlan(input: first, codex: .init(slot: .codex, model: .explicit("chosen"))).digest)
        #expect(base.digest != ComparisonPlan(input: first, claude: .init(slot: .claude, effort: .explicit("xhigh"))).digest)
        #expect(base.digest != ComparisonPlan(input: first, timeoutSeconds: 60).digest)
        #expect(base.digest != ComparisonPlan(input: first, policyVersion: "other").digest)
    }

    @Test func candidateNormalizationIsTotalAndRejectsEveryFailureAndToolAttempt() {
        for state in ComparisonExecutionState.allCases {
            for reason in ComparisonFailureReason.allCases {
                for tool in ComparisonToolObservation.allCases {
                    var candidate = usable(.codex)
                    candidate.execution = state; candidate.failure = reason; candidate.toolObservation = tool
                    if state.isActive { #expect(candidate.category == .active) }
                    else if state == .unknown { #expect(candidate.category == .unresolved) }
                    else if state == .cancelled { #expect(candidate.category == .cancelled) }
                    else { #expect(candidate.category == .failed) }
                    #expect(!candidate.isUsable)
                }
            }
        }
        for state in [ComparisonExecutionState.queued, .preparing, .running, .stopping] {
            var candidate = usable(.codex); candidate.execution = state
            #expect(candidate.category == .active)
        }
        var unknown = usable(.codex); unknown.execution = .unknown; unknown.processResolved = true
        #expect(unknown.category == .resolvedUnknown)
    }

    @Test func explicitSelectionsRequireExactReportedBytesWhileDefaultsRemainUnknown() {
        var candidate = usable(.codex)
        #expect(candidate.selectionVerified)
        #expect(candidate.effectiveModel == nil)
        candidate.spec.model = .explicit("selected")
        #expect(!candidate.selectionVerified)
        candidate.effectiveModel = "other"; #expect(!candidate.selectionVerified)
        candidate.effectiveModel = "selected"; #expect(candidate.selectionVerified)
        candidate.spec.effort = .explicit("xhigh"); #expect(!candidate.selectionVerified)
        candidate.effectiveEffort = "xhigh"; #expect(candidate.selectionVerified)
        candidate.spec.model = .explicit("é"); candidate.effectiveModel = "e\u{301}"
        #expect(!candidate.selectionVerified)
        candidate.capabilityAttested = false; #expect(!candidate.isUsable)
    }

    @Test func completedTransportAloneNeverMakesAnIncompleteOrInvalidAnswerUsable() throws {
        for format in [ComparisonFormatState.pending, .invalid, .responseUnconfirmed] {
            var value = usable(.codex); value.format = format
            #expect(value.category == .failed)
        }
        for coverage in [ComparisonCoverage.missing, .partial] {
            var value = usable(.codex); value.coverage = coverage
            #expect(value.category == .failed)
        }
        var value = usable(.codex); value.responseHash = ""
        #expect(!value.isUsable)
        value = usable(.codex); value.attestationIdentity = nil
        #expect(!value.isUsable)
        value = usable(.codex); value.spec.model = .explicit(""); value.effectiveModel = ""
        #expect(!value.isUsable)
        value = usable(.codex); value.claimIDs = ["c1", "c1"]
        #expect(!value.isUsable)
        let original = record(usable(.codex), usable(.claude))
        let decoded = try JSONDecoder().decode(ComparisonRecord.self, from: JSONEncoder().encode(original))
        #expect(decoded.codex.id == original.codex.id)
        #expect(decoded.claude.id == original.claude.id)
        #expect(decoded.codex.id != decoded.claude.id)
        #expect(ComparisonProjection.derive(record: decoded).availability == .comparable)
    }

    @Test func allFortyNineCombinationsMatchTheIndependentOracleAndDecisionRules() {
        let categories = ComparisonCandidateCategory.allCases
        let oracle: [[ComparisonAvailability]] = [
            [.comparable, .comparable, .degraded, .degraded, .unknown, .unknown, .running],
            [.comparable, .comparable, .degraded, .degraded, .unknown, .unknown, .running],
            [.degraded, .degraded, .unavailable, .unavailable, .unknown, .unknown, .running],
            [.degraded, .degraded, .unavailable, .cancelled, .unknown, .unknown, .running],
            [.unknown, .unknown, .unknown, .unknown, .unknown, .unknown, .unknown],
            [.unknown, .unknown, .unknown, .unknown, .unknown, .unknown, .unknown],
            [.running, .running, .running, .running, .unknown, .unknown, .running]
        ]
        for (i, left) in categories.enumerated() {
            for (j, right) in categories.enumerated() {
                let record = record(candidate(left, .codex), candidate(right, .claude))
                let result = ComparisonProjection.derive(record: record)
                #expect(result.availability == oracle[i][j])
                let reversed = ComparisonProjection.derive(record: self.record(candidate(right, .codex), candidate(left, .claude)))
                #expect(result.availability == reversed.availability)
                #expect(result.allowedChoices == reversed.allowedChoices)
                if [left, right].contains(.active) || [left, right].contains(.unresolved) {
                    #expect(result.allowedChoices.isEmpty)
                } else if [left, right].contains(.resolvedUnknown) {
                    #expect(result.allowedChoices == [.deferDecision])
                } else {
                    #expect(result.allowedChoices.contains(.adoptCodex) == (i < 2 && j < 2))
                    #expect(result.allowedChoices.contains(.partial) == (left == .findings || right == .findings))
                }
                for state in [ComparisonInputState.missing, .corrupt] {
                    #expect(ComparisonProjection.derive(record: record, inputState: state).allowedChoices.isEmpty)
                }
                #expect(ComparisonProjection.derive(record: record, outputCorrupt: true).allowedChoices.isEmpty)
                #expect(ComparisonProjection.derive(record: record, storageBlocked: true).allowedChoices.isEmpty)
            }
        }
    }

    @Test func driftDoesNotReplaceAvailabilityAndValidAbstentionIsUsable() {
        var value = record(usable(.codex), usable(.claude))
        value.drift = .changed
        #expect(ComparisonProjection.derive(record: value).availability == .comparable)
        #expect(ComparisonProjection.derive(record: value).drift == .changed)
        value.codex.outcome = .abstain; value.codex.claimIDs = []
        value.claude.outcome = .noFindings; value.claude.claimIDs = []
        let projection = ComparisonProjection.derive(record: value)
        #expect(projection.usableCount == 2)
        #expect(projection.allowedChoices == [.adoptCodex, .adoptClaude, .reject, .deferDecision])
        value.claude.execution = .failed; value.claude.failure = .timeout
        #expect(ComparisonProjection.derive(record: value).availability == .degraded)
        #expect(ComparisonProjection.derive(record: value).allowedChoices == [.reject, .deferDecision])
    }

    private func file(_ path: String, _ body: String) -> ComparisonInputFile {
        .init(path: path, mode: "100644", blobOID: String(repeating: "c", count: 40), bytes: Data(body.utf8))
    }
    private func input(files: [ComparisonInputFile] = [], root: String = "/synthetic/repo", date: Date = .distantPast,
                       question: String = "중복 실행 위험은?", commit: String = String(repeating: "a", count: 40)) -> ComparisonInput {
        .init(commitOID: commit, files: files, question: question, criteria: "실패 시 재전송", sourceRoot: root, capturedAt: date)
    }
    private func usable(_ slot: ComparisonSlot) -> ComparisonAttempt {
        var value = ComparisonAttempt(spec: .init(slot: slot))
        value.execution = .exited; value.format = .valid; value.coverage = .complete
        value.capabilityAttested = true; value.attestationIdentity = "synthetic-policy"
        value.responseHash = ComparisonDigest.hash(Data("synthetic response".utf8))
        value.outcome = .findings; value.claimIDs = ["c1"]
        return value
    }
    private func candidate(_ category: ComparisonCandidateCategory, _ slot: ComparisonSlot) -> ComparisonAttempt {
        var value = usable(slot)
        switch category {
        case .findings: break
        case .noClaims: value.outcome = .abstain; value.claimIDs = []
        case .failed: value.execution = .failed; value.failure = .auth
        case .cancelled: value.execution = .cancelled
        case .unresolved: value.execution = .unknown
        case .resolvedUnknown: value.execution = .unknown; value.processResolved = true
        case .active: value.execution = .running
        }
        return value
    }
    private func record(_ codex: ComparisonAttempt, _ claude: ComparisonAttempt) -> ComparisonRecord {
        ComparisonRecord(plan: ComparisonPlan(input: input()), codex: codex, claude: claude)
    }
}
