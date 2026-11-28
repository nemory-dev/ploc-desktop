import AppKit
import Foundation
import PlocCore
import Testing
@testable import PlocDesktop
@testable import PlocRuntime

@Suite(.serialized) @MainActor struct ComparisonWorkspaceTests {
    @Test func candidateShortcutsExcludeTextEditingAndOtherModifiers() throws {
        func key(_ text: String, _ flags: NSEvent.ModifierFlags) throws -> NSEvent {
            try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0,
                windowNumber: 0, context: nil, characters: text, charactersIgnoringModifiers: text, isARepeat: false, keyCode: 18))
        }
        #expect(ComparisonKeyboardShortcuts.slot(for: try key("1", .option), editing: false) == .codex)
        #expect(ComparisonKeyboardShortcuts.slot(for: try key("2", .option), editing: false) == .claude)
        #expect(ComparisonKeyboardShortcuts.slot(for: try key("1", .option), editing: true) == nil)
        #expect(ComparisonKeyboardShortcuts.slot(for: try key("1", [.command, .option]), editing: false) == nil)
        #expect(ComparisonKeyboardShortcuts.slot(for: try key("1", []), editing: false) == nil)
    }

    @Test func readingPositionsStayWithEachRecordAcrossSelectionAndRestoration() async throws {
        let f = try await ComparisonUIFixture.make(); defer { f.remove() }
        let model = ComparisonWorkspaceModel(directory: f.root, lockDirectory: f.locks, readOnly: true)
        await model.restoreIfPresent(); await model.select(f.records[0].id)
        model.updateReadingState {
            $0.selectedSlot = .claude; $0.locationOrder = true
            $0.anchors[.candidate(.codex)] = "claim:c1"
            $0.anchors[.candidate(.claude)] = "summary"
            $0.anchors[.locations] = "location:0"
            $0.drawerHeight = 310
        }
        await model.select(f.records[1].id)
        #expect(model.readingState.selectedSlot == .codex && !model.readingState.locationOrder)
        model.updateReadingState { $0.anchors[.candidate(.codex)] = "header" }
        // A disappearing reader must save to its original record, even after selection changed.
        model.updateReadingState(for: f.records[0].id) { $0.anchors[.candidate(.codex)] = "claim:c2" }
        #expect(model.readingState.anchors[.candidate(.codex)] == "header")
        await model.restoreIfPresent(); await model.select(f.records[0].id)
        #expect(model.readingState.selectedSlot == .claude && model.readingState.locationOrder)
        #expect(model.readingState.anchors[.candidate(.codex)] == "claim:c2")
        #expect(model.readingState.anchors[.candidate(.claude)] == "summary")
        #expect(model.readingState.anchors[.locations] == "location:0" && model.readingState.drawerHeight == 310)
        #expect(model.decisionDraft == nil && !model.hasUnconfirmedCommand)
        #expect(await model.prepareToQuit())
    }

    @Test func openingAndRestoringAbsentSidecarDoesNotCreateStorageOrEngine() async throws {
        let root = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("comparison-absent-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let model = ComparisonWorkspaceModel(directory: root, lockDirectory: root.appendingPathComponent("locks"))
        await model.restoreIfPresent(); await model.restoreIfPresent(); await model.refresh()
        #expect(!model.ownsEngine && model.records.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: root.path))
        #expect(await model.prepareToQuit())
    }

    @Test func readOnlyRestorationAndSelectionCannotStartOrAppendJudgment() async throws {
        let f = try await ComparisonUIFixture.make(); defer { f.remove() }
        let model = ComparisonWorkspaceModel(directory: f.root, lockDirectory: f.locks, readOnly: true)
        await model.restoreIfPresent(); await model.restoreIfPresent()
        #expect(model.records.count == 3 && model.isReadOnly)
        #expect(!model.canPrepare && !model.canStart)
        for record in model.records { await model.select(record.record.id); #expect(model.detail?.projection.record.id == record.record.id) }
        model.beginDecision(); await model.submitDecision()
        #expect(model.decisionDraft == nil)
        #expect(await model.prepareToQuit())
        let store = try ComparisonStore.open(directory: f.root.appendingPathComponent("Comparisons"), readOnly: true)
        defer { store.close() }
        for id in try store.comparisonIDs() { #expect(try store.load(id).record.decisions.isEmpty) }
    }

    @Test func unresolvedSubmissionLocksPayloadAndKeepsIDsUntilReceiptReadback() async throws {
        let f = try await ComparisonUIFixture.make(); defer { f.remove() }
        let fake = ComparisonUIEngine(prepared: f.prepared, records: f.records)
        await fake.setDecisionMode(.unconfirmed)
        let model = ComparisonWorkspaceModel(directory: f.root, lockDirectory: f.locks, engine: fake)
        await model.restoreIfPresent(); await model.select(f.records[0].id)
        model.beginDecision(); model.editDecision(choice: .partial, reason: "두 전제가 다릅니다", targets: [f.target], acknowledged: true)
        let command = try #require(model.decisionDraft?.commandID), decision = try #require(model.decisionDraft?.decisionID)
        await model.submitDecision()
        #expect(model.decisionDraft?.isLocked == true)
        model.editDecision(choice: .reject, reason: "바뀌면 안 됨", targets: [], acknowledged: false)
        #expect(model.decisionDraft?.reason == "두 전제가 다릅니다")
        await model.submitDecision(); await model.queryDecisionReceipt()
        #expect(await fake.decisionCount == 1)
        #expect(model.decisionDraft?.commandID == command && model.decisionDraft?.decisionID == decision)
        #expect(!(await model.prepareToQuit()))
        await fake.confirmReceipt(); await model.queryDecisionReceipt()
        #expect(model.decisionDraft == nil)
    }

    @Test func driftConfirmationAndRejectedReceiptPreserveDraftButDoNotResubmitAutomatically() async throws {
        let f = try await ComparisonUIFixture.make(); defer { f.remove() }
        let fake = ComparisonUIEngine(prepared: f.prepared, records: f.records)
        let model = ComparisonWorkspaceModel(directory: f.root, lockDirectory: f.locks, engine: fake)
        await model.restoreIfPresent(); await model.select(f.records[0].id)
        model.beginDecision(); model.editDecision(choice: .adoptCodex, reason: "저장된 범위", targets: [], acknowledged: false)
        let command = try #require(model.decisionDraft?.commandID)
        await fake.setDecisionMode(.drift); await model.submitDecision()
        #expect(model.decisionDraft?.commandID == command && model.decisionDraft?.isLocked == false)
        #expect(model.requiresHistoricalAcknowledgement)
        await fake.setDecisionMode(.reject)
        model.editDecision(choice: .adoptCodex, reason: "저장된 범위", targets: [], acknowledged: true)
        await model.submitDecision()
        #expect(model.decisionDraft?.reason == "저장된 범위")
        #expect(model.decisionDraft?.commandID != command && model.decisionDraft?.isLocked == false)
        #expect(await fake.decisionCount == 2)
    }

    @Test func unsavedDecisionProtectsNavigationWithoutSubmittingACommand() async throws {
        let f = try await ComparisonUIFixture.make(); defer { f.remove() }
        let fake = ComparisonUIEngine(prepared: f.prepared, records: f.records)
        let model = ComparisonWorkspaceModel(directory: f.root, lockDirectory: f.locks, engine: fake)
        await model.restoreIfPresent(); await model.select(f.records[0].id)
        model.beginDecision(); model.editDecision(choice: .deferDecision, reason: "추가 근거 필요", targets: [], acknowledged: false)
        await model.select(f.records[1].id)
        #expect(model.selectedID == f.records[0].id && model.navigationNeedsDiscard)
        model.discardDraftAndNavigate(); await model.select(f.records[1].id)
        #expect(model.selectedID == f.records[1].id)
        #expect(await fake.decisionCount == 0)
    }

    @Test func unsavedInputAlsoRequiresExplicitDiscardBeforeOpeningARecord() async throws {
        let f = try await ComparisonUIFixture.make(); defer { f.remove() }
        let model = ComparisonWorkspaceModel(directory: f.root, lockDirectory: f.locks)
        await model.restoreIfPresent(); model.beginNew(); model.form.question = "아직 저장하지 않은 입력"
        await model.select(f.records[0].id)
        #expect(model.selectedID == nil && model.navigationNeedsDiscard)
        #expect(model.form.question == "아직 저장하지 않은 입력")
        model.discardDraftAndNavigate(); await model.select(f.records[0].id)
        #expect(model.selectedID == f.records[0].id)
    }

    @Test func degradedAndResolvedUnknownOnlyOfferContractChoicesAndRawUsesSnapshot() async throws {
        let f = try await ComparisonUIFixture.make(); defer { f.remove() }
        let model = ComparisonWorkspaceModel(directory: f.root, lockDirectory: f.locks)
        await model.restoreIfPresent(); await model.select(f.records[1].id)
        #expect(model.allowedChoices == [.partial, .reject, .deferDecision])
        #expect(model.detail?.responses[.codex]?.claims.count == 1)
        #expect(model.detail?.input?.files[0].bytes == Data("let retry = 1\n".utf8))
        await model.select(f.records[2].id)
        #expect(model.allowedChoices == [.deferDecision])
        #expect(model.detail?.projection.availability == .unknown)
    }

    @Test func quitAggregationAttemptsEveryOwnerEvenWhenFirstFails() async {
        var attempts: [Int] = []
        let safe = await WorkspaceQuitCoordinator.drain([
            { attempts.append(1); return false }, { attempts.append(2); return true }, { attempts.append(3); return false }
        ])
        #expect(!safe && attempts == [1, 2, 3])
    }

    @Test func preparingPreviewPinsInputInvalidatesConsentAndKeepsInstalledProvidersBlocked() async throws {
        let f = try await ComparisonUIFixture.make(); defer { f.remove() }
        let location = f.root.appendingPathComponent("new-storage")
        let model = ComparisonWorkspaceModel(directory: location, lockDirectory: f.locks)
        model.form.repository = f.prepared.input.sourceRoot; model.form.question = "같은 입력"; model.form.criteria = "인용"
        await model.inspectCommit()
        #expect(model.catalog?.commitOID == f.prepared.input.commitOID)
        #expect(!FileManager.default.fileExists(atPath: location.appendingPathComponent("Comparisons").path))
        model.form.paths = ["Retry.swift"]
        await model.preparePreview()
        #expect(model.preview != nil && model.preview?.canStart == false && !model.canStart)
        #expect(model.previewInput?.inputID == model.preview?.inputID)
        model.transmissionConfirmed = true
        model.form.codex.explicitModel = true; model.form.codex.model = "exact-model"
        #expect(model.preview == nil && !model.transmissionConfirmed)
        #expect(await model.prepareToQuit())
    }

    @Test func changedRevisionKeepsReasonUntilExplicitTargetReviewAndRawBidiIsEscaped() async throws {
        let f = try await ComparisonUIFixture.make(); defer { f.remove() }
        let fake = ComparisonUIEngine(prepared: f.prepared, records: f.records)
        let model = ComparisonWorkspaceModel(directory: f.root, lockDirectory: f.locks, engine: fake)
        await model.restoreIfPresent(); await model.select(f.records[0].id); model.beginDecision()
        model.editDecision(choice: .deferDecision, reason: "초안 이유 보존", targets: [], acknowledged: false)
        await fake.advanceRevision(); await model.refresh()
        #expect(!model.decisionCanSave)
        model.reviewDecisionTargets()
        #expect(model.decisionDraft?.reason == "초안 이유 보존" && model.decisionCanSave)
        #expect(ComparisonDisplayText.safe("a\u{202E}b") == "a<U+202E>b")
        #expect(ComparisonDisplayText.numbered(Data("가\r\n끝\n".utf8)) == "1  가\n2  끝")
        #expect(ComparisonDisplayText.firstDifference(Data("가1".utf8), Data("가2".utf8)) == 3)
    }

    @Test func receiptExistenceCannotClearUnconfirmedDecisionUntilStorageIsConfirmed() async throws {
        let f = try await ComparisonUIFixture.make(); defer { f.remove() }
        let fake = ComparisonUIEngine(prepared: f.prepared, records: f.records)
        let model = ComparisonWorkspaceModel(directory: f.root, lockDirectory: f.locks, engine: fake)
        await model.restoreIfPresent(); await model.select(f.records[0].id); model.beginDecision()
        model.editDecision(choice: .deferDecision, reason: "저장 확인 대기", targets: [], acknowledged: false)
        await model.submitDecision(); await fake.confirmReceipt(); await fake.setStorageBlocked(true)
        await model.queryDecisionReceipt()
        #expect(model.decisionDraft?.isLocked == true && model.hasUnconfirmedCommand)
        await model.retryStorageOnly()
        #expect(model.decisionDraft == nil && !model.hasUnconfirmedCommand)
        #expect(await fake.decisionCount == 1)
    }

    @Test func corruptedRecordDoesNotHideOtherSavedRowsOrDisplayDamagedRawAsNormal() async throws {
        let f = try await ComparisonUIFixture.make(); defer { f.remove() }
        let record = f.records[0]
        let raw = f.root.appendingPathComponent("Comparisons/runs/" + record.id.uuidString.lowercased() + "/candidates/codex/response.utf8")
        try Data("damaged".utf8).write(to: raw)
        let model = ComparisonWorkspaceModel(directory: f.root, lockDirectory: f.locks, readOnly: true)
        await model.restoreIfPresent()
        #expect(model.records.count == 3)
        await model.select(record.id)
        #expect(model.detail?.outputs[.codex] == nil && model.allowedChoices.isEmpty)
        #expect(model.detail?.errors.isEmpty == false)
        #expect(await model.prepareToQuit())
    }

    @Test func lateDetailLoadCannotReplaceNewSelectionAndOldActionsDisappearDuringLoad() async throws {
        let f = try await ComparisonUIFixture.make(); defer { f.remove() }
        let fake = ComparisonUIEngine(prepared: f.prepared, records: f.records)
        let model = ComparisonWorkspaceModel(directory: f.root, lockDirectory: f.locks, engine: fake)
        await model.restoreIfPresent()
        await fake.holdInput(f.records[0].id)
        let old = Task { await model.select(f.records[0].id) }
        let deadline = ContinuousClock.now.advanced(by: .seconds(2))
        while !(await fake.inputEntered) && ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(2)) }
        #expect(await fake.inputEntered)
        #expect(model.detail == nil)
        await model.select(f.records[1].id)
        await fake.holdInput(nil); await old.value
        #expect(model.selectedID == f.records[1].id && model.detail?.projection.record.id == f.records[1].id)
        #expect(await fake.decisionCount == 0)
    }

    @Test func nativeExportRefusesNonemptyUnrelatedAndSymlinkRoots() throws {
        let root = URL(fileURLWithPath: "/private/tmp/ploc-comparison-ui." + UUID().uuidString)
        let link = URL(fileURLWithPath: "/private/tmp/ploc-comparison-ui." + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root); try? FileManager.default.removeItem(at: link) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        #expect(try ComparisonUIFixture.exportRoot(root.path).path == root.path)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: root)
        #expect(throws: (any Error).self) { try ComparisonUIFixture.exportRoot(link.path) }
        try Data("preserve".utf8).write(to: root.appendingPathComponent("sentinel"))
        #expect(throws: (any Error).self) { try ComparisonUIFixture.exportRoot(root.path) }
        #expect(throws: (any Error).self) { try ComparisonUIFixture.exportRoot("/private/tmp") }
    }

    @Test func richFixturePreservesLongRawClaimsAndAppendOnlyHistory() async throws {
        let f = try await ComparisonUIFixture.make(rich: true); defer { f.remove() }
        let model = ComparisonWorkspaceModel(directory: f.root, lockDirectory: f.locks, readOnly: true)
        await model.restoreIfPresent()
        #expect(model.records.count == 4)
        await model.select(f.records[0].id)
        #expect(model.detail?.projection.availability == .comparable)
        #expect(model.detail?.responses[.codex]?.claims.count == 16)
        #expect(model.detail?.input?.files[0].bytes.split(separator: 10).count == 160)
        let history = try #require(model.detail?.projection.record.decisions)
        #expect(history.count == 12 && history[1].supersedes == history[0].id)
        #expect(history.last?.reason.contains("합성 이력 12") == true)
        await model.select(f.records[3].id)
        #expect(model.detail?.projection.availability == .unavailable)
        #expect(model.detail?.outputs[.codex]?.response == Data("{invalid synthetic response".utf8))
        #expect(model.detail?.responses.isEmpty == true)
        #expect(await model.prepareToQuit())
    }

    @Test func nativeReadOnlyFixture() async throws {
        guard ProcessInfo.processInfo.environment["PLOC_UI_EXPORT"] == "1",
              let path = ProcessInfo.processInfo.environment["PLOC_COMPARISON_UI_ROOT"] else { return }
        let root = try ComparisonUIFixture.exportRoot(path)
        _ = try await ComparisonUIFixture.make(at: root, rich: true)
    }
}

