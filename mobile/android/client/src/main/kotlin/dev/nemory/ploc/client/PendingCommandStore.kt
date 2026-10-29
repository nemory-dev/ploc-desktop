@file:kotlinx.serialization.UseSerializers(dev.nemory.ploc.client.UuidSerializer::class)

package dev.nemory.ploc.client

import java.util.UUID
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.serialization.Serializable
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json

enum class RuntimeClientMode(val storageValue: String) {
    OFFLINE_SYNTHETIC("offlineSynthetic"), LEGACY_SYNTHETIC_REMOTE("legacySyntheticRemote"), SHARED_WORKSPACE("sharedWorkspace"), UNKNOWN("unknown"),
}

/** Recovery metadata only: never contains command bodies, goals, questions or answers. */
@Serializable data class PendingCommandRecord(
    val version: Int = 1, val hostFingerprint: String, val storageID: UUID, val workspaceID: UUID,
    val commandID: UUID, val payloadHashScheme: String, val payloadHash: String?, val runID: UUID?,
    val kind: String, val approvalID: UUID?, val serviceEpochAtSend: UUID,
    val mode: String = if (hostFingerprint == RuntimeBinding.SYNTHETIC) "offlineSynthetic" else "sharedWorkspace",
) {
    fun validate() {
        require(version == 1 && (hostFingerprint == RuntimeBinding.SYNTHETIC || hostFingerprint.matches(Regex("[a-f0-9]{64}"))))
        require(kind in setOf("startTask", "interruptRun", "answerApproval"))
        require(kind == "startTask" || runID != null)
        require(mode in setOf("offlineSynthetic", "legacySyntheticRemote", "sharedWorkspace"))
        require((mode == "offlineSynthetic") == (hostFingerprint == RuntimeBinding.SYNTHETIC))
        require(kind != "startTask" || mode != "sharedWorkspace")
        require((kind == "answerApproval") == (approvalID != null))
        require(when (payloadHashScheme) {
            "sha256" -> payloadHash?.matches(Regex("[a-f0-9]{64}")) == true
            "epochKeyed" -> payloadHash == null && kind == "answerApproval" && hostFingerprint != RuntimeBinding.SYNTHETIC
            else -> false
        })
    }
    fun matches(receipt: Receipt, allowLegacySHA: Boolean): Boolean {
        if (receipt.commandID != commandID || (runID != null && receipt.runID != runID)) return false
        if (allowLegacySHA && receipt.payloadHashScheme == null) {
            if (receipt.commandKind != null && receipt.commandKind != kind || receipt.approvalID != null && receipt.approvalID != approvalID ||
                receipt.acceptedServiceEpoch != null && receipt.acceptedServiceEpoch != serviceEpochAtSend) return false
            return payloadHashScheme == "sha256" && receipt.payloadHash == payloadHash
        }
        if (receipt.commandKind != kind || receipt.approvalID != approvalID || receipt.acceptedServiceEpoch != serviceEpochAtSend ||
            receipt.payloadHashScheme != payloadHashScheme) return false
        return if (payloadHashScheme == "sha256") receipt.payloadHash == payloadHash else payloadHash == null && receipt.payloadHash.matches(Regex("[0-9a-fA-F]{64}"))
    }
}
class RuntimeBinding private constructor(val hostFingerprint: String, val synthetic: Boolean) {
    companion object {
        const val SYNTHETIC = "offline-synthetic-v1"
        fun synthetic() = RuntimeBinding(SYNTHETIC, true)
        fun authenticated(hostFingerprint: String): RuntimeBinding {
            require(hostFingerprint.matches(Regex("[a-f0-9]{64}")))
            return RuntimeBinding(hostFingerprint, false)
        }
    }
}
interface PendingCommandStore {
    suspend fun load(): PendingCommandRecord?
    suspend fun save(record: PendingCommandRecord)
    suspend fun clear(commandID: UUID)
    /** Explicit user discard after checking the Mac; this does not cancel execution. */
    suspend fun discard()
}
class InMemoryPendingCommandStore : PendingCommandStore {
    private val mutex = Mutex()
    private var record: PendingCommandRecord? = null
    override suspend fun load() = mutex.withLock { record }
    override suspend fun save(record: PendingCommandRecord) = mutex.withLock {
        record.validate(); check(this.record == null || this.record == record); this.record = record
    }
    override suspend fun clear(commandID: UUID) = mutex.withLock {
        check(record == null || record?.commandID == commandID); record = null
    }
    override suspend fun discard() = mutex.withLock { record = null }
}
object PendingRecordCodec {
    const val MAX_BYTES = 65_536
    private val json = Json { encodeDefaults = true }
    fun encode(record: PendingCommandRecord): ByteArray {
        record.validate()
        return json.encodeToString(record).encodeToByteArray().also { require(it.size <= MAX_BYTES) }
    }
    fun decode(bytes: ByteArray): PendingCommandRecord {
        require(bytes.size in 1..MAX_BYTES)
        return json.decodeFromString<PendingCommandRecord>(bytes.decodeToString(throwOnInvalidSequence = true)).also { it.validate() }
    }
}
