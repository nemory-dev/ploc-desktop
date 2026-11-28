import Darwin
import Foundation
import Testing
import PlocCore
@testable import PlocRuntime

@Suite(.serialized) struct ComparisonProviderTests {
    @Test func sessionAndTurnBindingsUseExactUTF8Bytes() throws {
        var codex = ComparisonCodexProtocol()
        try codex.consume(event("thread/started", ["thread_id": "e\u{301}"]))
        #expect(throws: ComparisonExecutionError.self) {
            try codex.consume(event("turn/started", ["thread_id": "é", "turn_id": "t"]))
        }
        var parser = ComparisonClaudeProtocol()
        try parser.consume(claudeEvent("system", ["subtype": "init", "session_id": "e\u{301}", "tools": [], "mcp_servers": []]))
        #expect(throws: ComparisonExecutionError.self) {
            try parser.consume(claudeEvent("assistant", ["session_id": "é", "message_id": "m", "text": "foreign"]))
        }
    }

    @Test func duplicateTransportKeysAndEscapedAliasesAreRejectedBeforeParsing() throws {
        for raw in [
            #"{"method":"tool/call","method":"thread/started","params":{"thread_id":"s"}}"#,
            #"{"method":"thread/started","params":{"thread_id":"foreign","thread_\u0069d":"s"}}"#
        ] {
            var parser = ComparisonCodexProtocol()
            #expect(throws: ComparisonExecutionError.self) { try parser.consume(Data(raw.utf8)) }
            #expect(!parser.completion(exitCode: 0).protocolComplete)
        }
    }

    @Test func unexpectedFieldsCannotHideToolItemsOrArbitraryAccountMetadata() throws {
        var codex = ComparisonCodexProtocol()
        try codex.consume(event("thread/started", ["thread_id": "s"]))
        try codex.consume(event("turn/started", ["thread_id": "s", "turn_id": "t"]))
        #expect(throws: ComparisonExecutionError.self) {
            try codex.consume(event("item/completed", ["thread_id": "s", "turn_id": "t", "item_id": "a", "text": "hidden", "tool": "Read"]))
        }
        var claude = ComparisonClaudeProtocol()
        try claude.consume(claudeEvent("system", ["subtype": "init", "session_id": "c", "tools": [], "mcp_servers": []]))
        #expect(throws: ComparisonExecutionError.self) {
            try claude.consume(claudeEvent("assistant", ["session_id": "c", "message_id": "m", "text": "hidden", "tool_use": ["name": "Read"]]))
        }
    }

    @Test func malformedUsageAndForeignClaudeResultAreNotSilentlyAccepted() throws {
        for usage: [String: Any] in [["input_tokens": -1], ["input_tokens": true], ["input_tokens": "unknown"], ["output_tokens": 1.5]] {
            #expect(throws: ComparisonExecutionError.self) { try comparisonUsage(usage) }
        }
        var parser = ComparisonClaudeProtocol()
        try parser.consume(claudeEvent("system", ["subtype": "init", "session_id": "c", "tools": [], "mcp_servers": []]))
        try parser.consume(claudeEvent("assistant", ["session_id": "c", "message_id": "m", "text": "answer"]))
        #expect(throws: ComparisonExecutionError.self) {
            try parser.consume(claudeEvent("result", ["session_id": "other", "message_id": "m", "subtype": "success", "is_error": false, "result": "answer"]))
        }
        #expect(!parser.completion(exitCode: 0).protocolComplete)
    }

    @Test func installedProvidersRemainUnavailableWithoutDiscoveryOrPreparation() async throws {
        let f = try await ComparisonFixture(); defer { f.remove() }
        let engine = ComparisonEngine(store: f.store), prepared = try await f.files.prepare()
        #expect(try await !engine.preview(prepared: prepared).canStart)
        for slot in ComparisonSlot.allCases {
            #expect(throws: ComparisonExecutionError.self) { try ComparisonLaunchPolicy.installed(slot).validate(spec: .init(slot: slot)) }
        }
    }

    @Test func codexFinalResetAndExactTurnNeverConcatenateOldAssistantMessages() throws {
        var parser = ComparisonCodexProtocol()
        try parser.consume(event("thread/started", ["thread_id": "s1"]))
        try parser.consume(event("turn/started", ["thread_id": "s1", "turn_id": "t1"]))
        try parser.consume(event("item/agentMessage/delta", ["thread_id": "s1", "turn_id": "t1", "item_id": "a1", "delta": "discard me"]))
        try parser.consume(event("item/completed", ["thread_id": "s1", "turn_id": "t1", "item_id": "a2", "text": "final bytes"]))
        try parser.consume(event("turn/completed", ["thread_id": "s1", "turn_id": "t1", "model": "reported", "effort": "high", "usage": ["input_tokens": 11, "output_tokens": 7]]))
        let result = parser.completion(exitCode: 0)
        #expect(result.response == Data("final bytes".utf8) && result.protocolComplete)
        #expect(result.effectiveModel == "reported" && result.effectiveEffort == "high")
        #expect(result.evidence?.usage?.inputTokens == 11 && result.evidence?.sessionID == "s1")
        #expect(result.evidence?.events == [.session, .turn, .assistantDelta, .assistantFinal, .completed])
    }

    @Test func missingFinalOrCompletionIsNotAResponseEvenAtExitZero() throws {
        var parser = ComparisonCodexProtocol()
        try parser.consume(event("thread/started", ["thread_id": "s"]))
        try parser.consume(event("turn/started", ["thread_id": "s", "turn_id": "t"]))
        try parser.consume(event("item/agentMessage/delta", ["thread_id": "s", "turn_id": "t", "item_id": "a", "delta": "partial"]))
        #expect(parser.completion(exitCode: 0).response == nil)
        try parser.consume(event("item/completed", ["thread_id": "s", "turn_id": "t", "item_id": "a", "text": "final"]))
        #expect(!parser.completion(exitCode: 0).protocolComplete)
    }

    @Test func foreignTurnUnknownEventsAndToolsAreRejectedWithoutApprovalOrFollowup() throws {
        for method in ["item/commandExecution", "item/fileChange", "requestUserInput", "turn/followup", "new/event"] {
            var parser = ComparisonCodexProtocol()
            #expect(throws: ComparisonExecutionError.self) { try parser.consume(event(method, [:])) }
        }
        var parser = ComparisonCodexProtocol()
        try parser.consume(event("thread/started", ["thread_id": "s"]))
        try parser.consume(event("turn/started", ["thread_id": "s", "turn_id": "t"]))
        #expect(throws: ComparisonExecutionError.self) {
            try parser.consume(event("item/completed", ["thread_id": "foreign", "turn_id": "t", "item_id": "a", "text": "wrong"]))
        }
    }

    @Test func claudeResultMustNameTheFinalAssistantAndHaveASuccessBoundary() throws {
        var parser = ComparisonClaudeProtocol()
        try parser.consume(claudeEvent("system", ["subtype": "init", "session_id": "c", "tools": [], "mcp_servers": []]))
        try parser.consume(claudeEvent("assistant", ["session_id": "c", "message_id": "m1", "text": "earlier"]))
        try parser.consume(claudeEvent("assistant", ["session_id": "c", "message_id": "m2", "text": "exact final"]))
        #expect(!parser.completion(exitCode: 0).protocolComplete)
        try parser.consume(claudeEvent("result", ["session_id": "c", "message_id": "m2", "subtype": "success", "is_error": false, "result": "exact final"]))
        let result = parser.completion(exitCode: 0)
        #expect(result.response == Data("exact final".utf8) && result.protocolComplete)
        #expect(result.evidence?.usage == nil && result.effectiveModel == nil && result.effectiveEffort == nil)
    }

    @Test func claudeLimitErrorMismatchedResultAndToolsCannotBecomeUsable() throws {
        for subtype in ["error_max_turns", "error_during_execution", "error_max_budget_usd"] {
            var parser = ComparisonClaudeProtocol()
            try parser.consume(claudeEvent("system", ["subtype": "init", "session_id": "c", "tools": [], "mcp_servers": []]))
            try parser.consume(claudeEvent("result", ["session_id": "c", "subtype": subtype, "is_error": true]))
            #expect(!parser.completion(exitCode: 0).protocolComplete)
            #expect(parser.completion(exitCode: 0).failure != nil)
        }
        var parser = ComparisonClaudeProtocol()
        #expect(throws: ComparisonExecutionError.self) {
            try parser.consume(claudeEvent("system", ["subtype": "init", "session_id": "c", "tools": ["Read"], "mcp_servers": []]))
        }
    }

    @Test func syntheticProcessesReceiveIdenticalPromptButSeparateFixtureCwdsAndNoAmbientSecrets() async throws {
        let f = try await ComparisonFixture(), process = try RuntimeFixture()
        defer { f.remove(); process.remove() }
        let codex = try providerScript(process, slot: .codex), claude = try providerScript(process, slot: .claude)
        try await process.grant([codex.0, claude.0]) {
            let c = try ComparisonLaunchPolicy.synthetic(slot: .codex, executable: codex.0, launcher: process.launcher, directory: codex.1)
            let a = try ComparisonLaunchPolicy.synthetic(slot: .claude, executable: claude.0, launcher: process.launcher, directory: claude.1)
            let engine = ComparisonEngine(store: f.store, codex: ComparisonCodexExecution(policy: c),
                claude: ComparisonClaudeExecution(policy: a), now: f.clock.now)
            let prepared = try await f.files.prepare()
            let p = try await engine.preview(prepared: prepared)
            #expect(p.canStart)
            let id = UUID()
            let receipt = try await engine.start(commandID: id, expectedRevision: 0, previewID: p.id, inputID: p.inputID, planDigest: p.planDigest)
            try await comparisonWait {
                let record = try await engine.state(receipt.comparisonID).record
                return !record.codex.execution.isActive && !record.claude.execution.isActive
            }
            #expect(try await engine.state(receipt.comparisonID).availability == .comparable)
            for (slot, directory) in [(ComparisonSlot.codex, codex.1), (.claude, claude.1)] {
                let observed = try comparisonObject(Data(contentsOf: directory.appendingPathComponent("observed.json")))
                #expect(observed["prompt"] as? String == String(decoding: p.prompt, as: UTF8.self))
                #expect(observed["cwd"] as? String == directory.path)
                #expect(observed["initial_files"] as? [String] == ["provider.py"])
                let environment = try #require(observed["env"] as? [String: String])
                // Apple's /usr/bin/python3 shim may add toolchain paths; no ambient account/agent variables are allowed.
                #expect(Set(environment.keys).isSubset(of: ["CPATH", "LANG", "LIBRARY_PATH", "MANPATH", "PATH", "PLOC_TEST_EXECUTABLE", "PLOC_TEST_MODE", "PLOC_TEST_ROOT", "SDKROOT", "TERM", "__CF_USER_TEXT_ENCODING"]))
                #expect(["PATH", "PLOC_TEST_EXECUTABLE", "PLOC_TEST_MODE", "PLOC_TEST_ROOT"].allSatisfy { environment[$0] != nil })
                let argv = try #require(observed["argv"] as? [String])
                #expect(argv.contains("--tools") && argv.contains(""))
                #expect(!argv.contains(prepared.input.sourceRoot))
                let saved = try await engine.output(receipt.comparisonID, slot: slot)
                #expect(saved.evidence?.durationMilliseconds != nil && saved.claims != nil)
                #expect(saved.evidence?.usage?.inputTokens == 2)
                #expect(saved.evidence?.sessionID == slot.rawValue + "-new")
            }
            _ = try await engine.start(commandID: id, expectedRevision: 0, previewID: p.id, inputID: p.inputID, planDigest: p.planDigest)
            #expect(try f.store.comparisonIDs().count == 1)
            #expect(await engine.prepareToQuit())
        }
    }

    @Test func unsafeStaticEvidenceBlocksBothPromptsAndChangedExecutableCannotReuseEvidence() async throws {
        let f = try await ComparisonFixture(), process = try RuntimeFixture()
        defer { f.remove(); process.remove() }
        let codex = try providerScript(process, slot: .codex), claude = try providerScript(process, slot: .claude)
        try await process.grant([codex.0, claude.0]) {
            let good = try ComparisonLaunchPolicy.synthetic(slot: .codex, executable: codex.0, launcher: process.launcher, directory: codex.1)
            for index in 0..<7 {
                let bad = try ComparisonLaunchPolicy.synthetic(slot: .claude, executable: claude.0, launcher: process.launcher, directory: claude.1,
                    version: index == 0 ? "future" : "comparison-synthetic-v1", tools: index == 1 ? nil : [], mcpEnabled: index == 2,
                    hooksDisabled: index != 3, instructionsDisabled: index != 4, prePromptProven: index != 5, safeConfiguration: index != 6)
                let engine = ComparisonEngine(store: f.store, codex: ComparisonCodexExecution(policy: good),
                    claude: ComparisonClaudeExecution(policy: bad), now: f.clock.now)
                let prepared = try await f.files.prepare(), p = try await engine.preview(prepared: prepared)
                #expect(!p.canStart)
                let r = try await engine.start(commandID: UUID(), expectedRevision: 0, previewID: p.id, inputID: p.inputID, planDigest: p.planDigest)
                try await comparisonWait { try await engine.state(r.comparisonID).availability == .unavailable }
                #expect(!FileManager.default.fileExists(atPath: codex.1.appendingPathComponent("observed.json").path))
                #expect(!FileManager.default.fileExists(atPath: claude.1.appendingPathComponent("observed.json").path))
                #expect(await engine.prepareToQuit())
            }
            let changed = try Data(contentsOf: codex.0) + Data("\n# changed".utf8)
            try changed.write(to: codex.0)
            #expect(throws: (any Error).self) { try good.validate(spec: .init(slot: .codex)) }
        }
    }

    @Test(arguments: ["tool", "missing-result", "wrong-selection", "missing-selection", "partial", "foreign", "unknown", "auth", "limit", "nonzero"])
    func postPromptFailuresPreserveSiblingAndNeverRetry(_ scenario: String) async throws {
        let f = try await ComparisonFixture(), process = try RuntimeFixture()
        defer { f.remove(); process.remove() }
        let codex = try providerScript(process, slot: .codex, scenario: scenario), claude = try providerScript(process, slot: .claude)
        try await process.grant([codex.0, claude.0]) {
            let c = try ComparisonLaunchPolicy.synthetic(slot: .codex, executable: codex.0, launcher: process.launcher, directory: codex.1)
            let a = try ComparisonLaunchPolicy.synthetic(slot: .claude, executable: claude.0, launcher: process.launcher, directory: claude.1)
            let engine = ComparisonEngine(store: f.store, codex: ComparisonCodexExecution(policy: c), claude: ComparisonClaudeExecution(policy: a), now: f.clock.now)
            let prepared = try await f.files.prepare()
            let explicit = scenario.contains("selection")
            let p = try await engine.preview(prepared: prepared, codexSpec: .init(slot: .codex, model: explicit ? .explicit("requested") : .providerDefault))
            let r = try await engine.start(commandID: UUID(), expectedRevision: 0, previewID: p.id, inputID: p.inputID, planDigest: p.planDigest)
            try await comparisonWait {
                let record = try await engine.state(r.comparisonID).record
                return !record.codex.execution.isActive && !record.claude.execution.isActive
            }
            let state = try await engine.state(r.comparisonID)
            #expect(!state.record.codex.isUsable && state.record.claude.isUsable)
            #expect(state.record.codex.processResolved)
            if explicit { #expect(state.record.codex.failure == .selectionMismatch) }
            if scenario == "tool" { #expect(state.record.codex.failure == .toolForbidden) }
            if scenario == "missing-result" { #expect(state.record.codex.format == .responseUnconfirmed) }
            if scenario == "auth" { #expect(state.record.codex.failure == .auth) }
            if scenario == "limit" { #expect(state.record.codex.failure == .limit) }
            if scenario == "nonzero" { #expect(state.record.codex.failure == .nonzeroExit) }
            #expect(try f.store.comparisonIDs().count == 1)
            #expect(await engine.prepareToQuit())
        }
    }

    @Test(arguments: [ComparisonStoreFaultPoint.afterArtifactSync, .beforeControlRename, .afterControlRename, .beforeDirectorySync, .readback])
    func evidenceArtifactsAreHashBoundAndDiskRetryNeverReappends(_ point: ComparisonStoreFaultPoint) async throws {
        let fault = ComparisonStoreFault(), f = try await ComparisonFixture(fault: fault); defer { f.remove() }
        let prepared = try await f.files.prepare(), record = ComparisonRecord(plan: .init(input: prepared.input))
        _ = try f.store.create(record: record, prepared: prepared)
        let raw = try JSONSerialization.data(withJSONObject: ["schema_version": 1, "input_id": prepared.input.inputID,
            "outcome": "no_findings", "summary": "synthetic", "claims": [], "unknowns": []])
        _ = try f.store.finalizeArtifact(comparisonID: record.id, slot: .codex, attemptID: record.codex.id, generation: record.codex.generation, response: raw)
        let evidence = ComparisonProviderEvidence(sessionID: "s", turnID: "t", events: [.session, .completed], usage: .init(inputTokens: 3, outputTokens: 2), durationMilliseconds: 12)
        fault.arm(point)
        #expect(throws: (any Error).self) {
            try f.store.finalizeEvidence(comparisonID: record.id, slot: .codex, attemptID: record.codex.id, generation: record.codex.generation, evidence: evidence, deriveClaims: true)
        }
        try f.store.retryStorageOnly()
        let stored = try f.store.output(comparisonID: record.id, slot: .codex)
        #expect(stored.evidence?.usage?.outputTokens == 2 && stored.claims != nil)
        #expect(f.codex.prepareCount == 0 && f.claude.prepareCount == 0)
        let protocolURL = f.files.candidate(record.id, .codex).appendingPathComponent("protocol.jsonl")
        let bytes = try Data(contentsOf: protocolURL)
        #expect(!String(decoding: bytes, as: UTF8.self).contains("synthetic"))
        try Data("damaged".utf8).write(to: protocolURL)
        #expect(throws: (any Error).self) { try f.store.output(comparisonID: record.id, slot: .codex) }
    }
}

private func event(_ method: String, _ params: [String: Any]) throws -> Data {
    try JSONSerialization.data(withJSONObject: ["method": method, "params": params], options: [.sortedKeys])
}
private func claudeEvent(_ type: String, _ fields: [String: Any]) throws -> Data {
    try JSONSerialization.data(withJSONObject: fields.merging(["type": type]) { _, new in new }, options: [.sortedKeys])
}

private func providerScript(_ fixture: RuntimeFixture, slot: ComparisonSlot, scenario: String = "normal") throws -> (URL, URL) {
    let directory = fixture.root.appendingPathComponent(slot.rawValue)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
    let script = directory.appendingPathComponent("provider.py")
    let source = """
    #!/usr/bin/python3
    import os, sys, json
    initial = os.listdir('.')
    prompt = json.loads(sys.stdin.readline())['prompt']
    with open('observed.json', 'w') as out:
        json.dump(dict(argv=sys.argv[1:], env=dict(os.environ), cwd=os.getcwd(), prompt=prompt, initial_files=initial), out)
    body = json.loads(prompt)
    response = json.dumps(dict(schema_version=1, input_id=body['inputID'], outcome='no_findings', summary='synthetic', claims=[], unknowns=[]), separators=(',', ':'))
    slot = '\(slot.rawValue)'
    scenario = '\(scenario)'
    def emit(value):
        print(json.dumps(value), flush=True)
    if slot == 'codex':
        emit(dict(method='thread/started', params=dict(thread_id='codex-new')))
        emit(dict(method='turn/started', params=dict(thread_id='codex-new', turn_id='turn-new')))
        if scenario == 'partial':
            sys.stdout.write('{partial'); sys.stdout.flush(); sys.exit(0)
        if scenario == 'tool':
            emit(dict(method='item/commandExecution', params={}))
        if scenario == 'unknown':
            emit(dict(method='unknown/event', params={}))
        if scenario in ['auth', 'limit']:
            emit(dict(method='error', params=dict(code='authentication_required' if scenario == 'auth' else 'usage_limit')))
        if scenario == 'foreign':
            emit(dict(method='item/completed', params=dict(thread_id='another', turn_id='turn-new', item_id='a', text=response)))
        emit(dict(method='item/completed', params=dict(thread_id='codex-new', turn_id='turn-new', item_id='a', text=response)))
        if scenario != 'missing-result':
            fields = dict(thread_id='codex-new', turn_id='turn-new', usage=dict(input_tokens=2, output_tokens=3))
            if scenario == 'wrong-selection':
                fields['model'] = 'another'
            emit(dict(method='turn/completed', params=fields))
        if scenario == 'nonzero':
            sys.exit(3)
    else:
        emit(dict(type='system', subtype='init', session_id='claude-new', tools=[], mcp_servers=[]))
        emit(dict(type='assistant', session_id='claude-new', message_id='m', text=response))
        emit(dict(type='result', session_id='claude-new', message_id='m', subtype='success', is_error=False, result=response, usage=dict(input_tokens=2, output_tokens=3)))
    """
    try Data(source.utf8).write(to: script)
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: script.path)
    return (script, directory)
}
