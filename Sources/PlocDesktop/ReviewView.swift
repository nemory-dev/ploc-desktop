import PlocCore
import SwiftUI

struct ReviewView: View {
    @StateObject private var model = ReviewModel()
    @State private var confirmDeletion = false
    @FocusState private var searchFocused: Bool

    private var snapshotSelection: Binding<String?> {
        Binding(get: { model.showSearch ? nil : model.selectedID }, set: { id in
            if let id { model.browse(id) }
        })
    }

    var body: some View {
        NavigationSplitView {
            List(selection: snapshotSelection) {
                Section {
                    Button {
                        model.returnToSearch()
                        searchFocused = true
                    } label: { Label("검색", systemImage: "magnifyingglass") }
                    .buttonStyle(.plain)
                }
                Section("저장된 원문") {
                    ForEach(model.snapshots) { snapshot in
                        snapshotRow(snapshot).tag(snapshot.id)
                    }
                }
            }
            .navigationTitle("Ploc")
            .navigationSplitViewColumnWidth(min: 230, ideal: 275)
        } detail: {
            VStack(spacing: 0) {
                statusMessages
                searchBar
                Divider()
                if model.showSearch {
                    SearchResultsView(model: model)
                } else if let loaded = model.loaded {
                    ConversationView(loaded: loaded, store: model.store,
                                     targetEventID: model.targetEventID,
                                     targetAnchor: model.targetAnchor,
                                     readingEventID: model.readingEventID,
                                     selection: model.selections.first { $0.threadID == loaded.snapshot.threadKey },
                                     canSelectRevision: model.canMutate,
                                     onReturn: { model.returnToSearch() },
                                     onPosition: { model.readingEventID = $0 },
                                     onSelectRevision: { Task { await model.selectRevision(loaded.snapshot.id) } })
                        .id(loaded.snapshot.id)
                } else if model.isLoading {
                    ProgressView("저장된 원문 확인 중…")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ContentUnavailableView("기록을 선택하세요", systemImage: "text.alignleft",
                                           description: Text("사이드바에서 저장된 원문을 선택하거나 검색하세요."))
                }
            }
            .navigationTitle(model.showSearch ? "기록 검색" : "연속 대화")
        }
        .toolbar {
            ToolbarItem {
                Button {
                    model.returnToSearch()
                    searchFocused = true
                } label: { Label("검색", systemImage: "magnifyingglass") }
                    .keyboardShortcut("k", modifiers: .command)
                    .help("검색 (⌘K)")
            }
            ToolbarItem {
                Button { model.chooseFile() } label: { Label("가져오기", systemImage: "plus") }
                    .disabled(!model.canMutate)
            }
            ToolbarItem {
                Button(role: .destructive) { confirmDeletion = true } label: {
                    Label("가져온 기록 전체 삭제", systemImage: "trash")
                }
                .disabled((model.snapshots.isEmpty && !model.needsDeletionRetry) || !model.canMutate || model.isLoading)
            }
        }
        .confirmationDialog("가져온 원문·검색 데이터를 모두 삭제할까요?", isPresented: $confirmDeletion) {
            Button("가져온 기록 전체 삭제", role: .destructive) { Task { await model.deleteAll() } }
            Button("취소", role: .cancel) {}
        } message: {
            Text("가져온 원문·검색 색인·근거 연결·읽던 위치를 삭제합니다. 원본 JSONL과 작업 실행·CLI 세션 기록은 유지됩니다. 이 작업은 되돌릴 수 없습니다.")
        }
        .task { await model.start() }
        .onExitCommand {
            if !model.showSearch { model.returnToSearch() }
            searchFocused = false
        }
        .frame(minWidth: 1000, minHeight: 680)
    }

