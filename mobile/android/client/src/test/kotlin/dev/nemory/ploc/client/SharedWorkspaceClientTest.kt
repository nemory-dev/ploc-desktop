package dev.nemory.ploc.client

import java.util.UUID
import kotlinx.coroutines.runBlocking
import org.junit.Assert.*
import org.junit.Test

class SharedWorkspaceClientTest {
    private fun shared() = RuntimeCodec.decodeFrame(javaClass.classLoader!!.getResourceAsStream("shared-workspace-state.json")!!.use { it.readBytes() })
    @Test fun readOnlyCannotAnswerAndSharedNeverStarts() = runBlocking {
        val frame = shared().let { it.copy(access = it.access!!.copy(actions = listOf("read"))) }
        val host = SyntheticRuntimeTransport(frame)
        var sends = 0
        val client = RuntimeClient(object : RuntimeTransport by host {
            override suspend fun send(command: ByteArray): ByteArray { sends++; return host.send(command) }
        })
        client.connect()
        assertEquals(LinkState.CONNECTED, client.state.value.link)
        assertFalse("Read-only must not respond", client.canAnswer(frame.approvals.single()))
        client.startTask("must stay on Mac")
        client.interrupt(frame.snapshot.runs.single())
        assertEquals(0, sends)
    }
    @Test fun remoteQuestionWithoutHashSchemeCapabilityCannotBeAnswered() = runBlocking {
        val frame = shared().let { it.copy(handshake = it.handshake.copy(capabilities = it.handshake.capabilities - "receiptHashSchemesV1")) }
        val client = RuntimeClient(SyntheticRuntimeTransport(frame))
        client.connect()
        assertFalse("Do not compare a host HMAC to a local SHA", client.canAnswer(frame.approvals.single()))
    }
    @Test fun typedErrorsAreDecodedBeforeFrame() {
        try { RuntimeCodec.decodeFrame("""{"error":{"code":"storageBlocked","acceptance":"uncertain"}}""".encodeToByteArray()); fail("error expected") }
        catch (error: Exception) { assertEquals("RuntimeWireException", error.javaClass.simpleName) }
    }
    @Test fun purgeSnapshotRemovesPreviouslyCachedOutput() = runBlocking {
        var bytes = RuntimeCodec.encodeFrame(shared())
        val host = SyntheticRuntimeTransport(shared())
        val client = RuntimeClient(object : RuntimeTransport by host { override suspend fun readState() = bytes })
        client.connect()
        assertTrue(client.state.value.outputs.values.any { it.isNotEmpty() })
        bytes = bytes.decodeToString().replace("\"outputStatus\":null", "\"outputStatus\":{\"coverage\":\"purged\",\"retainedBytes\":0,\"discardedBytes\":64}").encodeToByteArray()
        client.poll()
        assertTrue("Purge must erase the local cache even without new events", client.state.value.outputs.isEmpty())
    }
    @Test fun coverageTombstoneErasesCacheWithoutOutputBytes() = runBlocking {
        val original = shared()
        var current = original
        val host = SyntheticRuntimeTransport(original)
        val transport = object : RuntimeTransport by host {
            override suspend fun readState() = RuntimeCodec.encodeFrame(current)
            override suspend fun events(after: Long): ByteArray = if (after == 0L) host.events(after) else
                """{"nextSequence":2,"hasMore":false,"events":[{"sequence":2,"kind":"output","runID":"${original.snapshot.runs.single().id}","outputCoverage":"purged"}]}""".encodeToByteArray()
        }
        val client = RuntimeClient(transport); client.connect()
        assertTrue(client.state.value.outputText.isNotEmpty())
        current = current.copy(snapshot = current.snapshot.copy(eventSequence = 2))
        client.poll()
        assertEquals(LinkState.CONNECTED, client.state.value.link)
        assertTrue(client.state.value.outputs.isEmpty())
    }
    @Test fun unrecognizedTypedReadErrorBlocksInputUntilSuccessfulRefresh() = runBlocking {
        val frame = RuntimeCodec.decodeFrame(javaClass.classLoader!!.getResourceAsStream("client-state.json")!!.use { it.readBytes() })
        var failRead = false
        val host = SyntheticRuntimeTransport(frame)
        val client = RuntimeClient(object : RuntimeTransport by host {
            override suspend fun readState() = if (failRead) """{"error":{"code":"future","acceptance":"rejectedBeforeCommit"}}""".encodeToByteArray() else host.readState()
        })
        client.connect(); assertTrue(client.state.value.canMutate)
        failRead = true; client.poll()
        assertFalse("An unrecognized error is uncertain", client.state.value.canMutate)
        failRead = false; client.connect(); assertTrue(client.state.value.canMutate)
    }

    @Test fun trustedPurgeErasesCacheEvenIfLaterEventFetchFails() = runBlocking {
        var frame = shared()
        var failed = false
        val host = SyntheticRuntimeTransport(frame)
        val client = RuntimeClient(object : RuntimeTransport by host {
            override suspend fun readState() = RuntimeCodec.encodeFrame(frame)
            override suspend fun events(after: Long): ByteArray { if (failed) throw java.io.IOException("offline"); return host.events(after) }
        })
        client.connect(); assertTrue(client.state.value.outputText.isNotEmpty())
        frame = frame.copy(snapshot = frame.snapshot.copy(eventSequence = 2,
            runs = frame.snapshot.runs.map { it.copy(outputStatus = OutputStatus("purged")) }))
        failed = true; client.poll()
        assertTrue("A later read failure must not keep already purged text", client.state.value.outputs.isEmpty())
    }



}
