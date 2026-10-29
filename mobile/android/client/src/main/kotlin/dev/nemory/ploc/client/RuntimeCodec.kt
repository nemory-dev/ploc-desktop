package dev.nemory.ploc.client

import java.util.Base64
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.*

/** Transport limits apply before JSON decoding; unknown fields are forward-compatible. */
object RuntimeCodec {
    const val MAX_PAYLOAD = 1_048_576
    const val MAX_RUNS = 64
    private val json = Json { ignoreUnknownKeys = true; encodeDefaults = true }
    fun decodeFrame(bytes: ByteArray): ClientFrame = decode {
        require(bytes.size <= MAX_PAYLOAD)
        checkError(bytes)
        val frame = json.decodeFromString<ClientFrame>(bytes.decodeToString(throwOnInvalidSequence = true))
        require(frame.handshake.maxPayload in 1..MAX_PAYLOAD)
        require(frame.snapshot.revision >= 0 && frame.snapshot.eventSequence >= 0)
        require(frame.snapshot.runs.size <= MAX_RUNS && frame.approvals.size <= 64)
        require(frame.snapshot.runs.map { it.id }.toSet().size == frame.snapshot.runs.size)
        require(frame.approvals.map { it.id }.toSet().size == frame.approvals.size)
        frame.access?.let { require(it.alias.toByteArray().size <= 4096 && it.actions.size <= 32) }
        frame.snapshot.runs.forEach {
            require(it.goal.toByteArray().size <= 4096)
            it.outputStatus?.let { status -> require(status.retainedBytes >= 0 && status.discardedBytes >= 0) }
        }
        frame.approvals.forEach {
            require(it.scope.approvalRevision > 0 && it.detail.toByteArray().size <= 65_536)
            require(it.scope.targetHash.matches(Regex("[0-9a-fA-F]{64}")))
            require(it.questions.size <= 32 && it.questions.map { q -> q.id }.toSet().size == it.questions.size)
            it.questions.forEach { q ->
                require(q.id.toByteArray().size in 1..1024 && q.text.toByteArray().size <= 16_384 && q.options.size <= 64)
                require(q.options.all { option -> option.toByteArray().size <= 16_384 })
            }
            it.expiryInstant()
        }
        frame
    }
    fun encodeFrame(frame: ClientFrame): ByteArray = json.encodeToString(frame).encodeToByteArray()
    fun encodeCommand(command: RuntimeCommand): ByteArray = json.encodeToString(command).encodeToByteArray().also { require(it.size <= MAX_PAYLOAD) }
    /** The Mac hashes its decoded Codable command: sorted keys, omitted optionals, uppercase UUIDs, escaped slashes. */
    fun commandHash(command: RuntimeCommand): String {
        val uuidFields = setOf("commandID", "storageID", "serviceEpoch", "workspaceID", "runID", "approvalID", "taskID",
            "runGeneration", "providerConnectionGeneration")
        fun canonical(value: JsonElement, field: String? = null, answer: Boolean = false): JsonElement = when (value) {
            is JsonObject -> JsonObject(value.filterValues { it !is JsonNull }.toSortedMap().mapValues { (key, child) ->
                canonical(child, key, answer || field == "answers")
            })
            is JsonArray -> JsonArray(value.map { canonical(it) })
            is JsonPrimitive -> if (!answer && field in uuidFields && value.isString) JsonPrimitive(value.content.uppercase(java.util.Locale.ROOT)) else value
        }
        val bytes = canonical(json.encodeToJsonElement(command)).toString().replace("/", "\\/").encodeToByteArray()
        return java.security.MessageDigest.getInstance("SHA-256").digest(bytes).joinToString("") { "%02x".format(it) }
    }
    fun decodeCommand(bytes: ByteArray): RuntimeCommand = decode {
        require(bytes.size <= MAX_PAYLOAD)
        json.decodeFromString<RuntimeCommand>(bytes.decodeToString(throwOnInvalidSequence = true))
    }
    fun encodeReceipt(receipt: Receipt): ByteArray = json.encodeToString(receipt).encodeToByteArray()
    fun decodeReceipt(bytes: ByteArray): Receipt = decode {
        require(bytes.size <= MAX_PAYLOAD)
        checkError(bytes)
        json.decodeFromString<Receipt>(bytes.decodeToString(throwOnInvalidSequence = true)).also {
            require(it.acceptedRevision >= 0 && it.eventSequence >= 0 && it.payloadHash.matches(Regex("[0-9a-fA-F]{64}")))
            require(it.delivery in setOf("notDispatched", "dispatching", "written", "observed", "unknown"))
        }
    }
    fun encodeEvents(page: EventPage): ByteArray = json.encodeToString(page).encodeToByteArray()
    fun decodeEvents(bytes: ByteArray): EventPage = decode {
        require(bytes.size <= 256 * 1024)
        checkError(bytes)
        json.decodeFromString<EventPage>(bytes.decodeToString(throwOnInvalidSequence = true)).also { page ->
            require(page.nextSequence >= 0 && page.events.size <= 1024)
            page.events.forEach {
                require(it.sequence > 0)
                if (it.kind == "output") require(it.outputCoverage != null || it.bytes != null && it.stream in listOf("stdout", "stderr"))
                outputBytes(it)
            }
        }
    }
    fun outputBytes(event: RuntimeEvent): ByteArray = decode {
        if (event.bytes == null) byteArrayOf()
        else Base64.getDecoder().decode(event.bytes).also { require(it.size <= 65_536) }
    }
    private fun checkError(bytes: ByteArray) {
        val element = json.parseToJsonElement(bytes.decodeToString(throwOnInvalidSequence = true))
        if (element is JsonObject && "error" in element) throw RuntimeWireException(json.decodeFromJsonElement<RuntimeErrorEnvelope>(element).error)
    }
    private inline fun <T> decode(block: () -> T): T = try { block() } catch (error: RuntimeWireException) { throw error } catch (_: Exception) { throw ProtocolProblem() }
}
