package cn.mathnote.data

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.RectF
import android.graphics.pdf.PdfRenderer
import android.net.Uri
import android.os.ParcelFileDescriptor
import android.provider.OpenableColumns
import android.util.LruCache
import androidx.compose.runtime.*
import androidx.compose.ui.platform.LocalContext
import cn.mathnote.NotePage
import cn.mathnote.Notebook
import cn.mathnote.ink.PAGE_WIDTH
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.withContext
import java.io.File
import java.io.IOException
import java.util.UUID
import kotlin.coroutines.coroutineContext
import kotlin.math.max
import kotlin.math.roundToInt
import kotlin.math.ceil
import kotlin.math.floor
import kotlin.math.sqrt

class PdfImportError(message: String) : IOException(message)

/** Only the page index is stored in the JSON. The PDF belongs to its notebook,
 * and remains intact even if a page is deleted and later restored with undo. */
object PdfPaper {
    private const val MAX_BYTES = 200L * 1024 * 1024
    private val bitmaps = object : LruCache<String, Bitmap>(24 * 1024 * 1024) {
        override fun sizeOf(key: String, value: Bitmap) = value.allocationByteCount
    }

    private fun file(context: Context, id: String) = File(context.filesDir, "${UUID.fromString(id)}.pdf")

    fun delete(context: Context, id: String) {
        runCatching { file(context, id).delete() }
        bitmaps.snapshot().keys.filter { it.startsWith("$id:") }.forEach { bitmaps.remove(it) }
    }

    private fun open(file: File): PdfRenderer {
        val fd = ParcelFileDescriptor.open(file, ParcelFileDescriptor.MODE_READ_ONLY)
        return try { PdfRenderer(fd) } catch (e: Exception) { fd.close(); throw e }
    }

    suspend fun import(context: Context, uri: Uri): Notebook {
        val resolver = context.contentResolver
        val name = resolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use {
            if (it.moveToFirst()) it.getString(0) else null
        }?.substringBeforeLast('.')?.trim()?.take(80).orEmpty().ifBlank { "PDF 笔记" }
        val id = UUID.randomUUID().toString()
        val copy = file(context, id)
        try {
            val input = resolver.openInputStream(uri) ?: throw PdfImportError("无法打开所选文件")
            input.use {
                copy.outputStream().buffered().use { output ->
                    val buffer = ByteArray(64 * 1024)
                    var written = 0L
                    while (true) {
                        coroutineContext.ensureActive()
                        val count = input.read(buffer)
                        if (count < 0) break
                        written += count
                        if (written > MAX_BYTES) throw PdfImportError("请使用不超过 200 MB 的 PDF")
                        output.write(buffer, 0, count)
                    }
                }
            }
            val pages = open(copy).use { pdf ->
                if (pdf.pageCount !in 1..2000) throw PdfImportError("请使用 1 至 2000 页的 PDF")
                List(pdf.pageCount) { index ->
                    coroutineContext.ensureActive()
                    pdf.openPage(index).use { page ->
                        val ratio = page.height.toFloat() / page.width
                        if (!ratio.isFinite() || ratio <= 0) throw PdfImportError("PDF 页面尺寸无效")
                        NotePage(UUID.randomUUID().toString(), height = PAGE_WIDTH * ratio.coerceIn(.2f, 5f),
                            pdfIndex = index)
                    }
                }
            }
            return Notebook(id, name, pages)
        } catch (e: Exception) {
            copy.delete()
            throw e
        }
    }

    // PdfRenderer serialises rendering internally. Keep it off the input thread.
    internal fun render(context: Context, id: String, index: Int, edge: Int): Bitmap {
        val key = "$id:$index:$edge"
        bitmaps.get(key)?.let { return it }
        val bitmap = open(file(context, id)).use { pdf ->
            pdf.openPage(index).use { page ->
                val scale = edge.toFloat() / max(page.width, page.height)
                val w = (page.width * scale).roundToInt().coerceAtLeast(1)
                val h = (page.height * scale).roundToInt().coerceAtLeast(1)
                Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888).also {
                    it.eraseColor(Color.WHITE)
                    page.render(it, null, Matrix().apply { setScale(scale, scale) },
                        PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
                }
            }
        }
        bitmaps.put(key, bitmap)
        return bitmap
    }

