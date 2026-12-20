package com.zhiyan.dynamicislandremote.input

import android.os.SystemClock
import android.view.MotionEvent
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlin.math.abs
import kotlin.math.hypot
import kotlin.math.pow

data class TouchVisualState(
    val active: Boolean = false,
    val x: Float = 0f,
    val y: Float = 0f,
    val dragging: Boolean = false,
    val tapPulseTimeMs: Long = 0L,
    val tapPulseX: Float = 0f,
    val tapPulseY: Float = 0f
)

/**
 * 120Hz/240Hz native Android MotionEvent touchpad engine:
 * - Reads MotionEvent historical batched samples (historySize)
 * - 0ms first-packet immediate send + 7ms (~140Hz) high-frequency throttle
 * - EMA velocity smoothing (0.58 / 0.42) + Apple Magic Trackpad S-curve acceleration
 * - 2dp micro-deadzone, tap / double / triple tap, 280ms Tap-and-Half drag
 * - 2-finger right click & continuous momentum scroll (begin -> 0x02 -> momentumBegin -> momentumEnd)
 * - 3-finger swipe (spaceLeft / spaceRight / missionControl / appExpose)
 */
class TouchpadGestureEngine(
    private val density: Float,
    private val scope: CoroutineScope,
    private val callbacks: Callbacks
) {
    interface Callbacks {
        fun onMoveDelta(dx: Float, dy: Float)
        fun onScrollDelta(dx: Float, dy: Float)
        fun onScrollPhase(op: String)
        fun onButton(button: String, op: String, clicks: Int? = null)
        fun onShortcut(action: String)
        fun onHapticTick()
        fun onHapticClick()
        fun onVisualUpdate(state: TouchVisualState)
    }

    var pointerSpeed: Float = 2.6f
    var scrollSpeed: Float = 1.6f
    var pointerAccel: Boolean = true
    var naturalScroll: Boolean = true

    private val deadzonePx = 2.0f * density
    private val tapMaxMovePx = 11.0f * density
    private val threeFingerTriggerPx = 42.0f * density
    private val throttleMs = 7L

    private var mode = Mode.IDLE
    private var maxPointers = 0
    private var downTimeMs = 0L
    private var downX = 0f
    private var downY = 0f
    private var lastX = 0f
    private var lastY = 0f
    private var lastMoveTimeMs = 0L
    private var totalMovePx = 0f
    private var deadzoneBroken = false

    // Tap / double-tap / Tap-and-Half drag tracking
    private var lastTapUpTimeMs = 0L
    private var lastTapX = 0f
    private var lastTapY = 0f
    private var consecutiveTaps = 0
    private var tapHalfCandidate = false
    private var dragLocked = false

    // High-frequency 7ms coalescer (0ms first packet)
    private var pendingDx = 0f
    private var pendingDy = 0f
    private var lastSendMs = 0L
    private var smoothedVelocity = 0f

    // 2-finger scroll & momentum
    private var lastTwoMidX = 0f
    private var lastTwoMidY = 0f
    private var twoFingerMoved = false
    private var scrollVelX = 0f
    private var scrollVelY = 0f
    private var momentumJob: Job? = null

    // 3-finger gesture
    private var threeStartX = 0f
    private var threeStartY = 0f
    private var threeTriggered = false

    private var visual = TouchVisualState()

    private enum class Mode {
        IDLE, ONE_FINGER, TWO_FINGER, THREE_FINGER
    }

    fun onMotionEvent(event: MotionEvent): Boolean {
        val now = SystemClock.uptimeMillis()
        val action = event.actionMasked
        val pointerCount = event.pointerCount

        when (action) {
            MotionEvent.ACTION_DOWN -> {
                cancelMomentum()
                mode = Mode.ONE_FINGER
                maxPointers = 1
                downTimeMs = now
                downX = event.x
                downY = event.y
                lastX = event.x
                lastY = event.y
                lastMoveTimeMs = now
                totalMovePx = 0f
                deadzoneBroken = false
                pendingDx = 0f
                pendingDy = 0f
                lastSendMs = 0L
                smoothedVelocity = 0f
                threeTriggered = false

                // Detect Tap-and-Half drag (second press within 280ms near prior tap)
                val sinceTap = now - lastTapUpTimeMs
                val distFromTap = hypot(downX - lastTapX, downY - lastTapY)
                tapHalfCandidate = sinceTap in 1..280 && distFromTap < 36f * density
                dragLocked = false

                emitVisual(active = true, x = event.x, y = event.y, dragging = false)
            }

            MotionEvent.ACTION_POINTER_DOWN -> {
                maxPointers = maxOf(maxPointers, pointerCount)
                releaseDragIfActive()
                if (pointerCount == 2) {
                    mode = Mode.TWO_FINGER
                    lastTwoMidX = (event.getX(0) + event.getX(1)) * 0.5f
                    lastTwoMidY = (event.getY(0) + event.getY(1)) * 0.5f
                    twoFingerMoved = false
                    scrollVelX = 0f
                    scrollVelY = 0f
                } else if (pointerCount >= 3) {
                    if (mode == Mode.TWO_FINGER && twoFingerMoved) {
                        callbacks.onScrollPhase("end")
                    }
                    mode = Mode.THREE_FINGER
                    threeStartX = averageX(event, 3)
                    threeStartY = averageY(event, 3)
                    threeTriggered = false
                }
            }

            MotionEvent.ACTION_MOVE -> {
                when (mode) {
                    Mode.ONE_FINGER -> handleOneFingerMove(event, now)
                    Mode.TWO_FINGER -> if (pointerCount >= 2) handleTwoFingerMove(event, now)
                    Mode.THREE_FINGER -> if (pointerCount >= 3) handleThreeFingerMove(event)
                    Mode.IDLE -> Unit
                }
            }

            MotionEvent.ACTION_POINTER_UP -> {
                val remaining = pointerCount - 1
                if (mode == Mode.TWO_FINGER && remaining < 2) {
                    if (twoFingerMoved) {
                        callbacks.onScrollPhase("end")
                        startScrollMomentum()
                    } else if (maxPointers == 2 && (now - downTimeMs) < 280L) {
                        // Anti-palm 2-finger tap = right click
                        callbacks.onButton("right", "click", 1)
                        callbacks.onHapticClick()
                        pulseTap(event.x, event.y, now)
                    }
                    mode = Mode.IDLE
                } else if (mode == Mode.THREE_FINGER && remaining < 3) {
                    mode = Mode.IDLE
                }
            }

            MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> {
                flushPendingPointer(force = true)
                if (mode == Mode.ONE_FINGER) {
                    if (dragLocked) {
                        releaseDragIfActive()
                    } else if (action == MotionEvent.ACTION_UP &&
                        maxPointers == 1 &&
                        totalMovePx <= tapMaxMovePx &&
                        (now - downTimeMs) < 260L
                    ) {
                        val isConsecutive = (now - lastTapUpTimeMs) < 320L &&
                            hypot(event.x - lastTapX, event.y - lastTapY) < 34f * density
                        consecutiveTaps = if (isConsecutive) (consecutiveTaps + 1).coerceAtMost(3) else 1
                        lastTapUpTimeMs = now
                        lastTapX = event.x
                        lastTapY = event.y

                        callbacks.onButton("left", "click", consecutiveTaps)
                        callbacks.onHapticTick()
                        pulseTap(event.x, event.y, now)
                    }
                } else if (mode == Mode.TWO_FINGER && twoFingerMoved) {
                    callbacks.onScrollPhase("end")
                    startScrollMomentum()
                }
                releaseDragIfActive()
                mode = Mode.IDLE
                emitVisual(active = false, x = event.x, y = event.y, dragging = false)
            }
        }
        return true
    }

    private fun handleOneFingerMove(event: MotionEvent, now: Long) {
        // Accumulate all historical high-refresh-rate samples in this batch
        var batchDxPx = 0f
        var batchDyPx = 0f
        val historySize = event.historySize
        for (h in 0 until historySize) {
            val hx = event.getHistoricalX(0, h)
            val hy = event.getHistoricalY(0, h)
            batchDxPx += hx - lastX
            batchDyPx += hy - lastY
            lastX = hx
            lastY = hy
        }
        batchDxPx += event.x - lastX
        batchDyPx += event.y - lastY
        lastX = event.x
        lastY = event.y

        val stepDist = hypot(batchDxPx, batchDyPx)
        totalMovePx += stepDist

        if (!deadzoneBroken) {
            if (totalMovePx < deadzonePx) {
                emitVisual(active = true, x = event.x, y = event.y, dragging = dragLocked)
                return
            }
            deadzoneBroken = true
            if (tapHalfCandidate && !dragLocked) {
                dragLocked = true
                tapHalfCandidate = false
                callbacks.onButton("left", "down")
                callbacks.onHapticClick()
            }
        }

        val dtMs = (now - lastMoveTimeMs).coerceIn(1L, 64L)
        lastMoveTimeMs = now

        val dpDx = batchDxPx / density
        val dpDy = batchDyPx / density
        val rawVelocity = hypot(dpDx, dpDy) / dtMs.toFloat() // dp per ms
        smoothedVelocity = smoothedVelocity * 0.58f + rawVelocity * 0.42f

        val gain = if (pointerAccel) {
            // Magic Trackpad-like S-curve acceleration: ultra-precise slow, effortless cross-display fast
            val v = smoothedVelocity
            val curve = when {
                v < 0.25f -> 0.55f + v * 1.4f
                v < 1.2f -> 0.90f + (v - 0.25f) * 1.18f
                else -> (2.02f + (v - 1.2f).pow(1.18f) * 1.35f).coerceAtMost(5.2f)
            }
            pointerSpeed * curve
        } else {
            pointerSpeed
        }

        pendingDx += dpDx * gain
        pendingDy += dpDy * gain

        // 0ms immediate first packet, then 7ms (~140Hz) high-frequency throttle
        if (lastSendMs == 0L || (now - lastSendMs) >= throttleMs) {
            flushPendingPointer(force = false)
            lastSendMs = now
        }

        emitVisual(active = true, x = event.x, y = event.y, dragging = dragLocked)
    }

    private fun handleTwoFingerMove(event: MotionEvent, now: Long) {
        val midX = (event.getX(0) + event.getX(1)) * 0.5f
        val midY = (event.getY(0) + event.getY(1)) * 0.5f
        val dxPx = midX - lastTwoMidX
        val dyPx = midY - lastTwoMidY
        lastTwoMidX = midX
        lastTwoMidY = midY

        if (!twoFingerMoved) {
            if (hypot(dxPx, dyPx) < deadzonePx) return
            twoFingerMoved = true
            callbacks.onScrollPhase("begin")
        }

        val sign = if (naturalScroll) 1f else -1f
        val scale = (scrollSpeed * 1.35f) / density
        val sx = dxPx * scale * sign
        val sy = dyPx * scale * sign

        scrollVelX = scrollVelX * 0.5f + sx * 0.5f
        scrollVelY = scrollVelY * 0.5f + sy * 0.5f
        callbacks.onScrollDelta(sx, sy)
        emitVisual(active = true, x = midX, y = midY, dragging = false)
    }

    private fun handleThreeFingerMove(event: MotionEvent) {
        if (threeTriggered) return
        val curX = averageX(event, 3)
        val curY = averageY(event, 3)
        val dx = curX - threeStartX
        val dy = curY - threeStartY
        if (hypot(dx, dy) < threeFingerTriggerPx) return

        threeTriggered = true
        if (abs(dx) >= abs(dy)) {
            callbacks.onShortcut(if (dx > 0) "spaceLeft" else "spaceRight")
        } else {
            callbacks.onShortcut(if (dy < 0) "missionControl" else "appExpose")
        }
        callbacks.onHapticClick()
    }

    private fun startScrollMomentum() {
        val initialMag = hypot(scrollVelX, scrollVelY)
        if (initialMag < 1.8f) return
        cancelMomentum()
        momentumJob = scope.launch {
            callbacks.onScrollPhase("momentumBegin")
            var vx = scrollVelX
            var vy = scrollVelY
            val friction = 0.91f
            while (isActive && hypot(vx, vy) > 0.35f) {
                callbacks.onScrollDelta(vx, vy)
                vx *= friction
                vy *= friction
                delay(12L)
            }
            callbacks.onScrollPhase("momentumEnd")
        }
    }

    private fun cancelMomentum() {
        if (momentumJob?.isActive == true) {
            momentumJob?.cancel()
            callbacks.onScrollPhase("momentumEnd")
        }
        momentumJob = null
    }

    private fun flushPendingPointer(force: Boolean) {
        if (!force && abs(pendingDx) < 0.05f && abs(pendingDy) < 0.05f) return
        if (abs(pendingDx) >= 0.05f || abs(pendingDy) >= 0.05f) {
            callbacks.onMoveDelta(pendingDx, pendingDy)
            pendingDx = 0f
            pendingDy = 0f
        }
    }

    private fun releaseDragIfActive() {
        if (dragLocked) {
            dragLocked = false
            callbacks.onButton("left", "up")
        }
    }

    private fun pulseTap(x: Float, y: Float, now: Long) {
        visual = visual.copy(tapPulseTimeMs = now, tapPulseX = x, tapPulseY = y)
        callbacks.onVisualUpdate(visual)
    }

    private fun emitVisual(active: Boolean, x: Float, y: Float, dragging: Boolean) {
        visual = visual.copy(active = active, x = x, y = y, dragging = dragging)
        callbacks.onVisualUpdate(visual)
    }

    private fun averageX(event: MotionEvent, count: Int): Float {
        var sum = 0f
        val n = minOf(count, event.pointerCount)
        for (i in 0 until n) sum += event.getX(i)
        return sum / n.coerceAtLeast(1)
    }

    private fun averageY(event: MotionEvent, count: Int): Float {
        var sum = 0f
        val n = minOf(count, event.pointerCount)
        for (i in 0 until n) sum += event.getY(i)
        return sum / n.coerceAtLeast(1)
    }
}
