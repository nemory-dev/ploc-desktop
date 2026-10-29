package dev.nemory.ploc.client

import java.io.IOException
import java.time.Instant
import java.util.UUID
import kotlinx.coroutines.async
import kotlinx.coroutines.runBlocking
import org.junit.Assert.*
import org.junit.Test

class RuntimeClientTest {
    private val now = Instant.parse("2026-10-25T00:00:00Z")
    private fun fixture(): String = checkNotNull(javaClass.getResource("/client-state.json")).readText()
    private fun frame() = RuntimeCodec.decodeFrame(fixture().encodeToByteArray())
    private fun host(frame: ClientFrame = frame()) = SyntheticRuntimeTransport(frame, now = { now })

    @Test fun typedWireIdAndSwiftReferenceDateArePreserved() {
        val original = frame().approvals.single()
        val stringId = RuntimeCodec.decodeFrame(fixture().replace("\"wireID\": 0", "\"wireID\": \"0\"").encodeToByteArray())
        assertNotEquals(original.scope.wireID, stringId.approvals.single().scope.wireID)
        assertEquals(WireId.Number(0), original.scope.wireID)
        assertEquals(Instant.ofEpochSecond(1_978_307_200), original.expiryInstant())
        val encoded = RuntimeCodec.encodeFrame(frame())
        assertEquals(frame(), RuntimeCodec.decodeFrame(encoded))
    }

    @Test fun malformedAndOversizedFramesFailClosed() {
        expectProblem { RuntimeCodec.decodeFrame("{}".encodeToByteArray()) }
        expectProblem { RuntimeCodec.decodeFrame(ByteArray(1_048_577)) }
        expectProblem { RuntimeCodec.decodeFrame(fixture().replace("\"eventSequence\": 1", "\"eventSequence\": -1").encodeToByteArray()) }
        expectProblem { RuntimeCodec.decodeFrame(fixture().replace("\"wireID\": 0", "\"wireID\": true").encodeToByteArray()) }
        expectProblem { RuntimeCodec.decodeFrame(fixture().replace("\"revision\": 1", "\"revision\": 9223372036854775808").encodeToByteArray()) }
    }

    @Test fun connectAndReconnectNeverSendCommands() = runBlocking {
        val transport = CountingTransport(host())
        val client = RuntimeClient(transport, now = { now })
        client.connect()
        assertEquals(LinkState.CONNECTED, client.state.value.link)
        assertEquals("합성 작업", client.state.value.frame!!.snapshot.runs.single().goal)
        client.disconnect()
        assertFalse(client.state.value.canMutate)
        client.connect()
        assertEquals(0, transport.sends)
        assertEquals(2, transport.reads)
    }

    @Test fun doubleApprovalConsumesOneDecision() = runBlocking {
        val transport = CountingTransport(host())
        val client = RuntimeClient(transport, now = { now })
        client.connect()
        val request = client.state.value.frame!!.approvals.single()
        val a = async { client.answer(request, true) }
        val b = async { client.answer(request, true) }
        a.await(); b.await()
        assertEquals(1, transport.sends)
        assertTrue(client.state.value.frame!!.approvals.isEmpty())
    }

    @Test fun changedScopeOrExpiredApprovalCannotBeSent() = runBlocking {
        val original = frame().approvals.single()
        val variants = listOf(
            original.copy(scope = original.scope.copy(serviceEpoch = UUID.randomUUID())),
            original.copy(scope = original.scope.copy(runGeneration = UUID.randomUUID())),
            original.copy(scope = original.scope.copy(targetHash = "b".repeat(64))),
            original.copy(expiresAt = 1.0),
            original.copy(scope = original.scope.copy(method = "unknown/request")),
        )
        for (request in variants) {
            val transport = CountingTransport(host(frame().copy(approvals = listOf(request))))
            val client = RuntimeClient(transport, now = { now })
            client.connect()
            client.answer(original, true)
            assertEquals(0, transport.sends)
            assertNotNull(client.state.value.problem)
        }
    }

    @Test fun disconnectBlocksApprovalAndKeepsReadOnlySnapshot() = runBlocking {
        val transport = CountingTransport(host())
        val client = RuntimeClient(transport, now = { now })
        client.connect()
        val original = client.state.value.frame!!.approvals.single()
        client.disconnect()
        client.answer(original, true)
        assertEquals(0, transport.sends)
        assertNotNull(client.state.value.frame)
        assertFalse(client.state.value.canMutate)
    }

