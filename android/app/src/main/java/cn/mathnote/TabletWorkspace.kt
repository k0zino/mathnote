package cn.mathnote

import androidx.compose.foundation.*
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
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.nativeCanvas
import androidx.compose.ui.semantics.*
import androidx.compose.ui.unit.dp
import cn.mathnote.ink.StrokeRenderer
import cn.mathnote.ink.Paper
import cn.mathnote.ink.MAX_ZOOM
import cn.mathnote.ink.drawGrid
import cn.mathnote.data.rememberPdfThumbnail

@Composable
internal fun PagePreview(page: NotePage, paper: Paper, modifier: Modifier, document: String = "") {
    val pdf = rememberPdfThumbnail(document, page.pdfIndex)
    val renderer = remember { StrokeRenderer() }
    val grid = remember { android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG) }
    Canvas(modifier.aspectRatio(page.width / page.height).background(Color(paper.sheet)).clipToBounds()) {
        val canvas = drawContext.canvas.nativeCanvas
        canvas.save()
        canvas.scale(size.width / page.width, size.height / page.height)
        pdf?.draw(canvas, page.width, page.height) ?: paper.drawGrid(canvas, grid, size.width / page.width)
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
                    PagePreview(page, notebook.paper, Modifier.width(104.dp).border(1.dp,
                        if (current) colors.primary else colors.outlineVariant), notebook.id)
                    Text("第 ${index + 1} 页", Modifier.padding(top = 5.dp),
                        color = if (current) colors.onSecondaryContainer else colors.onSurfaceVariant,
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

@Composable
internal fun PaperMenu(
    paper: Paper, zoom: Int, onZoom: (Int) -> Unit, onPaper: (Paper) -> Unit, onFit: (Boolean) -> Unit,
) {
    var open by remember { mutableStateOf(false) }
    val colors = MaterialTheme.colorScheme
    val sample = remember { NotePage("sample") }
    Box {
        ToolButton(R.drawable.nav_paper, "纸张与缩放", selected = open) { open = true }
        DropdownMenu(expanded = open, onDismissRequest = { open = false },
            containerColor = colors.surfaceContainer, shape = RoundedCornerShape(20.dp),
            modifier = Modifier.width(284.dp)) {
            Text("笔记纸张", Modifier.padding(horizontal = 18.dp, vertical = 10.dp),
                style = MaterialTheme.typography.titleMedium)
            Row(Modifier.fillMaxWidth().padding(horizontal = 10.dp)) {
                Paper.entries.forEach { item ->
                    val chosen = item == paper
                    Column(Modifier.weight(1f).clickable { onPaper(item); open = false }
                        .semantics { selected = chosen }.padding(vertical = 8.dp),
                        horizontalAlignment = Alignment.CenterHorizontally) {
                        PagePreview(sample, item, Modifier.width(54.dp)
                            .border(if (chosen) 2.dp else 1.dp, if (chosen) colors.primary else colors.outlineVariant))
                        Text(item.label, Modifier.padding(top = 8.dp), style = MaterialTheme.typography.labelLarge,
                            color = if (chosen) colors.primary else colors.onSurfaceVariant)
                    }
                }
            }
            HorizontalDivider(Modifier.padding(vertical = 6.dp))
            Row(Modifier.fillMaxWidth().padding(horizontal = 18.dp),
                horizontalArrangement = Arrangement.SpaceBetween, verticalAlignment = Alignment.CenterVertically) {
                FilledTonalIconButton(onClick = { onZoom(-1) }, modifier = Modifier.semantics { contentDescription = "缩小纸张" }) {
                    Text("−", style = MaterialTheme.typography.titleLarge)
                }
                Text("$zoom%", style = MaterialTheme.typography.titleMedium)
                FilledTonalIconButton(onClick = { onZoom(1) }, enabled = zoom < MAX_ZOOM * 100,
                    modifier = Modifier.semantics { contentDescription = "放大纸张" }) {
                    Text("+", style = MaterialTheme.typography.titleLarge)
                }
            }
            Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceEvenly) {
                TextButton(onClick = { onFit(true); open = false }) { Text("适宽书写") }
                TextButton(onClick = { onFit(false); open = false }) { Text("显示整页") }
            }
        }
    }
}
