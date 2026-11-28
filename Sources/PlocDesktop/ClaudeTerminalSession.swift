import AppKit
import PlocCore
import SwiftUI
@preconcurrency import SwiftTerm

final class AgentTerminalView: TerminalView {
    func requestOpenLink(source: TerminalView, link: String, params: [String: String]) {
        guard let url = URL(string: link), ["https", "http"].contains(url.scheme?.lowercased() ?? "") else { return }
        NSWorkspace.shared.open(url)
    }
}

@MainActor
final class ClaudeTerminalSession: NSObject, ObservableObject, @preconcurrency TerminalViewDelegate {
    let view = AgentTerminalView(frame: NSRect(x: 0, y: 0, width: 800, height: 480))
    @Published private(set) var running = false
    private var ownedGroup: Int32?
    private var process: ClaudeTerminalProcess?
    private var stoppingTask: Task<Bool, Never>?
    private var beforeStopTranscript: String?
    var onExit: ((Int32?) -> Void)?
    var processID: Int32? { ownedGroup }
    var transcript: String {
        beforeStopTranscript ?? currentTranscript
    }
    private var currentTranscript: String {
        String(decoding: view.getTerminal().getBufferAsData().suffix(1_048_576), as: UTF8.self)
            .replacingOccurrences(of: "\0", with: " ")
    }

    override init() {
        super.init()
        // Proxy terminal events so automatic OSC clipboard requests cannot access the pasteboard.
        // Input and PTY resize are forwarded; explicit user copy/paste remain in TerminalView.
        view.terminalDelegate = self
        view.font = NSFont.monospacedSystemFont(ofSize: 13, weight: .regular)
        view.nativeBackgroundColor = .textBackgroundColor
        view.nativeForegroundColor = .textColor
    }

    func start(executable: URL, arguments: [String], directory: URL, environment: [String: String]) async throws {
        try CommandExecutionPolicy.validate(executable: executable, arguments: arguments)
        guard !running, ownedGroup == nil, stoppingTask == nil else { throw AgentRuntimeError.message("Claude CLI가 이미 실행 중이거나 종료를 확인하고 있습니다.") }
        let process = ClaudeTerminalProcess()
        self.process = process
        beforeStopTranscript = nil
        process.onOutput = { [weak self] bytes in self?.view.feed(byteArray: bytes) }
        process.onExit = { [weak self, weak process] code in
            guard let self, self.process === process else { return }
            self.running = false
            self.onExit?(code)
        }
        process.onIOFailure = { [weak self] in
            Task { _ = await self?.stop() }
        }
        running = true
        do {
            try process.start(executable: executable, arguments: arguments, directory: directory,
                              environment: environment, size: windowSize)
            guard let pid = process.processID else {
                throw AgentRuntimeError.message("Claude CLI 터미널을 시작하지 못했습니다.")
            }
            ownedGroup = pid
            // forkpty returns before login_tty/setsid necessarily runs in the child.
            for _ in 0..<50 {
                try Task.checkCancellation()
                if !running { throw AgentRuntimeError.message("Claude CLI가 시작 중 종료되었습니다.") }
                if getpgid(pid) == pid { return }
                try await Task.sleep(for: .milliseconds(10))
            }
            throw AgentRuntimeError.message("Claude 전용 프로세스 그룹을 확인하지 못했습니다.")
        } catch {
            ownedGroup = process.processID
            if ownedGroup == nil { running = false }
            guard await stop() else {
                throw AgentRuntimeError.message("Claude CLI 시작 실패 후 소유 프로세스 종료를 확인하지 못했습니다: \(error.localizedDescription)")
            }
            throw error
        }
    }

    func stop() async -> Bool {
        if let stoppingTask { return await stoppingTask.value }
        // Cleanup must keep yielding for exit/reap even when the starting task was cancelled.
        let task = Task { await stopOwnedGroup() }
        stoppingTask = task
        let result = await task.value
        stoppingTask = nil
        return result
    }

    private func stopOwnedGroup() async -> Bool {
        guard let group = ownedGroup else { return !running }
        // Interactive CLIs can clear their alternate screen while handling shutdown signals.
        // Preserve the reviewable screen before asking the process to exit, including retries.
        if beforeStopTranscript == nil { beforeStopTranscript = currentTranscript }
        if running && getpgid(group) != group { kill(group, SIGTERM) }
        // PTY child is a session leader. Signal only the group this host created.
        for (signal, waits) in [(SIGINT, 25), (SIGTERM, 35), (SIGKILL, 25)] {
            if kill(-group, 0) == 0 { kill(-group, signal) }
            for _ in 0..<waits {
                if !running && kill(-group, 0) != 0 { ownedGroup = nil; return true }
                try? await Task.sleep(for: .milliseconds(20))
            }
        }
        if !running && kill(-group, 0) != 0 { ownedGroup = nil; return true }
        return false
    }

    private var windowSize: winsize {
        let terminal = view.getTerminal()
        let cell = view.cellSizeInPixels(source: terminal)
        return winsize(ws_row: UInt16(clamping: terminal.rows), ws_col: UInt16(clamping: terminal.cols),
            ws_xpixel: UInt16(clamping: (cell?.width ?? 0) * terminal.cols),
            ws_ypixel: UInt16(clamping: (cell?.height ?? 0) * terminal.rows))
    }
    func sizeChanged(source: TerminalView, newCols: Int, newRows: Int) {
        process?.resize(windowSize)
    }
    func setTerminalTitle(source: TerminalView, title: String) {}
    func send(source: TerminalView, data: ArraySlice<UInt8>) { process?.send(data) }
    func scrolled(source: TerminalView, position: Double) {}
    func rangeChanged(source: TerminalView, startY: Int, endY: Int) {}
    func clipboardRead(source: TerminalView) -> Data? { nil }
    func clipboardCopy(source: TerminalView, content: Data) {}
    func requestOpenLink(source: TerminalView, link: String, params: [String: String]) {
        view.requestOpenLink(source: source, link: link, params: params)
    }
    func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {}
}

struct ClaudeTerminalPane: NSViewRepresentable {
    @ObservedObject var session: ClaudeTerminalSession
    func makeNSView(context: Context) -> AgentTerminalView { session.view }
    func updateNSView(_ nsView: AgentTerminalView, context: Context) {}
}