    @Test fun missingAndExtraQuestionAnswersAreRejected() = runBlocking {
        val request = frame().approvals.single().let { approval ->
            approval.copy(scope = approval.scope.copy(method = "item/tool/requestUserInput"),
                questions = listOf(InputQuestion("q", "합성 답변", secret = true)))
        }
        val transport = CountingTransport(host(frame().copy(approvals = listOf(request))))
        val client = RuntimeClient(transport, now = { now })
        client.connect()
        client.answer(request, true)
        client.answer(request, true, mapOf("q" to " "))
        client.answer(request, true, mapOf("q" to "synthetic", "other" to "extra"))
        assertEquals(0, transport.sends)
        client.answer(request, true, mapOf("q" to "synthetic secret"))
        assertEquals(1, transport.sends)
        assertFalse(client.state.value.toString().contains("synthetic secret"))
    }

    @Test fun lostReplyIsReconciledByReceiptWithoutResend() = runBlocking {
        val transport = CountingTransport(host(), loseNextReply = true)
        val client = RuntimeClient(transport, now = { now })
        client.connect()
        client.answer(client.state.value.frame!!.approvals.single(), true)
        assertNotNull(client.state.value.pendingCommandID)
        assertEquals(1, transport.sends)
        client.connect()
        assertEquals(1, transport.sends)
        assertEquals(1, transport.receiptQueries)
        assertNull(client.state.value.pendingCommandID)
        assertTrue(client.state.value.frame!!.approvals.isEmpty())
    }

    @Test fun storageReplacementBlocksOldCommandAndSnapshotAdoption() = runBlocking {
        val transport = CountingTransport(host())
        val client = RuntimeClient(transport, now = { now })
        client.connect()
        val prior = client.state.value.frame!!
        transport.delegate = host(prior.copy(snapshot = prior.snapshot.copy(storageID = UUID.randomUUID())))
        client.connect()
        assertEquals(LinkState.BLOCKED, client.state.value.link)
        assertEquals(prior.snapshot.storageID, client.state.value.frame!!.snapshot.storageID)
        client.answer(prior.approvals.single(), true)
        assertEquals(0, transport.sends)
    }

    @Test fun incompatibleProtocolBlocksMutation() = runBlocking {
        val transport = CountingTransport(host(frame().let { it.copy(handshake = it.handshake.copy(protocolMajor = 999)) }))
        val client = RuntimeClient(transport, now = { now })
        client.connect()
        assertEquals(LinkState.BLOCKED, client.state.value.link)
        assertFalse(client.state.value.canMutate)
        assertEquals(0, transport.sends)
    }

    @Test fun stopThenNewTaskAndOutputUseScopedCommands() = runBlocking {
        val transport = CountingTransport(host())
        val client = RuntimeClient(transport, now = { now })
        client.connect()
        client.startTask("같은 작업 중복 시작")
        assertEquals(0, transport.sends)
        client.interrupt(client.state.value.frame!!.snapshot.runs.single())
        assertEquals("interrupted", client.state.value.frame!!.snapshot.runs.single().state)
        client.startTask("새 합성 작업")
        assertEquals(2, transport.sends)
        assertTrue(client.state.value.frame!!.snapshot.runs.any { it.goal == "새 합성 작업" })
        assertTrue(client.state.value.outputText.contains("합성"))
    }

    @Test fun malformedOutputIsNotAnEmptySuccess() {
        val runID = frame().snapshot.runs.single().id
        val output = EventPage(1, listOf(RuntimeEvent(1, "output", runID, stream = "stdout")), false)
        expectProblem { RuntimeCodec.decodeEvents(RuntimeCodec.encodeEvents(output)) }
    }

    @Test fun unknownRunStateBlocksNewWorkAndApproval() = runBlocking {
        val frame = frame().let { it.copy(snapshot = it.snapshot.copy(runs = it.snapshot.runs.map { r -> r.copy(state = "futureState") })) }
        val transport = CountingTransport(host(frame))
        val client = RuntimeClient(transport, now = { now })
        client.connect()
        assertFalse(client.canAnswer(frame.approvals.single()))
        client.answer(frame.approvals.single(), true)
        client.startTask("합성")
        assertEquals(0, transport.sends)
    }

    @Test fun disconnectDuringRefreshPreventsTheDelayedWrite() = runBlocking {
        val base = CountingTransport(host())
        val gate = ReadGate(base)
        val client = RuntimeClient(gate, now = { now })
        client.connect()
        val request = client.state.value.frame!!.approvals.single()
        gate.hold = true
        val pending = async { client.answer(request, true) }
        gate.entered.await()
        client.disconnect()
        gate.release.complete(Unit)
        pending.await()
        assertEquals(LinkState.DISCONNECTED, client.state.value.link)
        assertEquals(0, base.sends)
    }

