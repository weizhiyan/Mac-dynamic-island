package com.zhiyan.dynamicislandremote.network

import android.graphics.Bitmap
import com.zhiyan.dynamicislandremote.data.AINoticeDismissMessage
import com.zhiyan.dynamicislandremote.data.AINoticeMessage
import com.zhiyan.dynamicislandremote.data.AppsMessage
import com.zhiyan.dynamicislandremote.data.AuthRequest
import com.zhiyan.dynamicislandremote.data.BinaryCodec
import com.zhiyan.dynamicislandremote.data.ClientCommand
import com.zhiyan.dynamicislandremote.data.ClientPrefsDto
import com.zhiyan.dynamicislandremote.data.DeniedMessage
import com.zhiyan.dynamicislandremote.data.DeviceInfo
import com.zhiyan.dynamicislandremote.data.FocusResultMessage
import com.zhiyan.dynamicislandremote.data.HelloMessage
import com.zhiyan.dynamicislandremote.data.NoticeMessage
import com.zhiyan.dynamicislandremote.data.PingCommand
import com.zhiyan.dynamicislandremote.data.PongMessage
import com.zhiyan.dynamicislandremote.data.RemoteProtocol
import com.zhiyan.dynamicislandremote.data.ScreenMessage
import com.zhiyan.dynamicislandremote.data.ServerEnvelope
import com.zhiyan.dynamicislandremote.data.SystemStateMessage
import com.zhiyan.dynamicislandremote.data.TextResultMessage
import com.zhiyan.dynamicislandremote.data.WelcomeMessage
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.serialization.encodeToString
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.Response
import okhttp3.WebSocket
import okhttp3.WebSocketListener
import okio.ByteString
import java.net.URI
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicInteger
import java.util.concurrent.atomic.AtomicLong

data class ParsedQrEndpoint(
    val host: String,
    val port: Int,
    val pairCode: String?,
    val isHttpSetup: Boolean
)

/**
 * Low-latency OkHttp WebSocket client strictly aligned with Mac MobileRemoteServer.swift:
 * - Path: wss://<host>:<port>/ws
 * - Mandatory headers: Host: <host>:<port> AND Origin: https://<host>:<port>
 * - TCP_NODELAY enabled + TOFU Certificate Pinning
 * - 2s heartbeat ping, 5.5s stale detection, 1.5s foreground wake probe, 4s handshake timeout
 */