    private var searchBar: some View {
        HStack(spacing: 14) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("저장된 기록 검색", text: $model.query)
                .textFieldStyle(.plain)
                .focused($searchFocused)
                .onSubmit { model.searchNow() }
                .accessibilityLabel("저장된 기록 검색")
            if !model.query.isEmpty {
                Button { model.query = ""; searchFocused = true } label: {
                    Image(systemName: "xmark.circle.fill")
                }
                .buttonStyle(.plain)
                .accessibilityLabel("검색어 지우기")
            }
            Toggle("내 요청만", isOn: $model.requestsOnly).toggleStyle(.checkbox)
        }
        .padding(.horizontal, 18).padding(.vertical, 13)
    }

    @ViewBuilder private var statusMessages: some View {
        if let error = model.errorMessage {
            StatusMessage(text: error, action: "다시 불러오기") {
                Task { await model.retryLoading() }
            }.disabled(model.isMutating || model.isPreparingIndex)
        }
        if let error = model.indexError {
            StatusMessage(text: error, action: "검색 준비 재시도") {
                Task { await model.prepareIndex(rebuild: true) }
            }.disabled(!model.canMutate)
        }
        if let error = model.positionError {
            StatusMessage(text: error, action: "위치 저장 재시도") { model.savePosition() }
                .disabled(model.isDeleting)
        }
        if model.isPreparingIndex {
            HStack {
                ProgressView().controlSize(.small)
                Text("분석 준비 중 · 저장된 원문은 계속 읽을 수 있습니다.").font(.callout)
                Spacer()
            }.padding(12).background(.quaternary)
        }
        if let notice = model.notice {
            HStack {
                Text(notice).font(.callout).textSelection(.enabled)
                Spacer()
                if model.isImporting {
                    ProgressView().controlSize(.small)
                    Button("취소") { model.cancelImport() }
                }
            }.padding(12).background(.quaternary)
        }
        if model.isDeleting {
            ProgressView("로컬 데이터 삭제 중…").padding(12)
        }
    }

    private func snapshotRow(_ snapshot: Snapshot) -> some View {
        let selection = model.selections.first { $0.threadID == snapshot.threadKey }
        return VStack(alignment: .leading, spacing: 5) {
            Text(verbatim: snapshot.sourceName).lineLimit(1).truncationMode(.middle)
            Text("\(snapshot.sourceKind.displayName) · \(snapshot.eventCount)개 이벤트")
                .font(.caption).foregroundStyle(.secondary)
            Text(snapshot.importedAt.formatted(date: .abbreviated, time: .shortened))
                .font(.caption).foregroundStyle(.secondary)
            if selection?.activeSnapshotID == snapshot.id {
                Label("검색 대상", systemImage: "checkmark.circle").font(.caption).foregroundStyle(.secondary)
            }
            if selection?.needsSelection == true {
                Label("리비전 선택 필요", systemImage: "exclamationmark.triangle")
                    .font(.caption).foregroundStyle(.orange)
            }
            if !snapshot.limitations.isEmpty {
                Label("부분 가져오기", systemImage: "exclamationmark.triangle")
                    .font(.caption).foregroundStyle(.orange)
            }
        }.padding(.vertical, 4)
    }
}

private struct SearchResultsView: View {
    @ObservedObject var model: ReviewModel

    var body: some View {
        VStack(spacing: 0) {
            if model.selections.contains(where: \.needsSelection) {
                HStack(alignment: .top) {
                    Image(systemName: "exclamationmark.triangle").foregroundStyle(.orange)
                    Text("리비전 선택이 필요한 대화가 있습니다. 사이드바에서 원문을 확인한 뒤 검색 대상을 선택하세요.")
                        .font(.callout)
                    Spacer()
                }.padding(16)
            }
            content
        }
    }

