package dev.nemory.ploc.client

import java.io.IOException
import java.util.UUID
import kotlinx.coroutines.*
import kotlinx.coroutines.test.*
import org.junit.Assert.*
import org.junit.Test

@OptIn(ExperimentalCoroutinesApi::class)
class PendingRecoveryTest {
    private val pin = "a".repeat(64)
    private fun shared() = RuntimeCodec.decodeFrame(javaClass.classLoader!!.getResourceAsStream("shared-workspace-state.json")!!.use { it.readBytes() })
    private class Host(var frame: ClientFrame) : RuntimeTransport {
        var posts = 0; var queries = 0; var lose = false; var error: RuntimeWireError? = null
        var receiptTransform: (Receipt) -> Receipt = { it }
        var receipt: Receipt? = null
        override suspend fun readState() = RuntimeCodec.encodeFrame(frame)
        override suspend fun events(after: Long) = RuntimeCodec.encodeEvents(EventPage(1, listOf(RuntimeEvent(1, "runChanged", frame.snapshot.runs.single().id)), false))
        override suspend fun send(command: ByteArray): ByteArray {
            posts++
            val cmd = RuntimeCodec.decodeCommand(command)
            error?.let { return """{"error":{"code":"${it.code}","commandID":"${it.commandID ?: cmd.commandID}","acceptance":"${it.acceptance}"}}""".encodeToByteArray() }
            receipt = Receipt(cmd.commandID, if (cmd.approvalAnswer?.answers?.isNotEmpty() == true) "c".repeat(64) else RuntimeCodec.commandHash(cmd), 2,
                cmd.runID!!, "observed", 1, cmd.approvalAnswer?.approvalID,
                if (cmd.approvalAnswer?.answers?.isNotEmpty() == true) "epochKeyed" else "sha256", cmd.kind, cmd.serviceEpoch)
            if (lose) throw IOException("lost reply")
            return RuntimeCodec.encodeReceipt(receiptTransform(receipt!!))
        }
        override suspend fun receipt(commandID: UUID): ByteArray {
            queries++
            return receipt?.let { RuntimeCodec.encodeReceipt(receiptTransform(it)) } ?: """{"error":{"code":"notFound","acceptance":"uncertain"}}""".encodeToByteArray()
        }
    }
    private fun client(host: RuntimeTransport, store: PendingCommandStore, fingerprint: String = pin) = RuntimeClient(host,
        pendingStore = store, binding = RuntimeBinding.authenticated(fingerprint))
    @Test fun lostSecretReplyRestoresOnlyTheSameReceiptIdAcrossEpochs() = runTest {
        val host = Host(shared()).apply { lose = true }; val store = InMemoryPendingCommandStore()
        val first = client(host, store); first.connect(); first.answer(host.frame.approvals.single(), true, mapOf("secret" to "NEVER_PERSIST_THIS"))
        val record = store.load()!!
        assertNull(record.payloadHash); assertEquals("epochKeyed", record.payloadHashScheme)
        assertFalse(PendingRecordCodec.encode(record).decodeToString().contains("NEVER_PERSIST_THIS"))
        host.frame = host.frame.copy(handshake = host.frame.handshake.copy(serviceEpoch = UUID.randomUUID()))
        val restored = client(host, store); restored.connect()
        assertEquals(1, host.posts); assertEquals(1, host.queries); assertNull(store.load())
        assertEquals(record.commandID, restored.state.value.lastReceipt!!.commandID)
    }
    @Test fun storageFailureAndStopDuringSaveBothPreventPost() = runTest {
        val host = Host(shared())
        val failed = object : PendingCommandStore by InMemoryPendingCommandStore() {
            override suspend fun save(record: PendingCommandRecord) { throw IOException("full") }
        }
        val one = client(host, failed); one.connect(); one.interrupt(host.frame.snapshot.runs.single())
        assertEquals(0, host.posts); assertEquals(ClientProblem.PENDING_STORAGE, one.state.value.problem)
        val entered = CompletableDeferred<Unit>(); val release = CompletableDeferred<Unit>(); val memory = InMemoryPendingCommandStore()
        val gated = object : PendingCommandStore by memory {
            override suspend fun save(record: PendingCommandRecord) { memory.save(record); entered.complete(Unit); withContext(NonCancellable) { release.await() } }
        }
        val two = client(host, gated); two.connect()
        val job = launch { two.interrupt(host.frame.snapshot.runs.single()) }; entered.await(); two.disconnect(); job.cancel(); release.complete(Unit); job.join()
        assertEquals(0, host.posts); assertNotNull(memory.load())
    }
    @Test fun onlyMatchingAuthoritativePrecommitRejectionClearsPending() = runTest {
        for ((code, acceptance, wrongID, clears) in listOf(
            Rejection("accessChanged", "rejectedBeforeCommit", false, true), Rejection("storageBlocked", "uncertain", false, false),
            Rejection("future", "rejectedBeforeCommit", false, false), Rejection("staleRevision", "rejectedBeforeCommit", true, false))) {
            val host = Host(shared()).apply { error = RuntimeWireError(code, if (wrongID) UUID.randomUUID() else null, acceptance) }
            val store = InMemoryPendingCommandStore(); val client = client(host, store); client.connect(); client.interrupt(host.frame.snapshot.runs.single())
            assertEquals(clears, store.load() == null); assertEquals(1, host.posts)
            if (!clears) assertNotNull(client.state.value.pendingCommandID)
        }
    }
    private data class Rejection(val code: String, val acceptance: String, val wrongID: Boolean, val clears: Boolean)
    @Test fun wrongTupleMissingSchemeAndUnknownDeliveryKeepPending() = runTest {
        val transforms: List<(Receipt) -> Receipt> = listOf(
            { it.copy(commandID = UUID.randomUUID()) }, { it.copy(runID = UUID.randomUUID()) },
            { it.copy(approvalID = UUID.randomUUID()) }, { it.copy(acceptedServiceEpoch = UUID.randomUUID()) },
            { it.copy(commandKind = "interruptRun") }, { it.copy(payloadHashScheme = null) },
            { it.copy(delivery = "unknown") }, { it.copy(delivery = "dispatching") })
        for (transform in transforms) {
            val host = Host(shared()).apply { receiptTransform = transform }; val store = InMemoryPendingCommandStore()
            val client = client(host, store); client.connect(); client.answer(host.frame.approvals.single(), true, mapOf("secret" to "secret"))
            assertNotNull(store.load()); assertNotNull(client.state.value.pendingCommandID); assertEquals(1, host.posts)
        }
    }
    @Test fun clearFailureHasDistinctStatusAndRetryDoesOnlyClear() = runTest {
        val memory = InMemoryPendingCommandStore(); var fail = true
        val store = object : PendingCommandStore by memory {
            override suspend fun clear(commandID: UUID) { if (fail) throw IOException("clear"); memory.clear(commandID) }
        }
        val host = Host(shared()); val client = client(host, store); client.connect(); client.interrupt(host.frame.snapshot.runs.single())
        assertEquals(ClientProblem.PENDING_CLEANUP, client.state.value.problem); assertNotNull(client.state.value.lastReceipt)
        fail = false; client.connect()
        assertNull(store.load()); assertEquals(1, host.posts); assertEquals(0, host.queries)
    }
    @Test fun anotherHostOrStorageCannotAdoptPendingAndNeverReposts() = runTest {
        val host = Host(shared()).apply { lose = true }; val store = InMemoryPendingCommandStore()
        val first = client(host, store); first.connect(); first.interrupt(host.frame.snapshot.runs.single())
        val other = client(host, store, "b".repeat(64)); other.connect()
        assertEquals(LinkState.BLOCKED, other.state.value.link); assertEquals(0, host.queries)
        host.frame = host.frame.copy(snapshot = host.frame.snapshot.copy(storageID = UUID.randomUUID()))
        val changed = client(host, store); changed.connect()
        assertEquals(LinkState.BLOCKED, changed.state.value.link); assertEquals(0, host.queries); assertEquals(1, host.posts); assertNotNull(store.load())
    }
    @Test fun notFoundAndAuthenticationKeepRecord() = runTest {
        val host = Host(shared()).apply { lose = true }; val store = InMemoryPendingCommandStore()
        val first = client(host, store); first.connect(); first.interrupt(host.frame.snapshot.runs.single())
        host.receipt = null
        val restored = client(host, store); restored.connect(); assertNotNull(store.load()); assertEquals(1, host.posts)
        val denied = client(object : RuntimeTransport by host { override suspend fun readState(): ByteArray { throw ProtocolProblem(ClientProblem.AUTHENTICATION) } }, store)
        denied.connect(); assertEquals(ClientProblem.AUTHENTICATION, denied.state.value.problem); assertNotNull(store.load()); assertEquals(1, host.posts)
    }
    @Test fun twoConcurrentTapsHaveAtMostOnePost() = runTest {
        val host = Host(shared()); val memory = InMemoryPendingCommandStore(); val entered = CompletableDeferred<Unit>(); val release = CompletableDeferred<Unit>()
        val store = object : PendingCommandStore by memory { override suspend fun save(record: PendingCommandRecord) { memory.save(record); entered.complete(Unit); release.await() } }
        val client = client(host, store); client.connect()
        val first = launch { client.interrupt(host.frame.snapshot.runs.single()) }; entered.await()
        client.interrupt(host.frame.snapshot.runs.single()); release.complete(Unit); first.join()
        assertEquals(1, host.posts)
    }
    @Test fun confirmedCleanupRetryDoesNotNeedAnotherNetworkRead() = runTest {
        val memory = InMemoryPendingCommandStore(); var failClear = true
        val store = object : PendingCommandStore by memory {
            override suspend fun clear(commandID: UUID) { if (failClear) throw IOException("clear"); memory.clear(commandID) }
        }
        val host = Host(shared()); var reads = 0; var offline = false
        val transport = object : RuntimeTransport by host {
            override suspend fun readState(): ByteArray { reads++; if (offline) throw IOException("offline"); return host.readState() }
        }
        val client = client(transport, store); client.connect(); client.interrupt(host.frame.snapshot.runs.single())
        val before = reads; assertNotNull(memory.load())
        offline = true; failClear = false; client.connect()
        assertNull("Already confirmed recovery requires only a local clear", memory.load())
        assertEquals(before, reads); assertEquals(1, host.posts)
    }
    @Test fun accessRevocationDuringScopeRefreshPreventsAllPosts() = runTest {
        val host = Host(shared()); val client = client(host, InMemoryPendingCommandStore()); client.connect()
        val approval = host.frame.approvals.single()
        host.frame = host.frame.copy(access = host.frame.access!!.copy(actions = listOf("read"), generation = UUID.randomUUID()))
        client.answer(approval, true, mapOf("secret" to "secret"))
        client.interrupt(host.frame.snapshot.runs.single())
        assertEquals(0, host.posts)
    }

