package cn.mathnote.ink

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertSame
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.math.abs
import kotlin.math.hypot

class InkEraserTest {
    private val ink = 0xFF23262B.toInt()

    private fun strokeOf(
        vararg xs: Float,
        y: Float = 100f,
        brush: InkBrush = InkBrush.Pen,
        size: Float = 1.2f,
    ): InkStroke = InkStroke(
        points = xs.mapIndexed { index, x -> InkPoint(x, y, 0.5f, index * 8f) }.toMutableList(),
        color = ink,
        size = size,
        brush = brush,
    )

    @Test
    fun farAwayEraserLeavesStrokesUntouched() {
        val strokes = listOf(strokeOf(0f, 50f, 100f), strokeOf(300f, 400f, y = 500f))

        val result = InkEraser.erase(strokes, x = 700f, y = 900f)

        assertSame(strokes, result)
    }

    @Test
    fun emptyInputIsReturnedAsIs() {
        val strokes = emptyList<InkStroke>()

        assertSame(strokes, InkEraser.erase(strokes, 0f, 0f))
    }

    @Test
    fun erasingDotRemovesSinglePointStroke() {
        val dot = strokeOf(200f, y = 200f)

        val result = InkEraser.erase(listOf(dot), x = 205f, y = 205f, radius = 15f)

        assertTrue(result.isEmpty())
    }

    @Test
    fun dotOutsideEraserIsUntouched() {
        val dot = strokeOf(200f, y = 200f)
        val strokes = listOf(dot)

        val result = InkEraser.erase(strokes, x = 260f, y = 200f, radius = 20f)

        assertSame(strokes, result)
    }

    @Test
    fun erasingMiddleOfStrokeSplitsIntoTwoFragments() {
        val stroke = strokeOf(0f, 20f, 40f, 60f, 80f, 100f, 120f, 140f, 160f, 180f, 200f)
        val strokes = listOf(stroke)

        val result = InkEraser.erase(strokes, x = 100f, y = 100f, radius = 20f)

        assertEquals(2, result.size)
        val left = result[0]
        val right = result[1]
        assertTrue(left.points.isNotEmpty())
        assertTrue(right.points.isNotEmpty())
        assertTrue(left.points.all { abs(it.x - 100f) >= 20f - 0.01f })
        assertTrue(right.points.all { abs(it.x - 100f) >= 20f - 0.01f })
        assertTrue(left.points.zipWithNext().all { (a, b) -> a.x < b.x })
        assertTrue(right.points.zipWithNext().all { (a, b) -> a.x < b.x })
        assertEquals(0f, left.points.first().x, 0.001f)
        assertTrue(left.points.last().x < 80f)
        assertTrue(right.points.first().x > 120f)
        assertEquals(200f, right.points.last().x, 0.001f)
    }

    @Test
    fun splitFragmentsKeepStrokeStyleAndDropCachedCommands() {
        val stroke = strokeOf(0f, 50f, 100f, 150f, 200f, brush = InkBrush.Fountain, size = 1.8f)
        stroke.commands = floatArrayOf(1f, 2f, 3f)

        val result = InkEraser.erase(listOf(stroke), x = 100f, y = 100f, radius = 20f)

        assertEquals(2, result.size)
        result.forEach { fragment ->
            assertEquals(ink, fragment.color)
            assertEquals(1.8f, fragment.size, 0.0001f)
            assertEquals(InkBrush.Fountain, fragment.brush)
            assertEquals(null, fragment.commands)
        }
    }

    @Test
    fun longSegmentIsCutEvenWhenEndpointsAreFarFromEraser() {
        val stroke = strokeOf(0f, 300f)
        val strokes = listOf(stroke)

        val result = InkEraser.erase(strokes, x = 150f, y = 100f, radius = 20f)

        assertEquals(2, result.size)
        result.forEach { fragment ->
            fragment.points.forEach { point ->
                val distance = hypot(point.x - 150f, point.y - 100f)
                assertTrue("point at ${point.x} should be outside eraser", distance >= 20f - 0.01f)
            }
        }
        assertTrue(result[0].points.first().x == 0f)
        assertTrue(result[1].points.last().x == 300f)
    }

    @Test
    fun erasingAtEndTrimsStroke() {
        val stroke = strokeOf(0f, 25f, 50f, 75f, 100f)

        val result = InkEraser.erase(listOf(stroke), x = 100f, y = 100f, radius = 20f)

        assertEquals(1, result.size)
        val trimmed = result[0]
        assertTrue(trimmed.points.isNotEmpty())
        assertTrue(trimmed.points.all { it.x < 80f })
        assertTrue(trimmed.points.first().x == 0f)
        assertFalse(trimmed.points.any { it.x >= 80f })
    }

    @Test
    fun unrelatedStrokesKeepTheirIdentity() {
        val untouched = strokeOf(0f, 50f, 100f, y = 300f)
        val erased = strokeOf(300f, 350f, 400f, y = 300f)

        val result = InkEraser.erase(listOf(untouched, erased), x = 350f, y = 300f, radius = 20f)

        assertEquals(3, result.size)
        assertSame(untouched, result[0])
        assertTrue(result[1].points.isNotEmpty())
        assertTrue(result[2].points.isNotEmpty())
        assertTrue(result.drop(1).all { fragment -> fragment.points.none { it.x in 330f..370f } })
    }

    @Test
    fun verticalStrokeIsCutAsWell() {
        val stroke = InkStroke(
            points = mutableListOf(
                InkPoint(50f, 0f, 0.5f, 0f),
                InkPoint(50f, 100f, 0.5f, 10f),
                InkPoint(50f, 200f, 0.5f, 20f),
            ),
            color = ink,
            size = 1f,
            brush = InkBrush.Pen,
        )

        val result = InkEraser.erase(listOf(stroke), x = 50f, y = 100f, radius = 20f)

        assertEquals(2, result.size)
        result.forEach { fragment ->
            fragment.points.forEach { point ->
                assertTrue(abs(point.y - 100f) >= 20f - 0.01f)
            }
        }
    }
}
