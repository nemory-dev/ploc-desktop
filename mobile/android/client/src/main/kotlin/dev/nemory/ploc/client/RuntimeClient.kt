package dev.nemory.ploc.client

import java.time.Instant
import java.util.UUID
import java.util.concurrent.atomic.AtomicLong
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.TimeoutCancellationException
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.withTimeout
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive

/** Logical host operations, not a public raw app-server or HTTP endpoint.
 * AuthenticatedRuntimeTransport uses pinned TLS and device grants; SyntheticRuntimeTransport is offline. */
interface RuntimeTransport {
    fun invalidatePendingRequests() { }
    suspend fun readState(): ByteArray
    suspend fun events(after: Long): ByteArray
    suspend fun sendShared(command: ByteArray, accessGeneration: UUID): ByteArray = send(command)
    suspend fun send(command: ByteArray): ByteArray
    suspend fun receipt(commandID: UUID): ByteArray
}
enum class LinkState { DISCONNECTED, CONNECTING, CONNECTED, RECONCILING, BLOCKED }
data class ClientState(
    val link: LinkState = LinkState.DISCONNECTED,
    val frame: ClientFrame? = null,
    val busy: Boolean = false,
    val problem: ClientProblem? = null,
    val pendingCommandID: UUID? = null,
    val lastReceipt: Receipt? = null,
    val outputs: Map<UUID, String> = emptyMap(),
    val outputPartial: Boolean = false,
    val lastReadAt: Instant? = null,
    val readVersion: Long = 0,
    val pendingRecoveryBlocked: Boolean = false,
    val lastWireCode: String? = null,
    val syntheticBinding: Boolean = true,
) {
    val canMutate: Boolean get() = link == LinkState.CONNECTED && !busy && pendingCommandID == null && !pendingRecoveryBlocked
    val mode: RuntimeClientMode get() = clientMode(frame, syntheticBinding)
    val isShared: Boolean get() = mode == RuntimeClientMode.SHARED_WORKSPACE
    val canStartTask: Boolean get() = canMutate && mode in setOf(RuntimeClientMode.OFFLINE_SYNTHETIC, RuntimeClientMode.LEGACY_SYNTHETIC_REMOTE)
    val canRespond: Boolean get() = canMutate && controlContract && permits("respond")
    val canInterrupt: Boolean get() = canMutate && controlContract && permits("interrupt")
    private val controlContract: Boolean get() = mode != RuntimeClientMode.UNKNOWN && (!isShared || frame?.handshake?.capabilities?.contains("receiptHashSchemesV1") == true)
    fun permits(action: String): Boolean = frame?.let { value ->
        if (value.access == null) "syntheticExecution" in value.handshake.capabilities
        else value.access.mode == "sharedWorkspace" && "sharedWorkspace" in value.handshake.capabilities &&
            "read" in value.access.actions && action in value.access.actions
    } == true
    val outputText: String get() = outputs.values.joinToString("\n")
}

private fun clientMode(frame: ClientFrame?, synthetic: Boolean): RuntimeClientMode {
    frame ?: return RuntimeClientMode.UNKNOWN
    if (frame.access != null) return if (frame.access.mode == "sharedWorkspace") RuntimeClientMode.SHARED_WORKSPACE else RuntimeClientMode.UNKNOWN
    if ("syntheticExecution" !in frame.handshake.capabilities) return RuntimeClientMode.UNKNOWN
    return if (synthetic) RuntimeClientMode.OFFLINE_SYNTHETIC else RuntimeClientMode.LEGACY_SYNTHETIC_REMOTE
}

