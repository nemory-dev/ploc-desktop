import Foundation
import Testing
import PlocRuntimeWire
@testable import PlocMobileClient

actor FixtureTransport: RuntimeClientTransport {
    var fixture: SyntheticClientFixture
    var calls: [String] = []
    var commands: [RuntimeCommand] = []
    var eventPage = RuntimeEventPage(nextSequence: 1, events: [], hasMore: false)
    var executeDelivery: RuntimeReceipt.Delivery = .notDispatched
    var executeFailure: RuntimeFailure?
    var storedReceipt: RuntimeReceipt?
    init(_ fixture: SyntheticClientFixture) { self.fixture = fixture }
    func connect() async throws -> RuntimeHandshake { calls.append("handshake"); return fixture.handshake }
    func snapshot() async throws -> RuntimeSnapshot { calls.append("snapshot"); return fixture.snapshot }
    func approvals() async throws -> [RuntimeApproval] { calls.append("approvals"); return fixture.approvals }
    func events(afterSequence: UInt64) async throws -> RuntimeEventPage { calls.append("events:\(afterSequence)"); return eventPage }
    func execute(_ command: RuntimeCommand) async throws -> RuntimeReceipt {
        commands.append(command)
        if let executeFailure { throw executeFailure }
        let receipt = RuntimeReceipt(commandID: command.commandID, payloadHash: "synthetic", acceptedRevision: 2,
                                     runID: command.runID ?? fixture.snapshot.runs[0].id, delivery: executeDelivery)
        storedReceipt = receipt
        return receipt
    }
    func queryReceipt(_ commandID: UUID) async throws -> RuntimeReceipt {
        calls.append("receipt")
        guard let storedReceipt, storedReceipt.commandID == commandID else { throw RuntimeFailure.notFound }
        return storedReceipt
    }
    func disconnect() async { calls.append("disconnect") }
    func replace(_ fixture: SyntheticClientFixture) { self.fixture = fixture }
    func setDelivery(_ value: RuntimeReceipt.Delivery) { executeDelivery = value }
    func failExecute(_ failure: RuntimeFailure) { executeFailure = failure }
    func setEvents(_ value: RuntimeEventPage) { eventPage = value }
}

private let fixtureNow = Date(timeIntervalSinceReferenceDate: 900_000_000)

@Suite @MainActor
struct RuntimeClientTests {
    @Test func sharedFixtureKeepsFoundationTimestampAndTypedWireID() throws {
        let fixture = try SyntheticClientFixture.bundled()
        #expect(fixture.approvals[0].expiresAt == Date(timeIntervalSinceReferenceDate: 1_000_000_000))
        #expect(fixture.approvals[0].scope.wireID == .integer(0))
        let decoder = JSONDecoder()
        #expect(try decoder.decode(RuntimeWireID.self, from: Data("\"0\"".utf8)) == .string("0"))
        #expect(try decoder.decode(RuntimeWireID.self, from: Data("0".utf8)) != .string("0"))
    }

    @Test func connectionReadsSnapshotBeforeEventsAndDoesNotExecute() async throws {
        let fixture = try SyntheticClientFixture.bundled()
        let transport = FixtureTransport(fixture)
        let model = RuntimeClientModel(transport: transport, now: { fixtureNow })
        await model.connect()
        #expect(model.connection == .connected)
        #expect(model.snapshot?.runs[0].goal == "합성 작업")
        #expect(await transport.calls == ["handshake", "snapshot", "approvals", "events:1"])
        #expect(await transport.commands.isEmpty)
    }

    @Test func approvalUsesOpaqueIDAndCompleteScope() async throws {
        let fixture = try SyntheticClientFixture.bundled()
        let transport = FixtureTransport(fixture)
        let model = RuntimeClientModel(transport: transport, now: { fixtureNow })
        await model.connect()
        model.beginApproval(fixture.approvals[0].id)
        await model.submitApproval(allow: true)
        let commands = await transport.commands
        #expect(commands.count == 1)
        #expect(commands.first?.kind == .answerApproval)
        #expect(commands.first?.approvalAnswer?.approvalID == fixture.approvals[0].id)
        #expect(commands.first?.approvalAnswer?.scope == fixture.approvals[0].scope)
        #expect(commands.first?.expectedRevision == fixture.snapshot.revision)
        #expect(model.lastReceipt?.delivery == .notDispatched)
        #expect(model.statusMessage.contains("실제 승인 미전달"))
        #expect(model.approvalDraft == nil)
    }

