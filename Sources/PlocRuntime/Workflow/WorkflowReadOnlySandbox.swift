import Foundation
import PlocCore

/// Synthetic-only OS boundary: no writes or network, and no project/ambient data reads.
/// Interpreter/system libraries and the pinned fixture are readable; selected data arrives on stdin.
enum WorkflowReadOnlySandbox {
    static func wrap(_ registration: WorkflowRegistration, arguments: [String]) throws -> RuntimeLaunch {
        try registration.validate()
        let path = registration.executable.path.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        let profile = """
        (version 1)
        (allow default)
        (deny file-write*)
        (deny network*)
        (deny file-read-data)
        (allow file-read-data
          (literal "/")
          (subpath "/System") (subpath "/usr/lib") (subpath "/usr/share")
          (subpath "/bin") (subpath "/usr/bin") (subpath "/dev")
          (subpath "/Library/Developer/CommandLineTools")
          (literal "\(path)"))
        """
        return .init(executable: URL(fileURLWithPath: "/usr/bin/sandbox-exec"), arguments: ["-p", profile, registration.executable.path] + arguments)
    }
}
