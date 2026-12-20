package com.zhiyan.dynamicislandremote.ui.components

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.spring
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutVertically
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.Send
import androidx.compose.material.icons.rounded.Close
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
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.zhiyan.dynamicislandremote.data.AINoticeMessage
import com.zhiyan.dynamicislandremote.ui.theme.ObsidianTokens

/**
 * Foreground spring-animated mini Dynamic Island capsule for incoming AI notices.
 */
@Composable
fun InlineNoticeIsland(
    notice: AINoticeMessage?,
    onConfirm: (AINoticeMessage) -> Unit,
    onFocus: (AINoticeMessage) -> Unit,
    onReply: (AINoticeMessage, String) -> Unit,
    onDismiss: (AINoticeMessage) -> Unit,
    modifier: Modifier = Modifier
) {
    var showReplyInput by remember(notice?.id) { mutableStateOf(false) }
    var replyDraft by remember(notice?.id) { mutableStateOf("") }

    AnimatedVisibility(
        visible = notice != null,
        enter = slideInVertically(
            initialOffsetY = { -it },
            animationSpec = spring(dampingRatio = 0.78f, stiffness = Spring.StiffnessMediumLow)
        ) + fadeIn(),
        exit = slideOutVertically(targetOffsetY = { -it }) + fadeOut(),
        modifier = modifier
    ) {
        if (notice != null) {
            val badgeColor = when (notice.kind) {
                "confirm" -> ObsidianTokens.SemanticOk
                "question" -> ObsidianTokens.SemanticWarn
                else -> ObsidianTokens.InkMid
            }
            val badgeLabel = when (notice.kind) {
                "confirm" -> "授权"
                "question" -> "询问"
                "done" -> "完成"
                else -> "通知"
            }

            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(22.dp))
                    .background(Color(0xF5111216))
                    .border(0.5.dp, ObsidianTokens.ActiveStroke, RoundedCornerShape(22.dp))
                    .padding(horizontal = 14.dp, vertical = 12.dp)
            ) {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Box(
                        modifier = Modifier
                            .size(7.dp)
                            .clip(CircleShape)
                            .background(badgeColor)
                    )
                    Spacer(modifier = Modifier.width(6.dp))
                    Text(
                        text = badgeLabel,
                        color = badgeColor,
                        fontSize = 11.sp,
                        fontWeight = FontWeight.SemiBold
                    )
                    if (!notice.appName.isNullOrBlank()) {
                        Text(
                            text = " · ${notice.appName}",
                            color = ObsidianTokens.InkDim,
                            fontSize = 11.sp,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                            modifier = Modifier.weight(1f)
                        )
                    } else {
                        Spacer(modifier = Modifier.weight(1f))
                    }
                    Icon(
                        imageVector = Icons.Rounded.Close,
                        contentDescription = "关闭",
                        tint = ObsidianTokens.InkDim,
                        modifier = Modifier
                            .size(18.dp)
                            .clickable { onDismiss(notice) }
                    )
                }

                Spacer(modifier = Modifier.height(6.dp))
                Text(
                    text = notice.title.ifBlank { notice.body },
                    color = ObsidianTokens.InkPrimary,
                    fontSize = 13.sp,
                    fontWeight = FontWeight.SemiBold,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis
                )
                if (notice.body.isNotBlank() && notice.body != notice.title) {
                    Spacer(modifier = Modifier.height(2.dp))
                    Text(
                        text = notice.body,
                        color = ObsidianTokens.InkMid,
                        fontSize = 12.sp,
                        maxLines = 2,
                        overflow = TextOverflow.Ellipsis
                    )
                }

                Spacer(modifier = Modifier.height(10.dp))
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.spacedBy(8.dp)
                ) {
                    when (notice.kind) {
                        "confirm" -> {
                            IslandActionChip(
                                text = "同意",
                                emphasized = true,
                                modifier = Modifier.weight(1f),
                                onClick = { onConfirm(notice) }
                            )
                            IslandActionChip(
                                text = "Mac 查看",
                                emphasized = false,
                                modifier = Modifier.weight(1f),
                                onClick = { onFocus(notice) }
                            )
                        }
                        "question" -> {
                            IslandActionChip(
                                text = if (showReplyInput) "收起回复" else "快捷回复",
                                emphasized = true,
                                modifier = Modifier.weight(1f),
                                onClick = { showReplyInput = !showReplyInput }
                            )
                            IslandActionChip(
                                text = "Mac 查看",
                                emphasized = false,
                                modifier = Modifier.weight(1f),
                                onClick = { onFocus(notice) }
                            )
                        }
                        else -> {
                            IslandActionChip(
                                text = "在 Mac 查看",
                                emphasized = false,
                                modifier = Modifier.weight(1f),
                                onClick = { onFocus(notice) }
                            )
                        }
                    }
                }

                if (showReplyInput) {
                    Spacer(modifier = Modifier.height(8.dp))
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .clip(RoundedCornerShape(14.dp))
                            .background(Color(0xFF0A0B0E))
                            .border(0.5.dp, ObsidianTokens.RimStroke, RoundedCornerShape(14.dp))
                            .padding(horizontal = 12.dp, vertical = 8.dp),
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        BasicTextField(
                            value = replyDraft,
                            onValueChange = { replyDraft = it },
                            textStyle = TextStyle(color = ObsidianTokens.InkPrimary, fontSize = 13.sp),
                            cursorBrush = SolidColor(ObsidianTokens.InkPrimary),
                            modifier = Modifier.weight(1f),
                            decorationBox = { inner ->
                                if (replyDraft.isEmpty()) {
                                    Text("输入回复并发送…", color = ObsidianTokens.InkDim, fontSize = 13.sp)
                                }
                                inner()
                            }
                        )
                        Spacer(modifier = Modifier.width(8.dp))
                        Icon(
                            imageVector = Icons.AutoMirrored.Rounded.Send,
                            contentDescription = "发送",
                            tint = if (replyDraft.isBlank()) ObsidianTokens.InkDim else ObsidianTokens.InkPrimary,
                            modifier = Modifier
                                .size(18.dp)
                                .clickable(enabled = replyDraft.isNotBlank()) {
                                    onReply(notice, replyDraft.trim())
                                    replyDraft = ""
                                    showReplyInput = false
                                }
                        )
                    }
                }
            }
        }
    }
}

@Composable
private fun IslandActionChip(
    text: String,
    emphasized: Boolean,
    onClick: () -> Unit,
    modifier: Modifier = Modifier
) {
    Box(
        modifier = modifier
            .height(34.dp)
            .clip(RoundedCornerShape(12.dp))
            .background(if (emphasized) ObsidianTokens.SmokedPlatinumBrush else ObsidianTokens.SurfaceBrush)
            .border(
                0.5.dp,
                if (emphasized) ObsidianTokens.ActiveStroke else ObsidianTokens.RimStroke,
                RoundedCornerShape(12.dp)
            )
            .clickable(onClick = onClick),
        contentAlignment = Alignment.Center
    ) {
        Text(
            text = text,
            color = if (emphasized) ObsidianTokens.InkPrimary else ObsidianTokens.InkMid,
            fontSize = 12.sp,
            fontWeight = FontWeight.SemiBold
        )
    }
}
