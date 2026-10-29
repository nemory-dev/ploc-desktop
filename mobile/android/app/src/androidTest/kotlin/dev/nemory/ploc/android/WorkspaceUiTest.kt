package dev.nemory.ploc.android

import android.app.Activity
import android.content.Intent
import android.os.Bundle
import android.os.SystemClock
import android.view.accessibility.AccessibilityNodeInfo
import androidx.activity.compose.setContent
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.test.platform.app.InstrumentationRegistry
import dev.nemory.ploc.client.*
import kotlinx.coroutines.runBlocking
import org.junit.Assert.*
import org.junit.Test
import org.junit.Before

/** Only run in a dedicated synthetic emulator; the runner script never targets a phone. */
class WorkspaceUiTest {
    private val instrumentation = InstrumentationRegistry.getInstrumentation()
    @Before fun requireExplicitSyntheticEmulator() {
        org.junit.Assume.assumeTrue("Explicit emulator-only opt-in required", android.os.Build.HARDWARE in setOf("ranchu", "goldfish") &&
            InstrumentationRegistry.getArguments().getString("plocSyntheticUi") == "true")
    }
    private fun nodes(): List<AccessibilityNodeInfo> {
        if (android.os.Build.VERSION.SDK_INT >= 33) instrumentation.uiAutomation.clearCache()
        val found = mutableListOf<AccessibilityNodeInfo>()
        fun visit(node: AccessibilityNodeInfo?, depth: Int) {
            if (node == null || depth > 30) return
            found += node
            repeat(node.childCount) { visit(node.getChild(it), depth + 1) }
        }
        val root = instrumentation.uiAutomation.rootInActiveWindow
        root?.refresh()
        visit(root, 0)
        return found
    }
    private fun await(message: String, condition: () -> Boolean) {
        val deadline = SystemClock.elapsedRealtime() + 7_000
        while (SystemClock.elapsedRealtime() < deadline) {
            if (condition()) return
            SystemClock.sleep(80)
        }
        fail(message)
    }
    private fun has(text: String) = nodes().any { it.text?.toString()?.contains(text) == true || it.contentDescription?.toString()?.contains(text) == true }
    private fun click(text: String, scroll: Boolean = true) {
        instrumentation.waitForIdleSync()
        if (!scroll) await("Action did not settle: $text") { has(text) }
        repeat(if (scroll) 12 else 1) {
            val node = nodes().firstOrNull { it.text?.toString() == text || it.contentDescription?.toString() == text }
            if (node != null) {
                var current: AccessibilityNodeInfo? = node
                repeat(8) {
                    if (current?.isClickable == true) {
                        assertTrue("Click $text", current!!.performAction(AccessibilityNodeInfo.ACTION_CLICK))
                        instrumentation.waitForIdleSync()
                        instrumentation.uiAutomation.waitForIdle(100, 2_000)
                        return
                    }
                    current = current?.parent
                }
            }
            nodes().firstOrNull { it.isScrollable }?.performAction(AccessibilityNodeInfo.ACTION_SCROLL_FORWARD)
            SystemClock.sleep(120)
        }
        val current = nodes()
        val actions = current.filter { it.isClickable && !it.isEditable && it.text?.contains("SYNTHETIC") != true }.map { it.text?.take(30) }
        fail("Missing action: $text; window=${current.firstOrNull()?.packageName}, root=${current.firstOrNull()?.className}, actions=$actions, editable=${current.count { it.isEditable }}, hasDetail=${has("작업 상세")}, hasReview=${has("요청 검토")}")
    }
    private fun launch(): MainActivity {
        runBlocking { PairedHostStore(instrumentation.targetContext).forget() }
        val activity = instrumentation.startActivitySync(Intent(instrumentation.targetContext, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) as MainActivity
        instrumentation.uiAutomation.executeShellCommand("input keyevent KEYCODE_WAKEUP").close()
        instrumentation.runOnMainSync { activity.setShowWhenLocked(true); activity.setTurnScreenOn(true) }
        await("connection screen") { has("Mac QR 스캔") }
        return activity
    }
    private fun finish(activity: Activity) { instrumentation.runOnMainSync { activity.finish() }; instrumentation.waitForIdleSync() }

    @Test fun listDetailApprovalAndReconnectPreserveTheSelectedTask() {
        val activity = launch()
        try {
            click("오프라인 합성 체험")
            await("task list") { has("확인 필요") }
            click("합성 작업")
            await("detail") { has("작업 상세") }
            click("요청 검토")
            await("scoped review") { has("실행 승인 요청") }
            click("이번 요청 허용")
            await("receipt") { has("접수 확인") && has("현재 확인할 요청이 없습니다") }
            assertFalse("Normal approval must not become unknown", has("전달 결과 미확인"))
            click("뒤로")
            await("same detail") { has("작업 상세") }
            click("오프라인 합성")
            await("connection management stays open") { has("Mac 연결") }
            click("합성 단절 시험")
            click("뒤로")
            await("read only detail") { has("작업 상세") && has("다시 조회") }
            click("다시 조회")
            val actualModel = androidx.lifecycle.ViewModelProvider(activity)[WorkspaceViewModel::class.java]
            try {
                await("reconnected selected task: link=${actualModel.state.value.link}, mode=${actualModel.connection.value.synthetic}") { has("작업 상세") && has("오프라인 합성") }
            } finally { screenshot("workspace-reconnect.png") }
            click("뒤로")
            await("resume section") { has("이어서 보기") }
            screenshot("workspace-list.png")
        } finally { screenshot("workspace-final-navigation.png"); finish(activity) }
    }

    @Test fun longQuestionAtLargeFontClearsSecretOnLeavingReview() {
        val activity = launch()
        var model: WorkspaceViewModel? = null
        try {
            val bytes = instrumentation.targetContext.assets.open("client-state.json").use { it.readBytes() }
            val frame = RuntimeCodec.decodeFrame(bytes)
            val request = frame.approvals.single().copy(detail = "합성 승인 대상과 영향 · ".repeat(50),
                scope = frame.approvals.single().scope.copy(method = "item/tool/requestUserInput"),
                questions = listOf(InputQuestion("secret", "합성 비밀 답변", secret = true)))
            instrumentation.runOnMainSync {
                val viewModel = WorkspaceViewModel(instrumentation.targetContext, RuntimeCodec.encodeFrame(frame.copy(approvals = listOf(request))))
                model = viewModel
                activity.setContent { MaterialTheme { val state by viewModel.state.collectAsState(); WorkspaceScreen(state, viewModel) } }
                viewModel.useSynthetic()
            }
            await("synthetic tasks") { has("확인 필요") }; click("합성 작업"); click("요청 검토")
            repeat(10) {
                if (nodes().any { it.isEditable }) return@repeat
                nodes().firstOrNull { it.isScrollable }?.performAction(AccessibilityNodeInfo.ACTION_SCROLL_FORWARD)
                SystemClock.sleep(100)
            }
            val field = nodes().firstOrNull { it.isEditable } ?: error("Secret input is unreachable")
            assertTrue(field.performAction(AccessibilityNodeInfo.ACTION_SET_TEXT, Bundle().apply {
                putCharSequence(AccessibilityNodeInfo.ACTION_ARGUMENT_SET_TEXT_CHARSEQUENCE, "SYNTHETIC-ONLY")
            }))
            click("뒤로", scroll = false)
            await("detail after leaving secret review") { has("작업 상세") }
            click("요청 검토")
            repeat(10) {
                if (nodes().none { it.isEditable }) nodes().firstOrNull { it.isScrollable }?.performAction(AccessibilityNodeInfo.ACTION_SCROLL_FORWARD)
                SystemClock.sleep(100)
            }
            val empty = nodes().firstOrNull { it.isEditable } ?: error("Secret input is unreachable on return")
            assertTrue("Secret must be empty after leaving review", empty.text.isNullOrEmpty())
        } finally { instrumentation.runOnMainSync { model?.disconnect() }; finish(activity) }
    }
    @Test fun keyboardNewRequestOpensTheAcceptedRun() {
        val activity = launch()
        try {
            click("오프라인 합성 체험"); await("tasks") { has("확인 필요") }
            click("합성 작업"); await("detail") { has("작업 상세") }
            click("작업 중단"); await("interrupted") { has("중단됨") }
            click("뒤로"); click("새 합성 요청")
            await("request field") { nodes().any { it.isEditable } }
            val field = nodes().first { it.isEditable }
            field.performAction(AccessibilityNodeInfo.ACTION_CLICK)
            assertTrue(field.performAction(AccessibilityNodeInfo.ACTION_SET_TEXT, Bundle().apply {
                putCharSequence(AccessibilityNodeInfo.ACTION_ARGUMENT_SET_TEXT_CHARSEQUENCE, "새 합성 / 요청")
            }))
            val ime = java.util.concurrent.atomic.AtomicBoolean()
            await("keyboard opened") {
                instrumentation.runOnMainSync { ime.set(androidx.core.view.ViewCompat.getRootWindowInsets(activity.window.decorView)?.isVisible(androidx.core.view.WindowInsetsCompat.Type.ime()) == true) }
                ime.get()
            }
            instrumentation.uiAutomation.executeShellCommand("input keyevent KEYCODE_BACK").close()
            await("composer remains after keyboard dismissal") { has("새 합성 요청") }
            click("합성 요청 보내기")
            await("accepted run detail") { has("작업 상세") && nodes().any { it.paneTitle?.toString() == "새 합성 / 요청" } }
            val model = androidx.lifecycle.ViewModelProvider(activity)[WorkspaceViewModel::class.java]
            assertEquals(2, model.state.value.frame!!.snapshot.runs.size)
            assertNull(model.state.value.pendingCommandID)
            screenshot("workspace-new-request.png")
        } finally { screenshot("workspace-new-request.png"); finish(activity) }
    }
    private fun screenshot(name: String) {
        instrumentation.uiAutomation.takeScreenshot()?.let { bitmap ->
            java.io.File(instrumentation.targetContext.filesDir, name).outputStream().use { bitmap.compress(android.graphics.Bitmap.CompressFormat.PNG, 100, it) }
            bitmap.recycle()
        }
    }
}
