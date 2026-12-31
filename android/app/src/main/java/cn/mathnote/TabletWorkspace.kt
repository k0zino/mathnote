package cn.mathnote

import androidx.compose.foundation.*
import androidx.compose.foundation.gestures.detectVerticalDragGestures
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.scale
import androidx.compose.ui.graphics.nativeCanvas
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.semantics.*
import androidx.compose.ui.unit.dp
import cn.mathnote.ink.StrokeRenderer
import cn.mathnote.ink.InkBrush

@Composable
internal fun InkTool(brush: InkBrush?, active: Boolean, onSelect: () -> Unit) {
    val colors = MaterialTheme.colorScheme
    val tint = if (active) colors.primary else colors.onSurfaceVariant
    Column(
        Modifier.width(58.dp).background(if (active) colors.secondaryContainer else Color.Transparent,
            RoundedCornerShape(12.dp)).clickable(onClick = onSelect)
            .semantics { selected = active }.padding(vertical = 4.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Canvas(Modifier.size(24.dp)) {
            scale(size.width / 24f, pivot = Offset.Zero) {
                val outline = Stroke(width = 1.7f, cap = StrokeCap.Round)
                val path = Path()
                when (brush) {
                    InkBrush.Pen, InkBrush.Ballpoint -> {
                        path.moveTo(4f, 20f); path.lineTo(5f, 15f); path.lineTo(17f, 3f)
                        path.lineTo(21f, 7f); path.lineTo(9f, 19f); path.close()
                        path.moveTo(14f, 6f); path.lineTo(18f, 10f)
                        if (brush == InkBrush.Ballpoint) {
                            path.moveTo(12f, 20f); path.lineTo(21f, 20f)
                            path.moveTo(5f, 15f); path.lineTo(9f, 19f)
                        }
                    }
                    InkBrush.Fountain -> {
                        path.moveTo(3f, 21f); path.lineTo(6f, 8f); path.lineTo(15f, 5f)
                        path.lineTo(19f, 9f); path.lineTo(16f, 18f); path.close()
                        path.moveTo(3f, 21f); path.lineTo(10f, 14f)
                        path.moveTo(17f, 2f); path.lineTo(22f, 7f)
                        drawCircle(tint, 2f, Offset(11f, 13f))
                    }
                    InkBrush.Highlighter -> {
                        path.moveTo(14f, 3f); path.lineTo(5f, 12f); path.lineTo(12f, 19f)
                        path.lineTo(21f, 10f); path.close()
                        path.moveTo(6f, 14f); path.lineTo(3f, 17f); path.lineTo(7f, 21f); path.lineTo(10f, 18f)
                        drawLine(Color(0xFFF4B643), Offset(2f, 22f), Offset(14f, 22f), 2f)
                    }
                    null -> {
                        path.moveTo(8f, 20f); path.lineTo(3f, 15f); path.lineTo(14f, 4f)
                        path.lineTo(21f, 11f); path.lineTo(12f, 20f); path.close()
                        path.moveTo(8f, 10f); path.lineTo(15f, 17f)
                        path.moveTo(12f, 20f); path.lineTo(21f, 20f)
                    }
                }
                drawPath(path, tint, style = outline)
            }
        }
        Text(brush?.label ?: "橡皮", color = tint, style = MaterialTheme.typography.labelSmall)
    }
}

@Composable
internal fun StrokeWidth(label: String, size: Float, active: Boolean, onSelect: () -> Unit) {
    val colors = MaterialTheme.colorScheme
    Box(Modifier.size(40.dp)
        .background(if (active) colors.secondaryContainer else Color.Transparent, RoundedCornerShape(10.dp))
        .clickable(onClick = onSelect).semantics { contentDescription = "笔画$label"; selected = active },
        contentAlignment = Alignment.Center) {
        Box(Modifier.size(24.dp, (size * 3f).dp).background(
            if (active) colors.primary else colors.onSurfaceVariant, RoundedCornerShape(4.dp)))
    }
}

@Composable
internal fun PagePreview(page: NotePage, modifier: Modifier) {
    val renderer = remember { StrokeRenderer() }
    Canvas(modifier.aspectRatio(page.width / page.height).background(Color.White).clipToBounds()) {
        val canvas = drawContext.canvas.nativeCanvas
        canvas.save()
        canvas.scale(size.width / page.width, size.height / page.height)
        page.strokes.forEach { renderer.drawStroke(canvas, it) }
        canvas.restore()
    }
}

@Composable
internal fun TabletPages(
    notebook: Notebook,
    onSelect: (String) -> Unit,
    onAdd: () -> Unit,
    onDelete: () -> Unit,
) {
    val state = rememberLazyListState()
    val colors = MaterialTheme.colorScheme
    LaunchedEffect(notebook.currentPageId) {
        val index = notebook.pages.indexOfFirst { it.id == notebook.currentPageId }.coerceAtLeast(0)
        if (state.layoutInfo.visibleItemsInfo.none { it.index == index && it.offset >= 0 &&
                it.offset + it.size <= state.layoutInfo.viewportEndOffset }) {
            state.scrollToItem(index)
        }
    }
    Column(
        Modifier.width(152.dp).fillMaxHeight().background(colors.background).padding(12.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Text("页面 · ${notebook.pages.size}", style = MaterialTheme.typography.titleSmall)
        LazyColumn(Modifier.weight(1f), state = state, contentPadding = PaddingValues(vertical = 12.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp)) {
            itemsIndexed(notebook.pages, key = { _, page -> page.id }) { index, page ->
                val current = page.id == notebook.currentPageId
                Column(
                    Modifier.background(if (current) colors.secondaryContainer else Color.Transparent,
                        RoundedCornerShape(12.dp)).clickable { onSelect(page.id) }
                        .semantics { selected = current }.padding(8.dp),
                    horizontalAlignment = Alignment.CenterHorizontally,
                ) {
                    PagePreview(page, Modifier.width(104.dp).border(1.dp,
                        if (current) colors.primary else colors.outlineVariant))
                    Text("第 ${index + 1} 页", Modifier.padding(top = 5.dp),
                        color = if (current) colors.primary else colors.onSurfaceVariant,
                        style = MaterialTheme.typography.labelMedium)
                }
            }
        }
        Button(onClick = onAdd, modifier = Modifier.fillMaxWidth(), shape = RoundedCornerShape(12.dp)) {
            Text("＋ 新建页")
        }
        TextButton(enabled = notebook.pages.size > 1, onClick = onDelete) { Text("删除本页") }
    }
}

// Keep navigation gestures off the ink surface so a resting palm cannot move the paper.
@Composable
internal fun PaperScrollBar(position: Float, onMove: (Float) -> Unit) {
    val move by rememberUpdatedState(onMove)
    val current by rememberUpdatedState(position)
    Canvas(Modifier.fillMaxHeight().width(44.dp).background(Color(0xFFE8EDF6))
        .padding(vertical = 14.dp)
        .semantics {
            contentDescription = "上下滚动纸张"
            progressBarRangeInfo = ProgressBarRangeInfo(position, 0f..1f)
            setProgress { move(it.coerceIn(0f, 1f)); true }
        }
        .pointerInput(Unit) {
            var start = 0f
            detectVerticalDragGestures(onDragStart = { start = current }) { change, delta ->
                change.consume()
                start = (start + delta / (size.height * .78f)).coerceIn(0f, 1f)
                move(start)
            }
        }) {
        val x = size.width / 2
        drawRoundRect(Color(0xFFCFD9EA), Offset(x - 3.dp.toPx(), 0f),
            Size(6.dp.toPx(), size.height), CornerRadius(4.dp.toPx()))
        drawRoundRect(Color(0xFF6485D7), Offset(x - 6.dp.toPx(), size.height * .78f * position),
            Size(12.dp.toPx(), size.height * .22f), CornerRadius(8.dp.toPx()))
    }
}
