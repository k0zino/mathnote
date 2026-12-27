package cn.mathnote.ink

/**
 * Stylus input policy that does not depend on Android classes so it can be unit tested on the JVM.
 * The tool type values mirror android.view.MotionEvent.TOOL_TYPE_* constants.
 */
object StylusToolTypes {
    const val UNKNOWN = 0
    const val FINGER = 1
    const val STYLUS = 2
    const val MOUSE = 3
    const val ERASER = 4

    fun isStylus(toolType: Int): Boolean = toolType == STYLUS || toolType == ERASER

    fun isFinger(toolType: Int): Boolean = toolType == FINGER

    /** True when the pointer should erase: eraser tip, or a stylus side button held while touching. */
    fun wantsTemporaryErase(toolType: Int, stylusButtonPressed: Boolean): Boolean =
        toolType == ERASER || (toolType == STYLUS && stylusButtonPressed)
}

/**
 * Tracks stylus activity to reject palm/finger touches. Fingers are ignored while a stylus is down and
 * for [rejectWindowMs] after the stylus lifts, so a hand settling back on the glass does not draw.
 */
class StylusPalmGate(
    private val rejectWindowMs: Long = DEFAULT_REJECT_WINDOW_MS,
) {
    private var stylusDown = false
    private var lastStylusUp = Long.MIN_VALUE

    val isStylusActive: Boolean
        get() = stylusDown

    fun onStylusDown() {
        stylusDown = true
    }

    fun onStylusUp(timeMs: Long) {
        stylusDown = false
        lastStylusUp = timeMs
    }

    fun shouldRejectFinger(timeMs: Long): Boolean {
        if (stylusDown) return true
        if (lastStylusUp == Long.MIN_VALUE) return false
        return timeMs - lastStylusUp < rejectWindowMs
    }

    fun reset() {
        stylusDown = false
        lastStylusUp = Long.MIN_VALUE
    }

    companion object {
        const val DEFAULT_REJECT_WINDOW_MS = 500L
    }
}
