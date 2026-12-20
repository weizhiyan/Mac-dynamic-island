package com.zhiyan.dynamicislandremote.ui.components

import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Mic
import androidx.compose.material.icons.rounded.Stop
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.zhiyan.dynamicislandremote.ui.theme.ObsidianTokens
import kotlin.math.PI
import kotlin.math.sin

/**
 * Adaptive Liquid Aurora Voice Bar (52.dp default height, 18.dp squircle).
 * - Idle: Matte obsidian surface with subtle flowing aurora border rim
 * - Recording: Silky flowing aurora gradient fill + dual expanding halo rings + 9-bar organic equalizer
 */
@Composable
fun AuroraVoiceBar(
    isRecording: Boolean,
    isMacVoiceMode: Boolean,
    subtitleHint: String,
    onToggleRecording: () -> Unit,
    modifier: Modifier = Modifier,
    compact: Boolean = false,
    height: Dp = 52.dp
) {
    val infinite = rememberInfiniteTransition(label = "auroraVoice")
    val phase by infinite.animateFloat(
        initialValue = 0f,
        targetValue = 1f,
        animationSpec = infiniteRepeatable(
            animation = tween(durationMillis = if (isRecording) 2_200 else 5_000, easing = LinearEasing),
            repeatMode = RepeatMode.Restart
        ),
        label = "auroraPhase"
    )
    val waveClock by infinite.animateFloat(
        initialValue = 0f,
        targetValue = (2.0 * PI).toFloat(),
        animationSpec = infiniteRepeatable(
            animation = tween(durationMillis = 1_100, easing = LinearEasing),
            repeatMode = RepeatMode.Restart
        ),
        label = "voiceWave"
    )

    val borderBrush = Brush.linearGradient(
        colors = ObsidianTokens.AuroraColors.map { it.copy(alpha = if (isRecording) 0.92f else 0.48f) },
        start = Offset(phase * 600f - 200f, 0f),
        end = Offset(phase * 600f + 420f, 120f)
    )

    Box(
        modifier = modifier
            .height(height)
            .clip(ObsidianTokens.VoiceBarShape)
            .background(ObsidianTokens.SurfaceBrush)
            .border(
                width = if (isRecording) 1.2.dp else 0.85.dp,
                brush = borderBrush,
                shape = ObsidianTokens.VoiceBarShape
            )
            .clickable(onClick = onToggleRecording),
        contentAlignment = Alignment.Center
    ) {
        if (isRecording) {
            Canvas(modifier = Modifier.fillMaxSize()) {
                val shiftX = size.width * phase
                drawRect(
                    brush = Brush.linearGradient(
                        colors = listOf(
                            Color(0x4D60A5FA),
                            Color(0x52A78BFA),
                            Color(0x4DF472B6),
                            Color(0x4D38BDF8),
                            Color(0x4D60A5FA)
                        ),
                        start = Offset(shiftX - size.width, 0f),
                        end = Offset(shiftX + size.width * 0.6f, size.height)
                    )
                )
                val center = Offset(size.width * 0.5f, size.height * 0.5f)
                val r1 = (phase * size.width * 0.52f).coerceAtLeast(12f)
                val r2 = (((phase + 0.5f) % 1f) * size.width * 0.52f).coerceAtLeast(12f)
                drawCircle(
                    color = Color.White.copy(alpha = (1f - phase) * 0.16f),
                    radius = r1,
                    center = center
                )
                drawCircle(
                    color = Color.White.copy(alpha = (1f - ((phase + 0.5f) % 1f)) * 0.14f),
                    radius = r2,
                    center = center
                )
            }
        }

        Row(
            modifier = Modifier
                .fillMaxSize()
                .padding(horizontal = if (compact) 10.dp else 14.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.Center
        ) {
            if (isRecording) {
                Icon(
                    imageVector = Icons.Rounded.Stop,
                    contentDescription = "停止录音",
                    tint = ObsidianTokens.InkPrimary,
                    modifier = Modifier.size(17.dp)
                )
                Spacer(modifier = Modifier.width(if (compact) 6.dp else 9.dp))
                Canvas(
                    modifier = Modifier
                        .width(if (compact) 36.dp else 44.dp)
                        .height(20.dp)
                ) {
                    val bars = 9
                    val barW = 2.4.dp.toPx()
                    val gap = ((size.width - bars * barW) / (bars - 1)).coerceAtLeast(1f)
                    val centerIdx = (bars - 1) / 2f
                    for (i in 0 until bars) {
                        val envelope = 1f - (kotlin.math.abs(i - centerIdx) / (centerIdx + 0.8f)) * 0.55f
                        val osc = 0.5f + 0.5f * sin(waveClock + i * 0.72f + (i % 2) * 0.9f)
                        val barH = (size.height * (0.24f + osc * 0.76f * envelope)).coerceIn(4.dp.toPx(), size.height)
                        val left = i * (barW + gap)
                        val top = (size.height - barH) * 0.5f
                        drawRoundRect(
                            color = Color.White.copy(alpha = 0.92f),
                            topLeft = Offset(left, top),
                            size = androidx.compose.ui.geometry.Size(barW, barH),
                            cornerRadius = CornerRadius(barW, barW)
                        )
                    }
                }
                if (!compact) {
                    Spacer(modifier = Modifier.width(8.dp))
                    Text(
                        text = if (isMacVoiceMode) "录音中" else "聆听中",
                        color = ObsidianTokens.InkPrimary,
                        fontSize = 13.5.sp,
                        fontWeight = FontWeight.SemiBold,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis
                    )
                }
            } else {
                Icon(
                    imageVector = Icons.Rounded.Mic,
                    contentDescription = "语音输入",
                    tint = ObsidianTokens.InkPrimary,
                    modifier = Modifier.size(18.dp)
                )
                Spacer(modifier = Modifier.width(6.dp))
                Text(
                    text = "语音",
                    color = ObsidianTokens.InkPrimary,
                    fontSize = 14.sp,
                    fontWeight = FontWeight.SemiBold,
                    maxLines = 1
                )
                if (!compact && subtitleHint.isNotBlank()) {
                    Spacer(modifier = Modifier.width(5.dp))
                    Text(
                        text = "· $subtitleHint",
                        color = ObsidianTokens.InkDim,
                        fontSize = 11.5.sp,
                        fontWeight = FontWeight.Normal,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis
                    )
                }
            }
        }
    }
}
