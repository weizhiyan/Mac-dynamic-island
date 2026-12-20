package com.zhiyan.dynamicislandremote

import android.Manifest
import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.os.Build
import android.os.Bundle
import android.speech.RecognitionListener
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer
import androidx.activity.ComponentActivity
import androidx.activity.SystemBarStyle
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.scaleIn
import androidx.compose.animation.slideInHorizontally
import androidx.compose.animation.slideOutHorizontally
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalLifecycleOwner
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.core.content.ContextCompat
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.WindowInsetsControllerCompat
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import com.zhiyan.dynamicislandremote.data.MainTab
import com.zhiyan.dynamicislandremote.data.RemoteAppInfo
import com.zhiyan.dynamicislandremote.network.RemoteConnectionService
import com.zhiyan.dynamicislandremote.network.RemoteSessionHub
import com.zhiyan.dynamicislandremote.notification.AINotificationEngine
import com.zhiyan.dynamicislandremote.ui.components.AppIconThumb
import com.zhiyan.dynamicislandremote.ui.components.FloatingBottomDock
import com.zhiyan.dynamicislandremote.ui.components.InlineNoticeIsland
import com.zhiyan.dynamicislandremote.ui.components.SideRailDock
import com.zhiyan.dynamicislandremote.ui.intro.BinaryIntroOverlay
import com.zhiyan.dynamicislandremote.ui.screens.ControlCenterScreen
import com.zhiyan.dynamicislandremote.ui.screens.PairingScreen
import com.zhiyan.dynamicislandremote.ui.screens.ScreenMirrorScreen
import com.zhiyan.dynamicislandremote.ui.screens.SettingsSheet
import com.zhiyan.dynamicislandremote.ui.screens.TouchpadScreen
import com.zhiyan.dynamicislandremote.ui.theme.ObsidianTheme
import com.zhiyan.dynamicislandremote.ui.theme.ObsidianTokens
import com.zhiyan.dynamicislandremote.ui.theme.obsidianSurface
import java.util.Locale

class MainActivity : ComponentActivity() {
    private var coldStartIntroPending = true

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge(
            statusBarStyle = SystemBarStyle.dark(android.graphics.Color.TRANSPARENT),
            navigationBarStyle = SystemBarStyle.dark(android.graphics.Color.TRANSPARENT)
        )
        handleIncomingIntent(intent)

