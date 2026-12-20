package com.zhiyan.dynamicislandremote.data

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import okio.ByteString
import okio.ByteString.Companion.toByteString
import java.nio.ByteBuffer
import java.nio.ByteOrder

/**
 * Zero-GC 9-byte little-endian binary protocol encoder & 0x10 JPEG frame decoder.
 * Matches Mac MobileRemoteBinaryMessage byte-for-byte:
 * - Byte 0: 0x01 (move) | 0x02 (scroll)
 * - Bytes 1..4: Float32 LE (dx, |dx| <= 10000)
 * - Bytes 5..8: Float32 LE (dy, |dy| <= 10000)
 */
class BinaryCodec {
    companion object {
        const val TYPE_MOVE: Byte = 0x01
        const val TYPE_SCROLL: Byte = 0x02
        const val TYPE_SCREEN_JPEG: Byte = 0x10
        private const val MAX_DELTA = 10_000f

        fun decodeScreenFrame(bytes: ByteArray): Bitmap? {
            if (bytes.size <= 1 || bytes[0] != TYPE_SCREEN_JPEG) return null
            return try {
                BitmapFactory.decodeByteArray(bytes, 1, bytes.size - 1)
            } catch (_: Throwable) {
                null
            }
        }
    }

    private val scratch = ByteArray(9)
    private val buffer: ByteBuffer = ByteBuffer.wrap(scratch).order(ByteOrder.LITTLE_ENDIAN)

    @Synchronized
    fun encodeMove(dx: Float, dy: Float): ByteString {
        return encode(TYPE_MOVE, dx, dy)
    }

    @Synchronized
    fun encodeScroll(dx: Float, dy: Float): ByteString {
        return encode(TYPE_SCROLL, dx, dy)
    }

    private fun encode(type: Byte, x: Float, y: Float): ByteString {
        val safeX = if (x.isFinite()) x.coerceIn(-MAX_DELTA, MAX_DELTA) else 0f
        val safeY = if (y.isFinite()) y.coerceIn(-MAX_DELTA, MAX_DELTA) else 0f
        buffer.clear()
        buffer.put(type)
        buffer.putFloat(safeX)
        buffer.putFloat(safeY)
        return scratch.toByteString(0, 9)
    }
}
