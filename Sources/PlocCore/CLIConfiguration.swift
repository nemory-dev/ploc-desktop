import Foundation

public enum CLIConfiguration {
    // No ambient API keys, gateway settings, custom credential homes, or parent agent identity.
    public static func environment(source: [String: String] = ProcessInfo.processInfo.environment,
                                   directory: String) -> [String: String] {
        let allowed = ["HOME", "USER", "LOGNAME", "PATH", "SHELL", "TMPDIR", "LANG", "LC_ALL", "LC_CTYPE", "SSH_AUTH_SOCK"]
        var result = source.filter { allowed.contains($0.key) }
        result["PWD"] = directory
        result["TERM"] = "xterm-256color"
        result["COLORTERM"] = "truecolor"
        result["LANG"] = result["LANG"] ?? "en_US.UTF-8"
        return result
    }

    public static let codexOptions = ["-c", "forced_login_method=\"chatgpt\"", "-c", "model_provider=\"openai\"",
                                      "-c", "approval_policy=\"on-request\"", "-c", "approvals_reviewer=\"user\"",
                                      "-c", "sandbox_mode=\"workspace-write\""]
    public static var codexArguments: [String] { codexOptions + ["app-server", "--listen", "stdio://"] }

    public static func claudeSettings(reviewing: Bool = false) -> String {
        var settings: [String: Any] = ["forceLoginMethod": "claudeai", "env": [
            "ANTHROPIC_API_KEY": "", "ANTHROPIC_AUTH_TOKEN": "", "ANTHROPIC_BASE_URL": "https://api.anthropic.com",
            "CLAUDE_CODE_USE_BEDROCK": "0", "CLAUDE_CODE_USE_VERTEX": "0", "CLAUDE_CODE_USE_FOUNDRY": "0", "ANTHROPIC_PROFILE": ""
        ]]
        if reviewing { settings["disableAllHooks"] = true }
        // Fixed, non-secret session settings. Original user/project files stay untouched.
        return String(decoding: try! JSONSerialization.data(withJSONObject: settings, options: [.sortedKeys]), as: UTF8.self)
    }

    public static func claudeArguments(sessionID: String, resuming: Bool, prompt: String, reviewing: Bool = false) -> [String] {
        var args = ["--settings", claudeSettings(reviewing: reviewing), "--permission-mode", reviewing ? "plan" : "manual",
                    resuming ? "--resume" : "--session-id", sessionID]
        if reviewing { args += ["--tools", "Read,Glob,Grep", "--strict-mcp-config", "--mcp-config", "{\"mcpServers\":{}}"] }
        if !prompt.isEmpty { args += ["--", prompt] }
        return args
    }

    public static func validateAuthentication(_ provider: AgentProvider, output: String) throws {
        let valid: Bool
        switch provider {
        case .codex:
            valid = output.trimmingCharacters(in: .whitespacesAndNewlines) == "Logged in using ChatGPT"
        case .claude:
            let data = Data(output.utf8)
            let value = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
            let keySource = value?["apiKeySource"] as? String
            let apiProvider = value?["apiProvider"] as? String
            valid = value?["loggedIn"] as? Bool == true && value?["authMethod"] as? String == "claude.ai"
                && (keySource == nil || keySource == "none") && (apiProvider == nil || apiProvider == "firstParty")
        }
        guard valid else {
            throw AgentRuntimeError.message("\(provider.title)의 기존 구독 로그인을 확인할 수 없습니다. 터미널에서 본인 구독으로 로그인한 뒤 다시 확인하세요. API 인증으로 전환하지 않습니다.")
        }
    }

    public static func executable(_ provider: AgentProvider, override: String? = nil,
                                  environment: [String: String] = ProcessInfo.processInfo.environment) throws -> URL {
        if CommandExecutionPolicy.restrictsExecution {
            guard let override else {
                throw AgentRuntimeError.message("테스트에서는 합성 CLI 경로를 명시해야 합니다. 설치된 CLI를 탐색하지 않습니다.")
            }
            try CommandExecutionPolicy.validateCLI(URL(fileURLWithPath: override))
        }
        let home = environment["HOME"] ?? FileManager.default.homeDirectoryForCurrentUser.path
        let paths = (environment["PATH"] ?? "").split(separator: ":").map(String.init)
            + [home + "/.local/bin", "/opt/homebrew/bin", "/usr/local/bin", "/usr/bin"]
        let candidates = override.map { [$0] } ?? paths.map { $0 + "/" + provider.rawValue }
        guard let path = candidates.first(where: { $0.hasPrefix("/") && FileManager.default.isExecutableFile(atPath: $0) }) else {
            throw AgentRuntimeError.message("\(provider.title) CLI를 찾지 못했습니다. 설치된 실행 파일 위치를 선택하세요.")
        }
        return URL(fileURLWithPath: path)
    }
}
