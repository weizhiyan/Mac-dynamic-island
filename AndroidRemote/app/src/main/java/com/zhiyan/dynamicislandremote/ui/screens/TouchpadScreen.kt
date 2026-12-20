package com.zhiyan.dynamicislandremote.ui.screens

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.spring
import androidx.compose.animation.expandHorizontally
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.shrinkHorizontally
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.Send
import androidx.compose.material.icons.rounded.Apps
import androidx.compose.material.icons.rounded.ChatBubbleOutline
import androidx.compose.material.icons.rounded.Check
import androidx.compose.material.icons.rounded.Keyboard
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.zhiyan.dynamicislandremote.data.AINoticeMessage
import com.zhiyan.dynamicislandremote.data.ConnectionState
import com.zhiyan.dynamicislandremote.data.RemoteAppInfo
import com.zhiyan.dynamicislandremote.data.UserPrefs
import com.zhiyan.dynamicislandremote.ui.components.AppIconThumb
import com.zhiyan.dynamicislandremote.ui.components.AuroraVoiceBar
import com.zhiyan.dynamicislandremote.ui.components.DotMatrixTouchpad
import com.zhiyan.dynamicislandremote.ui.theme.ObsidianTokens
import com.zhiyan.dynamicislandremote.ui.theme.obsidianSurface

private val AI_APP_KEYWORDS = listOf(
    "antigravity", "chatgpt", "claude", "codex", "cursor",
    "deepseek", "trae", "windsurf", "gemini", "zed", "copilot"
)

private fun isAIApp(app: RemoteAppInfo?): Boolean {
    if (app == null) return false
    return AI_APP_KEYWORDS.any { kw ->
        app.name.contains(kw, ignoreCase = true) || app.id.contains(kw, ignoreCase = true)
    }
}

/**
 * Unified Tab 1 — Touchpad Screen (Vibe Coding seamlessly merged in):
 * - Portrait: Top running-apps rail (+ discreet Quick Phrases icon ONLY if enabled in Settings),
 *   maximized dot-matrix touchpad with top-right floating micro-pills (左键 / 右键 / 拖拽),
 *   and simplified bottom bar: contextual elastic 「同意」 (AI context only) + hero AuroraVoiceBar + keyboard icon.
 * - Landscape: Center wide touchpad (no status pill) + Right merged panel (top vertically scrollable
 *   app switcher, bottom AuroraVoiceBar + keyboard + contextual 「同意」).
 */
