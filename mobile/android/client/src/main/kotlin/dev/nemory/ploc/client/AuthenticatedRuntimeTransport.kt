package dev.nemory.ploc.client

import java.net.Proxy
import java.net.URL
import java.security.KeyStore
import java.security.cert.CertificateException
import java.security.cert.X509Certificate
import java.util.UUID
import javax.net.ssl.HttpsURLConnection
import javax.net.ssl.SSLContext
import javax.net.ssl.TrustManagerFactory
import javax.net.ssl.X509TrustManager
import kotlinx.serialization.Serializable
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.*

@Serializable private data class PairStatus(val status: String)

/** HTTPS with the QR certificate as the only trust anchor, exact leaf pin, default hostname
 * verification and per-request Keystore proof. Fixed-length POSTs are never retried by us. */
class AuthenticatedRuntimeTransport(val connection: HostConnection, private val signer: DeviceSigner) : RuntimeTransport {
    private val json = PairingProtocol.json
    private val pinned = PairingProtocol.certificate(connection)
    private val factory = run {
        PairingProtocol.validateConnection(connection)
        val store = KeyStore.getInstance(KeyStore.getDefaultType()).apply { load(null); setCertificateEntry("paired-host", pinned) }
        val managers = TrustManagerFactory.getInstance(TrustManagerFactory.getDefaultAlgorithm()).apply { init(store) }
        val delegate = managers.trustManagers.filterIsInstance<X509TrustManager>().single()
        val trust = object : X509TrustManager {
            override fun getAcceptedIssuers(): Array<X509Certificate> = arrayOf(pinned)
            override fun checkClientTrusted(chain: Array<out X509Certificate>?, authType: String?) { throw CertificateException("Client certificates not supported") }
            override fun checkServerTrusted(chain: Array<out X509Certificate>?, authType: String?) {
                if (chain.isNullOrEmpty() || !chain[0].encoded.contentEquals(pinned.encoded)) throw CertificateException("Paired host changed")
                chain[0].checkValidity()
                delegate.checkServerTrusted(chain, authType)
            }
        }
        SSLContext.getInstance("TLS").apply { init(null, arrayOf(trust), null) }.socketFactory
    }
    val hostFingerprint: String get() = PairingProtocol.digest(pinned.encoded)
    val deviceID: String get() = PairingProtocol.digest(signer.publicKey)
    suspend fun pair(offer: PairingOffer, name: String): String {
        require(offer.connection() == connection && java.time.Instant.now().epochSecond < offer.expiresAt && name.toByteArray().size in 1..80)
        return status(request(buildJsonObject { put("operation", "pair"); put("token", offer.token); put("name", name) }))
    }
    suspend fun pairingStatus(): String = status(request(buildJsonObject { put("operation", "pairStatus") }))
    private fun status(bytes: ByteArray): String = json.decodeFromString<PairStatus>(bytes.decodeToString()).status.also {
        require(it in setOf("pending", "approved"))
    }
    override suspend fun readState(): ByteArray = request(buildJsonObject { put("operation", "state") })
    override suspend fun events(after: Long): ByteArray = request(buildJsonObject { put("operation", "events"); put("after", after) })
    override suspend fun send(command: ByteArray): ByteArray {
        require(command.size <= 65_000)
        return request(buildJsonObject { put("operation", "execute"); put("command", json.parseToJsonElement(command.decodeToString(throwOnInvalidSequence = true))) })
    }
    override suspend fun sendShared(command: ByteArray, accessGeneration: UUID): ByteArray {
        require(command.size <= 65_000)
        return request(buildJsonObject { put("operation", "execute"); put("accessGeneration", accessGeneration.toString())
            put("command", json.parseToJsonElement(command.decodeToString(throwOnInvalidSequence = true))) })
    }
    override suspend fun receipt(commandID: UUID): ByteArray = request(buildJsonObject { put("operation", "receipt"); put("commandID", commandID.toString()) })
    private val exchange = DeviceRequestExchange(PairingProtocol.digest(pinned.encoded), signer, post = ::post)
    override fun invalidatePendingRequests() = exchange.invalidate()
    private suspend fun request(body: JsonObject): ByteArray = exchange.request(json.encodeToString(body).toByteArray(Charsets.UTF_8))
    private fun post(path: String, body: ByteArray): ByteArray {
        val conn = URL(connection.endpoint + path).openConnection(Proxy.NO_PROXY) as HttpsURLConnection
        try {
            conn.sslSocketFactory = factory
            // Keep the platform hostname verifier: the paired cert must name the QR IP in SAN.
            conn.connectTimeout = 3500; conn.readTimeout = 3500
            conn.instanceFollowRedirects = false; conn.useCaches = false
            conn.requestMethod = "POST"; conn.doOutput = true
            conn.setRequestProperty("Content-Type", "application/json")
            conn.setFixedLengthStreamingMode(body.size)
            conn.outputStream.use { it.write(body) }
            if (conn.responseCode != 200) throw ProtocolProblem(ClientProblem.AUTHENTICATION)
            val declared = conn.getHeaderFieldLong("Content-Length", -1)
            require(declared in 1..RuntimeCodec.MAX_PAYLOAD.toLong())
            val bytes = conn.inputStream.use { it.readNBytesCompat(RuntimeCodec.MAX_PAYLOAD + 1) }
            require(bytes.size == declared.toInt())
            return bytes
        } finally { conn.disconnect() }
    }
}
private fun java.io.InputStream.readNBytesCompat(maximum: Int): ByteArray {
    val result = java.io.ByteArrayOutputStream()
    val buffer = ByteArray(8192)
    while (result.size() < maximum) {
        val count = read(buffer, 0, minOf(buffer.size, maximum - result.size()))
        if (count < 0) break
        result.write(buffer, 0, count)
    }
    return result.toByteArray()
}
