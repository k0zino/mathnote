package cn.mathnote.ink

import org.junit.Assert.*
import org.junit.Test

class PaperViewportTest {
    private fun sheet(density: Float = 1f) = PaperViewport(density).apply { resize(1100, 700) }

    @Test fun templatesAndLegacyGrid() {
        assertEquals(Paper.Grid, Paper.decode("", true))
        assertEquals(Paper.Plain, Paper.decode("plain", true))
        assertEquals(Paper.Plain, Paper.decode("other", false))
        Paper.entries.forEach { assertEquals(it, Paper.decode(it.key, false)) }
    }

    @Test fun singleFingerOnlyMovesVertically() {
        val p = sheet()
        val left = p.left
        val top = p.top
        p.begin(120f, 400f, 0f)
        p.move(250f, 220f, 0f)
        assertEquals(left, p.left, .01f)
        assertEquals(top - 180f, p.top, .01f)
        assertFalse(p.appendReady)
        assertEquals(0, p.hit(100f, 200f))
        assertNull(p.hit(0f, 200f))
    }

    @Test fun movingMidpointStaysUnderFingersDuringPinch() {
        val p = sheet()
        val x = (451f - p.left) / p.scale
        val y = (390f - p.top) / p.scale
        p.begin(451f, 390f, 310f)
        p.move(531f, 275f, 480f)
        assertEquals(x, (531f - p.left) / p.scale, .01f)
        assertEquals(y, (275f - p.top) / p.scale, .01f)
        assertEquals(155, p.zoomPercent)
        val displaced = p.left
        p.settle(0f)
        p.jump(0)
        assertEquals(displaced, p.left, .01f)
        p.reset(true)
        assertEquals(12f, p.left, .01f)
        assertEquals(100, p.zoomPercent)
    }

    @Test fun shiftDoesNotRecenterSmallPaper() {
        val p = sheet()
        p.reset(false)
        val left = p.left
        p.begin(500f, 500f, 210f)
        p.move(720f, 440f, 210f)
        p.settle(0f)
        assertEquals(left + 220f, p.left, .01f)
        assertFalse(p.appendReady)
    }

    @Test fun menuZoomPreservesCentreAndRespectsTheSameLimitsAsPinch() {
        val p = sheet()
        val x = (550f - p.left) / p.scale
        val y = (350f - p.top) / p.scale
        p.zoomBy(1.25f)
        assertEquals(125, p.zoomPercent)
        p.zoomBy(10f)
        assertEquals(800, p.zoomPercent)
        assertEquals(x, (550f - p.left) / p.scale, .01f)
        assertEquals(y, (350f - p.top) / p.scale, .01f)
        p.resize(800, 1024)
        assertEquals(800, p.zoomPercent)
        p.zoomBy(.01f)
        assertEquals(35, p.zoomPercent)
        p.begin(400f, 512f, 20f)
        p.move(400f, 512f, 600f)
        assertEquals(800, p.zoomPercent)
        assertFalse(p.appendReady)
    }

    @Test fun rubberBandPullAndCancelAreDensityIndependent() {
        for (d in listOf(1f, 2.5f, 3f)) {
            val p = sheet(d)
            p.reset(false)
            val top = p.top
            p.begin(500f, 520f, 0f)
            p.move(500f, 520f - 90*d, 0f)
            assertFalse(p.appendReady)
            assertTrue(p.pull in (-90*d)..0f)
            p.move(500f, 520f - 135*d, 0f)
            assertTrue(p.appendReady)
            p.move(500f, 520f - 40*d, 0f)
            assertFalse(p.appendReady)
            assertEquals(top.toDouble(), p.settle(-4000f), .01)
            p.begin(500f, 80f, 0f)
            p.move(500f, 80f + 135*d, 0f)
            assertFalse(p.appendReady)
            p.stop()
            assertFalse(p.appendReady)
            assertEquals(top, p.top, .01f)
        }
    }

    @Test fun storedSourceRevealsQuestionAfterPageTurnAndResizeWithoutLosingZoom() {
        val p = sheet()
        p.zoomBy(8f)
        p.jump(0)
        p.resize(760, 1024)
        p.reveal(302f, 789f)
        assertEquals(800, p.zoomPercent)
        assertEquals(380f, p.left + 302 * p.scale, .01f)
        assertEquals(512f, p.top + 789 * p.scale, .01f)
        p.reveal(5f, 8f)
        assertEquals(12f, p.left, .01f)
        assertEquals(12f, p.top, .01f)
        p.reset(false)
        p.reveal(302f, 789f)
        assertEquals(380f, p.left + PAGE_WIDTH * p.scale / 2, .01f)
        assertEquals(512f, p.top + PAGE_HEIGHT * p.scale / 2, .01f)
    }

    @Test fun pinchDisarmsPageTurnEvenAfterReturningToOriginalSpan() {
        val p = sheet()
        p.reset(false)
        p.begin(500f, 510f, 245f)
        p.move(500f, 275f, 245f)
        assertTrue(p.appendReady)
        p.move(500f, 245f, 300f)
        p.move(500f, 215f, 245f)
        assertFalse(p.appendReady)
        assertTrue(p.pinching)
        assertEquals(0f, p.pull, .01f)
    }

    @Test fun momentumStopsBeforeTheEdgeAndResizingPreservesZoom() {
        val p = sheet()
        p.begin(400f, 450f, 300f)
        p.move(400f, 200f, 480f)
        p.stop()
        p.resize(680, 1024)
        assertEquals(160, p.zoomPercent)
        p.reveal(400f, PAGE_HEIGHT)
        val bottom = p.position
        p.begin(400f, 400f, 0f)
        p.move(400f, 420f, 0f)
        assertEquals(bottom, p.settle(-7000f), .01)
        assertFalse(p.appendReady)
    }

