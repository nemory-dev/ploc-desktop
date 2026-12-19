import CSQLite
import Darwin
import Foundation
import PlocCore
import PlocRuntimeProtocol

private let runtimeTransient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

struct RuntimeApprovalRecord: Codable {
    var approval: RuntimeApproval
    /// Local receipt time, absent from older records and never inferred from a deadline.
    var receivedAt: Date? = nil
    var commandID: UUID?
    var claimID: UUID?
    var decisionDigest: String?
    var decisionAllow: Bool?
}

/// Accessed synchronously by one host actor. No transaction spans an await or exposes a statement.
final class RuntimeJournal {
    private var database: OpaquePointer?
    private let directory: URL
    private let outputBudget: RuntimeOutputBudget
    private var transactionWriteBytes: UInt64?
    private struct StorageIdentity: Equatable {
        let device: dev_t
        let inode: ino_t
    }
    private var storageIdentities: [String: StorageIdentity] = [:]
    private enum Value { case text(String), blob(Data), integer(UInt64) }
    private struct Metadata: Codable {
        let storageID: UUID
        let workspaceID: UUID
        var revision: UInt64
    }

    init(directory: URL, outputBudget: RuntimeOutputBudget = .init()) throws {
        self.directory = directory
        self.outputBudget = outputBudget
        try outputBudget.validate()
        let path = directory.appendingPathComponent("runtime.sqlite").path
        do {
            try protectFiles()
            let fd = open(path, O_CREAT | O_EXCL | O_WRONLY | O_CLOEXEC | O_NOFOLLOW, 0o600)
            if fd >= 0 { Darwin.close(fd) }
            else if errno != EEXIST { throw RuntimeFailure.storageBlocked }
            try protectFiles()
            guard sqlite3_open_v2(path, &database,
                SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX | SQLITE_OPEN_NOFOLLOW, nil) == SQLITE_OK else {
                throw RuntimeFailure.storageBlocked
            }
            sqlite3_busy_timeout(database, 1000)
            let version = try scalar("PRAGMA user_version")
            guard (0...6).contains(version) else { throw RuntimeFailure.versionMismatch }
            // Never initialize an unversioned nonempty database as if it were a new journal.
            if version == 0, try scalar("SELECT count(*) FROM sqlite_master WHERE name NOT LIKE 'sqlite_%'") != 0 {
                throw RuntimeFailure.storageBlocked
            }
            try sql("PRAGMA journal_mode=WAL; PRAGMA synchronous=FULL; PRAGMA fullfsync=ON; PRAGMA checkpoint_fullfsync=ON; PRAGMA foreign_keys=ON; PRAGMA temp_store=MEMORY; PRAGMA secure_delete=ON")
            guard try text("PRAGMA journal_mode") == "wal", try scalar("PRAGMA synchronous") == 2,
                  try scalar("PRAGMA fullfsync") == 1, try scalar("PRAGMA checkpoint_fullfsync") == 1,
                  try scalar("PRAGMA foreign_keys") == 1, try text("PRAGMA quick_check") == "ok" else {
                throw RuntimeFailure.storageBlocked
            }
            if version == 0 {
                try transaction {
                    try sql("""
                        CREATE TABLE metadata(id INTEGER PRIMARY KEY CHECK(id=1), payload BLOB NOT NULL);
                        CREATE TABLE runs(id TEXT PRIMARY KEY NOT NULL, payload BLOB NOT NULL);
                        CREATE TABLE receipts(id TEXT PRIMARY KEY NOT NULL, run_id TEXT NOT NULL REFERENCES runs(id), payload BLOB NOT NULL);
                        CREATE TABLE events(sequence INTEGER PRIMARY KEY AUTOINCREMENT, run_id TEXT NOT NULL REFERENCES runs(id), payload BLOB NOT NULL);
                        PRAGMA user_version=1;
                        """)
                    try write("INSERT INTO metadata VALUES(1, ?)", values: [.blob(try encode(Metadata(storageID: UUID(), workspaceID: UUID(), revision: 0)))])
                }
            }
            // This sidecar journal is separate from the original evidence DB/legacy JSON.
            if version < 2 {
                try transaction {
                    try sql("CREATE TABLE IF NOT EXISTS approvals(id TEXT PRIMARY KEY NOT NULL, run_id TEXT NOT NULL REFERENCES runs(id), payload BLOB NOT NULL); PRAGMA user_version=2")
                }
            }
            if version < 3 {
                try transaction {
                    try sql("""
                        CREATE TABLE IF NOT EXISTS workspace_tasks(id TEXT PRIMARY KEY NOT NULL, payload BLOB NOT NULL);
                        CREATE TABLE IF NOT EXISTS workspace_runs(run_id TEXT PRIMARY KEY NOT NULL REFERENCES runs(id), task_id TEXT NOT NULL REFERENCES workspace_tasks(id));
                        CREATE TABLE IF NOT EXISTS workspace_import(id INTEGER PRIMARY KEY CHECK(id=1), payload BLOB NOT NULL);
                        PRAGMA user_version=3;
                        """)
                }
            }
            if version < 4 {
                try transaction {
                    try sql("""
                        CREATE TABLE parallel_manifest(id INTEGER PRIMARY KEY CHECK(id=1), payload BLOB NOT NULL);
                        CREATE TABLE parallel_import(id INTEGER PRIMARY KEY CHECK(id=1), payload BLOB NOT NULL);
                        CREATE TABLE parallel_events(sequence INTEGER PRIMARY KEY AUTOINCREMENT, revision INTEGER NOT NULL UNIQUE, payload BLOB NOT NULL);
                        PRAGMA user_version=4;
                        """)
                }
            }
            if version < 5 {
                try transaction {
                    try sql("CREATE TABLE output_status(run_id TEXT PRIMARY KEY NOT NULL REFERENCES runs(id), payload BLOB NOT NULL); CREATE INDEX events_run ON events(run_id); PRAGMA user_version=5")
                    let records: [RuntimeRunSnapshot] = try rows("SELECT payload FROM runs")
                    for run in records { try saveOutputStatus(run.id, outputStatus(run.id)) }
                }
            }
            if version < 6 {
                try transaction {
                    // Control events may target imported runs or groups without fabricating runtime runs.
                    // Preserve every existing cursor and payload while widening only this target relation.
                    try sql("""
                        CREATE TABLE events_v6(sequence INTEGER PRIMARY KEY AUTOINCREMENT, run_id TEXT NOT NULL, payload BLOB NOT NULL);
                        INSERT INTO events_v6 SELECT sequence, run_id, payload FROM events ORDER BY sequence;
                        DROP TABLE events;
                        ALTER TABLE events_v6 RENAME TO events;
                        CREATE INDEX events_run ON events(run_id);
                        CREATE TABLE operation_receipts(id TEXT PRIMARY KEY NOT NULL, payload BLOB NOT NULL);
                        CREATE TABLE parallel_confirmations(id TEXT PRIMARY KEY NOT NULL, payload BLOB NOT NULL);
                        PRAGMA user_version=6;
                        """)
                }
            }
            _ = try snapshot()
            try protectFiles()
            let directoryFD = open(directory.path, O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW)
            guard directoryFD >= 0 else { throw RuntimeFailure.storageBlocked }
            let synchronized = fsync(directoryFD) == 0
            Darwin.close(directoryFD)
            guard synchronized else { throw RuntimeFailure.storageBlocked }
        } catch {
            close()
            throw (error as? RuntimeFailure) ?? RuntimeFailure.storageBlocked
        }
    }

