package cn.mathnote.study

import cn.mathnote.ink.QuestionSource

import org.junit.Assert.*
import org.junit.Test

class PanoramaTest {
    private val initial = Panorama(open = true)

    @Test fun readingShowsTheWholeNoteAndMainChat() {
        for (width in listOf(740f, 800f, 1138f, 1280f, 1600f)) {
            val frame = PaneLayout(width, initial)
            assertEquals(0f, frame.offset, .001f)
            assertEquals(width, frame.mainX + frame.main, .001f)
            val side = PaneLayout(width, initial.show(Viewpoint.Side))
            assertEquals(frame.note, side.note, .001f)
            assertEquals(frame.main, side.main, .001f)
            assertEquals(width, side.sideX + side.side - side.offset, .001f)
        }
    }

    @Test fun fitsAllOrRemainsScrollable() {
        for (width in listOf(320f, 375f, 600f, 710f, 820f, 920f, 1138f, 1280f)) {
            val frame = PaneLayout(width, initial.copy(fit = true))
            assertEquals(width >= 920, frame.fitted)
            assertEquals(frame.fitted, frame.range == 0f)
            assertTrue(frame.mainX >= frame.offset - .001f)
            assertTrue(frame.mainX + frame.main <= width + frame.offset + .001f)
            assertEquals(frame.total, frame.sideX + frame.side, .001f)
        }
    }

    @Test fun draggingOnlyChangesAdjacentPanes() {
        val focused = initial.show(Viewpoint.Main)
        val frame = PaneLayout(1160f, focused)
        for (first in listOf(true, false)) {
            val moved = PaneLayout(1160f, focused.resize(frame, first, -72f))
            assertEquals(frame.offset, moved.offset, .001f)
            assertEquals(frame.note - if (first) 72f else 0f, moved.note, .001f)
            assertEquals(frame.side + if (first) 0f else 72f, moved.side, .001f)
        }
    }

    @Test fun sliderMovesContinuouslyAndKeepsItsPositionAcrossRotation() {
        for (position in listOf(-.1f, 0f, .001f, .25f, .5f, .704f, .999f, 1f, 1.2f)) {
            val next = initial.slide(1280f, position)
            for (width in listOf(395f, 800f, 1138f, 1280f)) {
                val frame = PaneLayout(width, next)
                val expected = position.coerceIn(0f, 1f)
                assertEquals(expected, frame.fraction, .00001f)
                assertEquals(expected * frame.range, frame.offset, .001f)
                assertEquals(PaneLayout(width, initial).note, frame.note, .001f)
            }
        }
    }

    @Test fun sliderLeavesFitAndRestoresTheResizedReadingWidths() {
        val width = 1220f
        val reading = initial.resize(PaneLayout(width, initial), true, -84f)
        val fitted = reading.copy(fit = true)
        val resized = fitted.resize(PaneLayout(width, fitted), false, 30f)
        val moving = resized.slide(width, .437f)
        val frame = PaneLayout(width, moving)
        assertFalse(frame.fitted)
        assertEquals(.437f, frame.fraction, .00001f)
        assertEquals(PaneLayout(width, reading).note, frame.note, .001f)
        assertEquals(resized.fitted, moving.fitted)
        assertTrue(resized.slide(600f, .2f).fit)
    }

    @Test fun closingSideFromFitKeepsMainChatVisible() {
        val side = initial.show(Viewpoint.Side).copy(fit = true)
        val next = side.returnToMain()
        assertTrue(next.open)
        assertFalse(next.fit)
        assertEquals(Viewpoint.Reading, next.focus)
        for (width in listOf(392f, 1000f, 1280f)) {
            val frame = PaneLayout(width, next)
            assertEquals(width, frame.mainX + frame.main - frame.offset, .001f)
            assertTrue(frame.sideX - frame.offset > width)
        }
    }

    @Test fun aMinimumSizeAnswerCanSlideOffscreenToGiveThePaperFullWidth() {
        for (w in listOf(740f, 820f, 1138f, 1280f, 1920f)) {
            val base = PaneLayout(w, initial)
            val atMin = initial.resize(base, true, base.main - 280)
            val edge = PaneLayout(w, atMin)
            val wide = atMin.resize(edge, true, w - 36 - edge.note)
            val full = PaneLayout(w, wide)
            assertEquals(w, full.note, .001f)
            assertEquals(280f, full.main, .001f)
            assertEquals(base.side, full.side, .001f)
            assertEquals(0f, full.offset, .001f)
            assertEquals(full.range, PaneLayout(w, wide.slide(w, 1f)).offset, .001f)
            val back = PaneLayout(w, wide.resize(full, true, base.note - w))
            assertEquals(base.note, back.note, .001f)
            assertEquals(base.main, back.main, .001f)
            assertEquals(base.range, back.range, .001f)
            if (w >= 920) {
                val fit = wide.copy(fit = true)
                val locked = PaneLayout(w, fit.resize(PaneLayout(w, fit), true, w))
                assertEquals(0f, locked.range, .001f)
                assertEquals(w, locked.sideX + locked.side, .001f)
            }
        }
    }

    @Test fun rotationDragAndPanRespectMinimumSizes() {
        var state = initial
        repeat(1000) { i ->
            val w = listOf(320f, 375f, 580f, 738f, 1000f, 1280f)[i % 6]
            state = state.copy(fit = i % 5 == 0)
            val frame = PaneLayout(w, state)
            assertTrue(frame.note in 299.99f..w + .01f)
            assertTrue(frame.main in 279.99f..w + .01f)
            assertTrue(frame.side in 279.99f..w + .01f)
            assertTrue(frame.offset in -.01f..frame.range + .01f)
            state = state.resize(frame, i % 4 < 2, (i % 9 - 4) * 204.8f)
            state = state.pan(PaneLayout(w, state), (i % 13 - 2) * 67f)
        }
    }

    @Test fun sideContextIsBoundedAndDoesNotModifyMainConversation() {
        val main = (1..8).map { StudyTurn("main$it", "answer$it", QuestionSource("p$it", "page$it", 90f, 50f)) }
        val side = (1..6).map { StudyTurn("side$it", "explain$it", null) }
        assertEquals(listOf(main[1], side[4], side[5]), studyContext(side, main[1]))
        assertEquals(main.takeLast(3), studyContext(main, null))
        assertEquals(side.takeLast(3), studyContext(side, null))
        assertEquals(8, main.size)
    }
}
