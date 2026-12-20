package com.zhiyan.dynamicislandremote.ui.screens

import android.graphics.Bitmap
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.DesktopMac
import androidx.compose.material.icons.rounded.Keyboard
import androidx.compose.material.icons.rounded.PlayArrow
import androidx.compose.material.icons.rounded.Stop
import androidx.compose.material.icons.rounded.ZoomIn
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
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.zhiyan.dynamicislandremote.data.UserPrefs
import com.zhiyan.dynamicislandremote.ui.components.DotMatrixTouchpad
import com.zhiyan.dynamicislandremote.ui.theme.ObsidianTokens
import com.zhiyan.dynamicislandremote.ui.theme.obsidianSurface

/**
 * Tab 3 — Adaptive Mac Screen Mirroring + Touchpad:
 * - Portrait: Adaptive screen viewport on top + large touchpad & action bar below
 * - Landscape: 2-column side-by-side (Left/Center = large aspect-adaptive Mac live screen;
 *   Right = compact vertical touchpad with top-right micro keys + zoom/start-stop/input controls)
 */
@Composable
fun ScreenMirrorScreen(
    isLandscape: Boolean,
    bitmap: Bitmap?,
    streaming: Boolean,
    zoomed: Boolean,
    errorMessage: String?,
    userPrefs: UserPrefs,
    onStartStream: () -> Unit,
    onStopStream: () -> Unit,
    onToggleZoom: () -> Unit,
    onMoveDelta: (Float, Float) -> Unit,
    onScrollDelta: (Float, Float) -> Unit,
    onScrollPhase: (String) -> Unit,
    onButton: (String, String, Int?) -> Unit,
    onShortcut: (String) -> Unit,
    onOpenInput: () -> Unit,
    onHapticTick: () -> Unit,
    onHapticClick: () -> Unit,
    modifier: Modifier = Modifier
) {
    var dragHoldActive by remember { mutableStateOf(false) }

    if (isLandscape) {
        // ---- Landscape 2-column Side-by-Side ----
        Row(
            modifier = modifier.fillMaxSize(),
            horizontalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            // Left/Center: Full-height aspect-adaptive Mac live screen
            Box(
                modifier = Modifier
                    .weight(1.42f)
                    .fillMaxHeight()
                    .obsidianSurface(shape = ObsidianTokens.CardShape),
                contentAlignment = Alignment.Center
            ) {
                if (streaming && bitmap != null) {
                    Image(
                        bitmap = bitmap.asImageBitmap(),
                        contentDescription = "Mac 实时屏幕",
                        contentScale = ContentScale.Fit,
                        modifier = Modifier.fillMaxSize()
                    )
                } else {
                    Column(
                        horizontalAlignment = Alignment.CenterHorizontally,
                        verticalArrangement = Arrangement.Center,
                        modifier = Modifier
                            .fillMaxSize()
                            .clickable {
                                onHapticClick()
                                onStartStream()
                            }
                            .padding(16.dp)
                    ) {
                        Icon(
                            imageVector = Icons.Rounded.DesktopMac,
                            contentDescription = null,
                            tint = ObsidianTokens.InkDim,
                            modifier = Modifier.size(34.dp)
                        )
                        Spacer(modifier = Modifier.height(10.dp))
                        Text(
                            text = errorMessage ?: "点击开启 Mac 实时画面预览",
                            color = if (errorMessage != null) ObsidianTokens.SemanticStop else ObsidianTokens.InkDim,
                            fontSize = 13.sp
                        )
                    }
                }
            }

            // Right: Compact vertical touchpad + bottom controls
            Column(
                modifier = Modifier
                    .weight(0.95f)
                    .fillMaxHeight(),
                verticalArrangement = Arrangement.spacedBy(10.dp)
            ) {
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

                // Controls row: 1:1 Zoom + Start/Stop + Input
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .height(44.dp),
                    horizontalArrangement = Arrangement.spacedBy(8.dp)
                ) {
                    Row(
                        modifier = Modifier
                            .weight(0.9f)
                            .fillMaxHeight()
                            .obsidianSurface(shape = RoundedCornerShape(14.dp), active = zoomed)
                            .clickable {
                                onHapticTick()
                                onToggleZoom()
                            },
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.Center
                    ) {
                        Icon(
                            imageVector = Icons.Rounded.ZoomIn,
                            contentDescription = "1:1",
                            tint = ObsidianTokens.InkPrimary,
                            modifier = Modifier.size(16.dp)
                        )
                        Spacer(modifier = Modifier.width(4.dp))
                        Text("1:1", color = ObsidianTokens.InkPrimary, fontSize = 12.sp, fontWeight = FontWeight.Medium)
                    }

                    Row(
                        modifier = Modifier
                            .weight(1.1f)
                            .fillMaxHeight()
                            .obsidianSurface(shape = RoundedCornerShape(14.dp), active = !streaming)
                            .clickable {
                                onHapticClick()
                                if (streaming) onStopStream() else onStartStream()
                            },
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.Center
                    ) {
                        Icon(
                            imageVector = if (streaming) Icons.Rounded.Stop else Icons.Rounded.PlayArrow,
                            contentDescription = if (streaming) "停止" else "开始",
                            tint = if (streaming) ObsidianTokens.SemanticStop else ObsidianTokens.InkPrimary,
                            modifier = Modifier.size(16.dp)
                        )
                        Spacer(modifier = Modifier.width(4.dp))
                        Text(
                            text = if (streaming) "停止" else "开始",
                            color = if (streaming) ObsidianTokens.SemanticStop else ObsidianTokens.InkPrimary,
                            fontSize = 12.sp,
                            fontWeight = FontWeight.SemiBold
                        )
                    }

                    Box(
                        modifier = Modifier
                            .size(44.dp)
                            .obsidianSurface(shape = RoundedCornerShape(14.dp))
                            .clickable {
                                onHapticClick()
                                onOpenInput()
                            },
                        contentAlignment = Alignment.Center
                    ) {
                        Icon(
                            imageVector = Icons.Rounded.Keyboard,
                            contentDescription = "输入",
                            tint = ObsidianTokens.InkPrimary,
                            modifier = Modifier.size(18.dp)
                        )
                    }
                }
            }
        }
        return
    }

    // ---- Portrait Layout ----
    BoxWithConstraints(modifier = modifier.fillMaxSize()) {
        val maxViewportHeight = (maxHeight * 0.44f).coerceAtLeast(160.dp)
        val aspect = remember(bitmap?.width, bitmap?.height) {
            if (bitmap != null && bitmap.width > 0 && bitmap.height > 0) {
                (bitmap.width.toFloat() / bitmap.height.toFloat()).coerceIn(1.0f, 2.4f)
            } else {
                16f / 10f
            }
        }

        Column(
            modifier = Modifier.fillMaxSize(),
            verticalArrangement = Arrangement.spacedBy(10.dp)
        ) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.SpaceBetween
            ) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Box(
                        modifier = Modifier
                            .size(7.dp)
                            .clip(CircleShape)
                            .background(if (streaming) ObsidianTokens.SemanticOk else ObsidianTokens.InkDim)
                    )
                    Spacer(modifier = Modifier.width(7.dp))
                    Text(
                        text = if (streaming) "电脑实时画面" else "电脑画面未开启",
                        color = ObsidianTokens.InkPrimary,
                        fontSize = 14.sp,
                        fontWeight = FontWeight.SemiBold
                    )
                }

                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    Row(
                        modifier = Modifier
                            .height(34.dp)
                            .obsidianSurface(shape = RoundedCornerShape(12.dp), active = zoomed)
                            .clickable {
                                onHapticTick()
                                onToggleZoom()
                            }
                            .padding(horizontal = 10.dp),
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        Icon(
                            imageVector = Icons.Rounded.ZoomIn,
                            contentDescription = "1:1 放大",
                            tint = ObsidianTokens.InkPrimary,
                            modifier = Modifier.size(15.dp)
                        )
                        Spacer(modifier = Modifier.width(4.dp))
                        Text(
                            text = "1:1",
                            color = ObsidianTokens.InkPrimary,
                            fontSize = 12.sp,
                            fontWeight = FontWeight.Medium
                        )
                    }

                    Row(
                        modifier = Modifier
                            .height(34.dp)
                            .obsidianSurface(shape = RoundedCornerShape(12.dp), active = !streaming)
                            .clickable {
                                onHapticClick()
                                if (streaming) onStopStream() else onStartStream()
                            }
                            .padding(horizontal = 12.dp),
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        Icon(
                            imageVector = if (streaming) Icons.Rounded.Stop else Icons.Rounded.PlayArrow,
                            contentDescription = if (streaming) "停止" else "开始",
                            tint = if (streaming) ObsidianTokens.SemanticStop else ObsidianTokens.InkPrimary,
                            modifier = Modifier.size(15.dp)
                        )
                        Spacer(modifier = Modifier.width(4.dp))
                        Text(
                            text = if (streaming) "停止" else "开始",
                            color = if (streaming) ObsidianTokens.SemanticStop else ObsidianTokens.InkPrimary,
                            fontSize = 12.sp,
                            fontWeight = FontWeight.SemiBold
                        )
                    }
                }
            }

            val viewportMod = if (streaming && bitmap != null) {
                Modifier
                    .fillMaxWidth()
                    .heightIn(max = maxViewportHeight)
                    .aspectRatio(aspect)
            } else {
                Modifier
                    .fillMaxWidth()
                    .height(148.dp)
            }

            Box(
                modifier = viewportMod.obsidianSurface(shape = ObsidianTokens.CardShape),
                contentAlignment = Alignment.Center
            ) {
                if (streaming && bitmap != null) {
                    Image(
                        bitmap = bitmap.asImageBitmap(),
                        contentDescription = "Mac 实时屏幕",
                        contentScale = ContentScale.Fit,
                        modifier = Modifier.fillMaxSize()
                    )
                } else {
                    Column(
                        horizontalAlignment = Alignment.CenterHorizontally,
                        verticalArrangement = Arrangement.Center,
                        modifier = Modifier
                            .fillMaxSize()
                            .clickable {
                                onHapticClick()
                                onStartStream()
                            }
                            .padding(16.dp)
                    ) {
                        Icon(
                            imageVector = Icons.Rounded.DesktopMac,
                            contentDescription = null,
                            tint = ObsidianTokens.InkDim,
                            modifier = Modifier.size(28.dp)
                        )
                        Spacer(modifier = Modifier.height(8.dp))
                        Text(
                            text = errorMessage ?: "点击开启 Mac 实时画面预览",
                            color = if (errorMessage != null) ObsidianTokens.SemanticStop else ObsidianTokens.InkDim,
                            fontSize = 12.sp
                        )
                    }
                }
            }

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

            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .height(46.dp),
                horizontalArrangement = Arrangement.spacedBy(8.dp)
            ) {
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .height(46.dp)
                        .obsidianSurface(shape = ObsidianTokens.ButtonShape, active = false)
                        .clickable {
                            onHapticClick()
                            onOpenInput()
                        },
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.Center
                ) {
                    Icon(
                        imageVector = Icons.Rounded.Keyboard,
                        contentDescription = "切回触控与输入",
                        tint = ObsidianTokens.InkPrimary,
                        modifier = Modifier.size(18.dp)
                    )
                    Spacer(modifier = Modifier.width(6.dp))
                    Text(
                        text = "切回触控与语音输入",
                        color = ObsidianTokens.InkPrimary,
                        fontSize = 13.5.sp,
                        fontWeight = FontWeight.SemiBold
                    )
                }
            }
        }
    }
}
