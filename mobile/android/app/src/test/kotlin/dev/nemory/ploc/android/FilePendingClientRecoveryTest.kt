package dev.nemory.ploc.android

import dev.nemory.ploc.client.*
import java.io.File
import java.io.IOException
import java.nio.file.Files
import java.util.UUID
import kotlinx.coroutines.runBlocking
import org.junit.Assert.*
import org.junit.Test

class FilePendingClientRecoveryTest {
    @Test fun processRecreationWithFileStoreQueriesOriginalIdWithoutSavingOrRepostingAnswer() = runBlocking {
        val directory = Files.createTempDirectory("ploc-client-recreation").toFile()
        try {
            val original = RuntimeCodec.decodeFrame(File(checkNotNull(System.getProperty("ploc.test.fixture"))).readBytes())
            var frame = original.copy(handshake = original.handshake.copy(capabilities = original.handshake.capabilities + listOf("sharedWorkspace", "receiptHashSchemesV1")),
                access = WorkspaceAccess("sharedWorkspace", "합성 공유", UUID.randomUUID(), listOf("read", "respond", "interrupt")),
                approvals = original.approvals.map { it.copy(questions = listOf(InputQuestion("secret", "합성 비밀", secret = true))) })
            var posts = 0; var queries = 0; var saved: Receipt? = null
            val host = object : RuntimeTransport {
                override suspend fun readState() = RuntimeCodec.encodeFrame(frame)
                override suspend fun events(after: Long) = RuntimeCodec.encodeEvents(EventPage(1, listOf(RuntimeEvent(1, "runChanged", frame.snapshot.runs.single().id)), false))
                override suspend fun send(command: ByteArray): ByteArray {
                    posts++
                    val request = RuntimeCodec.decodeCommand(command)
                    saved = Receipt(request.commandID, "f".repeat(64), 2, request.runID!!, "written", 1,
                        request.approvalAnswer!!.approvalID, "epochKeyed", request.kind, request.serviceEpoch)
                    throw IOException("synthetic lost reply")
                }
                override suspend fun receipt(commandID: UUID): ByteArray {
                    queries++; assertEquals(saved!!.commandID, commandID)
                    return RuntimeCodec.encodeReceipt(saved!!)
                }
            }
            val file = File(directory, "pending.json"); val binding = RuntimeBinding.authenticated("a".repeat(64))
            val first = RuntimeClient(host, pendingStore = FilePendingCommandStore(file), binding = binding)
            first.connect(); first.answer(frame.approvals.single(), true, mapOf("secret" to "SECRET_SHOULD_NEVER_REACH_DISK"))
            val disk = file.readText()
            assertFalse(disk.contains("SECRET_SHOULD_NEVER_REACH_DISK")); assertFalse(disk.contains("answers")); assertFalse(disk.contains("questions"))
            assertNull(PendingRecordCodec.decode(file.readBytes()).payloadHash)
            frame = frame.copy(handshake = frame.handshake.copy(serviceEpoch = UUID.randomUUID()))
            val restored = RuntimeClient(host, pendingStore = FilePendingCommandStore(file), binding = binding)
            restored.connect()
            assertEquals(1, posts); assertEquals(1, queries); assertFalse(file.exists())
            assertEquals(saved!!.commandID, restored.state.value.lastReceipt!!.commandID)
        } finally { directory.deleteRecursively() }
    }
}