        setContent {
            ObsidianTheme {
                RemoteRootScreen(
                    playColdIntroInitially = coldStartIntroPending,
                    onColdIntroFinished = { coldStartIntroPending = false }
                )
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        handleIncomingIntent(intent)
    }

    private fun handleIncomingIntent(intent: Intent?) {
        if (intent?.getBooleanExtra(AINotificationEngine.EXTRA_OPEN_VIBE, false) == true) {
            val hub = RemoteSessionHub.get(this)
            hub.updateUserPrefs(syncToMac = false) {
                it.copy(lastTab = MainTab.TOUCHPAD)
            }
        }
    }
}

private fun tabOrderIndex(tab: MainTab): Int = when (tab) {
    MainTab.TOUCHPAD -> 0
    MainTab.CONTROL -> 1
    MainTab.SCREEN -> 2
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun RemoteRootScreen(
    playColdIntroInitially: Boolean,
    onColdIntroFinished: () -> Unit
) {
    val context = LocalContext.current
    val lifecycleOwner = LocalLifecycleOwner.current
    val hub = remember { RemoteSessionHub.get(context) }

    val credentials by hub.credentials.collectAsState()
    val userPrefs by hub.userPrefs.collectAsState()
    val connectionState by hub.connectionState.collectAsState()
    val discoveredMacs by hub.discoveredMacs.collectAsState()
    val runningApps by hub.runningApps.collectAsState()
    val allApps by hub.allApps.collectAsState()
    val systemState by hub.systemState.collectAsState()
    val activeAINotice by hub.activeAINotice.collectAsState()
    val toastMessage by hub.toastMessage.collectAsState()
    val screenBitmap by hub.screenBitmap.collectAsState()
    val screenStreaming by hub.screenStreaming.collectAsState()
    val screenZoomed by hub.screenZoomed.collectAsState()
    val screenError by hub.screenError.collectAsState()

    var showIntro by remember { mutableStateOf(playColdIntroInitially) }
    var showSettings by remember { mutableStateOf(false) }
    var showAllAppsSheet by remember { mutableStateOf(false) }
    var isRecordingVoice by remember { mutableStateOf(false) }
    var activeVoiceAppId by remember { mutableStateOf<String?>(null) }

    val config = LocalConfiguration.current
    val isLandscape = config.orientation == Configuration.ORIENTATION_LANDSCAPE
    val isWideLayout = isLandscape || config.screenWidthDp >= 640

    // Trigger instant connection health check every time user switches back to this Activity
    DisposableEffect(lifecycleOwner) {
        val observer = LifecycleEventObserver { _, event ->
            when (event) {
                Lifecycle.Event.ON_RESUME -> hub.onResumeFastCheck()
                Lifecycle.Event.ON_STOP -> hub.setForeground(false)
                else -> Unit
            }
        }
        lifecycleOwner.lifecycle.addObserver(observer)
        onDispose { lifecycleOwner.lifecycle.removeObserver(observer) }
    }

    // Landscape Fullscreen Immersive Mode (hide system status bar cleanly)
    LaunchedEffect(isLandscape) {
        val window = (context as? Activity)?.window ?: return@LaunchedEffect
        val controller = WindowCompat.getInsetsController(window, window.decorView)
        controller.systemBarsBehavior = WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
        if (isLandscape) {
            controller.hide(WindowInsetsCompat.Type.statusBars())
        } else {
            controller.show(WindowInsetsCompat.Type.statusBars())
        }
    }

    // Notification permission (Android 13+)
    val notifPermLauncher = rememberLauncherForActivityResult(
        ActivityResultContracts.RequestPermission()
    ) { _ -> }

    // Audio permission (for Phone STT mode)
    val audioPermLauncher = rememberLauncherForActivityResult(
        ActivityResultContracts.RequestPermission()
    ) { granted ->
        if (!granted) hub.showToast("需要麦克风权限才能使用手机语音转文字")
    }

    val speechRecognizer = remember {
        if (SpeechRecognizer.isRecognitionAvailable(context)) {
            SpeechRecognizer.createSpeechRecognizer(context)
        } else null
    }

    DisposableEffect(speechRecognizer) {
        speechRecognizer?.setRecognitionListener(object : RecognitionListener {
            override fun onReadyForSpeech(params: Bundle?) { isRecordingVoice = true }
            override fun onBeginningOfSpeech() = Unit
            override fun onRmsChanged(rmsdB: Float) = Unit
            override fun onBufferReceived(buffer: ByteArray?) = Unit
            override fun onEndOfSpeech() { isRecordingVoice = false }
            override fun onError(error: Int) { isRecordingVoice = false }
            override fun onResults(results: Bundle?) {
                isRecordingVoice = false
                val spoken = results?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)?.firstOrNull()?.trim()
                if (!spoken.isNullOrEmpty()) {
                    hub.socketClient.sendText(
                        text = spoken,
                        appId = activeVoiceAppId,
                        submit = userPrefs.vibeSubmitWithEnter && activeVoiceAppId != null
                    )
                }
            }
            override fun onPartialResults(partialResults: Bundle?) = Unit
            override fun onEvent(eventType: Int, params: Bundle?) = Unit
        })
        onDispose {
            runCatching { speechRecognizer?.destroy() }
        }
    }

    fun toggleVoice(appId: String?) {
        activeVoiceAppId = appId
        if (userPrefs.voiceMode == "mac") {
            val preset = userPrefs.macVoicePreset.wireValue
            if (isRecordingVoice) {
                isRecordingVoice = false
                val op = if (preset == "rightOptionHold") "up" else "tap"
                hub.socketClient.sendMacVoice(preset, op, appId)
            } else {
                isRecordingVoice = true
                val op = if (preset == "rightOptionHold") "down" else "tap"
                hub.socketClient.sendMacVoice(preset, op, appId)
            }
        } else {
            val granted = ContextCompat.checkSelfPermission(
                context,
                Manifest.permission.RECORD_AUDIO
            ) == PackageManager.PERMISSION_GRANTED
            if (!granted) {
                audioPermLauncher.launch(Manifest.permission.RECORD_AUDIO)
                return
            }
            if (isRecordingVoice) {
                isRecordingVoice = false
                runCatching { speechRecognizer?.stopListening() }
            } else if (speechRecognizer != null) {
                val intent = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
                    putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
                    putExtra(RecognizerIntent.EXTRA_LANGUAGE, Locale.CHINA.toLanguageTag())
                    putExtra(RecognizerIntent.EXTRA_PARTIAL_RESULTS, false)
                }
                isRecordingVoice = true
                runCatching { speechRecognizer.startListening(intent) }.onFailure { isRecordingVoice = false }
            } else {
                hub.showToast("当前系统未安装语音识别服务，可在设置中切换为 Mac 电脑语音")
            }
        }
    }