@Composable
fun TouchpadScreen(
    isLandscape: Boolean,
    connectionState: ConnectionState,
    runningApps: List<RemoteAppInfo>,
    activeAINotice: AINoticeMessage?,
    userPrefs: UserPrefs,
    isRecordingVoice: Boolean,
    onActivateApp: (String) -> Unit,
    onOpenAllApps: () -> Unit,
    onMoveDelta: (Float, Float) -> Unit,
    onScrollDelta: (Float, Float) -> Unit,
    onScrollPhase: (String) -> Unit,
    onButton: (String, String, Int?) -> Unit,
    onShortcut: (String) -> Unit,
    onSendText: (text: String, appId: String?, submit: Boolean) -> Unit,
    onSyncEdit: (deleteCount: Int, insert: String) -> Unit,
    onAIApprove: (appId: String?) -> Unit,
    onToggleVoice: (appId: String?) -> Unit,
    onHapticTick: () -> Unit,
    onHapticClick: () -> Unit,
    modifier: Modifier = Modifier
) {
    var dragHoldActive by remember { mutableStateOf(false) }
    var showQuickKeyboard by remember { mutableStateOf(false) }
    var showQuickPhrases by remember { mutableStateOf(false) }
    var keyboardDraft by remember { mutableStateOf("") }
    var lastSyncedText by remember { mutableStateOf("") }

    val activeApp = remember(runningApps) { runningApps.firstOrNull { it.active } }
    val aiContextActive = remember(activeApp, activeAINotice) {
        isAIApp(activeApp) || (
            activeAINotice != null && (
                activeAINotice.kind.equals("confirm", ignoreCase = true) ||
                    activeAINotice.kind.equals("question", ignoreCase = true)
            )
        )
    }
    val targetAiAppId = remember(activeApp, runningApps) {
        if (isAIApp(activeApp)) activeApp?.id
        else runningApps.firstOrNull { isAIApp(it) }?.id ?: activeApp?.id
    }

    if (isLandscape) {
        // ---- Landscape 2-column content (SideRailDock is already on the left in MainActivity) ----
        Row(
            modifier = modifier.fillMaxSize(),
            horizontalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            // Center: Wide maximized touchpad (no top connection status pill in landscape)
            DotMatrixTouchpad(
                pointerSpeed = userPrefs.pointerSpeed.toFloat(),
                scrollSpeed = userPrefs.scrollSpeed.toFloat(),
                pointerAccel = userPrefs.pointerAccel,
                naturalScroll = userPrefs.naturalScroll,
                onMoveDelta = onMoveDelta,
                onScrollDelta = onScrollDelta,
                onScrollPhase = onScrollPhase,
                onButton = onButton,
                onShortcut = onShortcut,
                onHapticTick = onHapticTick,
                onHapticClick = onHapticClick,
                modifier = Modifier
                    .weight(1f)
                    .fillMaxHeight()
            ) { _ ->
                TouchpadMicroKeysBar(
                    dragHoldActive = dragHoldActive,
                    onLeftClick = {
                        onHapticTick()
                        onButton("left", "click", 1)
                    },
                    onRightClick = {
                        onHapticClick()
                        onButton("right", "click", 1)
                    },
                    onToggleDrag = {
                        onHapticClick()
                        dragHoldActive = !dragHoldActive
                        onButton("left", if (dragHoldActive) "down" else "up", null)
                    },
                    modifier = Modifier
                        .align(Alignment.TopEnd)
                        .padding(10.dp)
                )
            }

            // Right merged panel: Top = vertically scrollable app switcher, Bottom = Voice + Keyboard + contextual Approve
            Column(
                modifier = Modifier
                    .width(216.dp)
                    .fillMaxHeight(),
                verticalArrangement = Arrangement.spacedBy(10.dp)
            ) {
                VerticalAppSwitcherPanel(
                    runningApps = runningApps,
                    onActivateApp = {
                        onHapticTick()
                        onActivateApp(it)
                    },
                    onOpenAllApps = {
                        onHapticTick()
                        onOpenAllApps()
                    },
                    modifier = Modifier
                        .fillMaxWidth()
                        .weight(1f)
                )

                // Contextual AI「同意」button (appears smoothly only in AI context)
                AnimatedVisibility(
                    visible = aiContextActive,
                    enter = fadeIn() + expandHorizontally(
                        animationSpec = spring(dampingRatio = 0.78f, stiffness = Spring.StiffnessMediumLow)
                    ),
                    exit = fadeOut() + shrinkHorizontally()
                ) {
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .height(42.dp)
                            .clip(RoundedCornerShape(15.dp))
                            .background(Color.White)
                            .clickable {
                                onHapticClick()
                                onAIApprove(targetAiAppId)
                            },
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.Center
                    ) {
                        Icon(
                            imageVector = Icons.Rounded.Check,
                            contentDescription = "同意",
                            tint = Color.Black,
                            modifier = Modifier.size(16.dp)
                        )
                        Spacer(modifier = Modifier.width(5.dp))
                        Text(
                            text = "同意",
                            color = Color.Black,
                            fontSize = 13.5.sp,
                            fontWeight = FontWeight.Bold
                        )
                    }
                }

                // Bottom row: AuroraVoiceBar + Keyboard (+ optional Quick Phrases)
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    AuroraVoiceBar(
                        isRecording = isRecordingVoice,
                        isMacVoiceMode = userPrefs.voiceMode == "mac",
                        subtitleHint = "",
                        onToggleRecording = {
                            onHapticClick()
                            onToggleVoice(if (aiContextActive) targetAiAppId else null)
                        },
                        compact = true,
                        height = 48.dp,
                        modifier = Modifier.weight(1f)
                    )
                    Box(
                        modifier = Modifier
                            .size(48.dp)
                            .obsidianSurface(shape = RoundedCornerShape(16.dp))
                            .clickable {
                                onHapticTick()
                                showQuickKeyboard = true
                            },
                        contentAlignment = Alignment.Center
                    ) {
                        Icon(
                            imageVector = Icons.Rounded.Keyboard,
                            contentDescription = "键盘输入",
                            tint = ObsidianTokens.InkPrimary,
                            modifier = Modifier.size(20.dp)
                        )
                    }
                    if (userPrefs.showVibePhrases && userPrefs.vibePhrases.isNotEmpty()) {
                        Box(
                            modifier = Modifier
                                .size(48.dp)
                                .obsidianSurface(shape = RoundedCornerShape(16.dp))
                                .clickable {
                                    onHapticTick()
                                    showQuickPhrases = true
                                },
                            contentAlignment = Alignment.Center
                        ) {
                            Icon(
                                imageVector = Icons.Rounded.ChatBubbleOutline,
                                contentDescription = "常用短句",
                                tint = ObsidianTokens.InkMid,
                                modifier = Modifier.size(18.dp)
                            )
                        }
                    }
                }
            }
        }
    } else {
        // ---- Portrait Unified Layout ----
        Column(
            modifier = modifier.fillMaxSize(),
            verticalArrangement = Arrangement.spacedBy(10.dp)
        ) {
            // Top running-apps rail + discreet Quick Phrases icon ONLY if enabled in Settings
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .height(66.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                Row(
                    modifier = Modifier
                        .weight(1f)
                        .horizontalScroll(rememberScrollState()),
                    horizontalArrangement = Arrangement.spacedBy(4.dp),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    if (runningApps.isEmpty()) {
                        Text(
                            text = "等待运行中的应用…",
                            color = ObsidianTokens.InkDim,
                            fontSize = 12.sp,
                            modifier = Modifier.padding(horizontal = 8.dp)
                        )
                    } else {
                        runningApps.take(12).forEach { app ->
                            Column(
                                modifier = Modifier
                                    .width(64.dp)
                                    .height(66.dp)
                                    .clip(RoundedCornerShape(14.dp))
                                    .clickable {
                                        onHapticTick()
                                        onActivateApp(app.id)
                                    }
                                    .padding(vertical = 4.dp, horizontal = 2.dp),
                                horizontalAlignment = Alignment.CenterHorizontally,
                                verticalArrangement = Arrangement.Center
                            ) {
                                Box {
                                    AppIconThumb(name = app.name, iconBase64 = app.icon, size = 38.dp)
                                    if (app.active) {
                                        Box(
                                            modifier = Modifier
                                                .align(Alignment.TopEnd)
                                                .size(6.dp)
                                                .clip(CircleShape)
                                                .background(Color.White)
                                        )
                                    }
                                }
                                Spacer(modifier = Modifier.height(4.dp))
                                Text(
                                    text = app.name,
                                    color = if (app.active) ObsidianTokens.InkPrimary else ObsidianTokens.InkDim,
                                    fontSize = 10.sp,
                                    lineHeight = 12.sp,
                                    maxLines = 1,
                                    overflow = TextOverflow.Ellipsis
                                )
                            }
                        }
                    }
                }

                if (userPrefs.showVibePhrases && userPrefs.vibePhrases.isNotEmpty()) {
                    Box(
                        modifier = Modifier
                            .padding(horizontal = 6.dp)
                            .width(0.5.dp)
                            .height(28.dp)
                            .background(ObsidianTokens.RimStroke)
                    )
                    Box(
                        modifier = Modifier
                            .size(40.dp)
                            .obsidianSurface(shape = RoundedCornerShape(14.dp))
                            .clickable {
                                onHapticTick()
                                showQuickPhrases = true
                            },
                        contentAlignment = Alignment.Center
                    ) {
                        Icon(
                            imageVector = Icons.Rounded.ChatBubbleOutline,
                            contentDescription = "常用短句",
                            tint = ObsidianTokens.InkMid,
                            modifier = Modifier.size(18.dp)
                        )
                    }
                }
            }

            // Maximized optical dot-matrix touchpad with floating top-right micro keys (左键 / 右键 / 拖拽)
            DotMatrixTouchpad(
                pointerSpeed = userPrefs.pointerSpeed.toFloat(),
                scrollSpeed = userPrefs.scrollSpeed.toFloat(),
                pointerAccel = userPrefs.pointerAccel,
                naturalScroll = userPrefs.naturalScroll,
                onMoveDelta = onMoveDelta,
                onScrollDelta = onScrollDelta,
                onScrollPhase = onScrollPhase,
                onButton = onButton,
                onShortcut = onShortcut,
                onHapticTick = onHapticTick,
                onHapticClick = onHapticClick,
                modifier = Modifier
                    .fillMaxWidth()
                    .weight(1f)
            ) { dragging ->
                ConnectionStatusPill(
                    connectionState = connectionState,
                    dragging = dragging || dragHoldActive,
                    modifier = Modifier
                        .align(Alignment.TopStart)
                        .padding(12.dp)
                )
                TouchpadMicroKeysBar(
                    dragHoldActive = dragHoldActive,
                    onLeftClick = {
                        onHapticTick()
                        onButton("left", "click", 1)
                    },
                    onRightClick = {
                        onHapticClick()
                        onButton("right", "click", 1)
                    },
                    onToggleDrag = {
                        onHapticClick()
                        dragHoldActive = !dragHoldActive
                        onButton("left", if (dragHoldActive) "down" else "up", null)
                    },
                    modifier = Modifier
                        .align(Alignment.TopEnd)
                        .padding(10.dp)
                )
            }

            // Simplified Bottom Action Bar: Contextual AI「同意」 + Enlarged AuroraVoiceBar + Keyboard icon
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .height(52.dp),
                horizontalArrangement = Arrangement.spacedBy(8.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                AnimatedVisibility(
                    visible = aiContextActive,
                    enter = fadeIn() + expandHorizontally(
                        animationSpec = spring(dampingRatio = 0.76f, stiffness = Spring.StiffnessMediumLow)
                    ),
                    exit = fadeOut() + shrinkHorizontally()
                ) {
                    Row(
                        modifier = Modifier
                            .height(52.dp)
                            .clip(ObsidianTokens.VoiceBarShape)
                            .background(Color.White)
                            .clickable {
                                onHapticClick()
                                onAIApprove(targetAiAppId)
                            }
                            .padding(horizontal = 16.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.Center
                    ) {
                        Icon(
                            imageVector = Icons.Rounded.Check,
                            contentDescription = "同意",
                            tint = Color.Black,
                            modifier = Modifier.size(17.dp)
                        )
                        Spacer(modifier = Modifier.width(4.dp))
                        Text(
                            text = "同意",
                            color = Color.Black,
                            fontSize = 14.sp,
                            fontWeight = FontWeight.Bold
                        )
                    }
                }

                AuroraVoiceBar(
                    isRecording = isRecordingVoice,
                    isMacVoiceMode = userPrefs.voiceMode == "mac",
                    subtitleHint = if (aiContextActive) "" else {
                        if (userPrefs.voiceMode == "mac") userPrefs.macVoicePreset.label else "手机转文字"
                    },
                    onToggleRecording = {
                        onHapticClick()
                        onToggleVoice(if (aiContextActive) targetAiAppId else null)
                    },
                    compact = aiContextActive,
                    height = 52.dp,
                    modifier = Modifier.weight(1f)
                )

                Box(
                    modifier = Modifier
                        .size(52.dp)
                        .obsidianSurface(shape = ObsidianTokens.VoiceBarShape)
                        .clickable {
                            onHapticTick()
                            showQuickKeyboard = true
                        },
                    contentAlignment = Alignment.Center
                ) {
                    Icon(
                        imageVector = Icons.Rounded.Keyboard,
                        contentDescription = "键盘输入",
                        tint = ObsidianTokens.InkPrimary,
                        modifier = Modifier.size(21.dp)
                    )
                }
            }
        }
    }

    // Manual text input dialog (live sync typing to Mac + send)
    if (showQuickKeyboard) {
        AlertDialog(
            onDismissRequest = { showQuickKeyboard = false },
            containerColor = ObsidianTokens.SurfaceTop,
            titleContentColor = ObsidianTokens.InkPrimary,
            textContentColor = ObsidianTokens.InkMid,
            title = { Text("发送到 Mac 键盘", fontSize = 16.sp, fontWeight = FontWeight.SemiBold) },
            text = {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Box(
                        modifier = Modifier
                            .fillMaxWidth()
                            .clip(RoundedCornerShape(14.dp))
                            .background(ObsidianTokens.TouchpadSurface)
                            .border(0.5.dp, ObsidianTokens.RimStroke, RoundedCornerShape(14.dp))
                            .padding(12.dp)
                    ) {
                        BasicTextField(
                            value = keyboardDraft,
                            onValueChange = { next ->
                                if (userPrefs.liveSyncTyping) {
                                    val common = commonPrefixLength(lastSyncedText, next)
                                    val deletes = lastSyncedText.length - common
                                    val insert = next.substring(common)
                                    if (deletes > 0 || insert.isNotEmpty()) {
                                        onSyncEdit(deletes, insert)
                                    }
                                    lastSyncedText = next
                                }
                                keyboardDraft = next
                            },
                            textStyle = TextStyle(color = ObsidianTokens.InkPrimary, fontSize = 14.sp),
                            cursorBrush = SolidColor(ObsidianTokens.InkPrimary),
                            modifier = Modifier.fillMaxWidth(),
                            decorationBox = { inner ->
                                if (keyboardDraft.isEmpty()) {
                                    Text(
                                        if (userPrefs.liveSyncTyping) "实时同步打字已开启…" else "输入文字后点发送…",
                                        color = ObsidianTokens.InkDim,
                                        fontSize = 13.sp
                                    )
                                }
                                inner()
                            }
                        )
                    }
                }
            },
            confirmButton = {
                TextButton(
                    onClick = {
                        if (!userPrefs.liveSyncTyping && keyboardDraft.isNotBlank()) {
                            onSendText(
                                keyboardDraft.trim(),
                                if (aiContextActive) targetAiAppId else null,
                                userPrefs.vibeSubmitWithEnter && aiContextActive
                            )
                        }
                        keyboardDraft = ""
                        lastSyncedText = ""
                        showQuickKeyboard = false
                    }
                ) {
                    Text(if (userPrefs.liveSyncTyping) "完成" else "发送", color = ObsidianTokens.InkPrimary)
                }
            },
            dismissButton = {
                TextButton(onClick = { showQuickKeyboard = false }) {
                    Text("取消", color = ObsidianTokens.InkDim)
                }
            }
        )
    }

    // Quick Phrases popover dialog (when enabled in Settings)
    if (showQuickPhrases) {
        AlertDialog(
            onDismissRequest = { showQuickPhrases = false },
            containerColor = ObsidianTokens.SurfaceTop,
            titleContentColor = ObsidianTokens.InkPrimary,
            title = { Text("常用短句", fontSize = 16.sp, fontWeight = FontWeight.SemiBold) },
            text = {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    userPrefs.vibePhrases.forEach { phrase ->
                        Row(
                            modifier = Modifier
                                .fillMaxWidth()
                                .obsidianSurface(shape = RoundedCornerShape(14.dp))
                                .clickable {
                                    onHapticClick()
                                    onSendText(
                                        phrase,
                                        if (aiContextActive) targetAiAppId else null,
                                        userPrefs.vibeSubmitWithEnter
                                    )
                                    showQuickPhrases = false
                                }
                                .padding(horizontal = 12.dp, vertical = 11.dp),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.SpaceBetween
                        ) {
                            Text(
                                text = phrase,
                                color = ObsidianTokens.InkPrimary,
                                fontSize = 13.sp,
                                modifier = Modifier.weight(1f)
                            )
                            Icon(
                                imageVector = Icons.AutoMirrored.Rounded.Send,
                                contentDescription = "发送",
                                tint = ObsidianTokens.InkDim,
                                modifier = Modifier.size(15.dp)
                            )
                        }
                    }
                }
            },
            confirmButton = {
                TextButton(onClick = { showQuickPhrases = false }) {
                    Text("关闭", color = ObsidianTokens.InkMid)
                }
            }
        )
    }
}

