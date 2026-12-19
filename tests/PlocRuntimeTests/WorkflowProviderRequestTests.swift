import CSQLite
import Foundation
import PlocCore
import PlocRuntimeProtocol
import Testing
@testable import PlocRuntime

@Suite(.serialized) struct WorkflowProviderRequestTests {
    @Test func stoppedProviderRequestRemainsReadableWithoutBlockingExitOrAllowingAnswer() async throws {
        let f = try WorkflowUsageFixture(); defer { f.remove() }
        let script = try f.python(Self.provider)
        try await f.runtime.grant([script]) {
            let binding = try f.binding(script), dispatch = try await f.reserve()
            let store = f.scheduling.store, coordinator = try WorkflowCoordinator(store: store, driver: binding)
            do {
                _ = try await binding.start(dispatch)
                let request = try await Self.wait(binding, dispatch)
                try await coordinator.stop(dispatch.workflowID, expectedRevision: store.loadWorkflow(dispatch.workflowID).revision)
                let observed = try await coordinator.pollRuntime(now: Date())
                #expect(observed.failures.isEmpty)
                #expect(try store.loadWorkflow(dispatch.workflowID).state == .cancelled)
                #expect(try store.commands(workflowID: dispatch.workflowID).first?.recovery == .terminationObserved)
                let router = WorkflowRequestRouter(store: store, runtime: binding)
                let history = try await router.refresh()
                #expect(history.failures.isEmpty && history.requests.count == 1)
                #expect(history.requests.first?.id == request.id && history.requests.first?.canAnswer == false)
                await #expect(throws: (any Error).self) { try await router.answer(request, commandID: UUID(), allow: true) }
                await binding.shutdown()
                let restored = try f.binding(script)
                do {
                    let source = try await restored.providerRequestSource(request)
                    #expect(source.id == request.id && !source.canAnswer && source.receipt == nil)
                    await restored.shutdown()
                } catch { await restored.shutdown(); throw error }
            } catch { await binding.shutdown(); throw error }
        }
    }

    @Test func workflowLegacyApprovalRecordLeavesArrivalUnknown() throws {
        let (approval, _) = try approvalForTest()
        let bytes = try WorkflowDigest.encode(RuntimeApprovalRecord(approval: approval))
        let json = try #require(JSONSerialization.jsonObject(with: bytes) as? [String: Any])
        #expect(json["receivedAt"] == nil)
        let legacy = try JSONDecoder().decode(RuntimeApprovalRecord.self, from: bytes)
        #expect(legacy.receivedAt == nil && legacy.approval == approval)
    }
    @Test func workflowSourceRevalidatesOriginalRequestAndPreservesArrivalAfterRestore() async throws {
        let f = try WorkflowUsageFixture(); defer { f.remove() }
        let script = try f.python(Self.provider)
        try await f.runtime.grant([script]) {
            let binding = try f.binding(script), dispatch = try await f.reserve()
            _ = try await binding.start(dispatch)
            do {
                let request = try await Self.wait(binding, dispatch)
                let receivedAt = try #require(request.receivedAt)
                let source = try await binding.providerRequestSource(request)
                #expect(source.approval.detail == request.approval.detail && source.receivedAt == receivedAt)
                #expect(source.approval.detail.contains("printf SYNTHETIC"))
                let forged = WorkflowProviderRequest(dispatch: dispatch, bindingDigest: request.bindingDigest,
                    runtimeRevision: request.runtimeRevision, approval: .init(id: request.id, scope: request.approval.scope,
                        detail: "foreign source", expiresAt: request.approval.expiresAt), receipt: nil, canAnswer: true, projection: request.projection)
                await #expect(throws: WorkflowAdapterError.invalidBinding) { try await binding.providerRequestSource(forged) }
                #expect(!FileManager.default.fileExists(atPath: f.runtime.root.appendingPathComponent("answer-count").path))
                await binding.shutdown()
                let restored = try f.binding(script)
                do {
                    let historical = try await restored.providerRequestSource(request)
                    #expect(historical.receivedAt == receivedAt && !historical.canAnswer)
                    #expect(historical.approval.detail == request.approval.detail)
                    await restored.shutdown()
                } catch { await restored.shutdown(); throw error }
            } catch { await binding.shutdown(); throw error }
        }
    }

