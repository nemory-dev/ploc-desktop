import AppKit
import PlocCore
import SwiftUI
@preconcurrency import SwiftTerm

final class AgentTerminalView: LocalProcessTerminalView {
    override func requestOpenLink(source: TerminalView, link: String, params: [String: String]) {
        guard let url = URL(string: link), ["https", "http"].contains(url.scheme?.lowercased() ?? "") else { return }
        NSWorkspace.shared.open(url)
    }
}

@MainActor
final class ClaudeTerminalSession: NSObject, ObservableObject, @preconcurrency LocalProcessTerminalViewDelegate, @preconcurrency TerminalViewDelegate {
    let view = AgentTerminalView(frame: NSRect(x: 0, y: 0, width: 800, height: 480))
    @Published private(set) var running = false
    private var ownedGroup: Int32?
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
        view.processDelegate = self
        // Proxy terminal events so automatic OSC clipboard requests cannot access the pasteboard.
        // Input and PTY resize are forwarded; explicit user copy/paste remain in TerminalView.
        view.terminalDelegate = self
        view.font = NSFont.monospacedSystemFont(ofSize: 13, weight: .regular)
        view.nativeBackgroundColor = .textBackgroundColor
        view.nativeForegroundColor = .textColor
    }

    func start(executable: URL, arguments: [String], directory: URL, environment: [String: String]) async throws {
        try CommandExecutionPolicy.validate(executable: executable, arguments: arguments)
        guard !running else { throw AgentRuntimeError.message("Claude CLI가 이미 실행 중입니다.") }
        running = true
        view.startProcess(executable: executable.path, args: arguments,
                          environment: environment.map { "\($0.key)=\($0.value)" }, currentDirectory: directory.path)
        let pid = view.process.shellPid
        guard pid > 0, view.process.running else {
            running = false
            throw AgentRuntimeError.message("Claude CLI 터미널을 시작하지 못했습니다.")
        }
        ownedGroup = pid
        // forkpty returns in the parent before login_tty/setsid necessarily runs in the child.
        // Wait without blocking AppKit; never signal the parent's process group during this race.
        for _ in 0..<50 {
            if getpgid(pid) == pid { return }
            if !running { throw AgentRuntimeError.message("Claude CLI가 시작 중 종료되었습니다.") }
            try await Task.sleep(for: .milliseconds(10))
        }
        throw AgentRuntimeError.message("Claude 전용 프로세스 그룹을 확인하지 못했습니다.")
    }

    func stop() async -> Bool {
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
        return !running && kill(-group, 0) != 0
    }

    func sizeChanged(source: LocalProcessTerminalView, newCols: Int, newRows: Int) {}
    func sizeChanged(source: TerminalView, newCols: Int, newRows: Int) {
        view.sizeChanged(source: source, newCols: newCols, newRows: newRows)
    }
    func setTerminalTitle(source: LocalProcessTerminalView, title: String) {}
    func setTerminalTitle(source: TerminalView, title: String) {}
    func send(source: TerminalView, data: ArraySlice<UInt8>) { view.send(source: source, data: data) }
    func scrolled(source: TerminalView, position: Double) {}
    func rangeChanged(source: TerminalView, startY: Int, endY: Int) {}
    func clipboardRead(source: TerminalView) -> Data? { nil }
    func clipboardCopy(source: TerminalView, content: Data) {}
    func requestOpenLink(source: TerminalView, link: String, params: [String: String]) {
        view.requestOpenLink(source: source, link: link, params: params)
    }
    func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {}
    func processTerminated(source: TerminalView, exitCode: Int32?) {
        running = false
        onExit?(exitCode)
    }
}

struct ClaudeTerminalPane: NSViewRepresentable {
    @ObservedObject var session: ClaudeTerminalSession
    func makeNSView(context: Context) -> AgentTerminalView { session.view }
    func updateNSView(_ nsView: AgentTerminalView, context: Context) {}
}
