package dev.nemory.ploc.android

import android.os.Build
import android.os.Process
import androidx.test.platform.app.InstrumentationRegistry
import dev.nemory.ploc.client.*
import java.io.File
import java.io.IOException
import java.net.URI
import java.util.UUID
import kotlinx.coroutines.delay
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import org.junit.Assert.*
import org.junit.Test

/** Explicit physical-device opt-in. No activity, screenshot, saved connection, or key deletion. */
class PhysicalDeviceWorkspaceTest {
    private val args = InstrumentationRegistry.getArguments()
    private val context = InstrumentationRegistry.getInstrumentation().targetContext
    private fun session(): File {
        require(args.getString("physicalSynthetic") == "true")
        require(!Build.FINGERPRINT.contains("generic") && !Build.MODEL.contains("Emulator"))
        val id = UUID.fromString(args.getString("session"))
        return File(context.noBackupFilesDir, "ploc-g6-$id").apply { check(isDirectory || mkdir()) }
    }
    private fun offer(): PairingOffer {
        val id = UUID.fromString(args.getString("session"))
        val file = args.getString("qrFile") ?: error("Explicit QR file required")
        require(file == "/data/local/tmp/ploc-g6-$id/offer.txt")
        // Decode only the test offer; camera pixels and user screens are never collected.
        val offer = PairingProtocol.parseOffer(File(file).readText())
        val host = URI(offer.endpoint).host
        require(host != "127.0.0.1" && host != "10.0.2.2")
        return offer
    }
    private fun mark(root: File, stage: String) { File(root, "stage").writeText(stage) }
    private suspend fun awaitCondition(check: suspend () -> Boolean) {
        withTimeout(45_000) { while (!check()) delay(200) }
    }
    private class Counted(private val remote: AuthenticatedRuntimeTransport, var loseReply: Boolean = false) : RuntimeTransport {
        var sends = 0
        var receipts = 0
        override fun invalidatePendingRequests() = remote.invalidatePendingRequests()
        override suspend fun readState() = remote.readState()
        override suspend fun events(after: Long) = remote.events(after)
        override suspend fun receipt(commandID: UUID): ByteArray { receipts++; return remote.receipt(commandID) }
        override suspend fun send(command: ByteArray): ByteArray { error("Shared commands must carry accessGeneration") }
        override suspend fun sendShared(command: ByteArray, accessGeneration: UUID): ByteArray {
            sends++
            val result = remote.sendShared(command, accessGeneration)
            if (loseReply) { loseReply = false; throw IOException("Explicit synthetic response loss after TLS acceptance") }
            return result
        }
    }

    /** Runs the real ViewModel with memory-only host persistence and a test-only pending path. */
    @Test fun approvalLifecycle() = runBlocking {
        val root = session()
        val selected = offer()
        val scenario = args.getString("approvalScenario") ?: error("Explicit approval scenario required")
        require(scenario in setOf("foreground", "scan-result-before-start", "background", "permissions-after", "cancel"))
        val instrumentation = InstrumentationRegistry.getInstrumentation()
        var saved: HostConnection? = null
        val store = object : PairedHostPersistence {
            override suspend fun load(): HostConnection? = saved
            override suspend fun save(connection: HostConnection) { saved = connection }
            override suspend fun forget() { saved = null }
        }
        val pending = FilePendingCommandStore(File(root, "approval-pending.json"))
        val model = WorkspaceViewModel(context.assets.open("client-state.json").use { it.readBytes() }, store, pendingStore = pending)
        fun main(action: () -> Unit) = instrumentation.runOnMainSync(action)
        fun qr() = File(args.getString("qrFile")!!).readText()
        try {
            main { model.onStart() }
            // Wait for initial restore so it cannot reject the explicit scan as an active operation.
            instrumentation.waitForIdleSync()
            main {
                model.beginScan(); model.disconnect()
                if (scenario == "scan-result-before-start") {
                    model.finishScan(qr()); model.onStart()
                } else {
                    model.onStart(); model.finishScan(qr())
                }
            }
            awaitCondition { model.connection.value.phase == PairPhase.APPROVAL }
            assertEquals(selected.endpoint, model.connection.value.endpoint)
            File(root, "device").writeText(model.connection.value.fingerprint!!)
            if (scenario == "background") main { model.disconnect() }
            if (scenario == "cancel") main { model.cancelPairing() }
            mark(root, "approval-waiting")
            if (scenario in setOf("background", "cancel")) {
                awaitCondition { File(root, "approval-released").exists() }
                main { model.onStart() }
            }
            if (scenario == "cancel") {
                delay(1_500)
                assertEquals(PairPhase.IDLE, model.connection.value.phase)
                assertFalse(model.connection.value.busy)
                assertNull(saved)
                assertFalse(model.state.value.link == LinkState.CONNECTED)
                mark(root, "cancel-confirmed")
                awaitCondition { File(root, "rescan-ready").exists() }
                main { model.pair(qr()) }
            }
            if (scenario == "permissions-after") {
                awaitCondition { model.connection.value.phase == PairPhase.FAILED }
                assertEquals(LinkState.BLOCKED, model.state.value.link)
                assertEquals(ClientProblem.ACCESS_CHANGED, model.state.value.problem)
                assertNotNull(saved)
                mark(root, "identity-only-blocked")
                awaitCondition { File(root, "permission-released").exists() }
                main { model.connect() }
            }
            awaitCondition { model.connection.value.phase == PairPhase.READY }
            assertEquals(LinkState.CONNECTED, model.state.value.link)
            assertEquals(selected.connection(), saved)
            assertEquals(RuntimeClientMode.SHARED_WORKSPACE, model.state.value.mode)
            assertFalse(model.state.value.canRespond)
            assertFalse(model.state.value.canInterrupt)
            assertNull(pending.load())
            assertEquals("A foreground resume must not submit pair again", if (scenario == "cancel") 2 else 1,
                model.timings.value.count { it.stage == TimingStage.LAN_PAIR })
            mark(root, "approval-complete")
        } catch (error: Exception) {
            throw AssertionError("Approval scenario=$scenario phase=${model.connection.value.phase} busy=${model.connection.value.busy} " +
                "link=${model.state.value.link} problem=${model.state.value.problem} " +
                "timings=${model.timings.value.map { "${it.stage}:${it.outcome}" }}", error)
        } finally { main { model.disconnect() } }
    }

