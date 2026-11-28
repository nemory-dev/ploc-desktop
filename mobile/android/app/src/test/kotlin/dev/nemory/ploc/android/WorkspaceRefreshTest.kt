package dev.nemory.ploc.android

import dev.nemory.ploc.client.*
import kotlinx.coroutines.*
import kotlinx.coroutines.test.*
import org.junit.Assert.*
import org.junit.Test

@OptIn(ExperimentalCoroutinesApi::class)
class WorkspaceRefreshTest {
    private val fixture get() = java.io.File(checkNotNull(System.getProperty("ploc.test.fixture"))).readBytes()
    private val store = object : PairedHostPersistence {
        override suspend fun load(): HostConnection? = null
        override suspend fun save(connection: HostConnection) {}
        override suspend fun forget() {}
    }
    @Test fun cancellingAPollDoesNotDisconnectTheClientBeforeUserAction() = runTest {
        val host = SyntheticRuntimeTransport(RuntimeCodec.decodeFrame(fixture))
        val gate = CompletableDeferred<Unit>(); var hold = false
        val client = RuntimeClient(object : RuntimeTransport by host {
            override suspend fun readState(): ByteArray { if (hold) gate.await(); return host.readState() }
        })
        client.connect(); hold = true
        val poll = launch { client.poll() }; runCurrent(); poll.cancelAndJoin()
        assertEquals(LinkState.CONNECTED, client.state.value.link)
        assertTrue(client.state.value.canMutate)
        assertNull(client.state.value.problem)
    }

    @Test fun foregroundUsesOnePollerAndStopCancelsReads() = runTest {
        Dispatchers.setMain(StandardTestDispatcher(testScheduler))
        var reads = 0
        try {
            val model = WorkspaceViewModel(fixture, store, clientFactory = { host, _, _ -> RuntimeClient(object : RuntimeTransport by host {
                override suspend fun readState(): ByteArray { reads++; return host.readState() }
            }) })
            model.onStart(); model.useSynthetic(); runCurrent()
            assertEquals(1, reads)
            model.onStart(); model.onStart(); runCurrent()
            advanceTimeBy(2_001); runCurrent()
            assertEquals("Repeated ON_START must not add readers", 2, reads)
            model.disconnect(); runCurrent()
            val stopped = reads
            advanceTimeBy(60_000); runCurrent()
            assertEquals(stopped, reads)
            assertFalse(model.state.value.canMutate)
        } finally { Dispatchers.resetMain() }
    }

    @Test fun authenticationStopsPollingEvenWithPendingReceipt() = runTest {
        Dispatchers.setMain(StandardTestDispatcher(testScheduler))
        var reads = 0
        var revoke = false
        var sends = 0
        try {
            val model = WorkspaceViewModel(fixture, store, clientFactory = { host, _, _ -> RuntimeClient(object : RuntimeTransport by host {
                override suspend fun readState(): ByteArray { reads++; if (revoke) throw ProtocolProblem(ClientProblem.AUTHENTICATION); return host.readState() }
                override suspend fun send(command: ByteArray): ByteArray { sends++; throw java.io.IOException("lost") }
            }) })
            model.onStart(); model.useSynthetic(); runCurrent()
            model.answer(model.state.value.frame!!.approvals.single(), true, emptyMap()); runCurrent()
            revoke = true
            advanceTimeBy(2_001); runCurrent()
            assertEquals(LinkState.BLOCKED, model.state.value.link)
            val stopped = reads
            advanceTimeBy(60_000); runCurrent()
            assertEquals(stopped, reads); assertEquals(1, sends)
            model.disconnect()
        } finally { Dispatchers.resetMain() }
    }

