package cn.mathnote.ink

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class StylusGestureTest {
    @Test
    fun fingerIsAllowedBeforeAnyStylusActivity() {
        val gate = StylusPalmGate()

        assertFalse(gate.isStylusActive)
        assertFalse(gate.shouldRejectFinger(0L))
    }

    @Test
    fun fingerIsRejectedWhileStylusIsDown() {
        val gate = StylusPalmGate()
        gate.onStylusDown()

        assertTrue(gate.isStylusActive)
        assertTrue(gate.shouldRejectFinger(0L))
        assertTrue(gate.shouldRejectFinger(10_000L))
    }

    @Test
    fun fingerIsRejectedForTheWindowAfterStylusLift() {
        val gate = StylusPalmGate(rejectWindowMs = 500L)
        gate.onStylusDown()
        gate.onStylusUp(1_000L)

        assertFalse(gate.isStylusActive)
        assertTrue(gate.shouldRejectFinger(1_000L))
        assertTrue(gate.shouldRejectFinger(1_499L))
        assertFalse(gate.shouldRejectFinger(1_500L))
        assertFalse(gate.shouldRejectFinger(2_000L))
    }

    @Test
    fun defaultRejectWindowIsShortButNonZero() {
        val gate = StylusPalmGate()
        gate.onStylusUp(100L)

        assertEquals(500L, StylusPalmGate.DEFAULT_REJECT_WINDOW_MS)
        assertTrue(gate.shouldRejectFinger(100L + StylusPalmGate.DEFAULT_REJECT_WINDOW_MS - 1))
        assertFalse(gate.shouldRejectFinger(100L + StylusPalmGate.DEFAULT_REJECT_WINDOW_MS))
    }

    @Test
    fun stylusDownAgainRejectsFingersImmediately() {
        val gate = StylusPalmGate()
        gate.onStylusUp(100L)
        gate.onStylusDown()

        assertTrue(gate.shouldRejectFinger(1_000L))
    }

    @Test
    fun resetClearsBothActiveFlagAndTimeout() {
        val gate = StylusPalmGate()
        gate.onStylusDown()
        gate.onStylusUp(100L)

        gate.reset()

        assertFalse(gate.isStylusActive)
        assertFalse(gate.shouldRejectFinger(101L))
    }

    @Test
    fun toolTypesMatchAndroidMotionEventValues() {
        assertEquals(1, StylusToolTypes.FINGER)
        assertEquals(2, StylusToolTypes.STYLUS)
        assertEquals(3, StylusToolTypes.MOUSE)
        assertEquals(4, StylusToolTypes.ERASER)
    }

    @Test
    fun toolClassification() {
        assertTrue(StylusToolTypes.isFinger(StylusToolTypes.FINGER))
        assertFalse(StylusToolTypes.isFinger(StylusToolTypes.STYLUS))
        assertTrue(StylusToolTypes.isStylus(StylusToolTypes.STYLUS))
        assertTrue(StylusToolTypes.isStylus(StylusToolTypes.ERASER))
        assertFalse(StylusToolTypes.isStylus(StylusToolTypes.FINGER))
        assertFalse(StylusToolTypes.isStylus(StylusToolTypes.MOUSE))
    }

    @Test
    fun temporaryEraserComesFromEraserTipOrStylusButtonOnly() {
        assertTrue(StylusToolTypes.wantsTemporaryErase(StylusToolTypes.ERASER, false))
        assertTrue(StylusToolTypes.wantsTemporaryErase(StylusToolTypes.STYLUS, true))
        assertTrue(StylusToolTypes.wantsTemporaryErase(StylusToolTypes.ERASER, true))
        assertFalse(StylusToolTypes.wantsTemporaryErase(StylusToolTypes.STYLUS, false))
        assertFalse(StylusToolTypes.wantsTemporaryErase(StylusToolTypes.FINGER, true))
        assertFalse(StylusToolTypes.wantsTemporaryErase(StylusToolTypes.MOUSE, true))
    }
}
