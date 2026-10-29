import Darwin
import Foundation

public enum RuntimePath {
    /// realpath provides one identity for /tmp, /private/tmp and symlink aliases.
    /// Resolve existing ancestors too, so a not-yet-created storage directory keeps its lock key.
    public static func canonical(_ url: URL) -> String {
        var current = url.standardizedFileURL
        var tail: [String] = []
        while true {
            if let pointer = realpath(current.path, nil) {
                let path = String(cString: pointer)
                free(pointer)
                return tail.reversed().reduce(path) { $0 + ($0 == "/" ? "" : "/") + $1 }
            }
            if current.path == "/" { return url.standardizedFileURL.path }
            tail.append(current.lastPathComponent)
            current.deleteLastPathComponent()
        }
    }
}
