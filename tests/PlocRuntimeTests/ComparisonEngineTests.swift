import Darwin
import Foundation
import Testing
import PlocCore
@testable import PlocRuntime

struct ComparisonEngineTests {
    @Test func transportErrorAfterAcceptedCancellationCannotInventAProviderFailure() async throws {
        let f = try await ComparisonFixture(); defer { f.remove() }
        let engine = f.engine(), p = try await f.preview(engine)
        let r = try await engine.start(commandID: UUID(), expectedRevision: 0, previewID: p.id, inputID: p.inputID, planDigest: p.planDigest)
        try await comparisonWait { f.claude.child.promptBytes.count == 1 }
        f.codex.child.holdStop(true)
        let revision = try await engine.state(r.comparisonID).record.revision
        let cancel = Task { try await engine.cancel(commandID: UUID(), expectedRevision: revision, comparisonID: r.comparisonID, slot: .codex) }
        try await comparisonWait { f.codex.child.stopCount > 0 }
        f.codex.child.breakTransport()
        // A sibling output round trip lets the cancelled collector return while drain is still pending.
        f.claude.child.emit(Data("sibling".utf8))
        try await comparisonWait { try f.store.output(comparisonID: r.comparisonID, slot: .claude).chunks == Data("sibling".utf8) }
        #expect(try await engine.state(r.comparisonID).record.codex.failure == nil)
        f.codex.child.holdStop(false); _ = try await cancel.value
        f.claude.child.finish()
        try await comparisonWait { try await engine.state(r.comparisonID).availability == .degraded }
        #expect(try await engine.state(r.comparisonID).record.codex.failure == nil)
        #expect(await engine.prepareToQuit())
    }

    @Test func preflightSelectionEvidenceCannotReplaceAMissingActualReport() async throws {
        let f = try await ComparisonFixture(); defer { f.remove() }
        f.codex.child.preflightModel = "exact-model"
        let engine = f.engine(), prepared = try await f.files.prepare()
        f.codex.child.setResponse(inputID: prepared.input.inputID, summary: "actual model unknown")
        f.claude.child.setResponse(inputID: prepared.input.inputID, summary: "provider default")
        let p = try await engine.preview(prepared: prepared, codexSpec: .init(slot: .codex, model: .explicit("exact-model")))
        let r = try await engine.start(commandID: UUID(), expectedRevision: 0, previewID: p.id, inputID: p.inputID, planDigest: p.planDigest)
        try await comparisonWait { f.claude.child.promptBytes.count == 1 }
        f.codex.child.finish(); f.claude.child.finish()
        try await comparisonWait { try await !engine.state(r.comparisonID).record.codex.execution.isActive }
        let state = try await engine.state(r.comparisonID)
        #expect(!state.record.codex.isUsable && state.record.codex.effectiveModel == nil)
        #expect(state.record.codex.failure == .selectionMismatch)
        #expect(await engine.prepareToQuit())
    }

    @Test func preparingTimeoutNeverSendsGOBeforeTheDelayedHandleIsDrained() async throws {
        let f = try await ComparisonFixture(); defer { f.remove() }
        f.codex.holdPreparation(true)
        let engine = f.engine(), p = try await f.preview(engine)
        let r = try await engine.start(commandID: UUID(), expectedRevision: 0, previewID: p.id, inputID: p.inputID, planDigest: p.planDigest)
        try await comparisonWait { f.codex.prepareCount == 1 }
        f.clock.advance(16)
        try await comparisonWait { try await engine.state(r.comparisonID).record.codex.failure == .timeout }
        #expect(try await engine.state(r.comparisonID).record.codex.execution == .stopping)
        #expect(f.codex.child.startCount == 0)
        f.codex.holdPreparation(false)
        try await comparisonWait { try await engine.state(r.comparisonID).availability == .unavailable }
        #expect(f.codex.child.stopCount > 0 && f.codex.child.startCount == 0)
        #expect(await engine.prepareToQuit())
    }

