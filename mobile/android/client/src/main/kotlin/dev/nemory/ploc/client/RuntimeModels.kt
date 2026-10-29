@file:kotlinx.serialization.UseSerializers(dev.nemory.ploc.client.UuidSerializer::class)

package dev.nemory.ploc.client

import java.time.Instant
import java.util.UUID
import kotlin.math.floor
import kotlinx.serialization.KSerializer
import kotlinx.serialization.Serializable
import kotlinx.serialization.descriptors.PrimitiveKind
import kotlinx.serialization.descriptors.PrimitiveSerialDescriptor
import kotlinx.serialization.encoding.Decoder
import kotlinx.serialization.encoding.Encoder
import kotlinx.serialization.json.JsonDecoder
import kotlinx.serialization.json.JsonEncoder
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.jsonPrimitive

object UuidSerializer : KSerializer<UUID> {
    override val descriptor = PrimitiveSerialDescriptor("UUID", PrimitiveKind.STRING)
    override fun serialize(encoder: Encoder, value: UUID) = encoder.encodeString(value.toString())
    override fun deserialize(decoder: Decoder): UUID {
        val text = decoder.decodeString()
        require(text.matches(Regex("[0-9a-fA-F]{8}(-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}")))
        return UUID.fromString(text)
    }
}

@Serializable(with = WireIdSerializer::class)
sealed interface WireId {
    data class Number(val value: Long) : WireId
    data class Text(val value: String) : WireId
}
object WireIdSerializer : KSerializer<WireId> {
    override val descriptor = PrimitiveSerialDescriptor("WireID", PrimitiveKind.STRING)
    override fun serialize(encoder: Encoder, value: WireId) {
        val primitive = when (value) { is WireId.Number -> JsonPrimitive(value.value); is WireId.Text -> JsonPrimitive(value.value) }
        (encoder as JsonEncoder).encodeJsonElement(primitive)
    }
    override fun deserialize(decoder: Decoder): WireId {
        val primitive = (decoder as JsonDecoder).decodeJsonElement().jsonPrimitive
        return if (primitive.isString) WireId.Text(primitive.content)
        else WireId.Number(requireNotNull(primitive.content.toLongOrNull()))
    }
}

@Serializable data class Handshake(
    val protocolMajor: Int, val schemaMajor: Int? = null, val serviceEpoch: UUID,
    val clientConnectionID: UUID, val maxPayload: Int, val capabilities: List<String>,
)
@Serializable data class RunSnapshot(
    val id: UUID, val generation: UUID, val commandID: UUID, val goal: String,
    val state: String, val exitCode: Int? = null, val outputTruncated: Boolean = false, val outputStatus: OutputStatus? = null,
) {
    val isActive: Boolean get() = state in setOf("preparing", "running", "stopping")
    val isUncertain: Boolean get() = state !in setOf("preparing", "running", "stopping", "exited", "failed", "interrupted")
}
@Serializable data class OutputStatus(val coverage: String, val retainedBytes: Long = 0, val discardedBytes: Long = 0,
    val reason: String? = null, val purgeCommandID: UUID? = null, val checkpoint: String? = null)
@Serializable data class Snapshot(
    val eventSequence: Long, val storageID: UUID, val workspaceID: UUID,
    val revision: Long, val runs: List<RunSnapshot>,
)
@Serializable data class ApprovalScope(
    val storageID: UUID, val serviceEpoch: UUID, val workspaceID: UUID, val taskID: UUID,
    val runID: UUID, val runGeneration: UUID, val providerConnectionGeneration: UUID,
    val providerSessionID: String, val turnID: String, val wireID: WireId,
    val method: String, val targetHash: String, val approvalRevision: Long,
)
@Serializable data class InputQuestion(val id: String, val text: String, val options: List<String> = emptyList(), val secret: Boolean = false)
@Serializable data class Approval(
    val id: UUID, val scope: ApprovalScope, val detail: String, val questions: List<InputQuestion> = emptyList(),
    val canAllow: Boolean, val expiresAt: Double, val state: String,
) {
    /** Foundation's default Codable Date counts seconds since 2001-01-01. */
    fun expiryInstant(): Instant {
        require(expiresAt.isFinite() && expiresAt in -1.0e11..1.0e11)
        val seconds = floor(expiresAt).toLong()
        return Instant.ofEpochSecond(seconds + 978_307_200L, ((expiresAt - seconds) * 1_000_000_000).toLong())
    }
}
@Serializable data class WorkspaceAccess(val mode: String, val alias: String, val generation: UUID, val actions: List<String>)
@Serializable data class ClientFrame(val handshake: Handshake, val snapshot: Snapshot, val approvals: List<Approval> = emptyList(), val access: WorkspaceAccess? = null)
@Serializable data class ApprovalAnswer(val approvalID: UUID, val scope: ApprovalScope, val allow: Boolean, val answers: Map<String, String> = emptyMap())
@Serializable data class StartTask(val goal: String)
@Serializable data class RuntimeCommand(
    val commandID: UUID, val kind: String, val storageID: UUID, val serviceEpoch: UUID,
    val workspaceID: UUID, val expectedRevision: Long, val startTask: StartTask? = null,
    val runID: UUID? = null, val approvalAnswer: ApprovalAnswer? = null,
)
@Serializable data class Receipt(
    val commandID: UUID, val payloadHash: String, val acceptedRevision: Long,
    val runID: UUID, val delivery: String, val eventSequence: Long,
    val approvalID: UUID? = null, val payloadHashScheme: String? = null,
    val commandKind: String? = null, val acceptedServiceEpoch: UUID? = null,
)
@Serializable data class RuntimeEvent(
    val sequence: Long, val kind: String, val runID: UUID, val state: String? = null,
    val stream: String? = null, val bytes: String? = null, val outputCoverage: String? = null,
)
@Serializable data class EventPage(val nextSequence: Long, val events: List<RuntimeEvent>, val hasMore: Boolean)

enum class ClientProblem {
    AUTHENTICATION, INVALID_DATA, INCOMPATIBLE, DISCONNECTED, HOST_CHANGED, STALE_APPROVAL, EXPIRED_APPROVAL,
    PENDING_STORAGE, PENDING_CLEANUP, ACCESS_CHANGED, STORAGE_BLOCKED, QUOTA_EXCEEDED, ALREADY_DECIDED, QUESTIONS_REQUIRED, ACTIVE_RUN, HISTORY_LIMIT, INVALID_GOAL, REQUEST_TOO_LARGE, TRANSPORT, OUTCOME_UNKNOWN, EVENT_GAP, UNSUPPORTED,
}
class ProtocolProblem(val reason: ClientProblem = ClientProblem.INVALID_DATA) : Exception(reason.name)

@Serializable data class SharedExecuteRequest(val operation: String = "execute", val accessGeneration: UUID, val command: RuntimeCommand)
@Serializable data class RuntimeErrorEnvelope(val error: RuntimeWireError)
@Serializable data class RuntimeWireError(val code: String, val commandID: UUID? = null, val acceptance: String = "uncertain") {
    val effectiveAcceptance: String get() = if (code in knownCodes && acceptance == "rejectedBeforeCommit") acceptance else "uncertain"
    companion object {
        val knownCodes = setOf("notReady", "unsupported", "versionMismatch", "payloadTooLarge", "malformed", "handshakeRequired",
            "connectionLost", "invalidScope", "staleEpoch", "staleRevision", "conflict", "workspaceBusy", "notFound", "storageBlocked",
            "quotaExceeded", "accessChanged", "alreadyDecided")
    }
}

class RuntimeWireException(val wireError: RuntimeWireError) : Exception(wireError.code)
