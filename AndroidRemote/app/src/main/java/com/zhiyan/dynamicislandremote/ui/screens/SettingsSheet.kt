package com.zhiyan.dynamicislandremote.ui.screens

import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.PowerManager
import android.provider.Settings
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutVertically
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectVerticalDragGestures
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Slider
import androidx.compose.material3.SliderDefaults
import androidx.compose.material3.Switch
import androidx.compose.material3.SwitchDefaults
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalLifecycleOwner
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import com.zhiyan.dynamicislandremote.data.ConnectionState
import com.zhiyan.dynamicislandremote.data.MacVoicePreset
import com.zhiyan.dynamicislandremote.data.PairingCredentials
import com.zhiyan.dynamicislandremote.data.UserPrefs
import com.zhiyan.dynamicislandremote.ui.theme.ObsidianTokens
import com.zhiyan.dynamicislandremote.ui.theme.obsidianSurface
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import java.util.Locale
import kotlin.math.roundToInt

/**
 * 80%-height bottom drawer Settings Sheet with 20% dimmed scrim (tap scrim or drag handle to dismiss),
 * 28dp top super-rounded corners, centered drag handle, spring slide-up/down animation,
 * and Overlay / Battery Keep-Alive permission self-check.
 */
@Composable
fun SettingsSheet(
    isWideLayout: Boolean,
    credentials: PairingCredentials,
    connectionState: ConnectionState,
    userPrefs: UserPrefs,
    onUpdatePrefs: ((UserPrefs) -> UserPrefs) -> Unit,
    onReconnect: () -> Unit,
    onForgetPairing: () -> Unit,
    onDismiss: () -> Unit
) {
    val scope = rememberCoroutineScope()
    var visible by remember { mutableStateOf(false) }
    var dragOffsetY by remember { mutableFloatStateOf(0f) }

    LaunchedEffect(Unit) { visible = true }

    fun dismissWithAnimation() {
        scope.launch {
            visible = false
            delay(220L)
            onDismiss()
        }
    }

    Box(modifier = Modifier.fillMaxSize()) {
        // Top 20%+ dimmed scrim backdrop
        AnimatedVisibility(
            visible = visible,
            enter = fadeIn(tween(220)),
            exit = fadeOut(tween(200)),
            modifier = Modifier.fillMaxSize()
        ) {
            Box(
                modifier = Modifier
                    .fillMaxSize()
                    .background(Color(0xA6000000))
                    .clickable(
                        interactionSource = remember { MutableInteractionSource() },
                        indication = null,
                        onClick = { dismissWithAnimation() }
                    )
            )
        }

        // 80% height bottom sheet drawer (86% width centered on landscape)
        AnimatedVisibility(
            visible = visible,
            enter = slideInVertically(
                animationSpec = spring(
                    dampingRatio = 0.82f,
                    stiffness = Spring.StiffnessMediumLow
                ),
                initialOffsetY = { it }
            ),
            exit = slideOutVertically(
                animationSpec = tween(200),
                targetOffsetY = { it }
            ),
            modifier = Modifier
                .align(Alignment.BottomCenter)
                .fillMaxWidth(if (isWideLayout) 0.72f else 1f)
                .fillMaxHeight(if (isWideLayout) 0.86f else 0.80f)
                .offset { IntOffset(0, dragOffsetY.roundToInt().coerceAtLeast(0)) }
        ) {
            val drawerShape = RoundedCornerShape(topStart = 28.dp, topEnd = 28.dp)
            Column(
                modifier = Modifier
                    .fillMaxSize()
                    .clip(drawerShape)
                    .background(ObsidianTokens.SurfaceTop)
                    .border(0.75.dp, ObsidianTokens.RimBrush, drawerShape)
                    .navigationBarsPadding()
            ) {
                // Drag handle + header (swipe down to dismiss)
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .pointerInput(Unit) {
                            detectVerticalDragGestures(
                                onDragEnd = {
                                    if (dragOffsetY > 140f) {
                                        dismissWithAnimation()
                                    } else {
                                        dragOffsetY = 0f
                                    }
                                },
                                onDragCancel = { dragOffsetY = 0f },
                                onVerticalDrag = { _, dragAmount ->
                                    dragOffsetY = (dragOffsetY + dragAmount).coerceAtLeast(0f)
                                }
                            )
                        }
                        .padding(top = 10.dp, bottom = 10.dp, start = 20.dp, end = 20.dp),
                    horizontalAlignment = Alignment.CenterHorizontally
                ) {
                    Box(
                        modifier = Modifier
                            .width(40.dp)
                            .height(4.5.dp)
                            .clip(CircleShape)
                            .background(Color(0x4DFFFFFF))
                    )
                    Spacer(modifier = Modifier.height(12.dp))
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.SpaceBetween
                    ) {
                        Text(
                            text = "遥控设置",
                            color = ObsidianTokens.InkPrimary,
                            fontSize = 18.sp,
                            fontWeight = FontWeight.SemiBold
                        )
                        Text(
                            text = "完成",
                            color = ObsidianTokens.InkMid,
                            fontSize = 14.sp,
                            fontWeight = FontWeight.Medium,
                            modifier = Modifier.clickable { dismissWithAnimation() }
                        )
                    }
                }

                SettingsSheetBody(
                    credentials = credentials,
                    connectionState = connectionState,
                    userPrefs = userPrefs,
                    onUpdatePrefs = onUpdatePrefs,
                    onReconnect = onReconnect,
                    onForgetPairing = {
                        onForgetPairing()
                        dismissWithAnimation()
                    },
                    modifier = Modifier
                        .weight(1f)
                        .padding(horizontal = 18.dp)
                )
            }
        }
    }
}

