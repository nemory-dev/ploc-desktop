import Foundation
import Testing
import PlocRuntimeProtocol
import PlocRuntime

@Test func approvalWireIDsKeepJSONTypeAndRejectBooleanOrFraction() throws {
    let decoder = JSONDecoder()
    let number = try decoder.decode(RuntimeWireID.self, from: Data("0".utf8))
    let string = try decoder.decode(RuntimeWireID.self, from: Data("\"0\"".utf8))
    #expect(number != string)
    #expect(try JSONEncoder().encode(number) == Data("0".utf8))
    #expect(try JSONEncoder().encode(string) == Data("\"0\"".utf8))
    for invalid in ["true", "null", "1.5", "{}", "[]"] {
        #expect(throws: Error.self) { try decoder.decode(RuntimeWireID.self, from: Data(invalid.utf8)) }
    }
}

@Test func mobileAndEngineUseTheSameVersionedFixtureAndScope() throws {
    struct Fixture: Decodable { let handshake: RuntimeHandshake; let snapshot: RuntimeSnapshot; let approvals: [RuntimeApproval] }
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    let value = try JSONDecoder().decode(Fixture.self, from: Data(contentsOf: root.appendingPathComponent("fixtures/runtime-wire/client-state.json")))
    let approval = try #require(value.approvals.first)
    #expect(approval.scope.storageID == value.snapshot.storageID)
    #expect(approval.scope.workspaceID == value.snapshot.workspaceID)
    #expect(approval.scope.serviceEpoch == value.handshake.serviceEpoch)
    #expect(approval.scope.runGeneration == value.snapshot.runs.first?.generation)
    #expect(approval.scope.wireID == .integer(0))
    let params = Data(#"{"command":"printf SYNTHETIC","cwd":"/synthetic","threadId":"synthetic-thread","turnId":"synthetic-turn"}"#.utf8)
    #expect(try RuntimeApprovalHash.target(method: approval.scope.method, canonicalParams: params) == approval.scope.targetHash)
}
