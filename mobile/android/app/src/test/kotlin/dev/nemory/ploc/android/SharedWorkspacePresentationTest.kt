package dev.nemory.ploc.android

import dev.nemory.ploc.client.*
import java.io.File
import java.util.UUID
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.test.*
import org.junit.Assert.*
import org.junit.Test

@OptIn(ExperimentalCoroutinesApi::class)
class SharedWorkspacePresentationTest {
    private fun fixture() = File(checkNotNull(System.getProperty("ploc.test.fixture"))).readBytes()
    private fun frame() = RuntimeCodec.decodeFrame(fixture()).let { it.copy(access = WorkspaceAccess("sharedWorkspace", "공유", UUID.randomUUID(), listOf("read")),
        handshake = it.handshake.copy(capabilities = it.handshake.capabilities + listOf("sharedWorkspace", "receiptHashSchemesV1"))) }
    @Test fun readOnlyRetainsOutputAndExplainsMacStarts() {
        val state = ClientState(link = LinkState.CONNECTED, frame = frame())
        assertFalse(state.canStartTask); assertFalse(state.canRespond); assertFalse(state.canInterrupt)
        assertEquals("새 작업은 Mac에서 시작하세요.", newTaskBlockedReason(state))
        assertEquals(DetailAction.OUTPUT, detailAction(state, state.frame!!.snapshot.runs.single().id))
    }
    @Test fun pendingRecordBlocksSyntheticSelectionAndConnectionForget() = runTest {
        Dispatchers.setMain(StandardTestDispatcher(testScheduler))
        try {
            val pending = InMemoryPendingCommandStore(); val frame = frame(); val run = frame.snapshot.runs.single()
            pending.save(PendingCommandRecord(hostFingerprint = "a".repeat(64), storageID = frame.snapshot.storageID, workspaceID = frame.snapshot.workspaceID,
                commandID = UUID.randomUUID(), payloadHashScheme = "sha256", payloadHash = "b".repeat(64), runID = run.id,
                kind = "interruptRun", approvalID = null, serviceEpochAtSend = frame.handshake.serviceEpoch))
            var forgets = 0
            val hosts = object : PairedHostPersistence {
                override suspend fun load(): HostConnection? = null
                override suspend fun save(connection: HostConnection) { }
                override suspend fun forget() { forgets++ }
            }
            val model = WorkspaceViewModel(fixture(), hosts, pendingStore = pending)
            model.useSynthetic(); runCurrent()
            assertFalse(model.connection.value.synthetic); assertNotNull(pending.load())
            model.forget(); runCurrent(); assertEquals(0, forgets); assertNotNull(pending.load())
            model.discardPendingAfterMacCheck(); runCurrent(); assertNull(pending.load())
            model.useSynthetic(); runCurrent(); assertTrue(model.connection.value.synthetic)
            model.disconnect()
        } finally { Dispatchers.resetMain() }
    }
}
