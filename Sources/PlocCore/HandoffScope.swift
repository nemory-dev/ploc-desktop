import Foundation

enum HandoffScope {
    static let privateNames = [".env*", ".mcp.json", "auth.json", ".credentials.json", "credentials.json", "secrets.json",
                               ".npmrc", ".pypirc", ".netrc", "*.pem", "*.key", "*.p12", "*.pfx"]
    static let privatePaths = [".claude/settings*.json", ".codex/config.toml", ".aws/**", ".ssh/**"]
    static var exclusions: [String] { (privateNames + privatePaths).map { ":(exclude,glob)**/" + $0 } }
    static func isPrivate(_ path: String) -> Bool {
        let parts = path.split(separator: "/").map(String.init)
        if parts.contains(".aws") || parts.contains(".ssh") { return true }
        let filename = parts.last ?? ""
        if privateNames.contains(where: { NSPredicate(format: "SELF LIKE %@", $0).evaluate(with: filename) }) { return true }
        if parts.contains(".claude"), filename.hasPrefix("settings"), filename.hasSuffix(".json") { return true }
        return parts.contains(".codex") && filename == "config.toml"
    }
}
