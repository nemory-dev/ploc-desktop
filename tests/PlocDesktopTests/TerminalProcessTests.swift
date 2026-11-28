import AppKit
import CryptoKit
import Darwin
import Foundation
import PlocCore
import Testing
@testable import PlocDesktop

@MainActor private func terminalWait(
    describe: () -> String = { "synthetic terminal condition timed out" },
    progress: () -> Int = { 0 },
    _ condition: () -> Bool
) async throws {
    let stallLimit = Duration.seconds(6)
    var deadline = ContinuousClock.now + stallLimit
    var observed = progress()
    while !condition() {
        let current = progress()
        let now = ContinuousClock.now
        if current > observed {
            observed = current
            deadline = now + stallLimit
        }
        try #require(now < deadline, "\(describe())")
        try await Task.sleep(for: .milliseconds(10))
    }
}

@MainActor private func terminalDirectory() throws -> URL {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    return root
}

@Test @MainActor func terminalProcessRejectsUnapprovedLaunchBeforeFork() throws {
    let process = ClaudeTerminalProcess()
    #expect(throws: Error.self) {
        try process.start(executable: URL(fileURLWithPath: "/usr/bin/python3"), arguments: ["-c", "raise AssertionError()"],
            directory: FileManager.default.temporaryDirectory, environment: [:], size: winsize())
    }
    #expect(process.processID == nil)
}

@Test @MainActor func terminalInputResumesPartialWritesInOrderAndResizesPTY() async throws {
    guard try await isolatedTerminalTest("terminalInputResumesPartialWritesInOrderAndResizesPTY") else { return }
    _ = NSApplication.shared
    let root = try terminalDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let go = root.appendingPathComponent("go")
    let inputProgress = root.appendingPathComponent("input-progress")
    let python = URL(fileURLWithPath: "/usr/bin/python3")
    let byteCount = 2 * 1024 * 1024
    let pattern = Data((0..<251).map(UInt8.init))
    var payload = Data(capacity: byteCount)
    while payload.count < byteCount {
        payload.append(pattern.prefix(byteCount - payload.count))
    }
    let digest = SHA256.hash(data: payload).map { String(format: "%02x", $0) }.joined()
    try await withFixtureExecutables([python]) {
        let session = ClaudeTerminalSession()
        var exits = 0
        var outputAtExit = ""
        session.onExit = { [weak session] _ in exits += 1; outputAtExit = session?.transcript ?? "" }
        let code = """
        import hashlib,os,pathlib,sys,time,tty
        tty.setraw(0)
        print('INPUT_READY',flush=True)
        while not pathlib.Path(sys.argv[1]).exists(): time.sleep(.005)
        data=bytearray()
        target=int(sys.argv[2])
        step=64*1024
        milestone=step
        with open(sys.argv[3],'wb',buffering=0) as progress:
            while len(data)<target:
                chunk=os.read(0,min(4096,target-len(data)))
                if not chunk:
                    sys.exit('unexpected PTY EOF after '+str(len(data))+' bytes')
                data.extend(chunk)
                if len(data)>=milestone:
                    progress.write(b'.')
                    milestone+=step
        size=os.get_terminal_size(0)
        print('HASH:'+hashlib.sha256(data).hexdigest(),flush=True)
        print('SIZE:'+str(size.columns)+'x'+str(size.lines),flush=True)
        """
        try await session.start(executable: python, arguments: ["-c", code, go.path, String(payload.count), inputProgress.path],
            directory: root, environment: ["TERM": "xterm-256color"])
        do {
            try await terminalWait(describe: { "input ready; exits=\(exits), transcript=\(session.transcript.prefix(100))" }) {
                session.transcript.contains("INPUT_READY")
            }
            // The child does not read until GO, so this exceeds the kernel PTY buffer.
            session.send(source: session.view, data: Array(payload.prefix(payload.count / 2))[...])
            session.send(source: session.view, data: Array(payload.suffix(payload.count / 2))[...])
            session.view.resize(cols: 123, rows: 37)
            try Data().write(to: go)
            func bytesRead() -> Int {
                var info = stat()
                guard stat(inputProgress.path, &info) == 0 else { return 0 }
                return Int(info.st_size) * 64 * 1024
            }
            try await terminalWait(describe: {
                "input stalled; child read at least \(bytesRead()) bytes, transcript=\(session.transcript.suffix(160))"
            }, progress: bytesRead) { bytesRead() == byteCount || exits > 0 }
            try await terminalWait(describe: { "input exit; transcript=\(session.transcript.suffix(160))" }) { exits == 1 }
            #expect(outputAtExit.contains("HASH:" + digest))
            #expect(outputAtExit.contains("SIZE:123x37"))
            #expect(!session.running)
        } catch { _ = await session.stop(); throw error }
        #expect(await session.stop())
        #expect(exits == 1)
    }
}