    @Test fun authoritativeRejectionCannotClearAfterStoreChangesOrRefreshLosesAuthentication() = runTest {
        for (changedStore in listOf(true, false)) {
            val host = Host(shared()).apply { error = RuntimeWireError("invalidScope", acceptance = "rejectedBeforeCommit") }
            var afterPost = false
            val transport = object : RuntimeTransport by host {
                override suspend fun sendShared(command: ByteArray, accessGeneration: UUID): ByteArray = send(command)
                override suspend fun send(command: ByteArray): ByteArray {
                    afterPost = true
                    if (changedStore) host.frame = host.frame.copy(snapshot = host.frame.snapshot.copy(storageID = UUID.randomUUID()))
                    return host.send(command)
                }
                override suspend fun readState(): ByteArray {
                    if (afterPost && !changedStore) throw ProtocolProblem(ClientProblem.AUTHENTICATION)
                    return host.readState()
                }
            }
            val store = InMemoryPendingCommandStore(); val client = client(transport, store)
            client.connect(); client.interrupt(host.frame.snapshot.runs.single())
            assertNotNull("A stale frame is not proof that an error came from the pending store", store.load())
            assertEquals(LinkState.BLOCKED, client.state.value.link)
            assertEquals(if (changedStore) ClientProblem.HOST_CHANGED else ClientProblem.AUTHENTICATION, client.state.value.problem)
        }
    }

}
