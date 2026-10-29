package dev.nemory.ploc.android

import android.content.Context
import android.os.Build
import android.os.SystemClock
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import dev.nemory.ploc.client.*
import kotlinx.coroutines.*
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update

class WorkspaceViewModel internal constructor(
    private val fixture: ByteArray,
    private val store: PairedHostPersistence,
    private val clientFactory: (RuntimeTransport, PendingCommandStore, RuntimeBinding) -> RuntimeClient = { transport, pending, binding -> RuntimeClient(transport, pendingStore = pending, binding = binding) },
    private val nowMillis: () -> Long = { System.nanoTime() / 1_000_000 },
    private val pendingStore: PendingCommandStore = InMemoryPendingCommandStore(),
) : ViewModel() {
    constructor(context: Context, fixture: ByteArray) : this(fixture, PairedHostStore(context), nowMillis = SystemClock::elapsedRealtime,
        pendingStore = FilePendingCommandStore(java.io.File(context.noBackupFilesDir, "runtime-pending-v1.json")))
    private val syntheticPending = InMemoryPendingCommandStore()
    private var signer: AndroidDeviceIdentity? = null
    private var client: RuntimeClient? = null
    private var collector: Job? = null
    private var operation: Job? = null
    private var polling: Job? = null
    private var generation = 0L
    private var foreground = false
    private var scanning = false
    private var initialized = false
    private var pendingTransport: AuthenticatedRuntimeTransport? = null
    private var approvalDeadline = 0L
    private var firstRenderStarted: Long? = null
    private val mutable = MutableStateFlow(ClientState())
    val state = mutable.asStateFlow()
    private val connectionMutable = MutableStateFlow(ConnectionScreenState())
    val connection = connectionMutable.asStateFlow()
    private val timingMutable = MutableStateFlow<List<TimingSample>>(emptyList())
    val timings = timingMutable.asStateFlow()

    fun onStart() {
        if (foreground) return
        foreground = true
        if (!scanning) connect()
    }

    fun connect() = work {
        connectionMutable.update { it.copy(pollingStopped = false) }
        val pending = pendingTransport
        if (pending != null) { finishPairing(pending, generation); return@work }
        val selected = client
        if (selected != null) {
            selected.connect()
            if (selected.state.value.link == LinkState.CONNECTED) connectionMutable.update { it.copy(phase = PairPhase.READY,
                message = if (it.synthetic) "기기 안의 합성 데이터입니다." else "인증한 Mac의 최신 상태를 확인했습니다.") }
            return@work
        }
        if (initialized) return@work
        val token = generation
        try {
            val saved = store.load()
            if (token != generation) return@work
            if (saved != null) useRemote(saved, token)
            initialized = true
        } catch (error: CancellationException) { throw error }
        catch (_: Exception) {
            if (token == generation) connectionMutable.value = ConnectionScreenState(phase = PairPhase.FAILED,
                message = "저장한 연결을 확인할 수 없습니다. 연결 관리에서 새 QR을 사용하세요.")
        }
    }

    private fun work(block: suspend () -> Unit) {
        if (operation?.isActive == true) return
        val token = generation
        operation = viewModelScope.launch {
            polling?.cancelAndJoin(); polling = null
            try { block() }
            finally { if (token == generation && foreground) startPolling() }
        }
    }

    private fun startPolling() {
        if (polling?.isActive == true || !foreground) return
        val selected = client ?: return
        if (selected.state.value.link == LinkState.BLOCKED) return
        val token = generation
        polling = viewModelScope.launch {
            var failures = 0
            while (isActive && foreground && token == generation && client === selected) {
                val current = selected.state.value
                if (current.link == LinkState.BLOCKED) break
                val active = current.pendingCommandID != null || current.frame?.snapshot?.runs?.any { it.isActive || it.isUncertain } == true ||
                    current.frame?.approvals?.any { it.state == "pending" } == true
                delay(if (failures > 0) (1_000L shl failures) else if (active) 2_000 else 10_000)
                val started = nowMillis()
                selected.poll()
                val updated = selected.state.value
                record(TimingStage.REFRESH, nowMillis() - started, if (updated.readVersion > current.readVersion) TimingOutcome.SUCCESS else TimingOutcome.FAILURE)
                if (updated.link == LinkState.BLOCKED) break
                if (updated.readVersion == current.readVersion) failures++ else failures = 0
                if (failures >= 4) {
                    connectionMutable.update { it.copy(pollingStopped = true) }
                    break
                }
            }
        }
    }

    private suspend fun identity(): AndroidDeviceIdentity = signer ?: withContext(Dispatchers.IO) { AndroidDeviceIdentity() }.also { signer = it }
    private fun useClient(value: RuntimeClient) {
        client?.disconnect(); collector?.cancel(); client = value; mutable.value = value.state.value
        collector = viewModelScope.launch { value.state.collect { mutable.value = it } }
    }
    private suspend fun useRemote(host: HostConnection, token: Long) {
        val transport = withContext(Dispatchers.IO) { AuthenticatedRuntimeTransport(host, identity()) }
        if (token != generation) return
        useClient(clientFactory(transport, pendingStore, RuntimeBinding.authenticated(transport.hostFingerprint)))
        connectionMutable.value = ConnectionScreenState(remote = true, endpoint = host.endpoint, fingerprint = transport.deviceID,
            phase = PairPhase.READING, busy = true, message = "인증한 Mac의 최신 상태를 확인합니다.")
        val started = nowMillis()
        client?.connect()
        if (token != generation) return
        val connected = client?.state?.value?.link == LinkState.CONNECTED
        record(TimingStage.FIRST_STATE, nowMillis() - started, if (connected) TimingOutcome.SUCCESS else TimingOutcome.FAILURE)
        if (connected) firstRenderStarted = nowMillis()
        connectionMutable.update { it.copy(busy = false, phase = if (connected) PairPhase.READY else PairPhase.FAILED,
            message = if (connected) "인증한 Mac에 연결했습니다. 새 작업은 Mac에서 시작하세요." else "최신 상태를 읽지 못했습니다. 연결과 Mac의 기기 승인을 확인하세요.") }
    }

    fun pair(text: String) {
        if (operation?.isActive == true || connectionMutable.value.busy) return
        invalidate(); initialized = true
        connectionMutable.update { it.copy(busy = true, phase = PairPhase.QR_READ, message = "QR 확인 완료 · 연결을 준비합니다.") }
        work {
            if (!allowConnectionChange()) return@work
            val token = generation
            try {
                yield()
                connectionMutable.update { it.copy(phase = PairPhase.LOCAL_CHECK, message = "QR·Mac 인증서와 기기 키를 확인합니다.") }
                val (transport, offer) = measure(TimingStage.LOCAL_CHECK) {
                    val offer = withContext(Dispatchers.IO) { PairingProtocol.parseOffer(text.trim()) }
                    val transport = withContext(Dispatchers.IO) { AuthenticatedRuntimeTransport(offer.connection(), identity()) }
                    transport to offer
                }
                if (token != generation) return@work
                connectionMutable.update { it.copy(phase = PairPhase.LAN_PAIR, message = "인증한 Mac에 연결 요청을 보냅니다.") }
                val status = measure(TimingStage.LAN_PAIR) { withTimeout(10_000) { transport.pair(offer, Build.MODEL.take(60).ifBlank { "Android" }) } }
                if (token != generation) return@work
                client?.disconnect(); collector?.cancel(); client = null; mutable.value = ClientState()
                pendingTransport = transport; approvalDeadline = nowMillis() + 120_000
                finishPairing(transport, token, status == "approved")
            } catch (error: CancellationException) {
                if (error is TimeoutCancellationException && token == generation) pairFailure("연결 대기 시간이 지났습니다. Mac과 네트워크를 확인하고 새 QR을 사용하세요.") else throw error
            } catch (_: PairingOfferExpired) {
                if (token == generation) pairFailure("QR 유효기간이 지났습니다. Mac에서 새 QR을 만드세요.", expired = true)
            } catch (error: Exception) {
                if (token == generation) pairFailure(if ((error as? ProtocolProblem)?.reason == ClientProblem.AUTHENTICATION)
                    "Mac이 요청을 거부했습니다. Mac에서 기기 승인 상태와 새 QR을 확인하세요." else
                    "연결하지 못했습니다. QR 형식·Mac 실행·같은 Wi-Fi를 확인하세요.")
            }
        }
    }

    private suspend fun finishPairing(transport: AuthenticatedRuntimeTransport, token: Long, alreadyApproved: Boolean = false) {
        connectionMutable.value = ConnectionScreenState(busy = true, endpoint = transport.connection.endpoint, fingerprint = transport.deviceID,
            phase = PairPhase.APPROVAL, message = "전체 기기 지문을 대조하고 Mac에서 ‘이 기기 승인’을 누르세요.")
        try {
            measure(TimingStage.DEVICE_APPROVAL) {
                if (!alreadyApproved) awaitDeviceApproval(approvalDeadline, nowMillis) { measure(TimingStage.APPROVAL_POLL) { transport.pairingStatus() } }
            }
            if (token != generation) return
            store.save(transport.connection)
            if (token != generation) return
            pendingTransport = null
            useRemote(transport.connection, token)
        } catch (_: TimeoutCancellationException) {
            if (token == generation) { pendingTransport = null; pairFailure("기기 승인 대기 120초가 지났습니다. Mac에서 새 QR을 만드세요.", expired = true) }
        } catch (error: CancellationException) { throw error }
        catch (error: Exception) {
            if (token == generation) pairFailure(if ((error as? ProtocolProblem)?.reason == ClientProblem.AUTHENTICATION)
                "Mac이 요청을 거부했습니다. 기기 승인·거절·회수 상태를 Mac에서 확인하세요." else
                "승인 또는 연결 정보 저장을 확인하지 못했습니다. 다시 조회하세요.")
        }
    }
    private fun pairFailure(message: String, expired: Boolean = false) {
        connectionMutable.update { it.copy(busy = false, phase = if (expired) PairPhase.EXPIRED else PairPhase.FAILED, message = message) }
    }
    fun cancelPairing() {
        invalidate(); pendingTransport = null
        connectionMutable.update { it.copy(busy = false, phase = PairPhase.IDLE, message = "연결 대기를 취소했습니다. Mac의 기기 권한은 Mac에서 관리하세요.") }
    }
    fun scanResult(message: String) { connectionMutable.update { it.copy(message = message) } }
    fun beginScan() { scanning = true }
    fun finishScan(text: String?) {
        scanning = false
        if (text != null) pair(text) else connect()
    }
    fun useSynthetic() {
        invalidate(); pendingTransport = null; initialized = true
        work {
            if (!allowConnectionChange()) return@work
            useClient(clientFactory(SyntheticRuntimeTransport(RuntimeCodec.decodeFrame(fixture)), syntheticPending, RuntimeBinding.synthetic()))
            connectionMutable.value = ConnectionScreenState(synthetic = true, phase = PairPhase.READY, message = "기기 안의 합성 데이터입니다. 모델 호출은 없습니다.")
            client?.connect()
        }
    }
    private suspend fun allowConnectionChange(): Boolean {
        val blocked = try {
            mutable.value.pendingCommandID != null || mutable.value.pendingRecoveryBlocked || pendingStore.load() != null || syntheticPending.load() != null
        } catch (error: CancellationException) { throw error }
        catch (_: Exception) { true }
        if (blocked) connectionMutable.update { it.copy(busy = false, canDiscardPending = true,
            message = "이전 미확인 접수 기록이 있습니다. Mac에서 결과를 확인한 뒤 로컬 기록을 명시적으로 버려야 연결을 바꿀 수 있습니다.") }
        return !blocked
    }
    fun discardPendingAfterMacCheck() = work {
        try {
            pendingStore.discard(); syntheticPending.discard(); client?.discardPendingAfterMacCheck()
            connectionMutable.update { it.copy(canDiscardPending = false, message = "로컬 미확인 기록을 버렸습니다. 실행 취소나 미실행 판정이 아닙니다.") }
        } catch (error: CancellationException) { throw error }
        catch (_: Exception) { pairFailure("미확인 기록 정리에 실패했습니다. 기록을 유지하며 연결 변경을 막습니다.") }
    }
    fun forget() {
        invalidate(); pendingTransport = null; initialized = true
        work {
            if (!allowConnectionChange()) return@work
            try { store.forget(); client = null; collector?.cancel(); mutable.value = ClientState(); connectionMutable.value = ConnectionScreenState() }
            catch (error: CancellationException) { throw error }
            catch (_: Exception) { pairFailure("연결 정보 삭제에 실패했습니다. Mac에서 기기 권한을 회수하세요.") }
        }
    }
    private fun invalidate() {
        generation++
        client?.disconnect(); pendingTransport?.invalidatePendingRequests()
        polling?.cancel(); operation?.cancel(); operation = null
        firstRenderStarted = null
        connectionMutable.update { it.copy(busy = false) }
    }
    fun disconnect() { foreground = false; invalidate() }
    fun pauseConnection() { invalidate(); connectionMutable.update { it.copy(pollingStopped = true) } }
    fun canAnswer(approval: Approval) = client?.canAnswer(approval) == true
    fun answer(approval: Approval, allow: Boolean, answers: Map<String, String>) = work { client?.answer(approval, allow, answers) }
    fun interrupt(run: RunSnapshot) = work { client?.interrupt(run) }
    fun start(goal: String) = work { client?.startTask(goal) }
    fun record(stage: TimingStage, durationMillis: Long, outcome: TimingOutcome, scan: ScanProfile? = null) {
        timingMutable.update { samples ->
            val maximum = if (stage in listOf(TimingStage.REFRESH, TimingStage.APPROVAL_POLL)) 5 else 20
            val retained = if (samples.count { it.stage == stage } >= maximum) samples.toMutableList().also { list ->
                list.removeAt(list.indexOfFirst { it.stage == stage })
            } else samples
            (retained + TimingSample(stage, durationMillis.coerceAtLeast(0), outcome, scan)).takeLast(200)
        }
    }
    private suspend fun <T> measure(stage: TimingStage, block: suspend () -> T): T {
        val start = nowMillis()
        try { return block().also { record(stage, nowMillis() - start, TimingOutcome.SUCCESS) } }
        catch (error: Exception) {
            record(stage, nowMillis() - start, if (error is CancellationException && error !is TimeoutCancellationException) TimingOutcome.CANCELLED else TimingOutcome.FAILURE)
            throw error
        }
    }
    fun rendered() { firstRenderStarted?.let { record(TimingStage.FIRST_RENDER, nowMillis() - it, TimingOutcome.SUCCESS); firstRenderStarted = null } }
    override fun onCleared() { disconnect(); collector?.cancel(); super.onCleared() }
}

internal suspend fun awaitDeviceApproval(deadlineMillis: Long, nowMillis: () -> Long, status: suspend () -> String) {
    withTimeout((deadlineMillis - nowMillis()).coerceAtLeast(0)) {
        while (status() != "approved") delay(1_000)
    }
}
enum class PairPhase { IDLE, QR_READ, LOCAL_CHECK, LAN_PAIR, APPROVAL, READING, READY, EXPIRED, FAILED }
data class ConnectionScreenState(val remote: Boolean = false, val synthetic: Boolean = false, val busy: Boolean = false,
    val endpoint: String? = null, val fingerprint: String? = null, val phase: PairPhase = PairPhase.IDLE,
    val pollingStopped: Boolean = false, val canDiscardPending: Boolean = false, val message: String = "같은 Wi-Fi의 Mac에서 페어링 창을 여세요.")
