package com.zhiyan.dynamicislandremote.ui.components

import android.os.SystemClock
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.ExperimentalComposeUiApi
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.pointer.pointerInteropFilter
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.unit.dp
import com.zhiyan.dynamicislandremote.input.TouchVisualState
import com.zhiyan.dynamicislandremote.input.TouchpadGestureEngine
import com.zhiyan.dynamicislandremote.ui.theme.ObsidianTokens
import kotlinx.coroutines.delay
import kotlin.math.exp
import kotlin.math.hypot
import kotlin.math.pow

private data class TrailPoint(val x: Float, val y: Float, val bornMs: Long)

/**
 * 120Hz/240Hz native MotionEvent touchpad with matte dark optical dot-matrix canvas:
 * - Soft Gaussian radial diffused glow under finger + subtle trail
 * - Soft diffused tap bloom with easeOutCubic decay (zero harsh rings or linear sweeps)
 */
@OptIn(ExperimentalComposeUiApi::class)
@Composable
fun DotMatrixTouchpad(
    pointerSpeed: Float,
    scrollSpeed: Float,
    pointerAccel: Boolean,
    naturalScroll: Boolean,
    onMoveDelta: (Float, Float) -> Unit,
    onScrollDelta: (Float, Float) -> Unit,
    onScrollPhase: (String) -> Unit,
    onButton: (String, String, Int?) -> Unit,
    onShortcut: (String) -> Unit,
    onHapticTick: () -> Unit,
    onHapticClick: () -> Unit,
    modifier: Modifier = Modifier,
    overlayContent: @Composable BoxScope.(dragging: Boolean) -> Unit = {}
) {
    val density = LocalDensity.current.density
    val scope = rememberCoroutineScope()
    var visual by remember { mutableStateOf(TouchVisualState()) }
    val trail = remember { mutableStateListOf<TrailPoint>() }
    var animTickMs by remember { mutableLongStateOf(0L) }

    val engine = remember(density) {
        TouchpadGestureEngine(
            density = density,
            scope = scope,
            callbacks = object : TouchpadGestureEngine.Callbacks {
                override fun onMoveDelta(dx: Float, dy: Float) = onMoveDelta(dx, dy)
                override fun onScrollDelta(dx: Float, dy: Float) = onScrollDelta(dx, dy)
                override fun onScrollPhase(op: String) = onScrollPhase(op)
                override fun onButton(button: String, op: String, clicks: Int?) = onButton(button, op, clicks)
                override fun onShortcut(action: String) = onShortcut(action)
                override fun onHapticTick() = onHapticTick()
                override fun onHapticClick() = onHapticClick()
                override fun onVisualUpdate(state: TouchVisualState) {
                    visual = state
                    val now = SystemClock.uptimeMillis()
                    if (state.active) {
                        val last = trail.lastOrNull()
                        if (last == null || hypot(state.x - last.x, state.y - last.y) > 8f) {
                            trail.add(TrailPoint(state.x, state.y, now))
                            if (trail.size > 14) trail.removeAt(0)
                        }
                    }
                    animTickMs = now
                }
            }
        )
    }

    engine.pointerSpeed = pointerSpeed
    engine.scrollSpeed = scrollSpeed
    engine.pointerAccel = pointerAccel
    engine.naturalScroll = naturalScroll

    // Animate fade-out only while trail or tap bloom is alive (0Hz idle when untouched!)
    LaunchedEffect(visual.active, visual.tapPulseTimeMs, trail.size) {
        while (visual.active || trail.isNotEmpty() || (SystemClock.uptimeMillis() - visual.tapPulseTimeMs) < 520L) {
            val now = SystemClock.uptimeMillis()
            animTickMs = now
            trail.removeAll { now - it.bornMs > 280L }
            delay(16L)
        }
    }

    Box(
        modifier = modifier
            .clip(ObsidianTokens.CardShape)
            .background(ObsidianTokens.TouchpadSurface)
            .border(0.5.dp, ObsidianTokens.RimBrush, ObsidianTokens.CardShape)
    ) {
        Canvas(
            modifier = Modifier
                .fillMaxSize()
                .pointerInteropFilter { motionEvent ->
                    engine.onMotionEvent(motionEvent)
                }
        ) {
            val now = if (animTickMs == 0L) SystemClock.uptimeMillis() else animTickMs
            val spacing = 18.dp.toPx()
            val baseDotR = 1.05.dp.toPx()
            val fingerGlowR = 96.dp.toPx()

            val tapElapsed = (now - visual.tapPulseTimeMs).coerceAtLeast(0L)
            val tapActive = visual.tapPulseTimeMs > 0L && tapElapsed < 500L
            val tapT = (tapElapsed / 500f).coerceIn(0f, 1f)
            val easedTap = 1f - (1f - tapT).pow(3) // easeOutCubic
            val tapRadius = 22.dp.toPx() + easedTap * 120.dp.toPx()
            val tapStrength = if (tapActive) (1f - easedTap) * 0.42f else 0f

            // Soft under-finger frosted glass radial glow
            if (visual.active) {
                drawCircle(
                    brush = Brush.radialGradient(
                        colors = listOf(
                            Color.White.copy(alpha = if (visual.dragging) 0.14f else 0.09f),
                            Color.White.copy(alpha = 0.025f),
                            Color.Transparent
                        ),
                        center = Offset(visual.x, visual.y),
                        radius = fingerGlowR
                    ),
                    radius = fingerGlowR,
                    center = Offset(visual.x, visual.y)
                )
            }

            // Subtle diffused trail glow
            for (pt in trail) {
                val age = ((now - pt.bornMs) / 280f).coerceIn(0f, 1f)
                val a = (1f - age).pow(2) * 0.055f
                if (a > 0.004f) {
                    drawCircle(
                        brush = Brush.radialGradient(
                            colors = listOf(Color.White.copy(alpha = a), Color.Transparent),
                            center = Offset(pt.x, pt.y),
                            radius = 44.dp.toPx()
                        ),
                        radius = 44.dp.toPx(),
                        center = Offset(pt.x, pt.y)
                    )
                }
            }

            // Optical dot matrix illuminated by Gaussian proximity
            val startX = (size.width % spacing) * 0.5f + spacing * 0.5f
            val startY = (size.height % spacing) * 0.5f + spacing * 0.5f
            var y = startY
            while (y < size.height - 6.dp.toPx()) {
                var x = startX
                while (x < size.width - 6.dp.toPx()) {
                    var boost = 0f
                    if (visual.active) {
                        val d = hypot(x - visual.x, y - visual.y)
                        if (d < fingerGlowR * 1.4f) {
                            val norm = d / (fingerGlowR * 0.68f)
                            boost += exp((-norm * norm).toDouble()).toFloat() * (if (visual.dragging) 0.52f else 0.38f)
                        }
                    }
                    if (tapActive) {
                        val td = hypot(x - visual.tapPulseX, y - visual.tapPulseY)
                        val band = (td - tapRadius) / (46.dp.toPx())
                        val softWave = exp((-band * band * 1.15f).toDouble()).toFloat()
                        boost += softWave * tapStrength
                    }

                    val dotAlpha = (0.085f + boost).coerceIn(0.085f, 0.72f)
                    val dotR = baseDotR * (1f + boost * 0.55f)
                    drawCircle(
                        color = Color.White.copy(alpha = dotAlpha),
                        radius = dotR,
                        center = Offset(x, y)
                    )
                    x += spacing
                }
                y += spacing
            }
        }

        overlayContent(visual.dragging)
    }
}