    @Test func expiredApprovalNeverSends() async throws {
        let fixture = try SyntheticClientFixture.bundled()
        let transport = FixtureTransport(fixture)
        let model = RuntimeClientModel(transport: transport, now: { Date(timeIntervalSinceReferenceDate: 1_000_000_001) })
        await model.connect()
        #expect(model.approvalBlockReason(fixture.approvals[0]) != nil)
        model.beginApproval(fixture.approvals[0].id)
        await model.submitApproval(allow: true)
        #expect(await transport.commands.isEmpty)
    }

    @Test func wrongStorageOrEpochOrRunGenerationCannotApprove() async throws {
        let fixture = try SyntheticClientFixture.bundled()
        for index in 0..<3 {
            var scope = fixture.approvals[0].scope
            if index == 0 { scope.storageID = UUID() }
            if index == 1 { scope.serviceEpoch = UUID() }
            if index == 2 { scope.runGeneration = UUID() }
            let approval = RuntimeApproval(id: fixture.approvals[0].id, scope: scope, detail: "합성",
                                           expiresAt: fixture.approvals[0].expiresAt)
            let transport = FixtureTransport(SyntheticClientFixture(handshake: fixture.handshake,
                                                                    snapshot: fixture.snapshot, approvals: [approval]))
            let model = RuntimeClientModel(transport: transport, now: { fixtureNow })
            await model.connect()
            #expect(model.approvalBlockReason(approval) != nil)
            model.beginApproval(approval.id)
            await model.submitApproval(allow: true)
            #expect(await transport.commands.isEmpty)
        }
    }

    @Test func disconnectClearsSelectionAndDraftWithoutChangingRunState() async throws {
        let fixture = try SyntheticClientFixture.bundled()
        let transport = FixtureTransport(fixture)
        let model = RuntimeClientModel(transport: transport, now: { fixtureNow })
        await model.connect()
        model.selectRun(fixture.snapshot.runs[0].id)
        model.beginApproval(fixture.approvals[0].id)
        #expect(model.selectedRunID != nil)
        #expect(model.approvalDraft != nil)
        await model.disconnect()
        await model.submitApproval(allow: true)
        #expect(model.connection == .disconnected)
        #expect(model.selectedRunID == nil)
        #expect(model.approvalDraft == nil)
        #expect(model.snapshot?.runs[0].state == .running)
        #expect(await transport.commands.isEmpty)
    }

    @Test func unknownReceiptIsQueriedWithoutAutomaticResendAcrossReconnect() async throws {
        let fixture = try SyntheticClientFixture.bundled()
        let transport = FixtureTransport(fixture)
        await transport.setDelivery(.unknown)
        let model = RuntimeClientModel(transport: transport, now: { fixtureNow })
        await model.connect()
        model.beginApproval(fixture.approvals[0].id)
        await model.submitApproval(allow: true)
        #expect(model.lastReceipt?.delivery == .unknown)
        #expect(model.statusMessage.contains("자동 재전송하지 않습니다"))
        await model.disconnect()
        await model.connect()
        await model.queryLastReceipt()
        model.beginApproval(fixture.approvals[0].id)
        await model.submitApproval(allow: true)
        #expect(await transport.commands.count == 1)
        #expect(model.lastReceipt?.delivery == .unknown)
    }

