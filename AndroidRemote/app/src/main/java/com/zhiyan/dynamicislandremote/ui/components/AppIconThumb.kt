package com.zhiyan.dynamicislandremote.ui.components

import android.graphics.BitmapFactory
import android.util.Base64
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.zhiyan.dynamicislandremote.ui.theme.ObsidianTokens

/**
 * Decodes Mac RemoteAppInfo.icon (raw PNG Base64 without data: prefix) into a Compose ImageBitmap.
 */
@Composable
fun AppIconThumb(
    name: String,
    iconBase64: String?,
    size: Dp = 36.dp,
    modifier: Modifier = Modifier
) {
    val bitmap: ImageBitmap? = remember(iconBase64) {
        if (iconBase64.isNullOrBlank()) return@remember null
        runCatching {
            val clean = iconBase64.substringAfter("base64,", iconBase64)
            val bytes = Base64.decode(clean, Base64.DEFAULT)
            BitmapFactory.decodeByteArray(bytes, 0, bytes.size)?.asImageBitmap()
        }.getOrNull()
    }

    val shape = RoundedCornerShape((size.value * 0.26f).dp)
    if (bitmap != null) {
        Image(
            bitmap = bitmap,
            contentDescription = name,
            contentScale = ContentScale.Fit,
            modifier = modifier
                .size(size)
                .clip(shape)
        )
    } else {
        Box(
            modifier = modifier
                .size(size)
                .clip(shape)
                .background(ObsidianTokens.SurfaceElevated)
                .border(0.5.dp, ObsidianTokens.RimStroke, shape),
            contentAlignment = Alignment.Center
        ) {
            Text(
                text = name.take(1).uppercase(),
                color = ObsidianTokens.InkMid,
                fontSize = (size.value * 0.38f).sp,
                fontWeight = FontWeight.SemiBold
            )
        }
    }
}