@Composable
private fun SettingsSheetBody(
    credentials: PairingCredentials,
    connectionState: ConnectionState,
    userPrefs: UserPrefs,
    onUpdatePrefs: ((UserPrefs) -> UserPrefs) -> Unit,
    onReconnect: () -> Unit,
    onForgetPairing: () -> Unit,
    modifier: Modifier = Modifier
) {
    val context = LocalContext.current
    val lifecycleOwner = LocalLifecycleOwner.current
    var visible by remember { mutableStateOf(false) }
    var overlayGranted by remember {
        mutableStateOf(Build.VERSION.SDK_INT < Build.VERSION_CODES.M || Settings.canDrawOverlays(context))
    }
    var batteryUnrestricted by remember {
        val pm = context.getSystemService(PowerManager::class.java)
        mutableStateOf(pm?.isIgnoringBatteryOptimizations(context.packageName) == true)
    }

    LaunchedEffect(Unit) { visible = true }

    // Refresh permission states immediately when user returns from system Settings
    DisposableEffect(lifecycleOwner) {
        val observer = LifecycleEventObserver { _, event ->
            if (event == Lifecycle.Event.ON_RESUME) {
                overlayGranted = Build.VERSION.SDK_INT < Build.VERSION_CODES.M || Settings.canDrawOverlays(context)
                val pm = context.getSystemService(PowerManager::class.java)
                batteryUnrestricted = pm?.isIgnoringBatteryOptimizations(context.packageName) == true
            }
        }
        lifecycleOwner.lifecycle.addObserver(observer)
        onDispose { lifecycleOwner.lifecycle.removeObserver(observer) }
    }

    Column(
        modifier = modifier
            .fillMaxWidth()
            .verticalScroll(rememberScrollState()),
        verticalArrangement = Arrangement.spacedBy(14.dp)
    ) {
        // ---- Section 1: Connection, Global Dynamic Island Overlay & Keep-Alive ----
        StaggeredBlock(visible = visible, delayMs = 20) {
            SettingsSectionCard(title = "连接与全局灵动岛") {
                val statusLabel = when (connectionState) {
                    is ConnectionState.Authenticated -> "已连接 · ${connectionState.hostName} (${connectionState.ipAddress})"
                    is ConnectionState.Connecting -> "正在连接 ${connectionState.hostLabel}…"
                    is ConnectionState.Reconnecting -> "自动重连中…"
                    is ConnectionState.Discovering -> "正在局域网寻找 Mac…"
                    is ConnectionState.Error -> connectionState.message
                    ConnectionState.Disconnected -> "未连接"
                }
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Box(
                        modifier = Modifier
                            .size(8.dp)
                            .clip(CircleShape)
                            .background(
                                if (connectionState is ConnectionState.Authenticated) ObsidianTokens.SemanticOk
                                else ObsidianTokens.SemanticWarn
                            )
                    )
                    Spacer(modifier = Modifier.width(8.dp))
                    Text(
                        text = statusLabel,
                        color = ObsidianTokens.InkMid,
                        fontSize = 12.sp,
                        modifier = Modifier.weight(1f)
                    )
                }

                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.spacedBy(8.dp)
                ) {
                    SmallActionPill("立即重连", Modifier.weight(1f)) { onReconnect() }
                    SmallActionPill(
                        text = "清除配对",
                        modifier = Modifier.weight(1f),
                        textColor = ObsidianTokens.SemanticStop
                    ) { onForgetPairing() }
                }

                // Global Floating Dynamic Island Overlay Permission Card
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .clip(RoundedCornerShape(16.dp))
                        .background(Color(0xFF0A0B0E))
                        .border(0.5.dp, ObsidianTokens.RimStroke, RoundedCornerShape(16.dp))
                        .padding(12.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.SpaceBetween
                ) {
                    Column(modifier = Modifier.weight(1f).padding(end = 10.dp)) {
                        Text(
                            text = "全局灵动岛悬浮窗权限",
                            color = ObsidianTokens.InkPrimary,
                            fontSize = 12.5.sp,
                            fontWeight = FontWeight.SemiBold
                        )
                        Spacer(modifier = Modifier.height(2.dp))
                        Text(
                            text = if (overlayGranted) {
                                "✓ 已授权 · 在任意 App 顶部弹出纯黑灵动岛并一键同意"
                            } else {
                                "未开启 · 开启后无需切回 App 即可在顶部胶囊直接点「同意」"
                            },
                            color = if (overlayGranted) ObsidianTokens.SemanticOk else ObsidianTokens.SemanticWarn,
                            fontSize = 11.sp
                        )
                    }
                    SmallActionPill(
                        text = if (overlayGranted) "已开启" else "去开启",
                        textColor = if (overlayGranted) ObsidianTokens.SemanticOk else ObsidianTokens.InkPrimary
                    ) {
                        runCatching {
                            val intent = Intent(
                                Settings.ACTION_MANAGE_OVERLAY_PERMISSION,
                                Uri.parse("package:${context.packageName}")
                            )
                            context.startActivity(intent)
                        }
                    }
                }

                SettingsToggleRow(
                    title = "后台常驻连接",
                    subtitle = "保持极轻量心跳，切到微信/锁屏也能秒收 Mac AI 通知",
                    checked = userPrefs.backgroundKeepAlive,
                    onCheckedChange = { checked -> onUpdatePrefs { it.copy(backgroundKeepAlive = checked) } }
                )
                SettingsToggleRow(
                    title = "接收 AI 授权与询问通知",
                    subtitle = "支持在顶部灵动岛直接点「同意」或快捷回复",
                    checked = userPrefs.aiNotifyEnabled,
                    onCheckedChange = { checked -> onUpdatePrefs { it.copy(aiNotifyEnabled = checked) } }
                )
                SettingsToggleRow(
                    title = "AI 通知差异化震动",
                    subtitle = "授权双脉冲 · 询问三连轻叩 · 完成轻柔单点",
                    checked = userPrefs.aiNotifyVibrate,
                    onCheckedChange = { checked -> onUpdatePrefs { it.copy(aiNotifyVibrate = checked) } }
                )

                // Xiaomi HyperOS / MIUI Keep-Alive Self-Check Card
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .clip(RoundedCornerShape(16.dp))
                        .background(Color(0xFF0A0B0E))
                        .padding(12.dp),
                    verticalArrangement = Arrangement.spacedBy(8.dp)
                ) {
                    Text(
                        text = "后台通知保活自检（小米 HyperOS / 国产系统）",
                        color = ObsidianTokens.InkPrimary,
                        fontSize = 12.sp,
                        fontWeight = FontWeight.SemiBold
                    )
                    Text(
                        text = if (batteryUnrestricted) "✓ 电池策略已设为无限制；建议同时开启「自启动」与最近任务加锁。"
                        else "• 建议将电池优化设为「无限制」，并开启悬浮通知与锁屏通知。",
                        color = if (batteryUnrestricted) ObsidianTokens.SemanticOk else ObsidianTokens.InkDim,
                        fontSize = 11.sp
                    )
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        SmallActionPill("电池无限制", Modifier.weight(1f)) {
                            runCatching {
                                val intent = Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS).apply {
                                    data = Uri.parse("package:${context.packageName}")
                                }
                                context.startActivity(intent)
                            }
                        }
                        SmallActionPill("通知权限", Modifier.weight(1f)) {
                            runCatching {
                                val intent = Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).apply {
                                    putExtra(Settings.EXTRA_APP_PACKAGE, context.packageName)
                                }
                                context.startActivity(intent)
                            }
                        }
                    }
                }
            }
        }

        // ---- Section 2: Input & Voice ----
        StaggeredBlock(visible = visible, delayMs = 60) {
            SettingsSectionCard(title = "输入与语音") {
                SegmentedSettingRow(
                    label = "语音识别方式",
                    options = listOf("mac" to "Mac 电脑语音", "phone" to "手机转文字"),
                    selected = userPrefs.voiceMode,
                    onSelect = { v -> onUpdatePrefs { it.copy(voiceMode = v) } }
                )

                if (userPrefs.voiceMode == "mac") {
                    Text(
                        text = "Mac 语音触发快捷键",
                        color = ObsidianTokens.InkMid,
                        fontSize = 12.sp
                    )
                    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                        listOf(
                            MacVoicePreset.FN_SPACE,
                            MacVoicePreset.RIGHT_OPTION_HOLD,
                            MacVoicePreset.FN_DOUBLE,
                            MacVoicePreset.OPTION_SPACE
                        ).chunked(2).forEach { pair ->
                            Row(
                                modifier = Modifier.fillMaxWidth(),
                                horizontalArrangement = Arrangement.spacedBy(6.dp)
                            ) {
                                pair.forEach { preset ->
                                    val active = userPrefs.macVoicePreset == preset
                                    Box(
                                        modifier = Modifier
                                            .weight(1f)
                                            .height(34.dp)
                                            .obsidianSurface(shape = RoundedCornerShape(11.dp), active = active)
                                            .clickable {
                                                onUpdatePrefs { it.copy(macVoicePreset = preset) }
                                            },
                                        contentAlignment = Alignment.Center
                                    ) {
                                        Text(
                                            text = preset.label,
                                            color = if (active) ObsidianTokens.InkPrimary else ObsidianTokens.InkDim,
                                            fontSize = 11.sp,
                                            maxLines = 1
                                        )
                                    }
                                }
                            }
                        }
                    }
                }

                SettingsToggleRow(
                    title = "键盘打字实时同步",
                    subtitle = "边打字边增量同步到 Mac 光标处",
                    checked = userPrefs.liveSyncTyping,
                    onCheckedChange = { v -> onUpdatePrefs { it.copy(liveSyncTyping = v) } }
                )
                SettingsToggleRow(
                    title = "发送后自动补回车",
                    subtitle = "发送给 AI 对话时自动提交",
                    checked = userPrefs.vibeSubmitWithEnter,
                    onCheckedChange = { v -> onUpdatePrefs { it.copy(vibeSubmitWithEnter = v) } }
                )
                SettingsToggleRow(
                    title = "显示常用短句入口",
                    subtitle = "默认关闭；开启后在触控页右上角显示快捷短句图标",
                    checked = userPrefs.showVibePhrases,
                    onCheckedChange = { v -> onUpdatePrefs { it.copy(showVibePhrases = v) } }
                )
            }
        }

        // ---- Section 3: Touchpad & Haptics ----
        StaggeredBlock(visible = visible, delayMs = 100) {
            SettingsSectionCard(title = "触控与手感") {
                SliderSettingRow(
                    label = "指针速度",
                    value = userPrefs.pointerSpeed.toFloat(),
                    range = 0.6f..8.0f,
                    valueText = String.format(Locale.US, "%.1fx", userPrefs.pointerSpeed),
                    onChange = { v -> onUpdatePrefs { it.copy(pointerSpeed = v.toDouble()) } }
                )
                SliderSettingRow(
                    label = "滚动速度",
                    value = userPrefs.scrollSpeed.toFloat(),
                    range = 0.5f..4.0f,
                    valueText = String.format(Locale.US, "%.1fx", userPrefs.scrollSpeed),
                    onChange = { v -> onUpdatePrefs { it.copy(scrollSpeed = v.toDouble()) } }
                )
                SettingsToggleRow(
                    title = "仿妙控板非线性加速",
                    subtitle = "慢移精准、快滑轻松跨多屏",
                    checked = userPrefs.pointerAccel,
                    onCheckedChange = { v -> onUpdatePrefs { it.copy(pointerAccel = v) } }
                )
                SettingsToggleRow(
                    title = "自然滚动方向",
                    subtitle = "双指滑动方向与内容跟随一致",
                    checked = userPrefs.naturalScroll,
                    onCheckedChange = { v -> onUpdatePrefs { it.copy(naturalScroll = v) } }
                )
                SettingsToggleRow(
                    title = "线性马达微触感",
                    subtitle = "点击、拖拽、切桌面及滑块 10% 刻度反馈",
                    checked = userPrefs.hapticEnabled,
                    onCheckedChange = { v -> onUpdatePrefs { it.copy(hapticEnabled = v) } }
                )
                SettingsToggleRow(
                    title = "左手模式",
                    subtitle = "翻转底部设置按钮与横屏侧栏位置",
                    checked = userPrefs.leftHanded,
                    onCheckedChange = { v -> onUpdatePrefs { it.copy(leftHanded = v) } }
                )
                SettingsToggleRow(
                    title = "冷启动二进制涟漪开场",
                    subtitle = "打开 App 时播放约 2.2 秒微光入场动画",
                    checked = userPrefs.introAnimEnabled,
                    onCheckedChange = { v -> onUpdatePrefs { it.copy(introAnimEnabled = v) } }
                )
            }
        }

        Spacer(modifier = Modifier.height(24.dp))
    }
}

