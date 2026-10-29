package dev.nemory.ploc.android

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Color
import android.os.Bundle
import android.os.SystemClock
import android.view.Gravity
import android.view.ViewGroup
import android.view.WindowManager
import android.widget.Button
import android.widget.LinearLayout
import android.widget.TextView
import androidx.activity.ComponentActivity
import androidx.activity.OnBackPressedCallback
import androidx.activity.result.contract.ActivityResultContracts
import androidx.core.view.ViewCompat
import androidx.core.view.WindowInsetsCompat
import com.journeyapps.barcodescanner.*
import com.journeyapps.barcodescanner.camera.CameraSettings

/** Uses the existing local decoder. No barcode image, raw points or QR contents enter diagnostics. */
class PairingScanActivity : ComponentActivity() {
    companion object { private var openedInProcess = false }
    private var reopened = false
    private lateinit var capture: CaptureManager
    private lateinit var preview: DecoratedBarcodeView
    private var cameraStart: Long? = null
    private var previewStart: Long? = null
    private var cameraMillis = -1L
    private var torch = false
    private val scanStarted = SystemClock.elapsedRealtime()
    private val permission = registerForActivityResult(ActivityResultContracts.RequestPermission()) { granted ->
        if (granted) { cameraStart = SystemClock.elapsedRealtime(); capture.onResume() } else cancel("permission")
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        reopened = openedInProcess; openedInProcess = true
        window.addFlags(WindowManager.LayoutParams.FLAG_SECURE or WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        val density = resources.displayMetrics.density
        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL; setBackgroundColor(Color.rgb(22, 28, 33)); setPadding(20, 20, 20, 20)
        }
        ViewCompat.setOnApplyWindowInsetsListener(root) { view, insets ->
            val bars = insets.getInsets(WindowInsetsCompat.Type.systemBars())
            view.setPadding(bars.left + 16, bars.top + 16, bars.right + 16, bars.bottom + 16)
            insets
        }
        fun label(text: String, size: Float) = TextView(this).apply {
            this.text = text; textSize = size; setTextColor(Color.WHITE); setPadding(12, 12, 12, 12)
        }
        root.addView(label("Mac QR 스캔", 24f))
        root.addView(label("QR 전체와 흰 여백을 프레임에 담아 주세요. 노란 위치 표시는 아직 해독 완료가 아닙니다.", 16f))
        preview = DecoratedBarcodeView(this)
        root.addView(preview, LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, 0, 1f))
        preview.barcodeView.addOnLayoutChangeListener { view, _, _, _, _, _, _, _, _ ->
            val side = (minOf(view.width, view.height) * 0.9).toInt().coerceAtLeast(1)
            preview.barcodeView.framingRectSize = Size(side, side)
        }
        val buttons = LinearLayout(this).apply { gravity = Gravity.CENTER }
        buttons.addView(Button(this).apply { text = "취소"; minHeight = (48 * density).toInt(); setOnClickListener { cancel("cancelled") } })
        buttons.addView(Button(this).apply { text = "조명 켜기"; setOnClickListener {
            torch = !torch; if (torch) preview.setTorchOn() else preview.setTorchOff()
            text = if (torch) "조명 끄기" else "조명 켜기"
        } })
        root.addView(buttons)
        setContentView(root)
        setResult(RESULT_CANCELED, diagnostics("cancelled"))
        capture = object : CaptureManager(this, preview) {
            override fun returnResult(result: BarcodeResult) {
                preview.setStatusText("QR 확인 완료")
                val response = resultIntent(result, null)
                response.putExtras(diagnostics("decoded"))
                setResult(RESULT_OK, response)
                closeAndFinish()
            }
            override fun displayFrameworkBugMessageAndExit(message: String) { cancel("camera") }
        }
        capture.initializeFromIntent(intent, savedInstanceState)
        capture.setShowMissingCameraPermissionDialog(false)
        preview.cameraSettings = preview.cameraSettings.apply {
            focusMode = if (intent.getBooleanExtra("ploc.continuous", false)) CameraSettings.FocusMode.CONTINUOUS else CameraSettings.FocusMode.AUTO
        }
        preview.setStatusText("QR 전체를 프레임 안에 맞춰 주세요")
        preview.barcodeView.addStateListener(object : CameraPreview.StateListener {
            override fun previewSized() {}
            override fun previewStopped() {}
            override fun cameraClosed() {}
            override fun cameraError(error: Exception) { cancel("camera") }
            override fun previewStarted() {
                val time = SystemClock.elapsedRealtime()
                cameraMillis = cameraStart?.let { time - it } ?: -1
                previewStart = time
            }
        })
        capture.decode()
        onBackPressedDispatcher.addCallback(this, object : OnBackPressedCallback(true) {
            override fun handleOnBackPressed() { cancel("cancelled") }
        })
    }
    private fun diagnostics(outcome: String): Intent = Intent().apply {
        putExtra("ploc.scan.outcome", outcome)
        putExtra("ploc.scan.ms", SystemClock.elapsedRealtime() - scanStarted)
        putExtra("ploc.camera.ms", if (cameraMillis >= 0) cameraMillis else cameraStart?.let { SystemClock.elapsedRealtime() - it } ?: -1)
        putExtra("ploc.decode.ms", previewStart?.let { SystemClock.elapsedRealtime() - it } ?: -1)
        putExtra("ploc.scan.continuous", intent.getBooleanExtra("ploc.continuous", false))
        putExtra("ploc.scan.reopened", reopened)
    }
    private fun cancel(outcome: String) { setResult(RESULT_CANCELED, diagnostics(outcome)); finish() }
    override fun onResume() {
        super.onResume()
        if (checkSelfPermission(Manifest.permission.CAMERA) == PackageManager.PERMISSION_GRANTED) {
            cameraStart = SystemClock.elapsedRealtime(); capture.onResume()
        } else permission.launch(Manifest.permission.CAMERA)
    }
    override fun onPause() { capture.onPause(); super.onPause() }
    override fun onDestroy() { capture.onDestroy(); super.onDestroy() }
    override fun onSaveInstanceState(outState: Bundle) { super.onSaveInstanceState(outState); capture.onSaveInstanceState(outState) }
}
