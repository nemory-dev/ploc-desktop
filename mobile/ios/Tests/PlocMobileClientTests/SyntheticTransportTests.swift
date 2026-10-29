import Foundation
import Testing
import PlocRuntimeWire
@testable import PlocMobileClient

private let syntheticNow = Date(timeIntervalSinceReferenceDate: 900_000_000)

private func approvalCommand(_ fixture: SyntheticClientFixture, allow: Bool = true) -> RuntimeCommand {
    let approval = fixture.approvals[0]
    return RuntimeCommand(kind: .answerApproval, storageID: fixture.snapshot.storageID,
                          serviceEpoch: fixture.handshake.serviceEpoch, workspaceID: fixture.snapshot.workspaceID,
                          expectedRevision: fixture.snapshot.revision, runID: approval.scope.runID,
                          approvalAnswer: RuntimeApprovalAnswer(approvalID: approval.id, scope: approval.scope, allow: allow))
}

@Suite
struct SyntheticTransportTests {
    @Test func syntheticDecisionIsLocalOnlyAndReplayDoesNotDecideTwice() async throws {
        let fixture = try SyntheticClientFixture.bundled()
        let transport = SyntheticRuntimeTransport(fixture: fixture, now: { syntheticNow })
        _ = try await transport.connect()
        let command = approvalCommand(fixture)
        let receipt = try? await transport.execute(command)
        #expect(receipt?.delivery == .notDispatched)
        #expect(receipt?.commandID == command.commandID)
        #expect((try? await transport.execute(command)) == receipt)
        #expect(await transport.executionCount == 1)
        #expect(try await transport.approvals().first?.state == .decided)
        #expect((try? await transport.queryReceipt(command.commandID)) == receipt)
    }

    @Test func changedPayloadWithSameCommandIDIsConflict() async throws {
        let fixture = try SyntheticClientFixture.bundled()
        let transport = SyntheticRuntimeTransport(fixture: fixture, now: { syntheticNow })
        _ = try await transport.connect()
        let command = approvalCommand(fixture)
        _ = try? await transport.execute(command)
        var changed = approvalCommand(fixture, allow: false)
        changed.commandID = command.commandID
        do { _ = try await transport.execute(changed); Issue.record("같은 ID의 변경 payload를 허용했습니다.") }
        catch { #expect(error as? RuntimeFailure == .conflict) }
    }

    @Test func wrongScopeAndExpiredApprovalFailClosed() async throws {
        let fixture = try SyntheticClientFixture.bundled()
        let transport = SyntheticRuntimeTransport(fixture: fixture, now: { syntheticNow })
        _ = try await transport.connect()
        var command = approvalCommand(fixture)
        var answerScope = fixture.approvals[0].scope
        answerScope.providerConnectionGeneration = UUID()
        command.approvalAnswer = RuntimeApprovalAnswer(approvalID: fixture.approvals[0].id, scope: answerScope, allow: true)
        do { _ = try await transport.execute(command); Issue.record("잘못된 scope를 허용했습니다.") }
        catch { #expect(error as? RuntimeFailure == .invalidScope) }
        let expired = SyntheticRuntimeTransport(fixture: fixture,
                                                now: { Date(timeIntervalSinceReferenceDate: 1_000_000_001) })
        _ = try await expired.connect()
        do { _ = try await expired.execute(approvalCommand(fixture)); Issue.record("만료 승인을 허용했습니다.") }
        catch { #expect(error as? RuntimeFailure == .invalidScope) }
        #expect(await transport.executionCount == 0)
        #expect(await expired.executionCount == 0)
    }

    @Test func disconnectDoesNotQueueAndUnknownIsOnlyQueried() async throws {
        let fixture = try SyntheticClientFixture.bundled()
        let transport = SyntheticRuntimeTransport(fixture: fixture, decisionOutcome: .unknown, now: { syntheticNow })
        _ = try await transport.connect()
        await transport.disconnect()
        do { _ = try await transport.execute(approvalCommand(fixture)); Issue.record("단절 중 명령을 허용했습니다.") }
        catch { #expect(error as? RuntimeFailure == .connectionLost) }
        _ = try await transport.connect()
        let command = approvalCommand(fixture)
        let receipt = try? await transport.execute(command)
        #expect(receipt?.delivery == .unknown)
        await transport.disconnect()
        _ = try await transport.connect()
        #expect((try? await transport.queryReceipt(command.commandID)) == receipt)
        #expect(await transport.executionCount == 1)
    }

    @Test func syntheticOutputAndInterruptAreScopedToKnownRun() async throws {
        let fixture = try SyntheticClientFixture.bundled()
        let transport = SyntheticRuntimeTransport(fixture: fixture, now: { syntheticNow })
        _ = try await transport.connect()
        let page = try await transport.events(afterSequence: fixture.snapshot.eventSequence)
        #expect(page.events.first?.kind == .output)
        #expect(page.events.first?.runID == fixture.snapshot.runs[0].id)
        let command = RuntimeCommand(kind: .interruptRun, storageID: fixture.snapshot.storageID,
                                     serviceEpoch: fixture.handshake.serviceEpoch, workspaceID: fixture.snapshot.workspaceID,
                                     expectedRevision: fixture.snapshot.revision, runID: fixture.snapshot.runs[0].id)
        #expect((try? await transport.execute(command))?.delivery == .notDispatched)
        #expect(try await transport.snapshot().runs.first?.state == .interrupted)
    }
}