@Composable
private fun StaggeredBlock(
    visible: Boolean,
    delayMs: Int,
    content: @Composable () -> Unit
) {
    AnimatedVisibility(
        visible = visible,
        enter = fadeIn(tween(240, delayMillis = delayMs)) +
            slideInVertically(tween(280, delayMillis = delayMs)) { it / 6 }
    ) {
        content()
    }
}

@Composable
private fun SettingsSectionCard(
    title: String,
    content: @Composable () -> Unit
) {
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .obsidianSurface(shape = RoundedCornerShape(22.dp))
            .padding(14.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp)
    ) {
        Text(
            text = title,
            color = ObsidianTokens.InkPrimary,
            fontSize = 13.sp,
            fontWeight = FontWeight.SemiBold
        )
        content()
    }
}

@Composable
private fun SettingsToggleRow(
    title: String,
    subtitle: String,
    checked: Boolean,
    onCheckedChange: (Boolean) -> Unit
) {
    Row(
        modifier = Modifier.fillMaxWidth(),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.SpaceBetween
    ) {
        Column(modifier = Modifier.weight(1f).padding(end = 12.dp)) {
            Text(text = title, color = ObsidianTokens.InkPrimary, fontSize = 13.sp, fontWeight = FontWeight.Medium)
            Text(text = subtitle, color = ObsidianTokens.InkDim, fontSize = 11.sp)
        }
        Switch(
            checked = checked,
            onCheckedChange = onCheckedChange,
            colors = SwitchDefaults.colors(
                checkedThumbColor = ObsidianTokens.InkPrimary,
                checkedTrackColor = Color(0x40FFFFFF),
                uncheckedThumbColor = ObsidianTokens.InkDim,
                uncheckedTrackColor = Color(0xFF1A1B20),
                uncheckedBorderColor = ObsidianTokens.RimStroke
            )
        )
    }
}