private actor ComparisonUIEngine: ComparisonWorkspaceEngine {
    enum DecisionMode { case unconfirmed, drift, reject }
    let prepared: PreparedComparisonInput
    var records: [ComparisonRecord]
    var decisionCount = 0
    var mode = DecisionMode.unconfirmed
    var receipt: ComparisonReceipt?
    var receiptVisible = false
    var storageBlocked = false
    var inputHold: UUID?
    var inputEntered = false
    init(prepared: PreparedComparisonInput, records: [ComparisonRecord]) { self.prepared = prepared; self.records = records }
    func setDecisionMode(_ value: DecisionMode) { mode = value }
    func confirmReceipt() { receiptVisible = true; if let receipt { self.receipt = .init(commandID: receipt.commandID, payloadHash: receipt.payloadHash, acceptedRevision: receipt.acceptedRevision, comparisonID: receipt.comparisonID, kind: .decide, accepted: true) } }
    func advanceRevision() { for index in records.indices { records[index].revision += 1 } }
    func setStorageBlocked(_ value: Bool) { storageBlocked = value }
    func holdInput(_ value: UUID?) { inputHold = value }
    func recover() throws -> [ComparisonProjection] { records.map { .derive(record: $0) } }
    func comparisonIDs() throws -> [UUID] { records.map(\.id) }
    func state(_ id: UUID) throws -> ComparisonProjection { .derive(record: records.first { $0.id == id }!, storageBlocked: storageBlocked) }
    func input(_ id: UUID) async throws -> PreparedComparisonInput {
        if inputHold == id { inputEntered = true }
        while inputHold == id { try await Task.sleep(for: .milliseconds(2)) }
        return prepared
    }
    func output(_ id: UUID, slot: ComparisonSlot) throws -> ComparisonStoredOutput { .init(chunks: Data(), response: nil, hasOrphanTail: false, evidence: nil, claims: nil) }
    func preview(prepared: PreparedComparisonInput, codexSpec: ComparisonCandidateSpec, claudeSpec: ComparisonCandidateSpec, timeoutSeconds: Int, parentComparisonID: UUID?) async throws -> ComparisonPreview { throw ComparisonEngineError.blocked }
    func start(commandID: UUID, expectedRevision: UInt64, previewID: UUID, inputID: String, planDigest: String) async throws -> ComparisonReceipt { throw ComparisonEngineError.blocked }
    func cancel(commandID: UUID, expectedRevision: UInt64, comparisonID: UUID, slot: ComparisonSlot?) async throws -> ComparisonReceipt { throw ComparisonEngineError.blocked }
    func decide(commandID: UUID, expectedRevision: UInt64, comparisonID: UUID, decision: ComparisonDecision) async throws -> ComparisonReceipt {
        decisionCount += 1
        if mode == .drift { throw ComparisonEngineError.driftAcknowledgementRequired }
        let value = ComparisonReceipt(commandID: commandID, payloadHash: "synthetic", acceptedRevision: expectedRevision + 1, comparisonID: comparisonID, kind: .decide, accepted: mode != .reject)
        receipt = value
        if mode == .unconfirmed { throw ComparisonStoreError.storageBlocked }
        return value
    }
    func queryReceipt(_ id: UUID) throws -> ComparisonReceipt? { receiptVisible && receipt?.commandID == id ? receipt : nil }
    func retryStorageOnly() throws { storageBlocked = false }
    func prepareToQuit() async -> Bool { true }
}

