package com.zhiyan.dynamicislandremote.ui.components

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.gestures.detectVerticalDragGestures
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.zhiyan.dynamicislandremote.ui.theme.ObsidianTokens
import kotlin.math.roundToInt

/**
 * Press-and-drag vertical dot-matrix slider for Volume & Brightness:
 * - Bottom-brightest dot matrix fading smoothly upward to the level line with soft feathering
 * - Dynamic bottom platinum edge glow scaling with current value
 * - Top-left icon (supports optional tap-to-mute) + bottom-left monospace big percentage readout
 * - Crisp haptic tick on every 10% threshold
 */
@Composable
fun GradientMatrixSlider(
    label: String,
    value: Float,
    muted: Boolean = false,
    enabled: Boolean = true,
    icon: ImageVector,
    onValueChange: (Float) -> Unit,
    onIconTap: (() -> Unit)? = null,
    onHapticTick: () -> Unit,
    modifier: Modifier = Modifier
) {
    var heightPx by remember { mutableFloatStateOf(1f) }
    var dragging by remember { mutableStateOf(false) }
    var localValue by remember { mutableFloatStateOf(value) }
    LaunchedEffect(value, dragging) {
        if (!dragging) localValue = value
    }
    val displayValue = (if (dragging) localValue else value).coerceIn(0f, 1f)
    val effectiveFill = if (muted) 0f else displayValue
    var lastDecile by remember { mutableIntStateOf((value * 10f).roundToInt()) }

    fun updateFromY(y: Float) {
        if (!enabled) return
        val next = (1f - (y / heightPx.coerceAtLeast(1f))).coerceIn(0f, 1f)
        localValue = next
        val decile = (next * 10f).roundToInt()
        if (decile != lastDecile) {
            lastDecile = decile
            onHapticTick()
        }
        onValueChange(next)
    }

    Box(
        modifier = modifier
            .clip(ObsidianTokens.CardShape)
            .background(ObsidianTokens.SurfaceBrush)
            .border(0.5.dp, ObsidianTokens.RimBrush, ObsidianTokens.CardShape)
            .onSizeChanged { heightPx = it.height.toFloat().coerceAtLeast(1f) }
            .pointerInput(enabled) {
                if (!enabled) return@pointerInput
                detectTapGestures { offset ->
                    updateFromY(offset.y)
                }
            }
            .pointerInput(enabled) {
                if (!enabled) return@pointerInput
                detectVerticalDragGestures(
                    onDragStart = { offset ->
                        dragging = true
                        updateFromY(offset.y)
                    },
                    onDragEnd = { dragging = false },
                    onDragCancel = { dragging = false },
                    onVerticalDrag = { change, _ ->
                        change.consume()
                        updateFromY(change.position.y)
                    }
                )
            }
    ) {
        // Bottom-brightest -> upward soft feathered dot matrix + bottom platinum edge glow
        Canvas(modifier = Modifier.fillMaxSize()) {
            val spacing = 8.5.dp.toPx()
            val dotR = 1.25.dp.toPx()
            val levelY = size.height * (1f - effectiveFill)
            val featherPx = 28.dp.toPx()

            // Bottom platinum ambient glow scaling with level
            if (effectiveFill > 0.02f) {
                val glowAlpha = 0.07f + effectiveFill * 0.17f
                drawRect(
                    brush = Brush.verticalGradient(
                        colorStops = arrayOf(
                            0.0f to Color.Transparent,
                            (1f - effectiveFill).coerceIn(0.05f, 0.92f) to Color.White.copy(alpha = glowAlpha * 0.25f),
                            1.0f to Color.White.copy(alpha = glowAlpha)
                        )
                    )
                )
            }

            // Dot matrix
            val startX = (size.width % spacing) * 0.5f + spacing * 0.5f
            val startY = (size.height % spacing) * 0.5f + spacing * 0.5f
            var y = startY
            while (y < size.height - 4.dp.toPx()) {
                val bottomRatio = (y / size.height).coerceIn(0f, 1f) // 1.0 at bottom, 0.0 at top
                val belowLine = y >= levelY
                val fillFactor = when {
                    effectiveFill <= 0.005f -> 0f
                    belowLine -> {
                        // Bottom brightest (0.85) smoothly fading upward to ~0.34 at level line
                        val depthInFill = ((y - levelY) / (size.height - levelY).coerceAtLeast(1f)).coerceIn(0f, 1f)
                        0.30f + depthInFill * 0.56f
                    }
                    else -> {
                        // Soft upward feathering above level line
                        val distAbove = levelY - y
                        if (distAbove < featherPx) {
                            val t = 1f - (distAbove / featherPx)
                            t * t * 0.26f
                        } else {
                            0f
                        }
                    }
                }

                val alpha = (0.06f + fillFactor * (0.76f + bottomRatio * 0.14f)).coerceIn(0.06f, 0.90f)
                val radius = dotR * (1f + fillFactor * 0.28f)

                var x = startX
                while (x < size.width - 4.dp.toPx()) {
                    drawCircle(
                        color = Color.White.copy(alpha = alpha),
                        radius = radius,
                        center = Offset(x, y)
                    )
                    x += spacing
                }
                y += spacing
            }

            // Crisp bottom platinum rim highlight
            if (effectiveFill > 0.02f) {
                drawLine(
                    brush = Brush.horizontalGradient(
                        listOf(
                            Color.Transparent,
                            Color.White.copy(alpha = 0.22f + effectiveFill * 0.34f),
                            Color.Transparent
                        )
                    ),
                    start = Offset(12.dp.toPx(), size.height - 1.dp.toPx()),
                    end = Offset(size.width - 12.dp.toPx(), size.height - 1.dp.toPx()),
                    strokeWidth = 1.5.dp.toPx()
                )
            }
        }

        // Top-left icon (tap-to-mute on Volume)
        Box(
            modifier = Modifier
                .align(Alignment.TopStart)
                .padding(12.dp)
                .size(28.dp)
                .then(
                    if (onIconTap != null) Modifier.clickable(onClick = onIconTap) else Modifier
                ),
            contentAlignment = Alignment.CenterStart
        ) {
            Icon(
                imageVector = icon,
                contentDescription = label,
                tint = if (muted) ObsidianTokens.SemanticStop else ObsidianTokens.InkPrimary.copy(alpha = 0.9f),
                modifier = Modifier.size(18.dp)
            )
        }

        // Bottom-left label + bold high-contrast tabular-nums percentage readout
        Column(
            modifier = Modifier
                .align(Alignment.BottomStart)
                .padding(horizontal = 12.dp, vertical = 12.dp)
        ) {
            Text(
                text = if (!enabled) "--" else if (muted) "静音" else "${(displayValue * 100f).roundToInt()}%",
                color = Color.White,
                fontSize = 20.sp,
                fontWeight = FontWeight.Bold,
                style = androidx.compose.ui.text.TextStyle(fontFeatureSettings = "tnum")
            )
            Spacer(modifier = Modifier.height(2.dp))
            Text(
                text = label,
                color = ObsidianTokens.InkMid,
                fontSize = 11.sp,
                fontWeight = FontWeight.Medium
            )
        }
    }
}
