import CryptoKit
import Foundation
import PlocRuntimeProtocol
import Testing

@Suite struct RemoteWorkspaceContractTests {
    private var fixtures: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("fixtures/runtime-wire")
    }
    private func data(_ name: String) throws -> Data { try Data(contentsOf: fixtures.appendingPathComponent(name)) }
    @Test func receiptMetadataSurvivesCodableAndLegacyStillDecodes() throws {
        let bytes = try data("shared-workspace-receipt.json")
        let receipt = try JSONDecoder().decode(RuntimeReceipt.self, from: bytes)
        let encoded = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(receipt)) as? [String: Any])
        #expect(encoded["payloadHashScheme"] as? String == "epochKeyed")
        #expect(encoded["commandKind"] as? String == "answerApproval")
        #expect(encoded["acceptedServiceEpoch"] as? String == "00000000-0000-0000-0000-000000000002")
        var legacy = try #require(JSONSerialization.jsonObject(with: bytes) as? [String: Any])
        for key in ["payloadHashScheme", "commandKind", "acceptedServiceEpoch"] { legacy.removeValue(forKey: key) }
        _ = try JSONDecoder().decode(RuntimeReceipt.self, from: JSONSerialization.data(withJSONObject: legacy))
    }
    @Test func allSharedErrorCodesAreExplicit() throws {
        let errors = try #require(JSONSerialization.jsonObject(with: data("shared-workspace-errors.json")) as? [[String: [String: String]]])
        #expect(errors.count == 17)
        for error in errors { let code = try #require(error["error"]?["code"]); #expect(RuntimeFailure(rawValue: code) != nil) }
    }
    @Test func accessEnvelopeNeverChangesInternalCommandDigest() throws {
        var object = try #require(JSONSerialization.jsonObject(with: data("shared-workspace-command.json")) as? [String: Any])
        let before = try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
        let command = try JSONDecoder().decode(RuntimeCommand.self, from: JSONSerialization.data(withJSONObject: try #require(object["command"])))
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
        let digest = SHA256.hash(data: try encoder.encode(command))
        object["accessGeneration"] = UUID().uuidString
        let changed = try JSONDecoder().decode(RuntimeCommand.self, from: JSONSerialization.data(withJSONObject: try #require(object["command"])))
        let changedDigest = SHA256.hash(data: try encoder.encode(changed))
        #expect(digest == changedDigest)
        let changedBody = try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
        #expect(SHA256.hash(data: before) != SHA256.hash(data: changedBody))
    }
}

extension RemoteWorkspaceContractTests {
    @Test func typedAdmissionDistinguishesBeforeBodyFromTransactionFailure() throws {
        var bodies = 0
        #expect(throws: RuntimeAdmissionDenied.accessChanged) {
            try ContractAdmission(denied: true).commit { bodies += 1; throw RuntimeFailure.storageBlocked }
        }
        #expect(bodies == 0)
        #expect(throws: RuntimeFailure.storageBlocked) {
            try ContractAdmission(denied: false).commit { bodies += 1; throw RuntimeFailure.storageBlocked }
        }
        #expect(bodies == 1)
    }
    @Test func quotaDecisionTableReservesResponsesAndOwnedControl() throws {
        struct Row: Decodable { let runs: Int; let receipts: Int; let approvals: Int; let approvalBytes: Int; let canStart: Bool }
        let rows = try JSONDecoder().decode([Row].self, from: data("shared-workspace-quota.json"))
        for row in rows {
            #expect(RuntimeSharedWorkspaceLimits.permitsNewRun(runCount: row.runs, receiptCount: row.receipts,
                approvalCount: row.approvals, approvalBytes: row.approvalBytes) == row.canStart)
        }
        #expect(RuntimeSharedWorkspaceLimits.receiptHardLimit - RuntimeSharedWorkspaceLimits.newRunReceiptThreshold == 32)
        #expect(RuntimeSharedWorkspaceLimits.controlReceiptHardLimit == 512)
    }
    @Test func unknownCodeAndAcceptanceAreUncertain() throws {
        for json in [#"{"error":{"code":"future","acceptance":"rejectedBeforeCommit"}}"#,
                     #"{"error":{"code":"staleRevision"}}"#,
                     #"{"error":{"code":"staleRevision","acceptance":"future"}}"#] {
            let value = try JSONDecoder().decode(RuntimeErrorEnvelope.self, from: Data(json.utf8))
            #expect(value.error.acceptance == .uncertain)
        }
        #expect(try JSONDecoder().decode(RuntimeErrorEnvelope.self, from: data("shared-workspace-error.json")).error.acceptance == .rejectedBeforeCommit)
    }
    @Test func opaqueReceiptRequiresExactTupleAcrossEpochChange() throws {
        let receipt = try JSONDecoder().decode(RuntimeReceipt.self, from: data("shared-workspace-receipt.json"))
        func binding(epoch: UUID, command: UUID, run: UUID, approval: UUID?, kind: RuntimeCommand.Kind = .answerApproval) -> RuntimeReceiptExpectation {
            .init(commandID: command, runID: run, kind: kind, approvalID: approval, acceptedServiceEpoch: epoch, scheme: .epochKeyed, payloadHash: nil)
        }
        let epoch = try #require(receipt.acceptedServiceEpoch)
        #expect(binding(epoch: epoch, command: receipt.commandID, run: receipt.runID, approval: receipt.approvalID).matches(receipt))
        #expect(!binding(epoch: UUID(), command: receipt.commandID, run: receipt.runID, approval: receipt.approvalID).matches(receipt))
        #expect(!binding(epoch: epoch, command: UUID(), run: receipt.runID, approval: receipt.approvalID).matches(receipt))
        #expect(!binding(epoch: epoch, command: receipt.commandID, run: UUID(), approval: receipt.approvalID).matches(receipt))
        #expect(!binding(epoch: epoch, command: receipt.commandID, run: receipt.runID, approval: UUID()).matches(receipt))
        #expect(!binding(epoch: epoch, command: receipt.commandID, run: receipt.runID, approval: receipt.approvalID, kind: .interruptRun).matches(receipt))
    }
    @Test func mobileDTOIsExplicitAndContainsOnlyOriginalGoal() throws {
        let frame = try JSONDecoder().decode(RuntimeMobileFrame.self, from: data("shared-workspace-state.json"))
        #expect(frame.access.actions == ["read", "respond", "interrupt"])
        #expect(frame.snapshot.runs.first?.goal == "한글 / 🧪 원래 목표")
        #expect(frame.handshake.capabilities.contains(.receiptHashSchemesV1))
        let old = try data("client-state.json")
        #expect(throws: (any Error).self) { try JSONDecoder().decode(RuntimeMobileFrame.self, from: old) }
    }
}
private struct ContractAdmission: RuntimeCommandAdmission {
    let denied: Bool
    func commit(_ body: () throws -> RuntimeReceipt) throws -> RuntimeReceipt {
        if denied { throw RuntimeAdmissionDenied.accessChanged }
        return try body()
    }
}