@Composable
private fun SegmentedSettingRow(
    label: String,
    options: List<Pair<String, String>>,
    selected: String,
    onSelect: (String) -> Unit
) {
    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
        Text(text = label, color = ObsidianTokens.InkMid, fontSize = 12.sp)
        Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.spacedBy(8.dp)
        ) {
            options.forEach { (key, title) ->
                val active = key == selected
                Box(
                    modifier = Modifier
                        .weight(1f)
                        .height(36.dp)
                        .obsidianSurface(shape = RoundedCornerShape(12.dp), active = active)
                        .clickable { onSelect(key) },
                    contentAlignment = Alignment.Center
                ) {
                    Text(
                        text = title,
                        color = if (active) ObsidianTokens.InkPrimary else ObsidianTokens.InkDim,
                        fontSize = 12.sp,
                        fontWeight = if (active) FontWeight.SemiBold else FontWeight.Normal
                    )
                }
            }
        }
    }
}

@Composable
private fun SliderSettingRow(
    label: String,
    value: Float,
    range: ClosedFloatingPointRange<Float>,
    valueText: String,
    onChange: (Float) -> Unit
) {
    Column {
        Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.SpaceBetween
        ) {
            Text(text = label, color = ObsidianTokens.InkPrimary, fontSize = 13.sp)
            Text(
                text = valueText,
                color = ObsidianTokens.InkMid,
                fontSize = 12.sp,
                fontFamily = FontFamily.Monospace
            )
        }
        Slider(
            value = value.coerceIn(range.start, range.endInclusive),
            onValueChange = onChange,
            valueRange = range,
            colors = SliderDefaults.colors(
                thumbColor = ObsidianTokens.InkPrimary,
                activeTrackColor = Color(0x66FFFFFF),
                inactiveTrackColor = Color(0x1CFFFFFF)
            )
        )
    }
}

@Composable
private fun SmallActionPill(
    text: String,
    modifier: Modifier = Modifier,
    textColor: Color = ObsidianTokens.InkPrimary,
    onClick: () -> Unit
) {
    Box(
        modifier = modifier
            .height(36.dp)
            .obsidianSurface(shape = RoundedCornerShape(12.dp))
            .clickable(onClick = onClick)
            .padding(horizontal = 12.dp),
        contentAlignment = Alignment.Center
    ) {
        Text(text = text, color = textColor, fontSize = 12.sp, fontWeight = FontWeight.Medium)
    }
}
