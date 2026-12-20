package com.zhiyan.dynamicislandremote.notification

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import androidx.core.app.RemoteInput
import com.zhiyan.dynamicislandremote.network.RemoteSessionHub

/**
 * Handles AI notification bar actions completely silently in background without opening the Activity.
 * - 「同意」: sends aiNoticeAction(confirm) and updates notification text to "正在后台点击同意…"
 * - 「Mac 查看」: sends aiNoticeAction(focus) and dismisses notification
 * - 「忽略」: sends aiNoticeAction(dismiss) and cancels notification
 * - 「快捷回复」: reads RemoteInput text and sends text(appId, submit=true) then cancels notification
 */
class AINoticeActionReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val noticeId = intent.getStringExtra(AINotificationEngine.EXTRA_NOTICE_ID)
        val appName = intent.getStringExtra(AINotificationEngine.EXTRA_APP_NAME)
        val notifId = intent.getIntExtra(AINotificationEngine.EXTRA_NOTIF_INT_ID, -1)

        val hub = RemoteSessionHub.get(context)

        when (intent.action) {
            AINotificationEngine.ACTION_AI_CONFIRM -> {
                if (notifId > 0) {
                    hub.notificationEngine.updateConfirmingState(notifId, "正在后台点击同意…")
                }
                hub.sendAINoticeAction(action = "confirm", noticeId = noticeId, appId = appName)
            }

            AINotificationEngine.ACTION_AI_FOCUS -> {
                hub.sendAINoticeAction(action = "focus", noticeId = noticeId, appId = appName)
                if (notifId > 0) hub.notificationEngine.dismissNoticeByIntId(notifId)
            }

            AINotificationEngine.ACTION_AI_DISMISS -> {
                hub.sendAINoticeAction(action = "dismiss", noticeId = noticeId, appId = appName)
                if (notifId > 0) hub.notificationEngine.dismissNoticeByIntId(notifId)
            }

            AINotificationEngine.ACTION_AI_REPLY -> {
                val replyText = RemoteInput.getResultsFromIntent(intent)
                    ?.getCharSequence(AINotificationEngine.KEY_REMOTE_REPLY)
                    ?.toString()
                    ?.trim()
                if (!replyText.isNullOrEmpty()) {
                    hub.sendQuickReply(text = replyText, appName = appName)
                    if (notifId > 0) hub.notificationEngine.dismissNoticeByIntId(notifId)
                }
            }
        }
    }
}
