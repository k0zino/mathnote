package cn.mathnote.ink

import android.content.Context
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Path
import android.util.AttributeSet
import android.view.MotionEvent as AndroidMotionEvent
import android.view.View
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

const val PAGE_WIDTH = 820f
const val PAGE_HEIGHT = 1160f

private const val STYLUS_BUTTON_MASK =
    AndroidMotionEvent.BUTTON_STYLUS_PRIMARY or AndroidMotionEvent.BUTTON_STYLUS_SECONDARY

enum class InkBrush(val id: Int, val label: String) {
    Pen(0, "压感笔"),
    Ballpoint(1, "圆珠笔"),
    Fountain(2, "钢笔"),
    Highlighter(3, "荧光笔"),
}

data class InkPoint(val x: Float, val y: Float, val pressure: Float, val timestamp: Float)

data class InkStroke(
    val points: MutableList<InkPoint>,
    val color: Int,
    val size: Float,
    val brush: InkBrush,
    var commands: FloatArray? = null,
)

fun copyInkStroke(stroke: InkStroke): InkStroke = InkStroke(
    points = stroke.points.map { it.copy() }.toMutableList(),
    color = stroke.color,
    size = stroke.size,
    brush = stroke.brush,
    commands = null,
)

class InkSurfaceView @JvmOverloads constructor(
    context: Context,
    attrs: AttributeSet? = null,
) : View(context, attrs) {
    var brush = InkBrush.Pen
    var inkColor = Color.rgb(35, 38, 43)
    var strokeSize = 1f
    var eraserRadius = InkEraser.DEFAULT_RADIUS
    var deskColor = Color.rgb(241, 243, 247)
        set(value) {
            if (field != value) { field = value; invalidate() }
        }
    var paperGrid = false
        set(value) {
            if (field != value) { field = value; invalidate() }
        }
    private val gridPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        color = Color.rgb(226, 232, 243)
        strokeWidth = .55f
    }

    /** When true every pointer erases without changing the selected brush. */
    var isEraserTool = false

    /** When true finger touches are ignored for drawing and only a stylus (or mouse) can write. */
    var stylusOnly = false

    var onStrokeFinished: ((List<InkStroke>) -> Unit)? = null
    var onPressureChanged: ((Float) -> Unit)? = null
    var onErasingChanged: ((Boolean) -> Unit)? = null

    private val strokes = mutableListOf<InkStroke>()
    private var current: InkStroke? = null
    private var activePointerId = AndroidMotionEvent.INVALID_POINTER_ID
    private var activeToolType = StylusToolTypes.UNKNOWN
    private var activeErase = false
    private var gestureMutated = false
    private var erasingReported = false
    private val palmGate = StylusPalmGate()
    private var hasEraseCursor = false
    private var eraseX = 0f
    private var eraseY = 0f
    private var lastPressureTimestamp = 0L
    private var pageScale = 1f
    private var pageLeft = 0f
    private var pageTop = 0f
    private var loadedNotebookId: String? = null
    private var loadedPageId: String? = null
    private var loadedRevision = -1

    private val pagePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.WHITE }
    private val borderPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        color = Color.rgb(220, 223, 228)
        style = Paint.Style.STROKE
        strokeWidth = 1f
    }
    private val renderer = StrokeRenderer()
    private val eraserFillPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        color = Color.argb(36, 70, 80, 100)
        style = Paint.Style.FILL
    }
    private val eraserRingPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        color = Color.argb(170, 70, 80, 100)
        style = Paint.Style.STROKE
        strokeWidth = 2.5f
    }
    private var fitWidth = false
    private var position = 0f

    fun setViewport(wide: Boolean, fraction: Float) {
        if (fitWidth == wide && position == fraction) return
        fitWidth = wide
        position = fraction
        layoutPage(width, height)
        invalidate()
    }

    fun loadPage(
        notebookId: String,
        pageId: String,
        pageStrokes: List<InkStroke>,
        revision: Int,
    ) {
        if (loadedNotebookId == notebookId && loadedPageId == pageId && loadedRevision == revision) {
            return
        }
        loadedNotebookId = notebookId
        loadedPageId = pageId
        loadedRevision = revision
        strokes.clear()
        strokes += pageStrokes.map(::copyInkStroke)
        resetGestureState()
        parent.requestDisallowInterceptTouchEvent(false)
        onPressureChanged?.invoke(0f)
        invalidate()
    }

    fun snapshotStrokes(): List<InkStroke> = strokes.map(::copyInkStroke)

    override fun onSizeChanged(width: Int, height: Int, oldWidth: Int, oldHeight: Int) {
        layoutPage(width, height)
    }

    private fun layoutPage(width: Int, height: Int) {
        val usableWidth = max(1f, width - 32f)
        val usableHeight = max(1f, height - 32f)
        pageScale = if (fitWidth) usableWidth / PAGE_WIDTH else min(usableWidth / PAGE_WIDTH, usableHeight / PAGE_HEIGHT)
        pageLeft = (width - PAGE_WIDTH * pageScale) / 2f
        val overflow = PAGE_HEIGHT * pageScale - usableHeight
        pageTop = if (overflow > 0) 16f - position * overflow else (height - PAGE_HEIGHT * pageScale) / 2f
    }

    override fun onDraw(canvas: Canvas) {
        super.onDraw(canvas)
        canvas.save()
        canvas.clipRect(0, 0, width, height)
        canvas.drawColor(deskColor)
        canvas.save()
        canvas.translate(pageLeft, pageTop)
        canvas.scale(pageScale, pageScale)
        canvas.drawRect(0f, 0f, PAGE_WIDTH, PAGE_HEIGHT, pagePaint)
        canvas.clipRect(0f, 0f, PAGE_WIDTH, PAGE_HEIGHT)
        if (paperGrid) {
            for (x in 20 until PAGE_WIDTH.toInt() step 20)
                canvas.drawLine(x.toFloat(), 0f, x.toFloat(), PAGE_HEIGHT, gridPaint)
            for (y in 20 until PAGE_HEIGHT.toInt() step 20)
                canvas.drawLine(0f, y.toFloat(), PAGE_WIDTH, y.toFloat(), gridPaint)
        }
        for (stroke in strokes) renderer.drawStroke(canvas, stroke)
        current?.let { renderer.drawStroke(canvas, it) }
        if (activeErase && hasEraseCursor) {
            canvas.drawCircle(eraseX, eraseY, eraserRadius, eraserFillPaint)
            canvas.drawCircle(eraseX, eraseY, eraserRadius, eraserRingPaint)
        }
        canvas.restore()
        canvas.drawRect(pageLeft, pageTop, pageLeft + PAGE_WIDTH * pageScale,
            pageTop + PAGE_HEIGHT * pageScale, borderPaint)
        canvas.restore()
    }

    override fun onTouchEvent(event: AndroidMotionEvent): Boolean {
        when (event.actionMasked) {
            AndroidMotionEvent.ACTION_DOWN -> {
                val index = event.actionIndex
                val toolType = event.getToolType(index)
                if (StylusToolTypes.isStylus(toolType)) {
                    return handleStylusDown(event, index)
                }
                if (activePointerId != AndroidMotionEvent.INVALID_POINTER_ID) return true
                if (StylusToolTypes.isFinger(toolType) &&
                    (stylusOnly || palmGate.shouldRejectFinger(event.eventTime))
                ) {
                    return true
                }
                startGesture(event, index)
                return true
            }

            AndroidMotionEvent.ACTION_POINTER_DOWN -> {
                // A resting palm that went down first may already own the gesture; a stylus pointer
                // appearing later always takes over and discards that unfinished finger stroke.
                val index = event.actionIndex
                if (StylusToolTypes.isStylus(event.getToolType(index))) {
                    return handleStylusDown(event, index)
                }
                return true
            }

            AndroidMotionEvent.ACTION_MOVE -> {
                if (activePointerId == AndroidMotionEvent.INVALID_POINTER_ID) return true
                val index = event.findPointerIndex(activePointerId)
                if (index < 0) return true
                val wantErase = shouldErase(event, index)
                if (wantErase != activeErase) {
                    switchGestureMode(wantErase, event, index)
                    return true
                }
                if (activeErase) {
                    for (history in 0 until event.historySize) {
                        eraseAt(event.getHistoricalX(index, history), event.getHistoricalY(index, history))
                    }
                    eraseAt(event.getX(index), event.getY(index))
                    invalidate()
                } else {
                    for (history in 0 until event.historySize) addPoint(event, index, history, false)
                    addPoint(event, index, -1, false)
                }
                return true
            }

            AndroidMotionEvent.ACTION_UP -> {
                val index = event.findPointerIndex(activePointerId)
                if (index < 0) return true
                finishGesture(event, index)
                return true
            }

            AndroidMotionEvent.ACTION_POINTER_UP -> {
                val index = event.actionIndex
                if (event.getPointerId(index) == activePointerId) finishGesture(event, index)
                return true
            }

            AndroidMotionEvent.ACTION_CANCEL -> {
                val stylus = StylusToolTypes.isStylus(activeToolType)
                val mutated = gestureMutated
                resetGestureState()
                parent.requestDisallowInterceptTouchEvent(false)
                if (stylus) palmGate.onStylusUp(event.eventTime)
                if (mutated) onStrokeFinished?.invoke(snapshotStrokes())
                invalidate()
                return true
            }
        }
        return super.onTouchEvent(event)
    }

    private fun handleStylusDown(event: AndroidMotionEvent, index: Int): Boolean {
        palmGate.onStylusDown()
        if (activePointerId != AndroidMotionEvent.INVALID_POINTER_ID) {
            if (StylusToolTypes.isStylus(activeToolType)) return true
            // Hand over from a finger/mouse gesture (for example a palm resting before the pen lands).
            val mutated = gestureMutated
            resetGestureState()
            if (mutated) onStrokeFinished?.invoke(snapshotStrokes())
        }
        startGesture(event, index)
        return true
    }

    private fun startGesture(event: AndroidMotionEvent, index: Int) {
        activePointerId = event.getPointerId(index)
        activeToolType = event.getToolType(index)
        gestureMutated = false
        current = null
        parent.requestDisallowInterceptTouchEvent(true)
        activeErase = shouldErase(event, index)
        if (activeErase) {
            beginErasing()
            eraseAt(event.getX(index), event.getY(index))
        } else {
            beginInk()
            addPoint(event, index, -1, true)
        }
        invalidate()
    }

    private fun switchGestureMode(wantErase: Boolean, event: AndroidMotionEvent, index: Int) {
        if (wantErase) {
            // Stylus side button pressed mid-stroke: keep the ink drawn so far and start erasing.
            current?.let {
                if (it.points.isNotEmpty()) {
                    strokes += it
                    gestureMutated = true
                }
            }
            current = null
            activeErase = true
            beginErasing()
            eraseAt(event.getX(index), event.getY(index))
        } else {
            // Button released or temporary eraser tip lifted mid-gesture: resume writing.
            activeErase = false
            hasEraseCursor = false
            beginInk()
            addPoint(event, index, -1, true)
        }
        invalidate()
    }

    private fun finishGesture(event: AndroidMotionEvent, index: Int) {
        val stylus = StylusToolTypes.isStylus(activeToolType)
        if (activeErase) {
            eraseAt(event.getX(index), event.getY(index))
        } else {
            addPoint(event, index, -1, false)
            current?.let {
                if (it.points.isNotEmpty()) {
                    strokes += it
                    gestureMutated = true
                }
            }
            current = null
        }
        val mutated = gestureMutated
        resetGestureState()
        if (stylus) palmGate.onStylusUp(event.eventTime)
        parent.requestDisallowInterceptTouchEvent(false)
        if (mutated) onStrokeFinished?.invoke(snapshotStrokes())
        invalidate()
    }

    private fun resetGestureState() {
        current = null
        activePointerId = AndroidMotionEvent.INVALID_POINTER_ID
        activeToolType = StylusToolTypes.UNKNOWN
        activeErase = false
        gestureMutated = false
        hasEraseCursor = false
        if (erasingReported) {
            erasingReported = false
            onErasingChanged?.invoke(false)
        }
    }

    private fun shouldErase(event: AndroidMotionEvent, index: Int): Boolean {
        if (isEraserTool) return true
        return StylusToolTypes.wantsTemporaryErase(
            event.getToolType(index),
            (event.buttonState and STYLUS_BUTTON_MASK) != 0,
        )
    }

    private fun beginErasing() {
        hasEraseCursor = false
        if (!erasingReported) {
            erasingReported = true
            onErasingChanged?.invoke(true)
        }
    }

    private fun beginInk() {
        current = InkStroke(mutableListOf(), inkColor, strokeSize, brush)
        if (erasingReported) {
            erasingReported = false
            onErasingChanged?.invoke(false)
        }
    }

    private fun eraseAt(rawX: Float, rawY: Float): Boolean {
        val x = (rawX - pageLeft) / pageScale
        val y = (rawY - pageTop) / pageScale
        eraseX = x
        eraseY = y
        hasEraseCursor = true
        val updated = InkEraser.erase(strokes, x, y, eraserRadius)
        if (updated === strokes) return false
        strokes.clear()
        strokes += updated
        gestureMutated = true
        return true
    }

    private fun addPoint(event: AndroidMotionEvent, index: Int, history: Int, first: Boolean) {
        val historical = history >= 0
        val rawX = if (historical) event.getHistoricalX(index, history) else event.getX(index)
        val rawY = if (historical) event.getHistoricalY(index, history) else event.getY(index)
        val rawPressure = if (historical) event.getHistoricalPressure(index, history) else event.getPressure(index)
        val timestamp = if (historical) event.getHistoricalEventTime(history) else event.eventTime
        val toolType = event.getToolType(index)
        val stylus = StylusToolTypes.isStylus(toolType)
        var pressure = if (stylus) rawPressure.coerceIn(0.05f, 1f) else 0.5f
        if (first && pressure < 0.25f) pressure = 0.25f
        if (timestamp - lastPressureTimestamp >= 80) {
            onPressureChanged?.invoke(pressure)
            lastPressureTimestamp = timestamp
        }

        val stroke = current ?: return
        val point = InkPoint((rawX - pageLeft) / pageScale, (rawY - pageTop) / pageScale,
            pressure, timestamp.toFloat())
        stroke.points.lastOrNull()?.let {
            val dx = point.x - it.x
            val dy = point.y - it.y
            if (dx * dx + dy * dy < 0.09f) return
        }
        stroke.points += point
        stroke.commands = null
        invalidate()
    }

}

