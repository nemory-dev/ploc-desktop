import Foundation
import PlocCore

public enum RuntimeLaunchEnvironment {
    public static let searchPath = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"

    /// No shell initialization, credential overrides, parent agent IDs, or SSH agent socket in the spike.
    public static func synthetic(source: [String: String], root: String, executable: String,
                                 toolPaths: [String: String] = [:]) throws -> [String: String] {
        var directories: [String] = []
        for name in toolPaths.keys.sorted() {
            guard ["git", "rg", "node"].contains(name), let path = toolPath(name, override: toolPaths[name]) else {
                throw AgentRuntimeError.message("Mac 실행 환경 확인 필요: \(name) 도구의 명시 경로가 없거나 잘못되었습니다.")
            }
            let directory = URL(fileURLWithPath: path).deletingLastPathComponent().path
            if !directories.contains(directory) { directories.append(directory) }
        }
        for directory in searchPath.split(separator: ":").map(String.init) where !directories.contains(directory) {
            directories.append(directory)
        }
        var result = CLIConfiguration.environment(source: source, directory: root)
        result.removeValue(forKey: "SSH_AUTH_SOCK")
        result["PATH"] = directories.joined(separator: ":")
        result["PLOC_TEST_MODE"] = "1"
        result["PLOC_TEST_ROOT"] = root
        result["PLOC_TEST_EXECUTABLE"] = executable
        return result
    }

    /// Explicit local paths only. Ambient provider/API/test/agent settings are excluded.
    public static func registered(source: [String: String], directory: String,
                                  toolPaths: [String: String] = [:]) throws -> [String: String] {
        var directories: [String] = []
        for name in toolPaths.keys.sorted() {
            guard ["git", "rg", "node"].contains(name), let path = toolPath(name, override: toolPaths[name]) else {
                throw AgentRuntimeError.message("Mac 실행 도구의 명시 경로를 확인하세요: \(name)")
            }
            let parent = URL(fileURLWithPath: path).deletingLastPathComponent().path
            if !directories.contains(parent) { directories.append(parent) }
        }
        for parent in ["/usr/bin", "/bin", "/usr/sbin", "/sbin"] where !directories.contains(parent) { directories.append(parent) }
        var result = CLIConfiguration.environment(source: source, directory: directory)
        result.removeValue(forKey: "SSH_AUTH_SOCK")
        result["PATH"] = directories.joined(separator: ":")
        return result
    }

    /// Discovery only. Never invokes a tool or a login shell, and never installs a missing tool.
    public static func canFind(_ name: String, path: String = searchPath) -> Bool {
        toolPath(name, path: path) != nil
    }

    /// An invalid explicit selection is an error, never a reason to use a different tool from PATH.
    public static func toolPath(_ name: String, override: String? = nil, path: String = searchPath) -> String? {
        guard !name.isEmpty, !name.contains("/"), !name.contains(":"), !name.utf8.contains(0),
              name != ".", name != ".." else { return nil }
        let candidates = override.map { [$0] } ?? path.split(separator: ":").map { String($0) + "/" + name }
        return candidates.first { candidate in
            guard candidate.hasPrefix("/"), !candidate.contains(":"), !candidate.utf8.contains(0),
                  !candidate.split(separator: "/").contains(where: { $0 == "." || $0 == ".." }),
                  URL(fileURLWithPath: candidate).lastPathComponent == name else { return false }
            let resolved = URL(fileURLWithPath: candidate).resolvingSymlinksInPath()
            guard let attributes = try? FileManager.default.attributesOfItem(atPath: resolved.path),
                  attributes[.type] as? FileAttributeType == .typeRegular else { return false }
            return FileManager.default.isExecutableFile(atPath: candidate)
        }
    }
}
