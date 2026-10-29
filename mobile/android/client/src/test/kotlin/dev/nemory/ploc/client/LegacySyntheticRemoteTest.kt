package dev.nemory.ploc.client

import java.io.IOException
import java.util.UUID
import kotlinx.coroutines.runBlocking
import org.junit.Assert.*
import org.junit.Test

class LegacySyntheticRemoteTest {
    private val pin = "a".repeat(64)
    private fun frame() = RuntimeCodec.decodeFrame(javaClass.classLoader!!.getResourceAsStream("client-state.json")!!.use { it.readBytes() })
    private fun client(host: RuntimeTransport, store: PendingCommandStore = InMemoryPendingCommandStore()) = RuntimeClient(host,
        pendingStore = store, binding = RuntimeBinding.authenticated(pin))
    @Test fun legacyNonsecretApprovalInterruptAndStartPreserveTheAuthenticatedSyntheticContract() = runBlocking {
        val host = SyntheticRuntimeTransport(frame()); var posts = 0
        val client = client(object : RuntimeTransport by host { override suspend fun send(command: ByteArray): ByteArray { posts++; return host.send(command) } })
        client.connect()
        assertEquals(LinkState.CONNECTED, client.state.value.link)
        assertEquals(RuntimeClientMode.LEGACY_SYNTHETIC_REMOTE, client.state.value.mode)
        assertTrue(client.state.value.canStartTask); assertTrue(client.state.value.canRespond); assertTrue(client.state.value.canInterrupt)
        val approval = client.state.value.frame!!.approvals.single()
        assertTrue(client.canAnswer(approval)); client.answer(approval, true)
        assertNull(client.state.value.pendingCommandID)
        client.interrupt(client.state.value.frame!!.snapshot.runs.single())
        assertNull(client.state.value.pendingCommandID)
        client.startTask("LAN 합성 요청")
        assertNull(client.state.value.pendingCommandID); assertEquals(3, posts)
        assertEquals(2, client.state.value.frame!!.snapshot.runs.size)
    }
    @Test fun oldLegacyHostCannotReceiveQuestionAnswers() = runBlocking {
        val frame = frame().let { it.copy(approvals = it.approvals.map { a -> a.copy(questions = listOf(InputQuestion("secret", "합성 질문", secret = true))) }) }
        val host = SyntheticRuntimeTransport(frame); var posts = 0
        val client = client(object : RuntimeTransport by host { override suspend fun send(command: ByteArray): ByteArray { posts++; return host.send(command) } })
        client.connect(); assertFalse(client.canAnswer(frame.approvals.single()))
        client.answer(frame.approvals.single(), true, mapOf("secret" to "not sent"))
        assertEquals(0, posts)
    }
    @Test fun legacyPendingSurvivesRecreationAndCannotBeAdoptedBySharedMode() = runBlocking {
        val initial = frame(); var current = initial; val host = SyntheticRuntimeTransport(initial)
        var posts = 0; var queries = 0
        val transport = object : RuntimeTransport by host {
            override suspend fun readState() = RuntimeCodec.encodeFrame(current)
            override suspend fun send(command: ByteArray): ByteArray { posts++; host.send(command); throw IOException("lost") }
            override suspend fun receipt(commandID: UUID): ByteArray { queries++; return host.receipt(commandID) }
        }
        val store = InMemoryPendingCommandStore(); val first = client(transport, store); first.connect(); first.interrupt(initial.snapshot.runs.single())
        assertNotNull(store.load()); assertEquals("legacySyntheticRemote", store.load()!!.mode)
        current = initial.copy(access = WorkspaceAccess("sharedWorkspace", "새 공유", UUID.randomUUID(), listOf("read", "respond", "interrupt")),
            handshake = initial.handshake.copy(capabilities = initial.handshake.capabilities + listOf("sharedWorkspace", "receiptHashSchemesV1")))
        val changed = client(transport, store); changed.connect()
        assertEquals(LinkState.BLOCKED, changed.state.value.link); assertNotNull(store.load()); assertEquals(0, queries)
        current = RuntimeCodec.decodeFrame(host.readState())
        val restored = client(transport, store); restored.connect()
        assertNull(store.load()); assertEquals(1, queries); assertEquals(1, posts)
    }
    @Test fun advertisedHashSchemesRequireFullReceiptMetadataInLegacyMode() = runBlocking {
        val frame = frame().let { it.copy(handshake = it.handshake.copy(capabilities = it.handshake.capabilities + "receiptHashSchemesV1")) }
        val host = SyntheticRuntimeTransport(frame); val client = client(host)
        client.connect(); client.interrupt(frame.snapshot.runs.single())
        assertNotNull("Advertised metadata must not fall back to the old SHA-only receipt", client.state.value.pendingCommandID)
        assertEquals(LinkState.BLOCKED, client.state.value.link)
    }
}