class RuntimeClient(private val transport: RuntimeTransport, private val now: () -> Instant = Instant::now,
    private val pendingStore: PendingCommandStore = InMemoryPendingCommandStore(),
    private val binding: RuntimeBinding = RuntimeBinding.synthetic(),
) {
    private val mutable = MutableStateFlow(ClientState(syntheticBinding = binding.synthetic))
    val state = mutable.asStateFlow()
    private val mutex = Mutex()
    private val generation = AtomicLong()
    private var cursor = 0L
    private var outputBytes = linkedMapOf<UUID, ByteArray>()
    private var pending: PendingCommandRecord? = null
    private var pendingLoaded = false
    private var cleanupConfirmed = false
    private val supportedMethods = setOf("item/commandExecution/requestApproval", "item/fileChange/requestApproval",
        "item/permissions/requestApproval", "item/tool/requestUserInput")

    suspend fun connect() = reconcile(showConnection = true)

    /** A poll is a skipped read when another operation owns the client, never a queued intent. */
    suspend fun poll() {
        if (mutable.value.link == LinkState.BLOCKED) return
        reconcile(showConnection = false)
    }

    private suspend fun reconcile(showConnection: Boolean) {
        if (!mutex.tryLock()) return
        val token = generation.get()
        try {
            if (token != generation.get()) return
            if (showConnection) mutable.update { it.copy(link = if (it.frame == null) LinkState.CONNECTING else LinkState.RECONCILING) }
            mutable.update { it.copy(busy = true) }
            try {
                withTimeout(5_000) {
                    loadPending()
                    if (cleanupConfirmed) {
                        pending?.let { record ->
                            if (record.hostFingerprint != binding.hostFingerprint) throw ProtocolProblem(ClientProblem.HOST_CHANGED)
                            clearPending(record)
                        }
                        checkGeneration(token)
                        mutable.update { it.copy(link = LinkState.DISCONNECTED, problem = if (cleanupConfirmed) ClientProblem.PENDING_CLEANUP else null) }
                        return@withTimeout
                    }
                    refresh(token)
                    pending?.let { record ->
                        verifyBinding(record, mutable.value.frame!!)
                        if (cleanupConfirmed) clearPending(record) else {
                            val receipt = RuntimeCodec.decodeReceipt(transport.receipt(record.commandID))
                            checkGeneration(token)
                            acceptReceipt(record, receipt)
                        }
                    }
                    checkGeneration(token)
                    mutable.update { it.copy(link = LinkState.CONNECTED, lastReadAt = now(), readVersion = it.readVersion + 1,
                        problem = if (cleanupConfirmed) ClientProblem.PENDING_CLEANUP else if (it.pendingCommandID != null) ClientProblem.OUTCOME_UNKNOWN else null) }
                }
            } catch (error: Exception) { handleError(error, token) }
            finally { mutable.update { it.copy(busy = false) } }
        } finally { mutex.unlock() }
    }

    /** Invalidates an in-flight read immediately; queued/background writes cannot follow it. */
    fun disconnect() {
        generation.incrementAndGet()
        transport.invalidatePendingRequests()
        mutable.update { it.copy(link = LinkState.DISCONNECTED, problem = null) }
    }

    suspend fun discardPendingAfterMacCheck() {
        if (!mutex.tryLock()) return
        try {
            pendingStore.discard(); pending = null; cleanupConfirmed = false; pendingLoaded = true
            mutable.update { it.copy(pendingCommandID = null, pendingRecoveryBlocked = false, problem = null) }
        } finally { mutex.unlock() }
    }

    fun canAnswer(request: Approval): Boolean {
        val current = mutable.value
        val frame = current.frame ?: return false
        return current.canRespond && (request.questions.isEmpty() || frame.access == null && binding.synthetic || "receiptHashSchemesV1" in frame.handshake.capabilities) && frame.approvals.contains(request) && scopeMatches(frame, request) &&
            request.scope.method in supportedMethods && now().isBefore(request.expiryInstant())
    }

    suspend fun answer(request: Approval, allow: Boolean, answers: Map<String, String> = emptyMap()) = mutate { token, frame ->
        requireAction(frame, "respond")
        if (request.questions.isNotEmpty() && !(binding.synthetic && frame.access == null) && "receiptHashSchemesV1" !in frame.handshake.capabilities) throw ProtocolProblem(ClientProblem.INCOMPATIBLE)
        val current = frame.approvals.firstOrNull { it.id == request.id }
        if (current != request || !scopeMatches(frame, request)) throw ProtocolProblem(ClientProblem.STALE_APPROVAL)
        if (!now().isBefore(request.expiryInstant())) throw ProtocolProblem(ClientProblem.EXPIRED_APPROVAL)
        if (request.scope.method !in supportedMethods || (allow && !request.canAllow)) throw ProtocolProblem(ClientProblem.UNSUPPORTED)
        if (allow && request.questions.isNotEmpty()) {
            if (answers.keys != request.questions.map { it.id }.toSet() || answers.values.any { it.isBlank() || it.toByteArray().size > 16_384 }) {
                throw ProtocolProblem(ClientProblem.QUESTIONS_REQUIRED)
            }
        } else if (answers.isNotEmpty()) throw ProtocolProblem(ClientProblem.QUESTIONS_REQUIRED)
        send(token, frame.command("answerApproval").copy(runID = request.scope.runID, approvalAnswer = ApprovalAnswer(request.id, request.scope, allow, answers)))
    }

    suspend fun interrupt(selected: RunSnapshot) = mutate { token, frame ->
        requireAction(frame, "interrupt")
        val run = frame.snapshot.runs.firstOrNull { it.id == selected.id && it.generation == selected.generation }
        if (run?.isActive != true) throw ProtocolProblem(ClientProblem.STALE_APPROVAL)
        send(token, frame.command("interruptRun").copy(runID = run.id))
    }

    suspend fun startTask(goal: String) = mutate { token, frame ->
        if (clientMode(frame, binding.synthetic) !in setOf(RuntimeClientMode.OFFLINE_SYNTHETIC, RuntimeClientMode.LEGACY_SYNTHETIC_REMOTE)) throw ProtocolProblem(ClientProblem.UNSUPPORTED)
        val input = goal.trim()
        if (input.isEmpty() || input.toByteArray().size > 4096 || input.contains('\u0000')) throw ProtocolProblem(ClientProblem.INVALID_GOAL)
        if (frame.snapshot.runs.any { it.isActive || it.isUncertain }) throw ProtocolProblem(ClientProblem.ACTIVE_RUN)
        if (frame.snapshot.runs.size >= RuntimeCodec.MAX_RUNS) throw ProtocolProblem(ClientProblem.HISTORY_LIMIT)
        send(token, frame.command("startTask").copy(startTask = StartTask(input)))
    }

    private suspend fun mutate(operation: suspend (Long, ClientFrame) -> Unit) {
        // A second tap is not a queued intent: a fast completed run must not make it a new execution.
        if (!mutex.tryLock()) return
        try {
            val token = generation.get()
            if (mutable.value.link != LinkState.CONNECTED || mutable.value.pendingCommandID != null || mutable.value.pendingRecoveryBlocked) {
                mutable.update { it.copy(problem = if (it.pendingCommandID != null) ClientProblem.OUTCOME_UNKNOWN else ClientProblem.DISCONNECTED) }
                return
            }
            mutable.update { it.copy(busy = true, problem = null) }
            try { withTimeout(5_000) {
                val frame = refresh(token); operation(token, frame)
                mutable.update { it.copy(lastReadAt = now(), readVersion = it.readVersion + 1) }
            } }
            catch (error: Exception) { handleError(error, token) }
            finally { mutable.update { it.copy(busy = false) } }
        } finally {
            mutex.unlock()
        }
    }

    private suspend fun send(token: Long, command: RuntimeCommand) {
        checkGeneration(token)
        val frame = mutable.value.frame ?: throw ProtocolProblem(ClientProblem.DISCONNECTED)
        val encoded = RuntimeCodec.encodeCommand(command)
        if (encoded.size > minOf(frame.handshake.maxPayload, 65_000)) throw ProtocolProblem(ClientProblem.REQUEST_TOO_LARGE)
        val keyed = !binding.synthetic && command.approvalAnswer?.answers?.isNotEmpty() == true
        if (keyed && "receiptHashSchemesV1" !in frame.handshake.capabilities) throw ProtocolProblem(ClientProblem.INCOMPATIBLE)
        val record = PendingCommandRecord(hostFingerprint = binding.hostFingerprint, storageID = command.storageID,
            workspaceID = command.workspaceID, commandID = command.commandID, payloadHashScheme = if (keyed) "epochKeyed" else "sha256",
            payloadHash = if (keyed) null else RuntimeCodec.commandHash(command), runID = command.runID, kind = command.kind,
            approvalID = command.approvalAnswer?.approvalID, serviceEpochAtSend = command.serviceEpoch, mode = clientMode(frame, binding.synthetic).storageValue)
        record.validate()
        pending = record
        mutable.update { it.copy(pendingCommandID = record.commandID) }
        try { pendingStore.save(record) }
        catch (error: CancellationException) { throw error }
        catch (_: Exception) { pendingLoaded = false; mutable.update { it.copy(pendingRecoveryBlocked = true) }; throw ProtocolProblem(ClientProblem.PENDING_STORAGE) }
        currentCoroutineContext().ensureActive()
        checkGeneration(token)
        val response = frame.access?.let { transport.sendShared(encoded, it.generation) } ?: transport.send(encoded)
        val receipt = RuntimeCodec.decodeReceipt(response)
        checkGeneration(token)
        acceptReceipt(record, receipt)
        refresh(token)
    }

    private suspend fun loadPending() {
        if (pendingLoaded) return
        try {
            pending = pendingStore.load()?.also { it.validate() }
            pendingLoaded = true
            mutable.update { it.copy(pendingCommandID = pending?.commandID, pendingRecoveryBlocked = false) }
            if (pending != null && pending!!.hostFingerprint != binding.hostFingerprint) throw ProtocolProblem(ClientProblem.HOST_CHANGED)
        } catch (error: CancellationException) { throw error }
        catch (error: ProtocolProblem) { throw error }
        catch (_: Exception) { mutable.update { it.copy(pendingRecoveryBlocked = true) }; throw ProtocolProblem(ClientProblem.PENDING_STORAGE) }
    }
    private fun verifyBinding(record: PendingCommandRecord, frame: ClientFrame) {
        if (record.hostFingerprint != binding.hostFingerprint || record.storageID != frame.snapshot.storageID || record.workspaceID != frame.snapshot.workspaceID ||
            record.mode != clientMode(frame, binding.synthetic).storageValue)
            throw ProtocolProblem(ClientProblem.HOST_CHANGED)
    }
    private suspend fun acceptReceipt(record: PendingCommandRecord, receipt: Receipt) {
        verifyBinding(record, mutable.value.frame!!)
        val allowLegacySHA = binding.synthetic || clientMode(mutable.value.frame, binding.synthetic) == RuntimeClientMode.LEGACY_SYNTHETIC_REMOTE &&
            "receiptHashSchemesV1" !in mutable.value.frame!!.handshake.capabilities
        requireProtocol(record.matches(receipt, allowLegacySHA))
        val terminal = receipt.delivery in setOf("written", "observed", "notDispatched")
        mutable.update { it.copy(lastReceipt = receipt, problem = if (terminal) null else ClientProblem.OUTCOME_UNKNOWN) }
        if (terminal) { cleanupConfirmed = true; clearPending(record) }
    }
    private suspend fun clearPending(record: PendingCommandRecord) {
        try { pendingStore.clear(record.commandID) }
        catch (error: CancellationException) { throw error }
        catch (_: Exception) { cleanupConfirmed = true; mutable.update { it.copy(problem = ClientProblem.PENDING_CLEANUP) }; return }
        pending = null; cleanupConfirmed = false
        mutable.update { it.copy(pendingCommandID = null, problem = null) }
    }
    private fun requireAction(frame: ClientFrame, action: String) {
        if (!mutable.value.permits(action)) throw ProtocolProblem(ClientProblem.ACCESS_CHANGED)
        if (clientMode(frame, binding.synthetic) == RuntimeClientMode.UNKNOWN || frame.access != null && "receiptHashSchemesV1" !in frame.handshake.capabilities)
            throw ProtocolProblem(ClientProblem.INCOMPATIBLE)
    }

    private suspend fun refresh(token: Long): ClientFrame {
        val candidate = RuntimeCodec.decodeFrame(transport.readState())
        checkGeneration(token)
        if (candidate.handshake.protocolMajor != 1 || candidate.handshake.schemaMajor !in setOf(1, 4, 5, 6) ||
            !candidate.handshake.capabilities.containsAll(listOf("snapshots", "events", "receipts"))) throw ProtocolProblem(ClientProblem.INCOMPATIBLE)
        val access = candidate.access
        if (access != null && (access.mode != "sharedWorkspace" || "sharedWorkspace" !in candidate.handshake.capabilities)) throw ProtocolProblem(ClientProblem.INCOMPATIBLE)
        if (access != null && "read" !in access.actions) throw ProtocolProblem(ClientProblem.ACCESS_CHANGED)
        if (access == null && "syntheticExecution" !in candidate.handshake.capabilities) throw ProtocolProblem(ClientProblem.INCOMPATIBLE)
        if (access != null && "receiptHashSchemesV1" !in candidate.handshake.capabilities) throw ProtocolProblem(ClientProblem.INCOMPATIBLE)
        pending?.let { verifyBinding(it, candidate) }
        val prior = mutable.value.frame?.snapshot
        if (prior != null && (prior.storageID != candidate.snapshot.storageID || prior.workspaceID != candidate.snapshot.workspaceID)) {
            throw ProtocolProblem(ClientProblem.HOST_CHANGED)
        }
        // A storage ID prevents accidental data adoption; it is not host authentication.
        if (candidate.snapshot.eventSequence < cursor) throw ProtocolProblem(ClientProblem.EVENT_GAP)
        var next = cursor
        val staged = LinkedHashMap(outputBytes)
        var partial = mutable.value.outputPartial
        val purged = candidate.snapshot.runs.filter { it.outputStatus?.coverage == "purged" }.map { it.id }.toMutableSet()
        staged.keys.retainAll(candidate.snapshot.runs.map { it.id }.toSet())
        purged.forEach(staged::remove)
        forgetOutputs(purged)
        partial = partial || candidate.snapshot.runs.any { it.outputStatus?.coverage in setOf("partial", "unknown") }
        var pages = 0
        while (next < candidate.snapshot.eventSequence) {
            if (++pages > 256) throw ProtocolProblem(ClientProblem.EVENT_GAP)
            val page = RuntimeCodec.decodeEvents(transport.events(next))
            checkGeneration(token)
            if (page.events.isEmpty() || page.events.first().sequence != next + 1 || page.nextSequence != page.events.last().sequence ||
                page.events.zipWithNext().any { (a, b) -> b.sequence != a.sequence + 1 }) throw ProtocolProblem(ClientProblem.EVENT_GAP)
            for (event in page.events.takeWhile { it.sequence <= candidate.snapshot.eventSequence }) {
                if (event.kind == "output" && event.outputCoverage != null) {
                    requireProtocol(candidate.snapshot.runs.any { it.id == event.runID })
                    if (event.outputCoverage == "purged") { staged.remove(event.runID); purged.add(event.runID); forgetOutputs(setOf(event.runID)) }
                    else if (event.outputCoverage != "complete") partial = true
                }
                if (event.kind == "output" && event.bytes != null && event.runID !in purged) {
                    requireProtocol(candidate.snapshot.runs.any { it.id == event.runID })
                    requireProtocol(event.stream in listOf("stdout", "stderr"))
                    val bytes = (staged[event.runID] ?: byteArrayOf()) + RuntimeCodec.outputBytes(event)
                    staged[event.runID] = bytes.takeLastBytes(128 * 1024)
                    partial = partial || bytes.size > 128 * 1024
                    while (staged.values.sumOf { it.size } > 512 * 1024) { staged.remove(staged.keys.first()); partial = true }
                }
                next = event.sequence
            }
            if (next < candidate.snapshot.eventSequence && !page.hasMore) throw ProtocolProblem(ClientProblem.EVENT_GAP)
        }
        checkGeneration(token)
        outputBytes = staged; cursor = next
        mutable.update { it.copy(frame = candidate, outputs = staged.mapValues { entry -> entry.value.decodeToString() }, outputPartial = partial) }
        return candidate
    }

    private fun forgetOutputs(ids: Set<UUID>) {
        if (ids.isEmpty()) return
        ids.forEach(outputBytes::remove)
        mutable.update { it.copy(outputs = it.outputs.filterKeys { id -> id !in ids }) }
    }

    private fun scopeMatches(frame: ClientFrame, approval: Approval): Boolean {
        val scope = approval.scope
        return approval.state == "pending" && scope.storageID == frame.snapshot.storageID && scope.workspaceID == frame.snapshot.workspaceID &&
            scope.serviceEpoch == frame.handshake.serviceEpoch && frame.snapshot.runs.any {
                it.id == scope.runID && it.generation == scope.runGeneration && it.isActive
            }
    }
    private fun ClientFrame.command(kind: String) = RuntimeCommand(UUID.randomUUID(), kind, snapshot.storageID,
        handshake.serviceEpoch, snapshot.workspaceID, snapshot.revision)
    private fun checkGeneration(token: Long) {
        if (generation.get() != token) throw ProtocolProblem(ClientProblem.DISCONNECTED)
    }
    private suspend fun handleError(error: Exception, token: Long, allowAuthoritativeRejection: Boolean = true) {
        if (token != generation.get()) return
        if (error is CancellationException && error !is TimeoutCancellationException) throw error
        val wire = (error as? RuntimeWireException)?.wireError
        val record = pending
        if (allowAuthoritativeRejection && wire != null && record != null && !binding.synthetic && wire.commandID == record.commandID && wire.effectiveAcceptance == "rejectedBeforeCommit") {
            val frame = mutable.value.frame
            if (frame != null) {
                // Error envelopes do not carry a storage ID. Re-read the authenticated
                // binding before clearing; a stale frame cannot prove the error's store.
                try {
                    verifyBinding(record, frame)
                    refresh(token)
                    checkGeneration(token)
                } catch (refreshError: Exception) {
                    handleError(refreshError, token, allowAuthoritativeRejection = false)
                    return
                }
                cleanupConfirmed = true
                clearPending(record)
                mutable.update { it.copy(lastWireCode = wire.code, lastReadAt = now(), readVersion = it.readVersion + 1,
                    problem = if (cleanupConfirmed) ClientProblem.PENDING_CLEANUP else wireProblem(wire),
                    link = if (wire.code == "storageBlocked") LinkState.BLOCKED else LinkState.CONNECTED) }
                return
            }
        }
        val cause = (error as? ProtocolProblem)?.reason ?: if (wire != null) wireProblem(wire) else ClientProblem.TRANSPORT
        val blocked = wire != null || cause in setOf(ClientProblem.AUTHENTICATION, ClientProblem.INVALID_DATA, ClientProblem.INCOMPATIBLE,
            ClientProblem.HOST_CHANGED, ClientProblem.EVENT_GAP, ClientProblem.ACCESS_CHANGED, ClientProblem.PENDING_STORAGE, ClientProblem.STORAGE_BLOCKED)
        val reason = if (cleanupConfirmed) ClientProblem.PENDING_CLEANUP else if (blocked) cause else if (mutable.value.pendingCommandID != null) ClientProblem.OUTCOME_UNKNOWN else cause
        mutable.update { it.copy(problem = reason, lastWireCode = wire?.code, link = if (blocked) LinkState.BLOCKED else if (cause == ClientProblem.TRANSPORT) LinkState.DISCONNECTED else it.link) }
    }
    private fun wireProblem(wire: RuntimeWireError): ClientProblem = when (wire.code) {
        "staleRevision", "staleEpoch" -> ClientProblem.STALE_APPROVAL
        "accessChanged", "invalidScope" -> ClientProblem.ACCESS_CHANGED
        "storageBlocked" -> ClientProblem.STORAGE_BLOCKED
        "quotaExceeded" -> ClientProblem.QUOTA_EXCEEDED
        "alreadyDecided" -> ClientProblem.ALREADY_DECIDED
        "unsupported" -> ClientProblem.UNSUPPORTED
        else -> ClientProblem.OUTCOME_UNKNOWN
    }
    private fun requireProtocol(condition: Boolean) { if (!condition) throw ProtocolProblem() }
    private fun ByteArray.takeLastBytes(count: Int) = if (size <= count) this else copyOfRange(size - count, size)
}
