package dev.nemory.ploc.client

import java.util.Base64
import org.junit.Assert.*
import org.junit.Test

class PairingProtocolTest {
    @Test fun signatureInputBindsNonceAndExactBodyBytes() {
        val input = PairingProtocol.signingMessage("host", "nonce", "{}".toByteArray()).decodeToString()
        assertEquals("ploc-device-v1\nhost\nnonce\n44136fa355b3678a1146ad16f7e8649e94fb4fc21fe77e8310c060f61caaff8a", input)
        assertFalse(input == PairingProtocol.signingMessage("other-host", "nonce2", "{}".toByteArray()).decodeToString())
        assertFalse(input == PairingProtocol.signingMessage("host", "nonce", "{ }".toByteArray()).decodeToString())
    }
    private fun certificate(): String {
        val bytes = javaClass.classLoader!!.getResourceAsStream("pairing-test-cert.pem")!!.use { it.readBytes() }
        val cert = java.security.cert.CertificateFactory.getInstance("X.509").generateCertificate(bytes.inputStream())
        return Base64.getEncoder().encodeToString(cert.encoded)
    }
    private fun qr(endpoint: String = "https://127.0.0.1:443", expiry: Long, version: Int = 1, token: String = Base64.getEncoder().encodeToString(ByteArray(32))): String {
        val json = """{"version":$version,"endpoint":"$endpoint","certificate":"${certificate()}","token":"$token","expiresAt":$expiry}"""
        return "ploc-pair:v1:" + Base64.getUrlEncoder().withoutPadding().encodeToString(json.toByteArray())
    }
    @Test fun validQrNeedsUnexpiredShortOfferAndSupportedVersion() {
        val now = java.time.Instant.now().epochSecond
        assertEquals("https://127.0.0.1:443", PairingProtocol.parseOffer(qr(expiry = now + 120), now).endpoint)
        for (bad in listOf(qr(expiry = now), qr(expiry = now + 181), qr(expiry = now + 120, version = 2), qr(expiry = now + 120, token = "AA=="))) {
            try { PairingProtocol.parseOffer(bad, now); fail("Invalid QR accepted") } catch (_: IllegalArgumentException) { }
        }
    }
    @Test fun malformedQrCannotSelectAnExternalOrCleartextEndpoint() {
        val cert = certificate()
        for (endpoint in listOf("http://192.168.1.2:443", "https://example.com:443", "https://8.8.8.8:443", "https://127.0.0.1:443/path", "https://user@127.0.0.1:443", "https://127.0.0.1:443#x")) {
            val json = """{"version":1,"endpoint":"$endpoint","certificate":"$cert","token":"${Base64.getEncoder().encodeToString(ByteArray(32))}","expiresAt":${java.time.Instant.now().epochSecond + 120}}"""
            val qr = "ploc-pair:v1:" + Base64.getUrlEncoder().withoutPadding().encodeToString(json.toByteArray())
            try { PairingProtocol.parseOffer(qr); fail(endpoint) } catch (_: IllegalArgumentException) { }
        }
    }
}
