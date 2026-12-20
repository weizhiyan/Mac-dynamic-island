package com.zhiyan.dynamicislandremote.ui.screens

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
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
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.VolumeOff
import androidx.compose.material.icons.automirrored.rounded.VolumeUp
import androidx.compose.material.icons.rounded.BrightnessHigh
import androidx.compose.material.icons.rounded.PlayArrow
import androidx.compose.material.icons.rounded.Refresh
import androidx.compose.material.icons.rounded.SkipNext
import androidx.compose.material.icons.rounded.SkipPrevious
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.zhiyan.dynamicislandremote.data.RemoteAppInfo
import com.zhiyan.dynamicislandremote.data.SystemStateMessage
import com.zhiyan.dynamicislandremote.ui.components.AppIconThumb
import com.zhiyan.dynamicislandremote.ui.components.GradientMatrixSlider
import com.zhiyan.dynamicislandremote.ui.theme.ObsidianTokens
import com.zhiyan.dynamicislandremote.ui.theme.obsidianSurface

private data class SystemShortcutItem(
    val title: String,
    val hint: String,
    val action: String,
    val highlighted: Boolean = false
)

private val SYSTEM_SHORTCUTS = listOf(
    SystemShortcutItem("调度中心", "⌃↑", "missionControl"),
    SystemShortcutItem("应用窗口", "⌃↓", "appExpose"),
    SystemShortcutItem("左桌面", "⌃←", "spaceLeft"),
    SystemShortcutItem("右桌面", "⌃→", "spaceRight"),
    SystemShortcutItem("搜索", "⌘Space", "spotlight"),
    SystemShortcutItem("切换应用", "⌘Tab", "appSwitch"),
    SystemShortcutItem("关闭窗口", "⌘W", "closeWindow"),
    SystemShortcutItem("Vibe 展柜", "展示", "toggleVibeGallery", highlighted = true)
)

/**
 * Tab 2 — Control Center Screen:
 * - Portrait: Running Apps grid + Audio/Volume/Brightness row + SYSTEM 2x4 shortcuts
 * - Landscape: Center = Audio/Volume/Brightness + SYSTEM shortcuts; Right = vertically scrollable app switcher
 */
