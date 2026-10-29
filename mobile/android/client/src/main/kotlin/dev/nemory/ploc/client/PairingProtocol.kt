package dev.nemory.ploc.client

import java.io.ByteArrayInputStream
import java.net.URI
import java.security.MessageDigest
import java.security.cert.CertificateFactory
import java.security.cert.X509Certificate
import java.time.Instant
import java.util.Base64
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json

@Serializable data class HostConnection(val endpoint: String, val certificate: String)
@Serializable data class PairingOffer(val version: Int, val endpoint: String, val certificate: String, val token: String, val expiresAt: Long) {
    fun connection() = HostConnection(endpoint, certificate)
}
interface DeviceSigner { val publicKey: ByteArray; fun sign(message: ByteArray): ByteArray }
class PairingOfferExpired : IllegalArgumentException()
object PairingProtocol {
    internal val json = Json { encodeDefaults = true }
    fun parseOffer(text: String, nowSeconds: Long = Instant.now().epochSecond): PairingOffer {
        require(text.length <= 16_384 && text.startsWith("ploc-pair:v1:"))
        val raw = Base64.getUrlDecoder().decode(text.removePrefix("ploc-pair:v1:"))
        val offer = json.decodeFromString<PairingOffer>(raw.decodeToString(throwOnInvalidSequence = true))
        require(offer.version == 1)
        if (offer.expiresAt <= nowSeconds) throw PairingOfferExpired()
        require(offer.expiresAt <= nowSeconds + 180)
        require(Base64.getDecoder().decode(offer.token).size == 32)
        validateConnection(offer.connection())
        return offer
    }
    fun validateConnection(connection: HostConnection) {
        require(connection.endpoint.length <= 128)
        val uri = URI(connection.endpoint)
        require(uri.scheme == "https" && uri.port in 1..65535 && uri.rawPath.isNullOrEmpty() &&
            uri.rawQuery == null && uri.rawFragment == null && uri.rawUserInfo == null && privateIPv4(uri.host ?: ""))
        certificate(connection).let { cert ->
            cert.checkValidity()
            require(cert.publicKey is java.security.interfaces.ECPublicKey) { "Unsupported TLS public key: ${cert.publicKey.algorithm}" }
            cert.verify(cert.publicKey)
        }
    }
    internal fun certificate(connection: HostConnection): X509Certificate {
        require(connection.certificate.length <= 8192)
        val bytes = Base64.getDecoder().decode(connection.certificate)
        val stream = ByteArrayInputStream(bytes)
        val cert = CertificateFactory.getInstance("X.509").generateCertificate(stream) as X509Certificate
        require(stream.available() == 0 && cert.encoded.contentEquals(bytes))
        return cert
    }
    private fun privateIPv4(host: String): Boolean {
        val parts = host.split('.')
        if (parts.size != 4) return false
        val numbers = parts.map { it.toIntOrNull() ?: return false }
        if (numbers.any { it !in 0..255 } || parts.zip(numbers).any { (text, number) -> text != number.toString() }) return false
        return numbers[0] in listOf(10, 127) || (numbers[0] == 192 && numbers[1] == 168) || (numbers[0] == 172 && numbers[1] in 16..31)
    }
    fun digest(bytes: ByteArray): String = MessageDigest.getInstance("SHA-256").digest(bytes).joinToString("") { "%02x".format(it) }
    fun signingMessage(hostID: String, nonce: String, body: ByteArray): ByteArray = "ploc-device-v1\n$hostID\n$nonce\n${digest(body)}".toByteArray(Charsets.UTF_8)
}
