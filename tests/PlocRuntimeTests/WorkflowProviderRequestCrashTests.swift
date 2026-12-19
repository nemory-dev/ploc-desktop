import Darwin
import Foundation
import PlocCore
import PlocRuntimeProtocol
import Testing
@testable import PlocRuntime

@Suite(.serialized) struct WorkflowProviderRequestCrashTests {
    @Test func workflowProviderAnswerParentCrashNeverResends() async throws {
        let environment = ProcessInfo.processInfo.environment
        if let control = environment["PLOC_REQUEST_CRASH_CONTROL"], let point = environment["PLOC_REQUEST_CRASH_POINT"],
           let kind = environment["PLOC_REQUEST_CRASH_KIND"] {
            try await crashParent(control: URL(fileURLWithPath: control), point: point, question: kind == "question")
            Issue.record("The requested approval checkpoint did not terminate its parent")
            return
        }
        let runner = URL(fileURLWithPath: CommandLine.arguments[0])
        let bundle = try #require(Bundle(for: RequestCrashBundleToken.self).executableURL)
        for kind in ["approval", "question"] {
            for point in ["beforeClaim", "afterClaim", "beforeWrite", "afterWrite", "afterSettlement"] {
                let control = try RuntimeFixture(); defer { control.remove() }
                var childEnvironment = environment.filter { ["DYLD_FRAMEWORK_PATH", "DYLD_LIBRARY_PATH"].contains($0.key) }
                childEnvironment["PLOC_TEST_MODE"] = "1"
                childEnvironment["PLOC_REQUEST_CRASH_CONTROL"] = control.root.path
                childEnvironment["PLOC_REQUEST_CRASH_POINT"] = point
                childEnvironment["PLOC_REQUEST_CRASH_KIND"] = kind
                let result = try await CommandExecutionPolicy.$allowedTestExecutables.withValue([RuntimePath.canonical(runner)]) {
                    try await BoundedCommand.run(executable: runner,
                        arguments: ["--test-bundle-path", bundle.path, "--testing-library", "swift-testing",
                                    "--filter", "workflowProviderAnswerParentCrashNeverResends"],
                        directory: control.root, environment: childEnvironment, timeout: 12, limit: 65_536)
                }
                let saved = try RuntimeStoragePolicy.read(RequestCrashManifest.self, at: control.root.appendingPathComponent("manifest.json"))
                defer {
                    try? Data().write(to: saved.runtime.appendingPathComponent("release"))
                    try? FileManager.default.removeItem(at: saved.storage)
                    try? FileManager.default.removeItem(at: saved.runtime)
                }
                try #require(result.exitCode == SIGKILL, "\(kind)/\(point): \(result.exitCode), \(result.stdout) \(result.stderr)")
                #expect(!result.truncated)
                let store = try WorkflowStore.open(storageDirectory: saved.storage); defer { store.close() }
                let binding = try WorkflowRuntimeBinding(store: store, launch: { _ in
                    Issue.record("Recovery must not launch a replacement provider")
                    throw WorkflowAdapterError.invalidBinding
                })
                let router = WorkflowRequestRouter(store: store, runtime: binding)
                let request = saved.request
                let observed = try #require(try await binding.providerRequests(saved.dispatch).first)
                #expect(!observed.canAnswer)
                let receipt = try await router.receipt(request, commandID: saved.commandID)
                switch point {
                case "beforeClaim":
                    #expect(receipt == nil && observed.approval.state == .invalidated && observed.projection.state == .expired)
                case "afterClaim":
                    #expect(receipt?.delivery == .notDispatched && observed.projection.state == .expired)
                case "beforeWrite", "afterWrite":
                    #expect(receipt?.delivery == .unknown && observed.projection.state == .unknown)
                default:
                    #expect(receipt?.delivery == .written && observed.projection.state == .unknown)
                }
                if let receipt {
                    #expect(receipt.commandID == saved.commandID && receipt.approvalID == request.id)
                    #expect(receipt.acceptedServiceEpoch == request.approval.scope.serviceEpoch)
                }
                let answers = kind == "question" ? ["q": Self.secret] : [:]
                if kind == "approval", receipt != nil {
                    #expect(try await router.answer(request, commandID: saved.commandID, allow: true) == receipt)
                } else {
                    await #expect(throws: (any Error).self) {
                        try await router.answer(request, commandID: saved.commandID, allow: true, answers: answers)
                    }
                }
                await #expect(throws: (any Error).self) {
                    try await router.answer(request, commandID: UUID(), allow: true, answers: answers)
                }
                let countURL = saved.runtime.appendingPathComponent("answer-count")
                let expected = ["afterWrite", "afterSettlement"].contains(point) ? Data("answer\n".utf8) : nil
                let deadline = ContinuousClock.now.advanced(by: .seconds(4))
                while expected != nil && !FileManager.default.fileExists(atPath: countURL.path) && ContinuousClock.now < deadline {
                    try await Task.sleep(for: .milliseconds(10))
                }
                #expect((try? Data(contentsOf: countURL)) == expected)
                let workflow = try store.loadWorkflow(saved.dispatch.workflowID)
                #expect(workflow.attempts.count == 1 && workflow.attempts[0].outcome != .succeeded)
                #expect(workflow.execution?.results.isEmpty == true)
                #expect(try store.commands(workflowID: workflow.id)[0].holdsProviderSlot)
                for case let url as URL in FileManager.default.enumerator(at: saved.storage, includingPropertiesForKeys: [.isRegularFileKey])! {
                    if try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true {
                        #expect(try Data(contentsOf: url).range(of: Data(Self.secret.utf8)) == nil)
                    }
                }
                try Data().write(to: saved.runtime.appendingPathComponent("release"))
                let childURL = store.directory.appendingPathComponent("runtimes/\(saved.dispatch.attempt.id)/child.json")
                let child = try RuntimeStoragePolicy.read(WorkflowRuntimeChildRecord.self, at: childURL)
                let cleanupDeadline = ContinuousClock.now.advanced(by: .seconds(4))
                while WorkflowRuntimeProcessProbe.observe(child.process) != .exited && ContinuousClock.now < cleanupDeadline {
                    try await Task.sleep(for: .milliseconds(10))
                }
                #expect(WorkflowRuntimeProcessProbe.observe(child.process) == .exited)
                #expect((try? Data(contentsOf: countURL)) == expected)
                await binding.shutdown()
            }
        }
    }

    private func crashParent(control: URL, point: String, question: Bool) async throws {
        let f = try WorkflowUsageFixture()
        var provider = WorkflowProviderRequestTests.provider
            .replacingOccurrences(of: "import json,sys,pathlib", with: "import json,sys,pathlib,time")
            .replacingOccurrences(of: "  send({'method':'item/started'", with: "  #send({'method':'item/started'")
            .replacingOccurrences(of: "  send({'method':'turn/completed','params':{'threadId':'same-thread','turn':{'id':'same-turn','status':'completed'}}})", with: "  deadline=time.monotonic()+15\n  while not pathlib.Path('release').exists() and time.monotonic()<deadline: time.sleep(0.01)")
        if question {
            provider = provider.replacingOccurrences(of: "'item/commandExecution/requestApproval'", with: "'item/tool/requestUserInput'")
                .replacingOccurrences(of: "'command':'printf SYNTHETIC'", with: "'questions':[{'id':'q','question':'Synthetic question','isSecret':True}]")
        }
        let script = try f.python(provider)
        try await f.runtime.grant([script]) {
            let binding = try f.binding(script, fault: { checkpoint in
                guard case let .approval(boundary) = checkpoint, String(describing: boundary) == point else { return }
                guard kill(getpid(), SIGKILL) == 0 else { throw RuntimeFailure.notReady }
                while true { pause() }
            })
            let dispatch = try await f.reserve()
            _ = try await binding.start(dispatch)
            let request = try await WorkflowProviderRequestTests.wait(binding, dispatch), commandID = UUID()
            try RuntimeStoragePolicy.write(RequestCrashManifest(storage: f.scheduling.root, runtime: f.runtime.root,
                dispatch: dispatch, bindingDigest: request.bindingDigest, revision: request.runtimeRevision,
                approval: request.approval, projection: request.projection, commandID: commandID),
                at: control.appendingPathComponent("manifest.json"))
            _ = try await WorkflowRequestRouter(store: f.scheduling.store, runtime: binding)
                .answer(request, commandID: commandID, allow: true, answers: question ? ["q": Self.secret] : [:])
            await binding.shutdown()
        }
    }
    private static let secret = "SYNTHETIC-CRASH-ANSWER-DO-NOT-PERSIST"
}

private struct RequestCrashManifest: Codable {
    let storage: URL
    let runtime: URL
    let dispatch: WorkflowDispatch
    let bindingDigest: String
    let revision: UInt64
    let approval: RuntimeApproval
    let projection: WorkflowRequest
    let commandID: UUID
    var request: WorkflowProviderRequest {
        .init(dispatch: dispatch, bindingDigest: bindingDigest, runtimeRevision: revision,
              approval: approval, receipt: nil, canAnswer: true, projection: projection)
    }
}
private final class RequestCrashBundleToken: NSObject {}
