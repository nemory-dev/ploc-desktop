import CSQLite
import Darwin
import Foundation
import PlocCore
import PlocRuntimeProtocol
import Testing
@testable import PlocRuntime

@Suite(.serialized) struct RuntimeParallelTests {
    @Test func acceptedParallelIntegrationOutlivesTheIPCDeadlineWithoutLosingItsReceipt() async throws {
        let f = try await ParallelEngineFixture(); defer { f.runtime.remove() }
        let engine = try await f.open()
        let group = try await engine.create(repository: f.repo, codexGoal: "A", claudeGoal: "B")
        for (lane, path, provider) in [(RuntimeParallelLane.codex, group.codexPath, AgentProvider.codex), (.claude, group.claudePath, .claude)] {
            try Data(provider.rawValue.utf8).write(to: URL(fileURLWithPath: path).appendingPathComponent(provider.rawValue + ".txt"))
            var task = AgentTask(workspace: path, goal: "synthetic", provider: provider)
            task.runs[0].state = .needsReview; task.runs[0].output = "synthetic evidence"
            try await engine.host.saveWorkspaceTask(task)
            try await engine.confirm(groupID: group.id, lane: lane, taskID: task.id, runID: task.runs[0].id)
        }
        let facade = RuntimeOperationsHost(parallel: engine, repositories: [:])
        let listener = RuntimeXPCListener(host: facade, policy: .init(expectedUID: getuid(), signatureCheck: { _ in true }))
        defer { listener.invalidate() }
        let client = RuntimeXPCClient(endpoint: listener.endpoint); defer { client.invalidate() }
        let handshake = try await client.handshake(protocolMajor: RuntimeLimits.protocolMajor)
        let scope = try await client.workspaceScope()
        let command = RuntimeCommand(kind: .parallelOperation, storageID: scope.storageID, serviceEpoch: handshake.serviceEpoch,
            workspaceID: scope.workspaceID, expectedRevision: scope.revision, parallelMutation: .integrate(groupID: group.id))
        let gate = try ParallelGitReadGate(repository: f.repo)
        do {
            let accepted = try await client.execute(command)
            #expect(accepted.delivery == .dispatching && accepted.groupID == group.id)
            try await gate.waitUntilHeld()
            #expect(try await client.queryReceipt(command.commandID) == accepted)
            #expect(try await client.execute(command) == accepted)
            var changed = command; changed.parallelMutation = .rebuild(groupID: group.id)
            await #expect(throws: RuntimeFailure.conflict) { try await client.execute(changed) }
            var competing = command; competing.commandID = UUID()
            competing.expectedRevision = try await client.workspaceScope().revision
            await #expect(throws: RuntimeFailure.workspaceBusy) { try await client.execute(competing) }
            await #expect(throws: RuntimeFailure.notFound) { try await client.queryReceipt(competing.commandID) }
            await #expect(throws: RuntimeFailure.workspaceBusy) { try await facade.suspendForArchive() }
            try await Task.sleep(for: .milliseconds(3_100))
            #expect(try await client.queryReceipt(command.commandID) == accepted)
            #expect(try await client.health().state == .ready)
            #expect(try await client.workspaceState(.single).busy)
            #expect(try await engine.groups().first?.integrationPath == nil)
            // Shutdown cannot release the writer before Git and receipt settlement finish.
            #expect(await engine.shutdown() == false)
            try gate.release()
            let completed = try await f.settled(facade, commandID: command.commandID)
            #expect(completed.delivery == .observed)
            #expect(completed.acceptedRevision == accepted.acceptedRevision && completed.eventSequence > accepted.eventSequence)
            let integrated = try #require(try await engine.groups().first)
            #expect(integrated.state == .needsReview && integrated.snapshots.count == 2)
            let path = try #require(integrated.integrationPath)
            #expect(try String(contentsOfFile: path + "/codex.txt", encoding: .utf8) == "codex")
            #expect(try String(contentsOfFile: path + "/claude.txt", encoding: .utf8) == "claude")
            #expect(await engine.shutdown())
        } catch {
            try gate.release()
            _ = try? await f.settled(facade, commandID: command.commandID)
            _ = await engine.shutdown()
            throw error
        }
    }
    @Test func cancelledParallelWaiterKeepsAcceptedWorkQueryableAfterReconnect() async throws {
        let f = try await ParallelEngineFixture(); defer { f.runtime.remove() }
        let engine = try await f.open(); let repositoryID = UUID()
        let facade = RuntimeOperationsHost(parallel: engine, repositories: [repositoryID: f.repo])
        let listener = RuntimeXPCListener(host: facade, policy: .init(expectedUID: getuid(), signatureCheck: { _ in true }))
        defer { listener.invalidate() }
        let transport = RuntimeXPCClient(endpoint: listener.endpoint); defer { transport.invalidate() }
        let client = RuntimeWorkspaceClient(host: transport)
        let gate = try ParallelGitReadGate(repository: f.repo)
        let waiter = Task { try await client.performParallel(.create(repositoryID: repositoryID, codexGoal: "A", claudeGoal: "B")) }
        do {
            try await gate.waitUntilHeld()
            let id = try #require(await client.lastCommandID)
            let accepted = try await transport.queryReceipt(id)
            #expect(accepted.delivery == .dispatching)
            waiter.cancel()
            switch await waiter.result {
            case .success: Issue.record("A cancelled completion waiter must not report acceptance as success")
            case .failure(let error):
                let failure = try #require(error as? RuntimeWorkspaceCommandFailure)
                #expect(failure.commandID == id && failure.failure == nil)
            }
            transport.invalidate()
            let reconnected = RuntimeXPCClient(endpoint: listener.endpoint); defer { reconnected.invalidate() }
            _ = try await reconnected.handshake(protocolMajor: RuntimeLimits.protocolMajor)
            #expect(try await reconnected.queryReceipt(id) == accepted)
            await #expect(throws: RuntimeFailure.workspaceBusy) { try await facade.suspendForArchive() }
            try gate.release()
            #expect(try await f.settled(reconnected, commandID: id).delivery == .observed)
            #expect(try await engine.groups().map(\.id) == [id])
            #expect(try await reconnected.events(after: 0).events.filter { $0.kind == .commandAccepted }.count == 1)
            #expect(await engine.shutdown())
        } catch {
            waiter.cancel(); try gate.release()
            _ = await waiter.result
            if let id = await client.lastCommandID { _ = try? await f.settled(facade, commandID: id) }
            _ = await engine.shutdown()
            throw error
        }
    }
    @Test func localParallelExecutionCancellationStillStopsGitInsteadOfOnlyItsWaiter() async throws {
        let f = try await ParallelEngineFixture(); defer { f.runtime.remove() }
        let engine = try await f.open(); let repositoryID = UUID()
        let facade = RuntimeOperationsHost(parallel: engine, repositories: [repositoryID: f.repo])
        let scope = try await facade.workspaceScope()
        let command = RuntimeCommand(kind: .parallelOperation, storageID: scope.storageID, serviceEpoch: scope.serviceEpoch,
            workspaceID: scope.workspaceID, expectedRevision: scope.revision,
            parallelMutation: .create(repositoryID: repositoryID, codexGoal: "A", claudeGoal: "B"))
        let gate = try ParallelGitReadGate(repository: f.repo)
        let execution = Task { try await facade.execute(command) }
        do {
            try await gate.waitUntilHeld()
            #expect(try await facade.queryReceipt(command.commandID).delivery == .dispatching)
            execution.cancel()
            try gate.release()
            switch await execution.result {
            case .success: Issue.record("Local execute cancellation must stop the owned Git operation")
            case .failure(let error): #expect(error is CancellationError)
            }
            #expect(try await facade.queryReceipt(command.commandID).delivery == .unknown)
            #expect(try await engine.groups().isEmpty)
            #expect(await engine.shutdown())
        } catch {
            execution.cancel(); try gate.release(); _ = await execution.result
            _ = await engine.shutdown()
            throw error
        }
    }
    @Test(arguments: [false, true]) func parallelCompletionFailureRetainsItsOriginalCodeAndCommandID(useXPC: Bool) async throws {
        let f = try await ParallelEngineFixture(); defer { f.runtime.remove() }
        let engine = try await f.open(); let repositoryID = UUID()
        let facade = RuntimeOperationsHost(parallel: engine, repositories: [repositoryID: f.repo])
        let listener = useXPC ? RuntimeXPCListener(host: facade, policy: .init(expectedUID: getuid(), signatureCheck: { _ in true })) : nil
        defer { listener?.invalidate() }
        let transport = listener.map { RuntimeXPCClient(endpoint: $0.endpoint) }; defer { transport?.invalidate() }
        let client = RuntimeWorkspaceClient(host: transport.map { $0 as any RuntimeHost } ?? facade)
        // Git completes, but the final receipt cannot be marked observed.
        try f.sql("CREATE TRIGGER reject_observed BEFORE UPDATE ON operation_receipts WHEN json_extract(CAST(NEW.payload AS TEXT),'$.delivery')='observed' BEGIN SELECT RAISE(ABORT,'synthetic'); END")
        do {
            _ = try await client.performParallel(.create(repositoryID: repositoryID, codexGoal: "A", claudeGoal: "B"))
            Issue.record("Receipt settlement failure must not become successful completion")
        } catch let error as RuntimeWorkspaceCommandFailure {
            #expect(error.failure == .storageBlocked)
            #expect(await client.lastCommandID == error.commandID)
        }
        let id = try #require(await client.lastCommandID)
        let receipt = try await f.settled(facade, commandID: id)
        #expect(receipt.delivery == .unknown && receipt.failure == .storageBlocked)
        #expect(try await engine.groups().map(\.id) == [id])
        #expect(await engine.shutdown())
        try f.sql("DROP TRIGGER reject_observed")
        let reopened = try await f.open()
        #expect(try await reopened.host.queryReceipt(id) == receipt)
        #expect(try await reopened.groups().map(\.id) == [id])
        #expect(await reopened.shutdown())
    }
    @Test func unwritableParallelSettlementFailsTheWaiterAndRecoversAsUnknownWithoutReplay() async throws {
        let f = try await ParallelEngineFixture(); defer { f.runtime.remove() }
        let engine = try await f.open(); let repositoryID = UUID()
        let facade = RuntimeOperationsHost(parallel: engine, repositories: [repositoryID: f.repo])
        let listener = RuntimeXPCListener(host: facade, policy: .init(expectedUID: getuid(), signatureCheck: { _ in true }))
        defer { listener.invalidate() }
        let transport = RuntimeXPCClient(endpoint: listener.endpoint); defer { transport.invalidate() }
        let client = RuntimeWorkspaceClient(host: transport)
        let before = try await facade.workspaceScope()
        try f.sql("CREATE TRIGGER reject_settlement BEFORE UPDATE ON operation_receipts BEGIN SELECT RAISE(ABORT,'synthetic'); END")
        do {
            _ = try await client.performParallel(.create(repositoryID: repositoryID, codexGoal: "A", claudeGoal: "B"))
            Issue.record("Unwritable settlement must not return a successful receipt")
        } catch let error as RuntimeWorkspaceCommandFailure {
            #expect(error.failure == .storageBlocked)
            #expect(await client.lastCommandID == error.commandID)
        }
        let id = try #require(await client.lastCommandID)
        let receipt = try await transport.queryReceipt(id)
        #expect(receipt.delivery == .dispatching && receipt.failure == nil)
        #expect(try await transport.health().state == .storageBlocked)
        var drained = false
        for _ in 0..<500 {
            if await engine.shutdown() { drained = true; break }
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(drained)
        try f.sql("DROP TRIGGER reject_settlement")
        let reopened = try await f.open()
        let next = RuntimeOperationsHost(parallel: reopened, repositories: [repositoryID: f.repo])
        let uncertain = try await next.queryReceipt(id)
        #expect(uncertain.delivery == .unknown && uncertain.failure == nil)
        #expect(uncertain.acceptedRevision == receipt.acceptedRevision)
        let original = RuntimeCommand(commandID: id, kind: .parallelOperation, storageID: before.storageID,
            serviceEpoch: before.serviceEpoch, workspaceID: before.workspaceID, expectedRevision: before.revision,
            parallelMutation: .create(repositoryID: repositoryID, codexGoal: "A", claudeGoal: "B"))
        #expect(try await next.execute(original) == uncertain)
        #expect(try await reopened.groups().map(\.id) == [id])
        #expect(try await next.events(after: 0).events.filter { $0.kind == .commandAccepted }.count == 1)
        #expect(await reopened.shutdown())
    }
    @Test func partialRollbackKeepsIncompleteMarkerAndBothRuntimeFacadesAvailable() async throws {
        let f = try await ParallelEngineFixture(); defer { f.runtime.remove() }
        let s = try await OperationsFixture(); defer { s.runtime.remove() }
        var task = AgentTask(workspace: s.repo.path, goal: "synthetic", provider: .codex)
        task.runs[0].state = .needsReview; task.runs[0].output = "evidence"
        try await AgentTaskStore(directory: s.legacy).save([task])
        let original = try Data(contentsOf: s.legacy.appendingPathComponent("tasks.json"))
        let workspace = try await s.open(); let engine = try await f.open()
        _ = try await engine.create(repository: f.repo, codexGoal: "A", claudeGoal: "B")
        var orphan = AgentTask(workspace: f.repo.path, goal: "unmatched archive document", provider: .codex)
        orphan.runs[0].state = .needsReview
        try await engine.host.saveWorkspaceTask(orphan)
        let single = RuntimeOperationsHost(workspace: workspace, repositories: [:])
        let parallel = RuntimeOperationsHost(parallel: engine, repositories: [:])
        let destination = f.runtime.root.appendingPathComponent("partial")
        await #expect(throws: RuntimeFailure.storageBlocked) {
            try await RuntimeRollbackArchive.create(single: single, parallel: parallel, to: destination)
        }
        #expect(FileManager.default.fileExists(atPath: destination.appendingPathComponent("rollback-incomplete").path))
        #expect(!FileManager.default.fileExists(atPath: destination.appendingPathComponent("rollback-archive.json").path))
        #expect(try Data(contentsOf: s.legacy.appendingPathComponent("tasks.json")) == original)
        let client = RuntimeWorkspaceClient(host: single)
        _ = try await client.perform(.refresh(taskID: task.id, runID: task.runs[0].id))
        try await parallel.suspendForArchive(); await parallel.resumeAfterArchive()
        #expect(try await client.state().tasks.count == 1)
        #expect(await workspace.shutdown()); #expect(await engine.shutdown())
    }
    @Test func unknownExecutionBlocksWholeRollbackBeforeCreatingAnArchive() async throws {
        let f = try await ParallelEngineFixture(); defer { f.runtime.remove() }
        let s = try await OperationsFixture(); defer { s.runtime.remove() }
        var task = AgentTask(workspace: s.repo.path, goal: "unknown", provider: .codex)
        task.runs[0].state = .unknown
        try await AgentTaskStore(directory: s.legacy).save([task])
        let workspace = try await s.open(); let engine = try await f.open()
        let single = RuntimeOperationsHost(workspace: workspace, repositories: [:])
        let parallel = RuntimeOperationsHost(parallel: engine, repositories: [:])
        let destination = f.runtime.root.appendingPathComponent("blocked")
        await #expect(throws: RuntimeFailure.notReady) {
            try await RuntimeRollbackArchive.create(single: single, parallel: parallel, to: destination)
        }
        #expect(!FileManager.default.fileExists(atPath: destination.path))
        try await single.suspendForArchive(); await single.resumeAfterArchive()
        try await parallel.suspendForArchive(); await parallel.resumeAfterArchive()
        #expect(await workspace.shutdown()); #expect(await engine.shutdown())
    }
    @Test func completeRollbackArchiveReadsBothStoresAndPreservesOriginals() async throws {
        let f = try await ParallelEngineFixture(); defer { f.runtime.remove() }
        let s = try await OperationsFixture(); defer { s.runtime.remove() }
        var task = AgentTask(workspace: s.repo.path, goal: "legacy evidence", provider: .codex)
        task.runs[0].state = .needsReview; task.runs[0].assistantResponse = "exact evidence"; task.runs[0].output = "raw synthetic"
        try await AgentTaskStore(directory: s.legacy).save([task])
        let original = try Data(contentsOf: s.legacy.appendingPathComponent("tasks.json"))
        let workspace = try await s.open(); let engine = try await f.open()
        let group = try await engine.create(repository: f.repo, codexGoal: "A", claudeGoal: "B")
        let single = RuntimeOperationsHost(workspace: workspace, repositories: [:])
        let parallel = RuntimeOperationsHost(parallel: engine, repositories: [:])
        let destination = f.runtime.root.appendingPathComponent("compatibility")
        try await RuntimeRollbackArchive.create(single: single, parallel: parallel, to: destination)
        let readback = try await AgentTaskStore(directory: destination.appendingPathComponent("single")).load()
        #expect(readback[0].id == task.id && readback[0].runs[0].assistantResponse == "exact evidence")
        #expect(readback[0].runs[0].output.isEmpty)
        let groups = try ParallelWorktreeManager.decodeManifest(Data(contentsOf: destination.appendingPathComponent("parallel/parallel-worktrees.json")))
        #expect(groups[0].id == group.id && groups[0].codexPath == group.codexPath)
        #expect(!FileManager.default.fileExists(atPath: destination.appendingPathComponent("rollback-incomplete").path))
        #expect(try Data(contentsOf: s.legacy.appendingPathComponent("tasks.json")) == original)
        #expect(!FileManager.default.fileExists(atPath: f.legacy.appendingPathComponent("parallel-worktrees.json").path))
        let client = RuntimeWorkspaceClient(host: single)
        _ = try await client.perform(.refresh(taskID: task.id, runID: task.runs[0].id))
        #expect(await workspace.shutdown()); #expect(await engine.shutdown())
    }
    @Test func wireParallelReceiptFailureHappensBeforeAnyWorktreeEffect() async throws {
        let f = try await ParallelEngineFixture(); defer { f.runtime.remove() }
        let engine = try await f.open()
        let repositoryID = UUID()
        let host = RuntimeOperationsHost(parallel: engine, repositories: [repositoryID: f.repo])
        let snapshot = try await host.snapshot(); let health = try await host.health()
        let command = RuntimeCommand(kind: .parallelOperation, storageID: snapshot.storageID, serviceEpoch: health.serviceEpoch,
            workspaceID: snapshot.workspaceID, expectedRevision: snapshot.revision,
            parallelMutation: .create(repositoryID: repositoryID, codexGoal: "A", claudeGoal: "B"))
        try f.sql("CREATE TRIGGER reject_intent BEFORE INSERT ON operation_receipts BEGIN SELECT RAISE(ABORT,'synthetic'); END")
        await #expect(throws: RuntimeFailure.storageBlocked) { try await host.execute(command) }
        #expect(try await engine.groups().isEmpty)
        #expect(try await host.snapshot().revision == snapshot.revision)
        #expect(try await host.snapshot().eventSequence == snapshot.eventSequence)
        await #expect(throws: RuntimeFailure.notFound) { try await host.queryReceipt(command.commandID) }
        #expect(!FileManager.default.fileExists(atPath: f.legacy.appendingPathComponent("worktrees").path))
        #expect(await engine.shutdown())
    }

    @Test func wireIntegrationReviewUsesEngineContextAndPreviousReviewReadIsScoped() async throws {
        let f = try await ParallelEngineFixture(); defer { f.runtime.remove() }
        let engine = try await f.open()
        let group = try await engine.create(repository: f.repo, codexGoal: "A", claudeGoal: "B")
        for (lane, path, provider) in [(RuntimeParallelLane.codex, group.codexPath, AgentProvider.codex), (.claude, group.claudePath, .claude)] {
            let child = try await engine.lane(groupID: group.id, lane: lane)
            try await f.runtime.grant([URL(fileURLWithPath: path).appendingPathComponent("fixture.sh")]) {
                let id = try await child.start(workspace: path, goal: "synthetic", provider: provider)
                let state = try await f.finished(child)
                try await engine.confirm(groupID: group.id, lane: lane, taskID: state.tasks[0].id, runID: id)
            }
        }
        let integrated = try await engine.integrate(groupID: group.id)
        let path = try #require(integrated.integrationPath)
        let repositoryID = UUID()
        let host = RuntimeOperationsHost(parallel: engine, repositories: [repositoryID: f.repo])
        do {
            try await f.runtime.grant([URL(fileURLWithPath: path).appendingPathComponent("fixture.sh")]) {
                let snapshot = try await host.snapshot(); let health = try await host.health()
                let command = RuntimeCommand(kind: .startTask, storageID: snapshot.storageID, serviceEpoch: health.serviceEpoch,
                    workspaceID: snapshot.workspaceID, expectedRevision: snapshot.revision,
                    workspaceRoute: .lane(groupID: group.id, lane: .integration),
                    workspaceMutation: .start(repositoryID: repositoryID, goal: "review", provider: .codex, excluding: []))
                let receipt = try await host.execute(command)
                let child = try await engine.lane(groupID: group.id, lane: .integration)
                let state = try await f.finished(child)
                #expect(state.tasks[0].runs[0].id == receipt.runID && state.tasks[0].runs[0].effectivePurpose == .review)
                #expect(state.tasks[0].runs[0].initialPrompt?.contains(integrated.snapshots[0].patchHash) == true)
            }
        } catch { _ = await engine.shutdown(); throw error }
        let snapshot = try await host.snapshot(); let health = try await host.health()
        _ = try await host.execute(.init(kind: .parallelOperation, storageID: snapshot.storageID, serviceEpoch: health.serviceEpoch,
            workspaceID: snapshot.workspaceID, expectedRevision: snapshot.revision, parallelMutation: .rebuild(groupID: group.id)))
        let previous = try await host.workspaceState(.previousIntegration(groupID: group.id, index: 0))
        let saved = try JSONDecoder().decode(AgentTask.self, from: try #require(previous.tasks.first))
        #expect(saved.workspace == path && saved.runs[0].effectivePurpose == .review)
        await #expect(throws: RuntimeFailure.invalidScope) { try await host.workspaceState(.previousIntegration(groupID: UUID(), index: 0)) }
        await #expect(throws: RuntimeFailure.invalidScope) { try await host.workspaceState(.previousIntegration(groupID: group.id, index: -1)) }
        #expect(await engine.shutdown())
    }

    @Test func wireLaneRoutingAndConfirmationSurviveRestartAndApplyIsNeverReplayed() async throws {
        let f = try await ParallelEngineFixture(); defer { f.runtime.remove() }
        let repositoryID = UUID()
        let engine = try await f.open()
        let host = RuntimeOperationsHost(parallel: engine, repositories: [repositoryID: f.repo])
        func command(_ host: RuntimeOperationsHost, _ mutation: RuntimeParallelMutation) async throws -> RuntimeCommand {
            let snapshot = try await host.snapshot(); let health = try await host.health()
            return .init(kind: .parallelOperation, storageID: snapshot.storageID, serviceEpoch: health.serviceEpoch,
                workspaceID: snapshot.workspaceID, expectedRevision: snapshot.revision, parallelMutation: mutation)
        }
        let created = try await host.execute(command(host, .create(repositoryID: repositoryID, codexGoal: "A", claudeGoal: "B")))
        let groupID = try #require(created.groupID)
        let group = try #require(try await engine.groups().first)
        do {
            for (lane, path, provider) in [(RuntimeLane.codex, group.codexPath, RuntimeAgentProvider.codex), (.claude, group.claudePath, .claude)] {
                try await f.runtime.grant([URL(fileURLWithPath: path).appendingPathComponent("fixture.sh")]) {
                    let snapshot = try await host.snapshot(); let health = try await host.health()
                    let start = RuntimeCommand(kind: .startTask, storageID: snapshot.storageID, serviceEpoch: health.serviceEpoch,
                        workspaceID: snapshot.workspaceID, expectedRevision: snapshot.revision,
                        workspaceRoute: .lane(groupID: groupID, lane: lane),
                        workspaceMutation: .start(repositoryID: repositoryID, goal: "synthetic", provider: provider, excluding: []))
                    let receipt = try await host.execute(start)
                    let child = try await engine.lane(groupID: groupID, lane: lane == .codex ? .codex : .claude)
                    _ = try await f.finished(child)
                    _ = try await host.execute(command(host, .confirm(groupID: groupID, lane: lane, taskID: try #require(receipt.taskID), runID: receipt.runID)))
                }
            }
        } catch { _ = await engine.shutdown(); throw error }
        #expect(await engine.shutdown())
        let reopened = try await f.open()
        let next = RuntimeOperationsHost(parallel: reopened, repositories: [repositoryID: f.repo])
        let integrate = try await command(next, .integrate(groupID: groupID))
        // Git succeeds; receipt settlement fails. The durable intent prevents any replay.
        try f.sql("CREATE TRIGGER reject_settle BEFORE UPDATE ON operation_receipts WHEN json_extract(CAST(NEW.payload AS TEXT),'$.delivery')='observed' BEGIN SELECT RAISE(ABORT,'synthetic'); END")
        await #expect(throws: RuntimeFailure.storageBlocked) { try await next.execute(integrate) }
        let failed = try await f.settled(next, commandID: integrate.commandID)
        #expect(failed.delivery == .unknown && failed.failure == .storageBlocked)
        let integrated = try #require(try await reopened.groups().first)
        #expect(integrated.state == .needsReview)
        let uncertain = try await next.execute(integrate)
        #expect(uncertain.delivery == .unknown)
        #expect(try await reopened.groups().first?.integrationPath == integrated.integrationPath)
        #expect(try String(contentsOfFile: try #require(integrated.integrationPath) + "/codex.txt", encoding: .utf8) == "a")
        #expect(await reopened.shutdown())
    }

    @Test func wireParallelCreationPersistsIntentAndDuplicateDoesNotCreateWorktreesAgain() async throws {
        let f = try await ParallelEngineFixture(); defer { f.runtime.remove() }
        let engine = try await f.open()
        let repositoryID = UUID()
        let host = RuntimeOperationsHost(parallel: engine, repositories: [repositoryID: f.repo])
        let before = try await host.snapshot()
        let epoch = await engine.host.serviceEpoch
        let command = RuntimeCommand(kind: .parallelOperation, storageID: before.storageID, serviceEpoch: epoch,
            workspaceID: before.workspaceID, expectedRevision: before.revision,
            parallelMutation: .create(repositoryID: repositoryID, codexGoal: "A", claudeGoal: "B"))
        do {
            let listener = RuntimeXPCListener(host: host, policy: .init(expectedUID: getuid(), signatureCheck: { _ in true }))
            defer { listener.invalidate() }
            let client = RuntimeXPCClient(endpoint: listener.endpoint); defer { client.invalidate() }
            _ = try await client.handshake(protocolMajor: RuntimeLimits.protocolMajor)
            let accepted = try await client.execute(command)
            #expect(accepted.delivery == .dispatching)
            let receipt = try await f.settled(client, commandID: command.commandID)
            #expect(receipt.delivery == .observed)
            let groupID = try await engine.groups().first?.id
            #expect(receipt.groupID == groupID)
            #expect(try await client.execute(command) == receipt)
            #expect(try await engine.groups().count == 1)
            #expect(await engine.shutdown())
            let reopened = try await f.open()
            let next = RuntimeOperationsHost(parallel: reopened, repositories: [repositoryID: f.repo])
            #expect(try await next.execute(command) == receipt)
            #expect(try await reopened.groups().count == 1)
            #expect(await reopened.shutdown())
        } catch { _ = await engine.shutdown(); throw error }
    }

    @Test func purgedLaneCannotUseCachedConfirmationOrFrozenResponse() async throws {
        let f = try await ParallelEngineFixture(); defer { f.runtime.remove() }
        let engine = try await f.open()
        let group = try await engine.create(repository: f.repo, codexGoal: "A", claudeGoal: "B")
        let a = try await engine.lane(groupID: group.id, lane: .codex)
        let b = try await engine.lane(groupID: group.id, lane: .claude)
        let scripts = [group.codexPath, group.claudePath].map { URL(fileURLWithPath: $0).appendingPathComponent("fixture.sh") }
        try await f.runtime.grant(scripts) {
            _ = try await a.start(workspace: group.codexPath, goal: "A", provider: .codex)
            _ = try await b.start(workspace: group.claudePath, goal: "B", provider: .claude)
            let first = try await f.finished(a); let second = try await f.finished(b)
            let run = first.tasks[0].runs[0]
            try await engine.confirm(groupID: group.id, lane: .codex, taskID: first.tasks[0].id, runID: run.id)
            try await engine.confirm(groupID: group.id, lane: .claude, taskID: second.tasks[0].id, runID: second.tasks[0].runs[0].id)
            _ = try await a.purgeOutput(runID: run.id)
            await #expect(throws: RuntimeFailure.invalidScope) { try await engine.integrate(groupID: group.id) }
            #expect(try await engine.groups().first?.snapshots.isEmpty == true)
            #expect(try await a.state().tasks[0].runs[0].output.isEmpty == true)
        }
        #expect(await engine.shutdown())
    }

    @Test func lanesShareOneJournalAndIntegrationUsesFrozenPatchesAcrossRestart() async throws {
        let f = try await ParallelEngineFixture(); defer { f.runtime.remove() }
        let engine = try await f.open()
        let group = try await engine.create(repository: f.repo, codexGoal: "A", claudeGoal: "B")
        #expect(try FileManager.default.attributesOfItem(atPath: group.codexPath)[.posixPermissions] as? Int == 0o700)
        #expect(!FileManager.default.fileExists(atPath: f.legacy.appendingPathComponent("parallel-worktrees.json").path))
        let a = try await engine.lane(groupID: group.id, lane: .codex)
        let b = try await engine.lane(groupID: group.id, lane: .claude)
        let scripts = [group.codexPath, group.claudePath].map { URL(fileURLWithPath: $0).appendingPathComponent("fixture.sh") }
        try await f.runtime.grant(scripts) {
            async let first = a.start(workspace: group.codexPath, goal: "A", provider: .codex)
            async let second = b.start(workspace: group.claudePath, goal: "B", provider: .claude)
            let ids = try await [first, second]
            for _ in 0..<200 {
                if try await engine.host.snapshot().runs.filter({ $0.state == .running }).count == 2 { break }
                try await Task.sleep(for: .milliseconds(2))
            }
            let running = try await engine.host.snapshot().runs.filter { $0.state == .running }
            #expect(running.count == 2 && Set(running.compactMap { $0.process?.pid }).count == 2)
            await #expect(throws: RuntimeFailure.workspaceBusy) { try await engine.exportLegacy(to: f.runtime.root.appendingPathComponent("blocked-archive")) }
            let sa = try await f.finished(a); let sb = try await f.finished(b)
            #expect(sa.tasks.count == 1 && sb.tasks.count == 1)
            #expect(sa.snapshot.runs.count == 1 && sb.snapshot.runs.count == 1)
            #expect(sa.snapshot.storageID == sb.snapshot.storageID)
            #expect(sa.tasks[0].runs[0].state == .needsReview)
            #expect(sb.tasks[0].runs[0].state == .needsReview)
            #expect(try await engine.host.snapshot().runs.count == 2)
            try await engine.confirm(groupID: group.id, lane: .codex, taskID: sa.tasks[0].id, runID: ids[0])
            try await engine.confirm(groupID: group.id, lane: .claude, taskID: sb.tasks[0].id, runID: ids[1])
            let merged = try await engine.integrate(groupID: group.id)
            #expect(merged.state == .needsReview && merged.snapshots.count == 2)
            let old = try #require(merged.integrationPath)
            #expect(try String(contentsOfFile: old + "/codex.txt", encoding: .utf8) == "a")
            #expect(try String(contentsOfFile: old + "/claude.txt", encoding: .utf8) == "b")
            let review = try await engine.lane(groupID: group.id, lane: .integration)
            try await f.runtime.grant([URL(fileURLWithPath: old).appendingPathComponent("fixture.sh")]) {
                _ = try await review.start(workspace: old, goal: "review", provider: .codex, purpose: .review)
                _ = try await f.finished(review)
            }
            var interrupted = merged; interrupted.state = .integrating
            try await engine.host.saveParallelGroups([interrupted])
            #expect(await engine.shutdown())
            let reopened = try await f.open()
            #expect(try await reopened.groups().first?.state == .attention)
            let loaded = try await reopened.load()
            #expect(loaded.first?.state == .attention)
            #expect(try String(contentsOfFile: old + "/codex.txt", encoding: .utf8) == "a")
            // Altering a lane after freezing does not alter the recovery patch.
            try Data("late".utf8).write(to: URL(fileURLWithPath: group.codexPath + "/codex.txt"))
            let restored = try await reopened.rebuild(groupID: group.id)
            let fresh = try #require(restored.integrationPath)
            #expect(fresh != old && restored.previousIntegrationPaths == [old])
            #expect(try String(contentsOfFile: fresh + "/codex.txt", encoding: .utf8) == "a")
            #expect(try await reopened.previousReviews(groupID: group.id, path: old).count == 1)
            #expect(try await reopened.host.snapshot().runs.count == 3)
            let archive = f.runtime.root.appendingPathComponent("archive")
            try await reopened.exportLegacy(to: archive)
            #expect(!FileManager.default.fileExists(atPath: archive.appendingPathComponent("export-incomplete").path))
            #expect(try ParallelWorktreeManager.decodeManifest(Data(contentsOf: archive.appendingPathComponent("parallel-worktrees.json"))).count == 1)
            let reviewStore = archive.appendingPathComponent("sessions/\(group.id.uuidString.lowercased())/reviews/" + URL(fileURLWithPath: old).lastPathComponent)
            #expect(try await AgentTaskStore(directory: reviewStore).load().count == 1)
            #expect(try await AgentTaskStore(directory: reviewStore).load().flatMap(\.runs).allSatisfy { $0.output.isEmpty })
            #expect(await reopened.shutdown())
        }
    }

    @Test func allLegacyStoresImportAtomicallyAndSourcesRemainLockedAndUnchanged() async throws {
        let f = try await ParallelEngineFixture(); defer { f.runtime.remove() }
        let legacy = ParallelWorktreeManager(directory: f.legacy, lockDirectory: f.locks)
        let group = try await legacy.create(repository: f.repo, codexGoal: "A", claudeGoal: "B")
        let session = f.legacy.appendingPathComponent("sessions/" + group.id.uuidString.lowercased())
        for (name, path, provider) in [("codex", group.codexPath, AgentProvider.codex), ("claude", group.claudePath, AgentProvider.claude)] {
            var task = AgentTask(workspace: path, goal: name, provider: provider); task.runs[0].state = .needsReview
            try await AgentTaskStore(directory: session.appendingPathComponent(name)).save([task])
        }
        let source = try RuntimeParallelSource(directory: f.legacy)
        let journal = try RuntimeJournal(directory: f.store)
        try f.sql("CREATE TRIGGER reject_import BEFORE INSERT ON parallel_manifest BEGIN SELECT RAISE(ABORT,'disk'); END")
        #expect(throws: (any Error).self) { try journal.importParallel(source) }
        #expect(try journal.workspaceTasks().isEmpty)
        #expect(try journal.parallelImport() == nil)
        try f.sql("DROP TRIGGER reject_import")
        try journal.importParallel(source); journal.close() // commit before owner marker
        let engine = try await f.open()
        #expect(try await engine.host.workspaceTasks().count == 2)
        #expect(FileManager.default.fileExists(atPath: f.store.appendingPathComponent("parallel-owner.json").path))
        for path in source.storagePaths {
            #expect(throws: (any Error).self) { try WorkspaceLease(directory: URL(fileURLWithPath: path), lockDirectory: f.locks) }
        }
        #expect(try RuntimeParallelSource(directory: f.legacy).manifest == source.manifest)
        #expect(await engine.shutdown())
    }

    @Test func manifestEventAndRevisionRollbackTogetherOnStorageFailure() async throws {
        let f = try await ParallelEngineFixture(); defer { f.runtime.remove() }
        let engine = try await f.open()
        let before = try await engine.host.snapshot().revision
        try f.sql("CREATE TRIGGER reject_stage BEFORE INSERT ON parallel_events BEGIN SELECT RAISE(ABORT,'disk'); END")
        await #expect(throws: (any Error).self) { try await engine.create(repository: f.repo, codexGoal: "A", claudeGoal: "B") }
        #expect(try await engine.groups().isEmpty)
        #expect(try await engine.host.snapshot().revision == before)
        #expect(!FileManager.default.fileExists(atPath: f.legacy.appendingPathComponent("worktrees").path))
        #expect(await engine.shutdown())
    }

    @Test func changedLegacyLaneAndUnknownStoreBlockMutationsWithoutNewRuns() async throws {
        let f = try await ParallelEngineFixture(); defer { f.runtime.remove() }
        let legacy = ParallelWorktreeManager(directory: f.legacy, lockDirectory: f.locks)
        let group = try await legacy.create(repository: f.repo, codexGoal: "A", claudeGoal: "B")
        let engine = try await f.open()
        let lane = try await engine.lane(groupID: group.id, lane: .codex)
        let storage = f.legacy.appendingPathComponent("sessions/\(group.id.uuidString.lowercased())/codex")
        try FileManager.default.createDirectory(at: storage, withIntermediateDirectories: true)
        try Data("[]".utf8).write(to: storage.appendingPathComponent("tasks.json"))
        await #expect(throws: (any Error).self) { try await lane.start(workspace: group.codexPath, goal: "blocked", provider: .codex) }
        #expect(try await engine.host.snapshot().runs.isEmpty)
        #expect(await engine.shutdown())
        let other = try await ParallelEngineFixture(); defer { other.runtime.remove() }
        let orphan = other.legacy.appendingPathComponent("sessions/orphan/codex")
        try await AgentTaskStore(directory: orphan).save([])
        await #expect(throws: (any Error).self) { try await other.open() }
    }
    @Test func liveLegacyPIDAndOrphanMarkerDoNotActivateImport() async throws {
        let f = try await ParallelEngineFixture(); defer { f.runtime.remove() }
        let manager = ParallelWorktreeManager(directory: f.legacy, lockDirectory: f.locks)
        let group = try await manager.create(repository: f.repo, codexGoal: "A", claudeGoal: "B")
        var task = AgentTask(workspace: group.codexPath, goal: "live old run", provider: .codex)
        task.runs[0].processID = getpid(); task.runs[0].processIdentity = ProcessIdentity.capture(getpid())
        let store = f.legacy.appendingPathComponent("sessions/\(group.id.uuidString.lowercased())/codex")
        try await AgentTaskStore(directory: store).save([task])
        let original = try Data(contentsOf: store.appendingPathComponent("tasks.json"))
        await #expect(throws: (any Error).self) { try await f.open() }
        #expect(!FileManager.default.fileExists(atPath: f.store.appendingPathComponent("runtime.sqlite").path))
        #expect(try Data(contentsOf: store.appendingPathComponent("tasks.json")) == original)
        let other = try await ParallelEngineFixture(); defer { other.runtime.remove() }
        let source = try RuntimeParallelSource(directory: other.legacy)
        try RuntimeLegacySource.reconcileMarker(directory: other.store, manifest: source.manifest, name: "parallel-owner.json")
        await #expect(throws: RuntimeFailure.storageBlocked) { try await other.open() }
    }

    @Test func sourceChangeDuringParallelPreparationBlocksGO() async throws {
        let f = try await ParallelEngineFixture(); defer { f.runtime.remove() }
        let gate = ParallelPreparationGate()
        let engine = try await f.open(gate: gate)
        let group = try await engine.create(repository: f.repo, codexGoal: "A", claudeGoal: "B")
        let lane = try await engine.lane(groupID: group.id, lane: .codex)
        try await f.runtime.grant([URL(fileURLWithPath: group.codexPath).appendingPathComponent("fixture.sh")]) {
            _ = try await lane.start(workspace: group.codexPath, goal: "prepare", provider: .codex)
            try await gate.ready()
            try ParallelWorktreeManager.encodeManifest([]).write(to: f.legacy.appendingPathComponent("parallel-worktrees.json"))
            await gate.release()
            let state = try await f.finished(lane)
            #expect(state.snapshot.runs.first?.state == .failed)
            #expect(!FileManager.default.fileExists(atPath: group.codexPath + "/codex.txt"))
            let run = try #require(state.snapshot.runs.first)
            #expect(try await engine.host.queryReceipt(run.commandID).delivery == .notDispatched)
            #expect(await engine.shutdown())
        }
    }

    @Test func binarySnapshotLargerThanWirePayloadRemainsReadable() async throws {
        let f = try await ParallelEngineFixture(); defer { f.runtime.remove() }
        try Data(repeating: 0, count: 1_100_000).write(to: f.repo.appendingPathComponent("binary.bin"))
        for args in [["add", "binary.bin"], ["-c", "core.hooksPath=/dev/null", "-c", "user.name=Fixture", "-c", "user.email=fixture@example.invalid", "commit", "-qm", "binary baseline"]] {
            let result = try await BoundedCommand.run(executable: URL(fileURLWithPath: "/usr/bin/git"), arguments: args, directory: f.repo)
            #expect(result.exitCode == 0)
        }
        let manager = ParallelWorktreeManager(directory: f.legacy, lockDirectory: f.locks)
        let group = try await manager.create(repository: f.repo, codexGoal: "A", claudeGoal: "B")
        var seed: UInt64 = 7
        let bytes = Data((0..<1_100_000).map { _ -> UInt8 in
            seed = seed &* 6364136223846793005 &+ 1; return UInt8(truncatingIfNeeded: seed >> 32)
        })
        try bytes.write(to: URL(fileURLWithPath: group.codexPath + "/binary.bin"))
        var sources: [ParallelWorktreeSource] = []
        for provider in AgentProvider.allCases {
            let path = provider == .codex ? group.codexPath : group.claudePath
            let current = try await WorkspaceReview.capture(directory: URL(fileURLWithPath: path))
            sources.append(.init(taskID: UUID(), runID: UUID(), provider: provider, response: "evidence", expectedFingerprint: current.fingerprint))
        }
        let merged = try await manager.integrate(groupID: group.id, sources: sources)
        #expect(merged.snapshots.contains { $0.patch.count > RuntimeLimits.maxPayload })
        let engine = try await f.open()
        #expect(try await engine.groups().first?.snapshots.map(\.patchHash) == merged.snapshots.map(\.patchHash))
        #expect(await engine.shutdown())
    }

    @Test func stopOneLaneLeavesSiblingAliveAndQuitCollectsBoth() async throws {
        let f = try await ParallelEngineFixture(delay: "30"); defer { f.runtime.remove() }
        let engine = try await f.open()
        let group = try await engine.create(repository: f.repo, codexGoal: "A", claudeGoal: "B")
        let a = try await engine.lane(groupID: group.id, lane: .codex)
        let b = try await engine.lane(groupID: group.id, lane: .claude)
        let scripts = [group.codexPath, group.claudePath].map { URL(fileURLWithPath: $0).appendingPathComponent("fixture.sh") }
        try await f.runtime.grant(scripts) {
            _ = try await a.start(workspace: group.codexPath, goal: "A", provider: .codex)
            let second = try await b.start(workspace: group.claudePath, goal: "B", provider: .claude)
            for _ in 0..<200 {
                if try await engine.host.snapshot().runs.filter({ $0.state == .running }).count == 2 { break }
                try await Task.sleep(for: .milliseconds(5))
            }
            let sibling = try #require(try await b.state().snapshot.runs.first?.process)
            try await a.stop()
            #expect(try await f.finished(a).tasks.first?.runs.first?.state == .interrupted)
            #expect(try await b.state().activeRunID == second)
            #expect(kill(sibling.pid, 0) == 0)
            #expect(await engine.shutdown())
            #expect(kill(-sibling.pgid, 0) == -1)
        }
    }

    @Test func failureAfterGitApplyRequiresFreshAttemptWithoutReapplyingOldPatch() async throws {
        let f = try await ParallelEngineFixture(); defer { f.runtime.remove() }
        let engine = try await f.open()
        let group = try await engine.create(repository: f.repo, codexGoal: "A", claudeGoal: "B")
        for (lane, path, provider) in [(RuntimeParallelLane.codex, group.codexPath, AgentProvider.codex), (.claude, group.claudePath, .claude)] {
            let child = try await engine.lane(groupID: group.id, lane: lane)
            try await f.runtime.grant([URL(fileURLWithPath: path).appendingPathComponent("fixture.sh")]) {
                let id = try await child.start(workspace: path, goal: "run", provider: provider)
                let state = try await f.finished(child)
                try await engine.confirm(groupID: group.id, lane: lane, taskID: state.tasks[0].id, runID: id)
            }
        }
        // Persist the apply intent, then fail the cursor advance after Git has applied patch 0.
        try f.sql("CREATE TRIGGER fail_after_apply BEFORE UPDATE ON parallel_manifest WHEN json_extract(CAST(NEW.payload AS TEXT),'$[0].state')='integrating' AND json_extract(CAST(NEW.payload AS TEXT),'$[0].nextSnapshotIndex')=1 BEGIN SELECT RAISE(ABORT,'after apply'); END")
        await #expect(throws: (any Error).self) { try await engine.integrate(groupID: group.id) }
        let interrupted = try #require(try await engine.groups().first)
        #expect(interrupted.state == .integrating)
        let old = try #require(interrupted.integrationPath)
        #expect(try String(contentsOfFile: old + "/codex.txt", encoding: .utf8) == "a")
        #expect(!FileManager.default.fileExists(atPath: old + "/claude.txt"))
        #expect(await engine.shutdown())
        try f.sql("DROP TRIGGER fail_after_apply")
        let reopened = try await f.open()
        #expect(try await reopened.load().first?.state == .attention)
        #expect(!FileManager.default.fileExists(atPath: old + "/claude.txt"))
        let recovered = try await reopened.rebuild(groupID: group.id)
        let fresh = try #require(recovered.integrationPath)
        #expect(fresh != old && recovered.previousIntegrationPaths.contains(old))
        #expect(try String(contentsOfFile: fresh + "/claude.txt", encoding: .utf8) == "b")
        #expect(try String(contentsOfFile: old + "/codex.txt", encoding: .utf8) == "a")
        #expect(await reopened.shutdown())
    }

}

private struct ParallelEngineFixture {
    let runtime: RuntimeFixture
    let repo: URL
    let legacy: URL
    let store: URL
    let locks: URL
    init(delay: String = ".15") async throws {
        runtime = try RuntimeFixture(); repo = runtime.root.appendingPathComponent("repo")
        legacy = runtime.root.appendingPathComponent("legacy"); store = runtime.root.appendingPathComponent("store"); locks = runtime.root.appendingPathComponent("shared-locks")
        for directory in [repo, legacy, store] { try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700]) }
        try Data("#!/bin/sh\ncase \"$PWD\" in */codex) printf a > codex.txt;; */claude) printf b > claude.txt;; esac\n/bin/sleep \(delay)\nprintf 'synthetic response\\n'\n".utf8).write(to: repo.appendingPathComponent("fixture.sh"))
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: repo.appendingPathComponent("fixture.sh").path)
        for args in [["init", "-q"], ["add", "."], ["-c", "core.hooksPath=/dev/null", "-c", "user.name=Fixture", "-c", "user.email=fixture@example.invalid", "commit", "-qm", "base"]] {
            let result = try await BoundedCommand.run(executable: URL(fileURLWithPath: "/usr/bin/git"), arguments: args, directory: repo)
            guard result.exitCode == 0 else { throw AgentRuntimeError.message(result.stderr) }
        }
    }
    func open(gate: ParallelPreparationGate? = nil) async throws -> RuntimeParallelEngine {
        let launcher = runtime.launcher
        return try await RuntimeParallelEngine(syntheticRoot: runtime.root, syntheticDirectory: store, legacyDirectory: legacy, lockDirectory: locks) { _, path, _, _ in
            let directory = URL(fileURLWithPath: path)
            let execution = SyntheticRuntimeExecution(launcher: launcher, executable: directory.appendingPathComponent("fixture.sh"), directory: directory)
            return ParallelDelayedExecution(execution: execution, gate: gate)
        }
    }
    func finished(_ engine: RuntimeWorkspaceEngine) async throws -> RuntimeWorkspaceState {
        for _ in 0..<500 {
            let state = try await engine.state()
            if let error = state.error { throw AgentRuntimeError.message(error) }
            if state.activeRunID == nil && !state.busy { return state }
            try await Task.sleep(for: .milliseconds(10))
        }; throw RuntimeFailure.notReady
    }
    func settled(_ host: any RuntimeHost, commandID: UUID) async throws -> RuntimeReceipt {
        for _ in 0..<500 {
            let receipt = try await host.queryReceipt(commandID)
            if receipt.delivery != .dispatching { return receipt }
            try await Task.sleep(for: .milliseconds(10))
        }; throw RuntimeFailure.notReady
    }
    func sql(_ sql: String) throws {
        var db: OpaquePointer?; guard sqlite3_open(store.appendingPathComponent("runtime.sqlite").path, &db) == SQLITE_OK else { throw RuntimeFailure.storageBlocked }
        defer { sqlite3_close(db) }
        guard sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK else { throw RuntimeFailure.storageBlocked }
    }
}

