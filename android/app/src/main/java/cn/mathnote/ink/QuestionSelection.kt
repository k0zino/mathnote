package cn.mathnote.ink

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.DashPathEffect
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RectF
import kotlin.math.abs
import kotlin.math.ceil
import kotlin.math.hypot

/** A completed question keeps only this local link. Its bitmap can be discarded. */
data class QuestionSource(val pageId: String, val label: String, val x: Float, val y: Float)

data class QuestionClip(val source: QuestionSource, val image: Bitmap) {
    val label get() = source.label
}

/** A diagonal stroke is a quick box selection. A loop is always masked to
 * its own outline, including inside the image that will be sent to the API. */
internal fun isBoxSelection(points: List<InkPoint>): Boolean {
    if (points.size < 2) return false
    val start = points.first()
    val dx = points.last().x - start.x
    val dy = points.last().y - start.y
    val span = hypot(dx, dy)
    return span > 12 && points.all {
        abs((it.x - start.x) * dy - (it.y - start.y) * dx) < span * maxOf(3f, .045f * span)
    }
}

internal class QuestionSelection {
    private val path = Path()
    private val brush = Paint(Paint.ANTI_ALIAS_FLAG)

    private fun update(points: List<InkPoint>) {
        path.rewind()
        path.fillType = Path.FillType.EVEN_ODD
        if (isBoxSelection(points)) {
            val a = points.first()
            val b = points.last()
            path.addRect(minOf(a.x, b.x), minOf(a.y, b.y), maxOf(a.x, b.x), maxOf(a.y, b.y), Path.Direction.CW)
        } else if (points.isNotEmpty()) {
            path.moveTo(points[0].x, points[0].y)
            for (i in 1 until points.size) path.lineTo(points[i].x, points[i].y)
            path.close()
        }
    }

    fun draw(canvas: Canvas, points: List<InkPoint>, unit: Float) {
        update(points)
        brush.style = Paint.Style.FILL
        brush.pathEffect = null
        brush.color = 0x153a69d9
        canvas.drawPath(path, brush)
        brush.style = Paint.Style.STROKE
        brush.color = 0xff3867d9.toInt()
        brush.strokeWidth = 1.5f * unit
        brush.pathEffect = DashPathEffect(floatArrayOf(6f * unit, 4f * unit), 0f)
        canvas.drawPath(path, brush)
    }

    fun capture(
        points: List<InkPoint>, pageId: String, label: String, pageScale: Float, paintPage: (Canvas, Float) -> Unit,
    ): QuestionClip? {
        update(points)
        val bounds = RectF()
        // API 35 still exposes only the two-argument Android Path overload.
        @Suppress("DEPRECATION")
        path.computeBounds(bounds, true)
        if (bounds.width() < 6 || bounds.height() < 6) return null
        bounds.inset(-6f, -6f)
        val scale = minOf(pageScale.coerceIn(3f, 12f), 1760f / maxOf(bounds.width(), bounds.height()))
        val bitmap = Bitmap.createBitmap(ceil(bounds.width() * scale).toInt(),
            ceil(bounds.height() * scale).toInt(), Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bitmap)
        canvas.drawColor(Color.WHITE)
        canvas.scale(scale, scale)
        canvas.translate(-bounds.left, -bounds.top)
        canvas.clipPath(path)
        paintPage(canvas, scale)
        return QuestionClip(QuestionSource(pageId, label, bounds.centerX(), bounds.centerY()), bitmap)
    }
}
