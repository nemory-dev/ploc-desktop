import Foundation
import Network
import Security

@available(macOS 15.0, *)
public struct TLSIdentity {
    public let identity: sec_identity_t
    public let certificate: Data

    public init(directory: URL, advertisedHost: String) throws {
        guard Self.isPrivateIPv4(advertisedHost) else { throw PairingError.malformed }
        try PrivateFiles.validateDirectory(directory)
        let key = directory.appendingPathComponent("tls-key.pem"), cert = directory.appendingPathComponent("tls-cert.pem")
        let config = directory.appendingPathComponent("tls-host")
        if let previous = try PrivateFiles.read(config, maximum: 64) {
            guard String(decoding: previous, as: UTF8.self) == advertisedHost,
                  try PrivateFiles.read(key, maximum: 8192) != nil,
                  try PrivateFiles.read(cert, maximum: 8192) != nil else { throw PairingError.storage }
        } else {
            guard try PrivateFiles.read(key, maximum: 8192) == nil, try PrivateFiles.read(cert, maximum: 8192) == nil else { throw PairingError.storage }
            try Self.openssl(["req", "-x509", "-newkey", "ec", "-pkeyopt", "ec_paramgen_curve:P-256", "-pkeyopt", "ec_param_enc:named_curve", "-nodes", "-days", "30",
                "-subj", "/CN=Ploc synthetic host", "-keyout", key.path, "-out", cert.path,
                "-addext", "subjectAltName=IP:" + advertisedHost, "-addext", "basicConstraints=critical,CA:TRUE",
                "-addext", "keyUsage=critical,digitalSignature,keyCertSign", "-addext", "extendedKeyUsage=serverAuth"])
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: key.path)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: cert.path)
            try PrivateFiles.write(Data(advertisedHost.utf8), to: config)
        }
        let password = try PairingAuthority.random(), p12 = directory.appendingPathComponent(".identity-" + UUID().uuidString + ".p12")
        defer { try? FileManager.default.removeItem(at: p12) }
        try Self.openssl(["pkcs12", "-export", "-inkey", key.path, "-in", cert.path, "-out", p12.path,
            "-passout", "env:PLOC_PAIR_P12"], password: password)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: p12.path)
        guard let data = try PrivateFiles.read(p12, maximum: 16_384) else { throw PairingError.storage }
        var items: CFArray?
        let status = SecPKCS12Import(data as CFData, [kSecImportExportPassphrase as String: password, kSecImportToMemoryOnly as String: true] as CFDictionary, &items)
        guard status == errSecSuccess, let first = (items as? [[String: Any]])?.first,
              let raw = first[kSecImportItemIdentity as String], CFGetTypeID(raw as CFTypeRef) == SecIdentityGetTypeID() else { throw PairingError.storage }
        let imported = raw as! SecIdentity
        guard let protocolIdentity = sec_identity_create(imported) else { throw PairingError.storage }
        var leaf: SecCertificate?
        guard SecIdentityCopyCertificate(imported, &leaf) == errSecSuccess, let leaf else { throw PairingError.storage }
        self.identity = protocolIdentity
        self.certificate = SecCertificateCopyData(leaf) as Data
    }
    static func openssl(_ arguments: [String], password: String? = nil) throws {
        let process = Process(); process.executableURL = URL(fileURLWithPath: "/usr/bin/openssl")
        process.arguments = arguments
        process.environment = ["PATH": "/usr/bin:/bin", "PLOC_PAIR_P12": password ?? ""]
        process.standardOutput = FileHandle.nullDevice; process.standardError = FileHandle.nullDevice
        try process.run(); process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw PairingError.storage }
    }
    public static func isPrivateIPv4(_ host: String) -> Bool {
        let parts = host.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 4 else { return false }
        let bytes = parts.compactMap { UInt8($0) }
        guard bytes.count == 4, zip(parts, bytes).allSatisfy({ String($0.1) == $0.0 }) else { return false }
        return bytes[0] == 10 || bytes[0] == 127 || (bytes[0] == 192 && bytes[1] == 168) ||
            (bytes[0] == 172 && (16...31).contains(bytes[1]))
    }
}
