import Foundation
import PlocCore
import PlocRuntime
import SwiftUI

/// Desktop actions use this single owner; views never open stores or provider handles.
protocol ComparisonWorkspaceEngine: Sendable {
    func recover() async throws -> [ComparisonProjection]
    func comparisonIDs() async throws -> [UUID]
    func state(_ id: UUID) async throws -> ComparisonProjection
    func input(_ id: UUID) async throws -> PreparedComparisonInput
    func output(_ id: UUID, slot: ComparisonSlot) async throws -> ComparisonStoredOutput
    func preview(prepared: PreparedComparisonInput, codexSpec: ComparisonCandidateSpec, claudeSpec: ComparisonCandidateSpec,
                 timeoutSeconds: Int, parentComparisonID: UUID?) async throws -> ComparisonPreview
    func start(commandID: UUID, expectedRevision: UInt64, previewID: UUID, inputID: String, planDigest: String) async throws -> ComparisonReceipt
    func cancel(commandID: UUID, expectedRevision: UInt64, comparisonID: UUID, slot: ComparisonSlot?) async throws -> ComparisonReceipt
    func decide(commandID: UUID, expectedRevision: UInt64, comparisonID: UUID, decision: ComparisonDecision) async throws -> ComparisonReceipt
    func queryReceipt(_ id: UUID) async throws -> ComparisonReceipt?
    func retryStorageOnly() async throws
    func prepareToQuit() async -> Bool
}
extension ComparisonEngine: ComparisonWorkspaceEngine {}

