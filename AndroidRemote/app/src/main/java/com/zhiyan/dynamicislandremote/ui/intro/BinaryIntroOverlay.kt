package com.zhiyan.dynamicislandremote.ui.intro

import android.graphics.Paint
import android.graphics.Typeface
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.scale
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.nativeCanvas
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.zhiyan.dynamicislandremote.R
import com.zhiyan.dynamicislandremote.ui.theme.ObsidianTokens
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlin.math.abs
import kotlin.math.exp
import kotlin.math.hypot
import kotlin.random.Random

/**
 * Cold-start ~2.2s studio intro overlay:
 * - Pure #040406 background + dense micro 9.sp binary '0'/'1' matrix (base alpha 0.02~0.04)
 * - Frameless naked App Logo (72.dp) with soft backlight + wide-tracked "灵 动 岛"
 * - Single slow radial platinum ripple from center brightening '0'/'1' up to 0.26 with soft flip
 * - Smooth fade-out revealing main UI
 */
@Composable
fun BinaryIntroOverlay(
    onFinished: () -> Unit
) {
    val density = LocalDensity.current
    val logoAlpha = remember { Animatable(0f) }
    val logoScale = remember { Animatable(0.90f) }
    val rippleProgress = remember { Animatable(0f) }
    val overlayAlpha = remember { Animatable(1f) }

    val seedBits = remember {
        val rnd = Random(20261220)
        BooleanArray(2400) { rnd.nextBoolean() }
    }
    val baseAlphas = remember {
        val rnd = Random(20261221)
        FloatArray(2400) { 0.02f + rnd.nextFloat() * 0.02f }
    }

    val textPaint = remember(density) {
        Paint(Paint.ANTI_ALIAS_FLAG).apply {
            typeface = Typeface.MONOSPACE
            textSize = with(density) { 9.sp.toPx() }
            textAlign = Paint.Align.CENTER
        }
    }

    LaunchedEffect(Unit) {
        // 0..420ms: Frameless logo + wordmark gently appear
        launch {
            logoAlpha.animateTo(1f, tween(420, easing = FastOutSlowInEasing))
        }
        launch {
            logoScale.animateTo(1f, tween(520, easing = FastOutSlowInEasing))
        }
        delay(280L)
        // 280..1780ms: Single slow radial platinum ripple across binary matrix
        rippleProgress.animateTo(1.25f, tween(1_500, easing = LinearEasing))
        // 1780..2200ms: Smooth fade out
        overlayAlpha.animateTo(0f, tween(420, easing = FastOutSlowInEasing))
        onFinished()
    }

    Box(
        modifier = Modifier
            .fillMaxSize()
            .alpha(overlayAlpha.value)
            .background(ObsidianTokens.BgIntro),
        contentAlignment = Alignment.Center
    ) {
        Canvas(modifier = Modifier.fillMaxSize()) {
            val cellX = with(density) { 15.dp.toPx() }
            val cellY = with(density) { 16.dp.toPx() }
            val cols = (size.width / cellX).toInt() + 1
            val rows = (size.height / cellY).toInt() + 1
            val cx = size.width * 0.5f
            val cy = size.height * 0.5f
            val maxRadius = hypot(cx, cy) * 1.05f
            val progress = rippleProgress.value
            val waveRadius = progress * maxRadius
            val waveWidth = maxRadius * 0.16f

            val nativeCanvas = drawContext.canvas.nativeCanvas
            var idx = 0
            for (r in 0 until rows) {
                val py = (r + 0.5f) * cellY
                for (c in 0 until cols) {
                    val px = (c + 0.5f) * cellX
                    val i = idx % seedBits.size
                    idx++
                    val dist = hypot(px - cx, py - cy)
                    val base = baseAlphas[i]

                    val boost = if (progress > 0.001f) {
                        val delta = (dist - waveRadius) / waveWidth
                        val gaussian = exp((-delta * delta * 1.6f).toDouble()).toFloat()
                        val fadeTail = (1f - (progress / 1.25f).coerceIn(0f, 1f) * 0.35f)
                        gaussian * 0.24f * fadeTail
                    } else {
                        0f
                    }

                    val finalAlpha = (base + boost).coerceIn(0.015f, 0.28f)
                    val flipped = boost > 0.12f && abs((dist - waveRadius)) < waveWidth * 0.32f
                    val bit = if (flipped) !seedBits[i] else seedBits[i]

                    textPaint.color = android.graphics.Color.argb(
                        (finalAlpha * 255f).toInt().coerceIn(4, 255),
                        245,
                        247,
                        252
                    )
                    nativeCanvas.drawText(if (bit) "1" else "0", px, py, textPaint)
                }
            }

            // Soft radial backlight behind frameless logo
            drawCircle(
                brush = Brush.radialGradient(
                    colors = listOf(
                        Color(0x20FFFFFF),
                        Color(0x08FFFFFF),
                        Color.Transparent
                    ),
                    center = Offset(cx, cy - with(density) { 12.dp.toPx() }),
                    radius = with(density) { 112.dp.toPx() }
                ),
                radius = with(density) { 112.dp.toPx() },
                center = Offset(cx, cy - with(density) { 12.dp.toPx() })
            )
        }

        Column(
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.Center,
            modifier = Modifier
                .alpha(logoAlpha.value)
                .scale(logoScale.value)
        ) {
            Image(
                painter = painterResource(id = R.drawable.app_logo),
                contentDescription = "灵动岛",
                modifier = Modifier
                    .size(72.dp)
                    .clip(RoundedCornerShape(18.dp))
            )
            Spacer(modifier = Modifier.height(18.dp))
            Text(
                text = "灵 动 岛",
                color = ObsidianTokens.InkPrimary.copy(alpha = 0.92f),
                fontSize = 16.sp,
                fontWeight = FontWeight.Medium,
                letterSpacing = 7.sp
            )
        }
    }
}
