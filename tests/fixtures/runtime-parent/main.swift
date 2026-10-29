import Darwin
import Foundation
import PlocCore
import PlocRuntime

// Test-only helper: crash a real parent without deinit/FD cleanup while its launcher awaits GO.
guard CommandLine.arguments.count == 4, ProcessInfo.processInfo.environment["PLOC_TEST_MODE"] == "1",
      ["stdio", "pty"].contains(CommandLine.arguments[3]) else { exit(77) }
let root = URL(fileURLWithPath: CommandLine.arguments[1])
let launcher = URL(fileURLWithPath: CommandLine.arguments[2])
let executable = root.appendingPathComponent("child.sh")
do {
    try CommandExecutionPolicy.$allowedTestExecutables.withValue(Set([launcher, executable].map { RuntimePath.canonical($0) })) {
        let child = try OwnedProcess.prepareSynthetic(launcher: launcher, executable: executable, directory: root,
            mode: CommandLine.arguments[3] == "pty" ? .pty : .stdio)
        try Data(String(child.identity.pid).utf8).write(to: root.appendingPathComponent("child-pid"))
        kill(getpid(), SIGKILL)
        exit(1)
    }
} catch { exit(78) }
