package dev.nemory.ploc.client

import java.util.Base64
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicInteger
import kotlinx.coroutines.*
import kotlinx.coroutines.test.*
import org.junit.Assert.*
import org.junit.Test

class DeviceRequestExchangeTest {
    private val signer = object : DeviceSigner {
        override val publicKey = ByteArray(91)
        override fun sign(message: ByteArray) = ByteArray(70)
    }
    @OptIn(ExperimentalCoroutinesApi::class)
    @Test fun queuedIoCannotAdoptANewGenerationAfterDisconnect() = runTest {
        val posts = AtomicInteger()
        val exchange = DeviceRequestExchange("host", signer, StandardTestDispatcher(testScheduler)) { path, _ ->
            posts.incrementAndGet()
            if (path == "/v1/challenge") """{"nonce":"${Base64.getEncoder().encodeToString(ByteArray(32))}"}""".toByteArray() else "{}".toByteArray()
        }
        val request = async(start = CoroutineStart.UNDISPATCHED) { runCatching { exchange.request("{}".toByteArray()) } }
        exchange.invalidate()
        advanceUntilIdle(); request.await()
        assertEquals("Queued IO must retain its original generation", 0, posts.get())
    }
    @Test fun disconnectDuringChallengeNeverPostsTheCommand() = runBlocking {
        val entered = CountDownLatch(1); val release = CountDownLatch(1); val posts = AtomicInteger()
        val exchange = DeviceRequestExchange("host", signer) { path, _ ->
            if (path == "/v1/challenge") {
                entered.countDown(); check(release.await(5, TimeUnit.SECONDS))
                """{"nonce":"${Base64.getEncoder().encodeToString(ByteArray(32))}"}""".toByteArray()
            } else { posts.incrementAndGet(); "{}".toByteArray() }
        }
        val request = async(Dispatchers.Default) { runCatching { exchange.request("{}".toByteArray()) } }
        assertTrue(entered.await(5, TimeUnit.SECONDS))
        exchange.invalidate(); release.countDown(); request.await()
        assertEquals("No command POST may follow an invalidated challenge", 0, posts.get())
    }
    @Test fun cancellationDuringBlockingChallengeNeverPostsTheCommand() = runBlocking {
        val entered = CountDownLatch(1); val release = CountDownLatch(1); val posts = AtomicInteger()
        val exchange = DeviceRequestExchange("host", signer) { path, _ ->
            if (path == "/v1/challenge") {
                entered.countDown(); check(release.await(5, TimeUnit.SECONDS))
                """{"nonce":"${Base64.getEncoder().encodeToString(ByteArray(32))}"}""".toByteArray()
            } else { posts.incrementAndGet(); "{}".toByteArray() }
        }
        val request = launch(Dispatchers.Default) { exchange.request("{}".toByteArray()) }
        assertTrue(entered.await(5, TimeUnit.SECONDS))
        request.cancel(); release.countDown(); request.join()
        assertEquals("Cancellation must be checked after blocking IO", 0, posts.get())
    }
}
