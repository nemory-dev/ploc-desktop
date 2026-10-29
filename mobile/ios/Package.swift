// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "PlocMobile",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "PlocMobileClient", targets: ["PlocMobileClient"]),
        .library(name: "PlocMobileUI", targets: ["PlocMobileUI"]),
    ],
    targets: [
        .target(name: "PlocRuntimeWire"),
        .target(name: "PlocMobileClient", dependencies: ["PlocRuntimeWire"], exclude: ["Fixtures"],
                plugins: ["EmbedSyntheticFixture"]),
        .target(name: "PlocMobileUI", dependencies: ["PlocMobileClient", "PlocRuntimeWire"]),
        .testTarget(name: "PlocMobileClientTests", dependencies: ["PlocMobileClient", "PlocRuntimeWire"]),
        .executableTarget(name: "SyntheticFixtureCompiler", path: "Tools/SyntheticFixtureCompiler"),
        .plugin(name: "EmbedSyntheticFixture", capability: .buildTool(), dependencies: ["SyntheticFixtureCompiler"]),
    ]
)
