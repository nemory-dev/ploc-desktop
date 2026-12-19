import Foundation
import PlocCore
import PlocRuntimeProtocol
import Testing
@testable import PlocRuntime

struct WorkflowAdapterTests {
    @Test func workflowExecutableMutationWithoutPathReplacementIsRejected() throws {
        let f = try RuntimeFixture(); defer { f.remove() }
        let script = try f.script("exit 0\n")
        let project = WorkflowProject(repositoryIdentity: "synthetic", targetRef: "refs/heads/main", isSynthetic: true)
        let registration = try WorkflowRegistration(project: project, provider: .codex, role: .implementation,
            directory: f.root, executable: script, launcher: f.launcher)
        let handle = try FileHandle(forWritingTo: script)
        try handle.seekToEnd(); try handle.write(contentsOf: Data("# changed\n".utf8)); try handle.close()
        #expect(throws: RuntimeFailure.storageBlocked) { try registration.validate() }
    }

    @Test func workflowRejectsUnsupportedCapability() throws {
        let codex = WorkflowProviderCapabilities(provider: .codex, supported: [.planning, .implementation, .approvals])
        #expect(throws: WorkflowAdapterError.unsupportedCapability) { try codex.require(role: .review) }
        #expect(throws: WorkflowAdapterError.unsupportedCapability) { try codex.require(role: .implementation, requiring: [.exactResume]) }
        try codex.require(role: .planning)
        let reviewer = WorkflowProviderCapabilities(provider: .claude, supported: [.review, .structuredResult])
        try reviewer.require(role: .review, requiring: [.structuredResult])
        #expect(throws: WorkflowAdapterError.unsupportedCapability) { try reviewer.require(role: .implementation) }
    }

    @Test func workflowRegistrationRejectsActualAndReplacedPaths() throws {
        let f = try RuntimeFixture(); defer { f.remove() }
        let script = try f.script("exit 0\n")
        let actual = WorkflowProject(repositoryIdentity: "actual", targetRef: "refs/heads/main")
        #expect(throws: WorkflowAdapterError.actualGateClosed) {
            try WorkflowRegistration(project: actual, provider: .codex, role: .implementation,
                directory: f.root, executable: script, launcher: f.launcher)
        }
        let project = WorkflowProject(repositoryIdentity: "synthetic", targetRef: "refs/heads/main", isSynthetic: true)
        let registration = try WorkflowRegistration(project: project, provider: .codex, role: .implementation,
            directory: f.root, executable: script, launcher: f.launcher)
        try registration.validate()
        try FileManager.default.moveItem(at: script, to: f.root.appendingPathComponent("old.sh"))
        _ = try f.script("exit 0\n")
        #expect(throws: RuntimeFailure.storageBlocked) { try registration.validate() }
    }
}
