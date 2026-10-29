// swift-tools-version: 6.0
import PackageDescription
let package = Package(name: "PlocPairing", platforms: [.macOS(.v15)], targets: [
    .systemLibrary(name: "CSQLite", pkgConfig: "sqlite3"),
    .target(name: "PlocCore", dependencies: ["CSQLite"]),
    .target(name: "PlocRuntimeProtocol"),
    .target(name: "PlocProcessSupport"),
    .target(name: "PlocRuntime", dependencies: ["PlocCore", "PlocRuntimeProtocol", "PlocProcessSupport", "CSQLite"]),
    .target(name: "PairingCore", dependencies: ["PlocRuntime", "PlocRuntimeProtocol", "PlocCore"]),
    .executableTarget(name: "PlocPTYLauncher", dependencies: ["PlocProcessSupport"]),
    .executableTarget(name: "PairingHost", dependencies: ["PairingCore"]),
    .testTarget(name: "PairingCoreTests", dependencies: ["PairingCore"]),
])
