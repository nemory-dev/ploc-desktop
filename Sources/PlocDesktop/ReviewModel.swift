import AppKit
import PlocCore
import SwiftUI
import UniformTypeIdentifiers

@MainActor
final class ReviewModel: ObservableObject {
    @Published var snapshots: [Snapshot] = []
    @Published var selections: [ThreadSelection] = []
    @Published var selectedID: String?
    @Published var loaded: LoadedSnapshot?
    @Published var showSearch = true
    @Published var query = "" {
        didSet { if query != oldValue, !isRestoring { searchChanged() } }
    }
    @Published var requestsOnly = false {
        didSet { if requestsOnly != oldValue, !isRestoring { searchChanged() } }
    }
    @Published var searchResults: [SearchResult] = []
    @Published var selectedResultID: String?
    @Published var targetEventID: String?
    @Published var targetAnchor: EvidenceAnchor?
    @Published var readingEventID: String? {
        didSet { if readingEventID != oldValue { savePosition() } }
    }
    @Published var isSearching = false
    @Published var isStarting = true
    @Published var isPreparingIndex = false
    @Published var isSelectingRevision = false
    @Published var isImporting = false
    @Published var isDeleting = false
    @Published var isLoading = false
    @Published var needsDeletionRetry = false
    @Published var errorMessage: String?
    @Published var indexError: String?
    @Published var searchError: String?
    @Published var positionError: String?
    @Published var notice: String?
    private var importTask: Task<Void, Never>?
    private var searchTask: Task<Void, Never>?
    private var positionTask: Task<Void, Never>?
    private var loadToken = UUID()
    private var searchToken = UUID()
    private var positionToken = UUID()
    private var didStart = false
    private var isRestoring = false
    let store: SnapshotStore