class RemoteSocketClient(
    private val scope: CoroutineScope,
    private val callbacks: Callbacks
) {
    interface Callbacks {
        fun onWelcome(welcome: WelcomeMessage, capturedCertSha256: String?, host: String, port: Int)
        fun onDenied(denied: DeniedMessage)
        fun onApps(apps: AppsMessage)
        fun onSystemState(state: SystemStateMessage)
        fun onNotice(notice: NoticeMessage)
        fun onTextResult(result: TextResultMessage)
        fun onFocusResult(result: FocusResultMessage)
        fun onAINotice(notice: AINoticeMessage)
        fun onAINoticeDismiss(dismiss: AINoticeDismissMessage)
        fun onScreenBitmap(bitmap: Bitmap)
        fun onScreenError(message: String)
        fun onDisconnected(reason: String, shouldReconnect: Boolean)
    }

    private val binaryCodec = BinaryCodec()
    private val cmdSeq = AtomicInteger(1)
    private val connectSeq = AtomicLong(0L)
    private val lastInboundAt = AtomicLong(0L)
    private val lastPongAt = AtomicLong(0L)
    private val connectStartedAt = AtomicLong(0L)
    private val authenticated = AtomicBoolean(false)
    private val connecting = AtomicBoolean(false)

    @Volatile
    private var activeClient: OkHttpClient? = null

    @Volatile
    private var activeSocket: WebSocket? = null

    @Volatile
    private var activeEndpoint: String? = null

    @Volatile
    private var tlsBundle: PinnedTlsBundle? = null

    @Volatile
    private var cachedTlsKey: String? = null

    @Volatile
    private var cachedTlsBundle: PinnedTlsBundle? = null

    private var heartbeatJob: Job? = null
    private var handshakeTimeoutJob: Job? = null
    private var wakeProbeJob: Job? = null

    val isAuthenticated: Boolean get() = authenticated.get()
    val isConnecting: Boolean get() = connecting.get()
    val currentEndpoint: String? get() = activeEndpoint
    fun connectingElapsedMs(): Long = if (connecting.get()) (System.currentTimeMillis() - connectStartedAt.get()).coerceAtLeast(0L) else 0L

    fun connect(
        host: String,
        port: Int,
        deviceId: String,
        deviceName: String,
        pairCode: String?,
        token: String?,
        expectedCertSha256: String?
    ) {
        val authority = if (host.contains(":") && !host.startsWith("[")) "[$host]:$port" else "$host:$port"
        if (pairCode.isNullOrBlank() && activeEndpoint == authority && (authenticated.get() || connecting.get())) {
            return
        }

        disconnect(notify = false)

        val tlsKey = expectedCertSha256?.trim()?.lowercase().orEmpty()
        val bundle = if (tlsKey.isNotEmpty() && cachedTlsKey == tlsKey && cachedTlsBundle != null) {
            cachedTlsBundle!!
        } else {
            PinnedTlsFactory.create(expectedCertSha256).also { created ->
                if (tlsKey.isNotEmpty()) {
                    cachedTlsKey = tlsKey
                    cachedTlsBundle = created
                }
            }
        }
        tlsBundle = bundle

        val client = OkHttpClient.Builder()
            .socketFactory(bundle.tcpNoDelaySocketFactory)
            .sslSocketFactory(bundle.sslSocketFactory, bundle.trustManager)
            .hostnameVerifier(bundle.hostnameVerifier)
            .connectTimeout(1800, TimeUnit.MILLISECONDS)
            .readTimeout(0, TimeUnit.MILLISECONDS)
            .writeTimeout(3, TimeUnit.SECONDS)
            .retryOnConnectionFailure(false)
            .build()
        activeClient = client
        activeEndpoint = authority

        val url = "wss://$authority/ws"
        val origin = "https://$authority"

        val request = Request.Builder()
            .url(url)
            .header("Host", authority)
            .header("Origin", origin)
            .build()

        val sessionToken = connectSeq.incrementAndGet()
        val now = System.currentTimeMillis()
        lastInboundAt.set(now)
        lastPongAt.set(now)
        connectStartedAt.set(now)
        authenticated.set(false)
        connecting.set(true)

        val ws = client.newWebSocket(request, object : WebSocketListener() {
            override fun onOpen(webSocket: WebSocket, response: Response) {
                if (connectSeq.get() != sessionToken) return
                lastInboundAt.set(System.currentTimeMillis())

                val auth = if (!pairCode.isNullOrBlank()) {
                    AuthRequest(method = "pair", code = pairCode.trim().uppercase())
                } else {
                    AuthRequest(method = "token", token = token)
                }
                val hello = HelloMessage(
                    device = DeviceInfo(id = deviceId, name = deviceName, model = "Android"),
                    auth = auth
                )
                webSocket.send(RemoteProtocol.json.encodeToString(hello))
                startHandshakeTimeout(webSocket)
            }

            override fun onMessage(webSocket: WebSocket, text: String) {
                if (connectSeq.get() != sessionToken) return
                lastInboundAt.set(System.currentTimeMillis())
                handleTextMessage(text, host, port)
            }

            override fun onMessage(webSocket: WebSocket, bytes: ByteString) {
                if (connectSeq.get() != sessionToken) return
                lastInboundAt.set(System.currentTimeMillis())
                val raw = bytes.toByteArray()
                val bmp = BinaryCodec.decodeScreenFrame(raw) ?: return
                callbacks.onScreenBitmap(bmp)
                sendCommand(ClientCommand(t = "screenAck"))
            }

            override fun onClosing(webSocket: WebSocket, code: Int, reason: String) {
                webSocket.close(1000, null)
            }

            override fun onClosed(webSocket: WebSocket, code: Int, reason: String) {
                if (connectSeq.get() != sessionToken) return
                cleanupTimers()
                authenticated.set(false)
                connecting.set(false)
                activeEndpoint = null
                callbacks.onDisconnected(reason.ifBlank { "连接已关闭 ($code)" }, shouldReconnect = code != 1008)
            }

            override fun onFailure(webSocket: WebSocket, t: Throwable, response: Response?) {
                if (connectSeq.get() != sessionToken) return
                cleanupTimers()
                authenticated.set(false)
                connecting.set(false)
                activeEndpoint = null
                val msg = t.message ?: "无法连接到 Mac"
                callbacks.onDisconnected(msg, shouldReconnect = true)
            }
        })
        activeSocket = ws
    }

    fun disconnect(notify: Boolean = false) {
        connectSeq.incrementAndGet()
        cleanupTimers()
        authenticated.set(false)
        connecting.set(false)
        activeEndpoint = null
        val socket = activeSocket
        activeSocket = null
        socket?.let {
            runCatching { it.send(RemoteProtocol.json.encodeToString(ClientCommand(t = "release"))) }
            runCatching { it.close(1000, "Client disconnect") }
        }
        activeClient?.dispatcher?.executorService?.shutdown()
        activeClient = null
        if (notify) {
            callbacks.onDisconnected("已主动断开", shouldReconnect = false)
        }
    }

    /**
     * Ultra-fast LAN foreground wake probe: healthy Mac replies in <15ms;
     * if no pong within 450ms, the background TCP socket is dead -> kill & reconnect immediately.
     */
    fun probeOnForegroundWake() {
        val ws = activeSocket ?: return
        if (!authenticated.get()) return
        val probeSentAt = System.currentTimeMillis()
        val ok = runCatching { sendPing(ws) }.getOrDefault(false)
        if (!ok) {
            forceKillForReconnect("唤醒探活断开")
            return
        }
        wakeProbeJob?.cancel()
        wakeProbeJob = scope.launch(Dispatchers.IO) {
            delay(450L)
            if (lastPongAt.get() < probeSentAt && activeSocket === ws) {
                forceKillForReconnect("唤醒探活超时")
            }
        }
    }

    // ---- Binary High-Frequency Sends (Zero GC) ----

    fun sendPointerDelta(dx: Float, dy: Float): Boolean {
        val ws = activeSocket ?: return false
        if (!authenticated.get()) return false
        return ws.send(binaryCodec.encodeMove(dx, dy))
    }

    fun sendScrollDelta(dx: Float, dy: Float): Boolean {
        val ws = activeSocket ?: return false
        if (!authenticated.get()) return false
        return ws.send(binaryCodec.encodeScroll(dx, dy))
    }

    // ---- Text JSON Commands ----

    fun sendCommand(cmd: ClientCommand): Boolean {
        val ws = activeSocket ?: return false
        if (!authenticated.get()) return false
        return ws.send(RemoteProtocol.json.encodeToString(cmd))
    }

    fun sendButton(button: String, op: String, clicks: Int? = null) =
        sendCommand(ClientCommand(t = "button", button = button, op = op, clicks = clicks))

    fun sendRelease() = sendCommand(ClientCommand(t = "release"))

    fun sendScrollPhase(op: String) = sendCommand(ClientCommand(t = "scroll", op = op))

    fun sendKey(key: String) = sendCommand(ClientCommand(t = "key", key = key))

    fun sendText(text: String, appId: String? = null, submit: Boolean = false): Int {
        val id = cmdSeq.getAndIncrement()
        sendCommand(
            ClientCommand(
                t = "text",
                id = id,
                text = text,
                appId = appId,
                action = if (submit) "submit" else null
            )
        )
        return id
    }

    fun sendSyncEdit(deleteCount: Int, text: String) =
        sendCommand(ClientCommand(t = "syncEdit", deleteCount = deleteCount, text = text))

    fun sendShortcut(action: String) =
        sendCommand(ClientCommand(t = "shortcut", action = action))

    fun sendMacVoice(preset: String, op: String, appId: String? = null) =
        sendCommand(ClientCommand(t = "macVoice", preset = preset, op = op, appId = appId))

    fun requestApps(all: Boolean = false) =
        sendCommand(ClientCommand(t = "apps", scope = if (all) "all" else "running"))

    fun activateApp(appId: String) =
        sendCommand(ClientCommand(t = "appAction", appId = appId, id = cmdSeq.getAndIncrement()))

    fun focusAppInput(appId: String) =
        sendCommand(ClientCommand(t = "focusInput", appId = appId, id = cmdSeq.getAndIncrement()))

    fun requestSystemState() = sendCommand(ClientCommand(t = "systemState"))

    fun setLevel(target: String, value: Double) =
        sendCommand(ClientCommand(t = "setLevel", target = target, value = value.coerceIn(0.0, 1.0)))

    fun startScreen(zoomed: Boolean) = sendCommand(ClientCommand(t = "screen", zoomed = zoomed))

    fun stopScreen() = sendCommand(ClientCommand(t = "screenStop"))

    fun sendAINoticeAction(action: String, noticeId: String?, appId: String?) =
        sendCommand(ClientCommand(t = "aiNoticeAction", action = action, noticeId = noticeId, appId = appId))

    fun sendAIApproveOrEnter(appId: String? = null) =
        sendCommand(ClientCommand(t = "aiApproveOrEnter", appId = appId))

    fun savePrefs(prefs: ClientPrefsDto) =
        sendCommand(ClientCommand(t = "savePrefs", prefs = prefs))

    // ---- Internal Message Dispatch ----

    private fun handleTextMessage(text: String, host: String, port: Int) {
        val envelope = runCatching {
            RemoteProtocol.json.decodeFromString<ServerEnvelope>(text)
        }.getOrNull() ?: return

        when (envelope.t) {
            "welcome" -> {
                handshakeTimeoutJob?.cancel()
                connecting.set(false)
                authenticated.set(true)
                val welcome = runCatching { RemoteProtocol.json.decodeFromString<WelcomeMessage>(text) }.getOrNull()
                    ?: return
                startHeartbeatLoop()
                callbacks.onWelcome(welcome, tlsBundle?.capturedSha256, host, port)
            }
            "denied" -> {
                handshakeTimeoutJob?.cancel()
                connecting.set(false)
                authenticated.set(false)
                activeEndpoint = null
                val denied = runCatching { RemoteProtocol.json.decodeFromString<DeniedMessage>(text) }.getOrNull()
                    ?: return
                callbacks.onDenied(denied)
            }
            "pong" -> {
                lastPongAt.set(System.currentTimeMillis())
                runCatching { RemoteProtocol.json.decodeFromString<PongMessage>(text) }
            }
            "apps" -> {
                val msg = runCatching { RemoteProtocol.json.decodeFromString<AppsMessage>(text) }.getOrNull() ?: return
                callbacks.onApps(msg)
            }
            "systemState" -> {
                val msg = runCatching { RemoteProtocol.json.decodeFromString<SystemStateMessage>(text) }.getOrNull()
                    ?: return
                callbacks.onSystemState(msg)
            }
            "notice" -> {
                val msg = runCatching { RemoteProtocol.json.decodeFromString<NoticeMessage>(text) }.getOrNull() ?: return
                callbacks.onNotice(msg)
            }
            "textResult" -> {
                val msg = runCatching { RemoteProtocol.json.decodeFromString<TextResultMessage>(text) }.getOrNull()
                    ?: return
                callbacks.onTextResult(msg)
            }
            "focusResult" -> {
                val msg = runCatching { RemoteProtocol.json.decodeFromString<FocusResultMessage>(text) }.getOrNull()
                    ?: return
                callbacks.onFocusResult(msg)
            }
            "aiNotice" -> {
                val msg = runCatching { RemoteProtocol.json.decodeFromString<AINoticeMessage>(text) }.getOrNull()
                    ?: return
                callbacks.onAINotice(msg)
            }
            "aiNoticeDismiss" -> {
                val msg = runCatching { RemoteProtocol.json.decodeFromString<AINoticeDismissMessage>(text) }.getOrNull()
                    ?: return
                callbacks.onAINoticeDismiss(msg)
            }
            "screen" -> {
                val msg = runCatching { RemoteProtocol.json.decodeFromString<ScreenMessage>(text) }.getOrNull() ?: return
                msg.message?.let { callbacks.onScreenError(it) }
            }
        }
    }

    private fun startHandshakeTimeout(targetWs: WebSocket) {
        handshakeTimeoutJob?.cancel()
        handshakeTimeoutJob = scope.launch(Dispatchers.IO) {
            delay(2_200L)
            if (!authenticated.get() && activeSocket === targetWs) {
                forceKillForReconnect("握手超时")
            }
        }
    }

    private fun startHeartbeatLoop() {
        heartbeatJob?.cancel()
        heartbeatJob = scope.launch(Dispatchers.IO) {
            while (isActive && authenticated.get()) {
                val ws = activeSocket ?: break
                val now = System.currentTimeMillis()
                if (now - lastInboundAt.get() > RemoteProtocol.STALE_TIMEOUT_MS) {
                    forceKillForReconnect("心跳超时")
                    break
                }
                sendPing(ws)
                delay(RemoteProtocol.HEARTBEAT_INTERVAL_MS)
            }
        }
    }

    private fun sendPing(ws: WebSocket): Boolean {
        val payload = RemoteProtocol.json.encodeToString(PingCommand(id = System.currentTimeMillis()))
        return ws.send(payload)
    }

    fun forceKillForReconnect(reason: String) {
        val ws = activeSocket
        activeSocket = null
        activeEndpoint = null
        cleanupTimers()
        authenticated.set(false)
        connecting.set(false)
        runCatching { ws?.cancel() }
        callbacks.onDisconnected(reason, shouldReconnect = true)
    }

    private fun cleanupTimers() {
        heartbeatJob?.cancel()
        heartbeatJob = null
        handshakeTimeoutJob?.cancel()
        handshakeTimeoutJob = null
        wakeProbeJob?.cancel()
        wakeProbeJob = null
    }

    companion object {
        /**
         * Parses Mac QR URL: either https://<ip>:<port>/?pair=XXXXXX or http://<ip>:<setupPort>/?pair=XXXXXX
         */
        fun parseQrUrl(raw: String): ParsedQrEndpoint? {
            val trimmed = raw.trim()
            val uri = runCatching { URI(trimmed) }.getOrNull() ?: return null
            val host = uri.host?.takeIf { it.isNotBlank() } ?: return null
            val scheme = uri.scheme?.lowercase() ?: return null
            val port = if (uri.port > 0) uri.port else if (scheme == "https") 17890 else 17880
            val pairCode = uri.rawQuery
                ?.split("&")
                ?.mapNotNull { kv ->
                    val parts = kv.split("=", limit = 2)
                    if (parts.size == 2 && parts[0] == "pair") parts[1] else null
                }
                ?.firstOrNull()
                ?.trim()
                ?.uppercase()
                ?.takeIf { it.length == 6 }

            return ParsedQrEndpoint(
                host = host,
                port = port,
                pairCode = pairCode,
                isHttpSetup = scheme == "http"
            )
        }

        /**
         * If QR points to HTTP setupPort (17880..17889), fetches the setup HTML and extracts the true https://<host>:<port>/?pair=... link.
         */
        suspend fun resolveHttpSetupEndpoint(parsed: ParsedQrEndpoint): ParsedQrEndpoint = withContext(Dispatchers.IO) {
            if (!parsed.isHttpSetup) return@withContext parsed
            val client = OkHttpClient.Builder()
                .connectTimeout(3, TimeUnit.SECONDS)
                .readTimeout(3, TimeUnit.SECONDS)
                .build()
            val query = parsed.pairCode?.let { "?pair=$it" }.orEmpty()
            val req = Request.Builder()
                .url("http://${parsed.host}:${parsed.port}/$query")
                .build()
            runCatching {
                client.newCall(req).execute().use { resp ->
                    val html = resp.body?.string().orEmpty()
                    val match = Regex("""href="(https://[^"]+)"""").find(html)
                    val targetUrl = match?.groupValues?.getOrNull(1)
                    if (targetUrl != null) {
                        parseQrUrl(targetUrl)?.let { resolved ->
                            return@withContext resolved.copy(
                                pairCode = resolved.pairCode ?: parsed.pairCode,
                                isHttpSetup = false
                            )
                        }
                    }
                }
            }
            // Fallback: Mac HTTPS server starts at setupPort + 10 (17890)
            parsed.copy(port = if (parsed.port in 17880..17889) parsed.port + 10 else 17890, isHttpSetup = false)
        }
    }
}
