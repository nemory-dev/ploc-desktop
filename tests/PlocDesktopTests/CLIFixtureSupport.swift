import Foundation
import PlocCore

@MainActor
func withFixtureExecutables<T>(_ executables: [URL], operation: @MainActor () async throws -> T) async rethrows -> T {
    try await CommandExecutionPolicy.$allowedTestExecutables.withValue(
        Set(executables.map { RuntimePath.canonical($0) }), operation: operation)
}