    var isMutating: Bool { isImporting || isDeleting || isSelectingRevision }
    var canMutate: Bool { !isStarting && !isMutating && !isPreparingIndex }
    var hasQuery: Bool { !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    init(store: SnapshotStore? = nil) {
        if let store {
            self.store = store
            return
        }
        let arguments = ProcessInfo.processInfo.arguments
        let directory: URL
        if let index = arguments.firstIndex(of: "--storage-directory"), index + 1 < arguments.count {
            directory = URL(fileURLWithPath: arguments[index + 1], isDirectory: true)
        } else {
            directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("PlocDesktop", isDirectory: true)
        }
        self.store = SnapshotStore(directory: directory)
    }

    func start() async {
        guard !didStart else { return }
        didStart = true
        let initialLoadToken = loadToken
        let initialSearchToken = searchToken
        defer { isStarting = false }
        await refresh()
        guard errorMessage == nil else { return }
        do {
            if let state = try await store.readingState(), loadToken == initialLoadToken,
               searchToken == initialSearchToken, selectedID == nil {
                isRestoring = true
                query = state.query
                requestsOnly = state.requestsOnly
                if let snapshotID = state.snapshotID {
                    if snapshots.contains(where: { $0.id == snapshotID }) {
                        selectedID = snapshotID
                        readingEventID = state.eventID
                        targetEventID = state.eventID
                        showSearch = false
                    } else {
                        notice = "이전에 읽던 기록이 없어 검색 화면을 열었습니다."
                    }
                }
                isRestoring = false
                if !showSearch { await loadSelection() }
            }
        } catch is CancellationError {}
        catch { positionError = "읽던 위치를 복원하지 못했습니다. " + message(error) }
        isRestoring = false
        await prepareIndex()
    }

    func refresh() async {
        do {
            snapshots = try await store.list()
            selections = try await store.threadSelections()
            errorMessage = nil
        } catch is CancellationError {}
        catch { report(error) }
    }

    func retryLoading() async {
        await refresh()
        await loadSelection()
        if errorMessage == nil { await prepareIndex() }
    }

    func prepareIndex(rebuild: Bool = false) async {
        guard !isPreparingIndex, !isMutating else { return }
        isPreparingIndex = true
        indexError = nil
        invalidateSearch()
        do {
            if rebuild { try await store.rebuildSearchIndex() }
            else { try await store.prepareSearchIndex() }
            selections = try await store.threadSelections()
        } catch is CancellationError {}
        catch { indexError = "검색 준비를 완료하지 못했습니다. " + message(error) }
        isPreparingIndex = false
        if indexError == nil { scheduleSearch() }
    }

    func loadSelection() async {
        let token = UUID()
        loadToken = token
        loaded = nil
        isLoading = false
        guard let id = selectedID else { return }
        isLoading = true
        defer { if loadToken == token { isLoading = false } }
        do {
            let result = try await store.load(id)
            try Task.checkCancellation()
            guard selectedID == id, loadToken == token else { return }
            if let targetEventID, !result.inspection.events.contains(where: { $0.id == targetEventID }) {
                self.targetEventID = nil
                targetAnchor = nil
                readingEventID = nil
                notice = "이전에 읽던 메시지가 없어 대화 처음을 열었습니다."
            }
            loaded = result
            savePosition()
        } catch is CancellationError {}
        catch { if selectedID == id, loadToken == token { report(error) } }
    }

    func browse(_ snapshotID: String) {
        guard !isDeleting else { return }
        selectedID = snapshotID
        loaded = nil
        targetEventID = nil
        targetAnchor = nil
        readingEventID = nil
        showSearch = false
        Task { await loadSelection() }
        savePosition()
    }

    func open(_ result: SearchResult, match: SearchMatch) {
        guard !isDeleting else { return }
        selectedResultID = result.id
        selectedID = result.snapshotID
        targetEventID = match.eventID
        targetAnchor = match.anchor
        readingEventID = match.eventID
        showSearch = false
        if loaded?.snapshot.id != result.snapshotID {
            loaded = nil
            Task { await loadSelection() }
        }
        savePosition()
    }

    func returnToSearch() {
        showSearch = true
        savePosition()
    }

    func searchNow() {
        scheduleSearch(delay: false)
    }

    func selectRevision(_ snapshotID: String) async {
        guard canMutate else { return }
        isSelectingRevision = true
        invalidateSearch()
        errorMessage = nil
        do {
            try await store.selectActiveSnapshot(snapshotID)
            selections = try await store.threadSelections()
            notice = "이 리비전을 검색 대상으로 선택했습니다."
        } catch is CancellationError {}
        catch { report(error) }
        isSelectingRevision = false
        scheduleSearch()
    }

    func chooseFile() {
        guard canMutate else { return }
        let panel = NSOpenPanel()
        panel.title = "Codex / Claude Code JSONL 기록 가져오기"
        panel.message = "선택한 파일의 원문을 이 Mac에 복사해 보관합니다. 원본 파일은 변경하지 않습니다."
        panel.allowedContentTypes = [UTType(filenameExtension: "jsonl") ?? .data]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let scoped = url.startAccessingSecurityScopedResource()
        isImporting = true
        invalidateSearch()
        errorMessage = nil
        notice = "기록을 읽고 저장하고 있습니다."
        importTask = Task {
            defer {
                if scoped { url.stopAccessingSecurityScopedResource() }
                isImporting = false
                importTask = nil
                scheduleSearch()
            }
            do {
                let result = try await store.importFile(url)
                // A commit may finish just before cancellation: read the committed state in a fresh task.
                let state = try await Task { (try await store.list(), try await store.threadSelections()) }.value
                snapshots = state.0
                selections = state.1
                targetAnchor = nil
                targetEventID = nil
                readingEventID = nil
                selectedResultID = nil
                selectedID = result.snapshot.id
                showSearch = false
                Task { await loadSelection() }
                notice = result.duplicate ? "이미 저장된 파일입니다. 기존 원문을 열었습니다."
                    : "가져왔습니다. \(result.snapshot.sourceKind.displayName) 대화와 원문을 확인해 주세요."
                savePosition()
            } catch is CancellationError {
                notice = "가져오기를 취소했습니다."
            } catch { report(error) }
        }
    }

    func cancelImport() {
        importTask?.cancel()
        notice = "취소 요청을 처리하고 있습니다."
    }

    func deleteAll() async {
        guard canMutate else { return }
        isDeleting = true
        invalidateSearch()
        positionTask?.cancel()
        positionToken = UUID()
        loadToken = UUID()
        errorMessage = nil
        defer { isDeleting = false }
        do {
            try await store.deleteAll()
            needsDeletionRetry = false
            isRestoring = true
            selectedID = nil
            loaded = nil
            snapshots = []
            selections = []
            targetEventID = nil
            targetAnchor = nil
            readingEventID = nil
            selectedResultID = nil
            query = ""
            requestsOnly = false
            showSearch = true
            isRestoring = false
            isLoading = false
            indexError = nil
            positionError = nil
            notice = "이 앱의 로컬 원문·검색 색인·근거 연결을 모두 삭제했습니다."
        } catch {
            needsDeletionRetry = true
            // Deletion may have committed before cleanup failed. Reflect the actual DB.
            selectedID = nil
            loaded = nil
            showSearch = true
            await refresh()
            report(error)
        }
    }

    func savePosition() {
        guard !isRestoring, !isDeleting, didStart else { return }
        positionTask?.cancel()
        let token = UUID()
        positionToken = token
        let state = ReadingState(snapshotID: showSearch ? nil : selectedID,
                                 eventID: showSearch ? nil : readingEventID,
                                 query: query, requestsOnly: requestsOnly)
        positionTask = Task {
            do {
                try await Task.sleep(for: .milliseconds(150))
                try Task.checkCancellation()
                try await store.saveReadingState(state)
                if positionToken == token { positionError = nil }
            } catch is CancellationError {}
            catch {
                if positionToken == token {
                    positionError = "읽던 위치를 저장하지 못했습니다. " + message(error)
                }
            }
        }
    }

    private func searchChanged() {
        showSearch = true
        selectedResultID = nil
        targetAnchor = nil
        scheduleSearch()
        savePosition()
    }

    private func invalidateSearch() {
        searchTask?.cancel()
        searchToken = UUID()
        searchResults = []
        searchError = nil
        isSearching = false
    }

    private func scheduleSearch(delay: Bool = true) {
        invalidateSearch()
        guard hasQuery, !isPreparingIndex, !isMutating, indexError == nil else { return }
        let token = searchToken
        let input = query
        let onlyRequests = requestsOnly
        isSearching = true
        searchTask = Task {
            do {
                if delay { try await Task.sleep(for: .milliseconds(200)) }
                try Task.checkCancellation()
                let results = try await store.search(input, requestsOnly: onlyRequests)
                try Task.checkCancellation()
                guard searchToken == token else { return }
                searchResults = results
                isSearching = false
            } catch is CancellationError {}
            catch {
                guard searchToken == token else { return }
                searchError = message(error)
                isSearching = false
            }
        }
    }

    private func message(_ error: Error) -> String {
        (error as? PlocError)?.errorDescription ?? "작업을 완료하지 못했습니다. 다시 시도해 주세요."
    }

    private func report(_ error: Error) {
        notice = nil
        errorMessage = message(error)
    }
}
