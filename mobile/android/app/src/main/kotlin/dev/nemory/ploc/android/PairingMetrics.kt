package dev.nemory.ploc.android

/** Only stage, duration and outcome; no QR/endpoint/fingerprint/input or camera pixels. */
enum class TimingStage(val label: String) {
    SCAN_RESULT("스캔 전체 · 권한/정렬 시간 포함"),
    CAMERA_READY("카메라 준비"), PREVIEW_DECODE("preview → 해독 · 정렬 시간 포함"),
    LOCAL_CHECK("QR 검증·키 준비"), LAN_PAIR("LAN 접수"), DEVICE_APPROVAL("기기 승인 대기 · 사람 시간 포함"),
    APPROVAL_POLL("기기 승인 상태 조회"), FIRST_STATE("첫 상태 조회"), FIRST_RENDER("첫 Compose 프레임 콜백"), REFRESH("작업 조회"),
}
enum class TimingOutcome { SUCCESS, CANCELLED, FAILURE }
enum class ScanFocus { AUTO, CONTINUOUS }
data class ScanProfile(val focus: ScanFocus, val reopened: Boolean)
data class TimingSample(val stage: TimingStage, val durationMillis: Long, val outcome: TimingOutcome, val scan: ScanProfile? = null)
