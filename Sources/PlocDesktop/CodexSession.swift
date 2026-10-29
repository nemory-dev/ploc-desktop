import Foundation
import PlocCore

struct CodexInputQuestion: Identifiable {
    let id: String
    let text: String
    let options: [String]
    let secret: Bool
}

struct CodexApprovalRequest: Identifiable {
    let id: String
    let method: String
    let detail: String
    let questions: [CodexInputQuestion]
    let canAllow: Bool
    fileprivate let wireID: Any
    fileprivate let params: [String: Any]
}

@MainActor
final class CodexSession: ObservableObject {
    @Published private(set) var requests: [CodexApprovalRequest] = []
    private let connection = CodexRPCConnection()
    private(set) var sessionID: String?
    private var turnID: String?
    private var finished = false
    private var starting = false
    private var reviewing = false
    var onSession: ((String) async throws -> Void)?
    var processID: Int32 { connection.processID }
    var onOutput: ((String) -> Void)?
    var onAssistantText: ((String) -> Void)?
    var onAssistantReset: (() -> Void)?
    var onFinish: ((AgentTurnOutcome) -> Void)?
    var onFailure: ((String) -> Void)?
    var onRequestsChanged: ((Bool) -> Void)?

    func start(executable: URL, directory: URL, environment: [String: String], sessionID existing: String?, prompt: String, reviewing: Bool = false) async throws {
        self.reviewing = reviewing
        connection.onMessage = { [weak self] in self?.receive($0) }
        connection.onFailure = { [weak self] text in
            guard let self, !self.finished else { return }
            self.finished = true
            self.clearRequests()
            self.onFailure?(text)
        }
        let arguments = reviewing
            ? CLIConfiguration.codexOptions + ["-c", "sandbox_mode=\"read-only\"", "-c", "approval_policy=\"never\"",
                "-c", "features.apps=false", "-c", "features.hooks=false", "-c", "notify=[]", "-c", "features.plugins=false",
                "-c", "features.enable_mcp_apps=false", "app-server", "--listen", "stdio://"]
            : CLIConfiguration.codexArguments
        // Codex applies its own OS sandbox to tool processes. An outer Seatbelt profile prevents
        // macOS from applying that child sandbox; verify the provider's effective policy below.
        try connection.launch(executable: executable, arguments: arguments,
                              directory: directory, environment: environment)
        _ = try await connection.request("initialize", params: ["clientInfo": ["name": "ploc_desktop", "title": "Ploc", "version": "0.1.0"],
                                                               "capabilities": ["experimentalApi": true]])
        try connection.send(["method": "initialized"])
        let account = try await connection.request("account/read", params: ["refreshToken": false])
        guard (account["account"] as? [String: Any])?["type"] as? String == "chatgpt" else {
            throw AgentRuntimeError.message("Codex의 ChatGPT 구독 로그인을 확인하지 못했습니다. API 인증으로 실행하지 않습니다.")
        }
        var params: [String: Any] = ["cwd": directory.path, "approvalPolicy": reviewing ? "never" : "on-request",
                                     "sandbox": reviewing ? "read-only" : "workspace-write", "modelProvider": "openai"]
        if reviewing {
            let value = try await connection.request("config/read", params: ["includeLayers": false])
            guard let config = value["config"] as? [String: Any] else { throw AgentRuntimeError.message("검토용 도구 설정을 확인하지 못했습니다.") }
            let features = config["features"] as? [String: Any] ?? [:]
            guard ["apps", "hooks", "plugins", "enable_mcp_apps"].allSatisfy({ features[$0] as? Bool == false }),
                  (config["notify"] as? [String] ?? []).isEmpty else {
                throw AgentRuntimeError.message("검토용 hooks/플러그인 비활성화를 확인하지 못했습니다. 설치 버전과 관리 설정을 확인하세요.")
            }
            var overrides: [String: Any] = ["features.apps": false, "features.hooks": false, "features.plugins": false,
                                           "features.enable_mcp_apps": false, "notify": [String]()]
            for name in (config["mcp_servers"] as? [String: Any] ?? [:]).keys {
                guard name.range(of: "^[A-Za-z0-9_-]+$", options: .regularExpression) != nil else {
                    throw AgentRuntimeError.message("이 MCP 이름의 읽기 전용 검토 설정을 지원하지 않습니다. 설정을 확인하세요.")
                }
                overrides["mcp_servers.\(name).enabled"] = false
                overrides["mcp_servers.\(name).required"] = false
            }
            params["config"] = overrides
        }
        if let existing { params["threadId"] = existing }
        let result = try await connection.request(existing == nil ? "thread/start" : "thread/resume", params: params)
        guard let thread = result["thread"] as? [String: Any], let id = thread["id"] as? String,
              existing == nil || id == existing else {
            throw AgentRuntimeError.message("Codex 재개 세션이 요청한 작업과 일치하지 않습니다.")
        }
        // A crashed host must never start another turn alongside a retained live turn.
        if let turns = thread["turns"] as? [[String: Any]], turns.contains(where: { $0["status"] as? String == "inProgress" }) {
            throw AgentRuntimeError.message("이 세션에 실행 중인 turn이 있습니다. 기존 CLI에서 상태를 확인하세요.")
        }
        if reviewing {
            guard (result["sandbox"] as? [String: Any])?["type"] as? String == "readOnly",
                  result["approvalPolicy"] as? String == "never" else {
                throw AgentRuntimeError.message("Codex의 실제 읽기 전용/승인 불가 정책이 일치하지 않습니다.")
            }
            let status = try await connection.request("mcpServerStatus/list", params: ["threadId": id, "limit": 100])
            guard let servers = status["data"] as? [[String: Any]], status["nextCursor"] == nil || status["nextCursor"] is NSNull,
                  servers.allSatisfy({ $0["runtimeStatus"] as? String == "disabled" && ($0["tools"] as? [String: Any] ?? [:]).isEmpty }) else {
                throw AgentRuntimeError.message("검토 세션에 외부 MCP 도구가 남아 있어 요청을 보내지 않았습니다.")
            }
        }
        sessionID = id
        try await onSession?(id)
        try await send(prompt: prompt)
    }

