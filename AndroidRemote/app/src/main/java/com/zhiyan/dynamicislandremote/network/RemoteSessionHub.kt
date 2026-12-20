package com.zhiyan.dynamicislandremote.network

import android.content.Context
import android.graphics.Bitmap
import com.zhiyan.dynamicislandremote.data.AINoticeDismissMessage
import com.zhiyan.dynamicislandremote.data.AINoticeMessage
import com.zhiyan.dynamicislandremote.data.AppsMessage
import com.zhiyan.dynamicislandremote.data.ConnectionState
import com.zhiyan.dynamicislandremote.data.DeniedMessage
import com.zhiyan.dynamicislandremote.data.DiscoveredMac
import com.zhiyan.dynamicislandremote.data.FocusResultMessage
import com.zhiyan.dynamicislandremote.data.NoticeMessage
import com.zhiyan.dynamicislandremote.data.PairingCredentials
import com.zhiyan.dynamicislandremote.data.PrefsRepository
import com.zhiyan.dynamicislandremote.data.RemoteAppInfo
import com.zhiyan.dynamicislandremote.data.SystemStateMessage
import com.zhiyan.dynamicislandremote.data.TextResultMessage
import com.zhiyan.dynamicislandremote.data.UserPrefs
import com.zhiyan.dynamicislandremote.data.WelcomeMessage
import com.zhiyan.dynamicislandremote.input.HapticsController
import com.zhiyan.dynamicislandremote.notification.AINotificationEngine
import com.zhiyan.dynamicislandremote.notification.GlobalIslandOverlay
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.launch
import java.util.concurrent.atomic.AtomicBoolean

private sealed interface PendingApproveCommand {
    data class NoticeAction(val action: String, val noticeId: String?, val appId: String?) : PendingApproveCommand
    data class ApproveApp(val appId: String?) : PendingApproveCommand
}

/**
 * Central process-wide state & connection coordinator shared by RemoteConnectionService,
 * GlobalIslandOverlay, AINoticeActionReceiver, and Jetpack Compose UI.
 */