    /** Render only the portion on screen. Even at 800%, the raster is bounded
     * by the viewport rather than by the size of the magnified sheet. */
    internal fun detail(context: Context, id: String, index: Int, area: PdfRegion): Bitmap {
        return open(file(context, id)).use { pdf ->
            pdf.openPage(index).use { page ->
                val matrix = Matrix().apply {
                    setScale(area.fullWidth / page.width, area.fullHeight / page.height)
                    postTranslate(-area.x.toFloat(), -area.y.toFloat())
                }
                Bitmap.createBitmap(area.width, area.height, Bitmap.Config.ARGB_8888).also {
                    it.eraseColor(Color.WHITE)
                    page.render(it, null, matrix, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
                }
            }
        }
    }
}

internal data class PdfRegion(
    val fullWidth: Float, val fullHeight: Float, val x: Int, val y: Int, val width: Int, val height: Int,
) {
    companion object {
        fun visible(left: Float, top: Float, width: Float, height: Float, viewWidth: Int, viewHeight: Int): PdfRegion? {
            if (viewWidth <= 0 || viewHeight <= 0 || width <= 0f || height <= 0f ||
                left >= viewWidth || top >= viewHeight || left + width <= 0f || top + height <= 0f) return null
            // A small overlap avoids a seam when the page is between two pixels.
            val factor = minOf(1f, 4000f / max(viewWidth, viewHeight),
                sqrt(4_800_000f / viewWidth / viewHeight))
            if (max(width, height) * factor < 2560 * 1.1f) return null
            val x = max(0, floor(-left * factor).toInt() - 2)
            val y = max(0, floor(-top * factor).toInt() - 2)
            val w = minOf(ceil(width * factor), ceil((viewWidth - left) * factor) + 2).toInt() - x
            val h = minOf(ceil(height * factor), ceil((viewHeight - top) * factor) + 2).toInt() - y
            if (w <= 0 || h <= 0) return null
            return PdfRegion(width * factor, height * factor, x, y, w, h)
        }
    }
}

internal class PdfDetail(val region: PdfRegion, val bitmap: Bitmap) {
    private val bounds = RectF()

    fun draw(canvas: Canvas, page: RectF, paint: Paint) {
        val sx = page.width() / region.fullWidth
        val sy = page.height() / region.fullHeight
        val x = page.left + region.x * sx
        val y = page.top + region.y * sy
        bounds.set(x, y, x + bitmap.width * sx, y + bitmap.height * sy)
        canvas.drawBitmap(bitmap, null, bounds, paint)
    }
}

/** A null layer is plain paper. An unavailable PDF must never be mistaken for
 * a blank page or for the previous page's bitmap while navigating quickly. */
class PdfLayer(val bitmap: Bitmap? = null, val failed: Boolean = false) {
    private val paint = Paint(Paint.FILTER_BITMAP_FLAG)
    internal val destination = RectF()

    internal fun draw(canvas: Canvas, width: Float, height: Float, detail: PdfDetail? = null) {
        canvas.drawColor(Color.WHITE)
        if (bitmap == null) {
            paint.color = Color.DKGRAY
            paint.textSize = 15f
            canvas.drawText(if (failed) "PDF 原件不可用 · 仅显示批注" else "正在打开 PDF…", 18f, 40f, paint)
            return
        }
        val fit = minOf(width / bitmap.width, height / bitmap.height)
        val x = (width - bitmap.width * fit) / 2f
        val y = (height - bitmap.height * fit) / 2f
        destination.set(x, y, width - x, height - y)
        canvas.drawBitmap(bitmap, null, destination, paint)
        detail?.draw(canvas, destination, paint)
    }
}

@Composable
internal fun rememberPdfThumbnail(document: String, index: Int?): PdfLayer? {
    if (index == null) return null
    val context = LocalContext.current.applicationContext
    return key(document, index) {
        val layer by produceState(initialValue = PdfLayer()) {
            value = withContext(Dispatchers.IO) {
                try { PdfLayer(PdfPaper.render(context, document, index, 380)) }
                catch (_: Exception) { PdfLayer(failed = true) }
            }
        }
        layer
    }
}