    @Test fun pairReadOnlyAndLoseReply() = runBlocking {
        val root = session()
        require(!File(root, "pending.json").exists())
        val remote = AuthenticatedRuntimeTransport(offer().connection(), AndroidDeviceIdentity())
        File(root, "device").writeText(remote.deviceID)
        File(root, "first-pid").writeText(Process.myPid().toString())
        assertEquals("pending", remote.pair(offer(), "Ploc physical G6 synthetic"))
        var denied = false
        try { remote.readState() } catch (error: ProtocolProblem) { denied = error.reason == ClientProblem.AUTHENTICATION }
        assertTrue("Unapproved key must not read", denied)
        mark(root, "paired")
        awaitCondition { remote.pairingStatus() == "approved" }
        val noAccess = RuntimeClient(remote, binding = RuntimeBinding.authenticated(remote.hostFingerprint))
        noAccess.connect()
        assertFalse("Identity approval must not imply workspace access", noAccess.state.value.link == LinkState.CONNECTED)
        noAccess.disconnect()
        mark(root, "identity-only-confirmed")
        val transport = Counted(remote, loseReply = true)
        val client = RuntimeClient(transport, pendingStore = FilePendingCommandStore(File(root, "pending.json")),
            binding = RuntimeBinding.authenticated(remote.hostFingerprint))
        awaitCondition { client.connect(); client.state.value.link == LinkState.CONNECTED && client.state.value.frame!!.approvals.size == 1 }
        assertEquals(RuntimeClientMode.SHARED_WORKSPACE, client.state.value.mode)
        assertFalse(client.state.value.canStartTask)
        assertFalse(client.state.value.canRespond)
        assertFalse(client.state.value.canInterrupt)
        val approval = client.state.value.frame!!.approvals.single()
        client.startTask("Must never start from shared mobile")
        assertEquals(ClientProblem.UNSUPPORTED, client.state.value.problem)
        client.answer(approval, true)
        assertEquals(ClientProblem.ACCESS_CHANGED, client.state.value.problem)
        assertEquals(LinkState.BLOCKED, client.state.value.link)
        client.connect()
        client.interrupt(client.state.value.frame!!.snapshot.runs.single())
        assertEquals(ClientProblem.ACCESS_CHANGED, client.state.value.problem)
        assertEquals("Read-only actions must produce POST0", 0, transport.sends)
        mark(root, "read-only-confirmed")
        awaitCondition { client.connect(); client.state.value.canRespond }
        assertFalse(client.state.value.canInterrupt)
        client.answer(client.state.value.frame!!.approvals.single(), true)
        assertEquals(1, transport.sends)
        assertNotNull(client.state.value.pendingCommandID)
        val pending = FilePendingCommandStore(File(root, "pending.json")).load()!!
        assertEquals(client.state.value.pendingCommandID, pending.commandID)
        assertEquals("answerApproval", pending.kind)
        assertEquals("sha256", pending.payloadHashScheme)
        File(root, "command").writeText(pending.commandID.toString())
        File(root, "epoch").writeText(pending.serviceEpochAtSend.toString())
        File(root, "storage").writeText(pending.storageID.toString())
        val raw = File(root, "pending.json").readText()
        assertFalse(raw.contains("approvalAnswer"))
        assertFalse(raw.contains("합성 연결 목표"))
        assertFalse(raw.contains("answers"))
        client.disconnect()
        mark(root, "lost-response-persisted")
    }

