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
import androidx.compose.ui.graphics.nativeCanvas
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.semantics.*
import androidx.compose.ui.unit.dp
import cn.mathnote.ink.StrokeRenderer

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
    val thumb = MaterialTheme.colorScheme.onSurfaceVariant.copy(alpha = .36f)
    Canvas(Modifier.fillMaxHeight().width(44.dp)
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
        drawRoundRect(thumb, Offset(x - 2.dp.toPx(), size.height * .78f * position),
            Size(4.dp.toPx(), size.height * .22f), CornerRadius(8.dp.toPx()))
    }
}
