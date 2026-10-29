package dev.nemory.ploc.android

import dev.nemory.ploc.client.*
import java.io.File
import java.io.FileOutputStream
import java.nio.file.Files
import java.nio.file.StandardCopyOption
import java.util.UUID
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext

/** File seam keeps persistence tests independent from Android Context and Keystore. */
interface PendingFileIO {
    fun read(file: File): ByteArray?
    fun write(file: File, bytes: ByteArray)
    fun replace(source: File, target: File)
    fun delete(file: File)
}
object LocalPendingFileIO : PendingFileIO {
    override fun read(file: File): ByteArray? {
        if (!Files.exists(file.toPath(), java.nio.file.LinkOption.NOFOLLOW_LINKS)) return null
        check(file.isFile && !Files.isSymbolicLink(file.toPath()))
        check(file.length() in 1..PendingRecordCodec.MAX_BYTES.toLong())
        return file.inputStream().use { input ->
            val result = java.io.ByteArrayOutputStream()
            val buffer = ByteArray(4096)
            while (result.size() <= PendingRecordCodec.MAX_BYTES) {
                val count = input.read(buffer, 0, minOf(buffer.size, PendingRecordCodec.MAX_BYTES + 1 - result.size()))
                if (count < 0) break
                result.write(buffer, 0, count)
            }
            result.toByteArray().also { check(it.size in 1..PendingRecordCodec.MAX_BYTES) }
        }
    }
    override fun write(file: File, bytes: ByteArray) {
        check(!Files.exists(file.toPath(), java.nio.file.LinkOption.NOFOLLOW_LINKS))
        check(file.parentFile?.isDirectory == true || file.parentFile?.mkdirs() == true)
        FileOutputStream(file).use { output ->
            check(file.setReadable(false, false) && file.setReadable(true, true))
            check(file.setWritable(false, false) && file.setWritable(true, true))
            output.write(bytes); output.flush(); output.fd.sync()
        }
    }
    override fun replace(source: File, target: File) {
        Files.move(source.toPath(), target.toPath(), StandardCopyOption.ATOMIC_MOVE, StandardCopyOption.REPLACE_EXISTING)
    }
    override fun delete(file: File) { Files.deleteIfExists(file.toPath()); check(!file.exists()) }
}

/** One backup-excluded, app-private record. Atomic replace protects process recreation;
 * filesystem/power-loss durability remains distinct from successful command execution. */
class FilePendingCommandStore(private val file: File, private val io: PendingFileIO = LocalPendingFileIO) : PendingCommandStore {
    companion object { private val mutex = Mutex() }
    private val temporary = File(file.parentFile, file.name + ".tmp")
    private fun readRecord(): PendingCommandRecord? {
        check(!Files.exists(temporary.toPath(), java.nio.file.LinkOption.NOFOLLOW_LINKS)) { "Incomplete pending write" }
        return io.read(file)?.let(PendingRecordCodec::decode)
    }
    override suspend fun load(): PendingCommandRecord? = withContext(Dispatchers.IO) { mutex.withLock { readRecord() } }
    override suspend fun save(record: PendingCommandRecord) = withContext(Dispatchers.IO) { mutex.withLock {
        val encoded = PendingRecordCodec.encode(record)
        val previous = readRecord()
        check(previous == null || previous == record) { "Unresolved pending command" }
        if (previous == record) return@withLock
        io.write(temporary, encoded)
        check(io.read(temporary)?.contentEquals(encoded) == true) { "Pending write verification failed" }
        io.replace(temporary, file)
        check(readRecord() == record) { "Pending replace verification failed" }
    } }
    override suspend fun clear(commandID: UUID) = withContext(Dispatchers.IO) { mutex.withLock {
        val previous = readRecord()
        check(previous == null || previous.commandID == commandID) { "Pending command changed" }
        io.delete(file)
        check(readRecord() == null)
    } }
    override suspend fun discard() = withContext(Dispatchers.IO) { mutex.withLock {
        io.delete(temporary); io.delete(file)
        check(readRecord() == null)
    } }
}