private struct ComparisonUIFixture {
    let root: URL
    let prepared: PreparedComparisonInput
    let records: [ComparisonRecord]
    var locks: URL { root.appendingPathComponent("source-locks") }
    var target: ComparisonClaimTarget { .init(slot: .codex, attemptID: records[0].codex.id, outputHash: records[0].codex.responseHash!, claimID: "c1") }
    static func exportRoot(_ path: String) throws -> URL {
        let root = URL(fileURLWithPath: path)
        guard root.path == RuntimePath.canonical(root), root.deletingLastPathComponent().path == "/private/tmp",
              root.lastPathComponent.hasPrefix("ploc-comparison-ui."),
              (try FileManager.default.contentsOfDirectory(atPath: root.path)).isEmpty,
              (try FileManager.default.attributesOfItem(atPath: root.path)[.posixPermissions] as? Int) == 0o700 else { throw ComparisonStoreError.corrupt }
        return root
    }
    static func make(at supplied: URL? = nil, rich: Bool = false) async throws -> Self {
        let root = supplied ?? URL(fileURLWithPath: RuntimePath.canonical(FileManager.default.temporaryDirectory.appendingPathComponent("comparison-ui-" + UUID().uuidString)))
        let repo = root.appendingPathComponent("repo")
        try FileManager.default.createDirectory(at: repo, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        func git(_ args: [String]) throws {
            let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/git"); p.arguments = args; p.currentDirectoryURL = repo
            p.environment = ["PATH": "/usr/bin:/bin", "GIT_CONFIG_NOSYSTEM": "1", "GIT_CONFIG_GLOBAL": "/dev/null"]; p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
            try p.run(); p.waitUntilExit(); guard p.terminationStatus == 0 else { throw ComparisonStoreError.corrupt }
        }
        try git(["init", "-q"]); try git(["config", "user.email", "synthetic@example.invalid"]); try git(["config", "user.name", "Synthetic"])
        let source = "let retry = 1\n" + (rich ? (2...160).map { "// 줄 \($0) · 합성 긴 원문: 재시도·취소·같은 명령 ID의 경계를 확인합니다.\n" }.joined() : "")
        try Data(source.utf8).write(to: repo.appendingPathComponent("Retry.swift"))
        try git(["add", "."]); try git(["-c", "commit.gpgsign=false", "commit", "-qm", "synthetic"])
        let prepared = try await ComparisonInputBuilder(bundleDirectory: root.appendingPathComponent("bundles"), lockDirectory: root.appendingPathComponent("source-locks"))
            .prepare(.init(repository: repo, paths: ["Retry.swift"], question: "재시도 조건을 검토해 주세요", criteria: "선택 범위와 인용을 확인"))
        let store = try ComparisonStore.open(directory: root.appendingPathComponent("Comparisons")); defer { store.close() }
        var records: [ComparisonRecord] = []
        for kind in 0..<(rich ? 4 : 3) {
            var record = ComparisonRecord(plan: .init(input: prepared.input)); _ = try store.create(record: record, prepared: prepared)
            for slot in ComparisonSlot.allCases {
                let claims: [[String: Any]] = (1...(rich ? 16 : 1)).map { number in
                    let line = number == 1 ? "let retry = 1" : "// 줄 \(number) · 합성 긴 원문: 재시도·취소·같은 명령 ID의 경계를 확인합니다."
                    return ["id": "c\(number)", "kind": "inference", "text":
                        (slot == .codex ? "현재 범위만으로 재시도 누락을 판단할 수 없습니다." : "재시도 조건을 추가 확인해야 합니다.")
                            + (rich ? String(repeating: " 같은 명령 ID의 접수와 저장 확인을 분리합니다.", count: 7) : ""),
                        "citations": [["snapshot_id": prepared.input.snapshotID, "path": "Retry.swift", "start_line": number, "end_line": number,
                            "quote": slot == .claude && number == 1 ? "let retry = 2" : line]]]
                }
                let raw = kind == 3 ? Data("{invalid synthetic response".utf8) : try JSONSerialization.data(withJSONObject:
                    ["schema_version": 1, "input_id": prepared.input.inputID, "outcome": "findings",
                     "summary": "합성 응답 · 주장 타당성 미판정" + (rich ? String(repeating: " 긴 요약의 전체 내용을 접어서 제공합니다.", count: 20) : ""),
                     "claims": claims, "unknowns": ["호출자는 선택 범위 밖입니다."]], options: [.sortedKeys])
                let control = try store.finalizeArtifact(comparisonID: record.id, slot: slot, attemptID: record[slot].id, generation: record[slot].generation, response: raw)
                record = control.record
            }
            let old = record.revision; record.revision += 1; record.drift = .unchanged; record.driftObservedAt = Date()
            for slot in ComparisonSlot.allCases {
                record[slot].execution = .exited; record[slot].format = .valid; record[slot].coverage = .complete
                record[slot].capabilityAttested = true; record[slot].attestationIdentity = "synthetic-only"; record[slot].outcome = .findings; record[slot].claimIDs = (1...(rich ? 16 : 1)).map { "c\($0)" }; record[slot].processResolved = true
            }
            if kind == 1 { record.claude.execution = .failed; record.claude.failure = .timeout }
            if kind == 2 { record.claude.execution = .unknown; record.claude.processResolved = true }
            if kind == 3 { for slot in ComparisonSlot.allCases { record[slot].format = .invalid; record[slot].claimIDs = [] } }
            if rich {
                for number in 1...12 {
                    record.decisions.append(.init(revision: record.revision, choice: .deferDecision,
                        reason: "합성 이력 \(number): " + String(repeating: "호출자와 취소 경계의 추가 근거가 필요합니다. ", count: 18),
                        drift: .unchanged, driftObservedAt: Date(), historicalSnapshotAcknowledged: false, supersedes: record.decisions.last?.id))
                }
            }
            try store.commit(record: record, expectedRevision: old); records.append(record)
        }
        return .init(root: root, prepared: prepared, records: records)
    }
    func remove() { try? FileManager.default.removeItem(at: root) }
}
