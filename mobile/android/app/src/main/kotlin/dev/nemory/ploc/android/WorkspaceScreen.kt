package dev.nemory.ploc.android

import androidx.activity.compose.BackHandler
import androidx.activity.compose.LocalActivity
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.saveable.rememberSaveableStateHolder
import androidx.compose.ui.Modifier
import androidx.compose.ui.Alignment
import androidx.compose.ui.platform.LocalDensity
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.semantics.paneTitle
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.journeyapps.barcodescanner.ScanContract
import com.journeyapps.barcodescanner.ScanOptions
import dev.nemory.ploc.client.*
import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun WorkspaceScreen(state: ClientState, model: WorkspaceViewModel) {
    val activity = LocalActivity.current
    val secretPending = state.frame?.approvals?.any { it.questions.any { question -> question.secret } } == true
    DisposableEffect(secretPending, activity) {
        if (secretPending) activity?.window?.addFlags(android.view.WindowManager.LayoutParams.FLAG_SECURE)
        onDispose { if (secretPending) activity?.window?.clearFlags(android.view.WindowManager.LayoutParams.FLAG_SECURE) }
    }
    val connection by model.connection.collectAsStateWithLifecycle()
    var destination by rememberSaveable { mutableStateOf("list") }
    var returnTo by rememberSaveable { mutableStateOf("list") }
    var selectedID by rememberSaveable { mutableStateOf<String?>(null) }
    var storageID by rememberSaveable { mutableStateOf<String?>(null) }
    var outputJump by remember { mutableIntStateOf(0) }
    val holder = rememberSaveableStateHolder()
    var tick by remember { mutableStateOf(Instant.now()) }
    LaunchedEffect(Unit) { while (true) { tick = Instant.now(); delay(1_000) } }
    val currentStorage = state.frame?.snapshot?.storageID?.toString()
    LaunchedEffect(currentStorage) {
        if (currentStorage != null) {
            if (storageID != null && storageID != currentStorage) { selectedID = null; destination = "list" }
            storageID = currentStorage
        }
    }
    LaunchedEffect(state.readVersion) { if (state.lastReadAt != null) { withFrameNanos { }; model.rendered() } }
    val scanner = rememberLauncherForActivityResult(ScanContract()) { result ->
        val extra = result.originalIntent
        val profile = ScanProfile(if (extra?.getBooleanExtra("ploc.scan.continuous", false) == true) ScanFocus.CONTINUOUS else ScanFocus.AUTO,
            extra?.getBooleanExtra("ploc.scan.reopened", false) == true)
        for ((key, stage) in listOf("ploc.scan.ms" to TimingStage.SCAN_RESULT, "ploc.camera.ms" to TimingStage.CAMERA_READY, "ploc.decode.ms" to TimingStage.PREVIEW_DECODE)) {
            val duration = extra?.getLongExtra(key, -1) ?: -1
            if (duration >= 0) model.record(stage, duration, if (result.contents != null) TimingOutcome.SUCCESS
                else if (extra?.getStringExtra("ploc.scan.outcome") in listOf("permission", "camera")) TimingOutcome.FAILURE else TimingOutcome.CANCELLED, profile)
        }
        model.finishScan(result.contents)
        if (result.contents == null) model.scanResult(when (extra?.getStringExtra("ploc.scan.outcome")) {
            "permission" -> "카메라 권한이 없어 스캔하지 않았습니다. QR 텍스트로 연결할 수 있습니다."
            "camera" -> "카메라를 준비하지 못했습니다. 다시 스캔하거나 QR 텍스트를 사용하세요."
            else -> "스캔을 취소했습니다. 연결 요청은 보내지 않았습니다."
        })
    }
    val run = selectedRun(state, selectedID)
    fun openRun(value: RunSnapshot) { selectedID = value.id.toString(); destination = "detail" }
    fun manage() { returnTo = destination; destination = "connection" }
    fun back() { destination = when (destination) { "connection" -> returnTo; "review" -> "detail"; else -> "list" } }
    BackHandler(destination != "list") { back() }
    val showConnection = destination == "connection" || (state.frame == null && destination == "list")
    val title = when {
        showConnection -> "Mac 연결"; destination == "new" -> "새 합성 요청"
        destination == "review" -> "요청 검토"; destination == "detail" -> "작업 상세"; else -> "작업"
    }
    Scaffold(
        topBar = {
            if (LocalDensity.current.fontScale > 1.4f) Surface {
                Column(Modifier.statusBarsPadding().padding(horizontal = 12.dp)) {
                    Row(Modifier.fillMaxWidth().heightIn(min = 56.dp), verticalAlignment = Alignment.CenterVertically) {
                        if (destination != "list") TextButton(onClick = { back() }) { Text("뒤로") }
                        Text(title, style = MaterialTheme.typography.titleLarge, maxLines = 2, modifier = Modifier.weight(1f).padding(8.dp))
                    }
                    if (!showConnection) TextButton(onClick = { manage() }, modifier = Modifier.align(Alignment.End)) {
                        Text(linkLabel(state, connection), style = MaterialTheme.typography.labelLarge)
                    }
                }
            } else TopAppBar(title = { Text(title, maxLines = 1, overflow = TextOverflow.Ellipsis) },
                navigationIcon = { if (destination != "list") TextButton(onClick = { back() }) { Text("뒤로") } },
                actions = {
                    if (!showConnection) TextButton(onClick = { manage() }) { Text(linkLabel(state, connection), style = MaterialTheme.typography.labelLarge) }
                })
        },
        bottomBar = {
            if (destination == "detail" && run != null) {
                Surface(tonalElevation = 3.dp) {
                    Column(Modifier.navigationBarsPadding().padding(horizontal = 20.dp, vertical = 8.dp)) {
                        val action = if (connection.pollingStopped) DetailAction.RELOAD else detailAction(state, run.id, tick)
                        Button(onClick = {
                            when (action) {
                                DetailAction.CONNECTION -> manage()
                                DetailAction.RECEIPT, DetailAction.RELOAD -> model.connect()
                                DetailAction.REVIEW -> destination = "review"
                                DetailAction.OUTPUT -> outputJump++
                            }
                        }, enabled = !state.busy, modifier = Modifier.fillMaxWidth()) { Text(when (action) {
                            DetailAction.CONNECTION -> "연결 관리"; DetailAction.RECEIPT -> "접수 기록 조회"
                            DetailAction.RELOAD -> "다시 조회"; DetailAction.REVIEW -> "요청 검토"; DetailAction.OUTPUT -> "최신 출력 보기"
                        }) }
                    }
                }
            }
        },
    ) { insets ->
        Column(Modifier.fillMaxSize().padding(insets).imePadding()) {
            if (state.busy || connection.busy) LinearProgressIndicator(Modifier.fillMaxWidth())
            if (showConnection) {
                ConnectionScreen(connection, state, model, scan = { continuous ->
                    model.beginScan()
                    scanner.launch(ScanOptions().setCaptureActivity(PairingScanActivity::class.java)
                        .setDesiredBarcodeFormats(ScanOptions.QR_CODE).addExtra("CHARACTER_SET", "UTF-8")
                        .addExtra("ploc.continuous", continuous).setBeepEnabled(false).setOrientationLocked(false))
                }, onReady = { destination = "list" })
            } else {
                if (state.link != LinkState.CONNECTED || state.pendingCommandID != null || state.problem != null || connection.pollingStopped) {
                    StatusNotice(state, connection, model::connect, ::manage)
                }
                when (destination) {
                    "new" -> NewTaskScreen(state, model) { selectedID = it; destination = "detail" }
                    "detail", "review" -> if (run == null) {
                        Column(Modifier.padding(20.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                            Text("선택한 작업을 현재 기록에서 찾을 수 없습니다.")
                            Button(onClick = { destination = "list" }) { Text("작업 목록") }
                        }
                    } else holder.SaveableStateProvider("$storageID:${run.id}:$destination") {
                        if (destination == "review") ApprovalScreen(requestsFor(state, run.id), run, state, model, tick)
                        else TaskDetail(state, run, model, outputJump, { destination = "review" }, ::openRun)
                    }
                    else -> holder.SaveableStateProvider("$storageID:list") {
                        TaskList(state, selectedID, tick, ::openRun) { destination = "new" }
                    }
                }
            }
        }
    }
}

private fun linkLabel(state: ClientState, connection: ConnectionScreenState): String = when {
    state.link == LinkState.BLOCKED -> "Mac · 확인 필요"
    state.link == LinkState.CONNECTED -> if (connection.synthetic) "오프라인 합성" else "Mac · 연결됨"
    state.busy -> "Mac · 조회 중"
    else -> "Mac · 마지막 기록"
}

@Composable
private fun TaskList(state: ClientState, selectedID: String?, now: Instant, open: (RunSnapshot) -> Unit, newTask: () -> Unit) {
    val groups = taskGroups(state, selectedID)
    LazyColumn(state = rememberLazyListState(), contentPadding = PaddingValues(20.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        item {
            Text("Mac의 작업을 이어서 확인하세요", style = MaterialTheme.typography.bodyLarge)
            Text(if (state.isShared) state.frame?.access?.alias.orEmpty() + if (state.canRespond || state.canInterrupt) " · 제어 허용" else " · 읽기 전용" else "합성 실행 · 실제 모델 호출 없음", style = MaterialTheme.typography.labelMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
            Spacer(Modifier.height(12.dp))
            if (state.mode in listOf(RuntimeClientMode.OFFLINE_SYNTHETIC, RuntimeClientMode.LEGACY_SYNTHETIC_REMOTE)) Button(onClick = newTask, enabled = state.canStartTask, modifier = Modifier.fillMaxWidth()) { Text("새 합성 요청") }
            else Text("새 작업은 Mac에서 시작하세요.", style = MaterialTheme.typography.bodySmall)
            Freshness(state)
        }
        if (groups.attention.isNotEmpty()) {
            item { SectionTitle("확인 필요") }
            items(groups.attention, key = { it.id }) { TaskRow(it, state, now, open) }
        }
        groups.resume?.let { run ->
            item { SectionTitle("이어서 보기") }
            item(key = run.id) { TaskRow(run, state, now, open) }
        }
        if (groups.recent.isNotEmpty()) {
            item { SectionTitle("최근 작업") }
            items(groups.recent, key = { it.id }) { TaskRow(it, state, now, open) }
        }
        if (state.frame?.snapshot?.runs.isNullOrEmpty()) item {
            Spacer(Modifier.height(24.dp)); Text(if (state.isShared) "아직 공유 작업이 없습니다. Mac에서 새 작업을 시작하세요." else "아직 작업이 없습니다. 새 합성 요청으로 연결을 확인할 수 있습니다.")
        }
        newTaskBlockedReason(state)?.let { item { Text(it, style = MaterialTheme.typography.bodySmall) } }
    }
}
@Composable private fun SectionTitle(text: String) {
    Text(text, style = MaterialTheme.typography.titleSmall, fontWeight = FontWeight.Bold, modifier = Modifier.padding(top = 18.dp, bottom = 4.dp))
}
@Composable private fun TaskRow(run: RunSnapshot, state: ClientState, now: Instant, open: (RunSnapshot) -> Unit) {
    Column(Modifier.fillMaxWidth().clickable { open(run) }.padding(vertical = 16.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
        Text(run.goal, style = MaterialTheme.typography.titleMedium, maxLines = 2, overflow = TextOverflow.Ellipsis)
        Text(run.state.runLabel(), style = MaterialTheme.typography.bodySmall)
        val requests = requestsFor(state, run.id)
        if (requests.isNotEmpty()) Text(if (requests.any { now < it.expiryInstant() }) "확인할 요청 ${requests.size}개" else "요청 만료 · 다시 조회",
            color = MaterialTheme.colorScheme.error, style = MaterialTheme.typography.labelLarge)
    }
    HorizontalDivider()
}

@Composable private fun TaskDetail(state: ClientState, run: RunSnapshot, model: WorkspaceViewModel, jump: Int,
    review: () -> Unit, open: (RunSnapshot) -> Unit) {
    val list = rememberLazyListState()
    val scope = rememberCoroutineScope()
    val output = state.outputs[run.id].orEmpty()
    val chunks = remember(output) { outputChunks(output) }
    var following by rememberSaveable { mutableStateOf(true) }
    val atEnd by remember { derivedStateOf {
        val info = list.layoutInfo
        val last = info.visibleItemsInfo.lastOrNull()
        last == null || (last.index == info.totalItemsCount - 1 && last.offset + last.size <= info.viewportEndOffset + 24)
    } }
    LaunchedEffect(list) { snapshotFlow { list.isScrollInProgress to atEnd }.collect { (scrolling, end) -> if (scrolling) following = end } }
    LaunchedEffect(output) { if (following && chunks.isNotEmpty()) { withFrameNanos { }; list.scrollToItem(list.layoutInfo.totalItemsCount.coerceAtLeast(1) - 1) } }
    LaunchedEffect(jump) { if (jump > 0) { following = true; list.animateScrollToItem(list.layoutInfo.totalItemsCount.coerceAtLeast(1) - 1) } }
    Column(Modifier.fillMaxSize().semantics { paneTitle = run.goal }) {
        if (!following && output.isNotEmpty()) TextButton(onClick = {
            following = true; scope.launch { list.animateScrollToItem(list.layoutInfo.totalItemsCount - 1) }
        }, modifier = Modifier.fillMaxWidth()) { Text("새 출력 보기") }
        LazyColumn(state = list, modifier = Modifier.weight(1f), contentPadding = PaddingValues(20.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
            item(key = "goal") {
                Text(run.goal, style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.SemiBold)
                Text(run.state.runLabel(), style = MaterialTheme.typography.bodyMedium)
                run.exitCode?.let { Text("종료 코드 $it", style = MaterialTheme.typography.bodySmall) }
                Freshness(state)
                ReceiptStatus(state, run)
                if (run.isActive) TextButton(onClick = { model.interrupt(run) }, enabled = state.canInterrupt) { Text("작업 중단") }
            }
            val requests = requestsFor(state, run.id)
            if (requests.isNotEmpty()) item(key = "requests") {
                OutlinedButton(onClick = review, modifier = Modifier.fillMaxWidth()) { Text("이 작업의 요청 ${requests.size}개 검토") }
            }
            val others = state.frame?.snapshot?.runs.orEmpty().filter { it.id != run.id && requestsFor(state, it.id).isNotEmpty() }
            items(others, key = { "notice:${it.id}" }) { other ->
                TextButton(onClick = { open(other) }) { Text("다른 작업에 확인 필요: ${other.goal}", maxLines = 2, overflow = TextOverflow.Ellipsis) }
            }
            item(key = "output-label") {
                Text("원문 출력", style = MaterialTheme.typography.titleSmall)
                if (run.outputStatus?.coverage == "purged") Text("Mac에서 출력을 정리했습니다.", color = MaterialTheme.colorScheme.onSurfaceVariant)
                if (state.outputPartial || run.outputTruncated || run.outputStatus?.coverage in listOf("partial", "unknown")) Text("보존 한도로 일부 출력이 없을 수 있습니다.", color = MaterialTheme.colorScheme.error)
                if (chunks.isEmpty()) Text("저장된 출력을 기다리고 있습니다.")
            }
            items(chunks.size, key = { "output:$it" }) { index ->
                SelectionContainer { Text(chunks[index], fontFamily = FontFamily.Monospace, style = MaterialTheme.typography.bodySmall,
                    modifier = Modifier.fillMaxWidth()) }
            }
        }
    }
}

@Composable private fun Freshness(state: ClientState) {
    val time = state.lastReadAt?.atZone(ZoneId.systemDefault())?.format(DateTimeFormatter.ofPattern("HH:mm:ss"))
    Text(if (time == null) "아직 조회하지 않았습니다." else "${if (state.link == LinkState.CONNECTED) "최근 조회" else "마지막 조회 기록"} $time${if (state.busy) " · 조회 중" else ""}",
        style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.padding(vertical = 8.dp))
}
@Composable private fun StatusNotice(state: ClientState, connection: ConnectionScreenState, reload: () -> Unit, manage: () -> Unit) {
    Surface(color = MaterialTheme.colorScheme.surfaceVariant) {
        Column(Modifier.fillMaxWidth().padding(horizontal = 20.dp, vertical = 8.dp)) {
            Text(state.problem?.description() ?: if (connection.pollingStopped) "자동 조회를 멈췄습니다. 다시 조회하세요." else "마지막 기록입니다. 최신 상태를 확인하세요.",
                style = MaterialTheme.typography.bodySmall)
            TextButton(onClick = if (state.link == LinkState.BLOCKED) manage else reload, enabled = !state.busy) {
                Text(if (state.link == LinkState.BLOCKED) "연결 관리" else if (state.pendingCommandID != null) "접수 기록 조회" else "다시 조회")
            }
        }
    }
}

@Composable private fun NewTaskScreen(state: ClientState, model: WorkspaceViewModel, accepted: (String) -> Unit) {
    var goal by rememberSaveable { mutableStateOf("") }
    var submitted by remember { mutableStateOf(false) }
    var priorReceipt by remember { mutableStateOf<java.util.UUID?>(null) }
    LaunchedEffect(state.lastReceipt, state.pendingCommandID) {
        val receipt = state.lastReceipt
        if (submitted && receipt != null && receipt.commandID != priorReceipt && state.pendingCommandID == null) {
            submitted = false; accepted(receipt.runID.toString())
        }
    }
    LaunchedEffect(state.problem, state.busy) { if (!state.busy && state.problem != null && state.pendingCommandID == null) submitted = false }
    LazyColumn(contentPadding = PaddingValues(20.dp), verticalArrangement = Arrangement.spacedBy(16.dp)) {
        item {
            Text("Mac의 고정 합성 작업에 전달할 목표를 적으세요.", style = MaterialTheme.typography.bodyLarge)
            Text("실제 모델·파일 변경은 없습니다.", style = MaterialTheme.typography.bodySmall)
        }
        item {
            OutlinedTextField(goal, { if (it.toByteArray().size <= 8192) goal = it }, label = { Text("작업 요청") }, minLines = 3, maxLines = 8,
                enabled = !state.busy && state.pendingCommandID == null, modifier = Modifier.fillMaxWidth(),
                supportingText = { Text("${goal.trim().toByteArray().size} / 4096 bytes") }, isError = goal.isNotEmpty() && !validGoal(goal))
        }
        item {
            val reason = newTaskBlockedReason(state)
            reason?.let { Text(it, style = MaterialTheme.typography.bodySmall) }
            Button(onClick = { priorReceipt = state.lastReceipt?.commandID; submitted = true; model.start(goal) },
                enabled = reason == null && validGoal(goal) && !submitted, modifier = Modifier.fillMaxWidth()) { Text("합성 요청 보내기") }
            if (state.pendingCommandID != null) Text("접수 결과 미확인 · 위에서 접수 기록만 조회하세요.")
        }
    }
}

@Composable private fun ConnectionScreen(connection: ConnectionScreenState, state: ClientState, model: WorkspaceViewModel,
    scan: (Boolean) -> Unit, onReady: () -> Unit) {
    var textMode by remember { mutableStateOf(false) }
    var qr by remember { mutableStateOf("") }
    val owner = LocalLifecycleOwner.current
    DisposableEffect(owner) {
        val observer = LifecycleEventObserver { _, event -> if (event == Lifecycle.Event.ON_STOP) qr = "" }
        owner.lifecycle.addObserver(observer)
        onDispose { qr = ""; owner.lifecycle.removeObserver(observer) }
    }
    var discardConfirmation by remember { mutableStateOf(false) }
    var diagnostics by rememberSaveable { mutableStateOf(false) }
    var continuous by rememberSaveable { mutableStateOf(false) }
    var wasPairing by remember { mutableStateOf(connection.busy) }
    val timings by model.timings.collectAsStateWithLifecycle()
    LaunchedEffect(connection.phase, state.link) {
        if (connection.busy) wasPairing = true
        if (wasPairing && connection.phase == PairPhase.READY && state.link == LinkState.CONNECTED) onReady()
    }
    if (discardConfirmation) AlertDialog(onDismissRequest = { discardConfirmation = false },
        title = { Text("Mac에서 결과를 확인했나요?") },
        text = { Text("로컬 미확인 기록만 버립니다. 실행 취소나 미실행 판정이 아니며 이전 요청을 다시 보내지 않습니다.") },
        confirmButton = { TextButton(onClick = { discardConfirmation = false; model.discardPendingAfterMacCheck() }) { Text("확인했고 기록 버리기") } },
        dismissButton = { TextButton(onClick = { discardConfirmation = false }) { Text("기록 유지") } })
    LazyColumn(contentPadding = PaddingValues(20.dp), verticalArrangement = Arrangement.spacedBy(16.dp)) {
        item {
            Text(if (connection.phase == PairPhase.APPROVAL) "Mac에서 이 기기를 승인하세요" else "Mac과 같은 Wi-Fi에서 연결", style = MaterialTheme.typography.headlineSmall)
            Spacer(Modifier.height(12.dp)); Text(connection.message)
            state.problem?.let { Text(it.description(), color = MaterialTheme.colorScheme.error, style = MaterialTheme.typography.bodySmall) }
        }
        if (connection.busy) item {
            Text(when (connection.phase) {
                PairPhase.QR_READ -> "1 · QR 확인 완료"; PairPhase.LOCAL_CHECK -> "2 · 인증서·기기 키 확인"
                PairPhase.LAN_PAIR -> "3 · Mac 연결 요청"; PairPhase.APPROVAL -> "4 · Mac 기기 승인 대기 · 120초 기준"
                else -> "5 · 최신 작업 조회"
            }, fontWeight = FontWeight.SemiBold)
            OutlinedButton(onClick = model::cancelPairing) { Text("연결 대기 취소") }
        }
        connection.fingerprint?.let { fingerprint -> item {
            Text("전체 기기 지문 · Mac과 대조", style = MaterialTheme.typography.titleSmall)
            SelectionContainer { Text(fingerprint, fontFamily = FontFamily.Monospace, style = MaterialTheme.typography.bodySmall) }
        } }
        connection.endpoint?.let { endpoint -> item { Text(endpoint, style = MaterialTheme.typography.bodySmall) } }
        if (!connection.busy) item {
            Button(onClick = { qr = ""; scan(continuous) }, modifier = Modifier.fillMaxWidth()) { Text("Mac QR 스캔") }
            Text("Mac의 Ploc 페어링 창을 열고 앱 안에서 QR 전체와 흰 여백을 담아 주세요.", style = MaterialTheme.typography.bodySmall)
            TextButton(onClick = { textMode = !textMode; qr = "" }) { Text(if (textMode) "QR 텍스트 닫기" else "QR 텍스트로 연결") }
            if (textMode) {
                OutlinedTextField(qr, { if (it.length <= 16_384) qr = it }, label = { Text("QR 텍스트 붙여넣기") }, maxLines = 3, modifier = Modifier.fillMaxWidth())
                OutlinedButton(onClick = { val input = qr; qr = ""; model.pair(input) }, enabled = qr.isNotBlank()) { Text("이 QR로 연결") }
            }
            if (state.pendingCommandID != null || state.pendingRecoveryBlocked || connection.canDiscardPending) {
                TextButton(onClick = { discardConfirmation = true }, enabled = !state.busy) { Text("Mac 확인 후 미확인 기록 버리기") }
            }
            if (state.frame != null || connection.endpoint != null) OutlinedButton(onClick = model::connect, enabled = !state.busy) { Text("다시 조회") }
            TextButton(onClick = { model.useSynthetic(); onReady() }) { Text("오프라인 합성 체험") }
            if (connection.remote || connection.endpoint != null || connection.synthetic) {
                TextButton(onClick = model::forget) { Text("로컬 연결 잊기") }
                Text("Mac의 기기 권한은 삭제되지 않습니다. 권한 회수는 Mac에서 하세요.", style = MaterialTheme.typography.bodySmall)
            }
            if (connection.synthetic && state.link == LinkState.CONNECTED) TextButton(onClick = model::pauseConnection) { Text("합성 단절 시험") }
        }
        item {
            HorizontalDivider()
            TextButton(onClick = { diagnostics = !diagnostics }) { Text("연결 시간 진단") }
            if (diagnostics) {
                Row(Modifier.fillMaxWidth()) {
                    Checkbox(continuous, { continuous = it })
                    Text("연속 초점 비교 후보 · 기본은 AUTO", modifier = Modifier.weight(1f))
                }
                Text("같은 조건에서 후보별 10회 이상 비교하세요. preview→해독은 정렬 시간도 포함합니다. 사람 승인과 실제 카메라 성능을 구분하세요.", style = MaterialTheme.typography.bodySmall)
                timings.forEach { sample -> Text("${sample.stage.label}: ${sample.durationMillis}ms · ${sample.outcome}${sample.scan?.let { " · ${it.focus} 요청 · ${if (it.reopened) "프로세스 내 재진입" else "프로세스 첫 진입"}" }.orEmpty()}", style = MaterialTheme.typography.bodySmall) }
            }
        }
        item { Text("새 작업은 Mac에서 시작 · LTE 중계·알림은 지원하지 않습니다.", style = MaterialTheme.typography.bodySmall) }
    }
}
