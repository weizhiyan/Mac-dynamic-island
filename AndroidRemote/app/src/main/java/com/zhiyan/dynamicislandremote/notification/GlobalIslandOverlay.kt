package com.zhiyan.dynamicislandremote.notification

import android.annotation.SuppressLint
import android.content.Context
import android.content.Intent
import android.graphics.Color
import android.graphics.PixelFormat
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import android.text.TextUtils
import android.util.TypedValue
import android.view.Gravity
import android.view.MotionEvent
import android.view.View
import android.view.WindowManager
import android.view.animation.DecelerateInterpolator
import android.view.animation.OvershootInterpolator
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.TextView
import com.zhiyan.dynamicislandremote.MainActivity
import com.zhiyan.dynamicislandremote.data.AINoticeMessage
import kotlin.math.abs

/**
 * System-wide floating pure-black Dynamic Island overlay rendered via WindowManager
 * (TYPE_APPLICATION_OVERLAY). Appears over any app on Mac `aiNotice`, supports swipe-to-dismiss,
 * direct background 「同意」 without switching apps, and graceful fallback when permission is absent.
 */
class GlobalIslandOverlay(
    private val context: Context,
    private val onConfirm: (AINoticeMessage) -> Unit,
    private val onFocusOrReply: (AINoticeMessage) -> Unit,
    private val onDismissNotice: (AINoticeMessage) -> Unit
) {
    private val appContext = context.applicationContext
    private val windowManager = appContext.getSystemService(Context.WINDOW_SERVICE) as WindowManager
    private val mainHandler = Handler(Looper.getMainLooper())

    private var rootView: View? = null
    private var currentNotice: AINoticeMessage? = null
    private var primaryActionBtn: TextView? = null
    private var bodyTextView: TextView? = null
    private var autoDismissRunnable: Runnable? = null
    private var confirming = false

    fun canShowOverlay(): Boolean {
        return Build.VERSION.SDK_INT < Build.VERSION_CODES.M || Settings.canDrawOverlays(appContext)
    }

    /**
     * Shows the floating black Dynamic Island pill for the given notice.
     * Returns true if shown via overlay, false if overlay permission is missing (caller should fallback).
     */
    fun show(notice: AINoticeMessage): Boolean {
        if (!canShowOverlay()) return false
        mainHandler.post { showOnMain(notice) }
        return true
    }

    fun showApproveResult(success: Boolean, message: String) {
        mainHandler.post {
            if (rootView == null) return@post
            cancelAutoDismiss()
            confirming = false
            val btn = primaryActionBtn
            val body = bodyTextView
            if (success) {
                btn?.apply {
                    text = "已同意"
                    setTextColor(Color.BLACK)
                    background = pillDrawable(Color.parseColor("#34D399"), 999f, 0, Color.TRANSPARENT)
                    isEnabled = false
                }
                scheduleAutoDismiss(950L)
            } else {
                btn?.apply {
                    text = "同意"
                    setTextColor(Color.BLACK)
                    background = pillDrawable(Color.WHITE, 999f, 0, Color.TRANSPARENT)
                    isEnabled = true
                }
                body?.apply {
                    text = message
                    setTextColor(Color.parseColor("#F8DFA6"))
                    visibility = View.VISIBLE
                }
                scheduleAutoDismiss(3_200L)
            }
        }
    }

    fun dismissIfMatching(noticeId: String?) {
        mainHandler.post {
            val current = currentNotice ?: return@post
            if (noticeId == null || current.id == noticeId) {
                dismissAnimated()
            }
        }
    }

    fun dismissImmediate() {
        mainHandler.post {
            cancelAutoDismiss()
            removeCurrentViewImmediate()
        }
    }

    @SuppressLint("ClickableViewAccessibility")
    private fun showOnMain(notice: AINoticeMessage) {
        cancelAutoDismiss()
        removeCurrentViewImmediate()

        currentNotice = notice
        confirming = false

        val density = appContext.resources.displayMetrics.density
        fun dp(v: Float): Int = (v * density + 0.5f).toInt()
        fun dpf(v: Float): Float = v * density

        val screenWidth = appContext.resources.displayMetrics.widthPixels
        val targetWidth = (screenWidth - dp(24f)).coerceAtMost(dp(404f))

        val accentColor = when (notice.kind.lowercase()) {
            "question" -> Color.parseColor("#F8DFA6")
            "done" -> Color.parseColor("#34D399")
            else -> Color.WHITE
        }
        val strokeColor = when (notice.kind.lowercase()) {
            "question" -> Color.parseColor("#5CF8DFA6")
            "done" -> Color.parseColor("#5234D399")
            else -> Color.parseColor("#42FFFFFF")
        }

        val container = FrameLayout(appContext).apply {
            clipChildren = false
            clipToPadding = false
            setPadding(dp(8f), dp(4f), dp(8f), dp(14f))
        }

        val pill = LinearLayout(appContext).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(dp(14f), dp(12f), dp(12f), dp(12f))
            background = pillDrawable(
                fillColor = Color.parseColor("#F7090A0D"),
                radiusPx = dpf(26f),
                strokePx = dp(1f).coerceAtLeast(1),
                strokeColor = strokeColor
            )
            elevation = dpf(16f)
        }

        // Left glowing indicator dot
        val dot = View(appContext).apply {
            background = GradientDrawable().apply {
                shape = GradientDrawable.OVAL
                setColor(accentColor)
            }
        }
        pill.addView(dot, LinearLayout.LayoutParams(dp(9f), dp(9f)).apply {
            marginEnd = dp(10f)
        })

        // Center text column
        val textCol = LinearLayout(appContext).apply {
            orientation = LinearLayout.VERTICAL
        }

        val titleRow = LinearLayout(appContext).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
        }

        val badgeLabel = when (notice.kind.lowercase()) {
            "confirm" -> "授权"
            "question" -> "询问"
            "done" -> "完成"
            else -> null
        }
        if (badgeLabel != null) {
            val badgeBg = when (notice.kind.lowercase()) {
                "question" -> Color.parseColor("#2EF8DFA6")
                "done" -> Color.parseColor("#2934D399")
                else -> Color.parseColor("#24FFFFFF")
            }
            val badge = TextView(appContext).apply {
                text = badgeLabel
                setTextSize(TypedValue.COMPLEX_UNIT_SP, 10f)
                setTypeface(Typeface.DEFAULT_BOLD)
                setTextColor(accentColor)
                setPadding(dp(6f), dp(1.5f), dp(6f), dp(1.5f))
                background = pillDrawable(badgeBg, dpf(99f), 0, Color.TRANSPARENT)
            }
            titleRow.addView(badge, LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.WRAP_CONTENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            ).apply { marginEnd = dp(6f) })
        }

        val titleView = TextView(appContext).apply {
            text = notice.title.ifBlank { "Mac AI 提醒" }
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 13.5f)
            setTypeface(Typeface.DEFAULT_BOLD)
            setTextColor(Color.WHITE)
            maxLines = 1
            ellipsize = TextUtils.TruncateAt.END
        }
        titleRow.addView(titleView, LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f))
        textCol.addView(titleRow)

        val bodyView = TextView(appContext).apply {
            text = notice.body.ifBlank { notice.appName.orEmpty() }
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 11.5f)
            setTextColor(Color.parseColor("#B3FFFFFF"))
            maxLines = 2
            ellipsize = TextUtils.TruncateAt.END
            visibility = if (text.isNullOrBlank()) View.GONE else View.VISIBLE
        }
        bodyTextView = bodyView
        textCol.addView(bodyView, LinearLayout.LayoutParams(
            LinearLayout.LayoutParams.MATCH_PARENT,
            LinearLayout.LayoutParams.WRAP_CONTENT
        ).apply { topMargin = dp(2f) })

        pill.addView(textCol, LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f).apply {
            marginEnd = dp(10f)
        })

        // Right primary action button
        val kindLower = notice.kind.lowercase()
        val actionBtn = TextView(appContext).apply {
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 12.5f)
            setTypeface(Typeface.DEFAULT_BOLD)
            gravity = Gravity.CENTER
            setPadding(dp(14f), dp(7f), dp(14f), dp(7f))
            when (kindLower) {
                "confirm" -> {
                    text = "同意"
                    setTextColor(Color.BLACK)
                    background = pillDrawable(Color.WHITE, dpf(999f), 0, Color.TRANSPARENT)
                    setOnClickListener {
                        if (confirming) return@setOnClickListener
                        confirming = true
                        text = "同意中…"
                        setTextColor(Color.parseColor("#CC000000"))
                        background = pillDrawable(Color.parseColor("#D9FFFFFF"), dpf(999f), 0, Color.TRANSPARENT)
                        cancelAutoDismiss()
                        scheduleAutoDismiss(8_000L)
                        onConfirm(notice)
                    }
                }
                "question" -> {
                    text = "回复"
                    setTextColor(Color.BLACK)
                    background = pillDrawable(Color.parseColor("#F8DFA6"), dpf(999f), 0, Color.TRANSPARENT)
                    setOnClickListener {
                        onFocusOrReply(notice)
                        launchAppToHandle(notice)
                        dismissAnimated()
                    }
                }
                else -> {
                    text = "查看"
                    setTextColor(Color.WHITE)
                    background = pillDrawable(Color.parseColor("#26FFFFFF"), dpf(999f), 0, Color.TRANSPARENT)
                    setOnClickListener {
                        onFocusOrReply(notice)
                        dismissAnimated()
                    }
                }
            }
        }
        primaryActionBtn = actionBtn
        pill.addView(actionBtn, LinearLayout.LayoutParams(
            LinearLayout.LayoutParams.WRAP_CONTENT,
            LinearLayout.LayoutParams.WRAP_CONTENT
        ))

        // Swipe left / right / up to dismiss, tap body to open/focus
        var downX = 0f
        var downY = 0f
        var dragging = false
        textCol.setOnTouchListener { _, ev ->
            when (ev.actionMasked) {
                MotionEvent.ACTION_DOWN -> {
                    downX = ev.rawX
                    downY = ev.rawY
                    dragging = false
                    true
                }
                MotionEvent.ACTION_MOVE -> {
                    val dx = ev.rawX - downX
                    val dy = ev.rawY - downY
                    if (!dragging && (abs(dx) > dp(8f) || abs(dy) > dp(8f))) {
                        dragging = true
                    }
                    if (dragging) {
                        pill.translationX = dx
                        pill.translationY = dy.coerceAtMost(dpf(18f))
                        val progress = (abs(dx) / dpf(140f)).coerceAtLeast((-dy) / dpf(70f)).coerceIn(0f, 1f)
                        pill.alpha = (1f - progress * 0.65f).coerceIn(0.3f, 1f)
                    }
                    true
                }
                MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> {
                    val dx = ev.rawX - downX
                    val dy = ev.rawY - downY
                    if (!dragging) {
                        onFocusOrReply(notice)
                        if (kindLower == "question" || kindLower == "confirm") {
                            launchAppToHandle(notice)
                        }
                        dismissAnimated()
                    } else if (abs(dx) > dp(82f) || dy < -dp(42f)) {
                        onDismissNotice(notice)
                        dismissAnimated(toX = if (abs(dx) > dp(82f)) (if (dx > 0) dpf(240f) else -dpf(240f)) else 0f)
                    } else {
                        pill.animate()
                            .translationX(0f)
                            .translationY(0f)
                            .alpha(1f)
                            .setDuration(220L)
                            .setInterpolator(OvershootInterpolator(1.05f))
                            .start()
                    }
                    true
                }
                else -> false
            }
        }

        container.addView(pill, FrameLayout.LayoutParams(targetWidth, FrameLayout.LayoutParams.WRAP_CONTENT))

        val layoutType = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY
        } else {
            @Suppress("DEPRECATION")
            WindowManager.LayoutParams.TYPE_PHONE
        }

        val statusBarHeight = getStatusBarHeightPx()
        val params = WindowManager.LayoutParams(
            WindowManager.LayoutParams.WRAP_CONTENT,
            WindowManager.LayoutParams.WRAP_CONTENT,
            layoutType,
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or
                WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN or
                WindowManager.LayoutParams.FLAG_LAYOUT_NO_LIMITS,
            PixelFormat.TRANSLUCENT
        ).apply {
            gravity = Gravity.TOP or Gravity.CENTER_HORIZONTAL
            y = statusBarHeight + dp(6f)
        }

        runCatching {
            windowManager.addView(container, params)
            rootView = container
            pill.translationY = -dpf(92f)
            pill.scaleX = 0.78f
            pill.scaleY = 0.78f
            pill.alpha = 0f
            pill.animate()
                .translationY(0f)
                .scaleX(1f)
                .scaleY(1f)
                .alpha(1f)
                .setDuration(340L)
                .setInterpolator(OvershootInterpolator(1.08f))
                .start()

            val timeoutMs = when (kindLower) {
                "confirm", "question" -> 24_000L
                else -> 5_500L
            }
            scheduleAutoDismiss(timeoutMs)
        }.onFailure {
            rootView = null
            currentNotice = null
        }
    }

    private fun dismissAnimated(toX: Float = 0f) {
        cancelAutoDismiss()
        val view = rootView ?: return
        val pill = (view as? FrameLayout)?.getChildAt(0) ?: view
        val density = appContext.resources.displayMetrics.density
        pill.animate()
            .translationX(toX)
            .translationY(if (toX == 0f) -84f * density else 0f)
            .scaleX(0.84f)
            .scaleY(0.84f)
            .alpha(0f)
            .setDuration(220L)
            .setInterpolator(DecelerateInterpolator())
            .withEndAction {
                if (rootView === view) {
                    removeCurrentViewImmediate()
                }
            }
            .start()
    }

    private fun removeCurrentViewImmediate() {
        val view = rootView
        rootView = null
        currentNotice = null
        primaryActionBtn = null
        bodyTextView = null
        confirming = false
        if (view != null) {
            runCatching { windowManager.removeViewImmediate(view) }
        }
    }

    private fun scheduleAutoDismiss(delayMs: Long) {
        cancelAutoDismiss()
        val r = Runnable { dismissAnimated() }
        autoDismissRunnable = r
        mainHandler.postDelayed(r, delayMs)
    }

    private fun cancelAutoDismiss() {
        autoDismissRunnable?.let { mainHandler.removeCallbacks(it) }
        autoDismissRunnable = null
    }

    private fun launchAppToHandle(notice: AINoticeMessage) {
        val intent = Intent(appContext, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP
            putExtra(AINotificationEngine.EXTRA_OPEN_VIBE, true)
            putExtra(AINotificationEngine.EXTRA_NOTICE_ID, notice.id)
            putExtra(AINotificationEngine.EXTRA_APP_NAME, notice.appName)
        }
        runCatching { appContext.startActivity(intent) }
    }

    private fun getStatusBarHeightPx(): Int {
        val resId = appContext.resources.getIdentifier("status_bar_height", "dimen", "android")
        return if (resId > 0) appContext.resources.getDimensionPixelSize(resId) else (32 * appContext.resources.displayMetrics.density).toInt()
    }

    private fun pillDrawable(
        fillColor: Int,
        radiusPx: Float,
        strokePx: Int,
        strokeColor: Int
    ): GradientDrawable = GradientDrawable().apply {
        shape = GradientDrawable.RECTANGLE
        cornerRadius = radiusPx
        setColor(fillColor)
        if (strokePx > 0) {
            setStroke(strokePx, strokeColor)
        }
    }
}
