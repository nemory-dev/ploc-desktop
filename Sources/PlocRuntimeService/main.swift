import Darwin
import Foundation
import PlocRuntime

// No Mach service or LaunchAgent is registered at G0. Diagnostics require an explicit synthetic root.
let arguments = Array(CommandLine.arguments.dropFirst())
guard arguments.count == 3, arguments[0] == "--synthetic-root", ["--health", "--handshake"].contains(arguments[2]) else {
    FileHandle.standardError.write(Data("notReady: use --synthetic-root <temporary-directory> --health|--handshake\n".utf8))
    exit(78)
}
do {
    let root = try OwnedProcess.validateSyntheticRoot(URL(fileURLWithPath: arguments[1]))
    let host = try RuntimeCoordinator(directory: root)
    let data: Data
    if arguments[2] == "--health" { data = try JSONEncoder().encode(await host.health()) }
    else { data = try JSONEncoder().encode(await host.handshake(protocolMajor: 1)) }
    try FileHandle.standardOutput.write(contentsOf: data + Data([10]))
} catch {
    FileHandle.standardError.write(Data("notReady: runtime bootstrap failed\n".utf8))
    exit(78)
}