    @Test fun landscapePdfAndPortraitPageUseTheirOwnBounds() {
        val p = sheet()
        p.setPages(floatArrayOf(420f), 0)
        assertEquals(0, p.hit(550f, 350f))
        assertNull(p.hit(550f, 680f))
        p.setPages(floatArrayOf(PAGE_HEIGHT), 0)
        assertEquals(0, p.hit(550f, 680f))
        p.reset(false)
        val portrait = p.scale
        p.setPages(floatArrayOf(420f), 0)
        assertTrue(p.scale > portrait)
        assertEquals(100, p.zoomPercent)
    }

    @Test fun undoDistinguishesPreloadedAndExposedPages() {
        val p = sheet(2f)
        p.setPages(FloatArray(500) { PAGE_HEIGHT }, 498)
        p.reset(false, 498)
        assertTrue(p.isVisible(498))
        assertFalse(p.isVisible(497))
        assertFalse(p.isVisible(499))
        p.begin(500f, 450f, 0f)
        p.move(500f, 300f, 0f)
        assertTrue(p.isVisible(498))
        assertTrue(p.isVisible(499))
        p.jump(499)
        assertFalse(p.isVisible(498))
        assertTrue(p.isVisible(499))
    }

    @Test fun scrollAcrossMixedPagesWithoutSnappingOrDrawingInGutters() {
        val p = PaperViewport(1f)
        p.resize(844, 700) // unit scale
        p.setPages(floatArrayOf(900f, 310f, 1200f), 0)
        p.begin(300f, 600f, 0f)
        p.move(300f, 100f, 0f)
        assertEquals(0..1, p.visible())
        assertEquals(412f, p.topOf(0) + 900f, .001f)
        assertEquals(424f, p.topOf(1), .001f)
        assertEquals(0, p.hit(350f, 411f))
        assertNull(p.hit(350f, 419f))
        assertEquals(1, p.hit(350f, 428f))
        assertFalse(p.appendReady)
        p.position = p.settle(0f)
        assertEquals(424f, p.topOf(1), .001f)
        p.begin(300f, 500f, 0f)
        p.move(300f, 280f, 0f)
        assertEquals(1, p.nearest())
        assertEquals(0..2, p.visible())
        p.move(300f, -30f, 0f)
        assertEquals(2, p.nearest())
        p.move(300f, 620f, 0f)
        assertEquals(0, p.nearest())
        assertFalse(p.appendReady)
    }

    @Test fun farPageZoomAndResizeRemainPageLocal() {
        val p = sheet(2f)
        p.setPages(FloatArray(2000) { if (it % 2 == 0) 1159.45f else 420.25f }, 1998)
        p.zoomBy(8f)
        p.reveal(307f, 750f, 1998)
        assertEquals(350f, p.topOf(1998) + 750f * p.scale, .002f)
        assertEquals(1998..1998, p.visible())
        val anchor = (24f - p.topOf(1998)) / p.scale
        p.resize(950, 810)
        assertEquals(anchor, (24f - p.topOf(1998)) / p.scale, .002f)
        val point = (500f - p.topOf(1998)) / p.scale
        p.begin(450f, 500f, 400f)
        p.move(470f, 370f, 280f)
        assertEquals(point, (370f - p.topOf(1998)) / p.scale, .002f)
        p.move(470f, -50000f, 280f)
        assertFalse(p.appendReady)
        p.stop()
        assertEquals(1999, p.nearest())
    }

    @Test fun zoomKeepsTheGutterUnderThePivot() {
        val p = sheet(2f)
        p.setPages(FloatArray(500) { PAGE_HEIGHT }, 499)
        for (offset in listOf(3f, 12f, 21f)) {
            p.reset(true, 499)
            p.position += 350 - p.topOf(499) + offset
            assertNull(p.hit(550f, 350f))
            p.zoomBy(8f)
            assertEquals(350f + offset, p.topOf(499), .002f)
            p.begin(550f, 350f, 500f)
            p.move(560f, 395f, 125f)
            assertEquals(395f + offset, p.topOf(499), .002f)
            assertNull(p.hit(560f, 395f))
            p.stop()
        }
    }

    @Test fun onlyDirectPullPastTheFinalSheetCanAppend() {
        val p = sheet()
        p.setPages(floatArrayOf(700f, 700f, 700f), 0)
        p.begin(450f, 600f, 0f)
        p.move(450f, -550f, 0f)
        assertFalse(p.appendReady)
        assertEquals(1, p.nearest())
        p.position = p.settle(-9000f)
        assertEquals(2, p.nearest())
        assertFalse(p.appendReady)
        p.begin(400f, 500f, 0f)
        p.move(400f, 360f, 0f)
        assertTrue(p.appendReady)
        p.move(400f, 490f, 0f)
        assertFalse(p.appendReady)
        p.stop()
        assertEquals(688f, p.topOf(2) + 700 * p.scale, .01f)
    }

    @Test fun aLoopMustNotRevealItsBoundingBox() {
        fun point(x: Int, y: Int) = InkPoint(x.toFloat(), y.toFloat(), .5f, 0f)
        assertTrue(isBoxSelection(listOf(point(5, 6), point(125, 81), point(245, 156))))
        assertTrue(isBoxSelection(listOf(point(210, 84), point(42, 24))))
        assertFalse(isBoxSelection(listOf(point(5, 6), point(125, 81), point(5, 156), point(5, 6))))
        assertFalse(isBoxSelection(listOf(point(5, 6), point(6, 7))))
        assertFalse(isBoxSelection(emptyList()))
    }
}
