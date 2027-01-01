package cn.mathnote.ink

import android.animation.ValueAnimator
import android.animation.Animator
import android.animation.AnimatorListenerAdapter
import android.content.Context
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Path
import android.util.AttributeSet
import android.util.TypedValue
import android.view.HapticFeedbackConstants
import android.view.KeyEvent
import android.view.MotionEvent as AndroidMotionEvent
import android.view.VelocityTracker
import android.view.View
import android.view.animation.DecelerateInterpolator
import cn.mathnote.NotePage
import cn.mathnote.Notebook
import cn.mathnote.R
import kotlin.math.abs
import kotlin.math.hypot
import kotlin.math.pow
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
    val points: List<InkPoint>,
    val color: Int,
    val size: Float,
    val brush: InkBrush,
) {
    // Rendering cache, independent of the saved stroke and its equality.
    var commands: FloatArray? = null
}

/** Only the active pen owns a writable point buffer. Committed strokes and
 * eraser fragments can then be shared across the notebook's undo history. */
private class LiveStroke(color: Int, size: Float, brush: InkBrush) {
    val points = mutableListOf<InkPoint>()
    val stroke = InkStroke(points, color, size, brush)
}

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
    var paper = Paper.Plain
        set(value) {
            if (field != value) { field = value; invalidate() }
        }
    private val gridPaint = Paint(Paint.ANTI_ALIAS_FLAG)
    private val pdfs = mutableMapOf<Int, VisiblePdfPage>()
    var selecting = false
        set(value) {
            if (field != value) { cancelInput(); field = value }
        }
    var onSelection: ((QuestionClip?) -> Unit)? = null
    private val lasso = QuestionSelection()

    /** When true every pointer erases without changing the selected brush. */
    var isEraserTool = false

    /** When true finger touches are ignored for drawing and only a stylus (or mouse) can write. */
    var stylusOnly = false
        set(value) {
            if (field != value) { cancelInput(); field = value }
        }

    var onStrokeFinished: ((String, List<InkStroke>) -> Unit)? = null
    var onRead: ((String, Boolean) -> Unit)? = null
    var onAppend: (() -> Unit)? = null
    var onZoom: ((Int) -> Unit)? = null
    var onPenShortcut: (() -> Unit)? = null
    private var pages = emptyList<NotePage>()
    private var pageIndex = 0
    private var editIndex = -1
    private val editPage get() = pages[editIndex]
    private fun scaleOf(index: Int) = viewport.scale * (PAGE_WIDTH / pages[index].width)
    var onPressureChanged: ((Float) -> Unit)? = null
    var onErasingChanged: ((Boolean) -> Unit)? = null

    private val strokes = mutableListOf<InkStroke>()
    private var beforeErase: List<InkStroke>? = null
    private var current: LiveStroke? = null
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
    private val density = resources.displayMetrics.density
    private val viewport = PaperViewport(density)
    private val pageScale get() = scaleOf(editIndex)
    private val pageLeft get() = viewport.left
    private val pageTop get() = viewport.topOf(editIndex)
    private var velocityTracker: VelocityTracker? = null
    private var animation: ValueAnimator? = null
    private var fitRequest = -1
    private var revealRequest = 0
    private var appliedZoomSteps = 0
    private var reportedZoom = 0
    private var jumpRequest = 0
    private var shortcutArmed = false
    private val hintBackground = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = 0xdd292e38.toInt() }
    private val hintPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        typeface = resources.getFont(R.font.adwaita_sans)
        textAlign = Paint.Align.CENTER
        textSize = TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_SP, 14f, resources.displayMetrics)
        color = Color.WHITE
    }
    private var loadedNotebookId: String? = null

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
    fun setViewport(fitWidth: Boolean, request: Int, zoomSteps: Int) {
        if (request == fitRequest && appliedZoomSteps == zoomSteps) return
        cancelInput()
        if (request != fitRequest) viewport.reset(fitWidth, pageIndex)
        else viewport.zoomBy(1.25f.pow(zoomSteps - appliedZoomSteps))
        fitRequest = request
        appliedZoomSteps = zoomSteps
        invalidate()
    }

    fun reveal(source: QuestionSource, request: Int) {
        if (revealRequest == request || source.pageId != pages[pageIndex].id) return
        revealRequest = request
        cancelInput()
        val factor = PAGE_WIDTH / pages[pageIndex].width
        viewport.reveal(source.x * factor, source.y * factor, pageIndex)
        invalidate()
    }

    fun loadNotebook(notebook: Notebook, index: Int, jump: Int) {
        val changed = loadedNotebookId != notebook.id
        val incoming = notebook.pages
        if (!changed && pages === incoming && pageIndex == index && jumpRequest == jump) return
        val structure = changed || pages.size != incoming.size || (pages !== incoming &&
            pages.indices.any { pages[it].id != incoming[it].id })
        // A reading-page notification is not a navigation command. In
        // particular it must never snap the reader away from a page seam.
        if (structure || jump != jumpRequest || pages !== incoming) cancelInput()
        if (structure) {
            clearPdfs()
            viewport.setPages(FloatArray(incoming.size) {
                incoming[it].height * (PAGE_WIDTH / incoming[it].width)
            }, index)
        } else if (jump != jumpRequest || (index != pageIndex && !viewport.isVisible(index))) {
            viewport.jump(index)
        }
        if (pages !== incoming) editIndex = -1
        loadedNotebookId = notebook.id
        pages = incoming
        pageIndex = index
        jumpRequest = jump
        invalidate()
    }

    override fun onSizeChanged(width: Int, height: Int, oldWidth: Int, oldHeight: Int) {
        cancelInput()
        viewport.resize(width, height)
    }

    override fun onDetachedFromWindow() {
        cancelInput()
        clearPdfs()
        super.onDetachedFromWindow()
    }

    private fun clearPdfs() {
        pdfs.values.forEach { it.dispose() }
        pdfs.clear()
    }

    private fun preparePdfs(visible: IntRange, moving: Boolean) {
        val document = loadedNotebookId ?: return
        val nearby = viewport.visible(180 * density)
        val iterator = pdfs.iterator()
        while (iterator.hasNext()) {
            val (i, pdf) = iterator.next()
            if (i !in nearby) {
                pdf.dispose()
                iterator.remove()
            } else if (i !in visible) pdf.pause()
        }
        fun prepare(i: Int) {
            val page = pages[i]
            val number = page.pdfIndex ?: return
            val pdf = pdfs.getOrPut(i) { VisiblePdfPage(this, document, number) }
            pdf.prepare(maxOf(page.width, page.height) * scaleOf(i), moving)
        }
        for (i in visible) prepare(i)
        for (i in nearby) if (i !in visible) prepare(i)
    }

    private fun followReader(settled: Boolean) {
        if (pages.isEmpty()) return
        val index = viewport.nearest()
        if (index != pageIndex || settled) {
            pageIndex = index
            onRead?.invoke(pages[index].id, settled)
        }
    }

    private fun animateTop(start: Double, end: Double, durationMs: Long) {
        animation?.cancel()
        if (abs(end - start) < 1 || !ValueAnimator.areAnimatorsEnabled()) {
            viewport.position = end
            followReader(true)
            return
        }
        viewport.position = start
        animation = ValueAnimator.ofFloat(0f, 1f).apply {
            duration = durationMs
            interpolator = DecelerateInterpolator(1.6f)
            addUpdateListener {
                viewport.position = start + (end - start) * it.animatedFraction
                followReader(false)
                postInvalidateOnAnimation()
            }
            addListener(object : AnimatorListenerAdapter() {
                override fun onAnimationEnd(animation: Animator) {
                    followReader(true)
                    invalidate()
                }
            })
            start()
        }
    }

    private fun drawHint(canvas: Canvas) {
        val pull = viewport.pull
        val label = when {
            viewport.pinching -> "${viewport.zoomPercent}%"
            pull < -10 * density -> if (viewport.appendReady) "松手新建一页" else "继续上拉"
            pages.size > 1 && (viewport.navigating || animation?.isRunning == true) ->
                "${viewport.nearest() + 1} / ${pages.size}"
            else -> return
        }
        val halfWidth = hintPaint.measureText(label) / 2 + 16 * density
        val center = width / 2f
        val y = if (pull < 0) height - 28 * density else 28 * density
        val radius = 17 * density
        canvas.drawRoundRect(center - halfWidth, y - radius, center + halfWidth, y + radius,
            radius, radius, hintBackground)
        canvas.drawText(label, center, y - (hintPaint.ascent() + hintPaint.descent()) / 2, hintPaint)
    }

    // The editor and the AI clip use exactly the same paper + annotation pass.
    private fun drawContents(canvas: Canvas, scale: Float, index: Int) {
        val page = pages[index]
        val pdf = pdfs[index]
        canvas.clipRect(0f, 0f, page.width, page.height)
        if (pdf != null) {
            pdf.layer.draw(canvas, page.width, page.height, pdf.detail)
        } else {
            pagePaint.color = paper.sheet
            canvas.drawRect(0f, 0f, page.width, page.height, pagePaint)
            paper.drawGrid(canvas, gridPaint, scale)
        }
        for (stroke in if (index == editIndex) strokes else page.strokes) renderer.drawStroke(canvas, stroke)
    }

    override fun onDraw(canvas: Canvas) {
        super.onDraw(canvas)
        if (pages.isEmpty()) return
        canvas.save()
        canvas.clipRect(0, 0, width, height)
        canvas.drawColor(deskColor)
        val visible = viewport.visible()
        val moving = viewport.navigating || animation?.isRunning == true
        preparePdfs(visible, moving)
        for (i in visible) {
            val top = viewport.topOf(i)
            val scale = scaleOf(i)
            canvas.save()
            canvas.translate(pageLeft, top)
            canvas.scale(scale, scale)
            drawContents(canvas, scale, i)
            if (!moving) pdfs[i]?.refine(pageLeft, top, scale)
            if (i == editIndex) {
                current?.let {
                    if (selecting) lasso.draw(canvas, it.points, density / scale) else renderer.drawStroke(canvas, it.stroke)
                }
                if (activeErase && hasEraseCursor) {
                    canvas.drawCircle(eraseX, eraseY, eraserRadius, eraserFillPaint)
                    canvas.drawCircle(eraseX, eraseY, eraserRadius, eraserRingPaint)
                }
            }
            canvas.restore()
            canvas.drawRect(pageLeft, top, pageLeft + pages[i].width * scale,
                top + pages[i].height * scale, borderPaint)
        }
        drawHint(canvas)
        canvas.restore()
        if (!viewport.navigating && reportedZoom != viewport.zoomPercent) {
            reportedZoom = viewport.zoomPercent
            post { onZoom?.invoke(reportedZoom) }
        }
    }

    private fun cancelInk() {
        beforeErase?.let {
            strokes.clear()
            strokes.addAll(it)
        }
        resetGestureState()
        invalidate()
    }

    private fun cancelInput() {
        animation?.removeAllListeners()
        animation?.cancel()
        viewport.stop()
        velocityTracker?.recycle()
        velocityTracker = null
        if (palmGate.isStylusActive) palmGate.onStylusUp(android.os.SystemClock.uptimeMillis())
        cancelInk()
        parent?.requestDisallowInterceptTouchEvent(false)
    }

    private fun navigate(event: AndroidMotionEvent, begin: Boolean) {
        if (event.pointerCount > 2) {
            cancelInput()
            return
        }
        val x = (event.getX(0) + event.getX(event.pointerCount - 1)) / 2
        val y = (event.getY(0) + event.getY(event.pointerCount - 1)) / 2
        val span = if (event.pointerCount == 1) 0f else
            hypot(event.getX(1) - event.getX(0), event.getY(1) - event.getY(0)).coerceAtLeast(1f)
        if (begin) {
            cancelInk()
            pdfs.values.forEach { it.pause() }
            parent.requestDisallowInterceptTouchEvent(true)
            viewport.begin(x, y, span)
            velocityTracker?.recycle()
            velocityTracker = VelocityTracker.obtain()
        } else {
            val previous = viewport.appendReady
            viewport.move(x, y, span)
            followReader(false)
            if (!previous && viewport.appendReady) {
                performHapticFeedback(HapticFeedbackConstants.CLOCK_TICK)
            }
        }
        velocityTracker?.addMovement(event)
        invalidate()
    }

    private fun finishNavigation(event: AndroidMotionEvent) {
        navigate(event, begin = false)
        val append = viewport.appendReady
        val velocity = velocityTracker?.run { computeCurrentVelocity(1000); yVelocity } ?: 0f
        velocityTracker?.recycle()
        velocityTracker = null
        parent.requestDisallowInterceptTouchEvent(false)
        val start = viewport.position
        val bouncing = viewport.pull != 0f
        val end = viewport.settle(velocity)
        if (append) {
            onAppend?.invoke()
        } else {
            animateTop(start, end, if (bouncing) 220 else 340)
        }
        invalidate()
    }

    // Some pens dispatch a click while hovering. Holding a side button against
    // the screen is a temporary eraser instead, and must not also toggle on lift.
    override fun onGenericMotionEvent(event: AndroidMotionEvent): Boolean {
        if (event.actionButton and STYLUS_BUTTON_MASK != 0) {
            when (event.actionMasked) {
                AndroidMotionEvent.ACTION_BUTTON_PRESS -> {
                    shortcutArmed = !palmGate.isStylusActive
                    return true
                }
                AndroidMotionEvent.ACTION_BUTTON_RELEASE -> {
                    if (shortcutArmed) onPenShortcut?.invoke()
                    shortcutArmed = false
                    return true
                }
            }
        }
        return super.onGenericMotionEvent(event)
    }

    private fun isPenButton(keyCode: Int) = keyCode == KeyEvent.KEYCODE_STYLUS_BUTTON_PRIMARY ||
        keyCode == KeyEvent.KEYCODE_STYLUS_BUTTON_SECONDARY

    override fun onKeyDown(keyCode: Int, event: KeyEvent): Boolean {
        if (isPenButton(keyCode)) {
            if (event.repeatCount == 0) shortcutArmed = !palmGate.isStylusActive
            return true
        }
        return super.onKeyDown(keyCode, event)
    }

    override fun onKeyUp(keyCode: Int, event: KeyEvent): Boolean {
        if (isPenButton(keyCode)) {
            if (shortcutArmed && !event.isCanceled) onPenShortcut?.invoke()
            shortcutArmed = false
            return true
        }
        return super.onKeyUp(keyCode, event)
    }

    override fun onTouchEvent(event: AndroidMotionEvent): Boolean {
        if (event.actionMasked == AndroidMotionEvent.ACTION_CANCEL ||
            (event.actionMasked == AndroidMotionEvent.ACTION_POINTER_UP &&
                event.flags and AndroidMotionEvent.FLAG_CANCELED != 0 &&
                (viewport.navigating || event.getPointerId(event.actionIndex) == activePointerId))) {
            cancelInput()
            return true
        }
        when (event.actionMasked) {
            AndroidMotionEvent.ACTION_DOWN -> {
                if (!isFocused) requestFocus()
                animation?.cancel()
                val index = event.actionIndex
                val toolType = event.getToolType(index)
                if (StylusToolTypes.isStylus(toolType)) {
                    return handleStylusDown(event, index)
                }
                if (toolType != StylusToolTypes.MOUSE) {
                    if (palmGate.shouldRejectFinger(event.eventTime)) return true
                    // Explicit selection can use a finger without enabling finger ink.
                    if (stylusOnly && !selecting) {
                        navigate(event, begin = true)
                        return true
                    }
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
                if (!palmGate.shouldRejectFinger(event.eventTime) &&
                    activeToolType != StylusToolTypes.MOUSE) navigate(event, begin = true)
                return true
            }

            AndroidMotionEvent.ACTION_MOVE -> {
                if (viewport.navigating) {
                    navigate(event, begin = false)
                    return true
                }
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

            AndroidMotionEvent.ACTION_UP,
            AndroidMotionEvent.ACTION_POINTER_UP -> {
                val index = event.actionIndex
                if (viewport.navigating) finishNavigation(event)
                else if (event.getPointerId(index) == activePointerId) finishGesture(event, index)
                return true
            }
        }
        return super.onTouchEvent(event)
    }

    private fun handleStylusDown(event: AndroidMotionEvent, index: Int): Boolean {
        if (palmGate.isStylusActive) return true
        shortcutArmed = false
        cancelInput()
        startGesture(event, index)
        if (activePointerId != AndroidMotionEvent.INVALID_POINTER_ID) palmGate.onStylusDown()
        return true
    }

    private fun startGesture(event: AndroidMotionEvent, index: Int) {
        if (pages.isEmpty()) return
        val hit = viewport.hit(event.getX(index), event.getY(index)) ?: return
        if (editIndex != hit) {
            editIndex = hit
            strokes.clear()
            strokes.addAll(editPage.strokes)
        }
        activePointerId = event.getPointerId(index)
        activeToolType = event.getToolType(index)
        gestureMutated = false
        current = null
        parent.requestDisallowInterceptTouchEvent(true)
        activeErase = shouldErase(event, index)
        if (activeErase) {
            beforeErase = strokes.toList()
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
            if (beforeErase == null) beforeErase = strokes.toList()
            // Stylus side button pressed mid-stroke: keep the ink drawn so far and start erasing.
            current?.let {
                if (it.points.isNotEmpty()) {
                    strokes += it.stroke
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
        var clip: QuestionClip? = null
        if (selecting) {
            addPoint(event, index, -1, false)
            if (editPage.pdfIndex == null || pdfs[editIndex]?.layer?.bitmap != null) {
                val label = editPage.pdfIndex?.let { "PDF 第 ${it + 1} 页" } ?: "笔记第 ${editIndex + 1} 页"
                clip = lasso.capture(current?.points.orEmpty(), editPage.id, label, pageScale) { canvas, scale ->
                    drawContents(canvas, scale, editIndex)
                }
            }
        } else if (activeErase) {
            eraseAt(event.getX(index), event.getY(index))
        } else {
            addPoint(event, index, -1, false)
            current?.let {
                if (it.points.isNotEmpty()) {
                    strokes += it.stroke
                    gestureMutated = true
                }
            }
            current = null
        }
        val mutated = gestureMutated
        resetGestureState()
        if (stylus) palmGate.onStylusUp(event.eventTime)
        parent.requestDisallowInterceptTouchEvent(false)
        if (mutated) onStrokeFinished?.invoke(editPage.id, strokes.toList())
        else if (editIndex != pageIndex) onRead?.invoke(editPage.id, true)
        if (selecting) onSelection?.invoke(clip)
        invalidate()
    }

    private fun resetGestureState() {
        beforeErase = null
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
        if (selecting) return false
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
        current = LiveStroke(inkColor, strokeSize, brush)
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

        val live = current ?: return
        val point = InkPoint(((rawX - pageLeft) / pageScale).coerceIn(0f, editPage.width),
            ((rawY - pageTop) / pageScale).coerceIn(0f, editPage.height),
            pressure, timestamp.toFloat())
        live.points.lastOrNull()?.let {
            val dx = point.x - it.x
            val dy = point.y - it.y
            if (dx * dx + dy * dy < 0.09f) return
        }
        live.points += point
        live.stroke.commands = null
        invalidate()
    }

}

internal fun Paper.drawGrid(canvas: Canvas, paint: Paint, scale: Float) {
    paint.color = lines ?: return
    paint.strokeWidth = (1f / scale).coerceAtLeast(.4f)
    val step = if (scale * 20 < 7) 80 else 20
    for (x in step until PAGE_WIDTH.toInt() step step)
        canvas.drawLine(x.toFloat(), 0f, x.toFloat(), PAGE_HEIGHT, paint)
    for (y in step until PAGE_HEIGHT.toInt() step step)
        canvas.drawLine(0f, y.toFloat(), PAGE_WIDTH, y.toFloat(), paint)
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