    @Test func partialDecisionBindsExactAttemptHashAndDiskRetryCommitsItOnlyOnce() async throws {
        let fault = ComparisonStoreFault(), f = try await ComparisonFixture(fault: fault); defer { f.remove() }
        let engine = f.engine(), p = try await f.preview(engine)
        let raw = try JSONSerialization.data(withJSONObject: ["schema_version": 1, "input_id": p.inputID,
            "outcome": "findings", "summary": "합성 주장", "claims": [["id": "c1", "kind": "inference", "text": "중복 가능", "citations": []]], "unknowns": []])
        f.codex.child.setRaw(raw)
        let r = try await engine.start(commandID: UUID(), expectedRevision: 0, previewID: p.id, inputID: p.inputID, planDigest: p.planDigest)
        try await comparisonWait { f.claude.child.promptBytes.count == 1 }
        f.codex.child.finish(); f.claude.child.finish()
        try await comparisonWait { try await engine.state(r.comparisonID).availability == .comparable }
        var record = try await engine.state(r.comparisonID).record
        let invalid = ComparisonDecision(revision: record.revision, choice: .partial,
            targets: [.init(slot: .codex, attemptID: record.codex.id, outputHash: String(repeating: "a", count: 64), claimID: "c1")],
            reason: "원문 hash 불일치", drift: .unchanged, driftObservedAt: Date(), historicalSnapshotAcknowledged: true)
        let rejected = try await engine.decide(commandID: UUID(), expectedRevision: record.revision, comparisonID: r.comparisonID, decision: invalid)
        #expect(!rejected.accepted)
        record = try await engine.state(r.comparisonID).record
        let decision = ComparisonDecision(revision: record.revision, choice: .partial,
            targets: [.init(slot: .codex, attemptID: record.codex.id, outputHash: try #require(record.codex.responseHash), claimID: "c1")],
            reason: "지정 주장만 선택", drift: .unchanged, driftObservedAt: Date(), historicalSnapshotAcknowledged: true)
        let command = UUID()
        fault.arm(.beforeControlRename)
        await #expect(throws: (any Error).self) {
            try await engine.decide(commandID: command, expectedRevision: record.revision, comparisonID: r.comparisonID, decision: decision)
        }
        #expect(try await engine.state(r.comparisonID).record.decisions.isEmpty)
        try await engine.retryStorageOnly()
        let accepted = try await engine.decide(commandID: command, expectedRevision: record.revision, comparisonID: r.comparisonID, decision: decision)
        #expect(accepted.accepted)
        let history = try await engine.state(r.comparisonID).record.decisions
        #expect(history.count == 1 && history[0].targets == decision.targets)
        #expect(f.codex.child.promptBytes.count == 1 && f.claude.child.promptBytes.count == 1)
        #expect(await engine.prepareToQuit())
    }

    @Test func aLaterTimeoutCannotMutateAnEarlierTerminalComparison() async throws {
        let f = try await ComparisonFixture(); defer { f.remove() }
        let engine = f.engine(), p = try await f.preview(engine)
        let first = try await engine.start(commandID: UUID(), expectedRevision: 0, previewID: p.id, inputID: p.inputID, planDigest: p.planDigest)
        try await comparisonWait { f.claude.child.promptBytes.count == 1 }
        f.codex.child.finish(); f.claude.child.finish()
        try await comparisonWait { try await engine.state(first.comparisonID).availability == .comparable }
        let revision = try await engine.state(first.comparisonID).record.revision
        f.codex.child.nextRun(); f.claude.child.nextRun()
        let next = try await f.preview(engine)
        let second = try await engine.start(commandID: UUID(), expectedRevision: 0, previewID: next.id, inputID: next.inputID, planDigest: next.planDigest)
        try await comparisonWait { f.claude.child.promptBytes.count == 1 }
        f.clock.advance(301)
        try await comparisonWait { try await engine.state(second.comparisonID).availability == .unavailable }
        #expect(try await engine.state(first.comparisonID).record.revision == revision)
        #expect(try await engine.state(first.comparisonID).availability == .comparable)
        #expect(await engine.prepareToQuit())
    }

    @Test func decisionRechecksDriftAndSameIDNeverCreatesAnotherHistoryEntry() async throws {
        let f = try await ComparisonFixture(); defer { f.remove() }
        let engine = f.engine(), p = try await f.preview(engine)
        let r = try await engine.start(commandID: UUID(), expectedRevision: 0, previewID: p.id, inputID: p.inputID, planDigest: p.planDigest)
        try await comparisonWait { f.claude.child.promptBytes.count == 1 }
        f.codex.child.finish(); f.claude.child.finish()
        try await comparisonWait { try await engine.state(r.comparisonID).availability == .comparable }
        let revision = try await engine.state(r.comparisonID).record.revision
        let unacknowledged = ComparisonDecision(revision: revision, choice: .adoptCodex, reason: "저장된 범위의 판단",
            drift: .unchanged, driftObservedAt: Date(), historicalSnapshotAcknowledged: false)
        let command = UUID()
        await #expect(throws: ComparisonEngineError.driftAcknowledgementRequired) {
            try await engine.decide(commandID: command, expectedRevision: revision, comparisonID: r.comparisonID, decision: unacknowledged)
        }
        #expect(try await engine.queryReceipt(command) == nil)
        #expect(try await engine.state(r.comparisonID).record.decisions.isEmpty)
        let decision = ComparisonDecision(revision: revision, choice: .adoptCodex, reason: "저장된 범위의 판단",
            drift: .unchanged, driftObservedAt: Date(), historicalSnapshotAcknowledged: true)
        let receipt = try await engine.decide(commandID: command, expectedRevision: revision, comparisonID: r.comparisonID, decision: decision)
        #expect(receipt.accepted)
        _ = try await engine.decide(commandID: command, expectedRevision: revision, comparisonID: r.comparisonID, decision: decision)
        let saved = try await engine.state(r.comparisonID).record.decisions
        #expect(saved.count == 1 && saved[0].id == decision.id && saved[0].drift == .unavailable)
        #expect(f.codex.child.promptBytes.count == 1 && f.claude.child.promptBytes.count == 1)
        #expect(await engine.prepareToQuit())
    }

