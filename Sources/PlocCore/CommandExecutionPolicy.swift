import Foundation

/// Tests fail closed at process boundaries, even when a negative test unexpectedly reaches launch.
/// Task-local grants stay with the synthetic fixture; parallel tests cannot enable each other.
public enum CommandExecutionPolicy {
    public static let isTesting: Bool = {
        let process = ProcessInfo.processInfo
        return process.arguments.contains { $0.contains(".xctest") || $0 == "--testing-library" }
            || process.environment["XCTestConfigurationFilePath"] != nil
            || process.environment["PLOC_TEST_MODE"] == "1"
    }()

    @TaskLocal public static var allowedTestExecutables: Set<String> = []
    // Only the explicit live test body may grant this. An opt-in environment variable alone
    // must never enable CLI execution in ordinary tests running alongside it.
    @TaskLocal public static var allowsLiveCLI = false

    public static var restrictsExecution: Bool { isTesting && !allowsLiveCLI }

    public static func validateCLI(_ executable: URL) throws {
        guard restrictsExecution else { return }
        guard allowedTestExecutables.contains(RuntimePath.canonical(executable)) else {
            throw AgentRuntimeError.message("테스트에서 허용하지 않은 CLI 실행을 차단했습니다.")
        }
    }

    public static func validate(executable: URL, arguments: [String], allowsSystemUtility: Bool = false) throws {
        guard restrictsExecution else { return }
        let path = RuntimePath.canonical(executable)
        if path == "/usr/bin/sandbox-exec" {
            // Validate the wrapped target too. Authorizing sandbox-exec itself is insufficient.
            guard arguments.count >= 3, arguments[0] == "-p", arguments[2].hasPrefix("/") else {
                throw AgentRuntimeError.message("테스트에서 알 수 없는 sandbox 실행을 차단했습니다.")
            }
            try validate(executable: URL(fileURLWithPath: arguments[2]), arguments: Array(arguments.dropFirst(3)),
                         allowsSystemUtility: allowsSystemUtility)
        } else if allowsSystemUtility && ["/usr/bin/git", "/usr/bin/printf", "/usr/bin/touch", "/bin/sleep"].contains(path) {
            return
        } else {
            try validateCLI(executable)
        }
    }
}
