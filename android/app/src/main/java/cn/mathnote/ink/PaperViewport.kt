package cn.mathnote.ink

import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

internal const val MAX_ZOOM = 8

/** One scroll position for the entire notebook. Page heights are normalised to
 * PAGE_WIDTH. Only the gutter and pull threshold live in screen coordinates.
 * Accumulate offsets as doubles: at 8x near page 2000 a Float loses pen precision. */
internal class PaperViewport(private val density: Float) {
    private val gap = 12f * density
    private var width = 0f
    private var height = 0f
    private var wholePage = false
    private var starts = doubleArrayOf(0.0, PAGE_HEIGHT.toDouble())
    private var reference = 0
    private val last get() = starts.size - 2
    private val fit get() = (width - 2 * gap).coerceAtLeast(1f) / PAGE_WIDTH
    private val whole get() = min(fit, (height - 2 * gap).coerceAtLeast(1f) / pageHeight(reference))
    var scale = 1f
        private set
    var left = 0f
        private set
    var position = 0.0
    val top get() = position.toFloat()
    val zoomPercent get() = (100 * scale / fit).roundToInt()
    private val spaceY get() = height - starts.last() * scale - last * gap
    private val topRange get() = min(gap.toDouble(), spaceY - gap)..max(gap.toDouble(), spaceY - gap)

    private fun pageHeight(index: Int) = (starts[index + 1] - starts[index]).toFloat()
    private fun offset(index: Int) = starts[index] * scale + index * gap
    fun topOf(index: Int) = (position + offset(index)).toFloat()

    fun setPages(heights: FloatArray, index: Int) {
        require(heights.isNotEmpty())
        starts = DoubleArray(heights.size + 1)
        heights.forEachIndexed { i, h -> starts[i + 1] = starts[i] + h }
        jump(index)
    }

    /** Find the closest sheet, including when the midpoint falls in a gap. */
    fun nearest(y: Float = height / 2): Int {
        var low = 0
        var high = last
        while (low < high) {
            val middle = (low + high + 1) / 2
            if (topOf(middle) - gap / 2 <= y) low = middle else high = middle - 1
        }
        return low
    }

    fun visible(margin: Float = 0f): IntRange = nearest(-margin)..nearest(height + margin)

    // The preload range can include a neighbour whose edge just touches the
    // viewport. Undo should reveal that page, but leave a visible seam alone.
    fun isVisible(index: Int): Boolean {
        val top = topOf(index)
        return top < height - .5f && top + pageHeight(index) * scale > .5f
    }

    fun hit(x: Float, y: Float): Int? {
        if (x !in left..(left + PAGE_WIDTH * scale)) return null
        val i = nearest(y)
        val localY = y - topOf(i)
        return if (localY in 0f..pageHeight(i) * scale) i else null
    }

    // Split the anchor into paper units and screen pixels. A pivot inside
    // a gutter keeps even the partial gap at its original screen size.
    private class Anchor(val paper: Double, val fixed: Double) {
        fun offset(scale: Float) = paper * scale + fixed
    }

    private fun anchor(y: Float): Anchor {
        val page = nearest(y)
        val distance = y - position
        val paper = ((distance - page * gap) / scale).coerceIn(starts[page], starts[page + 1])
        return Anchor(paper, distance - paper * scale)
    }

    var navigating = false
        private set
    var pinching = false
        private set
    var pull = 0f
        private set
    private var startScale = 1f
    private var startLeft = 0f
    private var anchorY = Anchor(0.0, 0.0)
    private var focusX = 0f
    private var focusY = 0f
    private var span = 0f

    private fun boundX(x: Float): Float {
        val space = width - PAGE_WIDTH * scale
        // Permit off-centre writing even if the entire sheet fits, but never lose it.
        val slack = min(width, PAGE_WIDTH * scale) * .32f
        return x.coerceIn(min(0f, space) - slack, max(0f, space) + slack)
    }

    private fun boundScale(value: Float) = value.coerceIn(min(whole, fit * .35f), fit * MAX_ZOOM)

