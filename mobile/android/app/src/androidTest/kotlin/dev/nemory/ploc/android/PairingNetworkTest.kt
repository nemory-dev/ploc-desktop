package dev.nemory.ploc.android

import android.graphics.BitmapFactory
import androidx.test.platform.app.InstrumentationRegistry
import com.google.zxing.BinaryBitmap
import com.google.zxing.MultiFormatReader
import com.google.zxing.RGBLuminanceSource
import com.google.zxing.common.HybridBinarizer
import dev.nemory.ploc.client.*
import java.io.File
import java.io.IOException
import java.util.UUID
import kotlinx.coroutines.delay
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import org.junit.Assert.*
import org.junit.Test

/** Opt-in against a fresh synthetic Mac host; never discovers personal data or CLIs. */
class PairingNetworkTest {
    @Test fun composeConnectionScreenStartsAndStops() {
        val instrumentation = InstrumentationRegistry.getInstrumentation()
        val activity = instrumentation.startActivitySync(android.content.Intent(instrumentation.targetContext, MainActivity::class.java)
            .addFlags(android.content.Intent.FLAG_ACTIVITY_NEW_TASK))
        try {
            instrumentation.uiAutomation.executeShellCommand("input keyevent KEYCODE_WAKEUP").close()
            instrumentation.runOnMainSync {
                if (android.os.Build.VERSION.SDK_INT >= 27) { activity.setShowWhenLocked(true); activity.setTurnScreenOn(true) }
            }
            instrumentation.waitForIdleSync()
            assertFalse(activity.isFinishing)
            val deadline = android.os.SystemClock.elapsedRealtime() + 5000
            fun containsQr(node: android.view.accessibility.AccessibilityNodeInfo?, depth: Int = 0): Boolean {
                if (node == null || depth > 24) return false
                if (node.text?.contains("Mac QR 스캔") == true || node.contentDescription?.contains("Mac QR 스캔") == true) return true
                return (0 until node.childCount).any { containsQr(node.getChild(it), depth + 1) }
            }
            var found = false
            while (!found && android.os.SystemClock.elapsedRealtime() < deadline) {
                found = containsQr(instrumentation.uiAutomation.rootInActiveWindow)
                if (!found) android.os.SystemClock.sleep(100)
            }
            instrumentation.uiAutomation.takeScreenshot()?.let { bitmap ->
                java.io.File(instrumentation.targetContext.filesDir, "pairing-first-screen.png").outputStream().use {
                    bitmap.compress(android.graphics.Bitmap.CompressFormat.PNG, 100, it)
                }
                bitmap.recycle()
            }
            val power = activity.getSystemService(android.content.Context.POWER_SERVICE) as android.os.PowerManager
            val keyguard = activity.getSystemService(android.content.Context.KEYGUARD_SERVICE) as android.app.KeyguardManager
            assertTrue("First screen QR missing: interactive=${power.isInteractive}, locked=${keyguard.isKeyguardLocked}", found)
        } finally { instrumentation.runOnMainSync { activity.finish() }; instrumentation.waitForIdleSync() }
    }