internal class StrokeRenderer {
    private val path = Path()
    private val inkPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.FILL }

    private fun commandsFor(stroke: InkStroke): FloatArray {
        stroke.commands?.let { return it }
        val packedPoints = FloatArray(stroke.points.size * 4)
        stroke.points.forEachIndexed { index, point ->
            packedPoints[index * 4] = point.x
            packedPoints[index * 4 + 1] = point.y
            packedPoints[index * 4 + 2] = point.pressure
            packedPoints[index * 4 + 3] = point.timestamp
        }
        return InkNative.nativeRenderStroke(
            packedPoints, stroke.brush.id, stroke.size,
        ).also { stroke.commands = it }
    }

    fun drawStroke(canvas: Canvas, stroke: InkStroke) {
        val commands = commandsFor(stroke)
        inkPaint.color = stroke.color
        inkPaint.alpha = if (stroke.brush == InkBrush.Highlighter) 89 else 255
        path.rewind()
        var hasPath = false
        var index = 0
        while (index + 4 < commands.size) {
            when (commands[index].roundToInt()) {
                1 -> {
                    path.moveTo(commands[index + 1], commands[index + 2])
                    hasPath = true
                }
                2 -> path.lineTo(commands[index + 1], commands[index + 2])
                3 -> path.close()
                4 -> canvas.drawCircle(commands[index + 1], commands[index + 2],
                    commands[index + 3], inkPaint)
                5 -> canvas.drawRect(commands[index + 1], commands[index + 2],
                    commands[index + 1] + commands[index + 3],
                    commands[index + 2] + commands[index + 4], inkPaint)
            }
            index += 5
        }
        if (hasPath) canvas.drawPath(path, inkPaint)
    }
}