@Test @MainActor func terminalEOFWaitsForActualExitAndNotifiesOnce() async throws {
    guard try await isolatedTerminalTest("terminalEOFWaitsForActualExitAndNotifiesOnce") else { return }
    _ = NSApplication.shared
    let root = try terminalDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let closed = root.appendingPathComponent("closed")
    let go = root.appendingPathComponent("go")
    let python = URL(fileURLWithPath: "/usr/bin/python3")
    try await withFixtureExecutables([python]) {
        let session = ClaudeTerminalSession()
        var codes = [Int32?]()
        session.onExit = { codes.append($0) }
        let code = """
        import os,pathlib,signal,sys,time
        signal.signal(signal.SIGHUP,signal.SIG_IGN)
        for fd in (0,1,2): os.close(fd)
        pathlib.Path(sys.argv[1]).touch()
        while not pathlib.Path(sys.argv[2]).exists(): time.sleep(.005)
        sys.exit(7)
        """
        try await session.start(executable: python, arguments: ["-c", code, closed.path, go.path],
            directory: root, environment: ["TERM": "xterm-256color"])
        do {
            try await terminalWait { FileManager.default.fileExists(atPath: closed.path) }
            try await Task.sleep(for: .milliseconds(50))
            #expect(session.running && codes.isEmpty)
            try Data().write(to: go)
            try await terminalWait { codes.count == 1 }
            #expect(codes[0] == 7 << 8) // Preserve the existing waitpid status contract.
            #expect(!session.running)
        } catch { _ = await session.stop(); throw error }
        #expect(await session.stop())
        #expect(codes.count == 1)
    }
}

@Test @MainActor func terminalFloodYieldsAndDrainsBeforeExit() async throws {
    guard try await isolatedTerminalTest("terminalFloodYieldsAndDrainsBeforeExit") else { return }
    let root = try terminalDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let go = root.appendingPathComponent("go")
    let python = URL(fileURLWithPath: "/usr/bin/python3")
    try await withFixtureExecutables([python]) {
        let process = ClaudeTerminalProcess()
        let count = 4 * 1024 * 1024
        let readyMarker = Data("FLOOD_READY".utf8)
        var ready = Data()
        var streaming = false
        var received = 0
        var tail = Data()
        var receivedAtYield: Int?
        var exits = 0
        var receivedAtExit = 0
        var exitStatus: Int32?
        process.onOutput = { bytes in
            if !streaming { ready.append(contentsOf: bytes); return }
            if received == 0 { DispatchQueue.main.async { receivedAtYield = received } }
            received += bytes.count
            if bytes.count >= 16 { tail = Data(bytes.suffix(16)) }
            else { tail.append(contentsOf: bytes); tail = Data(tail.suffix(16)) }
        }
        process.onExit = { status in
            #expect(status == 0)
            exitStatus = status
            exits += 1; receivedAtExit = received
        }
        let code = """
        import pathlib,sys,time
        sys.stderr.write('synthetic startup diagnostic\\n');sys.stderr.flush()
        sys.stdout.write('FLOOD_READY');sys.stdout.flush()
        while not pathlib.Path(sys.argv[1]).exists(): time.sleep(.005)
        sys.stdout.buffer.write(b'A'*\(count)+b'FLOOD_END');sys.stdout.flush()
        """
        try process.start(executable: python, arguments: ["-c", code, go.path],
            directory: FileManager.default.temporaryDirectory, environment: [:],
            size: winsize(ws_row: 24, ws_col: 80, ws_xpixel: 0, ws_ypixel: 0))
        // Startup diagnostics and the ready marker share the PTY. The child
        // starts the 4 MiB stream only after we observe the complete marker.
        try await terminalWait(describe: {
            let startupTail = String(decoding: ready.suffix(160), as: UTF8.self)
            return "flood ready; bytes=\(ready.count), tail=\(startupTail), status=\(String(describing: exitStatus))"
        }) { ready.range(of: readyMarker) != nil }
        streaming = true
        try Data().write(to: go)
        // The parent runner still caps the entire child test at 15 seconds.
        try await terminalWait(describe: {
            "flood drain stalled; received=\(received), status=\(String(describing: exitStatus))"
        }, progress: { received }) { received >= count + 9 || exits > 0 }
        try await terminalWait(describe: { "flood exit; received=\(received), exits=\(exits)" }) { exits == 1 }
        #expect(received == count + 9 && receivedAtExit == received)
        #expect(String(decoding: tail, as: UTF8.self).hasSuffix("FLOOD_END"))
        #expect(try #require(receivedAtYield) > 0)
        #expect(try #require(receivedAtYield) < count)
        try await Task.sleep(for: .milliseconds(30))
        #expect(exits == 1)
    }
}

