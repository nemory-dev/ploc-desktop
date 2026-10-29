import Darwin
import Foundation
import PlocCore
import PlocRuntimeProtocol
import Testing
@testable import PlocRuntime

@Suite(.serialized) struct RegisteredProcessTests {
    @Test func registeredGateSupportsOrdinaryProjectAndHasNoEffectBeforeGO() async throws {
        let f = try ConnectedWorkspaceFixture(); defer { f.remove() }
        let executable = try f.runtime.script("printf x > marker\nprintf '%s|%s|%s' \"$PLOC_TEST_MODE\" \"$OPENAI_API_KEY\" \"$PWD\"\n")
        let registration = try makeRegistration(f, executable)
        try await f.runtime.grant([executable]) {
            let process = try OwnedProcess.prepareRegistered(launcher: f.runtime.launcher, executable: executable,
                directory: f.project, registration: registration,
                environmentSource: ["PLOC_TEST_MODE": "1", "OPENAI_API_KEY": "synthetic-key", "PWD": "wrong"])
            defer { process.close() }
            #expect(!FileManager.default.fileExists(atPath: f.project.appendingPathComponent("marker").path))
            try process.sendGO()
            let output = try await process.collect(timeout: 3)
            #expect(output.exitCode == 0)
            #expect(String(decoding: output.stdout, as: UTF8.self) == "||" + f.project.path)
            #expect(try String(contentsOf: f.project.appendingPathComponent("marker"), encoding: .utf8) == "x")
            #expect(process.openDescriptorCount == 0)
        }
    }
    @Test func replacedExecutableAfterREADYCannotRunAtGO() async throws {
        let f = try ConnectedWorkspaceFixture(); defer { f.remove() }
        let executable = try f.runtime.script("printf x > marker\n")
        let registration = try makeRegistration(f, executable)
        try await f.runtime.grant([executable]) {
            let process = try OwnedProcess.prepareRegistered(launcher: f.runtime.launcher, executable: executable,
                directory: f.project, registration: registration)
            defer { process.close() }
            let replacement = f.runtime.root.appendingPathComponent("replacement")
            try Data("#!/bin/sh\nprintf replaced > marker\n".utf8).write(to: replacement)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: replacement.path)
            try FileManager.default.removeItem(at: executable)
            try FileManager.default.moveItem(at: replacement, to: executable)
            try process.sendGO()
            #expect(try await process.collect(timeout: 3).exitCode != 0)
            #expect(!FileManager.default.fileExists(atPath: f.project.appendingPathComponent("marker").path))
        }
    }
    @Test func syntheticPathDoesNotAcceptRegisteredFlagsAndTestGrantIsRequired() async throws {
        let f = try ConnectedWorkspaceFixture(); defer { f.remove() }
        let executable = try f.runtime.script("exit 0\n")
        let registration = try makeRegistration(f, executable)
        #expect(throws: (any Error).self) {
            try OwnedProcess.prepareRegistered(launcher: f.runtime.launcher, executable: executable, directory: f.project, registration: registration)
        }
        await f.runtime.grant([executable]) {
            #expect(throws: (any Error).self) {
                try OwnedProcess.prepareSynthetic(launcher: f.runtime.launcher, executable: executable,
                    arguments: ["--stdio-registered"], directory: f.project, mode: .stdio,
                    environmentSource: ["PLOC_TEST_MODE": "1"])
            }
        }
    }
    private func makeRegistration(_ f: ConnectedWorkspaceFixture, _ executable: URL) throws -> RuntimeLocalRegistration {
        try .init(repository: .capture(f.project, directory: true), executable: .capture(executable, directory: false),
            launcher: .capture(f.runtime.launcher, directory: false), toolPaths: [:])
    }
}