/// A real Git config include blocks until the test closes its FIFO writer.
/// There is no timer that can release the operation before the assertions run.
private final class ParallelGitReadGate {
    private let config: URL
    private let original: Data
    private let fifo: URL
    private var writer: Int32 = -1
    private var released = false
    init(repository: URL) throws {
        config = repository.appendingPathComponent(".git/config")
        original = try Data(contentsOf: config)
        fifo = repository.deletingLastPathComponent().appendingPathComponent("git-read-gate-" + UUID().uuidString)
        guard mkfifo(fifo.path, 0o600) == 0 else { throw RuntimeFailure.notReady }
        let path = fifo.path.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        var value = original; value.append(Data("\n[include]\n\tpath = \"\(path)\"\n".utf8))
        try value.write(to: config, options: .atomic)
    }
    func waitUntilHeld() async throws {
        for _ in 0..<500 {
            writer = open(fifo.path, O_WRONLY | O_NONBLOCK | O_CLOEXEC)
            if writer >= 0 { return }
            guard errno == ENXIO else { throw RuntimeFailure.notReady }
            try await Task.sleep(for: .milliseconds(10))
        }; throw RuntimeFailure.notReady
    }
    func release() throws {
        guard !released else { return }
        try original.write(to: config, options: .atomic)
        if writer < 0 { writer = open(fifo.path, O_WRONLY | O_NONBLOCK | O_CLOEXEC) }
        if writer >= 0 {
            guard close(writer) == 0 else { throw RuntimeFailure.notReady }
            writer = -1
        }
        guard unlink(fifo.path) == 0 else { throw RuntimeFailure.notReady }
        released = true
    }
    deinit { try? release() }
}

private struct ParallelDelayedExecution: RuntimeExecution {
    let execution: SyntheticRuntimeExecution
    let gate: ParallelPreparationGate?
    func prepare(runID: UUID, generation: UUID) async throws -> any PreparedRuntimeExecution {
        let process = try await execution.prepare(runID: runID, generation: generation)
        if let gate { await gate.hold() }; return process
    }
}
private actor ParallelPreparationGate {
    var continuation: CheckedContinuation<Void, Never>?
    func hold() async { await withCheckedContinuation { continuation = $0 } }
    func ready() async throws {
        for _ in 0..<500 {
            if continuation != nil { return }
            try await Task.sleep(for: .milliseconds(5))
        }; throw RuntimeFailure.notReady
    }
    func release() { continuation?.resume(); continuation = nil }
}
