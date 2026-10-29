package dev.nemory.ploc.android

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.text.input.VisualTransformation
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.compose.LocalLifecycleOwner
import dev.nemory.ploc.client.*
import java.time.Instant

@Composable
fun ApprovalScreen(requests: List<Approval>, run: RunSnapshot, state: ClientState, model: WorkspaceViewModel, now: Instant) {
    LazyColumn(contentPadding = PaddingValues(20.dp), verticalArrangement = Arrangement.spacedBy(20.dp)) {
        item {
            Text(run.goal, style = MaterialTheme.typography.titleLarge)
            Text("이 작업의 이번 요청에만 적용합니다. 접수는 작업 완료를 뜻하지 않습니다.", style = MaterialTheme.typography.bodySmall)
        }
        if (requests.isEmpty()) item {
            Text("현재 확인할 요청이 없습니다. 처리 결과는 작업의 원문 출력에서 확인하세요.")
            ReceiptStatus(state, run)
        }
        items(requests, key = { "${it.id}:${it.scope.approvalRevision}" }) { request ->
            ApprovalPanel(request, state, model, now)
            HorizontalDivider()
        }
    }
}

@Composable private fun ApprovalPanel(request: Approval, state: ClientState, model: WorkspaceViewModel, now: Instant) {
    val answers = remember(request.id, request.scope) { mutableStateMapOf<String, String>() }
    var evidence by remember { mutableStateOf(false) }
    val expired = now >= request.expiryInstant()
    val permitted = state.permits("respond")
    val owner = LocalLifecycleOwner.current
    LaunchedEffect(request.id, request.scope, state.link, expired, state.pendingCommandID, permitted) {
        if (state.link != LinkState.CONNECTED || expired || state.pendingCommandID != null || !permitted) answers.clear()
    }
    DisposableEffect(owner, request.id, request.scope) {
        val observer = LifecycleEventObserver { _, event -> if (event == Lifecycle.Event.ON_STOP) answers.clear() }
        owner.lifecycle.addObserver(observer)
        onDispose { answers.clear(); owner.lifecycle.removeObserver(observer) }
    }
    val eligible = model.canAnswer(request) && !expired
    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        Text(if (request.questions.isEmpty()) "실행 승인 요청" else "질문 응답 요청", style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.Bold)
        Text("대상과 영향", style = MaterialTheme.typography.labelLarge)
        SelectionContainer { Text(request.detail, fontFamily = FontFamily.Monospace, style = MaterialTheme.typography.bodyMedium) }
        if (expired) Text("요청이 만료됐습니다. 다시 조회하세요.", color = MaterialTheme.colorScheme.error)
        if (!request.canAllow) Text("이 요청은 허용할 수 없습니다. 거절만 가능합니다.", style = MaterialTheme.typography.bodySmall)
        for (question in request.questions) {
            OutlinedTextField(answers[question.id].orEmpty(), { if (it.toByteArray().size <= 16_384) answers[question.id] = it },
                label = { Text(question.text) }, enabled = eligible && request.canAllow, modifier = Modifier.fillMaxWidth(),
                singleLine = question.secret, minLines = 1, maxLines = if (question.secret) 1 else 5,
                visualTransformation = if (question.secret) PasswordVisualTransformation() else VisualTransformation.None,
                keyboardOptions = KeyboardOptions(keyboardType = if (question.secret) KeyboardType.Password else KeyboardType.Text),
                supportingText = { Text(if (question.secret) "비밀 답변 · 화면을 나가면 지워집니다." else "16KiB 이내") })
            for (option in question.options) {
                Row(Modifier.fillMaxWidth().clickable(enabled = eligible && request.canAllow) { answers[question.id] = option }
                    .heightIn(min = 48.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    RadioButton(selected = answers[question.id] == option, onClick = { answers[question.id] = option }, enabled = eligible && request.canAllow)
                    Text(option, modifier = Modifier.weight(1f).padding(top = 12.dp))
                }
            }
        }
        Button(onClick = { val submitted = answers.toMap(); answers.clear(); model.answer(request, true, submitted) },
            enabled = eligible && request.canAllow && request.questions.all { !answers[it.id].isNullOrBlank() },
            modifier = Modifier.fillMaxWidth()) { Text(if (request.questions.isEmpty()) "이번 요청 허용" else "답변 보내기") }
        OutlinedButton(onClick = { answers.clear(); model.answer(request, false, emptyMap()) }, enabled = eligible,
            modifier = Modifier.fillMaxWidth()) { Text("거절") }
        TextButton(onClick = { evidence = !evidence }) { Text(if (evidence) "요청 근거 닫기" else "요청 근거 보기") }
        if (evidence) SelectionContainer {
            Text("종류: ${request.scope.method}\n작업: ${request.scope.runID}\n대상 해시: ${request.scope.targetHash}\n승인 revision: ${request.scope.approvalRevision}",
                style = MaterialTheme.typography.bodySmall, fontFamily = FontFamily.Monospace)
        }
    }
}

@Composable fun ReceiptStatus(state: ClientState, run: RunSnapshot) {
    val receipt = state.lastReceipt?.takeIf { it.runID == run.id } ?: return
    Text(when (receipt.delivery) {
        "observed" -> "접수 확인 · 호스트가 처리 근거를 관찰했습니다. 실행 결과는 원문을 확인하세요."
        "written" -> "접수 확인 · 전달 기록이 있습니다. 실행 완료는 아직 별도 확인이 필요합니다."
        "notDispatched" -> "접수 기록 확인 · 전달되지 않았습니다."
        else -> "전달 결과 미확인 · 접수 기록만 조회하세요."
    }, style = MaterialTheme.typography.bodySmall)
}
