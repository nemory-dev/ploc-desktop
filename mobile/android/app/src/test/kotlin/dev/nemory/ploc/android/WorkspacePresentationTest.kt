package dev.nemory.ploc.android

import dev.nemory.ploc.client.*
import java.util.UUID
import org.junit.Assert.*
import org.junit.Test

class WorkspacePresentationTest {
    private fun frame() = RuntimeCodec.decodeFrame(java.io.File(checkNotNull(System.getProperty("ploc.test.fixture"))).readBytes())
    @Test fun attentionAndResumeNeverDuplicateOrMixRunRequests() {
        val original = frame(); val run = original.snapshot.runs.single()
        val other = run.copy(id = UUID.randomUUID(), goal = "other")
        val state = ClientState(frame = original.copy(snapshot = original.snapshot.copy(runs = listOf(run, other))))
        val groups = taskGroups(state, run.id.toString())
        assertEquals(listOf(run), groups.attention); assertNull(groups.resume); assertEquals(listOf(other), groups.recent)
        assertTrue(requestsFor(state, other.id).isEmpty())
        assertEquals(original.approvals, requestsFor(state, run.id))
    }
    @Test fun missingSelectionStaysMissingInsteadOfChoosingTheFirstRun() {
        val state = ClientState(frame = frame())
        assertNull(selectedRun(state, UUID.randomUUID().toString()))
        assertNull(selectedRun(state, null))
    }
    @Test fun blockedAndUnknownHavePriorityOverApprovalAction() {
        val state = ClientState(link = LinkState.CONNECTED, frame = frame())
        val run = state.frame!!.snapshot.runs.single()
        assertEquals(DetailAction.REVIEW, detailAction(state, run.id))
        assertEquals(DetailAction.RECEIPT, detailAction(state.copy(pendingCommandID = UUID.randomUUID()), run.id))
        assertEquals(DetailAction.CONNECTION, detailAction(state.copy(link = LinkState.BLOCKED, pendingCommandID = UUID.randomUUID()), run.id))
        assertEquals(DetailAction.RELOAD, detailAction(state.copy(link = LinkState.DISCONNECTED), run.id))
        assertEquals("An expired request needs a fresh read", DetailAction.RELOAD,
            detailAction(state, run.id, checkNotNull(state.frame).approvals.single().expiryInstant().plusSeconds(1)))
    }
    @Test fun inputLimitsUseUtf8BytesAndOutputChunksHandleLongLines() {
        assertFalse(validGoal(" ")); assertFalse(validGoal("a\u0000b")); assertFalse(validGoal("한".repeat(1366)))
        assertTrue(validGoal("한".repeat(1365)))
        val output = "x".repeat(128 * 1024)
        val chunks = outputChunks(output)
        assertEquals(output, chunks.joinToString("")); assertTrue(chunks.all { it.length <= 2048 })
        val emoji = "x".repeat(2047) + "😀" + "tail"
        assertTrue("A chunk must not split a UTF-16 surrogate pair", outputChunks(emoji).none { it.last().isHighSurrogate() })
    }
}
