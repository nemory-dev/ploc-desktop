import Foundation
import PlocRuntime
import PlocRuntimeProtocol

/// Fixed local fixture. Mobile goals never become argv, shell source or executable paths.
public struct SyntheticPairingExecution: RuntimeExecution {
    let root: URL
    let launcher: URL
    let script: URL
    public init(root: URL, launcher: URL) throws {
        self.root = root; self.launcher = launcher
        script = root.appendingPathComponent("synthetic-device-task.sh")
        let source = "#!/bin/sh\nprintf 'SYNTHETIC READY\\n'\nIFS= read -r answer || exit 2\nprintf '%s\\n' \"$answer\" >> synthetic-effects.jsonl\nprintf 'SYNTHETIC COMPLETE\\n'\n"
        if let existing = try PrivateFiles.read(script, maximum: 8192) {
            guard existing == Data(source.utf8) else { throw PairingError.storage }
        } else {
            try PrivateFiles.write(Data(source.utf8), to: script)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: script.path)
        }
    }
    public func prepare(runID: UUID, generation: UUID) async throws -> any PreparedRuntimeExecution { throw RuntimeFailure.unsupported }
    public func prepare(context: RuntimeExecutionContext) async throws -> any PreparedRuntimeExecution {
        let process = try OwnedProcess.prepareSynthetic(launcher: launcher, executable: script, directory: root, mode: .stdio)
        return PairingPreparedExecution(process: process, context: context)
    }
}
private struct PairingPreparedExecution: PreparedRuntimeExecution {
    let process: OwnedProcess
    let context: RuntimeExecutionContext
    var identity: RuntimeProcessRecord {
        let i = process.identity
        return .init(pid: i.pid, pgid: i.pgid, uid: i.uid, startSeconds: i.start.startSeconds,
            startMicroseconds: i.start.startMicroseconds, bootID: i.bootID)
    }
    func start() throws { try process.sendGO() }
    func stop() -> Bool { process.close() }
    func collect() async throws -> RuntimeExecutionResult {
        let params = Data(#"{"threadId":"synthetic-device","turnId":"turn","command":"fixed synthetic fixture"}"#.utf8)
        let method = "item/commandExecution/requestApproval"
        let scope = RuntimeApprovalScope(storageID: context.storageID, serviceEpoch: context.serviceEpoch,
            workspaceID: context.workspaceID, taskID: context.taskID, runID: context.run.id,
            runGeneration: context.run.generation, providerConnectionGeneration: UUID(), providerSessionID: "synthetic-device",
            turnID: "turn", wireID: .integer(0), method: method, targetHash: try RuntimeApprovalHash.target(method: method, canonicalParams: params))
        let approval = RuntimeApproval(scope: scope, detail: "합성 자식 프로세스에 결정 1회 전달 · 실제 모델 호출 없음", expiresAt: Date().addingTimeInterval(120))
        let writer = CodexApprovalWriter(sink: OwnedProcessApprovalSink(process: process))
        try await writer.register(approval, canonicalParams: params)
        try await context.registerApproval(approval, writer)
        let result = try await process.collect(timeout: 125)
        return .init(stdout: result.stdout, stderr: result.stderr, exitCode: result.exitCode, truncated: result.truncated)
    }
}