    @Test fun missingReceiptDoesNotAuthorizeAResend() = runBlocking {
        val delegate = host()
        val transport = CountingTransport(object : RuntimeTransport by delegate {
            override suspend fun send(command: ByteArray): ByteArray = throw IOException("synthetic transport dropped before reply")
            override suspend fun receipt(commandID: UUID): ByteArray = throw IOException("synthetic receipt unavailable")
        })
        val client = RuntimeClient(transport, now = { now })
        client.connect()
        val request = client.state.value.frame!!.approvals.single()
        client.answer(request, true)
        client.connect()
        client.answer(request, true)
        assertEquals(1, transport.sends)
        assertNotNull(client.state.value.pendingCommandID)
        assertFalse(client.state.value.canMutate)
    }

    @Test fun eventGapBlocksInputAndDoesNotAdvanceIntoAnEmptyPage() = runBlocking {
        val delegate = host()
        val transport = CountingTransport(object : RuntimeTransport by delegate {
            override suspend fun events(after: Long) = RuntimeCodec.encodeEvents(EventPage(after, emptyList(), false))
        })
        val client = RuntimeClient(transport, now = { now })
        client.connect()
        assertEquals(LinkState.BLOCKED, client.state.value.link)
        assertEquals(ClientProblem.EVENT_GAP, client.state.value.problem)
        assertEquals(0, transport.sends)
    }

    @Test fun expiredApprovalCannotBeAnswered() = runBlocking {
        val request = frame().approvals.single().copy(expiresAt = 1.0)
        val transport = CountingTransport(host(frame().copy(approvals = listOf(request))))
        val client = RuntimeClient(transport, now = { now })
        client.connect()
        assertFalse(client.canAnswer(request))
        client.answer(request, true)
        assertEquals(ClientProblem.EXPIRED_APPROVAL, client.state.value.problem)
        assertEquals(0, transport.sends)
    }

    @Test fun validUtf8SplitAcrossEventsIsPreserved() = runBlocking {
        val bytes = "한글 합성".encodeToByteArray()
        val original = frame()
        val delegate = host(original.copy(snapshot = original.snapshot.copy(eventSequence = 1)))
        val transport = object : RuntimeTransport by delegate {
            override suspend fun readState() = RuntimeCodec.encodeFrame(original.copy(snapshot = original.snapshot.copy(eventSequence = 2)))
            override suspend fun events(after: Long): ByteArray {
                val runID = original.snapshot.runs.single().id
                val events = listOf(
                    RuntimeEvent(1, "output", runID, stream = "stdout", bytes = java.util.Base64.getEncoder().encodeToString(bytes.copyOfRange(0, 1))),
                    RuntimeEvent(2, "output", runID, stream = "stdout", bytes = java.util.Base64.getEncoder().encodeToString(bytes.copyOfRange(1, bytes.size))),
                )
                return RuntimeCodec.encodeEvents(EventPage(2, events.filter { it.sequence > after }, false))
            }
        }
        val client = RuntimeClient(transport, now = { now })
        client.connect()
        assertEquals("한글 합성", client.state.value.outputText)
    }

    @Test fun negotiatedCommandBudgetIsCheckedBeforeDispatch() = runBlocking {
        val original = frame()
        val transport = CountingTransport(host(original.copy(handshake = original.handshake.copy(maxPayload = 16))))
        val client = RuntimeClient(transport, now = { now })
        client.connect()
        client.answer(client.state.value.frame!!.approvals.single(), true)
        assertEquals(0, transport.sends)
        assertNull(client.state.value.pendingCommandID)
    }
    @Test fun outputBudgetsRemainBoundedAcrossLongRunHistory() = runBlocking {
        val initial = frame()
        val runs = List(5) { initial.snapshot.runs.single().copy(id = UUID.randomUUID()) }
        val output = runs.flatMap { run -> List(3) { part ->
            run.id to ByteArray(if (part < 2) 65_536 else 1024) { 'x'.code.toByte() }
        } }.mapIndexed { index, (runID, bytes) -> RuntimeEvent(index + 1L, "output", runID, stream = "stdout",
            bytes = java.util.Base64.getEncoder().encodeToString(bytes)) }
        val current = initial.copy(snapshot = initial.snapshot.copy(runs = runs, eventSequence = output.size.toLong()), approvals = emptyList())
        val transport = object : RuntimeTransport {
            override suspend fun readState() = RuntimeCodec.encodeFrame(current)
            override suspend fun events(after: Long): ByteArray {
                val page = output.filter { it.sequence > after }.take(2)
                return RuntimeCodec.encodeEvents(EventPage(page.last().sequence, page, page.last().sequence < output.size))
            }
            override suspend fun send(command: ByteArray): ByteArray = error("read only")
            override suspend fun receipt(commandID: UUID): ByteArray = error("no receipt")
        }
        val client = RuntimeClient(transport); client.connect()
        assertEquals(LinkState.CONNECTED, client.state.value.link)
        assertTrue(client.state.value.outputPartial)
        assertTrue(client.state.value.outputs.values.all { it.toByteArray().size <= 128 * 1024 })
        assertTrue(client.state.value.outputs.values.sumOf { it.toByteArray().size } <= 512 * 1024)
        assertFalse(client.state.value.outputs.containsKey(runs.first().id))
    }