    @Test func workflowRequestArrivalIsRecordedBeforeFirstProjection() async throws {
        let f = try WorkflowUsageFixture(); defer { f.remove() }
        let script = try f.python(Self.provider)
        try await f.runtime.grant([script]) {
            let binding = try f.binding(script), dispatch = try await f.reserve()
            let startedAt = Date()
            _ = try await binding.start(dispatch)
            do {
                try await Self.waitForRuntimeApproval(f, dispatch)
                let observedAt = Date()
                let url = f.scheduling.store.directory.appendingPathComponent("runtimes/\(dispatch.attempt.id)/runtime/runtime.sqlite")
                var db: OpaquePointer?, statement: OpaquePointer?
                guard sqlite3_open_v2(url.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else { throw RuntimeFailure.storageBlocked }
                defer { sqlite3_finalize(statement); sqlite3_close(db) }
                #expect(sqlite3_prepare_v2(db, "SELECT payload FROM approvals", -1, &statement, nil) == SQLITE_OK)
                try #require(sqlite3_step(statement) == SQLITE_ROW)
                let data = Data(bytes: try #require(sqlite3_column_blob(statement, 0)), count: Int(sqlite3_column_bytes(statement, 0)))
                let object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
                let timestamp = try #require(object["receivedAt"] as? Double)
                let arrival = Date(timeIntervalSinceReferenceDate: timestamp)
                #expect(arrival >= startedAt && arrival <= observedAt)
                #expect(try f.scheduling.store.requests(workflowID: dispatch.workflowID).isEmpty)
                await binding.shutdown()
            } catch { await binding.shutdown(); throw error }
        }
    }

    @Test func workflowObservationProjectsProviderRequestToOriginalAttempt() async throws {
        let f = try WorkflowUsageFixture(); defer { f.remove() }
        let script = try f.python(Self.provider)
        try await f.runtime.grant([script]) {
            let binding = try f.binding(script), dispatch = try await f.reserve()
            _ = try await binding.start(dispatch)
            // start() acknowledges submission, not provider readiness. Await runtime registration
            // before testing whether one observation projects that already-existing request.
            try await Self.waitForRuntimeApproval(f, dispatch)
            _ = try await binding.observe(dispatch)
            let requests = try f.scheduling.store.requests(workflowID: dispatch.workflowID)
            #expect(requests.count == 1)
            let workflow = try f.scheduling.store.loadWorkflow(dispatch.workflowID)
            #expect(requests.first?.runtime == workflow.attempts.first?.runtime)
            #expect(requests.first?.kind == .providerApproval && requests.first?.state == .pending)
            await binding.shutdown()
        }
    }

    @Test func workflowProviderAnswerIsExactAndDeduplicated() async throws {
        let f = try WorkflowUsageFixture(); defer { f.remove() }
        let script = try f.python(Self.provider)
        try await f.runtime.grant([script]) {
            let binding = try f.binding(script), dispatch = try await f.reserve()
            let router = WorkflowRequestRouter(store: f.scheduling.store, runtime: binding)
            _ = try await binding.start(dispatch)
            let request = try await Self.wait(binding, dispatch), id = UUID()
            let receipt = try await router.answer(request, commandID: id, allow: true)
            #expect(receipt.approvalID == request.id)
            try await f.wait(binding, dispatch)
            #expect(try await router.answer(request, commandID: id, allow: true).commandID == id)
            await #expect(throws: (any Error).self) { try await router.answer(request, commandID: id, allow: false) }
            await #expect(throws: (any Error).self) { try await router.answer(request, commandID: UUID(), allow: true) }
            #expect(try await router.receipt(request, commandID: id)?.delivery == .observed)
            let report = try await router.refresh()
            #expect(report.failures.isEmpty && report.requests.count == 1)
            #expect(report.requests.first?.projection.state == .resolved)
            #expect(try String(contentsOf: f.runtime.root.appendingPathComponent("answer-count"), encoding: .utf8) == "answer\n")
            await binding.shutdown()
            let restored = try f.binding(script)
            #expect(try await restored.providerRequestReceipt(request, commandID: id)?.delivery == .observed)
            #expect(try await restored.providerRequests(dispatch).first?.canAnswer == false)
            await restored.shutdown()
        }
    }

    @Test func workflowRequestsWithSameWireSessionAndTurnNeverCrossProjects() async throws {
        let a = try WorkflowUsageFixture(), b = try WorkflowUsageFixture(); defer { a.remove(); b.remove() }
        let sa = try a.python(Self.provider), sb = try b.python(Self.provider)
        try await a.runtime.grant([sa, sb]) {
            let ba = try a.binding(sa), bb = try b.binding(sb)
            let da = try await a.reserve(), db = try await b.reserve()
            _ = try await ba.start(da); _ = try await bb.start(db)
            let ra = try await Self.wait(ba, da), rb = try await Self.wait(bb, db)
            #expect(ra.approval.scope.wireID == rb.approval.scope.wireID)
            #expect(ra.approval.scope.providerSessionID == rb.approval.scope.providerSessionID)
            #expect(ra.projection.targetDigest != rb.projection.targetDigest)
            await #expect(throws: (any Error).self) { try await ba.answerProviderRequest(rb, commandID: UUID(), allow: true) }
            _ = try await ba.answerProviderRequest(ra, commandID: UUID(), allow: false)
            try await a.wait(ba, da)
            #expect(try await bb.providerRequests(db).first?.canAnswer == true)
            #expect(!FileManager.default.fileExists(atPath: b.runtime.root.appendingPathComponent("answer-count").path))
            await ba.shutdown(); await bb.shutdown()
        }
    }

    @Test func workflowProviderInvalidationAndRestoreRejectOldAnswer() async throws {
        let f = try WorkflowUsageFixture(); defer { f.remove() }
        let script = try f.python(Self.provider)
        try await f.runtime.grant([script]) {
            let binding = try f.binding(script), dispatch = try await f.reserve()
            _ = try await binding.start(dispatch)
            let request = try await Self.wait(binding, dispatch)
            let w = try f.scheduling.store.loadWorkflow(dispatch.workflowID)
            try f.scheduling.store.updateWorkflow(w.id, expectedRevision: w.revision) {
                $0.execution?.invalidatedAttemptIDs.insert(dispatch.attempt.id)
            }
            await #expect(throws: (any Error).self) { try await binding.answerProviderRequest(request, commandID: UUID(), allow: true) }
            #expect(try await binding.providerRequests(dispatch).first?.projection.state == .expired)
            #expect(!FileManager.default.fileExists(atPath: f.runtime.root.appendingPathComponent("answer-count").path))
            await binding.shutdown()
            let restored = try f.binding(script)
            await #expect(throws: (any Error).self) { try await restored.answerProviderRequest(request, commandID: UUID(), allow: true) }
            #expect(try await restored.providerRequests(dispatch).first?.canAnswer == false)
            await restored.shutdown()
        }
    }

    @Test func workflowProviderQuestionKeepsSecretOutOfWorkflowAndRestoresReceiptOnly() async throws {
        let f = try WorkflowUsageFixture(); defer { f.remove() }
        let script = try f.python(Self.provider.replacingOccurrences(of: "'item/commandExecution/requestApproval'", with: "'item/tool/requestUserInput'")
            .replacingOccurrences(of: "'command':'printf SYNTHETIC'", with: "'questions':[{'id':'q','question':'Synthetic question','isSecret':True}]")
            .replacingOccurrences(of: "  send({'method':'item/started'", with: "  # No observation for question\n  #send({'method':'item/started'"))
        try await f.runtime.grant([script]) {
            let binding = try f.binding(script), dispatch = try await f.reserve()
            _ = try await binding.start(dispatch)
            let request = try await Self.wait(binding, dispatch), id = UUID(), secret = "synthetic-answer-" + UUID().uuidString
            #expect(request.projection.kind == .question && request.approval.questions.first?.secret == true)
            await #expect(throws: (any Error).self) { try await binding.answerProviderRequest(request, commandID: UUID(), allow: true, answers: ["wrong":"x"]) }
            _ = try await binding.answerProviderRequest(request, commandID: id, allow: true, answers: ["q":secret])
            try await f.wait(binding, dispatch)
            let last = try #require(try await binding.providerRequests(dispatch).first)
            #expect(last.receipt?.delivery == .written && last.projection.state == .unknown && !last.canAnswer)
            await binding.shutdown()
            let restored = try f.binding(script)
            #expect(try await restored.providerRequestReceipt(request, commandID: id)?.delivery == .written)
            await #expect(throws: (any Error).self) { try await restored.answerProviderRequest(request, commandID: id, allow: true, answers: ["q":secret]) }
            for case let url as URL in FileManager.default.enumerator(at: f.scheduling.root, includingPropertiesForKeys: [.isRegularFileKey])! {
                if try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true {
                    #expect(try Data(contentsOf: url).range(of: Data(secret.utf8)) == nil)
                }
            }
            await restored.shutdown()
        }
    }

    @Test func workflowLateProjectionCannotReopenResolvedRequest() async throws {
        let f = try WorkflowUsageFixture(); defer { f.remove() }
        let script = try f.python(Self.provider)
        try await f.runtime.grant([script]) {
            let binding = try f.binding(script), dispatch = try await f.reserve()
            _ = try await binding.start(dispatch)
            let old = try await Self.wait(binding, dispatch)
            _ = try await binding.answerProviderRequest(old, commandID: UUID(), allow: true)
            try await f.wait(binding, dispatch)
            let resolved = try #require(try await binding.providerRequests(dispatch).first)
            #expect(resolved.projection.state == .resolved)
            #expect(try f.scheduling.store.projectProviderRequest(old.projection).state == .resolved)
            await binding.shutdown()
        }
    }

    @Test func workflowMissingKnownApprovalIsFailureNotEmptyInbox() async throws {
        let f = try WorkflowUsageFixture(); defer { f.remove() }
        let script = try f.python(Self.provider)
        try await f.runtime.grant([script]) {
            let binding = try f.binding(script), dispatch = try await f.reserve()
            _ = try await binding.start(dispatch)
            _ = try await Self.wait(binding, dispatch)
            try Self.sql(f, dispatch, "DELETE FROM approvals")
            await #expect(throws: (any Error).self) { try await binding.providerRequests(dispatch) }
            let report = try await WorkflowRequestRouter(store: f.scheduling.store, runtime: binding).refresh()
            #expect(report.failures.count == 1 && report.requests.isEmpty)
            await binding.shutdown()
        }
    }

    @Test func workflowProviderConcurrentAnswersClaimOnlyOnce() async throws {
        let f = try WorkflowUsageFixture(); defer { f.remove() }
        let script = try f.python(Self.provider)
        try await f.runtime.grant([script]) {
            let binding = try f.binding(script), dispatch = try await f.reserve()
            _ = try await binding.start(dispatch)
            let request = try await Self.wait(binding, dispatch)
            let receipts = await withTaskGroup(of: RuntimeReceipt?.self) { group in
                for _ in 0..<8 { group.addTask { try? await binding.answerProviderRequest(request, commandID: UUID(), allow: true) } }
                var receipts: [RuntimeReceipt] = []
                for await receipt in group { if let receipt { receipts.append(receipt) } }
                return receipts
            }
            #expect(receipts.count == 1)
            try await f.wait(binding, dispatch)
            #expect(try String(contentsOf: f.runtime.root.appendingPathComponent("answer-count"), encoding: .utf8) == "answer\n")
            await binding.shutdown()
        }
    }

    @Test func workflowProviderRestoredDispatchingRemainsUnknownWithoutReplay() async throws {
        let f = try WorkflowUsageFixture(); defer { f.remove() }
        let script = try f.python(Self.provider)
        try await f.runtime.grant([script]) {
            let binding = try f.binding(script), dispatch = try await f.reserve()
            _ = try await binding.start(dispatch)
            let request = try await Self.wait(binding, dispatch), id = UUID()
            _ = try await binding.answerProviderRequest(request, commandID: id, allow: true)
            try await f.wait(binding, dispatch)
            var receipt = try #require(try await binding.providerRequestReceipt(request, commandID: id))
            await binding.shutdown()
            receipt.delivery = .dispatching
            let hex = try WorkflowDigest.encode(receipt).map { String(format: "%02x", $0) }.joined()
            try Self.sql(f, dispatch, "UPDATE receipts SET payload=X'\(hex)' WHERE id='\(id.uuidString)'")
            let restored = try f.binding(script)
            let recovered = try #require(try await restored.providerRequests(dispatch).first)
            #expect(recovered.receipt?.delivery == .unknown && recovered.projection.state == .unknown && !recovered.canAnswer)
            #expect(try await restored.answerProviderRequest(request, commandID: id, allow: true).delivery == .unknown)
            await #expect(throws: (any Error).self) { try await restored.answerProviderRequest(request, commandID: UUID(), allow: true) }
            #expect(try String(contentsOf: f.runtime.root.appendingPathComponent("answer-count"), encoding: .utf8) == "answer\n")
            await restored.shutdown()
        }
    }

    @Test func workflowProviderRejectsChangedTargetScopeAndStaleRevision() async throws {
        let f = try WorkflowUsageFixture(); defer { f.remove() }
        let script = try f.python(Self.provider)
        try await f.runtime.grant([script]) {
            let binding = try f.binding(script), dispatch = try await f.reserve()
            _ = try await binding.start(dispatch)
            let r = try await Self.wait(binding, dispatch)
            var scopes: [RuntimeApprovalScope] = []
            func change(_ edit: (inout RuntimeApprovalScope) -> Void) { var scope = r.approval.scope; edit(&scope); scopes.append(scope) }
            change { $0.wireID = .string("0") }; change { $0.providerConnectionGeneration = UUID() }
            change { $0.targetHash = String(repeating: "f", count: 64) }; change { $0.runGeneration = UUID() }
            change { $0.providerSessionID = "foreign" }; change { $0.turnID = "foreign" }
            change { $0.taskID = UUID() }; change { $0.serviceEpoch = UUID() }
            for scope in scopes {
                let approval = RuntimeApproval(id: r.id, scope: scope, detail: r.approval.detail, expiresAt: r.approval.expiresAt)
                let forged = WorkflowProviderRequest(dispatch: dispatch, bindingDigest: r.bindingDigest, runtimeRevision: r.runtimeRevision,
                    approval: approval, receipt: nil, canAnswer: true, projection: r.projection)
                await #expect(throws: WorkflowAdapterError.invalidBinding) { try await binding.answerProviderRequest(forged, commandID: UUID(), allow: true) }
            }
            let stale = WorkflowProviderRequest(dispatch: dispatch, bindingDigest: r.bindingDigest, runtimeRevision: 0,
                approval: r.approval, receipt: nil, canAnswer: true, projection: r.projection)
            do {
                _ = try await binding.answerProviderRequest(stale, commandID: UUID(), allow: true)
                Issue.record("Stale revision was accepted")
            } catch let failure as RuntimeCommandFailure {
                #expect(failure.code == RuntimeFailure.staleRevision.rawValue && failure.acceptance == .rejectedBeforeCommit)
            }
            #expect(!FileManager.default.fileExists(atPath: f.runtime.root.appendingPathComponent("answer-count").path))
            await binding.shutdown()
        }
    }

    @Test func workflowRouterSeparatesTwoProjectsInsideOneStoreAndHostBinding() async throws {
        let f = try WorkflowUsageFixture(); defer { f.remove() }
        let store = f.scheduling.store
        let coordinator = try WorkflowCoordinator(store: store, driver: WorkflowSyntheticDriver())
        let wa = try await f.scheduling.activate(coordinator, steps: [f.scheduling.step()])
        let wb = try await f.scheduling.activate(coordinator, steps: [f.scheduling.step()])
        let directories = [wa.projectID: f.runtime.root.appendingPathComponent(wa.projectID.uuidString),
                           wb.projectID: f.runtime.root.appendingPathComponent(wb.projectID.uuidString)]
        for url in directories.values { try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700]) }
        let scripts = directories.mapValues { $0.appendingPathComponent("provider.py") }
        for url in scripts.values {
            try Data(Self.provider.utf8).write(to: url)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.path)
        }
        try await f.runtime.grant(Array(scripts.values)) {
            let binding = try WorkflowRuntimeBinding(store: store) { d in
                let registration = try WorkflowRegistration(project: store.project(d.projectID), provider: .codex,
                    role: .implementation, directory: directories[d.projectID]!, executable: scripts[d.projectID]!, launcher: f.runtime.launcher)
                let packet = try WorkflowContextPacket(projectID: d.projectID, workflowID: d.workflowID,
                    attemptID: d.attempt.id, role: .implementation, planDigest: d.planDigest, goal: store.loadWorkflow(d.workflowID).goal,
                    instructionVersion: 1, testConfigurationVersion: 1, instructions: [.init(id: "scope", version: 1, text: "Synthetic only")],
                    artifacts: [], requirements: [], inputs: [])
                return try WorkflowCodexAdapter.launch(registration: registration, context: packet)
            }
            let a = try #require(try store.reserveNext(now: f.scheduling.now)), b = try #require(try store.reserveNext(now: f.scheduling.now))
            try store.markSubmissionStarted(a.attempt.commandID, expectedRevision: 0)
            try store.markSubmissionStarted(b.attempt.commandID, expectedRevision: 0)
            _ = try await binding.start(a); _ = try await binding.start(b)
            let ra = try await Self.wait(binding, a), rb = try await Self.wait(binding, b)
            let workspace = WorkflowWorkspace(store: store, runtime: binding, coordinator: coordinator)
            let report = try await workspace.snapshot(observing: false)
            #expect(report.issues.isEmpty && report.requests.count == 2)
            #expect(Set(report.requests.map { $0.dispatch.projectID }).count == 2)
            #expect(ra.approval.scope.workspaceID != rb.approval.scope.workspaceID)
            _ = try await workspace.answer(ra, commandID: UUID(), allow: true)
            try await f.wait(binding, a)
            #expect(try await binding.providerRequests(b).first?.canAnswer == true)
            #expect(!FileManager.default.fileExists(atPath: directories[b.projectID]!.appendingPathComponent("answer-count").path))
            #expect(try store.commands(workflowID: b.workflowID).first?.holdsProviderSlot == true)
            await workspace.close()
        }
    }

    @Test func workflowProviderDeadlineAndUnavailableStoreDoNotSend() async throws {
        let f = try WorkflowUsageFixture(); defer { f.remove() }
        let script = try f.python(Self.provider)
        try await f.runtime.grant([script]) {
            let binding = try f.binding(script), dispatch = try await f.reserve()
            _ = try await binding.start(dispatch)
            let request = try await Self.wait(binding, dispatch)
            let c = try WorkflowCoordinator(store: f.scheduling.store, driver: binding)
            _ = try await c.pollRuntime(now: dispatch.reservation.deadline.addingTimeInterval(1))
            await #expect(throws: (any Error).self) { try await binding.answerProviderRequest(request, commandID: UUID(), allow: true) }
            f.scheduling.store.close()
            await #expect(throws: (any Error).self) { try await binding.answerProviderRequest(request, commandID: UUID(), allow: false) }
            #expect(!FileManager.default.fileExists(atPath: f.runtime.root.appendingPathComponent("answer-count").path))
            await binding.shutdown()
        }
    }

    @Test func workflowMissingKnownBindingReportsFailureAfterReopen() async throws {
        let f = try WorkflowUsageFixture(); defer { f.remove() }
        let script = try f.python(Self.provider)
        try await f.runtime.grant([script]) {
            let binding = try f.binding(script), dispatch = try await f.reserve()
            _ = try await binding.start(dispatch)
            let request = try await Self.wait(binding, dispatch)
            await binding.shutdown()
            let parent = f.scheduling.store.directory.appendingPathComponent("runtimes/\(dispatch.attempt.id)")
            try FileManager.default.moveItem(at: parent, to: parent.appendingPathExtension("missing"))
            let restored = try f.binding(script)
            await #expect(throws: (any Error).self) { try await restored.providerRequests(dispatch) }
            await #expect(throws: (any Error).self) { try await restored.providerRequestSource(request) }
            await restored.shutdown()
        }
    }

    static func waitForRuntimeApproval(_ f: WorkflowUsageFixture, _ dispatch: WorkflowDispatch) async throws {
        let url = f.scheduling.store.directory.appendingPathComponent("runtimes/\(dispatch.attempt.id)/runtime/runtime.sqlite")
        let deadline = ContinuousClock.now.advanced(by: .seconds(8))
        while ContinuousClock.now < deadline {
            var db: OpaquePointer?, statement: OpaquePointer?
            guard sqlite3_open_v2(url.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else { throw RuntimeFailure.storageBlocked }
            let prepared = sqlite3_prepare_v2(db, "SELECT count(*) FROM approvals", -1, &statement, nil)
            let count = prepared == SQLITE_OK && sqlite3_step(statement) == SQLITE_ROW ? sqlite3_column_int(statement, 0) : -1
            sqlite3_finalize(statement); sqlite3_close(db)
            guard count >= 0 else { throw RuntimeFailure.storageBlocked }
            if count > 0 { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        throw RuntimeFailure.notReady
    }

    static func sql(_ f: WorkflowUsageFixture, _ dispatch: WorkflowDispatch, _ statement: String) throws {
        let url = f.scheduling.store.directory.appendingPathComponent("runtimes/\(dispatch.attempt.id)/runtime/runtime.sqlite")
        var db: OpaquePointer?
        guard sqlite3_open(url.path, &db) == SQLITE_OK else { throw RuntimeFailure.storageBlocked }
        defer { sqlite3_close(db) }
        guard sqlite3_exec(db, statement, nil, nil, nil) == SQLITE_OK else { throw RuntimeFailure.storageBlocked }
    }

    static func wait(_ binding: WorkflowRuntimeBinding, _ dispatch: WorkflowDispatch) async throws -> WorkflowProviderRequest {
        let deadline = ContinuousClock.now.advanced(by: .seconds(4))
        while ContinuousClock.now < deadline {
            if let request = try await binding.providerRequests(dispatch).first { return request }
            try await Task.sleep(for: .milliseconds(10))
        }
        throw RuntimeFailure.notReady
    }

    static let provider = #"""
#!/Library/Developer/CommandLineTools/usr/bin/python3
import json,sys,pathlib
def send(x): print(json.dumps(x),flush=True)
for line in sys.stdin:
 m=json.loads(line); method=m.get('method'); ident=m.get('id')
 if method=='initialize': send({'id':ident,'result':{}})
 elif method=='account/read': send({'id':ident,'result':{'account':{'type':'chatgpt'}}})
 elif method=='thread/start': send({'id':ident,'result':{'thread':{'id':'same-thread','turns':[]}}})
 elif method=='turn/start':
  send({'method':'turn/started','params':{'threadId':'same-thread','turn':{'id':'same-turn'}}})
  send({'id':ident,'result':{'turn':{'id':'same-turn'}}})
  send({'id':0,'method':'item/commandExecution/requestApproval','params':{'threadId':'same-thread','turnId':'same-turn','itemId':'tool','command':'printf SYNTHETIC'}})
 elif method=='turn/interrupt':
  send({'id':ident,'result':{}})
  send({'method':'turn/completed','params':{'threadId':'same-thread','turn':{'id':'same-turn','status':'interrupted'}}})
 elif method is None and ident==0:
  with open('answer-count','a') as f: f.write('answer\n')
  send({'method':'item/started','params':{'threadId':'same-thread','turnId':'same-turn','item':{'id':'tool','type':'commandExecution'}}})
  send({'method':'turn/completed','params':{'threadId':'same-thread','turn':{'id':'same-turn','status':'completed'}}})
"""#
}
