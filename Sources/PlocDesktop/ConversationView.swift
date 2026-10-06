import PlocCore
import SwiftUI

struct ConversationView: View {
    let loaded: LoadedSnapshot
    let store: SnapshotStore
    let targetEventID: String?
    let targetAnchor: EvidenceAnchor?
    let readingEventID: String?
    let selection: ThreadSelection?
    let canSelectRevision: Bool
    let onReturn: () -> Void
    let onPosition: (String?) -> Void
    let onSelectRevision: () -> Void
    @State private var visibleEventID: String?
    @State private var evidence: EvidenceRequest?
    @State private var showReport = false

    init(loaded: LoadedSnapshot, store: SnapshotStore, targetEventID: String?, targetAnchor: EvidenceAnchor?,
         readingEventID: String?, selection: ThreadSelection?, canSelectRevision: Bool,
         onReturn: @escaping () -> Void, onPosition: @escaping (String?) -> Void,
         onSelectRevision: @escaping () -> Void) {
        self.loaded = loaded
        self.store = store
        self.targetEventID = targetEventID
        self.targetAnchor = targetAnchor
        self.readingEventID = readingEventID
        self.selection = selection
        self.canSelectRevision = canSelectRevision
        self.onReturn = onReturn
        self.onPosition = onPosition
        self.onSelectRevision = onSelectRevision
        _visibleEventID = State(initialValue: readingEventID ?? targetEventID)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header.padding(16)
            Divider()
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(loaded.inspection.events) { event in
                            ConversationMessage(event: event, isTarget: event.id == targetEventID) {
                                evidence = EvidenceRequest(event: event,
                                    anchor: event.id == targetEventID ? targetAnchor : nil)
                            }
                            .padding(.horizontal, 20)
                            .padding(.vertical, 16)
                            .id(event.id)
                            Divider().padding(.horizontal, 20)
                        }
                    }
                    .scrollTargetLayout()
                }
                .scrollPosition(id: $visibleEventID, anchor: .top)
                .onAppear {
                    if let id = readingEventID ?? targetEventID { proxy.scrollTo(id, anchor: .top) }
                }
                .onChange(of: targetEventID) { _, id in
                    if let id {
                        visibleEventID = id
                        proxy.scrollTo(id, anchor: .top)
                    }
                }
                .onChange(of: visibleEventID) { _, id in
                    if let id { onPosition(id) }
                }
            }
            if loaded.inspection.events.isEmpty {
                ContentUnavailableView("표시할 메시지가 없습니다", systemImage: "text.alignleft",
                                       description: Text("가져오기 상세에서 제외·미지원·오류 집계를 확인하세요."))
            }
        }
        .sheet(item: $evidence) { request in
            EvidenceSheet(loaded: loaded, store: store, request: request)
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Button(action: onReturn) { Label("검색으로 돌아가기", systemImage: "chevron.left") }
                Spacer()
                Button(showReport ? "가져오기 상세 접기" : "가져오기 상세") { showReport.toggle() }
            }
            Text(verbatim: loaded.snapshot.sourceName).font(.title3.bold()).lineLimit(1).truncationMode(.middle)
            Text(loaded.snapshot.sourceKind.displayName).font(.caption).foregroundStyle(.secondary)
            Text("사용자 요청·응답은 펼쳐 읽고, 도구 기록은 필요할 때 펼칩니다. Markdown·링크·이미지는 텍스트로 표시합니다.")
                .font(.caption).foregroundStyle(.secondary)
            if !loaded.inspection.limitations.isEmpty {
                Label("부분 가져오기: " + loaded.inspection.limitations.map(limitationLabel).joined(separator: " · "),
                      systemImage: "exclamationmark.triangle")
                    .font(.caption).foregroundStyle(.orange).textSelection(.enabled)
            }
            if let selection {
                revisionStatus(selection)
            }
            if showReport { report }
        }
    }

    private func revisionStatus(_ selection: ThreadSelection) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            if selection.needsSelection {
                Label("리비전 선택 필요 · \(selectionReason(selection.reason))", systemImage: "exclamationmark.triangle")
                    .font(.callout).foregroundStyle(.orange)
                Text("원문을 확인한 뒤 검색에 사용할 리비전을 선택하세요.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if selection.activeSnapshotID != loaded.snapshot.id || selection.needsSelection {
                HStack {
                    Text(selection.activeSnapshotID == nil ? "아직 검색 대상이 없습니다."
                         : selection.activeSnapshotID == loaded.snapshot.id ? "현재 검색 대상입니다. 계열을 확인해 주세요."
                         : "이 원문은 현재 검색 대상이 아닙니다.")
                        .font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button("이 원문을 검색 대상으로 선택", action: onSelectRevision)
                        .disabled(!canSelectRevision)
                }
            } else {
                Label("현재 검색 대상 리비전", systemImage: "checkmark.circle")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private var report: some View {
        let inspection = loaded.inspection
        let counts = inspection.counts
        return VStack(alignment: .leading, spacing: 7) {
            Text("원시 \(counts.rawRecords)행 = 지원 \(counts.events) + 중복 \(counts.duplicates) + 제외 \(counts.ignored) + 미지원 \(counts.unsupported) + 오류 \(counts.errors) + 미완료 \(counts.incomplete)")
                .font(.callout).textSelection(.enabled)
            Text("표시 이벤트 \(inspection.events.count)개 · 소스 \(inspection.sourceKind.displayName) \(inspection.sourceVersion) · 작업 결과: 판단 불가")
                .font(.caption).foregroundStyle(.secondary)
            Text("선택한 파일 스냅샷 단위입니다. 원본 기록 전체의 완전성과 실제 원본 화면 대조는 아직 확인하지 않았습니다.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}

private struct ConversationMessage: View {
    let event: EvidenceEvent
    let isTarget: Bool
    let onEvidence: () -> Void
    @State private var expanded: Bool
    @State private var toolSummary: String?

    init(event: EvidenceEvent, isTarget: Bool, onEvidence: @escaping () -> Void) {
        self.event = event
        self.isTarget = isTarget
        self.onEvidence = onEvidence
        _expanded = State(initialValue: isTarget || ["UserMessage", "AgentMessage"].contains(event.kind))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                if isTarget {
                    Label("검색 결과 위치", systemImage: "arrow.right.circle")
                        .font(.caption.bold()).foregroundStyle(.tint)
                }
                if let occurredAtMS = event.occurredAtMS {
                    Text(Date(timeIntervalSince1970: Double(occurredAtMS) / 1000)
                        .formatted(date: .abbreviated, time: .shortened))
                        .font(.caption).foregroundStyle(.secondary)
                } else {
                    Text("기록 시각 없음").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button("원문 보기", action: onEvidence)
                    .accessibilityLabel(event.title + " 원문 보기")
            }
            DisclosureGroup(isExpanded: $expanded) {
                VStack(alignment: .leading, spacing: 12) {
                    if event.textParts.isEmpty {
                        ExpandableEvidenceText(text: event.itemJSON, monospaced: true)
                    } else {
                        ForEach(Array(event.textParts.enumerated()), id: \.offset) { index, part in
                            if event.textParts.count > 1 {
                                Text("텍스트 조각 \(index + 1)").font(.caption).foregroundStyle(.secondary)
                            }
                            ExpandableEvidenceText(text: part)
                        }
                    }
                }.padding(.top, 8)
            } label: {
                VStack(alignment: .leading, spacing: 4) {
                    Text(event.title).font(.headline)
                    if !expanded {
                        Text(verbatim: event.textParts.first.map { String($0.prefix(120)) } ?? toolSummary ?? "원문 내용 보존 · 펼쳐서 확인")
                            .font(.caption).lineLimit(1).foregroundStyle(.secondary)
                    }
                }
            }
            if event.inherited {
                Text("분기에서 상속된 기록").font(.caption).foregroundStyle(.orange)
            }
            if event.supersedes != nil {
                Text("이전 항목의 변경본 · 과거 원문도 보존됨").font(.caption).foregroundStyle(.orange)
            }
            if ["ToolResult", "ToolUse", "ContextRecord"].contains(event.kind) {
                Text("도구·맥락 기록 · 사용자 요청이 아님").font(.caption).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(isTarget ? Color.accentColor.opacity(0.06) : Color.clear)
        .onChange(of: isTarget) { _, value in if value { expanded = true } }
        .task(id: event.id) {
            guard event.textParts.isEmpty else { return }
            let json = event.itemJSON
            let kind = event.kind
            let task = Task.detached { collapsedToolSummary(json: json, kind: kind) }
            let summary = await withTaskCancellationHandler {
                await task.value
            } onCancel: { task.cancel() }
            if !Task.isCancelled { toolSummary = summary }
        }
    }
}

private func collapsedToolSummary(json: String, kind: String) -> String {
    guard let data = json.data(using: .utf8),
          let item = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
        return "원문 내용 보존 · 펼쳐서 확인"
    }
    switch kind {
    case "CommandExecution":
        let command = (item["command"] as? String)
            ?? (item["command"] as? [String])?.joined(separator: " ")
            ?? "명령 기록"
        let exitCode = (item["exit_code"] as? Int).map { " · 종료 코드 \($0)" } ?? ""
        return String(command.prefix(120)) + exitCode
    case "FileChange":
        let count = (item["changes"] as? [Any])?.count ?? (item["changes"] as? [String: Any])?.count
        return count.map { "변경 파일 \($0)개 · 원문 내용 보존" } ?? "파일 변경 내용 · 펼쳐서 확인"
    case "Reasoning": return "수집된 추론 내용 · 펼쳐서 확인"
    case "ToolUse": return "도구 호출 · 펼쳐서 확인"
    case "ToolResult": return "도구 결과 · 펼쳐서 확인"
    case "ContextRecord": return "맥락 기록 · 펼쳐서 확인"
    default: return "원문 내용 보존 · 펼쳐서 확인"
    }
}

private struct EvidenceRequest: Identifiable {
    let id = UUID()
    let event: EvidenceEvent
    let anchor: EvidenceAnchor?
}

private struct EvidenceSheet: View {
    let loaded: LoadedSnapshot
    let store: SnapshotStore
    let request: EvidenceRequest
    @Environment(\.dismiss) private var dismiss
    @State private var rawText: String?
    @State private var excerpt: String?
    @State private var warning: String?
    @State private var errorMessage: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("저장된 원문 대조").font(.title3.bold())
                Spacer()
                Button("닫기") { dismiss() }.keyboardShortcut(.cancelAction)
            }.padding(18)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text(request.event.title).font(.headline)
                    Text(loaded.snapshot.sourceKind.displayName).font(.caption).foregroundStyle(.secondary)
                    Text("원문 \(request.event.locator.line)행 · 바이트 \(request.event.locator.offset)부터 \(request.event.locator.length)바이트")
                        .font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                    if let errorMessage {
                        Label(errorMessage, systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.orange).textSelection(.enabled)
                    } else if let rawText {
                        Label("저장된 원문 해시 확인됨", systemImage: "checkmark.shield")
                            .font(.caption).foregroundStyle(.secondary)
                        if let warning {
                            Label(warning, systemImage: "exclamationmark.triangle")
                                .foregroundStyle(.orange)
                            Text("발췌를 강조하지 않고 검증된 전체 레코드를 표시합니다.")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        if let excerpt {
                            Text("확인된 검색 발췌").font(.headline)
                            ExpandableEvidenceText(text: excerpt)
                            Divider()
                        }
                        Text("전체 원문 레코드").font(.headline)
                        ExpandableEvidenceText(text: rawText, monospaced: true)
                    } else {
                        ProgressView("원문과 발췌 위치 확인 중…")
                    }
                }.padding(20).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(minWidth: 720, minHeight: 520)
        .onExitCommand { dismiss() }
        .task(id: request.id) { await resolveEvidence() }
    }

    private func resolveEvidence() async {
        rawText = nil
        excerpt = nil
        warning = nil
        errorMessage = nil
        do {
            if let anchor = request.anchor {
                guard anchor.snapshotID == loaded.snapshot.id, anchor.eventID == request.event.id else {
                    throw PlocError.corruptEvidence
                }
                let raw = loaded.raw
                let task = Task.detached(priority: .userInitiated) { try anchor.resolve(in: raw) }
                let result = try await withTaskCancellationHandler {
                    try await task.value
                } onCancel: { task.cancel() }
                try Task.checkCancellation()
                rawText = result.record
                excerpt = result.excerpt
                warning = result.warning
            } else {
                let record = try await store.originalRecord(in: loaded, eventID: request.event.id)
                try Task.checkCancellation()
                rawText = record
            }
        } catch is CancellationError {}
        catch {
            errorMessage = (error as? PlocError)?.errorDescription ?? "저장된 원문을 확인할 수 없습니다."
        }
    }
}

private struct ExpandableEvidenceText: View {
    let text: String
    var monospaced = false
    @State private var expanded = false
    private let previewLimit = 20_000

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(verbatim: expanded ? text : String(text.prefix(previewLimit)))
                .font(monospaced ? .system(.caption, design: .monospaced) : .body)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
            if text.count > previewLimit {
                HStack {
                    Text(expanded ? "전체 \(text.count)자" : "첫 \(previewLimit)자 미리보기")
                        .font(.caption).foregroundStyle(.secondary)
                    Button(expanded ? "미리보기로 접기" : "전체 보기 (\(text.count)자)") { expanded.toggle() }
                }
            }
        }
    }
}

private func selectionReason(_ reason: String) -> String {
    switch reason {
    case "divergent": "다른 내용의 계열"
    case "incomplete": "불완전한 입력"
    default: "기록 계열 확인 필요"
    }
}

private func limitationLabel(_ code: String) -> String {
    switch code {
    case "incomplete_tail": "마지막 행 미완료"
    case "malformed_records": "손상된 행"
    case "unsupported_records": "미지원 기록"
    case "event_revisions": "항목 변경 이력"
    case "inherited_history": "상속된 과거 기록"
    case "compacted_history": "요약된 과거 기록"
    case "in_progress_turn": "진행 중인 턴"
    case "non_text_content": "텍스트 외 첨부"
    case "experimental_format": "실험 지원 형식"
    case "selected_file_only": "선택한 파일만 수집"
    case "completion_unknown": "작업 완료 여부 미확인"
    case "source_version_missing": "소스 버전 없음"
    case "timestamp_missing": "기록 시각 없음"
    case "timestamp_invalid": "잘못된 기록 시각"
    case "context_flags_invalid": "맥락 구분 확인 필요"
    case "missing_parent": "이전 메시지 연결 누락"
    case "branched_history": "분기된 대화 이력"
    case "cyclic_parent_chain": "순환하는 메시지 연결"
    case "sidechain_history": "하위 에이전트 기록"
    case "metadata_messages": "맥락·지침 메시지"
    case "team_history": "팀 에이전트 기록"
    default: code
    }
}
