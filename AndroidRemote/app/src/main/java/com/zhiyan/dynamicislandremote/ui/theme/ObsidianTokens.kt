package com.zhiyan.dynamicislandremote.ui.theme

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.darkColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp

/**
 * Obsidian Studio Design System — 100% matched to Mac Dynamic Island mobile remote spec.
 */
object ObsidianTokens {
    val BgCanvas = Color(0xFF050507)
    val BgIntro = Color(0xFF040406)
    val TouchpadSurface = Color(0xFF08090C)

    val SurfaceTop = Color(0xFF141519)
    val SurfaceBottom = Color(0xFF0D0E11)
    val SurfaceElevated = Color(0xFF181A20)
    val DockGlass = Color(0xE80A0B0E)

    val RimStroke = Color(0x17FFFFFF)       // 9% white
    val RimHighlight = Color(0x24FFFFFF)    // 14% white
    val ActiveStroke = Color(0x3DFFFFFF)    // 24% white

    // Smoked Platinum Active State (strictly no glaring solid white blocks)
    val SmokedPlatinumTop = Color(0x2EFFFFFF)    // 18% white
    val SmokedPlatinumBottom = Color(0x1AFFFFFF) // 10% white

    val InkPrimary = Color(0xFFFFFFFF)
    val InkMid = Color(0xBDFFFFFF)          // 74% white
    val InkDim = Color(0x70FFFFFF)          // 44% white
    val InkMuted = Color(0x52FFFFFF)        // 32% white

    val SemanticOk = Color(0xFF34D399)
    val SemanticWarn = Color(0xFFF8DFA6)
    val SemanticStop = Color(0xFFF87171)

    // Strictly reserved for Voice Bar & active voice recording aura
    val AuroraColors = listOf(
        Color(0xFF60A5FA),
        Color(0xFFA78BFA),
        Color(0xFFF472B6),
        Color(0xFF38BDF8),
        Color(0xFF60A5FA)
    )

    // Apple continuous squircle radii
    val RadiusCard: Dp = 24.dp
    val RadiusButton: Dp = 17.dp
    val RadiusDock: Dp = 24.dp
    val RadiusSettingsKey: Dp = 22.dp
    val RadiusVoiceBar: Dp = 18.dp

    val CardShape: Shape = RoundedCornerShape(RadiusCard)
    val ButtonShape: Shape = RoundedCornerShape(RadiusButton)
    val DockShape: Shape = RoundedCornerShape(RadiusDock)
    val SettingsKeyShape: Shape = RoundedCornerShape(RadiusSettingsKey)
    val VoiceBarShape: Shape = RoundedCornerShape(RadiusVoiceBar)

    val SurfaceBrush: Brush = Brush.verticalGradient(listOf(SurfaceTop, SurfaceBottom))
    val RimBrush: Brush = Brush.verticalGradient(listOf(RimHighlight, RimStroke))
    val SmokedPlatinumBrush: Brush = Brush.verticalGradient(listOf(SmokedPlatinumTop, SmokedPlatinumBottom))
    val CanvasAmbientBrush: Brush = Brush.verticalGradient(
        colorStops = arrayOf(
            0.0f to Color(0x0DFFFFFF), // 5% soft studio overhead glow
            0.22f to Color(0x00050507),
            1.0f to Color(0x00050507)
        )
    )
}

fun Modifier.obsidianSurface(
    shape: Shape = ObsidianTokens.CardShape,
    active: Boolean = false
): Modifier = this
    .clip(shape)
    .background(if (active) ObsidianTokens.SmokedPlatinumBrush else ObsidianTokens.SurfaceBrush)
    .border(
        width = 0.5.dp,
        brush = if (active) {
            Brush.verticalGradient(listOf(ObsidianTokens.ActiveStroke, ObsidianTokens.RimStroke))
        } else {
            ObsidianTokens.RimBrush
        },
        shape = shape
    )

private val ObsidianColorScheme = darkColorScheme(
    primary = ObsidianTokens.InkPrimary,
    onPrimary = ObsidianTokens.BgCanvas,
    background = ObsidianTokens.BgCanvas,
    onBackground = ObsidianTokens.InkPrimary,
    surface = ObsidianTokens.SurfaceBottom,
    onSurface = ObsidianTokens.InkPrimary,
    surfaceVariant = ObsidianTokens.SurfaceTop,
    onSurfaceVariant = ObsidianTokens.InkMid,
    outline = ObsidianTokens.RimStroke,
    error = ObsidianTokens.SemanticStop
)

@Composable
fun ObsidianTheme(content: @Composable () -> Unit) {
    MaterialTheme(
        colorScheme = ObsidianColorScheme,
        content = content
    )
}
