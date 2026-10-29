import Foundation
import Testing
import PlocRuntimeProtocol
@testable import PlocRuntime

final class ApprovalTestSink: RuntimeApprovalSink, @unchecked Sendable {
    private let lock = NSLock()
    private var bytes = Data()
    private var capacity = Int.max
    private var open = true
    var output: Data { lock.withLock { bytes } }
    func limit(_ count: Int) { lock.withLock { capacity = count } }
    func write(_ data: Data) throws -> Int {
        try lock.withLock {
            guard open else { throw RuntimeFailure.connectionLost }
            let count = min(capacity, data.count)
            bytes.append(data.prefix(count)); capacity -= count
            return count
        }
    }
    func close() { lock.withLock { open = false } }
}

func approvalForTest() throws -> (RuntimeApproval, Data) {
    let params = Data(#"{"command":"printf SAFE","cwd":"/synthetic","threadId":"thread","turnId":"turn"}"#.utf8)
    let hash = try RuntimeApprovalHash.target(method: "item/commandExecution/requestApproval", canonicalParams: params)
    let scope = RuntimeApprovalScope(storageID: UUID(), serviceEpoch: UUID(), workspaceID: UUID(), taskID: UUID(),
        runID: UUID(), runGeneration: UUID(), providerConnectionGeneration: UUID(), providerSessionID: "thread",
        turnID: "turn", wireID: .integer(0), method: "item/commandExecution/requestApproval", targetHash: hash)
    return (.init(scope: scope, detail: "printf SAFE", expiresAt: Date().addingTimeInterval(600)), params)
}

@Suite(.serialized) struct CodexApprovalWriterTests {
    @Test func typedIDScopeAndPayloadAreCheckedAtFinalWriter() async throws {
        let (approval, params) = try approvalForTest()
        let sink = ApprovalTestSink()
        let writer = CodexApprovalWriter(sink: sink)
        try await writer.register(approval, canonicalParams: params)
        var wrong = approval.scope; wrong.wireID = .string("0")
        let stale = RuntimeApprovalAnswer(approvalID: approval.id, scope: wrong, allow: true)
        #expect(await writer.writeIfCurrent(stale, approval: approval, claimID: UUID()) == .notDispatched)
        #expect(sink.output.isEmpty)
        let answer = RuntimeApprovalAnswer(approvalID: approval.id, scope: approval.scope, allow: false)
        #expect(await writer.writeIfCurrent(answer, approval: approval, claimID: UUID()) == .written)
        let value = try #require(JSONSerialization.jsonObject(with: sink.output) as? [String: Any])
        #expect(value["id"] as? Int == 0)
        #expect((value["result"] as? [String: Any])?["decision"] as? String == "decline")
        let count = sink.output.count
        #expect(await writer.writeIfCurrent(answer, approval: approval, claimID: UUID()) == .notDispatched)
        #expect(sink.output.count == count)
    }

    @Test(arguments: [0, 5]) func invalidationDropsBlockedOrPartialFrameWithoutFlushing(_ prefix: Int) async throws {
        let (approval, params) = try approvalForTest()
        let sink = ApprovalTestSink(); sink.limit(prefix)
        let writer = CodexApprovalWriter(sink: sink)
        try await writer.register(approval, canonicalParams: params)
        let answer = RuntimeApprovalAnswer(approvalID: approval.id, scope: approval.scope, allow: true)
        let task = Task { await writer.writeIfCurrent(answer, approval: approval, claimID: UUID()) }
        while await writer.pendingCount == 0 { await Task.yield() }
        await writer.invalidate(runID: approval.scope.runID, generation: approval.scope.runGeneration)
        #expect(await task.value == (prefix == 0 ? .notDispatched : .unknown))
        sink.limit(10000)
        await writer.flush()
        #expect(sink.output.count == prefix)
    }

    @Test func forgedPayloadAndAlreadyExpiredApprovalCannotBeInstalled() async throws {
        let (approval, params) = try approvalForTest()
        let writer = CodexApprovalWriter(sink: ApprovalTestSink())
        await #expect(throws: RuntimeFailure.invalidScope) { try await writer.register(approval, canonicalParams: Data("{}".utf8)) }
        let expired = RuntimeApproval(scope: approval.scope, detail: "expired", expiresAt: .distantPast)
        await #expect(throws: RuntimeFailure.notReady) { try await writer.register(expired, canonicalParams: params) }
    }

    @Test func connectionReplacementCannotReuseAnOldWriter() async throws {
        let (approval, params) = try approvalForTest()
        let writer = CodexApprovalWriter(sink: ApprovalTestSink())
        try await writer.register(approval, canonicalParams: params)
        var scope = approval.scope; scope.providerConnectionGeneration = UUID(); scope.wireID = .integer(1)
        let replacement = RuntimeApproval(scope: scope, detail: approval.detail, expiresAt: approval.expiresAt)
        await #expect(throws: RuntimeFailure.invalidScope) { try await writer.register(replacement, canonicalParams: params) }
    }

    @Test func questionProjectionMustMatchTheOriginalPayload() async throws {
        let (base, _) = try approvalForTest()
        let params = Data(#"{"questions":[{"id":"q","question":"secret?","isSecret":true}],"threadId":"thread","turnId":"turn"}"#.utf8)
        var scope = base.scope; scope.method = "item/tool/requestUserInput"
        scope.targetHash = try RuntimeApprovalHash.target(method: scope.method, canonicalParams: params)
        let forged = RuntimeApproval(scope: scope, detail: "input", questions: [.init(id: "q", text: "secret?", secret: false)], expiresAt: base.expiresAt)
        let writer = CodexApprovalWriter(sink: ApprovalTestSink())
        await #expect(throws: RuntimeFailure.invalidScope) { try await writer.register(forged, canonicalParams: params) }
    }
}
