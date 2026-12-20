package com.zhiyan.dynamicislandremote.notification

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import androidx.core.app.ActivityCompat
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.app.RemoteInput
import com.zhiyan.dynamicislandremote.MainActivity
import com.zhiyan.dynamicislandremote.R
import com.zhiyan.dynamicislandremote.data.AINoticeMessage
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import java.util.concurrent.ConcurrentHashMap

/**
 * 3-tier native Android AI Notification Engine + differentiated linear-motor vibration patterns:
 * - confirm: IMPORTANCE_HIGH Heads-up + crisp dual pulse [0,32,68,52] / [0,210,0,255] + direct background 「同意」/「Mac 查看」/「忽略」
 * - question: IMPORTANCE_HIGH Heads-up + warm triple tap [0,22,55,22,55,36] / [0,150,0,175,0,210] + RemoteInput 「快捷回复」/「打开遥控」
 * - done: IMPORTANCE_DEFAULT + gentle single tap [0,18] / [0,115] + auto-cancel after 4.5s
 */
class AINotificationEngine(
    private val context: Context,
    private val scope: CoroutineScope
) {
    companion object {
        const val CHANNEL_SERVICE = "remote_bg_service"
        const val CHANNEL_AI_CONFIRM = "ai_confirm"
        const val CHANNEL_AI_QUESTION = "ai_question"
        const val CHANNEL_AI_DONE = "ai_done"

        const val NOTIF_ID_SERVICE = 1001
        const val KEY_REMOTE_REPLY = "key_ai_quick_reply"

        const val ACTION_AI_CONFIRM = "com.zhiyan.dynamicislandremote.ACTION_AI_CONFIRM"
        const val ACTION_AI_FOCUS = "com.zhiyan.dynamicislandremote.ACTION_AI_FOCUS"
        const val ACTION_AI_DISMISS = "com.zhiyan.dynamicislandremote.ACTION_AI_DISMISS"
        const val ACTION_AI_REPLY = "com.zhiyan.dynamicislandremote.ACTION_AI_REPLY"

        const val EXTRA_NOTICE_ID = "extra_notice_id"
        const val EXTRA_APP_NAME = "extra_app_name"
        const val EXTRA_NOTIF_INT_ID = "extra_notif_int_id"
        const val EXTRA_OPEN_VIBE = "extra_open_vibe"
    }

    private val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
    private val autoCancelJobs = ConcurrentHashMap<Int, Job>()
    private val activeNoticeIds = ConcurrentHashMap<String, Int>()

    init {
        ensureChannels()
    }

    fun ensureChannels() {
        val serviceChannel = NotificationChannel(
            CHANNEL_SERVICE,
            "后台连接常驻",
            NotificationManager.IMPORTANCE_MIN
        ).apply {
            description = "保持与 Mac 灵动岛的极轻量局域网连接以接收 AI 通知"
            setShowBadge(false)
            enableVibration(false)
            setSound(null, null)
        }

        val confirmChannel = NotificationChannel(
            CHANNEL_AI_CONFIRM,
            "AI 授权确认",
            NotificationManager.IMPORTANCE_HIGH
        ).apply {
            description = "Mac 上 AI 需要你点击同意或授权时弹出顶部横幅提醒"
            lockscreenVisibility = Notification.VISIBILITY_PUBLIC
            enableVibration(false) // Handled by custom precision waveform vibrator
        }

        val questionChannel = NotificationChannel(
            CHANNEL_AI_QUESTION,
            "AI 提问与回复",
            NotificationManager.IMPORTANCE_HIGH
        ).apply {
            description = "Mac 上 AI 向你提问时弹出，支持通知栏直接快捷回复"
            lockscreenVisibility = Notification.VISIBILITY_PUBLIC
            enableVibration(false)
        }

        val doneChannel = NotificationChannel(
            CHANNEL_AI_DONE,
            "AI 任务完成",
            NotificationManager.IMPORTANCE_DEFAULT
        ).apply {
            description = "AI 任务执行完成时的轻柔提示"
            lockscreenVisibility = Notification.VISIBILITY_PUBLIC
            enableVibration(false)
        }

        manager.createNotificationChannels(
            listOf(serviceChannel, confirmChannel, questionChannel, doneChannel)
        )
    }

    fun buildServiceNotification(statusText: String): Notification {
        val openIntent = PendingIntent.getActivity(
            context,
            0,
            Intent(context, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
            },
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        return NotificationCompat.Builder(context, CHANNEL_SERVICE)
            .setSmallIcon(R.drawable.app_logo)
            .setContentTitle("灵动岛遥控")
            .setContentText(statusText)
            .setOngoing(true)
            .setSilent(true)
            .setPriority(NotificationCompat.PRIORITY_MIN)
            .setContentIntent(openIntent)
            .build()
    }

    fun showBackgroundAINotice(notice: AINoticeMessage, vibrate: Boolean) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            ActivityCompat.checkSelfPermission(context, Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
        ) {
            return
        }

        val notifId = notifIdFor(notice.id)
        activeNoticeIds[notice.id] = notifId
        autoCancelJobs.remove(notifId)?.cancel()

        val appBadge = notice.appName?.takeIf { it.isNotBlank() }?.let { " · $it" }.orEmpty()
        val channelId = when (notice.kind) {
            "confirm" -> CHANNEL_AI_CONFIRM
            "question" -> CHANNEL_AI_QUESTION
            else -> CHANNEL_AI_DONE
        }
        val titlePrefix = when (notice.kind) {
            "confirm" -> "需要授权$appBadge"
            "question" -> "AI 询问$appBadge"
            "done" -> "已完成$appBadge"
            else -> "AI 通知$appBadge"
        }

        val builder = NotificationCompat.Builder(context, channelId)
            .setSmallIcon(R.drawable.app_logo)
            .setContentTitle(notice.title.ifBlank { titlePrefix })
            .setSubText(titlePrefix)
            .setContentText(notice.body)
            .setStyle(NotificationCompat.BigTextStyle().bigText(notice.body))
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setCategory(
                if (notice.kind == "confirm" || notice.kind == "question") {
                    NotificationCompat.CATEGORY_MESSAGE
                } else {
                    NotificationCompat.CATEGORY_STATUS
                }
            )
            .setPriority(
                if (notice.kind == "confirm" || notice.kind == "question") {
                    NotificationCompat.PRIORITY_HIGH
                } else {
                    NotificationCompat.PRIORITY_DEFAULT
                }
            )
            .setAutoCancel(true)

        when (notice.kind) {
            "confirm" -> {
                builder.addAction(
                    0,
                    "同意",
                    actionBroadcast(ACTION_AI_CONFIRM, notice, notifId, reqOffset = 1)
                )
                builder.addAction(
                    0,
                    "Mac 查看",
                    actionBroadcast(ACTION_AI_FOCUS, notice, notifId, reqOffset = 2)
                )
                builder.addAction(
                    0,
                    "忽略",
                    actionBroadcast(ACTION_AI_DISMISS, notice, notifId, reqOffset = 3)
                )
                builder.setContentIntent(openAppIntent(openVibe = true, reqCode = notifId))
            }

            "question" -> {
                val remoteInput = RemoteInput.Builder(KEY_REMOTE_REPLY)
                    .setLabel("输入或语音回复 AI…")
                    .build()
                val replyPendingIntent = PendingIntent.getBroadcast(
                    context,
                    notifId + 11,
                    Intent(context, AINoticeActionReceiver::class.java).apply {
                        action = ACTION_AI_REPLY
                        putExtra(EXTRA_NOTICE_ID, notice.id)
                        putExtra(EXTRA_APP_NAME, notice.appName)
                        putExtra(EXTRA_NOTIF_INT_ID, notifId)
                    },
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_MUTABLE
                )
                val replyAction = NotificationCompat.Action.Builder(0, "快捷回复", replyPendingIntent)
                    .addRemoteInput(remoteInput)
                    .setAllowGeneratedReplies(true)
                    .build()
                builder.addAction(replyAction)
                builder.addAction(0, "打开遥控", openAppIntent(openVibe = true, reqCode = notifId + 12))
                builder.setContentIntent(openAppIntent(openVibe = true, reqCode = notifId))
            }

            else -> {
                builder.setContentIntent(actionBroadcast(ACTION_AI_FOCUS, notice, notifId, reqOffset = 4))
            }
        }

        NotificationManagerCompat.from(context).notify(notifId, builder.build())

        if (vibrate) {
            vibrateForKind(notice.kind)
        }

        if (notice.kind == "done" || notice.kind == "info") {
            autoCancelJobs[notifId] = scope.launch(Dispatchers.Main) {
                delay(4_500L)
                manager.cancel(notifId)
                activeNoticeIds.remove(notice.id)
                autoCancelJobs.remove(notifId)
            }
        }
    }

    fun updateConfirmingState(notifId: Int, text: String) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            ActivityCompat.checkSelfPermission(context, Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
        ) {
            return
        }
        val notif = NotificationCompat.Builder(context, CHANNEL_AI_CONFIRM)
            .setSmallIcon(R.drawable.app_logo)
            .setContentTitle("灵动岛 AI 授权")
            .setContentText(text)
            .setSilent(true)
            .setAutoCancel(true)
            .build()
        NotificationManagerCompat.from(context).notify(notifId, notif)
    }

    fun onConfirmResultSuccess(vibrate: Boolean) {
        if (vibrate) {
            vibrateWaveform(longArrayOf(0, 14), intArrayOf(0, 140))
        }
        scope.launch(Dispatchers.Main) {
            delay(600L)
            dismissAllAINotices()
        }
    }

    fun dismissNotice(noticeId: String?) {
        if (noticeId.isNullOrBlank()) {
            dismissAllAINotices()
            return
        }
        val notifId = activeNoticeIds.remove(noticeId) ?: notifIdFor(noticeId)
        autoCancelJobs.remove(notifId)?.cancel()
        manager.cancel(notifId)
    }

    fun dismissNoticeByIntId(notifId: Int) {
        autoCancelJobs.remove(notifId)?.cancel()
        manager.cancel(notifId)
    }

    fun dismissAllAINotices() {
        val ids = activeNoticeIds.values.toList()
        activeNoticeIds.clear()
        ids.forEach { id ->
            autoCancelJobs.remove(id)?.cancel()
            manager.cancel(id)
        }
    }

    fun vibrateForKind(kind: String) {
        when (kind) {
            "confirm" -> vibrateWaveform(
                timings = longArrayOf(0, 32, 68, 52),
                amplitudes = intArrayOf(0, 210, 0, 255)
            )
            "question" -> vibrateWaveform(
                timings = longArrayOf(0, 22, 55, 22, 55, 36),
                amplitudes = intArrayOf(0, 150, 0, 175, 0, 210)
            )
            else -> vibrateWaveform(
                timings = longArrayOf(0, 18),
                amplitudes = intArrayOf(0, 115)
            )
        }
    }

    private fun vibrateWaveform(timings: LongArray, amplitudes: IntArray) {
        val vibrator = getVibrator() ?: return
        if (!vibrator.hasVibrator()) return
        runCatching {
            val effect = if (vibrator.hasAmplitudeControl()) {
                VibrationEffect.createWaveform(timings, amplitudes, -1)
            } else {
                VibrationEffect.createWaveform(timings, -1)
            }
            vibrator.vibrate(effect)
        }
    }

    @Suppress("DEPRECATION")
    private fun getVibrator(): Vibrator? {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            (context.getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as? VibratorManager)?.defaultVibrator
        } else {
            context.getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator
        }
    }

    private fun actionBroadcast(
        action: String,
        notice: AINoticeMessage,
        notifId: Int,
        reqOffset: Int
    ): PendingIntent {
        val intent = Intent(context, AINoticeActionReceiver::class.java).apply {
            this.action = action
            putExtra(EXTRA_NOTICE_ID, notice.id)
            putExtra(EXTRA_APP_NAME, notice.appName)
            putExtra(EXTRA_NOTIF_INT_ID, notifId)
        }
        return PendingIntent.getBroadcast(
            context,
            notifId + reqOffset,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
    }

    private fun openAppIntent(openVibe: Boolean, reqCode: Int): PendingIntent {
        val intent = Intent(context, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
            putExtra(EXTRA_OPEN_VIBE, openVibe)
        }
        return PendingIntent.getActivity(
            context,
            reqCode,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
    }

    private fun notifIdFor(noticeId: String): Int = 2000 + (noticeId.hashCode() and 0x0FFF)
}
