package com.zhiyan.dynamicislandremote.input

import android.content.Context
import android.os.Build
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager

/**
 * Crisp linear-motor haptic controller prioritizing API 30+ PRIMITIVE_TICK / PRIMITIVE_CLICK.
 */
class HapticsController(context: Context) {
    private val appContext = context.applicationContext

    @Suppress("DEPRECATION")
    private val vibrator: Vibrator? = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
        (appContext.getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as? VibratorManager)?.defaultVibrator
    } else {
        appContext.getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator
    }

    fun tick(enabled: Boolean = true, scale: Float = 0.45f) {
        if (!enabled) return
        val v = vibrator?.takeIf { it.hasVibrator() } ?: return
        runCatching {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                val composition = VibrationEffect.startComposition()
                    .addPrimitive(VibrationEffect.Composition.PRIMITIVE_TICK, scale.coerceIn(0.15f, 1f))
                    .compose()
                v.vibrate(composition)
            } else {
                v.vibrate(VibrationEffect.createOneShot(7, 75))
            }
        }
    }

    fun click(enabled: Boolean = true, scale: Float = 0.65f) {
        if (!enabled) return
        val v = vibrator?.takeIf { it.hasVibrator() } ?: return
        runCatching {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                val composition = VibrationEffect.startComposition()
                    .addPrimitive(VibrationEffect.Composition.PRIMITIVE_CLICK, scale.coerceIn(0.2f, 1f))
                    .compose()
                v.vibrate(composition)
            } else {
                v.vibrate(VibrationEffect.createOneShot(10, 115))
            }
        }
    }

    fun heavy(enabled: Boolean = true) {
        if (!enabled) return
        val v = vibrator?.takeIf { it.hasVibrator() } ?: return
        runCatching {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                val composition = VibrationEffect.startComposition()
                    .addPrimitive(VibrationEffect.Composition.PRIMITIVE_CLICK, 0.85f)
                    .compose()
                v.vibrate(composition)
            } else {
                v.vibrate(VibrationEffect.createOneShot(14, 175))
            }
        }
    }
}