struct ComparisonCandidateDraft: Equatable {
    var explicitModel = false
    var model = ""
    var explicitEffort = false
    var effort = ""
    func spec(_ slot: ComparisonSlot) -> ComparisonCandidateSpec {
        .init(slot: slot, model: explicitModel ? .explicit(model) : .providerDefault,
              effort: explicitEffort ? .explicit(effort) : .providerDefault)
    }
    var isValid: Bool { (!explicitModel || !model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        && (!explicitEffort || !effort.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        && model.utf8.count <= 1_024 && effort.utf8.count <= 1_024 }
}
struct ComparisonForm: Equatable {
    var repository = ""
    var ref = "HEAD"
    var paths = Set<String>()
    var rules = Set<String>()
    var question = ""
    var constraints = ""
    var criteria = ""
    var codex = ComparisonCandidateDraft()
    var claude = ComparisonCandidateDraft()
    var timeoutSeconds = 300
}
struct ComparisonDetail {
    let projection: ComparisonProjection
    let input: ComparisonInput?
    let prompt: Data?
    let outputs: [ComparisonSlot: ComparisonStoredOutput]
    let responses: [ComparisonSlot: ComparisonResponse]
    let errors: [String]
}
struct ComparisonDecisionDraft {
    var commandID = UUID()
    var decisionID = UUID()
    let comparisonID: UUID
    let revision: UInt64
    let supersedes: UUID?
    var choice: ComparisonChoice?
    var reason = ""
    var targets = Set<ComparisonClaimTarget>()
    var acknowledged = false
    var isLocked = false
}
enum ComparisonReadingPane: Hashable { case candidate(ComparisonSlot), locations }
struct ComparisonReadingState {
    var selectedSlot = ComparisonSlot.codex
    var locationOrder = false
    var anchors: [ComparisonReadingPane: String] = [:]
    var drawerHeight: Double = 240
}

@MainActor final class ComparisonWorkspaceModel: ObservableObject {
    let directory: URL
    let lockDirectory: URL
    let isReadOnly: Bool
    @Published var form = ComparisonForm() {
        didSet {
            guard form != oldValue else { return }
            preview = nil; previewInput = nil; transmissionConfirmed = false; startCommandID = nil
            if form.repository != oldValue.repository || form.ref != oldValue.ref { catalog = nil }
        }
    }
    @Published private(set) var catalog: ComparisonSourceCatalog?
    @Published private(set) var records: [ComparisonProjection] = []
    @Published private(set) var selectedID: UUID?
    @Published private(set) var detail: ComparisonDetail?
    @Published private(set) var preview: ComparisonPreview?
    @Published private(set) var previewInput: ComparisonInput?
    @Published private(set) var observation: ComparisonSourceObservation?
    @Published var transmissionConfirmed = false
    @Published private(set) var isPreparing = false
    @Published private(set) var isBusy = false
    @Published private(set) var errorMessage: String?
    @Published private(set) var decisionDraft: ComparisonDecisionDraft?
    @Published private(set) var requiresHistoricalAcknowledgement = false
    @Published private(set) var navigationNeedsDiscard = false
    @Published private(set) var ownsEngine = false
    @Published private(set) var isLoadingDetail = false
    @Published private var readingStates: [UUID: ComparisonReadingState] = [:]
    private var engine: (any ComparisonWorkspaceEngine)?
    private var restored = false
    private var closing = false
    private var selectionGeneration = UUID()
    private var preparation: Task<PreparedComparisonInput, Error>?
    private var inspection: Task<ComparisonSourceCatalog, Error>?
    private var scratchRoot: URL?
    private var parentComparisonID: UUID?
    private var startCommandID: UUID?
    private var formBaseline = ComparisonForm()
    private var pendingStart: (UUID, ComparisonPreview)?
    private var pendingCancel: (UUID, UUID, UInt64, ComparisonSlot?)?
    private struct Submission { let commandID: UUID; let comparisonID: UUID; let revision: UInt64; let decision: ComparisonDecision }
    private var pendingDecision: Submission?

    init(directory: URL = AgentWorkspaceModel.storageDirectory(), lockDirectory: URL, readOnly: Bool = false,
         engine: (any ComparisonWorkspaceEngine)? = nil) {
        self.directory = URL(fileURLWithPath: RuntimePath.canonical(directory)); self.lockDirectory = lockDirectory; isReadOnly = readOnly
        self.engine = engine; ownsEngine = engine != nil
    }
    var hasActiveRun: Bool { records.contains { [$0.record.codex, $0.record.claude].contains { $0.execution.isActive } } }
    var readingState: ComparisonReadingState { readingState(for: selectedID) }
    func readingState(for id: UUID?) -> ComparisonReadingState { id.flatMap { readingStates[$0] } ?? .init() }
    func updateReadingState(for id: UUID? = nil, _ update: (inout ComparisonReadingState) -> Void) {
        guard let id = id ?? selectedID else { return }
        var value = readingStates[id] ?? .init()
        update(&value); readingStates[id] = value
    }
    var hasDraft: Bool { decisionDraft != nil || (selectedID == nil && (form != formBaseline || preview != nil)) }
    var hasUnconfirmedCommand: Bool { pendingDecision != nil || pendingStart != nil || pendingCancel != nil }
    var canPrepare: Bool { !isReadOnly && !closing && !isPreparing && !isBusy && !hasUnconfirmedCommand
        && !records.contains { $0.blockReason != nil } }
    var inputProblem: String? {
        guard catalog != nil else { return "프로젝트와 커밋을 확인하고 파일을 선택하세요." }
        if form.paths.isEmpty || form.paths.count > 32 { return "파일은 1~32개를 선택하세요." }
        if selectedFileBytes > 64 * 1_024 { return "파일 합계가 64 KiB를 넘습니다." }
        if form.question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || form.criteria.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return "질문과 검토 기준을 입력하세요." }
        if form.question.utf8.count > 8 * 1_024 || form.constraints.utf8.count > 8 * 1_024 || form.criteria.utf8.count > 4 * 1_024 { return "질문·제약은 각 8 KiB, 기준은 4 KiB 이하여야 합니다." }
        if !form.codex.isValid || !form.claude.isValid { return "명시 모델과 effort 값을 입력하세요. 적용은 미검증입니다." }
        return nil
    }
    var selectedFileBytes: Int { catalog?.files.filter { form.paths.contains($0.path) }.reduce(0) { $0 + $1.byteCount } ?? 0 }
    var canStart: Bool { canPrepare && preview?.canStart == true && transmissionConfirmed }
    var allowedChoices: Set<ComparisonChoice> { isReadOnly ? [] : detail?.projection.allowedChoices ?? [] }
    var activeID: UUID? { records.first { [$0.record.codex, $0.record.claude].contains { $0.execution.isActive } }?.record.id }
    var decisionCanSave: Bool {
        guard !isReadOnly, !closing, !isBusy, let draft = decisionDraft, !draft.isLocked,
              draft.revision == detail?.projection.record.revision,
              let choice = draft.choice, allowedChoices.contains(choice), !draft.reason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              draft.reason.utf8.count <= 4_096 else { return false }
        if requiresHistoricalAcknowledgement && [.adoptCodex, .adoptClaude, .partial].contains(choice) && !draft.acknowledged { return false }
        return choice != .partial || !draft.targets.isEmpty
    }
    private func openEngine() throws -> any ComparisonWorkspaceEngine {
        if let engine { return engine }
        if !isReadOnly && !FileManager.default.fileExists(atPath: directory.path) {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        }
        let store = try ComparisonStore.open(directory: directory.appendingPathComponent("Comparisons"), readOnly: isReadOnly)
        let value = ComparisonEngine(store: store); engine = value; ownsEngine = true
        return value
    }
    func restoreIfPresent() async {
        guard !restored else { return }; restored = true
        guard engine != nil || FileManager.default.fileExists(atPath: directory.appendingPathComponent("Comparisons").path) else { return }
        do {
            let owner = try openEngine()
            records = try await owner.recover().sorted { $0.record.createdAt > $1.record.createdAt }
            if selectedID == nil, let first = records.first { await select(first.record.id) }
        } catch { errorMessage = "비교 기록을 열지 못했습니다. 원본은 보존됩니다. " + error.localizedDescription }
    }
    func refresh() async {
        guard let engine else { return }
        do {
            let ids = try await engine.comparisonIDs()
            var values: [ComparisonProjection] = []
            for id in ids { values.append(try await engine.state(id)) }
            records = values.sorted { $0.record.createdAt > $1.record.createdAt }
            if let id = selectedID { await loadDetail(id) }
        } catch { errorMessage = "비교 기록 재조회 실패: " + error.localizedDescription }
    }
    func select(_ id: UUID) async {
        if selectedID != id && hasDraft { navigationNeedsDiscard = true; return }
        selectedID = id; selectionGeneration = UUID(); preview = nil; observation = nil; detail = nil
        let token = selectionGeneration; isLoadingDetail = true
        await loadDetail(id)
        if token == selectionGeneration { isLoadingDetail = false }
    }
    private func loadDetail(_ id: UUID) async {
        guard let engine else { return }
        let token = selectionGeneration
        do {
            let projection = try await engine.state(id)
            var input: ComparisonInput?, prompt: Data?, outputs: [ComparisonSlot: ComparisonStoredOutput] = [:]
            var responses: [ComparisonSlot: ComparisonResponse] = [:], errors: [String] = []
            do { let saved = try await engine.input(id); input = try saved.readVerifiedInput(); prompt = saved.prompt }
            catch { errors.append("저장 입력을 검증할 수 없습니다. 정상 코드로 표시하지 않습니다.") }
            for slot in ComparisonSlot.allCases {
                do {
                    let output = try await engine.output(id, slot: slot); outputs[slot] = output
                    if let input, let raw = output.response, projection.record[slot].format == .valid {
                        responses[slot] = try ComparisonResponseParser.parse(raw, input: input)
                    }
                } catch { errors.append("\(slot.title) 저장 원문을 검증할 수 없습니다.") }
            }
            guard selectedID == id, token == selectionGeneration else { return }
            let safe = errors.isEmpty ? projection : ComparisonProjection.derive(record: projection.record,
                inputState: input == nil ? .corrupt : .ready, outputCorrupt: !errors.isEmpty)
            detail = .init(projection: safe, input: input, prompt: prompt, outputs: outputs, responses: responses, errors: errors)
        } catch { if selectedID == id { errorMessage = "선택한 기록을 읽지 못했습니다. " + error.localizedDescription } }
    }
    func discardDraftAndNavigate() {
        guard !hasUnconfirmedCommand && !isBusy else { return }
        decisionDraft = nil; navigationNeedsDiscard = false
        if selectedID == nil { form = formBaseline; editInput() }
    }
    func beginNew() {
        guard canPrepare else { return }
        guard decisionDraft == nil else { navigationNeedsDiscard = true; return }
        selectedID = nil; detail = nil; preview = nil; previewInput = nil; parentComparisonID = nil
        form.question = ""; form.constraints = ""; form.criteria = ""; errorMessage = nil
        formBaseline = form
    }
    func inspectCommit() async {
        guard canPrepare else { return }; isPreparing = true
        defer { isPreparing = false; inspection = nil }
        let original = form
        do {
            let builder = ComparisonInputBuilder(bundleDirectory: directory.appendingPathComponent("unused"), lockDirectory: lockDirectory)
            let task = Task { try await builder.catalog(repository: URL(fileURLWithPath: original.repository), ref: original.ref) }
            inspection = task
            let value = try await task.value
            guard !task.isCancelled, form == original, !closing else { return }
            form.paths = []; form.rules = []; catalog = value; errorMessage = nil
        } catch { catalog = nil; errorMessage = error.localizedDescription }
    }
    func preparePreview() async {
        guard canPrepare, inputProblem == nil, let catalog else { return }
        let original = form; isPreparing = true; errorMessage = nil
        defer { isPreparing = false; preparation = nil }
        do {
            cleanScratch()
            let scratch = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent("ploc-comparison-input-" + UUID().uuidString)
            scratchRoot = scratch
            let builder = ComparisonInputBuilder(bundleDirectory: scratch, lockDirectory: lockDirectory)
            let request = ComparisonInputRequest(repository: URL(fileURLWithPath: original.repository), ref: catalog.commitOID,
                paths: original.paths.sorted(by: ComparisonDigest.pathPrecedes), question: original.question, constraints: original.constraints,
                criteria: original.criteria, referenceRulePaths: original.rules.sorted(by: ComparisonDigest.pathPrecedes))
            let task = Task { try await builder.prepare(request) }; preparation = task
            let value = try await task.value
            guard !task.isCancelled, form == original, !closing else { return }
            let owner = try openEngine()
            let candidate = try await owner.preview(prepared: value, codexSpec: original.codex.spec(.codex), claudeSpec: original.claude.spec(.claude), timeoutSeconds: original.timeoutSeconds, parentComparisonID: parentComparisonID)
            guard form == original, !closing else { return }
            preview = candidate; previewInput = value.input; transmissionConfirmed = false; startCommandID = UUID()
            observation = await ComparisonSourceObserver.observe(value.input)
        } catch is CancellationError { errorMessage = "입력 준비를 중단했습니다. 입력 폼은 보존됩니다." }
        catch { errorMessage = error.localizedDescription }
    }
    func cancelPreparation() { preparation?.cancel(); inspection?.cancel() }
    func editInput() { preview = nil; previewInput = nil; transmissionConfirmed = false; startCommandID = nil }
    func newFromSelected(useStoredInput: Bool) async {
        guard canPrepare, let detail, decisionDraft == nil else { return }
        let record = detail.projection.record
        parentComparisonID = record.id
        form.repository = record.sourceRoot; form.ref = record.commitOID; form.question = record.question
        form.codex = .init(spec: record.codex.spec); form.claude = .init(spec: record.claude.spec); form.timeoutSeconds = record.timeoutSeconds
        if let input = detail.input {
            form.paths = Set(input.files.map(\.path)); form.rules = Set(input.referenceRulePaths)
            form.constraints = input.constraints; form.criteria = input.criteria
        }
        selectedID = nil; self.detail = nil
        guard useStoredInput, let engine else { catalog = nil; return }
        do {
            let saved = try await engine.input(record.id)
            let value = try await engine.preview(prepared: saved, codexSpec: record.codex.spec, claudeSpec: record.claude.spec,
                timeoutSeconds: record.timeoutSeconds, parentComparisonID: record.id)
            preview = value; previewInput = saved.input; transmissionConfirmed = false; startCommandID = UUID()
        } catch { errorMessage = "보존 입력을 사용할 수 없습니다. " + error.localizedDescription }
    }
    func start() async {
        guard canStart, let preview, let engine, let commandID = startCommandID else { return }
        let token = selectionGeneration
        pendingStart = (commandID, preview); isBusy = true
        defer { isBusy = false }
        do {
            let receipt = try await engine.start(commandID: commandID, expectedRevision: 0, previewID: preview.id, inputID: preview.inputID, planDigest: preview.planDigest)
            pendingStart = nil; self.preview = nil; self.previewInput = nil; formBaseline = form
            if token == selectionGeneration { await select(receipt.comparisonID) }
            await refresh()
        } catch { errorMessage = "실행 접수 미확인 · 같은 명령 ID의 기록을 확인하세요. " + error.localizedDescription }
    }
    func cancel(_ slot: ComparisonSlot?) async {
        guard !isReadOnly, !isBusy, pendingCancel == nil, let engine, let record = detail?.projection.record else { return }
        let id = UUID(); pendingCancel = (id, record.id, record.revision, slot); isBusy = true
        defer { isBusy = false }
        do {
            _ = try await engine.cancel(commandID: id, expectedRevision: record.revision, comparisonID: record.id, slot: slot)
            pendingCancel = nil; await refresh()
        } catch { errorMessage = "중단 접수 미확인 · 기록을 확인하세요. " + error.localizedDescription }
    }
    func beginDecision() {
        guard !isReadOnly, decisionDraft == nil, let record = detail?.projection.record, !allowedChoices.isEmpty else { return }
        decisionDraft = .init(comparisonID: record.id, revision: record.revision, supersedes: record.decisions.last?.id)
        requiresHistoricalAcknowledgement = detail?.projection.drift != .unchanged
    }
    /// A changed target is reviewed explicitly; old text survives and a new unsubmitted command is created.
    func reviewDecisionTargets() {
        guard let old = decisionDraft, !old.isLocked, let record = detail?.projection.record,
              record.id == old.comparisonID else { return }
        var draft = ComparisonDecisionDraft(comparisonID: record.id, revision: record.revision, supersedes: record.decisions.last?.id)
        draft.choice = old.choice; draft.reason = old.reason
        draft.targets = old.targets.filter { target in
            let attempt = record[target.slot]
            return attempt.isUsable && target.attemptID == attempt.id && target.outputHash == attempt.responseHash && attempt.claimIDs.contains(target.claimID)
        }
        decisionDraft = draft
    }
    func editDecision(choice: ComparisonChoice?, reason: String, targets: Set<ComparisonClaimTarget>, acknowledged: Bool) {
        guard var value = decisionDraft, !value.isLocked else { return }
        value.choice = choice; value.reason = reason; value.targets = targets; value.acknowledged = acknowledged; decisionDraft = value
    }
    func toggleClaim(_ target: ComparisonClaimTarget) {
        guard var draft = decisionDraft, !draft.isLocked, let record = detail?.projection.record, record[target.slot].isUsable else { return }
        if !draft.targets.insert(target).inserted { draft.targets.remove(target) }; decisionDraft = draft
    }
    func submitDecision() async {
        guard decisionCanSave, var draft = decisionDraft, let choice = draft.choice, let engine else { return }
        let targets = draft.targets.filter { choice == .partial || (choice == .adoptCodex && $0.slot == .codex) || (choice == .adoptClaude && $0.slot == .claude) }
            .sorted { $0.slot.rawValue + $0.claimID < $1.slot.rawValue + $1.claimID }
        let decision = ComparisonDecision(id: draft.decisionID, revision: draft.revision, choice: choice, targets: targets,
            reason: draft.reason, drift: detail?.projection.drift ?? .unavailable, driftObservedAt: Date(),
            historicalSnapshotAcknowledged: draft.acknowledged, supersedes: draft.supersedes)
        let submission = Submission(commandID: draft.commandID, comparisonID: draft.comparisonID, revision: draft.revision, decision: decision)
        pendingDecision = submission; draft.isLocked = true; decisionDraft = draft; isBusy = true
        defer { isBusy = false }
        do {
            let receipt = try await engine.decide(commandID: submission.commandID, expectedRevision: submission.revision, comparisonID: submission.comparisonID, decision: submission.decision)
            await applyDecisionReceipt(receipt)
        } catch ComparisonEngineError.driftAcknowledgementRequired {
            pendingDecision = nil; draft.isLocked = false; decisionDraft = draft; requiresHistoricalAcknowledgement = true
            errorMessage = "현재 코드가 아닌 저장된 커밋 범위에 대한 판단임을 확인하세요."
        } catch ComparisonEngineError.conflict {
            pendingDecision = nil; draft.isLocked = false; decisionDraft = draft
            errorMessage = "대상 상태가 바뀌어 저장하지 않았습니다. 현재 결과를 확인하세요."
        } catch { errorMessage = "판단 반영 미확인 · 입력을 잠갔습니다. 같은 명령 ID로 기록을 다시 읽으세요. " + error.localizedDescription }
    }
    private func applyDecisionReceipt(_ receipt: ComparisonReceipt) async {
        guard let pendingDecision, receipt.commandID == pendingDecision.commandID, receipt.comparisonID == pendingDecision.comparisonID else { return }
        do {
            guard let engine, try await engine.state(receipt.comparisonID).blockReason != .storage else {
                errorMessage = "접수 기록은 있지만 저장 확인은 미완료입니다. 초안과 같은 ID를 보존하고 저장만 재시도하세요."
                return
            }
        } catch {
            errorMessage = "접수 기록은 있지만 저장 상태를 확인하지 못했습니다. 초안과 같은 ID를 보존합니다."
            return
        }
        self.pendingDecision = nil
        if receipt.accepted { decisionDraft = nil; errorMessage = nil }
        else if var draft = decisionDraft {
            draft.isLocked = false; draft.commandID = UUID(); draft.decisionID = UUID(); decisionDraft = draft
            errorMessage = "판단이 거절되었습니다. 이유와 대상을 확인한 뒤 명시적으로 다시 저장하세요."
        }
        await refresh()
        if !receipt.accepted { reviewDecisionTargets() }
    }
    func queryDecisionReceipt() async {
        guard let engine, let pendingDecision else { return }
        do {
            if let receipt = try await engine.queryReceipt(pendingDecision.commandID) { await applyDecisionReceipt(receipt) }
            else { errorMessage = "판단 반영 미확인 · 접수 기록이 아직 없습니다. 입력과 같은 ID를 보존합니다." }
        } catch { errorMessage = "판단 접수 조회 실패 · 입력과 같은 ID를 보존합니다. " + error.localizedDescription }
    }
    func queryCommands() async {
        await queryDecisionReceipt()
        guard let engine else { return }
        do {
            if let pendingStart, let receipt = try await engine.queryReceipt(pendingStart.0) {
                if try await engine.state(receipt.comparisonID).blockReason != .storage {
                    self.pendingStart = nil; preview = nil; formBaseline = form; await select(receipt.comparisonID)
                }
            }
            if let pendingCancel, try await engine.queryReceipt(pendingCancel.0) != nil,
               try await engine.state(pendingCancel.1).blockReason != .storage { self.pendingCancel = nil }
            await refresh()
        } catch { errorMessage = "접수 기록을 확인하지 못했습니다. 같은 ID를 보존합니다. " + error.localizedDescription }
    }
    func retryStorageOnly() async {
        guard let engine, !isBusy else { return }; isBusy = true
        defer { isBusy = false }
        do { try await engine.retryStorageOnly(); await queryCommands(); await refresh() }
        catch { errorMessage = "저장만 재시도 실패: " + error.localizedDescription }
    }
    func observeSelectedSource() async {
        guard !isReadOnly, let input = detail?.input else { return }
        let id = selectedID, value = await ComparisonSourceObserver.observe(input)
        if id == selectedID { observation = value }
    }
    func prepareToQuit() async -> Bool {
        closing = true; cancelPreparation()
        let drained = await engine?.prepareToQuit() ?? true
        let safe = drained && !isPreparing && !isBusy && !hasUnconfirmedCommand
        if safe { cleanScratch() }
        return safe
    }
    private func cleanScratch() { if let scratchRoot { try? FileManager.default.removeItem(at: scratchRoot) }; scratchRoot = nil }
}

private extension ComparisonCandidateDraft {
    init(spec: ComparisonCandidateSpec) {
        if case .explicit(let value) = spec.model { explicitModel = true; model = value }
        if case .explicit(let value) = spec.effort { explicitEffort = true; effort = value }
    }
}
extension ComparisonSlot { var title: String { self == .codex ? "Codex" : "Claude" } }
extension ComparisonChoice {
    var title: String {
        switch self { case .adoptCodex: "Codex 채택"; case .adoptClaude: "Claude 채택"; case .partial: "일부 채택"; case .reject: "기각"; case .deferDecision: "보류" }
    }
}
@MainActor enum WorkspaceQuitCoordinator {
    static func drain(_ owners: [() async -> Bool]) async -> Bool {
        var safe = true
        for owner in owners { let result = await owner(); safe = result && safe }
        return safe
    }
}
