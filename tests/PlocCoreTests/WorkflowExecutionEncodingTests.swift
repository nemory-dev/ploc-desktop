import Foundation
import Testing
@testable import PlocCore

struct WorkflowExecutionEncodingTests {
    private let ids = (1...3).map { UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", $0))! }

    @Test func executionRoundTripPreservesOriginalSetEncodingAndHashes() throws {
        let value = WorkflowExecutionState(planID: UUID(), startedAt: Date(timeIntervalSince1970: 0), policy: .init())
        let encoded = try WorkflowDigest.encode(value)
        for order in [ids, ids.reversed(), [ids[1], ids[2], ids[0]], [ids[1], ids[0], ids[2]]] {
            var json = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
            for key in ["invalidatedAttemptIDs", "retryAuthorizedAttemptIDs", "timedOutAttemptIDs"] { json[key] = order.map(\.uuidString) }
            let legacy = try JSONSerialization.data(withJSONObject: json, options: [.sortedKeys, .withoutEscapingSlashes])
            for _ in 0..<3 {
                let decoded = try JSONDecoder().decode(WorkflowExecutionState.self, from: legacy)
                let roundTrip = try WorkflowDigest.encode(decoded)
                #expect(roundTrip == legacy)
                #expect(WorkflowDigest.hash(roundTrip) == WorkflowDigest.hash(legacy))
            }
        }
    }

    @Test func newlyChangedExecutionSetsEncodeDeterministicallyWithoutChangingEquality() throws {
        var value = WorkflowExecutionState(planID: UUID(), startedAt: Date(timeIntervalSince1970: 0), policy: .init())
        for _ in 0..<12 {
            value.invalidatedAttemptIDs = Set(ids)
            value.retryAuthorizedAttemptIDs = Set(ids.reversed())
            value.timedOutAttemptIDs = Set([ids[1], ids[2], ids[0]])
            let bytes = try WorkflowDigest.encode(value)
            let object = try #require(JSONSerialization.jsonObject(with: bytes) as? [String: Any])
            for key in ["invalidatedAttemptIDs", "retryAuthorizedAttemptIDs", "timedOutAttemptIDs"] {
                #expect(object[key] as? [String] == ids.map(\.uuidString))
            }
            #expect(try JSONDecoder().decode(WorkflowExecutionState.self, from: bytes) == value)
        }
    }

    @Test func decodedSetMutationSortsOnlyChangedFieldAndRejectsDuplicateIdentities() throws {
        let initial = WorkflowExecutionState(planID: UUID(), startedAt: Date(timeIntervalSince1970: 0), policy: .init())
        var object = try #require(JSONSerialization.jsonObject(with: WorkflowDigest.encode(initial)) as? [String: Any])
        object["invalidatedAttemptIDs"] = [ids[2], ids[0]].map(\.uuidString)
        object["retryAuthorizedAttemptIDs"] = ids.reversed().map(\.uuidString)
        let original = try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys, .withoutEscapingSlashes])
        var decoded = try JSONDecoder().decode(WorkflowExecutionState.self, from: original)
        decoded.invalidatedAttemptIDs.insert(ids[1])
        let changed = try #require(JSONSerialization.jsonObject(with: WorkflowDigest.encode(decoded)) as? [String: Any])
        #expect(changed["invalidatedAttemptIDs"] as? [String] == ids.map(\.uuidString))
        #expect(changed["retryAuthorizedAttemptIDs"] as? [String] == ids.reversed().map(\.uuidString))
        var same = initial
        same.invalidatedAttemptIDs = Set(ids); same.retryAuthorizedAttemptIDs = Set(ids)
        #expect(decoded == same)
        for key in ["invalidatedAttemptIDs", "retryAuthorizedAttemptIDs", "timedOutAttemptIDs"] {
            var damaged = object; damaged[key] = [ids[0], ids[0]].map(\.uuidString)
            let bytes = try JSONSerialization.data(withJSONObject: damaged)
            #expect(throws: DecodingError.self) { try JSONDecoder().decode(WorkflowExecutionState.self, from: bytes) }
        }
    }
}
