import Foundation
import PlocCore
import PlocRuntimeProtocol

/// One actor owns RPC parsing, connection/turn, approval tokens, queued bytes and
/// the exclusive stdio handle. No UI callbacks or actor hop between check and write.
actor CodexProvider: RuntimeApprovalWriter {
    private struct Frame {
        let bytes: Data
        var offset = 0
        var approval: RuntimeApproval?
        var answer: RuntimeApprovalAnswer?
        var continuation: CheckedContinuation<RuntimeReceipt.Delivery, Never>?
        var modelRequest: WorkflowModelRequest?
    }
    private let process: OwnedProcess
    private let context: RuntimeExecutionContext
    private let directory: URL
    private let existingSession: String?
    private let reviewing: Bool
    private let requestTimeout: TimeInterval
    private let approvalTimeout: TimeInterval
    private let usage: WorkflowUsageCollector?
    private let modelRequest: WorkflowModelRequest?
    private let connectionGeneration = UUID()
    private var registry = CodexApprovalRegistry(now: { DispatchTime.now().uptimeNanoseconds })
    private var outgoing: [Frame] = []
    private var pending: [Int: CheckedContinuation<Data, Error>] = [:]
    private var timers: [Int: Task<Void, Never>] = [:]
    private var reader: Task<Void, Never>?
    private var sequence = 0
    private var framer = JSONLineFramer()
    private var sessionID: String?
    private var turnID: String?
    private var starting = false
    private var startConfirmed = false
    private var earlyRequests: [Data] = []
    private var stopping = false
    private var closed = false
    private var stopped = false
    private var failure: (any Error)?
    private var completion: CheckedContinuation<Bool, Error>?
    private var outcome: Bool?
    private var failedTurn = false
    private var output = Data()
    private var outputCount = 0
    private var assistantResponse = ""
    private var effects: [String: RuntimeApprovalScope] = [:]

    init(process: OwnedProcess, context: RuntimeExecutionContext, directory: URL, sessionID: String?, reviewing: Bool,
         requestTimeout: TimeInterval, approvalTimeout: TimeInterval, usage: WorkflowUsageCollector? = nil,
         modelRequest: WorkflowModelRequest? = nil) {
        self.process = process; self.context = context; self.directory = directory; existingSession = sessionID
        self.reviewing = reviewing; self.requestTimeout = requestTimeout; self.approvalTimeout = approvalTimeout
        self.usage = usage
        self.modelRequest = modelRequest
    }
    nonisolated static func arguments(reviewing: Bool) -> [String] {
        reviewing ? CLIConfiguration.codexOptions + ["-c", "sandbox_mode=\"read-only\"", "-c", "approval_policy=\"never\"",
            "-c", "features.apps=false", "-c", "features.hooks=false", "-c", "notify=[]", "-c", "features.plugins=false",
            "-c", "features.enable_mcp_apps=false", "app-server", "--listen", "stdio://"] : CLIConfiguration.codexArguments
    }

    func run() async throws -> RuntimeExecutionResult {
        try await withTaskCancellationHandler {
            do {
                guard reader == nil, !closed else { throw RuntimeFailure.notReady }
                try modelRequest?.validate(provider: .codex)
                reader = Task { [weak self] in
                    while !Task.isCancelled {
                        guard let self else { return }
                        do { try await self.tick() }
                        catch { await self.fail(error); return }
                        do { try await Task.sleep(for: .milliseconds(5)) } catch { return }
                    }
                }
                try await openSession()
                try ensureOpen()
                try Task.checkCancellation()
                starting = true
                var params: [String: Any] = ["threadId": try requireSession(), "input": [["type": "text", "text": context.run.goal]]]
                if let modelRequest { params["model"] = modelRequest.model; params["effort"] = modelRequest.effort }
                if reviewing { params["approvalPolicy"] = "never"; params["sandboxPolicy"] = ["type": "readOnly"] }
                let result = try await request("turn/start", params: params)
                guard let id = (result["turn"] as? [String: Any])?["id"] as? String, !id.isEmpty,
                      turnID == nil || turnID == id else { throw RuntimeFailure.invalidScope }
                if outcome == nil { turnID = id }
                usage?.confirmTurn(id)
                startConfirmed = true
                starting = false
                let requests = earlyRequests; earlyRequests.removeAll()
                for bytes in requests {
                    guard let message = try JSONSerialization.jsonObject(with: bytes) as? [String: Any] else { throw RuntimeFailure.malformed }
                    try await receive(message)
                }
                let interrupted: Bool
                if let outcome { interrupted = outcome }
                else {
                    try ensureOpen()
                    interrupted = try await withCheckedThrowingContinuation { completion = $0 }
                }
                close()
                guard stopped else { throw RuntimeFailure.connectionLost }
                await context.invalidateApprovals()
                return .init(stdout: Data(), stderr: Data(), exitCode: failedTurn ? 1 : 0, truncated: false,
                    interrupted: interrupted, assistantResponse: assistantResponse)
            } catch {
                fail(error)
                await context.invalidateApprovals()
                throw error
            }
        } onCancel: { Task { await self.fail(CancellationError()) } }
    }

    private func openSession() async throws {
        _ = try await request("initialize", params: ["clientInfo": ["name": "ploc_desktop", "title": "Ploc", "version": "0.1.0"],
            "capabilities": ["experimentalApi": true]])
        try enqueue(["method": "initialized"])
        let account = try await request("account/read", params: ["refreshToken": false])
        guard (account["account"] as? [String: Any])?["type"] as? String == "chatgpt" else {
            throw AgentRuntimeError.message("Codex의 ChatGPT 구독 로그인을 확인하지 못했습니다. API 인증으로 실행하지 않습니다.")
        }
        var params: [String: Any] = ["cwd": directory.path, "approvalPolicy": reviewing ? "never" : "on-request",
            "sandbox": reviewing ? "read-only" : "workspace-write", "modelProvider": "openai"]
        if reviewing {
            let value = try await request("config/read", params: ["includeLayers": false])
            guard let config = value["config"] as? [String: Any] else { throw RuntimeFailure.invalidScope }
            let features = config["features"] as? [String: Any] ?? [:]
            guard ["apps", "hooks", "plugins", "enable_mcp_apps"].allSatisfy({ features[$0] as? Bool == false }),
                  (config["notify"] as? [String] ?? []).isEmpty else { throw RuntimeFailure.invalidScope }
            var overrides: [String: Any] = ["features.apps": false, "features.hooks": false, "features.plugins": false,
                "features.enable_mcp_apps": false, "notify": [String]()]
            for name in (config["mcp_servers"] as? [String: Any] ?? [:]).keys {
                guard name.range(of: "^[A-Za-z0-9_-]+$", options: .regularExpression) != nil else { throw RuntimeFailure.invalidScope }
                overrides["mcp_servers.\(name).enabled"] = false
                overrides["mcp_servers.\(name).required"] = false
            }
            params["config"] = overrides
        }
        if let existingSession { params["threadId"] = existingSession }
        if let modelRequest {
            params["model"] = modelRequest.model
            var config = params["config"] as? [String: Any] ?? [:]
            config["model_reasoning_effort"] = modelRequest.effort
            params["config"] = config
        }
        let result = try await request(existingSession == nil ? "thread/start" : "thread/resume", params: params)
        guard let thread = result["thread"] as? [String: Any], let id = thread["id"] as? String, !id.isEmpty,
              existingSession == nil || id == existingSession,
              !(thread["turns"] as? [[String: Any]] ?? []).contains(where: { $0["status"] as? String == "inProgress" }) else {
            throw RuntimeFailure.invalidScope
        }
        if reviewing {
            guard (result["sandbox"] as? [String: Any])?["type"] as? String == "readOnly",
                  result["approvalPolicy"] as? String == "never" else { throw RuntimeFailure.invalidScope }
            let status = try await request("mcpServerStatus/list", params: ["threadId": id, "limit": 100])
            guard let servers = status["data"] as? [[String: Any]], status["nextCursor"] == nil || status["nextCursor"] is NSNull,
                  servers.allSatisfy({ $0["runtimeStatus"] as? String == "disabled" && ($0["tools"] as? [String: Any] ?? [:]).isEmpty }) else {
                throw RuntimeFailure.invalidScope
            }
        }
        sessionID = id
        // Publish observer identity only after the journal commits the exact provider ID.
        try ensureOpen()
        try await context.persistSession(id)
        try ensureOpen()
        usage?.openSession(id, fresh: existingSession == nil && (thread["turns"] as? [Any])?.isEmpty == true,
                           model: result["model"] as? String)
    }

    private func requireSession() throws -> String {
        guard let sessionID else { throw RuntimeFailure.notReady }; return sessionID
    }
    private func ensureOpen() throws {
        if let failure { throw failure }
        guard !closed else { throw RuntimeFailure.connectionLost }
    }
    private func request(_ method: String, params: [String: Any], timeout: TimeInterval? = nil) async throws -> [String: Any] {
        try ensureOpen()
        sequence += 1
        let id = sequence
        let wait = timeout ?? requestTimeout
        let bytes: Data = try await withCheckedThrowingContinuation { continuation in
            pending[id] = continuation
            timers[id] = Task { [weak self] in
                do { try await Task.sleep(for: .seconds(wait)) } catch { return }
                await self?.fail(AgentRuntimeError.message("\(method) 응답 시간이 초과됐습니다. 자동 재전송하지 않습니다."))
            }
            do { try enqueue(["id": id, "method": method, "params": params]) } catch { fail(error) }
        }
        guard let result = try JSONSerialization.jsonObject(with: bytes) as? [String: Any] else { throw RuntimeFailure.malformed }
        return result
    }
    private func enqueue(_ value: [String: Any]) throws {
        try ensureOpen()
        var bytes = try JSONSerialization.data(withJSONObject: value); bytes.append(10)
        guard bytes.count <= 256 * 1024, outgoing.reduce(0, { $0 + $1.bytes.count - $1.offset }) + bytes.count <= 256 * 1024 else {
            throw RuntimeFailure.quotaExceeded
        }
        outgoing.append(Frame(bytes: bytes, modelRequest: value["method"] as? String == "turn/start" ? modelRequest : nil))
        try flush()
    }
    private func flush() throws {
        // Bounded work per actor turn, including partial writes/would-block.
        for _ in 0..<16 {
            guard !outgoing.isEmpty else { return }
            var frame = outgoing[0]
            if let approval = frame.approval,
               closed || stopping || turnID != approval.scope.turnID || !registry.current(approval) {
                outgoing.removeFirst()
                frame.continuation?.resume(returning: frame.offset == 0 ? .notDispatched : .unknown)
                if frame.offset > 0 { throw RuntimeFailure.connectionLost }
                continue
            }
            // No await between current scope/deadline check and this exact FD write.
            let count: Int
            do { count = try process.writeProviderInput(frame.bytes.subdata(in: frame.offset..<frame.bytes.count)) }
            catch {
                outgoing.removeFirst()
                frame.continuation?.resume(returning: .unknown)
                throw error
            }
            if count == 0 { return }
            frame.offset += count
            outgoing[0] = frame
            if frame.offset == frame.bytes.count {
                outgoing.removeFirst()
                if let request = frame.modelRequest { usage?.modelRequestSent(request) }
                if let approval = frame.approval, let answer = frame.answer {
                    if answer.allow, approval.scope.method == "item/commandExecution/requestApproval",
                       let installed = registry.installed[approval.id],
                       let params = try JSONSerialization.jsonObject(with: installed.params) as? [String: Any],
                       let item = params["itemId"] as? String { effects[item] = approval.scope }
                    registry.installed.removeValue(forKey: approval.id)
                }
                frame.continuation?.resume(returning: .written)
            }
        }
    }
    private func tick() async throws {
        guard !closed else { return }
        try flush()
        let bytes = try process.readProviderOutput()
        let lines = try framer.append(bytes)
        guard lines.count <= 2048 else { throw RuntimeFailure.quotaExceeded }
        for line in lines {
            guard let message = try JSONSerialization.jsonObject(with: line) as? [String: Any] else { throw RuntimeFailure.malformed }
            try await receive(message)
            if closed { return }
        }
        try await flushOutput()
        if !stopping, registry.installed.values.contains(where: { $0.deadline <= DispatchTime.now().uptimeNanoseconds }) {
            stopping = true
            registry.invalidate(runID: context.run.id, generation: context.run.generation)
            try flush()
            await context.invalidateApprovals()
            Task { [weak self] in
                guard let self else { return }
                do { try await self.interruptExactTurn() } catch { await self.fail(error) }
            }
        }
        if !closed, try process.providerExited() { throw RuntimeFailure.connectionLost }
    }
    private func receive(_ message: [String: Any]) async throws {
        guard let method = message["method"] as? String else {
            // JSON booleans and string IDs never alias numeric request continuations.
            guard let rawID = message["id"], let id = try? wireID(rawID), case .integer(let number) = id,
                  let key = Int(exactly: number), let continuation = pending.removeValue(forKey: key) else { return }
            timers.removeValue(forKey: key)?.cancel()
            if message["error"] != nil { continuation.resume(throwing: RuntimeFailure.connectionLost) }
            else if let result = message["result"] as? [String: Any] {
                continuation.resume(returning: try JSONSerialization.data(withJSONObject: result))
            } else { continuation.resume(throwing: RuntimeFailure.malformed) }
            return
        }
        let params = message["params"] as? [String: Any] ?? [:]
        if method == "thread/tokenUsage/updated", message["id"] == nil {
            usage?.codexUsage(params)
            return
        }
        if let rawID = message["id"] {
            if starting, !startConfirmed {
                let bytes = try JSONSerialization.data(withJSONObject: message)
                guard earlyRequests.count < 32, earlyRequests.reduce(0, { $0 + $1.count }) + bytes.count <= 256 * 1024 else {
                    throw RuntimeFailure.quotaExceeded
                }
                earlyRequests.append(bytes)
                return
            }
            let id = try wireID(rawID)
            guard params["threadId"] as? String == sessionID, params["turnId"] as? String == turnID,
                  turnID != nil, outcome == nil, !stopping else {
                try enqueue(["id": rawID, "error": ["code": -32000, "message": "Stale or foreign request"]]); return
            }
            guard ["item/commandExecution/requestApproval", "item/fileChange/requestApproval", "item/permissions/requestApproval", "item/tool/requestUserInput"].contains(method) else {
                try enqueue(["id": rawID, "error": ["code": -32601, "message": "Unsupported host request"]]); return
            }
            if reviewing, method != "item/tool/requestUserInput" {
                let result: [String: Any] = method == "item/permissions/requestApproval"
                    ? ["permissions": [:], "scope": "turn"] : ["decision": "decline"]
                try enqueue(["id": rawID, "result": result]); return
            }
            let canonical = try JSONSerialization.data(withJSONObject: params, options: [.sortedKeys])
            let scope = RuntimeApprovalScope(storageID: context.storageID, serviceEpoch: context.serviceEpoch,
                workspaceID: context.workspaceID, taskID: context.taskID, runID: context.run.id,
                runGeneration: context.run.generation, providerConnectionGeneration: connectionGeneration,
                providerSessionID: try requireSession(), turnID: turnID!, wireID: id, method: method,
                targetHash: try RuntimeApprovalHash.target(method: method, canonicalParams: canonical))
            let questions = (params["questions"] as? [[String: Any]] ?? []).compactMap { value -> RuntimeInputQuestion? in
                guard let id = value["id"] as? String, let text = value["question"] as? String else { return nil }
                return .init(id: id, text: text, options: (value["options"] as? [[String: Any]] ?? []).compactMap { $0["label"] as? String }, secret: value["isSecret"] as? Bool == true)
            }
            let decisions = params["availableDecisions"] as? [String]
            let approval = RuntimeApproval(scope: scope, detail: String(decoding: canonical.prefix(65_536), as: UTF8.self),
                questions: questions, canAllow: canonical.count <= 65_536 && (decisions == nil || decisions!.contains("accept")),
                expiresAt: Date().addingTimeInterval(min(600, max(0.01, approvalTimeout))))
            try registry.register(approval, canonicalParams: canonical)
            try await flushOutput()
            try ensureOpen()
            // Failure is fatal: never leave a provider waiting on an unregistered approval.
            try await context.registerApproval(approval, self)
            try ensureOpen()
            return
        }
        guard params["threadId"] as? String == sessionID, outcome == nil else { return }
        if method == "turn/started", starting, turnID == nil,
           let id = (params["turn"] as? [String: Any])?["id"] as? String, !id.isEmpty { turnID = id }
        let eventTurn = params["turnId"] as? String ?? (params["turn"] as? [String: Any])?["id"] as? String
        guard let turnID, eventTurn == turnID else { return }
        switch method {
        case "item/agentMessage/delta", "item/commandExecution/outputDelta":
            let text = params["delta"] as? String ?? ""
            let bytes = Data(text.utf8)
            guard outputCount + bytes.count <= 1_048_576 else { throw RuntimeFailure.quotaExceeded }
            if method == "item/agentMessage/delta" { assistantResponse += text }
            output.append(bytes)
            outputCount += bytes.count
            if output.count >= 32_768 { try await flushOutput() }
        case "item/started", "item/completed":
            if let item = params["item"] as? [String: Any], let type = item["type"] as? String {
                if method == "item/started", type == "agentMessage" { assistantResponse = "" }
                if !["agentMessage", "userMessage", "reasoning"].contains(type) {
                    let metadata = try JSONSerialization.data(withJSONObject: item, options: [.sortedKeys])
                    guard outputCount + metadata.count + 2 <= 1_048_576 else { throw RuntimeFailure.quotaExceeded }
                    output.append(10); output.append(metadata); output.append(10); outputCount += metadata.count + 2
                }
            }
            guard method == "item/started" else { break }
            if let item = params["item"] as? [String: Any], item["type"] as? String == "commandExecution",
               let id = item["id"] as? String, let scope = effects.removeValue(forKey: id) {
                try await context.observeApproval(scope)
            }
        case "turn/completed":
            let status = (params["turn"] as? [String: Any])?["status"] as? String
            guard status == "completed" || status == "interrupted" || status == "failed" else { throw RuntimeFailure.connectionLost }
            usage?.codexCompleted(status: status!)
            registry.invalidate(runID: context.run.id, generation: context.run.generation)
            stopping = true
            try flush()
            try await flushOutput()
            failedTurn = status == "failed"
            outcome = status == "interrupted"
            completion?.resume(returning: outcome!); completion = nil
        default: break
        }
    }
    private func wireID(_ value: Any) throws -> RuntimeWireID {
        let bytes = try JSONSerialization.data(withJSONObject: value, options: [.fragmentsAllowed])
        return try JSONDecoder().decode(RuntimeWireID.self, from: bytes)
    }
    private func flushOutput() async throws {
        guard !output.isEmpty else { return }
        let bytes = output; output.removeAll(keepingCapacity: true)
        for offset in stride(from: 0, to: bytes.count, by: 32_768) {
            try await context.publishOutput(bytes.subdata(in: offset..<min(bytes.count, offset + 32_768)))
            try ensureOpen()
        }
    }
    func writeIfCurrent(_ answer: RuntimeApprovalAnswer, approval: RuntimeApproval, claimID: UUID) async -> RuntimeReceipt.Delivery {
        guard !closed, !stopping, answer.approvalID == approval.id, answer.scope == approval.scope,
              approval.scope.providerConnectionGeneration == connectionGeneration, turnID == approval.scope.turnID,
              registry.current(approval), !registry.consumed.contains(approval.id), !answer.allow || approval.canAllow,
              let installed = registry.installed[approval.id] else { return .notDispatched }
        do {
            let bytes = try registry.response(answer, installed: installed)
            guard outgoing.reduce(0, { $0 + $1.bytes.count - $1.offset }) + bytes.count <= 256 * 1024 else { return .notDispatched }
            registry.consumed.insert(approval.id)
            return await withCheckedContinuation { continuation in
                outgoing.append(Frame(bytes: bytes, approval: approval, answer: answer, continuation: continuation))
                do { try flush() } catch { fail(error) }
            }
        } catch { return .notDispatched }
    }
    func invalidate(runID: UUID, generation: UUID) {
        registry.invalidate(runID: runID, generation: generation)
        do { try flush() } catch { fail(error) }
    }
    func interrupt() async {
        guard !closed, outcome == nil else { return }
        guard turnID != nil else { fail(CancellationError()); return }
        stopping = true
        registry.invalidate(runID: context.run.id, generation: context.run.generation)
        do { try flush(); try await interruptExactTurn() } catch { fail(error) }
    }
    private func interruptExactTurn() async throws {
        guard !closed, outcome == nil, let sessionID, let turnID else { return }
        _ = try await request("turn/interrupt", params: ["threadId": sessionID, "turnId": turnID], timeout: min(10, requestTimeout))
        // An interrupt ACK is not proof of turn termination. Bound its completion wait too.
        let wait = min(10, requestTimeout)
        Task { [weak self] in
            do { try await Task.sleep(for: .seconds(wait)) } catch { return }
            await self?.failIfUnfinished()
        }
    }
    private func failIfUnfinished() { if outcome == nil { fail(RuntimeFailure.connectionLost) } }
    private func fail(_ error: any Error) {
        guard !closed else { return }
        failure = error
        close()
    }
    private func close() {
        guard !closed else { return }
        closed = true
        reader?.cancel(); reader = nil
        for timer in timers.values { timer.cancel() }; timers.removeAll()
        let waits = pending.values; pending.removeAll()
        for continuation in waits { continuation.resume(throwing: failure ?? RuntimeFailure.connectionLost) }
        for frame in outgoing { frame.continuation?.resume(returning: frame.offset == 0 ? .notDispatched : .unknown) }
        outgoing.removeAll(); registry.installed.removeAll(); effects.removeAll(); earlyRequests.removeAll()
        completion?.resume(throwing: failure ?? RuntimeFailure.connectionLost); completion = nil
        stopped = process.close() && kill(-process.identity.pgid, 0) == -1 && errno == ESRCH
    }
}