    @Test func epochChangeInvalidatesSelectionAndDraftAndRefreshesSnapshot() async throws {
        let fixture = try SyntheticClientFixture.bundled()
        let transport = FixtureTransport(fixture)
        let model = RuntimeClientModel(transport: transport, now: { fixtureNow })
        await model.connect()
        model.selectRun(fixture.snapshot.runs[0].id)
        model.beginApproval(fixture.approvals[0].id)
        let changed = SyntheticClientFixture(handshake: RuntimeHandshake(serviceEpoch: UUID(), schemaMajor: 1,
                                                                         capabilities: fixture.handshake.capabilities),
                                             snapshot: fixture.snapshot, approvals: [])
        await transport.replace(changed)
        await model.connect()
        #expect(model.connection == .connected)
        #expect(model.selectedRunID == nil)
        #expect(model.approvalDraft == nil)
        #expect(model.approvals.isEmpty)
        #expect(await transport.commands.isEmpty)
    }

    @Test func changedApprovalScopeDiscardsDraftOnRefresh() async throws {
        let fixture = try SyntheticClientFixture.bundled()
        let transport = FixtureTransport(fixture)
        let model = RuntimeClientModel(transport: transport, now: { fixtureNow })
        await model.connect()
        model.beginApproval(fixture.approvals[0].id)
        #expect(model.approvalDraft != nil)
        var changedScope = fixture.approvals[0].scope
        changedScope.approvalRevision += 1
        let changedApproval = RuntimeApproval(id: fixture.approvals[0].id, scope: changedScope, detail: "변경",
                                              expiresAt: fixture.approvals[0].expiresAt)
        await transport.replace(SyntheticClientFixture(handshake: fixture.handshake, snapshot: fixture.snapshot,
                                                       approvals: [changedApproval]))
        await model.refresh()
        #expect(model.approvalDraft == nil)
        #expect(await transport.commands.isEmpty)
    }

    @Test func transportLossKeepsCommandIDForReceiptLookupAndNeverRetries() async throws {
        let fixture = try SyntheticClientFixture.bundled()
        let transport = FixtureTransport(fixture)
        await transport.failExecute(.connectionLost)
        let model = RuntimeClientModel(transport: transport, now: { fixtureNow })
        await model.connect()
        model.beginApproval(fixture.approvals[0].id)
        await model.submitApproval(allow: true)
        #expect(model.lastCommandID != nil)
        #expect(model.connection == .disconnected)
        #expect(model.statusMessage.contains("미확인"))
        await model.connect()
        #expect(await transport.commands.count == 1)
    }

    @Test func secretAndEmptyAnswersNeverEnterCommand() async throws {
        let fixture = try SyntheticClientFixture.bundled()
        for secret in [true, false] {
            let approval = RuntimeApproval(scope: fixture.approvals[0].scope, detail: "질문",
                                           questions: [.init(id: "q", text: "입력", secret: secret)],
                                           expiresAt: fixture.approvals[0].expiresAt)
            let transport = FixtureTransport(SyntheticClientFixture(handshake: fixture.handshake,
                                                                    snapshot: fixture.snapshot, approvals: [approval]))
            let model = RuntimeClientModel(transport: transport, now: { fixtureNow })
            await model.connect()
            model.beginApproval(approval.id)
            if secret { model.setAnswer(questionID: "q", value: "DO-NOT-RETAIN") }
            #expect(model.approvalDraft?.answers["q"] == nil)
            await model.submitApproval(allow: true)
            #expect(await transport.commands.isEmpty)
        }
    }

    @Test func longUnicodeOutputIsBoundedAndMissingSequenceDisconnects() async throws {
        let fixture = try SyntheticClientFixture.bundled()
        let transport = FixtureTransport(fixture)
        var output = RuntimeEvent(kind: .output, runID: fixture.snapshot.runs[0].id, stream: .stdout,
                                  bytes: Data(String(repeating: "한", count: 30_000).utf8))
        output.sequence = 2
        await transport.setEvents(RuntimeEventPage(nextSequence: 2, events: [output], hasMore: false))
        let model = RuntimeClientModel(transport: transport, now: { fixtureNow })
        await model.connect()
        #expect(model.connection == .connected)
        #expect((model.output[fixture.snapshot.runs[0].id]?.utf8.count ?? 0) <= RuntimeClientModel.outputByteLimit)
        output.sequence = 4
        await transport.setEvents(RuntimeEventPage(nextSequence: 4, events: [output], hasMore: false))
        await model.refresh()
        #expect(model.connection == .disconnected)
        #expect(model.errorMessage == RuntimeFailure.staleRevision.rawValue)
        #expect(await transport.commands.isEmpty)
    }