    LaunchedEffect(credentials.isPaired, userPrefs.backgroundKeepAlive) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            ContextCompat.checkSelfPermission(context, Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
        ) {
            notifPermLauncher.launch(Manifest.permission.POST_NOTIFICATIONS)
        }
        if (credentials.isPaired && userPrefs.backgroundKeepAlive) {
            RemoteConnectionService.start(context)
        } else {
            hub.startDiscoveryAndAutoConnect()
            if (!userPrefs.backgroundKeepAlive) {
                RemoteConnectionService.stop(context)
            }
        }
    }

    LaunchedEffect(userPrefs.lastTab) {
        if (userPrefs.lastTab != MainTab.SCREEN && screenStreaming) {
            hub.stopScreenStream()
        }
        if (userPrefs.lastTab == MainTab.CONTROL && hub.socketClient.isAuthenticated) {
            hub.socketClient.requestApps(all = false)
            hub.socketClient.requestSystemState()
        }
    }

    Box(
        modifier = Modifier
            .fillMaxSize()
            .background(ObsidianTokens.BgCanvas)
            .background(ObsidianTokens.CanvasAmbientBrush)
            .then(if (isLandscape) Modifier else Modifier.statusBarsPadding())
            .navigationBarsPadding()
    ) {
        if (!credentials.isPaired) {
            PairingScreen(
                discoveredMacs = discoveredMacs,
                connectionState = connectionState,
                onQrScanned = { hub.pairWithQr(it) },
                onManualPair = { host, port, code, macId -> hub.pairManually(host, port, code, macId) },
                onRefreshDiscovery = { hub.discovery.restartDiscovery() }
            )
        } else {
            val contentArea: @Composable (Modifier) -> Unit = { mod ->
                AnimatedContent(
                    targetState = userPrefs.lastTab,
                    transitionSpec = {
                        val forward = tabOrderIndex(targetState) >= tabOrderIndex(initialState)
                        val slideSpring = spring<androidx.compose.ui.unit.IntOffset>(
                            dampingRatio = 0.84f,
                            stiffness = Spring.StiffnessMediumLow
                        )
                        (slideInHorizontally(slideSpring) { fullW -> if (forward) fullW / 5 else -fullW / 5 } +
                            fadeIn(tween(220)) +
                            scaleIn(initialScale = 0.96f, animationSpec = tween(220))) togetherWith
                            (slideOutHorizontally(tween(180)) { fullW -> if (forward) -fullW / 6 else fullW / 6 } +
                                fadeOut(tween(160)))
                    },
                    label = "tabTransition",
                    modifier = mod
                ) { tab ->
                    when (tab) {
                        MainTab.TOUCHPAD -> TouchpadScreen(
                            isLandscape = isWideLayout,
                            connectionState = connectionState,
                            runningApps = runningApps,
                            activeAINotice = activeAINotice,
                            userPrefs = userPrefs,
                            isRecordingVoice = isRecordingVoice,
                            onActivateApp = { hub.socketClient.activateApp(it) },
                            onOpenAllApps = {
                                hub.socketClient.requestApps(all = true)
                                showAllAppsSheet = true
                            },
                            onMoveDelta = { dx, dy -> hub.socketClient.sendPointerDelta(dx, dy) },
                            onScrollDelta = { dx, dy -> hub.socketClient.sendScrollDelta(dx, dy) },
                            onScrollPhase = { hub.socketClient.sendScrollPhase(it) },
                            onButton = { b, op, c -> hub.socketClient.sendButton(b, op, c) },
                            onShortcut = { hub.socketClient.sendShortcut(it) },
                            onSendText = { text, appId, submit -> hub.socketClient.sendText(text, appId, submit) },
                            onSyncEdit = { del, ins -> hub.socketClient.sendSyncEdit(del, ins) },
                            onAIApprove = { hub.sendAIApprove(it) },
                            onToggleVoice = { toggleVoice(it) },
                            onHapticTick = { hub.haptics.tick(userPrefs.hapticEnabled) },
                            onHapticClick = { hub.haptics.click(userPrefs.hapticEnabled) }
                        )

                        MainTab.CONTROL -> ControlCenterScreen(
                            isLandscape = isWideLayout,
                            runningApps = runningApps,
                            systemState = systemState,
                            onRefreshApps = {
                                hub.socketClient.requestApps(all = false)
                                hub.socketClient.requestSystemState()
                            },
                            onOpenAllApps = {
                                hub.socketClient.requestApps(all = true)
                                showAllAppsSheet = true
                            },
                            onActivateApp = { hub.socketClient.activateApp(it) },
                            onShortcut = { hub.socketClient.sendShortcut(it) },
                            onSetVolume = { hub.socketClient.setLevel("volume", it.toDouble()) },
                            onToggleMute = { hub.socketClient.sendShortcut("mute") },
                            onSetBrightness = { hub.socketClient.setLevel("brightness", it.toDouble()) },
                            onHapticTick = { hub.haptics.tick(userPrefs.hapticEnabled) },
                            onHapticClick = { hub.haptics.click(userPrefs.hapticEnabled) }
                        )

                        MainTab.SCREEN -> ScreenMirrorScreen(
                            isLandscape = isWideLayout,
                            bitmap = screenBitmap,
                            streaming = screenStreaming,
                            zoomed = screenZoomed,
                            errorMessage = screenError,
                            userPrefs = userPrefs,
                            onStartStream = { hub.startScreenStream() },
                            onStopStream = { hub.stopScreenStream() },
                            onToggleZoom = { hub.toggleScreenZoom() },
                            onMoveDelta = { dx, dy -> hub.socketClient.sendPointerDelta(dx, dy) },
                            onScrollDelta = { dx, dy -> hub.socketClient.sendScrollDelta(dx, dy) },
                            onScrollPhase = { hub.socketClient.sendScrollPhase(it) },
                            onButton = { b, op, c -> hub.socketClient.sendButton(b, op, c) },
                            onShortcut = { hub.socketClient.sendShortcut(it) },
                            onOpenInput = {
                                hub.updateUserPrefs { it.copy(lastTab = MainTab.TOUCHPAD) }
                            },
                            onHapticTick = { hub.haptics.tick(userPrefs.hapticEnabled) },
                            onHapticClick = { hub.haptics.click(userPrefs.hapticEnabled) }
                        )
                    }
                }
            }

            if (isWideLayout) {
                Row(
                    modifier = Modifier
                        .fillMaxSize()
                        .padding(horizontal = 12.dp, vertical = 10.dp),
                    horizontalArrangement = Arrangement.spacedBy(12.dp)
                ) {
                    if (!userPrefs.leftHanded) {
                        SideRailDock(
                            selectedTab = userPrefs.lastTab,
                            onSelectTab = { tab ->
                                hub.haptics.tick(userPrefs.hapticEnabled)
                                hub.updateUserPrefs { it.copy(lastTab = tab) }
                            },
                            onOpenSettings = { showSettings = true }
                        )
                    }
                    contentArea(Modifier.weight(1f))
                    if (userPrefs.leftHanded) {
                        SideRailDock(
                            selectedTab = userPrefs.lastTab,
                            onSelectTab = { tab ->
                                hub.haptics.tick(userPrefs.hapticEnabled)
                                hub.updateUserPrefs { it.copy(lastTab = tab) }
                            },
                            onOpenSettings = { showSettings = true }
                        )
                    }
                }
            } else {
                Column(
                    modifier = Modifier
                        .fillMaxSize()
                        .padding(horizontal = 14.dp, vertical = 10.dp),
                    verticalArrangement = Arrangement.spacedBy(12.dp)
                ) {
                    contentArea(Modifier.weight(1f))
                    FloatingBottomDock(
                        selectedTab = userPrefs.lastTab,
                        leftHanded = userPrefs.leftHanded,
                        onSelectTab = { tab ->
                            hub.haptics.tick(userPrefs.hapticEnabled)
                            hub.updateUserPrefs { it.copy(lastTab = tab) }
                        },
                        onOpenSettings = {
                            hub.haptics.tick(userPrefs.hapticEnabled)
                            showSettings = true
                        }
                    )
                }
            }
        }

        // Foreground fallback inline island ONLY when global floating overlay permission is not granted
        if (!hub.globalIslandOverlay.canShowOverlay()) {
            InlineNoticeIsland(
                notice = activeAINotice,
                onConfirm = { n -> hub.sendAINoticeAction("confirm", n.id, n.appName) },
                onFocus = { n -> hub.sendAINoticeAction("focus", n.id, n.appName) },
                onReply = { n, text -> hub.sendQuickReply(text, n.appName) },
                onDismiss = { n -> hub.sendAINoticeAction("dismiss", n.id, n.appName) },
                modifier = Modifier
                    .align(Alignment.TopCenter)
                    .padding(horizontal = 14.dp, vertical = 10.dp)
            )
        }

        // Minimal obsidian toast pill
        AnimatedVisibility(
            visible = toastMessage != null,
            enter = fadeIn(),
            exit = fadeOut(),
            modifier = Modifier
                .align(Alignment.BottomCenter)
                .padding(bottom = 84.dp)
        ) {
            toastMessage?.let { msg ->
                Box(
                    modifier = Modifier
                        .clip(RoundedCornerShape(99.dp))
                        .background(Color(0xE8141519))
                        .padding(horizontal = 16.dp, vertical = 8.dp)
                ) {
                    Text(text = msg, color = ObsidianTokens.InkPrimary, fontSize = 12.sp)
                }
            }
        }

        // 80%-height Settings bottom sheet drawer
        if (showSettings) {
            SettingsSheet(
                isWideLayout = isWideLayout,
                credentials = credentials,
                connectionState = connectionState,
                userPrefs = userPrefs,
                onUpdatePrefs = { hub.updateUserPrefs(transform = it) },
                onReconnect = { hub.triggerAutoReconnect(immediate = true) },
                onForgetPairing = { hub.forgetPairingAndDisconnect() },
                onDismiss = { showSettings = false }
            )
        }

        // All Apps Modal Sheet
        if (showAllAppsSheet) {
            ModalBottomSheet(
                onDismissRequest = { showAllAppsSheet = false },
                containerColor = ObsidianTokens.SurfaceTop,
                contentColor = ObsidianTokens.InkPrimary
            ) {
                AllAppsGridSheet(
                    apps = if (allApps.isNotEmpty()) allApps else runningApps,
                    onSelect = { app ->
                        hub.haptics.tick(userPrefs.hapticEnabled)
                        hub.socketClient.activateApp(app.id)
                        showAllAppsSheet = false
                    }
                )
            }
        }

        // Cold-start ~2.2s frameless binary ripple intro overlay
        if (showIntro && userPrefs.introAnimEnabled) {
            BinaryIntroOverlay(
                onFinished = {
                    showIntro = false
                    onColdIntroFinished()
                }
            )
        }
    }
}