    @Test func activeAndCorruptEvidenceRejectNewDecisionsWithoutChangingHistory() async throws {
        let f = try await ComparisonFixture(); defer { f.remove() }
        let engine = f.engine(), p = try await f.preview(engine)
        let r = try await engine.start(commandID: UUID(), expectedRevision: 0, previewID: p.id, inputID: p.inputID, planDigest: p.planDigest)
        try await comparisonWait { f.claude.child.promptBytes.count == 1 }
        let revision = try await engine.state(r.comparisonID).record.revision
        let invalid = ComparisonDecision(revision: revision, choice: .deferDecision, reason: "실행 중",
            drift: .notChecked, driftObservedAt: Date(), historicalSnapshotAcknowledged: false)
        let rejected = try await engine.decide(commandID: UUID(), expectedRevision: revision, comparisonID: r.comparisonID, decision: invalid)
        #expect(!rejected.accepted)
        f.codex.child.finish(); f.claude.child.finish()
        try await comparisonWait { try await engine.state(r.comparisonID).availability == .comparable }
        let old = try await engine.state(r.comparisonID).record
        try Data("damaged".utf8).write(to: f.files.candidate(r.comparisonID, .codex).appendingPathComponent("response.utf8"))
        await #expect(throws: (any Error).self) {
            try await engine.decide(commandID: UUID(), expectedRevision: old.revision, comparisonID: r.comparisonID, decision: invalid)
        }
        #expect(try await engine.state(r.comparisonID).allowedChoices.isEmpty)
        #expect(try await engine.state(r.comparisonID).record.decisions.isEmpty)
        #expect(!(await engine.prepareToQuit()))
    }

    @Test func uncertainPromptWritePreservesUnknownAndDoesNotStopTheSibling() async throws {
        let f = try await ComparisonFixture(); defer { f.remove() }
        f.codex.child.failsPromptWrite = true
        let engine = f.engine(), p = try await f.preview(engine)
        let r = try await engine.start(commandID: UUID(), expectedRevision: 0, previewID: p.id, inputID: p.inputID, planDigest: p.planDigest)
        try await comparisonWait { f.claude.child.promptBytes.count == 1 || f.claude.child.stopCount > 0 }
        #expect(f.claude.child.promptBytes.count == 1 && f.claude.child.stopCount == 0)
        f.claude.child.finish()
        try await comparisonWait { try await !engine.state(r.comparisonID).record.claude.execution.isActive }
        let state = try await engine.state(r.comparisonID)
        #expect(state.availability == .unknown && state.record.codex.processResolved)
        #expect(state.record.claude.isUsable)
        #expect(state.allowedChoices == [.deferDecision])
        #expect(await engine.prepareToQuit())
    }

    @Test func quitAttemptsBothDrainsWhileOneCandidateIsStillWaiting() async throws {
        let f = try await ComparisonFixture(); defer { f.remove() }
        let engine = f.engine(), p = try await f.preview(engine)
        _ = try await engine.start(commandID: UUID(), expectedRevision: 0, previewID: p.id, inputID: p.inputID, planDigest: p.planDigest)
        try await comparisonWait { f.claude.child.promptBytes.count == 1 }
        f.codex.child.holdStop(true); f.claude.child.holdStop(true)
        let quit = Task { await engine.prepareToQuit() }
        do { try await comparisonWait { f.codex.child.stopCount > 0 && f.claude.child.stopCount > 0 } }
        catch {
            f.codex.child.holdStop(false); f.claude.child.holdStop(false)
            _ = await quit.value
            throw error
        }
        f.codex.child.holdStop(false); f.claude.child.holdStop(false)
        _ = await quit.value
        try await comparisonWait { await engine.prepareToQuit() }
    }

    @Test func cancelDuringFinalTransportDrainWinsOverLateSuccess() async throws {
        let f = try await ComparisonFixture(); defer { f.remove() }
        let engine = f.engine(), p = try await f.preview(engine)
        let r = try await engine.start(commandID: UUID(), expectedRevision: 0, previewID: p.id, inputID: p.inputID, planDigest: p.planDigest)
        try await comparisonWait { f.claude.child.promptBytes.count == 1 }
        f.codex.child.holdStop(true); f.codex.child.finish()
        try await comparisonWait { f.codex.child.stopCount == 1 }
        let revision = try await engine.state(r.comparisonID).record.revision
        _ = try await engine.cancel(commandID: UUID(), expectedRevision: revision, comparisonID: r.comparisonID, slot: .codex)
        f.codex.child.holdStop(false); f.claude.child.finish()
        try await comparisonWait { try await engine.state(r.comparisonID).availability == .degraded }
        #expect(try await engine.state(r.comparisonID).record.codex.execution == .cancelled)
        #expect(try f.store.output(comparisonID: r.comparisonID, slot: .codex).response != nil)
        #expect(await engine.prepareToQuit())
    }

    @Test func readOnlyRecoveryProjectsUnknownWithoutMutatingTheSidecar() async throws {
        let f = try await ComparisonFixture(); defer { f.remove() }
        let prepared = try await f.files.prepare()
        var record = ComparisonRecord(plan: .init(input: prepared.input))
        record.codex.execution = .running; record.codex.dispatchPhase = .promptIntent
        _ = try f.store.create(record: record, prepared: prepared)
        let original = try Data(contentsOf: f.files.control(record.id))
        f.store.close()
        let reader = try ComparisonStore.open(directory: f.files.directory, readOnly: true); defer { reader.close() }
        let engine = ComparisonEngine(store: reader)
        #expect(try await engine.recover().first?.availability == .unknown)
        #expect(try await engine.state(record.id).availability == .unknown)
        #expect(try Data(contentsOf: f.files.control(record.id)) == original)
        #expect(await engine.prepareToQuit())
    }

    @Test func failedLaunchIntentStorageNeverSendsGOAndRetryDoesNotResume() async throws {
        let fault = ComparisonStoreFault(), f = try await ComparisonFixture(fault: fault); defer { f.remove() }
        f.codex.holdPreparation(true)
        let engine = f.engine(), p = try await f.preview(engine)
        let r = try await engine.start(commandID: UUID(), expectedRevision: 0, previewID: p.id, inputID: p.inputID, planDigest: p.planDigest)
        try await comparisonWait { f.codex.prepareCount == 1 }
        fault.arm(.beforeControlRename); f.codex.holdPreparation(false)
        try await comparisonWait { f.codex.child.stopCount > 0 }
        #expect(f.codex.child.startCount == 0 && f.claude.child.startCount == 0)
        try await comparisonWait { (try? await engine.retryStorageOnly()) != nil }
        #expect(try await engine.state(r.comparisonID).availability == .unknown)
        #expect(f.codex.child.startCount == 0 && f.codex.child.promptBytes.isEmpty)
        #expect(await engine.prepareToQuit())
    }

    @Test func prePromptSelectionMismatchBlocksBothWithoutFallback() async throws {
        let f = try await ComparisonFixture(); defer { f.remove() }
        let engine = f.engine(), prepared = try await f.files.prepare()
        let p = try await engine.preview(prepared: prepared, codexSpec: .init(slot: .codex, model: .explicit("exact-model")))
        let r = try await engine.start(commandID: UUID(), expectedRevision: 0, previewID: p.id, inputID: p.inputID, planDigest: p.planDigest)
        try await comparisonWait { f.codex.child.startCount == 1 && f.claude.child.startCount == 1 }
        try await comparisonWait { try await engine.state(r.comparisonID).availability == .unavailable }
        #expect(f.codex.child.promptBytes.isEmpty && f.claude.child.promptBytes.isEmpty)
        try await comparisonWait { await engine.prepareToQuit() }
    }

    @Test func realAllowlistedREADYChildNeverExecutesWhenCancelledBeforeGO() async throws {
        let runtime = try RuntimeFixture(); defer { runtime.remove() }
        let executable = try runtime.script("printf started > marker\ntrap 'exit 0' INT TERM\nwhile IFS= read -r line; do :; done\n")
        let f = try await ComparisonFixture(); defer { f.remove() }
        let execution = ComparisonOwnedFixtureExecution(runtime, executable: executable)
        execution.holdPreparation(true)
        try await runtime.grant([executable]) {
            let engine = ComparisonEngine(store: f.store, codex: execution, claude: f.claude, now: f.clock.now)
            let p = try await f.preview(engine)
            let r = try await engine.start(commandID: UUID(), expectedRevision: 0, previewID: p.id, inputID: p.inputID, planDigest: p.planDigest)
            try await comparisonWait { try execution.checkPreparation() }
            let child = try #require(execution.candidate)
            #expect(!runtime.markerExists)
            let revision = try await engine.state(r.comparisonID).record.revision
            _ = try await engine.cancel(commandID: UUID(), expectedRevision: revision, comparisonID: r.comparisonID)
            execution.holdPreparation(false)
            try await comparisonWait { await engine.prepareToQuit() }
            #expect(!runtime.markerExists)
            #expect(child.process.openDescriptorCount == 0)
            #expect(kill(child.process.identity.pid, 0) == -1 && errno == ESRCH)
            #expect(kill(-child.process.identity.pgid, 0) == -1 && errno == ESRCH)
        }
    }

    @Test func realAllowlistedChildHasDurableIdentityBeforeGOAndDrainsOnCancel() async throws {
        let runtime = try RuntimeFixture(); defer { runtime.remove() }
        let executable = try runtime.script("printf started > marker\nprintf 'synthetic assistant bytes'\ntrap 'exit 0' INT TERM\nwhile IFS= read -r line; do :; done\n")
        let f = try await ComparisonFixture(); defer { f.remove() }
        let execution = ComparisonOwnedFixtureExecution(runtime, executable: executable)
        try await runtime.grant([executable]) {
            let engine = ComparisonEngine(store: f.store, codex: execution, claude: f.claude, now: f.clock.now)
            let p = try await f.preview(engine)
            let r = try await engine.start(commandID: UUID(), expectedRevision: 0, previewID: p.id, inputID: p.inputID, planDigest: p.planDigest)
            try await comparisonWait { try execution.checkPreparation() && runtime.markerExists && f.claude.child.promptBytes.count == 1 }
            let child = try #require(execution.candidate)
            #expect(try f.store.load(r.comparisonID).codexProcess == child.identity)
            try await comparisonWait { try !f.store.output(comparisonID: r.comparisonID, slot: .codex).chunks.isEmpty }
            let revision = try await engine.state(r.comparisonID).record.revision
            _ = try await engine.cancel(commandID: UUID(), expectedRevision: revision, comparisonID: r.comparisonID)
            try await comparisonWait { await engine.prepareToQuit() }
            #expect(child.process.openDescriptorCount == 0)
            #expect(kill(child.process.identity.pid, 0) == -1 && errno == ESRCH)
            #expect(kill(-child.process.identity.pgid, 0) == -1 && errno == ESRCH)
        }
    }

    @Test func finalResponseCannotBecomeUsableBeforeOwnedTransportDrain() async throws {
        let f = try await ComparisonFixture(); defer { f.remove() }
        let engine = f.engine(), p = try await f.preview(engine)
        f.codex.child.holdStop(true)
        let r = try await engine.start(commandID: UUID(), expectedRevision: 0, previewID: p.id, inputID: p.inputID, planDigest: p.planDigest)
        try await comparisonWait { f.claude.child.promptBytes.count == 1 }
        f.codex.child.finish()
        try await comparisonWait { f.codex.child.stopCount == 1 }
        #expect(try await !engine.state(r.comparisonID).record.codex.isUsable)
        f.codex.child.holdStop(false); f.claude.child.finish()
        try await comparisonWait { try await engine.state(r.comparisonID).availability == .comparable }
        #expect(await engine.prepareToQuit())
    }

    @Test func individualCancelKeepsSiblingRunningAndLateOutputCannotChangeTerminal() async throws {
        let f = try await ComparisonFixture(); defer { f.remove() }
        let engine = f.engine(), p = try await f.preview(engine)
        let r = try await engine.start(commandID: UUID(), expectedRevision: 0, previewID: p.id, inputID: p.inputID, planDigest: p.planDigest)
        try await comparisonWait { f.claude.child.promptBytes.count == 1 }
        f.codex.child.emit(Data("partial".utf8))
        try await comparisonWait { try f.store.output(comparisonID: r.comparisonID, slot: .codex).chunks == Data("partial".utf8) }
        let revision = try await engine.state(r.comparisonID).record.revision
        _ = try await engine.cancel(commandID: UUID(), expectedRevision: revision, comparisonID: r.comparisonID, slot: .codex)
        #expect(f.claude.child.stopCount == 0)
        f.codex.child.emit(Data("late".utf8)); f.codex.child.finish(); f.claude.child.finish()
        try await comparisonWait { try await engine.state(r.comparisonID).availability == .degraded }
        #expect(try await engine.state(r.comparisonID).record.codex.execution == .cancelled)
        #expect(try f.store.output(comparisonID: r.comparisonID, slot: .codex).chunks == Data("partial".utf8))
        #expect(await engine.prepareToQuit())
    }

    @Test func terminalBeforeCancelAndConflictingIDsHaveNoNewEffect() async throws {
        let f = try await ComparisonFixture(); defer { f.remove() }
        let engine = f.engine(), p = try await f.preview(engine), command = UUID()
        let r = try await engine.start(commandID: command, expectedRevision: 0, previewID: p.id, inputID: p.inputID, planDigest: p.planDigest)
        await #expect(throws: ComparisonStoreError.conflict) {
            try await engine.start(commandID: command, expectedRevision: 0, previewID: UUID(), inputID: p.inputID, planDigest: p.planDigest)
        }
        try await comparisonWait { f.claude.child.promptBytes.count == 1 }
        f.codex.child.finish(); f.claude.child.finish()
        try await comparisonWait { try await engine.state(r.comparisonID).availability == .comparable }
        let revision = try await engine.state(r.comparisonID).record.revision
        let cancel = try await engine.cancel(commandID: UUID(), expectedRevision: revision, comparisonID: r.comparisonID)
        #expect(!cancel.accepted)
        #expect(try await engine.state(r.comparisonID).availability == .comparable)
        #expect(f.codex.child.startCount == 1)
        #expect(await engine.prepareToQuit())
    }

    @Test func failedPrePromptAttestationBlocksBothPromptsAfterGO() async throws {
        let f = try await ComparisonFixture(); defer { f.remove() }
        f.claude.child.attested = false
        let engine = f.engine(), p = try await f.preview(engine)
        let r = try await engine.start(commandID: UUID(), expectedRevision: 0, previewID: p.id, inputID: p.inputID, planDigest: p.planDigest)
        try await comparisonWait { try await engine.state(r.comparisonID).availability == .unavailable }
        #expect(f.codex.child.startCount == 1 && f.claude.child.startCount == 1)
        #expect(f.codex.child.promptBytes.isEmpty && f.claude.child.promptBytes.isEmpty)
        #expect(f.codex.child.stopCount > 0 && f.claude.child.stopCount > 0)
        try await comparisonWait { await engine.prepareToQuit() }
    }

    @Test func storageFailureDuringOutputStopsBothAndRetryNeverResends() async throws {
        let fault = ComparisonStoreFault(), f = try await ComparisonFixture(fault: fault); defer { f.remove() }
        let engine = f.engine(), p = try await f.preview(engine)
        let r = try await engine.start(commandID: UUID(), expectedRevision: 0, previewID: p.id, inputID: p.inputID, planDigest: p.planDigest)
        try await comparisonWait { f.claude.child.promptBytes.count == 1 }
        fault.arm(.afterArtifactSync)
        f.codex.child.emit(Data("durable once".utf8))
        try await comparisonWait { f.codex.child.stopCount > 0 && f.claude.child.stopCount > 0 }
        #expect(try await engine.state(r.comparisonID).blockReason == .storage)
        #expect(!(await engine.prepareToQuit()))
        try await comparisonWait { (try? await engine.retryStorageOnly()) != nil }
        #expect(try f.store.output(comparisonID: r.comparisonID, slot: .codex).chunks == Data("durable once".utf8))
        #expect(f.codex.child.promptBytes.count == 1 && f.claude.child.promptBytes.count == 1)
        #expect(await engine.prepareToQuit())
    }

    @Test func recoveryAtEveryDispatchCutHasNoAutomaticProviderEffects() async throws {
        for phase in [ComparisonDispatchPhase.notDispatched, .ready, .launchIntent, .cliStarted, .promptIntent, .promptWritten, .turnObserved] {
            let f = try await ComparisonFixture(); defer { f.remove() }
            let prepared = try await f.files.prepare()
            var record = ComparisonRecord(plan: .init(input: prepared.input))
            record.codex.execution = .preparing; record.codex.dispatchPhase = phase
            _ = try f.store.create(record: record, prepared: prepared)
            let engine = f.engine()
            let restored = try await engine.recover()
            #expect(restored.count == 1 && restored[0].availability == .unknown)
            // A crash inside prepare may leave an unsaved READY launcher. Missing identity is not absence.
            #expect(!restored[0].record.codex.processResolved)
            #expect(restored[0].record.claude.processResolved)
            try await engine.retryStorageOnly()
            #expect(f.codex.prepareCount == 0 && f.claude.prepareCount == 0)
            #expect(f.codex.child.startCount == 0 && f.codex.child.promptBytes.isEmpty && f.codex.child.stopCount == 0)
            #expect(await engine.prepareToQuit())
        }
    }

    @Test func storedProcessObservationsDoNotGrantRestartSignalAuthority() async throws {
        for observation in [ComparisonProcessObservation.absent, .present, .unverified] {
            let f = try await ComparisonFixture(); defer { f.remove() }
            let prepared = try await f.files.prepare()
            var r = ComparisonRecord(plan: .init(input: prepared.input))
            _ = try f.store.create(record: r, prepared: prepared)
            let evidence = ComparisonProcessEvidence(.init(pid: getpid(), pgid: getpid(), uid: getuid(),
                start: try #require(ProcessIdentity.capture(getpid())), bootID: "synthetic-boot"))
            r.codex.execution = .running; r.codex.dispatchPhase = .launchIntent; r.revision = 1
            try f.store.commitLaunchIntent(record: r, expectedRevision: 0, slot: .codex, process: evidence)
            let engine = ComparisonEngine(store: f.store, codex: f.codex, claude: f.claude, now: f.clock.now, observe: { _ in observation })
            let restored = try #require(try await engine.recover().first)
            #expect(restored.record.codex.execution == .unknown)
            #expect(restored.record.codex.processResolved == (observation == .absent))
            #expect(try f.store.load(r.id).codexProcess == evidence)
            #expect(f.codex.child.stopCount == 0 && f.codex.prepareCount == 0)
            #expect(await engine.prepareToQuit())
        }
    }

    @Test func pendingPromptWriteBlocksQuitEvenAfterTheChildStops() async throws {
        let f = try await ComparisonFixture(); defer { f.remove() }
        f.codex.child.holdPrompt(true)
        let engine = f.engine(), p = try await f.preview(engine)
        _ = try await engine.start(commandID: UUID(), expectedRevision: 0, previewID: p.id, inputID: p.inputID, planDigest: p.planDigest)
        try await comparisonWait { f.codex.child.promptBytes.count == 1 }
        #expect(!(await engine.prepareToQuit()))
        f.codex.child.holdPrompt(false)
        try await comparisonWait { await engine.prepareToQuit() }
        #expect(f.claude.child.promptBytes.isEmpty)
    }

    @Test func twoIndependentPromptsAndDuplicateStartHaveExactlyTwoEffects() async throws {
        let f = try await ComparisonFixture(); defer { f.remove() }
        let engine = f.engine(), preview = try await f.preview(engine), command = UUID()
        let receipt = try await engine.start(commandID: command, expectedRevision: 0, previewID: preview.id,
            inputID: preview.inputID, planDigest: preview.planDigest)
        try await comparisonWait { f.codex.child.promptBytes.count == 1 && f.claude.child.promptBytes.count == 1 }
        let duplicate = try await engine.start(commandID: command, expectedRevision: 0, previewID: preview.id,
            inputID: preview.inputID, planDigest: preview.planDigest)
        #expect(duplicate.comparisonID == receipt.comparisonID)
        #expect(f.codex.prepareCount == 1 && f.claude.prepareCount == 1)
        #expect(f.codex.child.startCount == 1 && f.claude.child.startCount == 1)
        #expect(f.codex.child.promptBytes == [preview.prompt] && f.claude.child.promptBytes == [preview.prompt])
        f.codex.child.finish(); f.claude.child.finish()
        try await comparisonWait { try await engine.state(receipt.comparisonID).availability == .comparable }
        let output = try f.store.output(comparisonID: receipt.comparisonID, slot: .codex)
        #expect(String(decoding: try #require(output.response), as: UTF8.self).contains("Codex synthetic"))
        #expect(await engine.prepareToQuit())
    }

    @Test func missingCapabilityOnEitherSideBlocksBothBeforePreparation() async throws {
        let f = try await ComparisonFixture(); defer { f.remove() }
        f.claude.supported = false
        let engine = f.engine(), preview = try await f.preview(engine)
        #expect(!preview.canStart)
        let r = try await engine.start(commandID: UUID(), expectedRevision: 0, previewID: preview.id,
            inputID: preview.inputID, planDigest: preview.planDigest)
        try await comparisonWait { try await engine.state(r.comparisonID).availability == .unavailable }
        #expect(f.codex.prepareCount == 0 && f.claude.prepareCount == 0)
        #expect(f.codex.child.promptBytes.isEmpty && f.claude.child.promptBytes.isEmpty)
    }

    @Test func cancelDuringPreparationPreventsGOAndPreservesReceipt() async throws {
        let f = try await ComparisonFixture(); defer { f.remove() }
        f.codex.holdPreparation(true)
        let engine = f.engine(), p = try await f.preview(engine)
        let r = try await engine.start(commandID: UUID(), expectedRevision: 0, previewID: p.id, inputID: p.inputID, planDigest: p.planDigest)
        try await comparisonWait { f.codex.prepareCount == 1 }
        let revision = try await engine.state(r.comparisonID).record.revision, id = UUID()
        let cancel = try await engine.cancel(commandID: id, expectedRevision: revision, comparisonID: r.comparisonID)
        #expect(cancel.accepted)
        #expect(try await engine.state(r.comparisonID).record.codex.execution == .stopping)
        #expect(try await !engine.state(r.comparisonID).record.codex.processResolved)
        #expect(!(await engine.prepareToQuit()))
        f.codex.holdPreparation(false)
        try await comparisonWait { f.codex.child.stopCount > 0 }
        try await comparisonWait { await engine.prepareToQuit() }
        #expect(f.codex.child.startCount == 0 && f.claude.child.startCount == 0)
        #expect(try await engine.queryReceipt(id)?.accepted == true)
    }

    @Test func oneInvalidResponseDoesNotStopTheOtherCandidate() async throws {
        let f = try await ComparisonFixture(); defer { f.remove() }
        let engine = f.engine(), p = try await f.preview(engine)
        f.codex.child.setRaw(Data("invalid JSON".utf8))
        let r = try await engine.start(commandID: UUID(), expectedRevision: 0, previewID: p.id, inputID: p.inputID, planDigest: p.planDigest)
        try await comparisonWait { f.claude.child.promptBytes.count == 1 }
        f.codex.child.finish()
        try await comparisonWait { try await engine.state(r.comparisonID).record.codex.format == .invalid }
        #expect(f.claude.child.stopCount == 0)
        f.claude.child.finish()
        try await comparisonWait { try await engine.state(r.comparisonID).availability == .degraded }
        #expect(try f.store.output(comparisonID: r.comparisonID, slot: .codex).response == Data("invalid JSON".utf8))
        #expect(await engine.prepareToQuit())
    }

    @Test func timeoutWithUnconfirmedStopRemainsUnknownAndQuitFails() async throws {
        let f = try await ComparisonFixture(); defer { f.remove() }
        f.codex.child.confirmsStop = false
        let engine = f.engine(), p = try await f.preview(engine)
        let r = try await engine.start(commandID: UUID(), expectedRevision: 0, previewID: p.id, inputID: p.inputID, planDigest: p.planDigest)
        try await comparisonWait { f.claude.child.promptBytes.count == 1 }
        f.clock.advance(301)
        try await comparisonWait { try await engine.state(r.comparisonID).availability == .unknown }
        #expect(try await engine.state(r.comparisonID).record.codex.failure == .timeout)
        #expect(!(await engine.prepareToQuit()))
        #expect(f.codex.child.startCount == 1)
    }

    @Test func initialStorageFailureAndDiskRetryNeverDispatch() async throws {
        let fault = ComparisonStoreFault(), f = try await ComparisonFixture(fault: fault); defer { f.remove() }
        let engine = f.engine(), p = try await f.preview(engine), command = UUID()
        fault.arm(.beforeControlRename)
        await #expect(throws: (any Error).self) {
            try await engine.start(commandID: command, expectedRevision: 0, previewID: p.id, inputID: p.inputID, planDigest: p.planDigest)
        }
        try await engine.retryStorageOnly()
        #expect(try await engine.queryReceipt(command)?.accepted == true)
        #expect(f.codex.prepareCount == 0 && f.claude.prepareCount == 0)
        #expect(f.codex.child.promptBytes.isEmpty)
        #expect(await engine.prepareToQuit())
    }
}