    @Test func supportedJournalSchemaAndUnknownFutureSchemaFailClosed() async throws {
        let fixture = try SyntheticClientFixture.bundled()
        for version in [3, 4, 5, 6, 7] {
            let changed = SyntheticClientFixture(handshake: RuntimeHandshake(serviceEpoch: fixture.handshake.serviceEpoch,
                schemaMajor: version, capabilities: fixture.handshake.capabilities), snapshot: fixture.snapshot, approvals: fixture.approvals)
            let transport = FixtureTransport(changed)
            let model = RuntimeClientModel(transport: transport, now: { fixtureNow })
            await model.connect()
            #expect(model.connection == (version <= 6 ? .connected : .disconnected))
            #expect(await transport.commands.isEmpty)
        }
    }

    @Test func purgeEventClearsCachedMobileOutputWithoutSendingCommand() async throws {
        let fixture = try SyntheticClientFixture.bundled()
        let transport = FixtureTransport(fixture)
        let model = RuntimeClientModel(transport: transport, now: { fixtureNow })
        await model.connect()
        let id = fixture.snapshot.runs[0].id
        var output = RuntimeEvent(kind: .output, runID: id, bytes: Data("SYNTHETIC_SECRET".utf8)); output.sequence = 2
        await transport.setEvents(.init(nextSequence: 2, events: [output], hasMore: false))
        await model.refresh()
        #expect(model.output[id]?.contains("SYNTHETIC_SECRET") == true)
        var tombstone = RuntimeEvent(kind: .output, runID: id, outputCoverage: .purged); tombstone.sequence = 3
        await transport.setEvents(.init(nextSequence: 3, events: [tombstone], hasMore: false))
        await model.refresh()
        #expect(model.output[id] == nil)
        #expect(await transport.commands.isEmpty)
    }

    @Test func snapshotApprovalFieldTakesPrecedenceAndOldFixtureAllowsNil() async throws {
        let fixture = try SyntheticClientFixture.bundled()
        #expect(fixture.snapshot.approvals == nil)
        let updated = RuntimeSnapshot(eventSequence: fixture.snapshot.eventSequence,
                                      storageID: fixture.snapshot.storageID!, workspaceID: fixture.snapshot.workspaceID!,
                                      revision: fixture.snapshot.revision!, runs: fixture.snapshot.runs, approvals: [])
        let transport = FixtureTransport(SyntheticClientFixture(handshake: RuntimeHandshake(serviceEpoch: fixture.handshake.serviceEpoch,
                                                                                            schemaMajor: 2, capabilities: fixture.handshake.capabilities),
                                                                snapshot: updated, approvals: fixture.approvals))
        let model = RuntimeClientModel(transport: transport, now: { fixtureNow })
        await model.connect()
        #expect(model.connection == .connected)
        #expect(model.approvals.isEmpty)
        model.beginApproval(fixture.approvals[0].id)
        await model.submitApproval(allow: true)
        #expect(await transport.commands.isEmpty)
    }

    @Test func syntheticWorkflowInterruptsBeforeNewTaskAndKeepsPlainOutput() async throws {
        let fixture = try SyntheticClientFixture.bundled()
        let transport = SyntheticRuntimeTransport(fixture: fixture, now: { fixtureNow })
        let model = RuntimeClientModel(transport: transport, now: { fixtureNow })
        await model.connect()
        #expect(model.output[fixture.snapshot.runs[0].id]?.contains("SYNTHETIC") == true)
        model.selectRun(fixture.snapshot.runs[0].id)
        await model.interruptSelectedRun()
        await model.refresh()
        #expect(model.snapshot?.runs[0].state == .interrupted)
        #expect(model.approvals[0].state == .invalidated)
        await model.startTask(goal: "새 합성 작업")
        await model.refresh()
        #expect(model.snapshot?.runs.count == 2)
        #expect(model.snapshot?.runs.last?.state == .running)
        #expect(model.output[model.snapshot!.runs.last!.id]?.contains("모델 호출은 없습니다") == true)
        #expect(await transport.executionCount == 2)
    }