    @Test fun readFailuresHaveBoundedBackoffAndManualRecovery() = runTest {
        Dispatchers.setMain(StandardTestDispatcher(testScheduler))
        var failing = false
        var reads = 0
        try {
            val model = WorkspaceViewModel(fixture, store, clientFactory = { host, _, _ -> RuntimeClient(object : RuntimeTransport by host {
                override suspend fun readState(): ByteArray { reads++; if (failing) throw java.io.IOException("offline"); return host.readState() }
            }) })
            model.onStart(); model.useSynthetic(); runCurrent(); failing = true
            advanceTimeBy(30_000); runCurrent()
            assertTrue(model.connection.value.pollingStopped)
            val stopped = reads
            advanceTimeBy(60_000); runCurrent(); assertEquals(stopped, reads)
            failing = false; model.connect(); runCurrent()
            assertEquals(LinkState.CONNECTED, model.state.value.link)
            assertFalse(model.connection.value.pollingStopped)
            model.disconnect()
        } finally { Dispatchers.resetMain() }
    }

    @Test fun pollingCannotQueueOrInvalidateAnInFlightMutation() = runTest {
        val frame = RuntimeCodec.decodeFrame(fixture)
        val host = SyntheticRuntimeTransport(frame)
        val entered = CompletableDeferred<Unit>(); val release = CompletableDeferred<Unit>()
        var hold = false; var reads = 0; var sends = 0
        val client = RuntimeClient(object : RuntimeTransport by host {
            override suspend fun readState(): ByteArray { reads++; if (hold) { entered.complete(Unit); release.await() }; return host.readState() }
            override suspend fun send(command: ByteArray): ByteArray { sends++; return host.send(command) }
        })
        client.connect(); hold = true
        val mutation = launch { client.answer(frame.approvals.single(), true) }
        entered.await(); client.poll(); client.connect()
        release.complete(Unit); mutation.join()
        assertEquals(1, sends); assertNull(client.state.value.pendingCommandID)
        assertEquals("No queued extra refreshes", 3, reads)
    }

    @Test fun approvalDeadlineIncludesNetworkTimeAndDoesNotRestart() = runTest {
        var calls = 0
        try {
            awaitDeviceApproval(deadlineMillis = 120_000, nowMillis = { testScheduler.currentTime }) {
                calls++; delay(9_000); "pending"
            }
            fail("deadline expected")
        } catch (_: TimeoutCancellationException) {}
        assertEquals(120_000, testScheduler.currentTime)
        assertEquals(12, calls)
        try {
            awaitDeviceApproval(120_000, { testScheduler.currentTime }) { calls++; "approved" }
            fail("expired retry must not run")
        } catch (_: TimeoutCancellationException) {}
        assertEquals(12, calls)
    }

    @Test fun approvalWaitResumesAfterCancellationWithItsOriginalDeadline() = runTest {
        var calls = 0
        var approved = false
        var completed = false
        val deadline = 120_000L
        val waiting = launch {
            awaitDeviceApproval(deadline, { testScheduler.currentTime }) { calls++; if (approved) "approved" else "pending" }
            completed = true
        }
        advanceTimeBy(5_000); runCurrent()
        waiting.cancelAndJoin()
        val stopped = calls
        approved = true
        advanceTimeBy(10_000); runCurrent()
        assertFalse("A stopped wait must not complete after Mac approval", completed)
        assertEquals("A stopped wait must not poll", stopped, calls)
        awaitDeviceApproval(deadline, { testScheduler.currentTime }) { calls++; if (approved) "approved" else "pending" }
        assertEquals(stopped + 1, calls)
        assertEquals(15_000, testScheduler.currentTime)
    }

    @Test fun approvalDenialStopsPollingWithoutWaitingForTheDeadline() = runTest {
        var calls = 0
        try {
            awaitDeviceApproval(120_000, { testScheduler.currentTime }) {
                calls++
                if (calls == 2) throw ProtocolProblem(ClientProblem.AUTHENTICATION)
                "pending"
            }
            fail("Denied approval must fail")
        } catch (error: ProtocolProblem) { assertEquals(ClientProblem.AUTHENTICATION, error.reason) }
        assertEquals(2, calls)
        assertEquals(1_000, testScheduler.currentTime)
    }
}