    func close() { if let database { sqlite3_close(database); self.database = nil } }
    deinit { close() }

    func snapshot() throws -> RuntimeSnapshot {
        let meta: Metadata = try one("SELECT payload FROM metadata WHERE id=1")
        var runs: [RuntimeRunSnapshot] = try rows("SELECT payload FROM runs ORDER BY rowid DESC")
        guard runs.count <= 64 else { throw RuntimeFailure.storageBlocked }
        for index in runs.indices { runs[index].outputStatus = try outputStatus(runs[index].id) }
        return RuntimeSnapshot(eventSequence: try sequence(), storageID: meta.storageID, workspaceID: meta.workspaceID,
                               revision: meta.revision, runs: runs, approvals: try approvalRecords().map(\.approval))
    }
    func receipt(_ id: UUID) throws -> RuntimeReceipt {
        let values: [RuntimeReceipt] = try rows("SELECT payload FROM receipts WHERE id=?1 UNION ALL SELECT payload FROM operation_receipts WHERE id=?1", values: [.text(id.uuidString)])
        guard let value = values.first else { throw RuntimeFailure.notFound }
        return value
    }
    func run(_ id: UUID) throws -> RuntimeRunSnapshot {
        let values: [RuntimeRunSnapshot] = try rows("SELECT payload FROM runs WHERE id=?", values: [.text(id.uuidString)])
        guard var value = values.first else { throw RuntimeFailure.notFound }
        value.outputStatus = try outputStatus(id)
        return value
    }
    func accept(_ command: RuntimeCommand, hash: String, run: RuntimeRunSnapshot, isNew: Bool, workspaceTask: AgentTask? = nil, sharedStart: Bool = false) throws -> RuntimeReceipt {
        try transaction {
            if sharedStart { try ensureSharedStartCapacity() }
            guard try scalar("SELECT (SELECT count(*) FROM receipts)+(SELECT count(*) FROM operation_receipts)") < (isNew ? 256 : 512) else { throw RuntimeFailure.quotaExceeded }
            if isNew, try scalar("SELECT count(*) FROM runs") >= 64 { throw RuntimeFailure.quotaExceeded }
            let revision = try advanceRevision()
            try write(isNew ? "INSERT INTO runs VALUES(?, ?)" : "UPDATE runs SET payload=?2 WHERE id=?1",
                      values: [.text(run.id.uuidString), .blob(try encode(run))])
            if isNew { try saveOutputStatus(run.id, .init()) }
            if let workspaceTask {
                guard workspaceTask.runs.contains(where: { $0.id == run.id }) else { throw RuntimeFailure.invalidScope }
                try putTask(workspaceTask)
                try write("INSERT INTO workspace_runs VALUES(?, ?)", values: [.text(run.id.uuidString), .text(workspaceTask.id.uuidString)])
                try project(run)
            }
            let sequence = try append(RuntimeEvent(kind: .commandAccepted, runID: run.id, state: run.state))
            let receipt = RuntimeReceipt(commandID: command.commandID, payloadHash: hash,
                acceptedRevision: revision, runID: run.id, eventSequence: sequence, taskID: workspaceTask?.id, payloadHashScheme: hashScheme(command), commandKind: command.kind, acceptedServiceEpoch: command.serviceEpoch)
            try write("INSERT INTO receipts VALUES(?, ?, ?)", values: [.text(command.commandID.uuidString),
                .text(run.id.uuidString), .blob(try encode(receipt))])
            return receipt
        }
    }

    func acceptTerminal(_ command: RuntimeCommand, hash: String, run: RuntimeRunSnapshot) throws -> RuntimeReceipt {
        try transaction {
            guard try scalar("SELECT (SELECT count(*) FROM receipts)+(SELECT count(*) FROM operation_receipts)") < 256, let input = command.terminalInput else { throw RuntimeFailure.quotaExceeded }
            let revision = try advanceRevision()
            // Resize intent is ordered with bytes. A failed/uncertain ioctl never becomes observed.
            let sequence = try append(.init(kind: .commandAccepted, runID: run.id, terminalSize: input.size))
            let receipt = RuntimeReceipt(commandID: command.commandID, payloadHash: hash, acceptedRevision: revision,
                runID: run.id, delivery: .dispatching, eventSequence: sequence, terminalSequence: input.sequence, payloadHashScheme: hashScheme(command), commandKind: command.kind, acceptedServiceEpoch: command.serviceEpoch)
            try write("INSERT INTO receipts VALUES(?, ?, ?)", values: [.text(command.commandID.uuidString),
                .text(run.id.uuidString), .blob(try encode(receipt))])
            return receipt
        }
    }
    func settleTerminal(_ id: UUID, delivery: RuntimeReceipt.Delivery) throws -> RuntimeReceipt {
        try transaction {
            var receipt = try self.receipt(id)
            guard receipt.terminalSequence != nil else { throw RuntimeFailure.invalidScope }
            receipt.delivery = delivery
            receipt.eventSequence = try append(.init(kind: .commandAccepted, runID: receipt.runID))
            _ = try advanceRevision()
            try write("UPDATE receipts SET payload=?2 WHERE id=?1", values: [.text(id.uuidString), .blob(try encode(receipt))])
            return receipt
        }
    }
    func recoverTerminalInputs() throws {
        let receipts: [RuntimeReceipt] = try rows("SELECT payload FROM receipts ORDER BY rowid")
        for receipt in receipts where receipt.terminalSequence != nil && receipt.delivery == .dispatching {
            _ = try settleTerminal(receipt.commandID, delivery: .unknown)
        }
    }

