package dev.nemory.ploc.client

import kotlinx.serialization.json.Json
import org.junit.Assert.*
import org.junit.Test

class SharedWorkspaceContractTest {
    private fun fixture(name: String): ByteArray = javaClass.classLoader!!.getResourceAsStream(name)!!.use { it.readBytes() }
    @Test fun sharedAccessSurvivesDecodeAndEncode() {
        val frame = RuntimeCodec.decodeFrame(fixture("shared-workspace-state.json"))
        assertTrue(RuntimeCodec.encodeFrame(frame).decodeToString().contains("sharedWorkspace"))
        assertTrue(RuntimeCodec.encodeFrame(frame).decodeToString().contains("generation"))
        assertTrue(RuntimeCodec.encodeFrame(frame).decodeToString().contains("합성 연결"))
    }
    @Test fun errorSetAndConservativeAcceptanceAreFixed() {
        val errors = Json.decodeFromString<List<RuntimeErrorEnvelope>>(fixture("shared-workspace-errors.json").decodeToString())
        assertEquals(RuntimeWireError.knownCodes, errors.map { it.error.code }.toSet())
        assertTrue(errors.all { it.error.effectiveAcceptance == "uncertain" })
        assertEquals("uncertain", RuntimeWireError("future", acceptance = "rejectedBeforeCommit").effectiveAcceptance)
        val rejected = Json.decodeFromString<RuntimeErrorEnvelope>(fixture("shared-workspace-error.json").decodeToString())
        assertEquals("rejectedBeforeCommit", rejected.error.effectiveAcceptance)
    }
    @Test fun receiptSchemeAndTupleSurviveDecodeAndEncode() {
        val receipt = RuntimeCodec.decodeReceipt(fixture("shared-workspace-receipt.json"))
        val encoded = RuntimeCodec.encodeReceipt(receipt).decodeToString()
        assertTrue(encoded.contains("epochKeyed"))
        assertTrue(encoded.contains("acceptedServiceEpoch"))
        assertTrue(encoded.contains("approvalID"))
    }
}