    @Test fun deniedAllowCapabilityStillPermitsAnExplicitDecline() = runBlocking {
        val request = frame().approvals.single().copy(canAllow = false)
        val transport = CountingTransport(host(frame().copy(approvals = listOf(request))))
        val client = RuntimeClient(transport, now = { now })
        client.connect()
        client.answer(request, true)
        assertEquals(0, transport.sends)
        client.answer(request, false)
        assertEquals(1, transport.sends)
        assertTrue(client.state.value.frame!!.approvals.isEmpty())
    }

    @Test fun concurrentNewTaskClicksDoNotQueueASecondExecution() = runBlocking {
        val base = CountingTransport(host())
        val gate = ReadGate(base)
        val client = RuntimeClient(gate, now = { now })
        client.connect()
        client.interrupt(client.state.value.frame!!.snapshot.runs.single())
        gate.hold = true
        val first = async { client.startTask("합성 중복 클릭") }
        gate.entered.await()
        val second = async { client.startTask("합성 중복 클릭") }
        kotlinx.coroutines.yield()
        gate.release.complete(Unit)
        first.await(); second.await()
        assertEquals(2, base.sends) // one interrupt, one new task
        assertEquals(1, client.state.value.frame!!.snapshot.runs.count { it.goal == "합성 중복 클릭" })
    }

    @Test fun fullSyntheticHistoryRejectsBeforeSendAndRemainsReadable() = runBlocking {
        val transport = CountingTransport(host())
        val client = RuntimeClient(transport, now = { now })
        client.connect()
        client.interrupt(client.state.value.frame!!.snapshot.runs.single())
        repeat(64) { client.startTask("합성 기록 $it") }
        assertEquals(LinkState.CONNECTED, client.state.value.link)
        assertEquals(64, client.state.value.frame!!.snapshot.runs.size)
        assertEquals(64, transport.sends) // one interrupt, 63 accepted starts
        assertNull(client.state.value.pendingCommandID)
        assertNotNull(client.state.value.problem)
        client.connect()
        assertEquals(LinkState.CONNECTED, client.state.value.link)
        assertEquals(64, transport.sends)
    }

    private fun expectProblem(block: () -> Unit) {
        try { block(); fail("ProtocolProblem expected") } catch (_: ProtocolProblem) { }
    }
}

private class CountingTransport(var delegate: RuntimeTransport, var loseNextReply: Boolean = false) : RuntimeTransport {
    var sends = 0
    var reads = 0
    var receiptQueries = 0
    override suspend fun readState(): ByteArray { reads++; return delegate.readState() }
    override suspend fun events(after: Long): ByteArray = delegate.events(after)
    override suspend fun send(command: ByteArray): ByteArray {
        sends++
        val response = delegate.send(command)
        if (loseNextReply) { loseNextReply = false; throw IOException("synthetic lost reply") }
        return response
    }
    override suspend fun receipt(commandID: UUID): ByteArray { receiptQueries++; return delegate.receipt(commandID) }
}

private class ReadGate(private val delegate: RuntimeTransport) : RuntimeTransport by delegate {
    var hold = false
    val entered = kotlinx.coroutines.CompletableDeferred<Unit>()
    val release = kotlinx.coroutines.CompletableDeferred<Unit>()
    override suspend fun readState(): ByteArray {
        if (hold) { entered.complete(Unit); release.await() }
        return delegate.readState()
    }
}
