package dev.nemory.ploc.client

import java.util.Base64
import java.util.concurrent.atomic.AtomicLong
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.withContext
import kotlinx.serialization.Serializable
import kotlinx.serialization.encodeToString

@Serializable private data class SignedRequest(val publicKey: String, val nonce: String, val body: String, val signature: String)
@Serializable private data class NonceReply(val nonce: String)

/** Owns challenge → signature → POST ordering independently from HTTPS certificate policy. */
internal class DeviceRequestExchange(private val hostID: String, private val signer: DeviceSigner,
    private val ioDispatcher: CoroutineDispatcher = Dispatchers.IO, private val post: (String, ByteArray) -> ByteArray) {
    private val generation = AtomicLong()
    fun invalidate() { generation.incrementAndGet() }
    suspend fun request(bytes: ByteArray): ByteArray {
        val token = generation.get()
        return withContext(ioDispatcher) {
        currentCoroutineContext().ensureActive()
        if (generation.get() != token) throw ProtocolProblem(ClientProblem.DISCONNECTED)
        require(bytes.size <= 65_536)
        val nonce = PairingProtocol.json.decodeFromString<NonceReply>(post("/v1/challenge", "{}".toByteArray()).decodeToString()).nonce
        currentCoroutineContext().ensureActive()
        if (generation.get() != token) throw ProtocolProblem(ClientProblem.DISCONNECTED)
        require(Base64.getDecoder().decode(nonce).size == 32)
        val base64 = Base64.getEncoder()
        val proof = SignedRequest(base64.encodeToString(signer.publicKey), nonce, base64.encodeToString(bytes),
            base64.encodeToString(signer.sign(PairingProtocol.signingMessage(hostID, nonce, bytes))))
        currentCoroutineContext().ensureActive()
        if (generation.get() != token) throw ProtocolProblem(ClientProblem.DISCONNECTED)
        post("/v1/request", PairingProtocol.json.encodeToString(proof).toByteArray(Charsets.UTF_8))
        }
    }
}
