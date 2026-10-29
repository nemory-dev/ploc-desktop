package dev.nemory.ploc.android

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import dev.nemory.ploc.client.DeviceSigner
import dev.nemory.ploc.client.HostConnection
import dev.nemory.ploc.client.PairingProtocol
import java.security.KeyPairGenerator
import java.security.KeyStore
import java.security.Signature
import java.security.spec.ECGenParameterSpec
import org.json.JSONObject
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock

/** The private key remains in Android Keystore. No token, private key or provider login is exported. */
class AndroidDeviceIdentity : DeviceSigner {
    private val alias = "ploc.pairing.device.v1"
    private val store = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
    init {
        if (!store.containsAlias(alias)) {
            KeyPairGenerator.getInstance(KeyProperties.KEY_ALGORITHM_EC, "AndroidKeyStore").apply {
                initialize(KeyGenParameterSpec.Builder(alias, KeyProperties.PURPOSE_SIGN or KeyProperties.PURPOSE_VERIFY)
                    .setAlgorithmParameterSpec(ECGenParameterSpec("secp256r1"))
                    .setDigests(KeyProperties.DIGEST_SHA256).build())
            }.generateKeyPair()
        }
    }
    override val publicKey: ByteArray get() = store.getCertificate(alias).publicKey.encoded
    override fun sign(message: ByteArray): ByteArray = Signature.getInstance("SHA256withECDSA").run {
        initSign(store.getKey(alias, null) as java.security.PrivateKey); update(message); sign()
    }
}
interface PairedHostPersistence {
    suspend fun load(): HostConnection?
    suspend fun save(connection: HostConnection)
    suspend fun forget()
}
class PairedHostStore(context: Context) : PairedHostPersistence {
    companion object { private val mutex = Mutex() }
    private val preferences = context.getSharedPreferences("paired-host-v1", Context.MODE_PRIVATE)
    override suspend fun load(): HostConnection? = withContext(Dispatchers.IO) { mutex.withLock { preferences.getString("connection", null)?.let { text ->
        val value = JSONObject(text)
        HostConnection(value.getString("endpoint"), value.getString("certificate")).also(PairingProtocol::validateConnection)
    }
    } }
    override suspend fun save(connection: HostConnection) = withContext(Dispatchers.IO) { mutex.withLock {
        PairingProtocol.validateConnection(connection)
        val text = JSONObject().put("endpoint", connection.endpoint).put("certificate", connection.certificate).toString()
        check(preferences.edit().putString("connection", text).commit()) { "Connection persistence failed" }
    } }
    override suspend fun forget() = withContext(Dispatchers.IO) { mutex.withLock { check(preferences.edit().clear().commit()) } }
}
