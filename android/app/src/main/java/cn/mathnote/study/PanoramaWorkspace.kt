package cn.mathnote.study

import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.snap
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.gestures.detectHorizontalDragGestures
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.*
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import kotlin.math.roundToInt

/** The track shows position, not completion. Keep the whole 48 dp slider
 * interactive while drawing only a thin line and a small hollow thumb. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun PanoramaSlider(
    state: Panorama, width: Float, modifier: Modifier, update: ((Panorama) -> Panorama) -> Unit,
) {
    val colors = MaterialTheme.colorScheme
    val focus = LocalFocusManager.current
    val layout = PaneLayout(width, state)
    Slider(
        value = layout.fraction,
        onValueChange = { value ->
            focus.clearFocus()
            update { it.slide(width, value) }
        },
        // A track tap can change the value and finish before recomposition.
        onValueChangeFinished = { update { it.settleSlider(width) } },
        modifier = modifier.height(48.dp).padding(horizontal = 8.dp)
            .semantics { contentDescription = "左右移动视角" },
        thumb = {
            Box(Modifier.size(16.dp).background(colors.surface, CircleShape)
                .border(2.dp, colors.primary, CircleShape))
        },
        track = {
            Box(Modifier.fillMaxWidth().height(2.dp).background(colors.outline, CircleShape))
        },
    )
}

/** Only handles and the toolbar slider own horizontal gestures. The paper has
 * no scrollable ancestor that could cancel handwriting or a pinch. */
@Composable
internal fun PanoramaWorkspace(
    state: Panorama, update: (Panorama) -> Unit, modifier: Modifier,
    notes: @Composable () -> Unit, chat: @Composable (side: Boolean, ensureVisible: () -> Unit) -> Unit,
) {
    val focus = LocalFocusManager.current
    BoxWithConstraints(modifier.clipToBounds()) {
        if (maxWidth <= 0.dp) return@BoxWithConstraints
        val layout = PaneLayout(maxWidth.value, state)
        val direct = state.progress != null || !state.open || layout.fitted
        val animated by animateFloatAsState(layout.offset,
            animationSpec = if (direct) snap() else tween(220), label = "panorama")
        val offset = if (direct) layout.offset else animated
        val shape = MaterialTheme.shapes.large
        val outline = MaterialTheme.colorScheme.outlineVariant
        val pane = if (state.open) Modifier.clip(shape).border(1.dp, outline, shape) else Modifier.clipToBounds()
        fun Modifier.pane(x: Float, width: Float) = absoluteOffset {
            IntOffset(((x - offset) * density).roundToInt(), 0)
        }.width(width.dp).fillMaxHeight().then(pane)

        Box(Modifier.fillMaxSize().padding(layout.inset.dp).clipToBounds()) {
            Box(Modifier.pane(0f, layout.note).testTag("pane-notes")) { notes() }
            if (state.open) {
                Box(Modifier.pane(layout.mainX, layout.main).testTag("pane-main")) {
                    chat(false) {
                        if (offset > layout.mainX + 1 || offset + layout.width < layout.mainX + layout.main - 1)
                            update(state.show(Viewpoint.Main))
                    }
                }
                Box(Modifier.pane(layout.sideX, layout.side).testTag("pane-side")) {
                    chat(true) { if (offset < layout.range - 1) update(state.show(Viewpoint.Side)) }
                }
                for (first in listOf(true, false)) {
                    val center = (if (first) layout.mainX else layout.sideX) - layout.gap / 2
                    DividerGrip(first, state, layout, { focus.clearFocus(); update(it) },
                        Modifier.align(Alignment.CenterStart)
                            .absoluteOffset { IntOffset(((center - offset - 16) * density).roundToInt(), 0) })
                }
            }
        }
    }
}

@Composable
private fun DividerGrip(
    first: Boolean, state: Panorama, layout: PaneLayout, update: (Panorama) -> Unit, modifier: Modifier,
) {
    val density = LocalDensity.current.density
    val latest by rememberUpdatedState(layout)
    val current by rememberUpdatedState(state)
    var active by remember { mutableStateOf(false) }
    val reset = {
        val reading = state.show(Viewpoint.Reading)
        update(if (layout.fitted) reading.copy(fitted = Dividers()) else reading.copy(wide = Dividers()))
    }
    Box(modifier.size(32.dp, 92.dp).semantics {
        contentDescription = if (first) "调整笔记与主对话宽度" else "调整主对话与旁聊宽度"
        customActions = listOf(
            CustomAccessibilityAction("向左移动") { update(state.resize(layout, first, -48f)); true },
            CustomAccessibilityAction("向右移动") { update(state.resize(layout, first, 48f)); true },
            CustomAccessibilityAction("恢复默认宽度") { reset(); true },
        )
    }.pointerInput(layout.width, layout.fitted) {
        var base = latest
        var distance = 0f
        detectHorizontalDragGestures(
            onDragStart = { base = latest; distance = 0f; active = true },
            onDragEnd = { active = false }, onDragCancel = { active = false },
        ) { event, dx ->
            event.consume()
            distance += dx / density
            update(current.resize(base, first, distance))
        }
    }.pointerInput(state) { detectTapGestures(onDoubleTap = { reset() }) }, contentAlignment = Alignment.Center) {
        Box(Modifier.size(if (active) 6.dp else 4.dp, 40.dp)
            .background(if (active) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.outline, CircleShape))
    }
}
