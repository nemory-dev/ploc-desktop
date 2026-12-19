import Darwin
import Foundation
import PlocCore
import Testing
@testable import PlocRuntime

@Suite(.serialized) struct WorkflowValidationCrashTests {
    @Test func workflowValidationParentSIGKILLKeepsOriginalSlotAndEvidence() async throws {
        let environment = ProcessInfo.processInfo.environment
        if let control = environment["PLOC_VALIDATION_CRASH_CONTROL"], let point = environment["PLOC_VALIDATION_CRASH_POINT"] {
            try await crashParent(control: URL(fileURLWithPath: control), point: point)
            Issue.record("The isolated runner parent did not crash")
            return
        }
        let executable = URL(fileURLWithPath: CommandLine.arguments[0])
        let bundle = try #require(Bundle(for: ValidationCrashBundleToken.self).executableURL)
        for point in ["activeSaved", "intentSaved", "childPrepared", "beforeGO", "afterGO", "beforeResult", "resultSaved"] {
            let control = try RuntimeFixture(); defer { control.remove() }
            var env = environment.filter { ["DYLD_FRAMEWORK_PATH", "DYLD_LIBRARY_PATH"].contains($0.key) }
            env["PLOC_TEST_MODE"] = "1"; env["PLOC_VALIDATION_CRASH_CONTROL"] = control.root.path
            env["PLOC_VALIDATION_CRASH_POINT"] = point
            let killed = try await CommandExecutionPolicy.$allowedTestExecutables.withValue([RuntimePath.canonical(executable)]) {
                try await BoundedCommand.run(executable: executable, arguments: ["--test-bundle-path", bundle.path,
                    "--testing-library", "swift-testing", "--filter", "workflowValidationParentSIGKILLKeepsOriginalSlotAndEvidence"],
                    directory: control.root, environment: env, timeout: 30, limit: 65536)
            }
            let manifest = try RuntimeStoragePolicy.read(ValidationCrashManifest.self, at: control.root.appendingPathComponent("manifest.json"))
            defer {
                try? Data().write(to: manifest.root.appendingPathComponent("release"))
                try? FileManager.default.removeItem(at: manifest.root)
            }
            try #require(killed.exitCode == SIGKILL, "\(point): \(killed.exitCode) \(killed.stderr) \(killed.stdout)")
            #expect(!killed.truncated)
            let restored = try manifest.open()
            let artifacts = try await WorkflowArtifacts.openSynthetic(project: manifest.project, plan: manifest.plan,
                repository: URL(fileURLWithPath: manifest.project.repositoryIdentity), directory: manifest.root.appendingPathComponent("artifacts"),
                lockDirectory: manifest.root.appendingPathComponent("locks"))
            let initial = try await restored.recovery(id: manifest.id, artifact: manifest.artifact, validationID: "test")
            let confirmation = WorkflowTerminationConfirmation(processesStopped: true, note: "합성 runner 그룹 종료 확인")
            if point == "afterGO" {
                #expect(initial.observation == .alive && !initial.resolved)
                await #expect(throws: WorkflowValidationError.invalidBinding) { try await restored.confirmTermination(initial, confirmation: confirmation) }
                #expect(try await restored.recovery(id: manifest.id, artifact: manifest.artifact, validationID: "test").observation == .alive)
            }
            if point != "resultSaved" {
                await #expect(throws: WorkflowValidationError.incomplete) {
                    try await restored.run(id: UUID(), artifactID: manifest.artifact.id, validationID: "test", artifacts: artifacts)
                }
            } else {
                #expect(try await restored.result(id: manifest.id)?.evidence.passed == true)
            }
            try Data().write(to: manifest.root.appendingPathComponent("release"))
            var observed = try await restored.recovery(id: manifest.id, artifact: manifest.artifact, validationID: "test")
            let deadline = ContinuousClock.now.advanced(by: .seconds(8))
            while observed.process != nil && observed.observation != .exited && ContinuousClock.now < deadline {
                try await Task.sleep(for: .milliseconds(10))
                observed = try await restored.recovery(id: manifest.id, artifact: manifest.artifact, validationID: "test")
            }
            if observed.process != nil { try #require(observed.observation == .exited, "\(point)") }
            let marker = manifest.root.appendingPathComponent("starts")
            let starts = try? Data(contentsOf: marker)
            #expect(starts == (["afterGO", "beforeResult", "resultSaved"].contains(point) ? Data("start\n".utf8) : nil))
            if point != "resultSaved" {
                _ = try await restored.confirmTermination(observed, confirmation: confirmation)
                await #expect(throws: WorkflowValidationError.incomplete) {
                    try await restored.run(id: manifest.id, artifactID: manifest.artifact.id, validationID: "test", artifacts: artifacts)
                }
                let reopened = try manifest.open()
                #expect(try await reopened.terminationRelease(id: manifest.id) != nil)
                let next = try await CommandExecutionPolicy.$allowedTestExecutables.withValue([manifest.executable.path, manifest.launcher.path]) {
                    try await reopened.run(id: UUID(), artifactID: manifest.artifact.id, validationID: "test", artifacts: artifacts)
                }
                #expect(next.evidence.passed)
                #expect(try Data(contentsOf: marker) == (starts ?? Data()) + Data("start\n".utf8))
            } else {
                _ = try await restored.run(id: manifest.id, artifactID: manifest.artifact.id, validationID: "test", artifacts: artifacts)
                #expect(try Data(contentsOf: marker) == starts)
            }
        }
    }

    private func crashParent(control: URL, point: String) async throws {
        let f = try await ValidationFixture.make("exit 0\n")
        let ready = f.git.root.appendingPathComponent("starts"), release = f.git.root.appendingPathComponent("release")
        let body = "#!/Library/Developer/CommandLineTools/usr/bin/python3\nimport pathlib,time\np=pathlib.Path(" + String(reflecting: ready.path) + ")\nwith p.open('a') as out: out.write('start\\n')\n" +
            (point == "afterGO" ? "end=time.monotonic()+15\nwhile not pathlib.Path(" + String(reflecting: release.path) + ").exists() and time.monotonic()<end: time.sleep(0.01)\n" : "")
        try Data(body.utf8).write(to: f.executable)
        let manifest = ValidationCrashManifest(root: f.git.root, project: f.git.project, plan: f.git.plan, artifact: f.artifact,
                                               id: UUID(), executable: f.executable, launcher: f.launcher)
        try RuntimeStoragePolicy.write(manifest, at: control.appendingPathComponent("manifest.json"))
        let runner = try manifest.open(checkpoint: { checkpoint in
            guard String(describing: checkpoint) == point else { return }
            if point == "afterGO" {
                let deadline = Date().addingTimeInterval(5)
                while !FileManager.default.fileExists(atPath: ready.path), Date() < deadline { Thread.sleep(forTimeInterval: 0.005) }
                guard FileManager.default.fileExists(atPath: ready.path) else { throw WorkflowValidationError.incomplete }
            }
            guard kill(getpid(), SIGKILL) == 0 else { throw WorkflowValidationError.incomplete }
            while true { pause() }
        })
        _ = try await f.grant { try await runner.run(id: manifest.id, artifactID: f.artifact.id, validationID: "test", artifacts: f.artifacts) }
    }
}

private struct ValidationCrashManifest: Codable {
    let root: URL
    let project: WorkflowProject
    let plan: WorkflowPlanVersion
    let artifact: WorkflowCodeArtifact
    let id: UUID
    let executable: URL
    let launcher: URL
    func open(checkpoint: @escaping @Sendable (WorkflowValidationCheckpoint) throws -> Void = { _ in }) throws -> WorkflowValidationRunner {
        try WorkflowValidationRunner.openSynthetic(project: project, plan: plan,
            commands: [.init(id: "test", executable: executable, timeout: 20)], launcher: launcher,
            directory: root.appendingPathComponent("validation"), lockDirectory: root.appendingPathComponent("locks"), checkpoint: checkpoint)
    }
}
private final class ValidationCrashBundleToken: NSObject {}
