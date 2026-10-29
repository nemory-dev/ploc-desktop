import AppKit
import Foundation
import PlocRuntimeProtocol
import Testing
@testable import PlocDesktop

@Suite(.serialized) @MainActor struct RuntimeTerminalTests {
    @Test func purgeTombstoneClearsTerminalAndDisablesInput() throws {
        let id = UUID(); let projection = RuntimeTerminalProjection(runID: id)
        var output = RuntimeEvent(kind: .output, runID: id, bytes: Data("SYNTHETIC_SECRET".utf8)); output.sequence = 1
        try projection.apply(output, replay: true)
        #expect(projection.transcript.contains("SYNTHETIC_SECRET"))
        projection.inputEnabled = true
        var tombstone = RuntimeEvent(kind: .output, runID: id, outputCoverage: .purged); tombstone.sequence = 2
        try projection.apply(tombstone, replay: false)
        #expect(!projection.transcript.contains("SYNTHETIC_SECRET"))
        #expect(!projection.inputEnabled)
    }
    @Test func replaySuppressesDeviceRepliesAndRestoresBytesAndSize() throws {
        let id = UUID()
        let first = RuntimeTerminalProjection(runID: id)
        let second = RuntimeTerminalProjection(runID: id)
        var replayWrites: [Data] = []
        var resizeWrites: [RuntimeTerminalSize] = []
        first.inputEnabled = true; second.inputEnabled = true
        first.onInput = { replayWrites.append($0) }; second.onInput = { replayWrites.append($0) }
        first.onDeviceResponse = { replayWrites.append($0) }; second.onDeviceResponse = { replayWrites.append($0) }
        first.onResize = { resizeWrites.append($0) }; second.onResize = { resizeWrites.append($0) }
        var size = RuntimeEvent(kind: .output, runID: id, terminalSize: .init(columns: 111, rows: 37)); size.sequence = 1
        let content = Array("\u{1b}[?1049h한글\r\n\u{1b}[6n\u{1b}[c\u{1b}]52;c;Q0xJUA==\u{7}\u{1b}]8;;https://example.invalid\u{7}link\u{1b}]8;;\u{7}".utf8)
        var a = RuntimeEvent(kind: .output, runID: id, bytes: Data(content.prefix(10))); a.sequence = 2
        var b = RuntimeEvent(kind: .output, runID: id, bytes: Data(content.dropFirst(10))); b.sequence = 3
        for event in [size, a, b] { try first.apply(event, replay: true); try second.apply(event, replay: true) }
        #expect(replayWrites.isEmpty); #expect(resizeWrites.isEmpty)
        #expect(first.transcript == second.transcript)
        #expect(first.transcript.contains("한") && first.transcript.contains("글"))
        #expect(first.view.getTerminal().cols == 111); #expect(first.view.getTerminal().rows == 37)
        #expect(first.clipboardRead(source: first.view) == nil)
        #expect(first.sequence == 3)
    }
    @Test func liveResponsesRequireInputLeaseAndGapRevokesIt() throws {
        let id = UUID(); let projection = RuntimeTerminalProjection(runID: id)
        var writes: [Data] = []
        projection.onDeviceResponse = { writes.append($0) }
        var query = RuntimeEvent(kind: .output, runID: id, bytes: Data("\u{1b}[6n".utf8)); query.sequence = 1
        try projection.apply(query, replay: false)
        #expect(writes.isEmpty)
        projection.inputEnabled = true
        query.sequence = 2; try projection.apply(query, replay: false)
        #expect(writes.count == 1)
        query.sequence = 4
        #expect(throws: RuntimeFailure.conflict) { try projection.apply(query, replay: false) }
        #expect(!projection.inputEnabled)
        #expect(projection.hasGap)
        #expect(writes.count == 1)
    }
}