    @ViewBuilder private var content: some View {
        if model.isStarting && !model.isPreparingIndex {
            ProgressView("저장된 기록 확인 중…").frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if model.snapshots.isEmpty {
            ContentUnavailableView {
                Label("대화 기록을 검색하고 읽으세요", systemImage: "doc.text.magnifyingglass")
            } description: {
                Text("Codex 또는 Claude Code JSONL 파일의 요청·응답·도구 기록을 읽고 추출 텍스트를 검색할 수 있습니다.\n원문은 이 Mac에 보관하며 외부로 자동 전송하지 않습니다.")
            } actions: {
                Button("JSONL 기록 가져오기") { model.chooseFile() }
                    .buttonStyle(.borderedProminent).disabled(!model.canMutate)
                Text("Codex: paginated · 0.155.0-alpha.9.2 / 0.158.0-alpha.2")
                    .font(.caption).foregroundStyle(.secondary)
                Text("Claude Code: 단일 세션 JSONL 실험 지원 · 선택 파일만 수집")
                    .font(.caption).foregroundStyle(.secondary)
                Text("파일 최대 64 MiB")
                    .font(.caption).foregroundStyle(.secondary)
            }
        } else if model.isPreparingIndex {
            ContentUnavailableView("검색을 준비하고 있습니다", systemImage: "magnifyingglass",
                                   description: Text("사이드바에서 저장된 원문을 먼저 읽을 수 있습니다."))
        } else if model.isMutating {
            ProgressView("기록 갱신 중…").frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if model.indexError != nil {
            ContentUnavailableView("검색 준비가 필요합니다", systemImage: "exclamationmark.triangle",
                                   description: Text("위의 재시도 버튼을 누르세요. 저장된 원문은 사이드바에서 읽을 수 있습니다."))
        } else if !model.hasQuery {
            ContentUnavailableView("찾을 내용을 입력하세요", systemImage: "magnifyingglass",
                                   description: Text("각 대화에서 선택한 리비전을 검색합니다. 한글·영문·코드의 부분 문자열을 찾습니다.\n⌘K로 검색창에 이동할 수 있습니다."))
        } else if model.isSearching {
            ProgressView("검색 중…").frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let error = model.searchError {
            ContentUnavailableView {
                Label("검색을 완료하지 못했습니다", systemImage: "exclamationmark.triangle")
            } description: {
                Text(verbatim: error)
            } actions: {
                Button("검색 재시도") { model.searchNow() }
            }
        } else if model.searchResults.isEmpty {
            ContentUnavailableView("가져온 기록에서 일치하는 내용을 찾지 못했습니다", systemImage: "magnifyingglass",
                                   description: Text(model.requestsOnly ? "검색 범위: 선택된 리비전의 사용자 요청" : "검색 범위: 선택된 리비전의 추출된 텍스트"))
        } else {
            results
        }
    }

    private var results: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("\(model.searchResults.count)개 대화 · 관련도순 · 선택된 리비전만 검색")
                .font(.caption).foregroundStyle(.secondary).padding(16)
            ScrollViewReader { proxy in
                List(selection: $model.selectedResultID) {
                    ForEach(model.searchResults) { result in
                        resultRow(result).tag(result.id).id(result.id)
                    }
                }
                .onAppear {
                    if let id = model.selectedResultID { proxy.scrollTo(id, anchor: .center) }
                }
            }
            HStack {
                Text("발췌를 누르면 해당 메시지를 엽니다.").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("선택한 결과 열기") {
                    guard let result = model.searchResults.first(where: { $0.id == model.selectedResultID }),
                          let match = result.matches.first else { return }
                    model.open(result, match: match)
                }
                .disabled(model.selectedResultID == nil)
                .keyboardShortcut(.return, modifiers: [])
            }.padding(12)
        }
    }

    private func resultRow(_ result: SearchResult) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .firstTextBaseline) {
                Text(verbatim: result.title).font(.headline).lineLimit(1).truncationMode(.middle)
                Spacer()
                Text("일치 \(result.matchCount)곳").font(.caption).foregroundStyle(.secondary)
            }
            if let snapshot = model.snapshots.first(where: { $0.id == result.snapshotID }) {
                Text("\(snapshot.sourceKind.displayName) · 가져온 시각 \(snapshot.importedAt.formatted(date: .abbreviated, time: .shortened))")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if !result.limitations.isEmpty {
                Label("부분 가져오기", systemImage: "exclamationmark.triangle")
                    .font(.caption).foregroundStyle(.orange)
            }
            ForEach(result.matches) { match in
                Button { model.open(result, match: match) } label: {
                    highlightedExcerpt(match.excerpt)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 3)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("해당 메시지 열기: " + match.excerpt)
            }
        }.padding(.vertical, 9)
    }

    private func highlightedExcerpt(_ excerpt: String) -> Text {
        var remaining = excerpt[...]
        var text = Text("")
        while let start = remaining.firstIndex(of: "【"),
              let end = remaining[start...].firstIndex(of: "】") {
            text = text + Text(verbatim: String(remaining[..<start]))
            text = text + Text(verbatim: String(remaining[start...end])).bold()
            remaining = remaining[remaining.index(after: end)...]
        }
        return text + Text(verbatim: String(remaining))
    }
}

private struct StatusMessage: View {
    let text: String
    let action: String
    let onAction: () -> Void

    var body: some View {
        HStack(alignment: .top) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            Text(verbatim: text).font(.callout).textSelection(.enabled)
            Spacer()
            Button(action, action: onAction)
        }.padding(12).background(.orange.opacity(0.1))
    }
}