@Composable
fun ControlCenterScreen(
    isLandscape: Boolean,
    runningApps: List<RemoteAppInfo>,
    systemState: SystemStateMessage,
    onRefreshApps: () -> Unit,
    onOpenAllApps: () -> Unit,
    onActivateApp: (String) -> Unit,
    onShortcut: (String) -> Unit,
    onSetVolume: (Float) -> Unit,
    onToggleMute: () -> Unit,
    onSetBrightness: (Float) -> Unit,
    onHapticTick: () -> Unit,
    onHapticClick: () -> Unit,
    modifier: Modifier = Modifier
) {
    if (isLandscape) {
        Row(
            modifier = modifier.fillMaxSize(),
            horizontalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            // Center: Audio + Sliders + System shortcuts
            Column(
                modifier = Modifier
                    .weight(1f)
                    .fillMaxHeight()
                    .verticalScroll(rememberScrollState()),
                verticalArrangement = Arrangement.spacedBy(12.dp)
            ) {
                MediaAndSlidersRow(
                    rowHeight = 166.dp,
                    systemState = systemState,
                    onShortcut = onShortcut,
                    onSetVolume = onSetVolume,
                    onToggleMute = onToggleMute,
                    onSetBrightness = onSetBrightness,
                    onHapticTick = onHapticTick,
                    onHapticClick = onHapticClick
                )
                SystemShortcutsSection(
                    itemHeight = 56.dp,
                    onShortcut = onShortcut,
                    onHapticClick = onHapticClick
                )
            }

            // Right: Vertically scrollable app switcher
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
                    .width(216.dp)
                    .fillMaxHeight()
            )
        }
    } else {
        var expandedApps by remember { mutableStateOf(false) }
        val visibleApps = if (expandedApps) runningApps else runningApps.take(8)

        Column(
            modifier = modifier
                .fillMaxSize()
                .verticalScroll(rememberScrollState()),
            verticalArrangement = Arrangement.spacedBy(16.dp)
        ) {
            // ---- Section 1: Running Apps (2x4 default) ----
            Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.SpaceBetween
                ) {
                    Text(
                        text = "运行中的应用",
                        color = ObsidianTokens.InkMid,
                        fontSize = 13.sp,
                        fontWeight = FontWeight.SemiBold
                    )
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(12.dp)
                    ) {
                        if (runningApps.size > 8) {
                            Text(
                                text = if (expandedApps) "收起" else "展开 (${runningApps.size})",
                                color = ObsidianTokens.InkDim,
                                fontSize = 12.sp,
                                modifier = Modifier.clickable {
                                    onHapticTick()
                                    expandedApps = !expandedApps
                                }
                            )
                        }
                        Text(
                            text = "全部应用",
                            color = ObsidianTokens.InkMid,
                            fontSize = 12.sp,
                            fontWeight = FontWeight.Medium,
                            modifier = Modifier.clickable {
                                onHapticTick()
                                onOpenAllApps()
                            }
                        )
                        Icon(
                            imageVector = Icons.Rounded.Refresh,
                            contentDescription = "刷新应用",
                            tint = ObsidianTokens.InkDim,
                            modifier = Modifier
                                .size(16.dp)
                                .clickable {
                                    onHapticTick()
                                    onRefreshApps()
                                }
                        )
                    }
                }

                if (visibleApps.isEmpty()) {
                    Box(
                        modifier = Modifier
                            .fillMaxWidth()
                            .height(74.dp)
                            .obsidianSurface(shape = ObsidianTokens.CardShape),
                        contentAlignment = Alignment.Center
                    ) {
                        Text(
                            text = "暂无运行中的应用",
                            color = ObsidianTokens.InkDim,
                            fontSize = 12.sp
                        )
                    }
                } else {
                    val rows = visibleApps.chunked(4)
                    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                        rows.forEach { rowApps ->
                            Row(
                                modifier = Modifier.fillMaxWidth(),
                                horizontalArrangement = Arrangement.spacedBy(8.dp)
                            ) {
                                rowApps.forEach { app ->
                                    Box(
                                        modifier = Modifier
                                            .weight(1f)
                                            .height(78.dp)
                                            .obsidianSurface(shape = RoundedCornerShape(18.dp), active = app.active)
                                            .clickable {
                                                onHapticTick()
                                                onActivateApp(app.id)
                                            }
                                            .padding(horizontal = 6.dp, vertical = 10.dp)
                                    ) {
                                        if (app.active) {
                                            Box(
                                                modifier = Modifier
                                                    .align(Alignment.TopEnd)
                                                    .size(6.dp)
                                                    .clip(CircleShape)
                                                    .background(Color.White)
                                            )
                                        }
                                        Column(
                                            modifier = Modifier.fillMaxSize(),
                                            horizontalAlignment = Alignment.CenterHorizontally,
                                            verticalArrangement = Arrangement.Center
                                        ) {
                                            AppIconThumb(name = app.name, iconBase64 = app.icon, size = 34.dp)
                                            Spacer(modifier = Modifier.height(6.dp))
                                            Text(
                                                text = app.name,
                                                color = if (app.active) ObsidianTokens.InkPrimary else ObsidianTokens.InkMid,
                                                fontSize = 11.sp,
                                                maxLines = 1,
                                                overflow = TextOverflow.Ellipsis
                                            )
                                        }
                                    }
                                }
                                repeat(4 - rowApps.size) {
                                    Spacer(modifier = Modifier.weight(1f))
                                }
                            }
                        }
                    }
                }
            }

            // ---- Section 2: Audio + Volume + Brightness ----
            MediaAndSlidersRow(
                rowHeight = 196.dp,
                systemState = systemState,
                onShortcut = onShortcut,
                onSetVolume = onSetVolume,
                onToggleMute = onToggleMute,
                onSetBrightness = onSetBrightness,
                onHapticTick = onHapticTick,
                onHapticClick = onHapticClick
            )

            // ---- Section 3: SYSTEM 2x4 shortcuts ----
            SystemShortcutsSection(
                itemHeight = 64.dp,
                onShortcut = onShortcut,
                onHapticClick = onHapticClick
            )

            Spacer(modifier = Modifier.height(6.dp))
        }
    }
}