    func transition(_ run: RuntimeRunSnapshot, delivery: RuntimeReceipt.Delivery,
                    output: [(RuntimeEvent.Stream, Data)] = [], recovery: Bool = false, assistantResponse: String? = nil) throws {
        try outputTransaction(runID: run.id, byteCount: output.reduce(0) { $0 + $1.1.count }) {
            _ = try advanceRevision()
            try write("UPDATE runs SET payload=?2 WHERE id=?1", values: [.text(run.id.uuidString), .blob(try encode(run))])
            try project(run)
            if let assistantResponse {
                guard assistantResponse.utf8.count <= 1_048_576 else { throw RuntimeFailure.quotaExceeded }
                try updateTask(runID: run.id) { $0.assistantResponse = assistantResponse }
            }
            for (stream, bytes) in output {
                for offset in stride(from: 0, to: bytes.count, by: 32_768) {
                    _ = try append(RuntimeEvent(kind: .output, runID: run.id, stream: stream,
                        bytes: bytes.subdata(in: offset..<min(bytes.count, offset + 32_768))))
                }
            }
            let sequence = try append(RuntimeEvent(kind: recovery ? .recovery : .runChanged, runID: run.id, state: run.state))
            var receipts: [RuntimeReceipt] = try rows("SELECT payload FROM receipts WHERE run_id=?", values: [.text(run.id.uuidString)])
            for index in receipts.indices {
                // Provider approval delivery is settled independently of process exit.
                guard receipts[index].approvalID == nil, receipts[index].terminalSequence == nil else { continue }
                if receipts[index].commandID == run.commandID { receipts[index].delivery = delivery }
                else if !run.state.isActive { receipts[index].delivery = run.state == .unknown ? .unknown : .observed }
                receipts[index].eventSequence = sequence
                try write("UPDATE receipts SET payload=?2 WHERE id=?1", values: [.text(receipts[index].commandID.uuidString), .blob(try encode(receipts[index]))])
            }
        }
    }

    func workspaceTaskID(runID: UUID) throws -> UUID? {
        let statement = try prepare("SELECT task_id FROM workspace_runs WHERE run_id=?")
        defer { sqlite3_finalize(statement) }
        try bind([.text(runID.uuidString)], statement)
        let code = sqlite3_step(statement)
        if code == SQLITE_DONE { return nil }
        guard code == SQLITE_ROW, let value = sqlite3_column_text(statement, 0),
              let id = UUID(uuidString: String(cString: value)) else { throw RuntimeFailure.storageBlocked }
        return id
    }
    func workspaceTasks() throws -> [AgentTask] {
        let statement = try prepare("SELECT payload FROM workspace_tasks ORDER BY rowid DESC")
        defer { sqlite3_finalize(statement) }
        var tasks: [AgentTask] = []
        while true {
            let code = sqlite3_step(statement)
            if code == SQLITE_DONE { return tasks }
            guard code == SQLITE_ROW, tasks.count < 200 else { throw RuntimeFailure.storageBlocked }
            tasks.append(try decode(AgentTask.self, blob(statement, column: 0, limit: 64 * 1024 * 1024)))
        }
    }
    func saveWorkspaceTask(_ task: AgentTask) throws {
        try transaction(control: false) { try putTask(task); _ = try advanceRevision() }
    }
    func acceptOperation(_ command: RuntimeCommand, hash: String, target: UUID, task: AgentTask? = nil,
                         groupID: UUID? = nil, dispatching: Bool = false) throws -> RuntimeReceipt {
        try transaction(control: false) {
            guard try scalar("SELECT (SELECT count(*) FROM receipts)+(SELECT count(*) FROM operation_receipts)") < 256 else { throw RuntimeFailure.quotaExceeded }
            if let task { try putTask(task) }
            let revision = try advanceRevision()
            let sequence = try append(.init(kind: .commandAccepted, runID: target))
            let receipt = RuntimeReceipt(commandID: command.commandID, payloadHash: hash, acceptedRevision: revision,
                runID: target, delivery: dispatching ? .dispatching : .observed, eventSequence: sequence, taskID: task?.id, groupID: groupID, payloadHashScheme: hashScheme(command), commandKind: command.kind, acceptedServiceEpoch: command.serviceEpoch)
            try write("INSERT INTO operation_receipts VALUES(?, ?)", values: [.text(command.commandID.uuidString), .blob(try encode(receipt))])
            return receipt
        }
    }
    func settleOperation(_ id: UUID, delivery: RuntimeReceipt.Delivery, failure: RuntimeFailure? = nil) throws -> RuntimeReceipt {
        try transaction {
            var receipt = try receipt(id)
            guard receipt.approvalID == nil, receipt.terminalSequence == nil else { throw RuntimeFailure.invalidScope }
            _ = try advanceRevision()
            receipt.delivery = delivery
            receipt.failure = failure
            receipt.eventSequence = try append(.init(kind: .operationChanged, runID: receipt.runID))
            try write("UPDATE operation_receipts SET payload=?2 WHERE id=?1", values: [.text(id.uuidString), .blob(try encode(receipt))])
            return receipt
        }
    }
    func recoverOperations() throws {
        let values: [RuntimeReceipt] = try rows("SELECT payload FROM operation_receipts")
        for receipt in values where receipt.delivery == .dispatching { _ = try settleOperation(receipt.commandID, delivery: .unknown) }
    }
    func parallelConfirmation(_ key: String) throws -> Data? {
        let values: [Data] = try rows("SELECT payload FROM parallel_confirmations WHERE id=?", values: [.text(key)])
        return values.first
    }
    func saveParallelConfirmation(_ key: String, value: Data) throws {
        try transaction {
            try write("INSERT INTO parallel_confirmations VALUES(?, ?) ON CONFLICT(id) DO UPDATE SET payload=excluded.payload",
                values: [.text(key), .blob(try encode(value))])
            _ = try advanceRevision()
        }
    }
    private func putTask(_ task: AgentTask) throws {
        // A finalizer/UI that read before purge may not rehydrate the removed transcript.
        let saved: [AgentTask] = try rows("SELECT payload FROM workspace_tasks WHERE id=?", values: [.text(task.id.uuidString)], limit: 64 * 1024 * 1024)
        let existing = saved.first
        for run in task.runs {
            if try outputStatus(run.id).coverage == .purged {
                guard run.outputContentUnavailable == true, run.output.isEmpty, run.assistantResponse == nil else { throw RuntimeFailure.conflict }
            }
            let references = [run.context?.sourceRunID, run.context?.implementationRunID,
                run.independentReviewContext?.rootRunID, run.independentReviewContext?.sourceRunID].compactMap { $0 } + (run.experienceContext?.uses.map(\.sourceRunID) ?? [])
            let removedSource = try references.contains { try outputStatus($0).coverage == .purged }
            if removedSource || existing?.runs.first(where: { $0.id == run.id })?.outputContentUnavailable == true {
                guard run.outputContentUnavailable == true, run.initialPrompt == nil,
                      run.context?.prompt.isEmpty != false, run.independentReviewContext?.prompt.isEmpty != false,
                      run.experienceContext == nil else { throw RuntimeFailure.conflict }
            }
        }
        for draft in task.experiences ?? [] where try outputStatus(draft.evidence.runID).coverage == .purged {
            guard draft.evidence.excerpt.isEmpty, draft.judgment.isEmpty, draft.condition.isEmpty, draft.reason.isEmpty else { throw RuntimeFailure.conflict }
        }
        let data = try encode(task)
        guard try scalar("SELECT count(*) FROM workspace_tasks") < 200 || workspaceTasks().contains(where: { $0.id == task.id }) else { throw RuntimeFailure.quotaExceeded }
        guard data.count <= 64 * 1024 * 1024 else { throw RuntimeFailure.quotaExceeded }
        try write("INSERT INTO workspace_tasks VALUES(?, ?) ON CONFLICT(id) DO UPDATE SET payload=excluded.payload",
            values: [.text(task.id.uuidString), .blob(data)])
    }
    private func updateTask(runID: UUID, _ body: (inout AgentRun) -> Void) throws {
        let statement = try prepare("SELECT t.payload FROM workspace_runs r JOIN workspace_tasks t ON t.id=r.task_id WHERE r.run_id=?")
        defer { sqlite3_finalize(statement) }
        try bind([.text(runID.uuidString)], statement)
        let code = sqlite3_step(statement)
        if code == SQLITE_DONE { return }
        guard code == SQLITE_ROW else { throw RuntimeFailure.storageBlocked }
        var task = try decode(AgentTask.self, blob(statement, column: 0, limit: 64 * 1024 * 1024))
        guard let index = task.runs.firstIndex(where: { $0.id == runID }) else { throw RuntimeFailure.storageBlocked }
        body(&task.runs[index])
        try putTask(task)
    }

