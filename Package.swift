// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "PlocDesktop",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "PlocDesktop", targets: ["PlocDesktop"])],
    targets: [
        .systemLibrary(name: "CSQLite", pkgConfig: "sqlite3"),
        .target(name: "PlocCore", dependencies: ["CSQLite"]),
        .executableTarget(name: "PlocDesktop", dependencies: ["PlocCore"]),
        .testTarget(name: "PlocCoreTests", dependencies: ["PlocCore", "CSQLite"], path: "tests/PlocCoreTests"),
        .testTarget(name: "PlocDesktopTests", dependencies: ["PlocDesktop", "PlocCore"], path: "tests/PlocDesktopTests"),
    ]
)