@Composable
private fun MediaAndSlidersRow(
    rowHeight: Dp,
    systemState: SystemStateMessage,
    onShortcut: (String) -> Unit,
    onSetVolume: (Float) -> Unit,
    onToggleMute: () -> Unit,
    onSetBrightness: (Float) -> Unit,
    onHapticTick: () -> Unit,
    onHapticClick: () -> Unit
) {
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .height(rowHeight),
        horizontalArrangement = Arrangement.spacedBy(10.dp)
    ) {
        // Left: AUDIO card
        Column(
            modifier = Modifier
                .weight(1.56f)
                .fillMaxHeight()
                .obsidianSurface(shape = ObsidianTokens.CardShape)
                .padding(14.dp),
            verticalArrangement = Arrangement.SpaceBetween
        ) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.SpaceBetween
            ) {
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(6.dp)
                ) {
                    Row(
                        verticalAlignment = Alignment.Bottom,
                        horizontalArrangement = Arrangement.spacedBy(2.dp),
                        modifier = Modifier.height(12.dp)
                    ) {
                        Box(Modifier.width(2.5.dp).height(7.dp).clip(CircleShape).background(ObsidianTokens.InkMid))
                        Box(Modifier.width(2.5.dp).height(12.dp).clip(CircleShape).background(ObsidianTokens.InkPrimary))
                        Box(Modifier.width(2.5.dp).height(9.dp).clip(CircleShape).background(ObsidianTokens.InkMid))
                    }
                    Text(
                        text = "AUDIO",
                        color = ObsidianTokens.InkDim,
                        fontSize = 10.sp,
                        fontWeight = FontWeight.SemiBold,
                        letterSpacing = 1.4.sp
                    )
                }
                Box(
                    modifier = Modifier
                        .clip(RoundedCornerShape(8.dp))
                        .background(Color(0x16FFFFFF))
                        .border(0.5.dp, ObsidianTokens.RimStroke, RoundedCornerShape(8.dp))
                        .padding(horizontal = 6.dp, vertical = 2.dp)
                ) {
                    Text(
                        text = "MAC",
                        color = ObsidianTokens.InkMid,
                        fontSize = 9.sp,
                        fontWeight = FontWeight.SemiBold,
                        fontFamily = FontFamily.Monospace
                    )
                }
            }

            Column {
                Text(
                    text = "媒体控制",
                    color = ObsidianTokens.InkPrimary,
                    fontSize = 16.sp,
                    fontWeight = FontWeight.SemiBold
                )
                Spacer(modifier = Modifier.height(2.dp))
                Text(
                    text = "播放 · 切歌",
                    color = ObsidianTokens.InkDim,
                    fontSize = 12.sp
                )
            }

            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.spacedBy(8.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                MediaSquircleButton(
                    icon = Icons.Rounded.SkipPrevious,
                    desc = "上一曲",
                    emphasized = false,
                    modifier = Modifier.weight(1f),
                    onClick = {
                        onHapticTick()
                        onShortcut("prevTrack")
                    }
                )
                MediaSquircleButton(
                    icon = Icons.Rounded.PlayArrow,
                    desc = "播放/暂停",
                    emphasized = true,
                    modifier = Modifier.weight(1.18f),
                    onClick = {
                        onHapticClick()
                        onShortcut("playPause")
                    }
                )
                MediaSquircleButton(
                    icon = Icons.Rounded.SkipNext,
                    desc = "下一曲",
                    emphasized = false,
                    modifier = Modifier.weight(1f),
                    onClick = {
                        onHapticTick()
                        onShortcut("nextTrack")
                    }
                )
            }
        }

        // Middle: Volume vertical dot-matrix slider
        GradientMatrixSlider(
            label = "音量",
            value = systemState.volume.toFloat(),
            muted = systemState.muted,
            enabled = true,
            icon = if (systemState.muted) Icons.AutoMirrored.Rounded.VolumeOff else Icons.AutoMirrored.Rounded.VolumeUp,
            onValueChange = onSetVolume,
            onIconTap = {
                onHapticClick()
                onToggleMute()
            },
            onHapticTick = onHapticTick,
            modifier = Modifier
                .weight(0.80f)
                .fillMaxHeight()
        )

        // Right: Brightness vertical dot-matrix slider
        GradientMatrixSlider(
            label = "亮度",
            value = systemState.brightness.toFloat(),
            muted = false,
            enabled = systemState.brightnessSupported,
            icon = Icons.Rounded.BrightnessHigh,
            onValueChange = onSetBrightness,
            onHapticTick = onHapticTick,
            modifier = Modifier
                .weight(0.80f)
                .fillMaxHeight()
        )
    }
}

@Composable
private fun SystemShortcutsSection(
    itemHeight: Dp,
    onShortcut: (String) -> Unit,
    onHapticClick: () -> Unit
) {
    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Text(
            text = "SYSTEM",
            color = ObsidianTokens.InkDim,
            fontSize = 11.sp,
            fontWeight = FontWeight.SemiBold,
            letterSpacing = 1.5.sp
        )

        SYSTEM_SHORTCUTS.chunked(4).forEach { rowItems ->
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.spacedBy(8.dp)
            ) {
                rowItems.forEach { item ->
                    Column(
                        modifier = Modifier
                            .weight(1f)
                            .height(itemHeight)
                            .obsidianSurface(
                                shape = ObsidianTokens.ButtonShape,
                                active = item.highlighted
                            )
                            .clickable {
                                onHapticClick()
                                onShortcut(item.action)
                            }
                            .padding(horizontal = 6.dp, vertical = 8.dp),
                        horizontalAlignment = Alignment.CenterHorizontally,
                        verticalArrangement = Arrangement.Center
                    ) {
                        Text(
                            text = item.title,
                            color = ObsidianTokens.InkPrimary,
                            fontSize = 12.sp,
                            fontWeight = FontWeight.Medium,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis
                        )
                        Spacer(modifier = Modifier.height(2.dp))
                        Text(
                            text = item.hint,
                            color = ObsidianTokens.InkDim,
                            fontSize = 10.sp,
                            fontFamily = FontFamily.Monospace,
                            maxLines = 1
                        )
                    }
                }
            }
        }
    }
}

@Composable
private fun MediaSquircleButton(
    icon: androidx.compose.ui.graphics.vector.ImageVector,
    desc: String,
    emphasized: Boolean,
    onClick: () -> Unit,
    modifier: Modifier = Modifier
) {
    Box(
        modifier = modifier
            .height(44.dp)
            .obsidianSurface(shape = RoundedCornerShape(14.dp), active = emphasized)
            .clickable(onClick = onClick),
        contentAlignment = Alignment.Center
    ) {
        Icon(
            imageVector = icon,
            contentDescription = desc,
            tint = ObsidianTokens.InkPrimary,
            modifier = Modifier.size(if (emphasized) 22.dp else 18.dp)
        )
    }
}