    private func project(_ run: RuntimeRunSnapshot) throws {
        try updateTask(runID: run.id) { agent in
            agent.sessionID = run.providerSessionID ?? agent.sessionID
            agent.processID = run.state.isActive || run.state == .unknown ? run.process?.pid : nil
            if let pid = agent.processID { agent.processIdentity = ProcessIdentity.capture(pid) ?? agent.processIdentity }
            switch run.state {
            case .preparing: agent.state = .preparing
            case .running: agent.state = .running
            case .stopping: agent.state = .stopping
            case .exited: agent.state = .needsReview
            case .failed: agent.state = .failed
            case .interrupted: agent.state = .interrupted
            case .unknown: agent.state = .unknown
            }
            if let cursor = run.claudeResponseCursor {
                agent.claudeResponseCursor = .init(file: cursor.file, sessionID: cursor.sessionID, offset: cursor.offset, identity: cursor.identity)
            }
            agent.experienceNotice = run.responseNotice
            if run.state == .failed || run.state == .unknown { agent.notice = run.responseNotice ?? "실행 결과 미확인 · 자동 재전송하지 않습니다." }
        }
    }
    func importWorkspace(_ source: RuntimeLegacySource) throws {
        if let existing = try workspaceImport() {
            guard existing == source.manifest else { throw RuntimeFailure.storageBlocked }
            return
        }
        guard try workspaceTasks().isEmpty else { throw RuntimeFailure.storageBlocked }
        try transaction(control: false) {
            for task in source.tasks { try putTask(task) }
            try write("INSERT INTO workspace_import VALUES(1, ?)", values: [.blob(try encode(source.manifest))])
        }
    }
    func workspaceImport() throws -> RuntimeLegacyManifest? {
        let manifests: [RuntimeLegacyManifest] = try rows("SELECT payload FROM workspace_import WHERE id=1")
        return manifests.first
    }

    func parallelGroups() throws -> [ParallelWorktreeGroup] {
        let values: [[ParallelWorktreeGroup]] = try rows("SELECT payload FROM parallel_manifest WHERE id=1", limit: 64 * 1024 * 1024)
        return values.first ?? []
    }
    func parallelImport() throws -> RuntimeParallelManifest? {
        let values: [RuntimeParallelManifest] = try rows("SELECT payload FROM parallel_import WHERE id=1")
        return values.first
    }
    func importParallel(_ source: RuntimeParallelSource) throws {
        if let existing = try parallelImport() {
            guard existing == source.manifest else { throw RuntimeFailure.storageBlocked }; return
        }
        guard try workspaceTasks().isEmpty, try parallelGroups().isEmpty, try workspaceImport() == nil else { throw RuntimeFailure.storageBlocked }
        try transaction(control: false) {
            for task in source.tasks { try putTask(task) }
            try write("INSERT INTO parallel_import VALUES(1, ?)", values: [.blob(try encode(source.manifest))])
            try putParallelGroups(source.groups)
        }
    }
    func saveParallelGroups(_ groups: [ParallelWorktreeGroup]) throws {
        try transaction(control: false) { try putParallelGroups(groups) }
    }
    private func putParallelGroups(_ groups: [ParallelWorktreeGroup]) throws {
        for snapshot in groups.flatMap(\.snapshots) where try outputStatus(snapshot.source.runID).coverage == .purged {
            guard snapshot.source.contentUnavailable == true, snapshot.source.response.isEmpty else { throw RuntimeFailure.conflict }
        }
        let data = try encode(groups)
        guard groups.count <= 200, Set(groups.map(\.id)).count == groups.count, data.count <= 64 * 1024 * 1024 else { throw RuntimeFailure.quotaExceeded }
        try write("INSERT INTO parallel_manifest VALUES(1, ?) ON CONFLICT(id) DO UPDATE SET payload=excluded.payload", values: [.blob(data)])
        let revision = try advanceRevision()
        struct Stage: Encodable {
            let id: UUID; let state: ParallelWorktreeState; let integrationPath: String?; let patchHashes: [String]
        }
        struct Event: Encodable { let manifestHash: String; let stages: [Stage] }
        let event = Event(manifestHash: RuntimeParallelSource.hash(data), stages: groups.map {
            Stage(id: $0.id, state: $0.state, integrationPath: $0.integrationPath, patchHashes: $0.snapshots.map(\.patchHash))
        })
        try write("INSERT INTO parallel_events(revision,payload) VALUES(?,?)", values: [.integer(revision), .blob(try encode(event))])
    }