    @Test func nonSecretQuestionRequiresCurrentOptionAndRejectSendsNoAnswers() async throws {
        let fixture = try SyntheticClientFixture.bundled()
        let approval = RuntimeApproval(scope: fixture.approvals[0].scope, detail: "선택 질문",
                                       questions: [.init(id: "q", text: "고르세요", options: ["A", "B"])],
                                       expiresAt: fixture.approvals[0].expiresAt)
        let transport = FixtureTransport(SyntheticClientFixture(handshake: fixture.handshake,
                                                                snapshot: fixture.snapshot, approvals: [approval]))
        let model = RuntimeClientModel(transport: transport, now: { fixtureNow })
        await model.connect(); model.beginApproval(approval.id)
        model.setAnswer(questionID: "q", value: "C")
        await model.submitApproval(allow: true)
        #expect(await transport.commands.isEmpty)
        model.setAnswer(questionID: "q", value: "A")
        await model.submitApproval(allow: false)
        #expect(await transport.commands.first?.approvalAnswer?.answers.isEmpty == true)
        #expect(await transport.commands.first?.approvalAnswer?.allow == false)
    }

    @Test func outputKeepsSplitUTF8BytesUntilNextChunk() async throws {
        let fixture = try SyntheticClientFixture.bundled()
        let transport = FixtureTransport(fixture)
        let bytes = Data("한글".utf8)
        var first = RuntimeEvent(kind: .output, runID: fixture.snapshot.runs[0].id,
                                 stream: .stdout, bytes: Data(bytes.prefix(2)))
        first.sequence = 2
        await transport.setEvents(RuntimeEventPage(nextSequence: 2, events: [first], hasMore: false))
        let model = RuntimeClientModel(transport: transport, now: { fixtureNow })
        await model.connect()
        var second = RuntimeEvent(kind: .output, runID: fixture.snapshot.runs[0].id,
                                  stream: .stdout, bytes: Data(bytes.dropFirst(2)))
        second.sequence = 3
        await transport.setEvents(RuntimeEventPage(nextSequence: 3, events: [second], hasMore: false))
        await model.refresh()
        #expect(model.output[fixture.snapshot.runs[0].id] == "한글")
    }

    @Test func stoppingAndPreparingRunCannotApprove() async throws {
        let fixture = try SyntheticClientFixture.bundled()
        for state in [RuntimeRunSnapshot.State.preparing, .stopping] {
            var run = fixture.snapshot.runs[0]; run.state = state
            let updated = RuntimeSnapshot(eventSequence: fixture.snapshot.eventSequence,
                                          storageID: fixture.snapshot.storageID!, workspaceID: fixture.snapshot.workspaceID!,
                                          revision: fixture.snapshot.revision!, runs: [run])
            let transport = FixtureTransport(SyntheticClientFixture(handshake: fixture.handshake,
                                                                    snapshot: updated, approvals: fixture.approvals))
            let model = RuntimeClientModel(transport: transport, now: { fixtureNow })
            await model.connect(); model.beginApproval(fixture.approvals[0].id)
            await model.submitApproval(allow: true)
            #expect(model.approvalBlockReason(fixture.approvals[0]) != nil)
            #expect(await transport.commands.isEmpty)
        }
    }

    @Test func taskGoalUsesHost4096ByteLimit() async throws {
        let fixture = try SyntheticClientFixture.bundled()
        let transport = FixtureTransport(fixture)
        let model = RuntimeClientModel(transport: transport, now: { fixtureNow })
        await model.connect()
        await model.startTask(goal: String(repeating: "a", count: 4_097))
        #expect(await transport.commands.isEmpty)
        #expect(model.errorMessage?.contains("4,096") == true)
        await model.startTask(goal: String(repeating: "a", count: 4_096))
        #expect(await transport.commands.count == 1)
    }
}