@Composable
fun TouchpadMicroKeysBar(
    dragHoldActive: Boolean,
    onLeftClick: () -> Unit,
    onRightClick: () -> Unit,
    onToggleDrag: () -> Unit,
    modifier: Modifier = Modifier
) {
    Row(
        modifier = modifier,
        horizontalArrangement = Arrangement.spacedBy(6.dp)
    ) {
        MicroTouchKey("左键", onClick = onLeftClick)
        MicroTouchKey("右键", onClick = onRightClick)
        MicroTouchKey(
            label = if (dragHoldActive) "松开" else "拖拽",
            active = dragHoldActive,
            onClick = onToggleDrag
        )
    }
}

@Composable
fun VerticalAppSwitcherPanel(
    runningApps: List<RemoteAppInfo>,
    onActivateApp: (String) -> Unit,
    onOpenAllApps: () -> Unit,
    modifier: Modifier = Modifier
) {
    Column(
        modifier = modifier
            .obsidianSurface(shape = ObsidianTokens.CardShape)
            .padding(10.dp),
        verticalArrangement = Arrangement.spacedBy(6.dp)
    ) {
        Row(
            modifier = Modifier.fillMaxWidth(),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.SpaceBetween
        ) {
            Text(
                text = "应用切换",
                color = ObsidianTokens.InkMid,
                fontSize = 11.5.sp,
                fontWeight = FontWeight.SemiBold
            )
            Icon(
                imageVector = Icons.Rounded.Apps,
                contentDescription = "全部应用",
                tint = ObsidianTokens.InkDim,
                modifier = Modifier
                    .size(16.dp)
                    .clickable(onClick = onOpenAllApps)
            )
        }

        if (runningApps.isEmpty()) {
            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .weight(1f),
                contentAlignment = Alignment.Center
            ) {
                Text("暂无应用", color = ObsidianTokens.InkDim, fontSize = 11.sp)
            }
        } else {
            LazyColumn(
                modifier = Modifier
                    .fillMaxWidth()
                    .weight(1f),
                verticalArrangement = Arrangement.spacedBy(4.dp)
            ) {
                items(runningApps, key = { it.id }) { app ->
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .clip(RoundedCornerShape(12.dp))
                            .background(if (app.active) Color(0x22FFFFFF) else Color.Transparent)
                            .clickable { onActivateApp(app.id) }
                            .padding(horizontal = 8.dp, vertical = 6.dp),
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        AppIconThumb(name = app.name, iconBase64 = app.icon, size = 24.dp)
                        Spacer(modifier = Modifier.width(8.dp))
                        Text(
                            text = app.name,
                            color = if (app.active) ObsidianTokens.InkPrimary else ObsidianTokens.InkMid,
                            fontSize = 12.sp,
                            fontWeight = if (app.active) FontWeight.SemiBold else FontWeight.Normal,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                            modifier = Modifier.weight(1f)
                        )
                        if (app.active) {
                            Box(
                                modifier = Modifier
                                    .size(5.dp)
                                    .clip(CircleShape)
                                    .background(Color.White)
                            )
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun ConnectionStatusPill(
    connectionState: ConnectionState,
    dragging: Boolean,
    modifier: Modifier = Modifier
) {
    val (dotColor, label) = when {
        dragging -> ObsidianTokens.SemanticWarn to "拖拽锁定中"
        connectionState is ConnectionState.Authenticated -> ObsidianTokens.SemanticOk to "${connectionState.hostName} · 已连接"
        connectionState is ConnectionState.Connecting -> ObsidianTokens.SemanticWarn to "正在连接…"
        connectionState is ConnectionState.Reconnecting -> ObsidianTokens.SemanticWarn to "正在重连…"
        else -> ObsidianTokens.InkDim to "未连接"
    }

    Row(
        modifier = modifier
            .clip(RoundedCornerShape(99.dp))
            .background(Color(0x990D0E11))
            .border(0.5.dp, ObsidianTokens.RimStroke, RoundedCornerShape(99.dp))
            .padding(horizontal = 10.dp, vertical = 5.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Box(
            modifier = Modifier
                .size(6.dp)
                .clip(CircleShape)
                .background(dotColor)
        )
        Spacer(modifier = Modifier.width(6.dp))
        Text(
            text = label,
            color = ObsidianTokens.InkMid,
            fontSize = 11.sp,
            fontWeight = FontWeight.Medium
        )
    }
}

@Composable
fun TouchpadActionKey(
    label: String,
    active: Boolean,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    textColor: Color = ObsidianTokens.InkPrimary
) {
    Box(
        modifier = modifier
            .height(50.dp)
            .obsidianSurface(shape = ObsidianTokens.ButtonShape, active = active)
            .clickable(onClick = onClick),
        contentAlignment = Alignment.Center
    ) {
        Text(
            text = label,
            color = if (active) ObsidianTokens.InkPrimary else textColor,
            fontSize = 13.sp,
            fontWeight = FontWeight.Medium,
            maxLines = 1
        )
    }
}

@Composable
private fun MicroTouchKey(
    label: String,
    active: Boolean = false,
    onClick: () -> Unit
) {
    Box(
        modifier = Modifier
            .height(28.dp)
            .clip(RoundedCornerShape(10.dp))
            .background(if (active) Color(0xCCFFFFFF) else Color(0xB8111216))
            .border(0.5.dp, if (active) Color.White else ObsidianTokens.RimHighlight, RoundedCornerShape(10.dp))
            .clickable(onClick = onClick)
            .padding(horizontal = 10.dp),
        contentAlignment = Alignment.Center
    ) {
        Text(
            text = label,
            color = if (active) Color.Black else ObsidianTokens.InkMid,
            fontSize = 11.sp,
            fontWeight = FontWeight.SemiBold
        )
    }
}

private fun commonPrefixLength(a: String, b: String): Int {
    val max = minOf(a.length, b.length)
    var i = 0
    while (i < max && a[i] == b[i]) i++
    return i
}