    func approvalRecords() throws -> [RuntimeApprovalRecord] {
        guard try scalar("SELECT count(*) FROM approvals") <= 256,
              try scalar("SELECT COALESCE(SUM(length(payload)), 0) FROM approvals") <= 256 * 1024 else { throw RuntimeFailure.storageBlocked }
        let records: [RuntimeApprovalRecord] = try rows("SELECT payload FROM approvals ORDER BY rowid")
        guard records.count <= 256 else { throw RuntimeFailure.storageBlocked }
        return records
    }
    func appendProviderOutput(runID: UUID, bytes: Data) throws {
        guard !bytes.isEmpty, bytes.count <= 256 * 1024 else { throw RuntimeFailure.quotaExceeded }
        try outputTransaction(runID: runID, byteCount: bytes.count) {
            _ = try advanceRevision()
            for offset in stride(from: 0, to: bytes.count, by: 32_768) {
                _ = try append(.init(kind: .output, runID: runID, stream: .stdout,
                    bytes: bytes.subdata(in: offset..<min(bytes.count, offset + 32_768))))
            }
        }
    }
    func appendTerminal(run: RuntimeRunSnapshot, bytes: Data?, size: RuntimeTerminalSize?, required: Bool) throws {
        guard (bytes?.count ?? 0) <= 256 * 1024 else { throw RuntimeFailure.quotaExceeded }
        try outputTransaction(runID: run.id, byteCount: bytes?.count ?? 0) {
            _ = try advanceRevision()
            try write("UPDATE runs SET payload=?2 WHERE id=?1", values: [.text(run.id.uuidString), .blob(try encode(run))])
            try project(run)
            if let size {
                _ = try append(.init(kind: .output, runID: run.id, terminalSize: size))
            }
            if let bytes {
                for offset in stride(from: 0, to: bytes.count, by: 32_768) {
                    _ = try append(.init(kind: .output, runID: run.id, stream: .stdout,
                        bytes: bytes.subdata(in: offset..<min(bytes.count, offset + 32_768))))
                }
            }
            if required { _ = try append(.init(kind: .output, runID: run.id, terminalClientRequired: true)) }
        }
    }
    func approvalRecord(_ id: UUID) throws -> RuntimeApprovalRecord {
        let records: [RuntimeApprovalRecord] = try rows("SELECT payload FROM approvals WHERE id=?", values: [.text(id.uuidString)])
        guard let record = records.first else { throw RuntimeFailure.notFound }
        return record
    }
    func insertApproval(_ approval: RuntimeApproval) throws {
        try transaction {
            guard try scalar("SELECT count(*) FROM approvals") < 256 else { throw RuntimeFailure.quotaExceeded }
            let bytes = try encode(RuntimeApprovalRecord(approval: approval, receivedAt: Date()))
            // Reserve room for the bounded decision/claim metadata added later.
            guard try scalar("SELECT COALESCE(SUM(length(payload) + 512), 0) FROM approvals") + Int64(bytes.count) + 512 <= 256 * 1024 else { throw RuntimeFailure.quotaExceeded }
            try write("INSERT INTO approvals VALUES(?, ?, ?)", values: [.text(approval.id.uuidString), .text(approval.scope.runID.uuidString),
                .blob(bytes)])
            _ = try advanceRevision()
            _ = try append(.init(kind: .approvalChanged, runID: approval.scope.runID, approvalID: approval.id))
        }
    }
    func claimApproval(_ command: RuntimeCommand, hash: String, record: RuntimeApprovalRecord,
                       digest: String, claimID: UUID) throws -> RuntimeReceipt {
        try transaction {
            guard try scalar("SELECT (SELECT count(*) FROM receipts)+(SELECT count(*) FROM operation_receipts)") < 256 else { throw RuntimeFailure.quotaExceeded }
            var current = try approvalRecord(record.approval.id)
            guard current.approval == record.approval, current.approval.state == .pending else { throw RuntimeFailure.conflict }
            current.approval.state = .decided
            current.commandID = command.commandID; current.claimID = claimID; current.decisionDigest = digest
            current.decisionAllow = command.approvalAnswer?.allow
            try saveApproval(current)
            let revision = try advanceRevision()
            let sequence = try append(.init(kind: .approvalChanged, runID: current.approval.scope.runID, approvalID: current.approval.id))
            let receipt = RuntimeReceipt(commandID: command.commandID, payloadHash: hash, acceptedRevision: revision,
                runID: current.approval.scope.runID, eventSequence: sequence, approvalID: current.approval.id, payloadHashScheme: hashScheme(command), commandKind: command.kind, acceptedServiceEpoch: command.serviceEpoch)
            try write("INSERT INTO receipts VALUES(?, ?, ?)", values: [.text(command.commandID.uuidString),
                .text(receipt.runID.uuidString), .blob(try encode(receipt))])
            return receipt
        }
    }
    func settleApproval(_ id: UUID, delivery: RuntimeReceipt.Delivery) throws -> RuntimeReceipt {
        try transaction {
            var receipt = try self.receipt(id)
            guard let approvalID = receipt.approvalID else { throw RuntimeFailure.invalidScope }
            receipt.delivery = delivery
            receipt.eventSequence = try append(.init(kind: .approvalChanged, runID: receipt.runID, approvalID: approvalID))
            _ = try advanceRevision()
            try write("UPDATE receipts SET payload=?2 WHERE id=?1", values: [.text(id.uuidString), .blob(try encode(receipt))])
            return receipt
        }
    }
    func invalidateApprovals(runID: UUID) throws {
        try transaction {
            for var record in try approvalRecords() where record.approval.scope.runID == runID && record.approval.state == .pending {
                record.approval.state = .invalidated
                try saveApproval(record)
                _ = try advanceRevision()
                _ = try append(.init(kind: .approvalChanged, runID: runID, approvalID: record.approval.id))
            }
        }
    }
    func recoverApprovals() throws {
        for record in try approvalRecords() {
            if record.approval.state == .pending { try invalidateApprovals(runID: record.approval.scope.runID) }
            if let id = record.commandID, try receipt(id).delivery == .dispatching {
                _ = try settleApproval(id, delivery: .unknown)
            }
        }
    }
    private func saveApproval(_ record: RuntimeApprovalRecord) throws {
        try write("UPDATE approvals SET payload=?2 WHERE id=?1", values: [.text(record.approval.id.uuidString), .blob(try encode(record))])
    }

    func events(after: UInt64) throws -> RuntimeEventPage {
        let latest = try sequence()
        guard after <= latest, after < UInt64(Int64.max) else { throw RuntimeFailure.malformed }
        let statement = try prepare("SELECT sequence, payload FROM events WHERE sequence>? ORDER BY sequence LIMIT 64")
        defer { sqlite3_finalize(statement) }
        guard sqlite3_bind_int64(statement, 1, Int64(after)) == SQLITE_OK else { throw RuntimeFailure.storageBlocked }
        var events: [RuntimeEvent] = []
        var budget = 0
        var next = after
        while true {
            let code = sqlite3_step(statement)
            if code == SQLITE_DONE { break }
            guard code == SQLITE_ROW else { throw RuntimeFailure.storageBlocked }
            let bytes = try blob(statement, column: 1)
            // Leave envelope overhead; even base64-encoded output stays below the page bound.
            if budget + bytes.count > 240 * 1024 { break }
            let event = try decode(RuntimeEvent.self, bytes)
            let sequence = UInt64(sqlite3_column_int64(statement, 0))
            guard sequence == next + 1, event.sequence == sequence else { throw RuntimeFailure.storageBlocked }
            events.append(event); budget += bytes.count; next = sequence
        }
        guard !events.isEmpty || after == latest else { throw RuntimeFailure.storageBlocked }
        return RuntimeEventPage(nextSequence: next, events: events, hasMore: next < latest)
    }

