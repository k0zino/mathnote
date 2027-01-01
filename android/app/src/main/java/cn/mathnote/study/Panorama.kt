package cn.mathnote.study

import kotlin.math.max
import kotlin.math.min

/** Reading aligns the first two panes. Main centres the conversation so that
 * both neighbours are reachable. Widths are independent of the viewing angle. */
internal enum class Viewpoint { Notes, Reading, Main, Side }

internal data class Dividers(val first: Float = 0f, val second: Float = 0f, val extension: Float = 0f)

internal data class Panorama(
    val open: Boolean = false,
    val focus: Viewpoint = Viewpoint.Reading,
    val progress: Float? = null,
    val fit: Boolean = false,
    val wide: Dividers = Dividers(),
    val fitted: Dividers = Dividers(),
) {
    fun show(target: Viewpoint) = copy(open = true, focus = target, progress = null)
    fun hide() = copy(open = false, progress = null)
    fun returnToMain() = show(Viewpoint.Reading).copy(fit = false)

    fun slide(width: Float, fraction: Float): Panorama {
        val moving = if (fit && width >= 920f) copy(fit = false) else this
        val layout = PaneLayout(width, moving)
        return moving.pan(layout, layout.range * fraction)
    }

    fun pan(layout: PaneLayout, x: Float): Panorama {
        if (layout.range <= 0) return this
        val value = x.coerceIn(0f, layout.range)
        return copy(progress = value / layout.range, focus = when {
            value < layout.mainCenter / 2 -> Viewpoint.Notes
            value > (layout.mainCenter + layout.range) / 2 -> Viewpoint.Side
            else -> Viewpoint.Main
        })
    }

    fun resize(layout: PaneLayout, first: Boolean, delta: Float): Panorama {
        // At the chat's minimum, push it right so the note can occupy the whole
        // viewport. Pull it back before growing the answer again on the way in.
        val distance = layout.limit(first, delta)
        val extension = if (first) max(0f, layout.extension + min(0f, distance) +
            max(0f, distance - (layout.main - layout.minChat))) else layout.extension
        val next = Dividers(
            (layout.note - layout.baseNote + if (first) distance else 0f) / layout.width,
            (layout.baseChat - layout.side + if (first) 0f else distance) / layout.width,
            extension / layout.width,
        )
        val range = layout.range + extension - layout.extension
        val position = if (range > 0f) min(1f, layout.offset / range) else null
        return if (layout.fitted) copy(fitted = next) else copy(wide = next, progress = position)
    }
}

/** All dimensions in dp. Store divider displacements relative to the screen so
 * rotation and multi-window changes cannot strand a pane beyond the strip. */
internal class PaneLayout(val width: Float, state: Panorama) {
    val gap = 12f
    val canFit = width >= 920f
    val fitted = state.fit && canFit
    private val paired = width >= 740f
    val minChat = min(280f, width)
    private val minNote = min(300f, width)
    val baseChat = when {
        fitted -> max(284f, (width - 2 * gap) * .285f)
        paired -> ((width - gap) * .36f).coerceIn(320f, 540f)
        else -> max(minChat, min(width - 24f, max(340f, width * .60f)))
    }
    val baseNote = when {
        fitted -> width - 2 * gap - 2 * baseChat
        paired -> width - gap - baseChat
        else -> max(minNote, width - min(60f, width * .08f))
    }
    private val dividers = if (fitted) state.fitted else state.wide
    private val base = baseNote + 2 * baseChat
    private val available = if (fitted) base else min(3 * width, base + dividers.extension * width)
    val extension = max(0f, available - base)
    val note = if (!state.open) width else (baseNote + dividers.first * width).coerceIn(
        max(minNote, available - 2 * width), max(minNote, min(width, available - 2 * minChat)))
    val side = (baseChat - dividers.second * width).coerceIn(
        max(minChat, available - note - width), max(minChat, min(width, available - note - minChat)))
    val main = if (state.open) available - note - side else baseChat
    val mainX = note + gap
    val sideX = mainX + main + gap
    val total = if (fitted || !state.open) width else available + gap * 2
    val range = max(0f, total - width)
    val mainCenter = (mainX + (main - width) / 2).coerceIn(0f, range)
    val offset = if (!state.open) 0f else state.progress?.times(range) ?: when (state.focus) {
        Viewpoint.Notes -> 0f
        Viewpoint.Reading -> max(0f, mainX + main - width)
        Viewpoint.Main -> mainCenter
        Viewpoint.Side -> range
    }
    val fraction = if (range > 0f) offset / range else when (state.focus) {
        Viewpoint.Side -> 1f
        Viewpoint.Main -> .5f
        else -> 0f
    }

    fun limit(first: Boolean, delta: Float): Float {
        // Edge gestures and touch slop can consume the last few dp of a drag.
        if (first && !fitted && delta > 0f && note + delta >= width - 44) return width - note
        val low = if (first) max(minNote - note, main - width - extension) else max(minChat - main, side - width)
        val high = if (first) min(width - note, if (fitted) main - minChat else width) else min(width - main, side - minChat)
        return delta.coerceIn(min(0f, low), max(0f, high))
    }
}