    fun zoomBy(factor: Float) {
        if (width <= 0 || height <= 0) return
        stop()
        val cx = if (width / 2 in left..left + PAGE_WIDTH * scale) width / 2
            else (max(0f, left) + min(width, left + PAGE_WIDTH * scale)) / 2
        val end = position + height - spaceY
        val cy = if (height / 2 >= position && height / 2 <= end) height / 2
            else ((max(0.0, position) + min(height.toDouble(), end)) / 2).toFloat()
        val point = anchor(cy)
        val before = scale
        scale = boundScale(before * factor)
        left = boundX(cx - (cx - left) * scale / before)
        position = (cy - point.offset(scale)).coerceIn(topRange)
        wholePage = false
    }

    /** Return to the original question at the reader's chosen magnification. */
    fun reveal(x: Float, y: Float, index: Int = 0) {
        stop()
        val spaceX = width - PAGE_WIDTH * scale
        left = if (spaceX >= 2 * gap) spaceX / 2 else (width / 2 - x * scale).coerceIn(spaceX - gap, gap)
        position = if (spaceY >= 2 * gap) spaceY / 2 else (height / 2 - y * scale - offset(index)).coerceIn(topRange)
    }

    fun resize(w: Int, h: Int) {
        if (w <= 0 || h <= 0) return
        stop()
        val shouldReset = width == 0f
        val center = (width / 2 - left) / scale
        val point = anchor(gap)
        val zoom = scale / fit
        width = w.toFloat()
        height = h.toFloat()
        if (shouldReset) reset(!wholePage, reference)
        else {
            scale = if (wholePage) whole else boundScale(zoom * fit)
            left = boundX(width / 2 - center * scale)
            position = if (spaceY >= gap * 2) spaceY / 2 else (gap - point.offset(scale)).coerceIn(topRange)
        }
    }

    fun reset(fitWidth: Boolean, index: Int = reference) {
        stop()
        reference = index
        wholePage = !fitWidth
        scale = if (wholePage) whole else fit
        left = (width - PAGE_WIDTH * scale) / 2
        jump(index)
    }

    /** Only explicit thumbnail navigation and document edits call this. */
    fun jump(index: Int) {
        stop()
        reference = index
        if (wholePage) {
            scale = whole
            left = (width - PAGE_WIDTH * scale) / 2
        }
        val align = max(gap, (height - pageHeight(index) * scale) / 2)
        position = if (spaceY >= gap * 2) spaceY / 2 else (align - offset(index)).coerceIn(topRange)
    }

    fun begin(x: Float, y: Float, distance: Float) {
        stop()
        navigating = true
        startScale = scale
        startLeft = left
        anchorY = anchor(y)
        focusX = x
        focusY = y
        span = distance
    }

    fun move(x: Float, y: Float, distance: Float) {
        if (!navigating) return
        if (span > 0 && distance > 0) {
            // Switching from two-finger scrolling to a pinch disarms page creation
            // for this whole gesture, even if the fingers close again.
            if (abs(distance - span) > 5 * density) pinching = true
            if (pinching) scale = boundScale(startScale * distance / span)
            left = boundX(x - (focusX - startLeft) * scale / startScale)
            wholePage = false
        }
        val intended = y - anchorY.offset(scale)
        val constrained = intended.coerceIn(topRange)
        val beyond = (intended - constrained).toFloat()
        pull = if (pinching || abs(y - focusY) <= abs(x - focusX)) 0f
        else 100 * density * beyond / (110 * density + abs(beyond))
        position = constrained + pull
    }

    val appendReady get() = navigating && !pinching && pull <= -52 * density

    /** Momentum stops at the edge. Only a release while pulling can add a page. */
    fun settle(velocityY: Float): Double {
        val glide = if (pull != 0f || pinching) 0f else velocityY.coerceIn(-6500 * density, 6500 * density) * .22f
        stop()
        return (position + glide).coerceIn(topRange)
    }

    fun stop() {
        position -= pull
        navigating = false
        pinching = false
        pull = 0f
    }
}