    func outputStatus(_ id: UUID) throws -> RuntimeOutputStatus {
        let values: [RuntimeOutputStatus] = try rows("SELECT payload FROM output_status WHERE run_id=?", values: [.text(id.uuidString)])
        if let value = values.first { return value }
        // Journals created before schema 5 have no counter. Read one bounded chunk at a time.
        let statement = try prepare("SELECT payload FROM events WHERE run_id=?")
        defer { sqlite3_finalize(statement) }
        try bind([.text(id.uuidString)], statement)
        var retained: UInt64 = 0
        while true {
            let code = sqlite3_step(statement)
            if code == SQLITE_DONE { break }
            guard code == SQLITE_ROW else { throw RuntimeFailure.storageBlocked }
            let event = try decode(RuntimeEvent.self, blob(statement, column: 0))
            retained += UInt64(event.bytes?.count ?? 0)
        }
        return .init(retainedBytes: retained)
    }
    private func saveOutputStatus(_ id: UUID, _ status: RuntimeOutputStatus) throws {
        try write("INSERT INTO output_status VALUES(?,?) ON CONFLICT(run_id) DO UPDATE SET payload=excluded.payload",
            values: [.text(id.uuidString), .blob(try encode(status))])
    }
    private func hashScheme(_ command: RuntimeCommand) -> RuntimePayloadHashScheme {
        !(command.approvalAnswer?.answers.isEmpty ?? true) || command.terminalInput?.bytes != nil ? .epochKeyed : .sha256
    }
    func ensureSharedStartCapacity() throws {
        try ensureInputCapacity()
        guard try RuntimeSharedWorkspaceLimits.permitsNewRun(
            runCount: Int(scalar("SELECT count(*) FROM runs")),
            receiptCount: Int(scalar("SELECT (SELECT count(*) FROM receipts)+(SELECT count(*) FROM operation_receipts)")),
            approvalCount: Int(scalar("SELECT count(*) FROM approvals")),
            approvalBytes: Int(scalar("SELECT COALESCE(SUM(length(payload) + 512), 0) FROM approvals"))) else {
            throw RuntimeFailure.quotaExceeded
        }
    }
    func ensureInputCapacity() throws {
        guard try storageFootprint() < outputBudget.storageBytes - outputBudget.controlReserveBytes,
              try scalar("SELECT (SELECT count(*) FROM receipts)+(SELECT count(*) FROM operation_receipts)") < 256,
              try !snapshot().runs.contains(where: { $0.outputStatus?.coverage == .partial || $0.outputStatus?.coverage == .unknown }) else {
            throw RuntimeFailure.quotaExceeded
        }
    }
    func storageFootprint() throws -> UInt64 {
        // Conservative physical high-water accounting: include allocated DB pages and the WAL/SHM.
        // Existing free DB pages are not treated as reclaimed filesystem capacity.
        let pages = try scalar("PRAGMA page_count"), pageSize = try scalar("PRAGMA page_size")
        guard pages >= 0, pageSize > 0 else { throw RuntimeFailure.storageBlocked }
        var bytes = UInt64(pages) * UInt64(pageSize)
        for name in ["runtime.sqlite-wal", "runtime.sqlite-shm"] {
            var info = stat()
            if lstat(directory.appendingPathComponent(name).path, &info) == 0 {
                guard info.st_size >= 0 else { throw RuntimeFailure.storageBlocked }
                bytes += UInt64(info.st_size)
            } else if errno != ENOENT { throw RuntimeFailure.storageBlocked }
        }
        return bytes
    }
    private func outputTransaction<T>(runID: UUID, byteCount: Int, _ operation: () throws -> T) throws -> T {
        guard byteCount > 0 else { return try transaction(operation) }
        let status = try outputStatus(runID)
        guard status.coverage != .purged else { throw RuntimeFailure.conflict }
        do {
            guard UInt64(byteCount) <= outputBudget.perRunBytes,
                  status.retainedBytes <= outputBudget.perRunBytes - UInt64(byteCount) else { throw RuntimeFailure.quotaExceeded }
            return try transaction(control: false, operation)
        } catch {
            var loss = status
            loss.coverage = (error as? RuntimeFailure) == .quotaExceeded ? .partial : .unknown
            let (discarded, overflow) = loss.discardedBytes.addingReportingOverflow(UInt64(byteCount))
            guard !overflow else { throw RuntimeFailure.storageBlocked }
            loss.discardedBytes = discarded
            loss.reason = (error as? RuntimeFailure) == .quotaExceeded ? "outputBudgetExceeded" : "outputStorageFailure"
            // Failed output is never acknowledged. If even the reserve cannot persist loss,
            // propagate storageBlocked so the host quarantines all further input.
            try transaction {
                try saveOutputStatus(runID, loss)
                _ = try advanceRevision()
                _ = try append(.init(kind: .output, runID: runID, outputCoverage: loss.coverage))
            }
            throw error
        }
    }
    func purgeOutput(_ command: RuntimeCommand, hash: String) throws -> RuntimeReceipt {
        guard let id = command.runID else { throw RuntimeFailure.malformed }
        return try transaction {
            var run = try self.run(id)
            guard !run.state.isActive, run.state != .unknown else { throw RuntimeFailure.workspaceBusy }
            // Ordinary inputs cannot consume the bounded stop/purge receipt reserve.
            guard try scalar("SELECT (SELECT count(*) FROM receipts)+(SELECT count(*) FROM operation_receipts)") < 512 else { throw RuntimeFailure.quotaExceeded }
            var status = try outputStatus(id)
            guard status.coverage != .purged else { throw RuntimeFailure.conflict }
            let revision = try advanceRevision()
            // Keep the original cursor at every position; a deleted payload is an explicit tombstone.
            let statement = try prepare("SELECT payload FROM events WHERE run_id=? ORDER BY sequence")
            defer { sqlite3_finalize(statement) }
            try bind([.text(id.uuidString)], statement)
            while true {
                let code = sqlite3_step(statement)
                if code == SQLITE_DONE { break }
                guard code == SQLITE_ROW else { throw RuntimeFailure.storageBlocked }
                let event = try decode(RuntimeEvent.self, blob(statement, column: 0))
                guard event.kind == .output else { continue }
                var tombstone = RuntimeEvent(kind: .output, runID: id, outputCoverage: .purged)
                tombstone.sequence = event.sequence
                try write("UPDATE events SET payload=?2 WHERE sequence=?1", values: [.integer(event.sequence), .blob(try encode(tombstone))])
            }
            status.coverage = .purged; status.retainedBytes = 0; status.reason = "explicitPurge"
            status.purgeCommandID = command.commandID; status.checkpoint = .pending
            try saveOutputStatus(id, status)
            run.goal = ""; run.assistantResponse = nil; run.assistantResponseTruncated = nil; run.outputStatus = nil
            run.responseNotice = "터미널 원문 삭제 · 제공자 원문과 외부 사본은 포함하지 않습니다."
            try write("UPDATE runs SET payload=?2 WHERE id=?1", values: [.text(id.uuidString), .blob(try encode(run))])
            var groups = try parallelGroups()
            let relatedReviewPaths = Set(groups.filter { $0.snapshots.contains(where: { $0.source.runID == id }) }
                .flatMap { ($0.integrationPath.map { [$0] } ?? []) + $0.previousIntegrationPaths })
            for var task in try workspaceTasks() {
                task.removeRuntimeOutput(runID: id, dependentRunIDs: relatedReviewPaths.contains(task.workspace) ? Set(task.runs.map(\.id)) : [])
                guard !task.runs.contains(where: { $0.outputContentUnavailable == true && ($0.state.isActive || $0.hasUnresolvedProcess) }) else { throw RuntimeFailure.workspaceBusy }
                try putTask(task)
                for agent in task.runs where agent.outputContentUnavailable == true && agent.id != id {
                    let records: [RuntimeRunSnapshot] = try rows("SELECT payload FROM runs WHERE id=?", values: [.text(agent.id.uuidString)])
                    if var record = records.first {
                        record.goal = ""
                        try write("UPDATE runs SET payload=?2 WHERE id=?1", values: [.text(agent.id.uuidString), .blob(try encode(record))])
                    }
                }
            }
            if groups.contains(where: { $0.snapshots.contains(where: { $0.source.runID == id }) }) {
                for index in groups.indices { groups[index].removeRuntimeOutput(runID: id) }
                let data = try encode(groups)
                try write("UPDATE parallel_manifest SET payload=? WHERE id=1", values: [.blob(data)])
                struct PurgeEvent: Encodable { let purgedRunID: UUID; let manifestHash: String }
                try write("INSERT INTO parallel_events(revision,payload) VALUES(?,?)", values: [.integer(revision),
                    .blob(try encode(PurgeEvent(purgedRunID: id, manifestHash: RuntimeParallelSource.hash(data))))])
            }
            let sequence = try append(.init(kind: .output, runID: id, outputCoverage: .purged))
            let receipt = RuntimeReceipt(commandID: command.commandID, payloadHash: hash, acceptedRevision: revision,
                runID: id, delivery: .observed, eventSequence: sequence, payloadHashScheme: hashScheme(command), commandKind: command.kind, acceptedServiceEpoch: command.serviceEpoch)
            try write("INSERT INTO receipts VALUES(?,?,?)", values: [.text(command.commandID.uuidString), .text(id.uuidString), .blob(try encode(receipt))])
            return receipt
        }
    }
    func checkpointPurgedOutput(_ id: UUID) throws {
        var status = try outputStatus(id)
        guard status.coverage == .purged else { throw RuntimeFailure.invalidScope }
        guard try scalar("PRAGMA secure_delete") == 1 else { throw RuntimeFailure.storageBlocked }
        // Persist the outcome, then checkpoint again so this small bookkeeping write is covered too.
        var log: Int32 = 0, done: Int32 = 0
        let first = sqlite3_wal_checkpoint_v2(database, nil, SQLITE_CHECKPOINT_TRUNCATE, &log, &done)
        status.checkpoint = first == SQLITE_OK ? .complete : .blocked
        try transaction { try saveOutputStatus(id, status) }
        let final = sqlite3_wal_checkpoint_v2(database, nil, SQLITE_CHECKPOINT_TRUNCATE, &log, &done)
        if final != SQLITE_OK, status.checkpoint == .complete {
            status.checkpoint = .blocked
            try transaction { try saveOutputStatus(id, status) }
        }
    }

