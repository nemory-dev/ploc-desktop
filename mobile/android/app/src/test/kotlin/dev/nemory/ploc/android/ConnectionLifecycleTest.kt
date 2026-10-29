package dev.nemory.ploc.android

import dev.nemory.ploc.client.HostConnection
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.test.*
import org.junit.Assert.*
import org.junit.Test

@OptIn(ExperimentalCoroutinesApi::class)
class ConnectionLifecycleTest {
    private class Store : PairedHostPersistence {
        val delayed = CompletableDeferred<HostConnection?>()
        var cancelled = false
        override suspend fun load(): HostConnection? = try { delayed.await() } catch (error: kotlinx.coroutines.CancellationException) { cancelled = true; throw error }
        override suspend fun save(connection: HostConnection) { }
        override suspend fun forget() { }
    }
    private fun fixture(): ByteArray = java.io.File(System.getProperty("ploc.test.fixture")).readBytes()
    @Test fun delayedSavedHostCannotOverwriteSyntheticSelection() = runTest {
        Dispatchers.setMain(StandardTestDispatcher(testScheduler))
        try {
            val store = Store(); val model = WorkspaceViewModel(fixture(), store)
            model.connect(); runCurrent()
            model.useSynthetic(); runCurrent()
            runCurrent(); assertTrue("Old restore job must be cancelled", store.cancelled)
            store.delayed.complete(null); advanceUntilIdle()
            assertTrue("Late restore must not replace the chosen mode", model.connection.value.synthetic)
            model.disconnect()
        } finally { Dispatchers.resetMain() }
    }
    @Test fun backgroundingCancelsDelayedSavedHostRestore() = runTest {
        Dispatchers.setMain(StandardTestDispatcher(testScheduler))
        try {
            val store = Store(); val model = WorkspaceViewModel(fixture(), store)
            model.connect(); runCurrent(); model.disconnect()
            val expected = model.connection.value
            runCurrent(); assertTrue("Old restore job must be cancelled", store.cancelled)
            store.delayed.complete(null); advanceUntilIdle()
            assertEquals("Stopped screen must not install or report a late host", expected, model.connection.value)
        } finally { Dispatchers.resetMain() }
    }
}