    func send(prompt: String) async throws {
        guard let sessionID, turnID == nil else { throw AgentRuntimeError.message("현재 실행이 끝나야 다음 요청을 보낼 수 있습니다.") }
        finished = false
        starting = true
        defer { starting = false }
        var params: [String: Any] = ["threadId": sessionID, "input": [["type": "text", "text": prompt]]]
        if reviewing { params["approvalPolicy"] = "never"; params["sandboxPolicy"] = ["type": "readOnly"] }
        let result = try await connection.request("turn/start", params: params)
        if !finished {
            guard let id = (result["turn"] as? [String: Any])?["id"] as? String else {
                throw AgentRuntimeError.message("Codex 실행 ID가 없습니다.")
            }
            turnID = id
        }
    }

    func interrupt() async throws {
        guard let sessionID, let turnID, !finished else { return }
        // Invalidates visible approvals first. Never turns an interrupt into a new turn.
        clearRequests()
        _ = try await connection.request("turn/interrupt", params: ["threadId": sessionID, "turnId": turnID], timeout: 10)
    }

    func respond(id: String, allow: Bool, answers: [String: String] = [:]) throws {
        guard !finished, turnID != nil, let request = requests.first(where: { $0.id == id }),
              !allow || request.canAllow else { throw AgentRuntimeError.message("이미 끝났거나 허용할 수 없는 요청입니다.") }
        var result: [String: Any]
        switch request.method {
        case "item/permissions/requestApproval":
            result = ["permissions": allow ? (request.params["permissions"] as? [String: Any] ?? [:]) : [:], "scope": "turn"]
        case "item/tool/requestUserInput":
            guard allow else {
                try connection.send(["id": request.wireID, "error": ["code": -32000, "message": "User declined input"]])
                removeRequest(id)
                return
            }
            guard request.questions.allSatisfy({ !(answers[$0.id] ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) else {
                throw AgentRuntimeError.message("질문에 답을 입력하세요.")
            }
            result = ["answers": answers.mapValues { ["answers": [$0]] }]
        default: result = ["decision": allow ? "accept" : "decline"]
        }
        try connection.send(["id": request.wireID, "result": result])
        onOutput?("\n[사용자 \(allow ? "허용/입력" : "거절"): \(request.method)]\n")
        removeRequest(id)
    }

    private func removeRequest(_ id: String) {
        requests.removeAll { $0.id == id }
        onRequestsChanged?(!requests.isEmpty)
    }
    private func clearRequests() { requests.removeAll(); onRequestsChanged?(false) }

    private func receive(_ message: [String: Any]) {
        guard let method = message["method"] as? String else { return }
        let params = message["params"] as? [String: Any] ?? [:]
        if let wireID = message["id"] {
            guard params["threadId"] as? String == sessionID,
                  params["turnId"] as? String == turnID, !finished else {
                try? connection.send(["id": wireID, "error": ["code": -32000, "message": "Stale or foreign request"]])
                return
            }
            let supported = ["item/commandExecution/requestApproval", "item/fileChange/requestApproval",
                             "item/permissions/requestApproval", "item/tool/requestUserInput"]
            guard supported.contains(method) else {
                try? connection.send(["id": wireID, "error": ["code": -32601, "message": "Unsupported host request"]])
                onOutput?("\n[지원하지 않는 CLI 요청을 거절했습니다: \(method)]\n")
                return
            }
            if reviewing, method != "item/tool/requestUserInput" {
                let result: [String: Any] = method == "item/permissions/requestApproval"
                    ? ["permissions": [:], "scope": "turn"] : ["decision": "decline"]
                do { try connection.send(["id": wireID, "result": result]) }
                catch { onFailure?(error.localizedDescription) }
                onOutput?("\n[읽기 전용 검토: 권한 확대를 거절했습니다.]\n")
                return
            }
            let details = (try? JSONSerialization.data(withJSONObject: params, options: [.prettyPrinted, .sortedKeys])) ?? Data()
            let questions = (params["questions"] as? [[String: Any]] ?? []).compactMap { value -> CodexInputQuestion? in
                guard let id = value["id"] as? String, let text = value["question"] as? String else { return nil }
                return CodexInputQuestion(id: id, text: text, options: (value["options"] as? [[String: Any]] ?? []).compactMap { $0["label"] as? String }, secret: value["isSecret"] as? Bool == true)
            }
            let decisions = params["availableDecisions"] as? [String]
            let request = CodexApprovalRequest(id: String(describing: wireID), method: method,
                detail: String(decoding: details.prefix(65_536), as: UTF8.self), questions: questions,
                canAllow: details.count <= 65_536 && (decisions == nil || decisions!.contains("accept")), wireID: wireID, params: params)
            guard !requests.contains(where: { $0.id == request.id }) else { return }
            requests.append(request)
            onRequestsChanged?(true)
            return
        }
        guard params["threadId"] as? String == sessionID else { return }
        if method == "turn/started", starting, let turn = params["turn"] as? [String: Any] {
            turnID = turn["id"] as? String
        }
        let eventTurn = params["turnId"] as? String ?? (params["turn"] as? [String: Any])?["id"] as? String
        guard eventTurn == turnID, !finished else { return }
        switch method {
        case "item/agentMessage/delta":
            let text = params["delta"] as? String ?? ""
            onAssistantText?(text); onOutput?(text)
        case "item/commandExecution/outputDelta": onOutput?(params["delta"] as? String ?? "")
        case "item/started", "item/completed":
            if method == "item/started", (params["item"] as? [String: Any])?["type"] as? String == "agentMessage" { onAssistantReset?() }
            if let item = params["item"] as? [String: Any], let type = item["type"] as? String,
               !["agentMessage", "userMessage", "reasoning"].contains(type) {
                if let bytes = try? JSONSerialization.data(withJSONObject: item, options: [.sortedKeys]) {
                    onOutput?("\n[\(method)] " + String(decoding: bytes.prefix(16_384), as: UTF8.self) + "\n")
                }
            }
        case "turn/completed":
            let turn = params["turn"] as? [String: Any] ?? [:]
            let status = turn["status"] as? String
            finished = true
            turnID = nil
            clearRequests()
            if let error = turn["error"], !(error is NSNull) { onOutput?("\n\(error)\n") }
            onFinish?(status == "completed" ? .completed : status == "interrupted" ? .interrupted : .failed)
        case "error": onOutput?("\n[CLI 오류] \(params["error"] ?? "unknown")\n")
        default: break
        }
    }

    func close() async -> Bool { finished = true; clearRequests(); return await connection.close() }
}
