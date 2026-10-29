import Foundation

public struct RuntimeLaunch: Sendable {
    public let executable: URL
    public let arguments: [String]
    public init(executable: URL, arguments: [String]) { self.executable = executable; self.arguments = arguments }
}

public enum ReviewSandbox {
    public static func wrap(executable: URL, arguments: [String], directory: URL) async throws -> RuntimeLaunch {
        guard FileManager.default.isExecutableFile(atPath: "/usr/bin/sandbox-exec") else {
            throw AgentRuntimeError.message("읽기 전용 검토에 필요한 macOS sandbox-exec를 찾지 못했습니다.")
        }
        var roots = [RuntimePath.canonical(directory)]
        for key in ["--absolute-git-dir", "--git-common-dir"] {
            let result = try await BoundedCommand.run(executable: URL(fileURLWithPath: "/usr/bin/git"),
                arguments: ["--no-optional-locks", "-c", "core.fsmonitor=false", "rev-parse", "--path-format=absolute", key], directory: directory)
            guard result.exitCode == 0, !result.truncated else { throw AgentRuntimeError.message("검토용 Git 쓰기 차단 경로를 확인하지 못했습니다.") }
            let path = result.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
            guard path.hasPrefix("/"), !path.contains("\n") else { throw AgentRuntimeError.message("검토용 Git 경로가 올바르지 않습니다.") }
            roots.append(RuntimePath.canonical(URL(fileURLWithPath: path)))
        }
        let rules = Set(roots).sorted().map { path in
            let escaped = path.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
            return "(deny file-write* (subpath \"\(escaped)\"))"
        }.joined(separator: "\n")
        return RuntimeLaunch(executable: URL(fileURLWithPath: "/usr/bin/sandbox-exec"),
                             arguments: ["-p", "(version 1)\n(allow default)\n" + rules, executable.path] + arguments)
    }
}
