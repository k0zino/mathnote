package cn.mathnote.ink

import android.view.View
import cn.mathnote.data.PdfDetail
import cn.mathnote.data.PdfLayer
import cn.mathnote.data.PdfPaper
import cn.mathnote.data.PdfRegion
import kotlinx.coroutines.*

/** One preview and at most one sharp, viewport-sized overlay per visible PDF
 * page. A job belongs to its original page even if the reader scrolls past it. */
internal class VisiblePdfPage(
    private val view: View, private val document: String, private val index: Int,
) {
    private val context = view.context.applicationContext
    private val scope = CoroutineScope(Dispatchers.Main.immediate + SupervisorJob())
    private var previewJob: Job? = null
    private var detailJob: Job? = null
    private var requested: PdfRegion? = null
    private var edge = 0
    var layer = PdfLayer()
        private set
    var detail: PdfDetail? = null
        private set

    fun prepare(longSide: Float, moving: Boolean) {
        // A small split window may fit several full pages. Avoid a 2560px
        // bitmap for each of them; upgrade once the reader zooms in.
        val target = when {
            longSide < 720 -> 960
            longSide < 1350 -> 1600
            else -> 2560
        }
        if (edge >= target || layer.failed || previewJob?.isActive == true) return
        if (moving && edge != 0) return
        previewJob = scope.launch {
            try {
                val bitmap = withContext(renderQueue) { PdfPaper.render(context, document, index, target) }
                layer = PdfLayer(bitmap)
                edge = target
            } catch (cancelled: CancellationException) {
                throw cancelled
            } catch (_: Exception) {
                if (edge == 0) layer = PdfLayer(failed = true)
                else edge = target // Keep the old preview; don't retry on every draw.
            }
            view.invalidate()
        }
    }

    fun refine(left: Float, top: Float, scale: Float) {
        if (layer.bitmap == null) return
        val bounds = layer.destination
        val area = PdfRegion.visible(left + bounds.left * scale, top + bounds.top * scale,
            bounds.width() * scale, bounds.height() * scale, view.width, view.height)
        if (area == requested) return
        detailJob?.cancel()
        requested = area
        if (area == null) {
            detail = null
            return
        }
        if (area == detail?.region) return
        detailJob = scope.launch {
            delay(100)
            val bitmap = withContext(renderQueue) {
                try { PdfPaper.detail(context, document, index, area) }
                catch (_: Exception) { null }
            }
            if (bitmap != null && requested == area) {
                detail = PdfDetail(area, bitmap)
                view.invalidate()
            }
        }
    }

    fun pause() {
        detailJob?.cancel()
        requested = detail?.region
    }

    fun dispose() = scope.cancel()

    private companion object {
        // PdfRenderer serialises native PDF work. Cancel queued off-screen
        // jobs before they can allocate a full bitmap during a fast fling.
        @OptIn(ExperimentalCoroutinesApi::class)
        val renderQueue = Dispatchers.IO.limitedParallelism(1)
    }
}
