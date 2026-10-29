import Foundation
import PlocCore
import PlocRuntime
import PlocRuntimeProtocol

/// Hidden synthetic-only switch. Missing/invalid options fail closed without a legacy fallback.
enum RuntimeSyntheticLaunch {
    static func configuration(arguments: [String]) throws -> RuntimeSyntheticWorkspace? {
        guard arguments.contains("--runtime-synthetic-root") else { return nil }
        func option(_ key: String) throws -> URL {
            guard let index = arguments.firstIndex(of: key), arguments.filter({ $0 == key }).count == 1,
                  index + 1 < arguments.count, arguments[index + 1].hasPrefix("/") else { throw RuntimeFailure.malformed }
            return URL(fileURLWithPath: RuntimePath.canonical(URL(fileURLWithPath: arguments[index + 1])))
        }
        let root = try option("--runtime-synthetic-root")
        guard try option("--storage-directory").path == root.path else { throw RuntimeFailure.invalidScope }
        return try .init(root: root, launcher: option("--runtime-synthetic-launcher"),
            codex: option("--runtime-synthetic-codex"), claude: option("--runtime-synthetic-claude"))
    }
}
