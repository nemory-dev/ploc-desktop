package dev.nemory.ploc.android

import dev.nemory.ploc.client.*
import java.time.Instant
import java.util.UUID

data class TaskGroups(val attention: List<RunSnapshot>, val resume: RunSnapshot?, val recent: List<RunSnapshot>)
fun requestsFor(state: ClientState, runID: UUID): List<Approval> = state.frame?.approvals.orEmpty().filter { it.scope.runID == runID && it.state == "pending" }
fun selectedRun(state: ClientState, id: String?): RunSnapshot? = state.frame?.snapshot?.runs?.firstOrNull { it.id.toString() == id }
fun taskGroups(state: ClientState, selectedID: String?): TaskGroups {
    val runs = state.frame?.snapshot?.runs.orEmpty()
    val attention = runs.filter { requestsFor(state, it.id).isNotEmpty() }
    val resume = selectedRun(state, selectedID)?.takeUnless { it in attention }
    return TaskGroups(attention, resume, runs.filterNot { it in attention || it == resume })
}
enum class DetailAction { CONNECTION, RECEIPT, RELOAD, REVIEW, OUTPUT }
fun detailAction(state: ClientState, runID: UUID, now: Instant = Instant.now()): DetailAction = when {
    state.link == LinkState.BLOCKED -> DetailAction.CONNECTION
    state.pendingCommandID != null -> DetailAction.RECEIPT
    state.link != LinkState.CONNECTED -> DetailAction.RELOAD
    state.canRespond && requestsFor(state, runID).any { now.isBefore(it.expiryInstant()) } -> DetailAction.REVIEW
    state.canRespond && requestsFor(state, runID).isNotEmpty() -> DetailAction.RELOAD
    else -> DetailAction.OUTPUT
}
fun validGoal(goal: String): Boolean = goal.trim().let { it.isNotEmpty() && it.toByteArray().size <= 4096 && '\u0000' !in it }
fun newTaskBlockedReason(state: ClientState): String? = when {
    state.isShared -> "새 작업은 Mac에서 시작하세요."
    !state.canStartTask -> "최신 상태를 조회한 뒤 요청할 수 있습니다."
    state.frame?.snapshot?.runs?.size == RuntimeCodec.MAX_RUNS -> "보존 한도 64개에 도달했습니다. 기존 작업은 계속 조회할 수 있습니다."
    state.frame?.snapshot?.runs?.any { it.isActive || it.isUncertain } == true -> "기존 실행이나 미확인 결과를 확인한 뒤 요청하세요."
    else -> null
}
fun outputChunks(text: String): List<String> = buildList {
    var start = 0
    while (start < text.length) {
        var end = minOf(start + 2048, text.length)
        if (end < text.length && text[end - 1].isHighSurrogate() && text[end].isLowSurrogate()) end--
        add(text.substring(start, end)); start = end
    }
}
fun String.runLabel(): String = when (this) {
    "preparing" -> "준비 중"; "running" -> "실행 중"; "stopping" -> "중단 확인 중"
    "exited" -> "프로세스 종료 · 결과 확인 필요"; "failed" -> "실패 · 근거 확인 필요"
    "interrupted" -> "중단됨"; else -> "결과 미확인"
}
fun ClientProblem.description(): String = when (this) {
    ClientProblem.PENDING_STORAGE -> "기기 복구 정보를 저장하거나 읽지 못해 입력을 차단했습니다. Mac에서 결과를 확인하세요."
    ClientProblem.PENDING_CLEANUP -> "접수 확인됨 · 기기 복구 정보 정리 실패. 다시 조회하면 정리만 재시도합니다."
    ClientProblem.ACCESS_CHANGED -> "공유 권한이 바뀌었습니다. 최신 권한을 다시 조회하세요."
    ClientProblem.STORAGE_BLOCKED -> "Mac 저장소를 사용할 수 없어 입력을 차단했습니다. Mac에서 복구하세요."
    ClientProblem.QUOTA_EXCEEDED -> "Mac 보존 한도에 도달했습니다. Mac에서 상태를 확인하세요."
    ClientProblem.ALREADY_DECIDED -> "다른 요청으로 이미 결정됐습니다. 최신 상태를 조회하세요."
    ClientProblem.AUTHENTICATION -> "Mac이 요청을 거부했습니다. Mac에서 기기 승인·거절·회수 상태를 확인하세요."
    ClientProblem.INVALID_DATA -> "응답 형식을 확인할 수 없어 입력을 차단했습니다."
    ClientProblem.INCOMPATIBLE -> "지원하지 않는 프로토콜입니다. 앱과 호스트 버전을 확인하세요."
    ClientProblem.DISCONNECTED -> "연결이 끊겼습니다. 다시 조회한 뒤 응답하세요."
    ClientProblem.HOST_CHANGED -> "이전과 다른 저장소입니다. 기존 연결에 자동 적용하지 않습니다."
    ClientProblem.STALE_APPROVAL -> "요청이 바뀌었거나 이미 처리됐습니다. 최신 상태를 확인하세요."
    ClientProblem.EXPIRED_APPROVAL -> "요청 유효기간이 지났습니다. 다시 조회하세요."
    ClientProblem.QUESTIONS_REQUIRED -> "현재 질문에 빈칸 없이 16KiB 이내로 답하세요."
    ClientProblem.ACTIVE_RUN -> "기존 실행이나 미확인 결과를 확인한 뒤 시작하세요."
    ClientProblem.HISTORY_LIMIT -> "작업 64개를 보존하고 있습니다. 기존 작업은 계속 조회할 수 있습니다."
    ClientProblem.INVALID_GOAL -> "요청을 비어 있지 않은 4KiB 이내 텍스트로 입력하세요."
    ClientProblem.REQUEST_TOO_LARGE -> "호스트가 허용한 요청 크기를 넘었습니다. 답변을 줄여 주세요."
    ClientProblem.TRANSPORT -> "응답을 받지 못했습니다. 마지막 조회 기록을 표시합니다."
    ClientProblem.OUTCOME_UNKNOWN -> "전달 결과를 확인하지 못했습니다. 접수 기록만 조회하며 자동 재전송하지 않습니다."
    ClientProblem.EVENT_GAP -> "출력 기록 누락 또는 순서 문제로 입력을 차단했습니다."
    ClientProblem.UNSUPPORTED -> "이 종류의 요청은 지원하지 않습니다."
}
