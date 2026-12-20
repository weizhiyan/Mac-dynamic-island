package com.zhiyan.dynamicislandremote.ui.components

import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.core.spring
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.DesktopMac
import androidx.compose.material.icons.rounded.GridView
import androidx.compose.material.icons.rounded.NearMe
import androidx.compose.material.icons.rounded.Settings
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.zhiyan.dynamicislandremote.data.MainTab
import com.zhiyan.dynamicislandremote.ui.theme.ObsidianTokens

private fun tabIcon(tab: MainTab): ImageVector = when (tab) {
    MainTab.TOUCHPAD -> Icons.Rounded.NearMe
    MainTab.CONTROL -> Icons.Rounded.GridView
    MainTab.SCREEN -> Icons.Rounded.DesktopMac
}

/**
 * Portrait bottom floating Dock:
 * - Left 54.dp frosted charcoal pill (24.dp squircle) with 3 equal tabs (solid icon + 2-char horizontal label)
 *   and spring-animated Smoked Platinum active pill
 * - 10.dp gap + Right standalone 54x54.dp (22.dp squircle) icon-only gear button
 */
@Composable
fun FloatingBottomDock(
    selectedTab: MainTab,
    leftHanded: Boolean,
    onSelectTab: (MainTab) -> Unit,
    onOpenSettings: () -> Unit,
    modifier: Modifier = Modifier
) {
    val tabs = MainTab.entries
    val selectedIndex = tabs.indexOf(selectedTab).coerceAtLeast(0)

    Row(
        modifier = modifier.fillMaxWidth(),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(10.dp)
    ) {
        if (leftHanded) {
            SettingsStandaloneButton(onClick = onOpenSettings)
        }

        BoxWithConstraints(
            modifier = Modifier
                .weight(1f)
                .height(54.dp)
                .clip(ObsidianTokens.DockShape)
                .background(ObsidianTokens.DockGlass)
                .border(0.5.dp, ObsidianTokens.RimBrush, ObsidianTokens.DockShape)
                .padding(4.dp)
        ) {
            val segmentWidth = maxWidth / tabs.size
            val indicatorOffset by animateDpAsState(
                targetValue = segmentWidth * selectedIndex,
                animationSpec = spring(
                    dampingRatio = 0.78f,
                    stiffness = Spring.StiffnessMediumLow
                ),
                label = "dockIndicator"
            )

            // Spring-animated Smoked Platinum active indicator
            Box(
                modifier = Modifier
                    .offset(x = indicatorOffset)
                    .width(segmentWidth)
                    .fillMaxHeight()
                    .clip(RoundedCornerShape(20.dp))
                    .background(ObsidianTokens.SmokedPlatinumBrush)
                    .border(
                        width = 0.5.dp,
                        brush = Brush.verticalGradient(
                            listOf(ObsidianTokens.ActiveStroke, ObsidianTokens.RimStroke)
                        ),
                        shape = RoundedCornerShape(20.dp)
                    )
            )

            Row(modifier = Modifier.fillMaxWidth().fillMaxHeight()) {
                tabs.forEach { tab ->
                    val isSelected = tab == selectedTab
                    val tint = if (isSelected) ObsidianTokens.InkPrimary else ObsidianTokens.InkDim
                    Row(
                        modifier = Modifier
                            .weight(1f)
                            .fillMaxHeight()
                            .clip(RoundedCornerShape(20.dp))
                            .clickable(
                                interactionSource = remember { MutableInteractionSource() },
                                indication = null
                            ) { onSelectTab(tab) },
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.Center
                    ) {
                        Icon(
                            imageVector = tabIcon(tab),
                            contentDescription = tab.label,
                            tint = tint,
                            modifier = Modifier.size(18.dp)
                        )
                        Spacer(modifier = Modifier.width(5.dp))
                        Text(
                            text = tab.label,
                            color = tint,
                            fontSize = 13.sp,
                            fontWeight = if (isSelected) FontWeight.SemiBold else FontWeight.Medium,
                            maxLines = 1
                        )
                    }
                }
            }
        }

        if (!leftHanded) {
            SettingsStandaloneButton(onClick = onOpenSettings)
        }
    }
}

/**
 * Landscape / Tablet vertical side rail Dock.
 */
@Composable
fun SideRailDock(
    selectedTab: MainTab,
    onSelectTab: (MainTab) -> Unit,
    onOpenSettings: () -> Unit,
    modifier: Modifier = Modifier
) {
    val tabs = MainTab.entries
    Column(
        modifier = modifier
            .width(72.dp)
            .fillMaxHeight(),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.SpaceBetween
    ) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .clip(ObsidianTokens.DockShape)
                .background(ObsidianTokens.DockGlass)
                .border(0.5.dp, ObsidianTokens.RimBrush, ObsidianTokens.DockShape)
                .padding(6.dp),
            verticalArrangement = Arrangement.spacedBy(6.dp),
            horizontalAlignment = Alignment.CenterHorizontally
        ) {
            tabs.forEach { tab ->
                val isSelected = tab == selectedTab
                val tint = if (isSelected) ObsidianTokens.InkPrimary else ObsidianTokens.InkDim
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .height(58.dp)
                        .clip(RoundedCornerShape(18.dp))
                        .then(
                            if (isSelected) {
                                Modifier
                                    .background(ObsidianTokens.SmokedPlatinumBrush)
                                    .border(0.5.dp, ObsidianTokens.ActiveStroke, RoundedCornerShape(18.dp))
                            } else {
                                Modifier
                            }
                        )
                        .clickable { onSelectTab(tab) },
                    horizontalAlignment = Alignment.CenterHorizontally,
                    verticalArrangement = Arrangement.Center
                ) {
                    Icon(
                        imageVector = tabIcon(tab),
                        contentDescription = tab.label,
                        tint = tint,
                        modifier = Modifier.size(20.dp)
                    )
                    Spacer(modifier = Modifier.height(3.dp))
                    Text(
                        text = tab.label,
                        color = tint,
                        fontSize = 11.sp,
                        fontWeight = if (isSelected) FontWeight.SemiBold else FontWeight.Medium
                    )
                }
            }
        }

        SettingsStandaloneButton(onClick = onOpenSettings)
    }
}

@Composable
private fun SettingsStandaloneButton(onClick: () -> Unit) {
    Box(
        modifier = Modifier
            .size(54.dp)
            .clip(ObsidianTokens.SettingsKeyShape)
            .background(ObsidianTokens.DockGlass)
            .border(0.5.dp, ObsidianTokens.RimBrush, ObsidianTokens.SettingsKeyShape)
            .clickable(onClick = onClick),
        contentAlignment = Alignment.Center
    ) {
        Icon(
            imageVector = Icons.Rounded.Settings,
            contentDescription = "设置",
            tint = ObsidianTokens.InkMid,
            modifier = Modifier.size(22.dp)
        )
    }
}