    @Test fun newProcessRecoversReceiptAndChecksInterruptRestartRevoke() = runBlocking {
        val root = session()
        assertNotEquals("A second instrumentation process is required", File(root, "first-pid").readText(), Process.myPid().toString())
        val remote = AuthenticatedRuntimeTransport(offer().connection(), AndroidDeviceIdentity())
        assertEquals("Keystore identity must survive process recreation", File(root, "device").readText(), remote.deviceID)
        val transport = Counted(remote)
        val store = FilePendingCommandStore(File(root, "pending.json"))
        assertNotNull(store.load())
        val client = RuntimeClient(transport, pendingStore = store, binding = RuntimeBinding.authenticated(remote.hostFingerprint))
        awaitCondition { client.connect(); client.state.value.link == LinkState.CONNECTED && client.state.value.pendingCommandID == null }
        assertEquals("Recreation must never POST the command again", 0, transport.sends)
        assertTrue(transport.receipts > 0)
        assertEquals(File(root, "command").readText(), client.state.value.lastReceipt!!.commandID.toString())
        assertNull(store.load())
        awaitCondition { client.connect(); client.state.value.outputText.contains("SYNTHETIC COMPLETE") }
        assertEquals(1, client.state.value.frame!!.snapshot.runs.size)
        mark(root, "receipt-recovered")
        awaitCondition { client.connect(); client.state.value.frame!!.snapshot.runs.size == 2 && client.state.value.frame!!.approvals.isNotEmpty() }
        assertTrue(client.state.value.canRespond)
        assertFalse(client.state.value.canInterrupt)
        val active = client.state.value.frame!!.snapshot.runs.single { it.isActive }
        client.interrupt(active)
        assertEquals(0, transport.sends)
        mark(root, "respond-only-confirmed")
        awaitCondition { client.connect(); client.state.value.canInterrupt && !client.state.value.canRespond }
        val approval = client.state.value.frame!!.approvals.single()
        client.answer(approval, true)
        assertEquals(0, transport.sends)
        assertEquals(ClientProblem.ACCESS_CHANGED, client.state.value.problem)
        assertEquals(LinkState.BLOCKED, client.state.value.link)
        client.connect()
        assertTrue(client.state.value.canInterrupt)
        client.interrupt(client.state.value.frame!!.snapshot.runs.single { it.isActive })
        assertEquals(1, transport.sends)
        awaitCondition { client.connect(); client.state.value.frame!!.snapshot.runs.none { it.isActive } }
        assertNull(client.state.value.pendingCommandID)
        val oldEpoch = client.state.value.frame!!.handshake.serviceEpoch
        mark(root, "ready-for-off")
        awaitCondition { client.connect(); client.state.value.link != LinkState.CONNECTED }
        assertEquals(1, transport.sends)
        mark(root, "off-observed")
        awaitCondition { File(root, "host-restarted").exists() }
        client.connect()
        assertEquals("Restarted listener must still deny sharing", ClientProblem.ACCESS_CHANGED, client.state.value.problem)
        assertFalse(client.state.value.link == LinkState.CONNECTED)
        mark(root, "restart-off-confirmed")
        awaitCondition { client.connect(); client.state.value.link == LinkState.CONNECTED }
        assertNotEquals(oldEpoch, client.state.value.frame!!.handshake.serviceEpoch)
        assertEquals(File(root, "storage").readText(), client.state.value.frame!!.snapshot.storageID.toString())
        assertEquals(2, client.state.value.frame!!.snapshot.runs.size)
        val receipt = RuntimeCodec.decodeReceipt(remote.receipt(UUID.fromString(File(root, "command").readText())))
        assertEquals(File(root, "epoch").readText(), receipt.acceptedServiceEpoch.toString())
        assertEquals(1, transport.sends)
        mark(root, "ready-to-revoke")
        awaitCondition { client.connect(); client.state.value.problem == ClientProblem.AUTHENTICATION }
        assertFalse(client.state.value.canRespond)
        assertFalse(client.state.value.canInterrupt)
        assertEquals(1, transport.sends)
        client.disconnect()
        mark(root, "complete")
    }
}
