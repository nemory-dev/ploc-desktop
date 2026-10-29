package dev.nemory.ploc.android

import dev.nemory.ploc.client.*
import java.io.File
import java.io.IOException
import java.nio.file.Files
import java.util.UUID
import kotlinx.coroutines.runBlocking
import org.junit.Assert.*
import org.junit.Test

class FilePendingCommandStoreTest {
    private fun record(keyed: Boolean = false) = PendingCommandRecord(hostFingerprint = "a".repeat(64), storageID = UUID.randomUUID(), workspaceID = UUID.randomUUID(),
        commandID = UUID.randomUUID(), payloadHashScheme = if (keyed) "epochKeyed" else "sha256", payloadHash = if (keyed) null else "b".repeat(64),
        runID = UUID.randomUUID(), kind = "answerApproval", approvalID = UUID.randomUUID(), serviceEpochAtSend = UUID.randomUUID())
    @Test fun fileRecreationPreservesOnlyMetadataAndCommandBoundClear() = runBlocking {
        val directory = Files.createTempDirectory("ploc-pending-test").toFile()
        try {
            val file = File(directory, "pending.json"); val record = record(true)
            val store = FilePendingCommandStore(file); store.save(record)
            assertEquals(record, FilePendingCommandStore(file).load())
            assertFalse(file.readText().contains("answers")); assertFalse(file.readText().contains("secret"))
            assertTrue(file.readText().contains("\"payloadHash\":null"))
            expectFailure { store.clear(UUID.randomUUID()) }; assertEquals(record, store.load())
            store.clear(record.commandID); assertNull(FilePendingCommandStore(file).load())
        } finally { directory.deleteRecursively() }
    }
    @Test fun corruptVersionOversizeAndUnknownFieldsFailClosedUntilExplicitDiscard() = runBlocking {
        val directory = Files.createTempDirectory("ploc-pending-corrupt").toFile()
        try {
            val file = File(directory, "pending.json"); val store = FilePendingCommandStore(file)
            for (content in listOf("broken", "x".repeat(65_537), PendingRecordCodec.encode(record()).decodeToString().replace("\"version\":1", "\"version\":2"),
                PendingRecordCodec.encode(record()).decodeToString().replace("\"version\":1", "\"version\":1,\"answers\":\"SECRET\""))) {
                file.writeText(content); expectFailure { store.load() }; assertTrue(file.exists())
                expectFailure { store.save(record()) }; assertEquals(content, file.readText())
                store.discard(); assertNull(store.load())
            }
        } finally { directory.deleteRecursively() }
    }
    @Test fun failedAtomicReplaceBlocksSaveAndRetainsRecoveryEvidence() = runBlocking {
        val directory = Files.createTempDirectory("ploc-pending-atomic").toFile()
        try {
            val file = File(directory, "pending.json")
            val io = object : PendingFileIO by LocalPendingFileIO {
                override fun replace(source: File, target: File) { throw IOException("atomic move unavailable") }
            }
            val store = FilePendingCommandStore(file, io)
            expectFailure { store.save(record()) }; expectFailure { store.load() }
            assertTrue(directory.listFiles()!!.isNotEmpty())
            store.discard(); assertNull(store.load())
        } finally { directory.deleteRecursively() }
    }
    @Test fun existingRecordCannotBeOverwrittenByAnotherCommandOrHost() = runBlocking {
        val directory = Files.createTempDirectory("ploc-pending-single").toFile()
        try {
            val file = File(directory, "pending.json"); val first = record(); val store = FilePendingCommandStore(file)
            store.save(first); store.save(first)
            expectFailure { FilePendingCommandStore(file).save(record()) }
            assertEquals(first, store.load())
        } finally { directory.deleteRecursively() }
    }
    @Test fun symbolicOrIncompleteRecordIsNotAnEmptyStore() = runBlocking {
        val directory = Files.createTempDirectory("ploc-pending-symlink").toFile()
        try {
            val file = File(directory, "pending.json")
            Files.createSymbolicLink(file.toPath(), File(directory, "missing").toPath())
            val store = FilePendingCommandStore(file)
            expectFailure { store.load() }; expectFailure { store.save(record()) }
            store.discard(); assertNull(store.load())
        } finally { directory.deleteRecursively() }
    }
    private suspend fun expectFailure(block: suspend () -> Unit) {
        var failed = false
        try { block() } catch (_: Exception) { failed = true }
        assertTrue("Operation must fail closed", failed)
    }
}