@Composable
private fun AllAppsGridSheet(
    apps: List<RemoteAppInfo>,
    onSelect: (RemoteAppInfo) -> Unit
) {
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .padding(horizontal = 16.dp, vertical = 8.dp)
    ) {
        Text(
            text = "全部 Mac 应用",
            color = ObsidianTokens.InkPrimary,
            fontSize = 16.sp,
            fontWeight = FontWeight.SemiBold
        )
        Spacer(modifier = Modifier.height(12.dp))
        LazyVerticalGrid(
            columns = GridCells.Fixed(4),
            horizontalArrangement = Arrangement.spacedBy(8.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp),
            modifier = Modifier
                .fillMaxWidth()
                .height(380.dp)
        ) {
            items(apps, key = { it.id }) { app ->
                Column(
                    modifier = Modifier
                        .obsidianSurface(shape = RoundedCornerShape(16.dp), active = app.active)
                        .clickable { onSelect(app) }
                        .padding(horizontal = 6.dp, vertical = 10.dp),
                    horizontalAlignment = Alignment.CenterHorizontally
                ) {
                    AppIconThumb(name = app.name, iconBase64 = app.icon, size = 34.dp)
                    Spacer(modifier = Modifier.height(6.dp))
                    Text(
                        text = app.name,
                        color = ObsidianTokens.InkMid,
                        fontSize = 11.sp,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis
                    )
                }
            }
        }
        Spacer(modifier = Modifier.height(16.dp))
    }
}
