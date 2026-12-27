package cn.mathnote.ink

import kotlin.math.ceil
import kotlin.math.hypot
import kotlin.math.max

/**
 * Point-level ink eraser working in page coordinates.
 *
 * A stroke touched by the eraser is resampled only along the segments that intersect the eraser disc, the
 * points inside the disc are removed and the remaining contiguous runs become separate strokes. Strokes
 * outside the eraser keep their identity and cached render commands. When nothing is hit the input list
 * instance is returned unchanged, which callers use to detect a no-op.
 */
object InkEraser {
    /** Eraser radius in document units (the page is 820 x 1160). */
    const val DEFAULT_RADIUS = 20f
    private const val SAMPLE_STEP = 2f
    private const val EPSILON = 1e-4f

    fun erase(
        strokes: List<InkStroke>,
        x: Float,
        y: Float,
        radius: Float = DEFAULT_RADIUS,
    ): List<InkStroke> {
        if (strokes.isEmpty()) return strokes
        val r = max(0.5f, radius)
        val r2 = r * r
        var changed = false
        val result = ArrayList<InkStroke>(strokes.size)
        for (stroke in strokes) {
            if (!intersects(stroke, x, y, r2)) {
                result += stroke
                continue
            }
            changed = true
            result += carve(stroke, x, y, r2)
        }
        return if (changed) result else strokes
    }

    private fun intersects(stroke: InkStroke, cx: Float, cy: Float, r2: Float): Boolean {
        val points = stroke.points
        if (points.isEmpty()) return false
        if (points.size == 1) return distanceSquared(points[0].x, points[0].y, cx, cy) <= r2
        for (i in 0 until points.size - 1) {
            val a = points[i]
            val b = points[i + 1]
            if (segmentDistanceSquared(cx, cy, a.x, a.y, b.x, b.y) <= r2) return true
        }
        return false
    }

    private fun carve(stroke: InkStroke, cx: Float, cy: Float, r2: Float): List<InkStroke> {
        val points = stroke.points
        if (points.size == 1) {
            return if (distanceSquared(points[0].x, points[0].y, cx, cy) <= r2) {
                emptyList()
            } else {
                listOf(stroke)
            }
        }
        val fragments = mutableListOf<InkStroke>()
        var fragment = mutableListOf<InkPoint>()

        fun flush() {
            if (fragment.isNotEmpty()) {
                fragments += InkStroke(fragment, stroke.color, stroke.size, stroke.brush)
                fragment = mutableListOf()
            }
        }

        fun append(x: Float, y: Float, pressure: Float, timestamp: Float) {
            val last = fragment.lastOrNull()
            if (last != null && hypot(x - last.x, y - last.y) <= EPSILON) return
            fragment += InkPoint(x, y, pressure, timestamp)
        }

        fun keep(x: Float, y: Float, pressure: Float, timestamp: Float) {
            if (distanceSquared(x, y, cx, cy) <= r2) flush() else append(x, y, pressure, timestamp)
        }

        keep(points[0].x, points[0].y, points[0].pressure, points[0].timestamp)
        for (i in 0 until points.size - 1) {
            val a = points[i]
            val b = points[i + 1]
            val segmentLength = hypot(b.x - a.x, b.y - a.y)
            if (segmentLength <= EPSILON) {
                keep(b.x, b.y, b.pressure, b.timestamp)
                continue
            }
            if (segmentDistanceSquared(cx, cy, a.x, a.y, b.x, b.y) > r2) {
                // Both endpoints and the whole segment are outside the eraser: keep the original data.
                keep(b.x, b.y, b.pressure, b.timestamp)
                continue
            }
            val steps = max(1, ceil(segmentLength / SAMPLE_STEP).toInt())
            for (step in 1 until steps) {
                val t = step.toFloat() / steps
                keep(
                    a.x + (b.x - a.x) * t,
                    a.y + (b.y - a.y) * t,
                    a.pressure + (b.pressure - a.pressure) * t,
                    a.timestamp + (b.timestamp - a.timestamp) * t,
                )
            }
            keep(b.x, b.y, b.pressure, b.timestamp)
        }
        flush()
        return fragments
    }

    private fun distanceSquared(px: Float, py: Float, cx: Float, cy: Float): Float {
        val dx = px - cx
        val dy = py - cy
        return dx * dx + dy * dy
    }

    private fun segmentDistanceSquared(
        px: Float,
        py: Float,
        ax: Float,
        ay: Float,
        bx: Float,
        by: Float,
    ): Float {
        val abx = bx - ax
        val aby = by - ay
        val lengthSquared = abx * abx + aby * aby
        if (lengthSquared <= EPSILON) return distanceSquared(px, py, ax, ay)
        val t = (((px - ax) * abx + (py - ay) * aby) / lengthSquared).coerceIn(0f, 1f)
        return distanceSquared(px, py, ax + abx * t, ay + aby * t)
    }
}
