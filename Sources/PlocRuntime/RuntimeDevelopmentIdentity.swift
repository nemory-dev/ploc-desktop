import Darwin
import Foundation
import PlocCore
import Security

/// Pins a peer from an already inspected synthetic bundle. This is not a distribution trust anchor:
/// a user who can replace the bundle can also replace the code from which this pin is derived.
public struct RuntimeDevelopmentIdentity: Sendable {
    public let identifier: String
    public let cdhash: String
    public var requirement: String { "identifier \"\(identifier)\" and cdhash H\"\(cdhash)\"" }

    public init(executable: URL) throws {
        let code = try Self.staticCode(executable)
        var information: CFDictionary?
        guard SecStaticCodeCheckValidity(code, SecCSFlags(rawValue: kSecCSStrictValidate), nil) == errSecSuccess,
              SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &information) == errSecSuccess,
              let info = information as? [String: Any],
              let name = info[kSecCodeInfoIdentifier as String] as? String,
              !name.isEmpty, name.utf8.allSatisfy({ (45...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) }),
              let hash = info[kSecCodeInfoUnique as String] as? Data, !hash.isEmpty else {
            throw AgentRuntimeError.message("개발 peer의 유효한 서명을 확인하지 못했습니다.")
        }
        identifier = name
        cdhash = hash.map { String(format: "%02x", $0) }.joined()
        _ = try parsedRequirement()
    }

    public func matches(_ executable: URL) throws -> Bool {
        SecStaticCodeCheckValidity(try Self.staticCode(executable), SecCSFlags(rawValue: kSecCSStrictValidate),
                                  try parsedRequirement()) == errSecSuccess
    }

    private func parsedRequirement() throws -> SecRequirement {
        var value: SecRequirement?
        guard SecRequirementCreateWithString(requirement as CFString, [], &value) == errSecSuccess, let value else {
            throw AgentRuntimeError.message("개발 peer 서명 requirement가 잘못되었습니다.")
        }
        return value
    }

    private static func staticCode(_ url: URL) throws -> SecStaticCode {
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(url as CFURL, [], &code) == errSecSuccess, let code else {
            throw AgentRuntimeError.message("개발 peer 코드를 읽지 못했습니다.")
        }
        return code
    }

    public static func validateBundlePeer(_ executable: URL, bundle: URL) throws {
        // standardizedFileURL can rewrite /private/tmp to /tmp on macOS; compare original
        // absolute paths against realpath so an actual symlink cannot be silently normalized away.
        let base = bundle
        let file = executable
        guard base.path == RuntimePath.canonical(base), file.path == RuntimePath.canonical(file),
              file.path.hasPrefix(base.path + "/") else {
            throw AgentRuntimeError.message("합성 번들 밖의 경로나 symlink는 사용할 수 없습니다.")
        }
        var current = file
        while true {
            var info = stat()
            guard lstat(current.path, &info) == 0, info.st_uid == getuid(), info.st_mode & 0o022 == 0,
                  (info.st_mode & S_IFMT) == (current.path == file.path ? S_IFREG : S_IFDIR) else {
                throw AgentRuntimeError.message("합성 번들 peer의 소유권/쓰기 권한이 잘못되었습니다.")
            }
            if current.path == base.path { break }
            current.deleteLastPathComponent()
        }
    }
}