@Test @MainActor func terminalFastExitsReapAndCloseDescriptorsAfterCancellation() async throws {
    guard try await isolatedTerminalTest("terminalFastExitsReapAndCloseDescriptorsAfterCancellation") else { return }
    let python = URL(fileURLWithPath: "/usr/bin/python3")
    try await withFixtureExecutables([python]) {
        var baseline = 0
        for index in 0..<21 {
            let process = ClaudeTerminalProcess()
            var output = Data()
            var exits = 0
            process.onOutput = { [weak process] bytes in
                if let pid = process?.processID {
                    var info = siginfo_t()
                    #expect(waitid(P_PID, id_t(pid), &info, WEXITED | WNOHANG | WNOWAIT) == 0)
                }
                output.append(contentsOf: bytes)
            }
            process.onExit = { status in #expect(status == 7 << 8); exits += 1 }
            try process.start(executable: python,
                arguments: ["-c", "import os,sys;os.write(1,b'LAST_OUTPUT');sys.exit(7)"],
                directory: FileManager.default.temporaryDirectory, environment: [:], size: winsize())
            let pid = try #require(process.processID)
            try await terminalWait { exits == 1 }
            #expect(output == Data("LAST_OUTPUT".utf8))
            var status: Int32 = 0
            #expect(waitpid(pid, &status, WNOHANG) == -1 && errno == ECHILD)
            // Churn descriptors while the read source's cancellation is pending.
            let fd = open("/dev/null", O_RDONLY)
            try #require(fd >= 0)
            try await Task.sleep(for: .milliseconds(10))
            #expect(fcntl(fd, F_GETFD) >= 0)
            close(fd)
            #expect(exits == 1)
            let descriptors = try FileManager.default.contentsOfDirectory(atPath: "/dev/fd").count
            if index == 0 { baseline = descriptors }
            else { #expect(descriptors <= baseline) }
        }
    }
}

@Test @MainActor func cancelledTerminalStartCollectsItsOwnedGroup() async throws {
    guard try await isolatedTerminalTest("cancelledTerminalStartCollectsItsOwnedGroup") else { return }
    _ = NSApplication.shared
    let python = URL(fileURLWithPath: "/usr/bin/python3")
    try await withFixtureExecutables([python]) {
        let session = ClaudeTerminalSession()
        var exits = 0
        session.onExit = { _ in exits += 1 }
        let launch = Task { @MainActor in
            try await session.start(executable: python, arguments: ["-c", "import time;time.sleep(30)"],
                directory: FileManager.default.temporaryDirectory, environment: [:])
        }
        launch.cancel()
        await #expect(throws: CancellationError.self) { try await launch.value }
        #expect(!session.running && session.processID == nil)
        #expect(exits == 1)
        #expect(await session.stop())
        try await session.start(executable: python,
            arguments: ["-c", "import time;print('RESTART_READY',flush=True);time.sleep(30)"],
            directory: FileManager.default.temporaryDirectory, environment: [:])
        do { try await terminalWait { session.transcript.contains("RESTART_READY") } }
        catch { _ = await session.stop(); throw error }
        #expect(await session.stop())
        #expect(exits == 2 && session.processID == nil)
    }
}

@Test @MainActor func terminalInputOverflowFailsClosedAndCollectsGroup() async throws {
    guard try await isolatedTerminalTest("terminalInputOverflowFailsClosedAndCollectsGroup") else { return }
    _ = NSApplication.shared
    let python = URL(fileURLWithPath: "/usr/bin/python3")
    try await withFixtureExecutables([python]) {
        let session = ClaudeTerminalSession()
        var codes = [Int32?]()
        session.onExit = { codes.append($0) }
        try await session.start(executable: python,
            arguments: ["-c", "import time,tty;tty.setraw(0);print('OVERFLOW_READY',flush=True);time.sleep(30)"],
            directory: FileManager.default.temporaryDirectory, environment: [:])
        let pid = try #require(session.processID)
        do {
            try await terminalWait { session.transcript.contains("OVERFLOW_READY") }
            session.send(source: session.view, data: [UInt8](repeating: 65, count: 4 * 1024 * 1024 + 1)[...])
            try await terminalWait { codes.count == 1 && session.processID == nil }
            #expect(codes[0] == nil)
            #expect(!session.running)
            #expect(kill(-pid, 0) != 0)
        } catch { _ = await session.stop(); throw error }
        #expect(await session.stop())
    }
}

@Test @MainActor func abandonedTerminalProcessCollectsChildGroupAndReapsLeader() async throws {
    guard try await isolatedTerminalTest("abandonedTerminalProcessCollectsChildGroupAndReapsLeader") else { return }
    let python = URL(fileURLWithPath: "/usr/bin/python3")
    try await withFixtureExecutables([python]) {
        var process: ClaudeTerminalProcess? = ClaudeTerminalProcess()
        var ready = false
        process?.onOutput = { bytes in ready = ready || String(decoding: bytes, as: UTF8.self).contains("ABANDON_READY") }
        try process?.start(executable: python,
            arguments: ["-c", "import os,time;child=os.fork();print('ABANDON_READY',flush=True) if child else None;time.sleep(30)"],
            directory: FileManager.default.temporaryDirectory, environment: [:], size: winsize())
        let pid = try #require(process?.processID)
        try await terminalWait { ready }
        weak var weakProcess = process
        process = nil
        #expect(weakProcess == nil)
        try await terminalWait { kill(-pid, 0) != 0 }
        // Group disappearance can precede the background reaper's waitpid.
        // WNOWAIT observes completion without stealing that owned child's status.
        try await terminalWait {
            var info = siginfo_t()
            return waitid(P_PID, id_t(pid), &info, WEXITED | WNOHANG | WNOWAIT) < 0 && errno == ECHILD
        }
        var status: Int32 = 0
        #expect(waitpid(pid, &status, WNOHANG) == -1 && errno == ECHILD)
    }
}

@Test @MainActor func terminalLeaderExitDoesNotWaitForFloodingDescendant() async throws {
    guard try await isolatedTerminalTest("terminalLeaderExitDoesNotWaitForFloodingDescendant") else { return }
    let root = try terminalDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let childFile = root.appendingPathComponent("child")
    let python = URL(fileURLWithPath: "/usr/bin/python3")
    try await withFixtureExecutables([python]) {
        let process = ClaudeTerminalProcess()
        var exits = 0
        // Exercise exit while a slower consumer and a descendant share the PTY.
        process.onOutput = { _ in Thread.sleep(forTimeInterval: 0.005) }
        process.onExit = { status in #expect(status == 0); exits += 1 }
        let code = """
        import os,pathlib,signal,sys,time
        child=os.fork()
        if child==0:
         signal.signal(signal.SIGHUP,signal.SIG_IGN)
         pathlib.Path(sys.argv[1]).touch()
         while True: os.write(1,b'A'*65536)
        while not pathlib.Path(sys.argv[1]).exists(): time.sleep(.005)
        time.sleep(.1)
        sys.exit(0)
        """
        try process.start(executable: python, arguments: ["-c", code, childFile.path],
            directory: root, environment: [:], size: winsize())
        let pid = try #require(process.processID)
        defer { kill(-pid, SIGKILL) }
        try await terminalWait { exits == 1 }
        kill(-pid, SIGKILL)
        try await terminalWait { kill(-pid, 0) != 0 }
        #expect(exits == 1)
    }
}
