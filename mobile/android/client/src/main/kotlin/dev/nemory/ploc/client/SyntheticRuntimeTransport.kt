package dev.nemory.ploc.client

import java.time.Instant
import java.util.Base64
import java.util.UUID
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock

/** In-memory test host only. No socket, process, filesystem write, provider login, or model call. */
class SyntheticRuntimeTransport(initial: ClientFrame, private val now: () -> Instant = Instant::now) : RuntimeTransport {
    private val mutex = Mutex()
    private var frame = initial
    private val receipts = mutableMapOf<UUID, Receipt>()
    private val hashes = mutableMapOf<UUID, String>()
    private val events = mutableListOf<RuntimeEvent>()
    init {
        require(initial.snapshot.eventSequence == 1L && initial.snapshot.runs.isNotEmpty())
        events += RuntimeEvent(1, "output", initial.snapshot.runs.first().id, stream = "stdout",
            bytes = Base64.getEncoder().encodeToString("합성 작업 출력을 불러왔습니다. 실제 CLI는 실행하지 않았습니다.\n".toByteArray()))
    }
    override suspend fun readState(): ByteArray = mutex.withLock { RuntimeCodec.encodeFrame(frame) }
    override suspend fun events(after: Long): ByteArray = mutex.withLock {
        if (after < 0 || after > frame.snapshot.eventSequence) throw ProtocolProblem()
        val page = events.filter { it.sequence > after }.take(16)
        RuntimeCodec.encodeEvents(EventPage(page.lastOrNull()?.sequence ?: after, page, (page.lastOrNull()?.sequence ?: after) < frame.snapshot.eventSequence))
    }
    override suspend fun receipt(commandID: UUID): ByteArray = mutex.withLock {
        RuntimeCodec.encodeReceipt(receipts[commandID] ?: throw ProtocolProblem(ClientProblem.OUTCOME_UNKNOWN))
    }
    override suspend fun send(command: ByteArray): ByteArray = mutex.withLock {
        val request = RuntimeCodec.decodeCommand(command)
        val hash = RuntimeCodec.commandHash(request)
        receipts[request.commandID]?.let {
            if (hashes[request.commandID] != hash) throw ProtocolProblem()
            return@withLock RuntimeCodec.encodeReceipt(it)
        }
        val snapshot = frame.snapshot
        if (request.storageID != snapshot.storageID || request.workspaceID != snapshot.workspaceID || request.serviceEpoch != frame.handshake.serviceEpoch ||
            request.expectedRevision != snapshot.revision) throw ProtocolProblem(ClientProblem.STALE_APPROVAL)
        val runID: UUID
        when (request.kind) {
            "answerApproval" -> {
                val answer = request.approvalAnswer ?: throw ProtocolProblem()
                val approval = frame.approvals.firstOrNull { it.id == answer.approvalID } ?: throw ProtocolProblem(ClientProblem.STALE_APPROVAL)
                if (request.runID != approval.scope.runID || approval.scope != answer.scope || approval.state != "pending" || !now().isBefore(approval.expiryInstant())) throw ProtocolProblem(ClientProblem.STALE_APPROVAL)
                runID = approval.scope.runID
                frame = frame.copy(approvals = frame.approvals.filterNot { it.id == approval.id })
            }
            "interruptRun" -> {
                val run = snapshot.runs.firstOrNull { it.id == request.runID && it.isActive } ?: throw ProtocolProblem()
                runID = run.id
                frame = frame.copy(snapshot = snapshot.copy(runs = snapshot.runs.map { if (it.id == run.id) it.copy(state = "interrupted") else it }),
                    approvals = frame.approvals.filterNot { it.scope.runID == run.id })
            }
            "startTask" -> {
                if (snapshot.runs.any { it.isActive || it.isUncertain }) throw ProtocolProblem(ClientProblem.ACTIVE_RUN)
                if (snapshot.runs.size >= RuntimeCodec.MAX_RUNS) throw ProtocolProblem(ClientProblem.HISTORY_LIMIT)
                val goal = request.startTask?.goal?.takeIf { it.isNotBlank() && it.toByteArray().size <= 4096 } ?: throw ProtocolProblem()
                val run = RunSnapshot(UUID.randomUUID(), UUID.randomUUID(), request.commandID, goal, "exited", exitCode = 0)
                runID = run.id
                frame = frame.copy(snapshot = snapshot.copy(runs = listOf(run) + snapshot.runs))
                append(RuntimeEvent(0, "output", runID, stream = "stdout", bytes = Base64.getEncoder().encodeToString(
                    "합성 응답: 요청을 기록했습니다. 모델 호출과 파일 변경은 없습니다.\n".toByteArray())))
            }
            else -> throw ProtocolProblem(ClientProblem.UNSUPPORTED)
        }
        append(RuntimeEvent(0, "runChanged", runID, state = frame.snapshot.runs.first { it.id == runID }.state))
        frame = frame.copy(snapshot = frame.snapshot.copy(revision = snapshot.revision + 1, eventSequence = events.last().sequence))
        val receipt = Receipt(request.commandID, hash, frame.snapshot.revision, runID, "observed", frame.snapshot.eventSequence)
        receipts[request.commandID] = receipt; hashes[request.commandID] = hash
        RuntimeCodec.encodeReceipt(receipt)
    }
    private fun append(event: RuntimeEvent) { events += event.copy(sequence = events.last().sequence + 1) }
}
