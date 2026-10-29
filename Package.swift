// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "PlocDesktop",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "PlocDesktop", targets: ["PlocDesktop"]),
        .executable(name: "PlocRuntimeService", targets: ["PlocRuntimeService"]),
        .executable(name: "PlocPTYLauncher", targets: ["PlocPTYLauncher"]),
        .executable(name: "PlocRuntimeSpike", targets: ["PlocRuntimeSpike"]),
    ],
    dependencies: [
        .package(url: "https://github.com/migueldeicaza/SwiftTerm.git", exact: "1.20.0"),
    ],
    targets: [
        .systemLibrary(name: "CSQLite", pkgConfig: "sqlite3"),
        .target(name: "PlocCore", dependencies: ["CSQLite"]),
        .target(name: "PlocRuntimeProtocol"),
        .target(name: "PlocProcessSupport"),
        .target(name: "PlocRuntime", dependencies: ["PlocCore", "PlocRuntimeProtocol", "PlocProcessSupport", "CSQLite"]),
        .executableTarget(name: "PlocRuntimeService", dependencies: ["PlocRuntime"]),
        .executableTarget(name: "PlocPTYLauncher", dependencies: ["PlocProcessSupport"]),
        .target(name: "PairingCore", dependencies: ["PlocRuntime", "PlocRuntimeProtocol", "PlocCore"], path: "mobile/mac-pairing/Sources/PairingCore"),
        .executableTarget(name: "PlocDesktop", dependencies: ["PlocCore", "PlocRuntime", "PlocRuntimeProtocol", "PairingCore", .product(name: "SwiftTerm", package: "SwiftTerm")]),
        .testTarget(name: "PlocCoreTests", dependencies: ["PlocCore", "CSQLite"], path: "tests/PlocCoreTests"),
        .testTarget(name: "PlocDesktopTests", dependencies: ["PlocDesktop", "PlocCore", "PlocRuntime", "PlocRuntimeProtocol", "PairingCore"], path: "tests/PlocDesktopTests"),
        .executableTarget(name: "PlocRuntimeParentFixture", dependencies: ["PlocRuntime"], path: "tests/fixtures/runtime-parent"),
        .executableTarget(name: "PlocRuntimeSpike", dependencies: ["PlocRuntime"], path: "tests/fixtures/runtime/spike"),
        .testTarget(name: "PlocRuntimeTests", dependencies: ["PlocRuntime", "PlocRuntimeService", "PlocPTYLauncher", "PlocRuntimeParentFixture", "PlocRuntimeSpike"], path: "tests/PlocRuntimeTests"),
    ]
)