class RemoteSessionHub private constructor(context: Context) : RemoteSocketClient.Callbacks {
    private val appContext = context.applicationContext
    val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)

    val prefsRepo = PrefsRepository(appContext)
    val discovery = MacDiscoveryManager(appContext)
    val notificationEngine = AINotificationEngine(appContext, scope)
    val haptics = HapticsController(appContext)
    val socketClient = RemoteSocketClient(scope, this)

    val globalIslandOverlay: GlobalIslandOverlay = GlobalIslandOverlay(
        context = appContext,
        onConfirm = { notice ->
            sendAINoticeAction(action = "confirm", noticeId = notice.id, appId = notice.appName)
        },
        onFocusOrReply = { notice ->
            sendAINoticeAction(action = "focus", noticeId = notice.id, appId = notice.appName)
        },
        onDismissNotice = { notice ->
            sendAINoticeAction(action = "dismiss", noticeId = notice.id, appId = notice.appName)
        }
    )

    val credentials: StateFlow<PairingCredentials> = prefsRepo.credentialsFlow.stateIn(
        scope,
        SharingStarted.Eagerly,
        PairingCredentials("", "Android", null, null, null, null, null, null)
    )

    val userPrefs: StateFlow<UserPrefs> = prefsRepo.userPrefsFlow.stateIn(
        scope,
        SharingStarted.Eagerly,
        UserPrefs()
    )

    val discoveredMacs: StateFlow<List<DiscoveredMac>> = discovery.discoveredMacs

    private val _connectionState = MutableStateFlow<ConnectionState>(ConnectionState.Disconnected)
    val connectionState: StateFlow<ConnectionState> = _connectionState.asStateFlow()

    private val _runningApps = MutableStateFlow<List<RemoteAppInfo>>(emptyList())
    val runningApps: StateFlow<List<RemoteAppInfo>> = _runningApps.asStateFlow()

    private val _allApps = MutableStateFlow<List<RemoteAppInfo>>(emptyList())
    val allApps: StateFlow<List<RemoteAppInfo>> = _allApps.asStateFlow()

    private val _systemState = MutableStateFlow(SystemStateMessage())
    val systemState: StateFlow<SystemStateMessage> = _systemState.asStateFlow()

    private val _activeAINotice = MutableStateFlow<AINoticeMessage?>(null)
    val activeAINotice: StateFlow<AINoticeMessage?> = _activeAINotice.asStateFlow()

    private val _toastMessage = MutableStateFlow<String?>(null)
    val toastMessage: StateFlow<String?> = _toastMessage.asStateFlow()

    private val _screenBitmap = MutableStateFlow<Bitmap?>(null)
    val screenBitmap: StateFlow<Bitmap?> = _screenBitmap.asStateFlow()

    private val _screenStreaming = MutableStateFlow(false)
    val screenStreaming: StateFlow<Boolean> = _screenStreaming.asStateFlow()

    private val _screenZoomed = MutableStateFlow(false)
    val screenZoomed: StateFlow<Boolean> = _screenZoomed.asStateFlow()

    private val _screenError = MutableStateFlow<String?>(null)
    val screenError: StateFlow<String?> = _screenError.asStateFlow()

    private val _isForeground = AtomicBoolean(false)
    private var reconnectJob: Job? = null
    private var toastClearJob: Job? = null
    private var pendingPairingMacId: String? = null
    private var reconnectAttempt = 0

    @Volatile
    private var pendingApprove: PendingApproveCommand? = null

    init {
        // Observe mDNS discovery for instant zero-QR reconnect when bound Mac appears or changes IP
        scope.launch(Dispatchers.IO) {
            discovery.discoveredMacs.collect { macs ->
                if (macs.isEmpty()) return@collect
                val creds = prefsRepo.getCredentials()
                if (!creds.isPaired) return@collect
                if (socketClient.isAuthenticated) return@collect

                val matched = findMatchingMac(macs, creds) ?: return@collect
                val matchedAuthority = "${matched.ipAddress}:${matched.port}"
                if (socketClient.isConnecting && socketClient.currentEndpoint == matchedAuthority) return@collect
                reconnectJob?.cancel()
                connectWithToken(matched.ipAddress, matched.port, creds, matched.macId)
            }
        }
    }

    fun setForeground(foreground: Boolean) {
        val wasForeground = _isForeground.getAndSet(foreground)
        if (foreground && !wasForeground) {
            onResumeFastCheck()
        }
    }

    fun onResumeFastCheck() {
        _isForeground.set(true)
        reconnectAttempt = 0
        when {
            socketClient.isAuthenticated -> {
                socketClient.probeOnForegroundWake()
            }
            socketClient.isConnecting && socketClient.connectingElapsedMs() > 900L -> {
                socketClient.disconnect(notify = false)
                triggerAutoReconnect(immediate = true)
            }
            !socketClient.isConnecting -> {
                triggerAutoReconnect(immediate = true)
            }
        }
    }

    fun startDiscoveryAndAutoConnect() {
        discovery.startDiscovery()
        scope.launch(Dispatchers.IO) {
            val creds = prefsRepo.getCredentials()
            if (!creds.isPaired) return@launch
            if (socketClient.isAuthenticated || socketClient.isConnecting) return@launch
            connectBestAvailable(creds)
        }
    }

    fun onWifiAvailable() {
        discovery.restartDiscovery()
        triggerAutoReconnect(immediate = true)
    }

    fun pairWithQr(rawQrText: String) {
        val parsed = RemoteSocketClient.parseQrUrl(rawQrText)
        if (parsed == null) {
            showToast("无法识别灵动岛配对二维码")
            return
        }
        scope.launch(Dispatchers.IO) {
            _connectionState.value = ConnectionState.Connecting("${parsed.host}:${parsed.port}")
            val resolved = if (parsed.isHttpSetup) {
                val mdnsMatch = discovery.discoveredMacs.value.firstOrNull { it.ipAddress == parsed.host }
                if (mdnsMatch != null) {
                    pendingPairingMacId = mdnsMatch.macId
                    parsed.copy(port = mdnsMatch.port, isHttpSetup = false)
                } else {
                    RemoteSocketClient.resolveHttpSetupEndpoint(parsed)
                }
            } else {
                parsed
            }
            pairManually(
                host = resolved.host,
                port = resolved.port,
                pairCode = resolved.pairCode.orEmpty(),
                macId = pendingPairingMacId
            )
        }
    }

    fun pairManually(host: String, port: Int, pairCode: String, macId: String? = null) {
        val cleanHost = host.trim()
        val cleanCode = pairCode.trim().uppercase()
        if (cleanHost.isEmpty() || port !in 1..65535 || cleanCode.length != 6) {
            showToast("请填写正确的地址、端口和 6 位配对码")
            return
        }
        scope.launch(Dispatchers.IO) {
            reconnectJob?.cancel()
            pendingPairingMacId = macId ?: discovery.discoveredMacs.value
                .firstOrNull { it.ipAddress == cleanHost && it.port == port }?.macId
            val creds = prefsRepo.getCredentials()
            _connectionState.value = ConnectionState.Connecting("$cleanHost:$port")
            socketClient.connect(
                host = cleanHost,
                port = port,
                deviceId = creds.deviceId,
                deviceName = creds.deviceName,
                pairCode = cleanCode,
                token = null,
                expectedCertSha256 = null
            )
        }
    }

    fun forgetPairingAndDisconnect() {
        reconnectJob?.cancel()
        pendingApprove = null
        stopScreenStream()
        socketClient.disconnect(notify = false)
        _activeAINotice.value = null
        globalIslandOverlay.dismissImmediate()
        notificationEngine.dismissAllAINotices()
        scope.launch(Dispatchers.IO) {
            prefsRepo.clearPairing()
            _connectionState.value = ConnectionState.Disconnected
        }
    }

    fun triggerAutoReconnect(immediate: Boolean = false) {
        reconnectJob?.cancel()
        reconnectJob = scope.launch(Dispatchers.IO) {
            val creds = prefsRepo.getCredentials()
            if (!creds.isPaired) return@launch
            if (!immediate) {
                val inForeground = _isForeground.get()
                val backoffMs = if (inForeground) {
                    when {
                        reconnectAttempt <= 1 -> 150L
                        reconnectAttempt == 2 -> 400L
                        else -> 900L
                    }
                } else {
                    when {
                        reconnectAttempt <= 1 -> 600L
                        reconnectAttempt == 2 -> 1_800L
                        else -> 3_500L
                    }
                }
                delay(backoffMs)
            }
            if (socketClient.isAuthenticated) return@launch
            reconnectAttempt++
            connectBestAvailable(creds)
        }
    }

    private suspend fun connectBestAvailable(creds: PairingCredentials) {
        val discovered = discovery.discoveredMacs.value
        val matched = findMatchingMac(discovered, creds)
        if (matched != null) {
            connectWithToken(matched.ipAddress, matched.port, creds, matched.macId)
            return
        }
        val lastHost = creds.lastHost
        val lastPort = creds.lastPort
        if (!lastHost.isNullOrBlank() && lastPort != null && lastPort > 0) {
            connectWithToken(lastHost, lastPort, creds, creds.boundMacId)
        } else {
            _connectionState.value = ConnectionState.Discovering
            discovery.restartDiscovery()
        }
    }

    private fun connectWithToken(host: String, port: Int, creds: PairingCredentials, macId: String?) {
        pendingPairingMacId = macId ?: creds.boundMacId
        _connectionState.value = ConnectionState.Connecting(creds.boundMacName ?: host)
        socketClient.connect(
            host = host,
            port = port,
            deviceId = creds.deviceId,
            deviceName = creds.deviceName,
            pairCode = null,
            token = creds.token,
            expectedCertSha256 = creds.pinnedCertSha256
        )
    }

    private fun findMatchingMac(macs: List<DiscoveredMac>, creds: PairingCredentials): DiscoveredMac? {
        if (!creds.boundMacId.isNullOrBlank()) {
            macs.firstOrNull { it.macId == creds.boundMacId }?.let { return it }
        }
        if (!creds.pinnedCertSha256.isNullOrBlank()) {
            macs.firstOrNull { it.fingerprint.equals(creds.pinnedCertSha256, ignoreCase = true) }?.let { return it }
        }
        if (!creds.boundMacName.isNullOrBlank()) {
            macs.firstOrNull { it.hostName.equals(creds.boundMacName, ignoreCase = true) }?.let { return it }
        }
        return if (macs.size == 1) macs.first() else null
    }

    // ---- High-level Actions ----

    fun updateUserPrefs(syncToMac: Boolean = true, transform: (UserPrefs) -> UserPrefs) {
        scope.launch(Dispatchers.IO) {
            val updated = prefsRepo.updatePrefs(transform)
            if (syncToMac && socketClient.isAuthenticated) {
                socketClient.savePrefs(updated.toWireDto())
            }
        }
    }

    fun sendAINoticeAction(action: String, noticeId: String?, appId: String?) {
        val sent = socketClient.sendAINoticeAction(action, noticeId, appId)
        if (!sent && action == "confirm") {
            pendingApprove = PendingApproveCommand.NoticeAction(action, noticeId, appId)
            showToast("连接断开，正在快速重连并发送同意…")
            triggerAutoReconnect(immediate = true)
            return
        }
        if (action == "dismiss" || action == "focus") {
            _activeAINotice.value = null
            globalIslandOverlay.dismissIfMatching(noticeId)
            notificationEngine.dismissNotice(noticeId)
        }
    }

    fun sendAIApprove(appId: String?) {
        val activeNotice = _activeAINotice.value
        if (activeNotice != null && activeNotice.kind.equals("confirm", ignoreCase = true)) {
            sendAINoticeAction("confirm", activeNotice.id, activeNotice.appName ?: appId)
            return
        }
        val sent = socketClient.sendAIApproveOrEnter(appId)
        if (!sent) {
            pendingApprove = PendingApproveCommand.ApproveApp(appId)
            showToast("连接断开，正在快速重连并发送同意…")
            triggerAutoReconnect(immediate = true)
        }
    }

    fun sendQuickReply(text: String, appName: String?) {
        val targetAppId = resolveAppIdByName(appName)
        socketClient.sendText(text = text, appId = targetAppId, submit = true)
        _activeAINotice.value = null
        globalIslandOverlay.dismissImmediate()
    }

    fun startScreenStream(zoomed: Boolean = _screenZoomed.value) {
        _screenError.value = null
        _screenZoomed.value = zoomed
        _screenStreaming.value = true
        socketClient.startScreen(zoomed)
    }

    fun stopScreenStream() {
        if (_screenStreaming.value) {
            _screenStreaming.value = false
            socketClient.stopScreen()
        }
    }

    fun toggleScreenZoom() {
        val next = !_screenZoomed.value
        _screenZoomed.value = next
        if (_screenStreaming.value) {
            socketClient.startScreen(next)
        }
    }

    fun dismissForegroundNotice() {
        val id = _activeAINotice.value?.id
        _activeAINotice.value = null
        globalIslandOverlay.dismissIfMatching(id)
        notificationEngine.dismissNotice(id)
    }

    fun showToast(message: String) {
        _toastMessage.value = message
        toastClearJob?.cancel()
        toastClearJob = scope.launch {
            delay(2_600L)
            if (_toastMessage.value == message) {
                _toastMessage.value = null
            }
        }
    }

    private fun resolveAppIdByName(appName: String?): String? {
        if (appName.isNullOrBlank()) return null
        return _runningApps.value.firstOrNull {
            it.name.equals(appName, ignoreCase = true) ||
                it.name.contains(appName, ignoreCase = true) ||
                it.id.contains(appName, ignoreCase = true)
        }?.id
    }

    // ---- RemoteSocketClient.Callbacks ----

    override fun onWelcome(
        welcome: WelcomeMessage,
        capturedCertSha256: String?,
        host: String,
        port: Int
    ) {
        reconnectAttempt = 0
        reconnectJob?.cancel()
        _connectionState.value = ConnectionState.Authenticated(
            hostName = welcome.host.name,
            ipAddress = host,
            port = port,
            features = welcome.features
        )
        // Flush any queued approve command that was tapped while disconnected
        val queued = pendingApprove
        pendingApprove = null
        when (queued) {
            is PendingApproveCommand.NoticeAction -> {
                socketClient.sendAINoticeAction(queued.action, queued.noticeId, queued.appId)
            }
            is PendingApproveCommand.ApproveApp -> {
                socketClient.sendAIApproveOrEnter(queued.appId)
            }
            null -> Unit
        }

        scope.launch(Dispatchers.IO) {
            prefsRepo.savePairing(
                token = welcome.token,
                pinnedCertSha256 = capturedCertSha256,
                macId = pendingPairingMacId,
                macName = welcome.host.name,
                host = host,
                port = port
            )
            prefsRepo.mergeRemotePrefs(welcome.prefs)
        }
    }

    override fun onDenied(denied: DeniedMessage) {
        val requiresRepair = denied.reason == "unknown" || denied.reason == "expiredCode"
        if (denied.reason == "unknown") {
            scope.launch(Dispatchers.IO) {
                prefsRepo.clearPairing()
            }
        }
        _connectionState.value = ConnectionState.Error(denied.message, requiresRepair = requiresRepair)
        showToast(denied.message)
    }

    override fun onApps(apps: AppsMessage) {
        if (apps.scope == "all") {
            _allApps.value = apps.apps
        } else {
            _runningApps.value = apps.apps
        }
    }

    override fun onSystemState(state: SystemStateMessage) {
        _systemState.value = state
    }

    override fun onNotice(notice: NoticeMessage) {
        showToast(notice.message)
        if (notice.code == "aiNotice" || notice.code == "aiApprove") {
            val isSuccess = notice.message.contains("已自动点击同意") || notice.message.contains("已同意")
            if (isSuccess) {
                _activeAINotice.value = null
                globalIslandOverlay.showApproveResult(true, notice.message)
                notificationEngine.onConfirmResultSuccess(vibrate = userPrefs.value.aiNotifyVibrate)
            } else {
                globalIslandOverlay.showApproveResult(false, notice.message)
            }
        }
    }

    override fun onTextResult(result: TextResultMessage) {
        if (!result.accepted && !result.message.isNullOrBlank()) {
            showToast(result.message)
        }
    }

    override fun onFocusResult(result: FocusResultMessage) {
        if (!result.focused && result.message.isNotBlank()) {
            showToast(result.message)
        }
    }

    override fun onAINotice(notice: AINoticeMessage) {
        val prefs = userPrefs.value
        if (!prefs.aiNotifyEnabled) return

        _activeAINotice.value = notice
        if (prefs.aiNotifyVibrate) {
            notificationEngine.vibrateForKind(notice.kind)
        }

        // Prefer system-wide floating black Dynamic Island overlay whenever permission is granted
        val shownInOverlay = globalIslandOverlay.show(notice)
        if (!shownInOverlay && !_isForeground.get()) {
            // Graceful fallback to system Heads-up notification when overlay permission is not granted
            notificationEngine.showBackgroundAINotice(notice, vibrate = false)
        }
    }

    override fun onAINoticeDismiss(dismiss: AINoticeDismissMessage) {
        val current = _activeAINotice.value
        if (dismiss.id == null || current?.id == dismiss.id) {
            _activeAINotice.value = null
        }
        globalIslandOverlay.dismissIfMatching(dismiss.id)
        notificationEngine.dismissNotice(dismiss.id)
    }

    override fun onScreenBitmap(bitmap: Bitmap) {
        _screenError.value = null
        _screenBitmap.value = bitmap
    }

    override fun onScreenError(message: String) {
        _screenStreaming.value = false
        _screenError.value = message
    }

    override fun onDisconnected(reason: String, shouldReconnect: Boolean) {
        _screenStreaming.value = false
        if (shouldReconnect && credentials.value.isPaired) {
            _connectionState.value = ConnectionState.Reconnecting(reason)
            val immediateNow = _isForeground.get() && reconnectAttempt == 0
            triggerAutoReconnect(immediate = immediateNow)
        } else {
            _connectionState.value = ConnectionState.Disconnected
        }
    }

    companion object {
        @Volatile
        private var instance: RemoteSessionHub? = null

        fun get(context: Context): RemoteSessionHub {
            return instance ?: synchronized(this) {
                instance ?: RemoteSessionHub(context.applicationContext).also { instance = it }
            }
        }
    }
}