    @Test fun realTlsPairingApprovalLostReplyAndRevocation() = runBlocking {
        val instrumentation = InstrumentationRegistry.getInstrumentation()
        val args = InstrumentationRegistry.getArguments()
        val qrFile = args.getString("qrFile") ?: error("Explicit synthetic QR file required")
        require(qrFile.startsWith("/data/local/tmp/ploc-pair-"))
        val image = BitmapFactory.decodeFile(qrFile) ?: error("QR PNG required")
        val pixels = IntArray(image.width * image.height)
        image.getPixels(pixels, 0, image.width, 0, 0, image.width, image.height)
        // Decode the real Mac-generated QR pixels, then use the production protocol and Keystore.
        val text = MultiFormatReader().decode(BinaryBitmap(HybridBinarizer(RGBLuminanceSource(image.width, image.height, pixels))),
            mapOf(com.google.zxing.DecodeHintType.POSSIBLE_FORMATS to listOf(com.google.zxing.BarcodeFormat.QR_CODE),
                com.google.zxing.DecodeHintType.CHARACTER_SET to "UTF-8",
                com.google.zxing.DecodeHintType.PURE_BARCODE to true, com.google.zxing.DecodeHintType.TRY_HARDER to true)).text
        assertTrue("QR header='${text.take(12)}', length=${text.length}", text.startsWith("ploc-pair:v1:"))
        image.recycle()
        val offer = PairingProtocol.parseOffer(text)
        val signer = AndroidDeviceIdentity()
        val remote = AuthenticatedRuntimeTransport(offer.connection(), signer)
        assertEquals("pending", remote.pair(offer, "Ploc instrumentation synthetic"))
        var blocked = false
        try { remote.readState() } catch (_: ProtocolProblem) { blocked = true }
        assertTrue("Unapproved device must not read runtime state", blocked)
        withTimeout(60_000) { while (remote.pairingStatus() != "approved") delay(250) }
        PairedHostStore(instrumentation.targetContext).save(offer.connection())
        // Recreate both signer and transport: Keystore identity and host pin must persist.
        val reconnected = AuthenticatedRuntimeTransport(PairedHostStore(instrumentation.targetContext).load()!!, AndroidDeviceIdentity())
        assertEquals(remote.deviceID, reconnected.deviceID)
        var sends = 0
        var loseReply = true
        val fault = object : RuntimeTransport {
            override suspend fun readState() = reconnected.readState()
            override suspend fun events(after: Long) = reconnected.events(after)
            override suspend fun receipt(commandID: UUID) = reconnected.receipt(commandID)
            override suspend fun send(command: ByteArray): ByteArray {
                sends++
                val response = reconnected.send(command)
                if (loseReply) { loseReply = false; throw IOException("Synthetic reply loss after real TLS acceptance") }
                return response
            }
        }
        val client = RuntimeClient(fault)
        client.connect()
        assertEquals("Runtime connect problem=${client.state.value.problem}, schema=${client.state.value.frame?.handshake?.schemaMajor}", LinkState.CONNECTED, client.state.value.link)
        client.startTask("Android → Mac fixed synthetic child")
        assertNotNull(client.state.value.pendingCommandID)
        assertEquals(1, sends)
        client.disconnect(); client.connect()
        assertEquals("Reconnect must only query the receipt", 1, sends)
        assertNull(client.state.value.pendingCommandID)
        try { withTimeout(10_000) { while (client.state.value.frame!!.approvals.isEmpty()) { delay(100); client.connect() } } }
        catch (error: Exception) { throw AssertionError("Approval wait: problem=${client.state.value.problem}, runs=${client.state.value.frame?.snapshot?.runs?.map { it.state }}, receipt=${client.state.value.lastReceipt?.delivery}, raw=${reconnected.readState().decodeToString()}", error) }
        val approval = client.state.value.frame!!.approvals.single()
        client.answer(approval, true)
        assertEquals(2, sends)
        try { withTimeout(10_000) { while (client.state.value.frame!!.snapshot.runs.single().isActive) { delay(100); client.connect() } } }
        catch (error: Exception) { throw AssertionError("Completion wait: problem=${client.state.value.problem}, runs=${client.state.value.frame?.snapshot?.runs?.map { it.state }}, receipt=${client.state.value.lastReceipt?.delivery}", error) }
        assertTrue(client.state.value.outputText.contains("SYNTHETIC COMPLETE"))
        assertEquals("exited", client.state.value.frame!!.snapshot.runs.single().state)
        client.answer(approval, true)
        assertEquals("Stale approval must not be resent", 2, sends)
        // A changed host certificate must fail TLS even if an IP and HTTP path match.
        val wrongCert = args.getString("wrongCert")
        if (wrongCert != null) {
            val other = HostConnection(offer.endpoint, File(wrongCert).readText())
            var rejected = false
            try { AuthenticatedRuntimeTransport(other, signer).readState() } catch (_: Exception) { rejected = true }
            assertTrue("Wrong Mac certificate must fail", rejected)
        }
        val beforeRestart = RuntimeCodec.decodeFrame(reconnected.readState())
        File(instrumentation.targetContext.filesDir, "pair-e2e-state").writeText("ready-to-restart")
        val marker = File("/data/local/tmp/ploc-pair-restarted")
        withTimeout(60_000) { while (!marker.exists()) delay(200) }
        val afterRestart = RuntimeCodec.decodeFrame(reconnected.readState())
        assertEquals(beforeRestart.snapshot.storageID, afterRestart.snapshot.storageID)
        assertNotEquals(beforeRestart.handshake.serviceEpoch, afterRestart.handshake.serviceEpoch)
        assertEquals(1, afterRestart.snapshot.runs.size)
        File(instrumentation.targetContext.filesDir, "pair-e2e-state").writeText("ready-to-revoke")
        // The driver revokes the locally approved ID only after output and restart checks.
        var revoked = false
        withTimeout(20_000) {
            while (!revoked) {
                delay(200)
                try { reconnected.readState() } catch (error: ProtocolProblem) { revoked = error.reason == ClientProblem.AUTHENTICATION }
            }
        }
        client.disconnect()
        client.connect()
        assertFalse(client.state.value.canMutate)
        assertEquals(2, sends)
    }
}
