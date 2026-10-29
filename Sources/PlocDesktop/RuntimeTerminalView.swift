import AppKit
import Foundation
import PlocRuntimeProtocol
import SwiftUI
@preconcurrency import SwiftTerm

/// Display/input projection only. Never starts, stops or owns a process.
/// Activated by the future engine workspace path; legacy personal storage stays unchanged.
@MainActor
final class RuntimeTerminalProjection: NSObject, @preconcurrency TerminalViewDelegate {
    let view = TerminalView(frame: NSRect(x: 0, y: 0, width: 800, height: 480))
    let runID: UUID
    private(set) var sequence: UInt64 = 0
    private(set) var hasGap = false
    var inputEnabled = false
    var onInput: ((Data) -> Void)?
    var onDeviceResponse: ((Data) -> Void)?
    var onResize: ((RuntimeTerminalSize) -> Void)?
    private var feeding: Bool?
    var transcript: String {
        String(decoding: view.getTerminal().getBufferAsData().suffix(1_048_576), as: UTF8.self)
            .replacingOccurrences(of: "\0", with: " ")
    }
    init(runID: UUID) {
        self.runID = runID
        super.init()
        view.terminalDelegate = self
        view.font = NSFont.monospacedSystemFont(ofSize: 13, weight: .regular)
        view.nativeBackgroundColor = .textBackgroundColor
        view.nativeForegroundColor = .textColor
    }
    func apply(_ event: RuntimeEvent, replay: Bool) throws {
        guard !hasGap else { throw RuntimeFailure.conflict }
        if event.sequence <= sequence { return }
        guard event.sequence == sequence + 1 else {
            hasGap = true; inputEnabled = false
            throw RuntimeFailure.conflict
        }
        sequence = event.sequence
        guard event.runID == runID else { return }
        feeding = replay
        defer { feeding = nil }
        if let coverage = event.outputCoverage, coverage != .complete {
            inputEnabled = false
            if coverage == .purged { view.getTerminal().resetToInitialState() }
        }
        if let size = event.terminalSize {
            guard size.isValid else { hasGap = true; inputEnabled = false; throw RuntimeFailure.malformed }
            view.getTerminal().resize(cols: size.columns, rows: size.rows)
        }
        if let bytes = event.bytes { view.feed(byteArray: Array(bytes)[...]) }
        if let state = event.state, !state.isActive { inputEnabled = false }
    }
    func send(source: TerminalView, data: ArraySlice<UInt8>) {
        guard inputEnabled, !hasGap, feeding != true else { return }
        if feeding != nil { onDeviceResponse?(Data(data)) }
        else { onInput?(Data(data)) }
    }
    func sizeChanged(source: TerminalView, newCols: Int, newRows: Int) {
        guard feeding == nil, inputEnabled, !hasGap else { return }
        let size = RuntimeTerminalSize(columns: newCols, rows: newRows)
        if size.isValid { onResize?(size) }
    }
    func setTerminalTitle(source: TerminalView, title: String) {}
    func scrolled(source: TerminalView, position: Double) {}
    func rangeChanged(source: TerminalView, startY: Int, endY: Int) {}
    func clipboardRead(source: TerminalView) -> Data? { nil }
    func clipboardCopy(source: TerminalView, content: Data) {}
    func requestOpenLink(source: TerminalView, link: String, params: [String: String]) {}
    func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {}
    func bell(source: TerminalView) {}
}

struct RuntimeTerminalPane: NSViewRepresentable {
    let projection: RuntimeTerminalProjection
    func makeNSView(context: Context) -> TerminalView { projection.view }
    func updateNSView(_ nsView: TerminalView, context: Context) {}
}