    private func sequence() throws -> UInt64 {
        let value = try scalar("SELECT COALESCE((SELECT seq FROM sqlite_sequence WHERE name='events'),0)")
        guard value >= 0 else { throw RuntimeFailure.storageBlocked }
        return UInt64(value)
    }
    private func advanceRevision() throws -> UInt64 {
        var meta: Metadata = try one("SELECT payload FROM metadata WHERE id=1")
        guard meta.revision < UInt64(Int64.max) else { throw RuntimeFailure.quotaExceeded }
        meta.revision += 1
        try write("UPDATE metadata SET payload=? WHERE id=1", values: [.blob(try encode(meta))])
        return meta.revision
    }
    private func append(_ value: RuntimeEvent) throws -> UInt64 {
        var event = value
        if let bytes = event.bytes {
            var status = try outputStatus(event.runID)
            guard status.coverage != .purged else { throw RuntimeFailure.conflict }
            status.retainedBytes += UInt64(bytes.count)
            try saveOutputStatus(event.runID, status)
        }
        // BEGIN IMMEDIATE owns the writer lock. Use the AUTOINCREMENT high-water mark
        // (including deleted tails) so the final payload needs only one encode and insert.
        let previous = try sequence()
        guard previous < UInt64(Int64.max) else { throw RuntimeFailure.storageBlocked }
        event.sequence = previous + 1
        try write("INSERT INTO events(sequence, run_id, payload) VALUES(?, ?, ?)",
            values: [.integer(event.sequence), .text(event.runID.uuidString), .blob(try encode(event))])
        return event.sequence
    }
    private func transaction<T>(control: Bool = true, _ operation: () throws -> T) throws -> T {
        try protectFiles()
        try sql("BEGIN IMMEDIATE")
        transactionWriteBytes = 0
        var committed = false
        defer { transactionWriteBytes = nil; if !committed { try? sql("ROLLBACK") } }
        let result = try operation()
        try protectFiles()
        // Include a conservative WAL allowance for pending payloads, B-tree/index/metadata pages.
        // DB page_count alone does not include future WAL frames of updates to existing pages.
        guard try storageFootprint() + (transactionWriteBytes ?? 0) <= outputBudget.storageBytes - (control ? 0 : outputBudget.controlReserveBytes) else { throw RuntimeFailure.quotaExceeded }
        try sql("COMMIT")
        committed = true
        return result
    }
    private func protectFiles() throws {
        try validateStorageIdentity()
        for name in ["", "runtime.sqlite", "runtime.sqlite-wal", "runtime.sqlite-shm"] {
            // The entries must be regular files; lstat below validates their actual type.
            // An explicit hint avoids Foundation querying metadata just to build the URL.
            var url = name.isEmpty ? directory : directory.appendingPathComponent(name, isDirectory: false)
            var info = stat()
            if lstat(url.path, &info) != 0 {
                guard !name.isEmpty, errno == ENOENT else { throw RuntimeFailure.storageBlocked }
                continue
            }
            guard info.st_uid == getuid(), info.st_nlink == 1 || name.isEmpty,
                  (info.st_mode & S_IFMT) == (name.isEmpty ? S_IFDIR : S_IFREG),
                  info.st_mode & 0o077 == 0 else { throw RuntimeFailure.storageBlocked }
            if name.isEmpty || name == "runtime.sqlite" {
                let identity = StorageIdentity(device: info.st_dev, inode: info.st_ino)
                if let expected = storageIdentities[name] {
                    guard identity == expected else { throw RuntimeFailure.storageBlocked }
                } else { storageIdentities[name] = identity }
            }
            if !name.isEmpty, info.st_mode & 0o7777 != 0o600 {
                guard chmod(url.path, 0o600) == 0 else { throw RuntimeFailure.storageBlocked }
            }
            // Recheck the filesystem on every transaction, including recreated WAL/SHM.
            // Rewriting already-correct protection adds synchronous metadata I/O to commits.
            url.removeCachedResourceValue(forKey: .isExcludedFromBackupKey)
            if try url.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup != true {
                var values = URLResourceValues(); values.isExcludedFromBackup = true
                try url.setResourceValues(values)
                url.removeCachedResourceValue(forKey: .isExcludedFromBackupKey)
                guard try url.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true else {
                    throw RuntimeFailure.storageBlocked
                }
            }
        }
    }
    private func validateStorageIdentity() throws {
        // WAL/SHM may be recreated by SQLite; the directory and main DB must stay bound.
        for (name, expected) in storageIdentities {
            let url = name.isEmpty ? directory : directory.appendingPathComponent(name, isDirectory: false)
            var info = stat()
            guard lstat(url.path, &info) == 0,
                  StorageIdentity(device: info.st_dev, inode: info.st_ino) == expected,
                  info.st_uid == getuid(), info.st_nlink == 1 || name.isEmpty,
                  (info.st_mode & S_IFMT) == (name.isEmpty ? S_IFDIR : S_IFREG),
                  info.st_mode & 0o077 == 0 else { throw RuntimeFailure.storageBlocked }
        }
    }
    private func sql(_ sql: String) throws {
        try validateStorageIdentity()
        guard database != nil, sqlite3_exec(database, sql, nil, nil, nil) == SQLITE_OK else { throw RuntimeFailure.storageBlocked }
    }
    private func prepare(_ sql: String) throws -> OpaquePointer {
        try validateStorageIdentity()
        var statement: OpaquePointer?
        guard database != nil, sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
            sqlite3_finalize(statement); throw RuntimeFailure.storageBlocked
        }
        return statement
    }
    private func bind(_ values: [Value], _ statement: OpaquePointer) throws {
        for (index, value) in values.enumerated() {
            let code: Int32
            switch value {
            case .text(let text):
                code = text.withCString { sqlite3_bind_text(statement, Int32(index + 1), $0, Int32(text.utf8.count), runtimeTransient) }
            case .blob(let data):
                code = data.withUnsafeBytes { sqlite3_bind_blob(statement, Int32(index + 1), $0.baseAddress, Int32(data.count), runtimeTransient) }
            case .integer(let integer):
                guard integer <= UInt64(Int64.max) else { throw RuntimeFailure.quotaExceeded }
                code = sqlite3_bind_int64(statement, Int32(index + 1), Int64(integer))
            }
            guard code == SQLITE_OK else { throw RuntimeFailure.storageBlocked }
        }
    }
    private func write(_ sql: String, values: [Value]) throws {
        if transactionWriteBytes != nil {
            transactionWriteBytes! += 16_384 + values.reduce(UInt64(0)) { total, value in
                switch value {
                case .text(let text): return total + UInt64(text.utf8.count)
                case .blob(let data): return total + UInt64(data.count)
                case .integer: return total + 8
                }
            }
        }
        let statement = try prepare(sql)
        defer { sqlite3_finalize(statement) }
        try bind(values, statement)
        guard sqlite3_step(statement) == SQLITE_DONE else { throw RuntimeFailure.storageBlocked }
    }
    private func scalar(_ sql: String) throws -> Int64 {
        let statement = try prepare(sql)
        defer { sqlite3_finalize(statement) }
        guard sqlite3_step(statement) == SQLITE_ROW else { throw RuntimeFailure.storageBlocked }
        return sqlite3_column_int64(statement, 0)
    }
    private func text(_ sql: String) throws -> String {
        let statement = try prepare(sql)
        defer { sqlite3_finalize(statement) }
        guard sqlite3_step(statement) == SQLITE_ROW, let bytes = sqlite3_column_text(statement, 0) else { throw RuntimeFailure.storageBlocked }
        return String(cString: bytes)
    }
    private func rows<T: Decodable>(_ sql: String, values: [Value] = [], limit: Int = RuntimeLimits.maxPayload) throws -> [T] {
        let statement = try prepare(sql)
        defer { sqlite3_finalize(statement) }
        try bind(values, statement)
        var result: [T] = []
        while true {
            let code = sqlite3_step(statement)
            if code == SQLITE_DONE { return result }
            guard code == SQLITE_ROW else { throw RuntimeFailure.storageBlocked }
            result.append(try decode(T.self, blob(statement, column: 0, limit: limit)))
        }
    }
    private func one<T: Decodable>(_ sql: String) throws -> T {
        let values: [T] = try rows(sql)
        guard values.count == 1, let value = values.first else { throw RuntimeFailure.storageBlocked }
        return value
    }
    private func blob(_ statement: OpaquePointer, column: Int32, limit: Int = RuntimeLimits.maxPayload) throws -> Data {
        let count = Int(sqlite3_column_bytes(statement, column))
        guard count > 0, count <= limit, let bytes = sqlite3_column_blob(statement, column) else {
            throw RuntimeFailure.storageBlocked
        }
        return Data(bytes: bytes, count: count)
    }
    private func encode<T: Encodable>(_ value: T) throws -> Data {
        do { return try JSONEncoder().encode(value) } catch { throw RuntimeFailure.storageBlocked }
    }
    private func decode<T: Decodable>(_ type: T.Type, _ data: Data) throws -> T {
        do { return try JSONDecoder().decode(type, from: data) } catch { throw RuntimeFailure.storageBlocked }
    }
}
