package cn.mathnote

import android.content.Context
import android.app.Application
import androidx.activity.viewModels
import androidx.lifecycle.AndroidViewModel
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.BackHandler
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.viewinterop.AndroidView
import cn.mathnote.ink.InkBrush
import cn.mathnote.ink.InkSurfaceView
import cn.mathnote.ui.MathNoteTheme

class NotebookSession(application: Application) : AndroidViewModel(application) {
    val controller = NotebookController(application)
}

class MainActivity : ComponentActivity() {
    private val session: NotebookSession by viewModels()

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        setContent {
            MathNoteTheme {
                MathNoteApp(session.controller)
            }
        }
    }
}

private val inkColors = listOf(
    Color(0xFF23262B), Color(0xFF3B64DC), Color(0xFFD1483B),
    Color(0xFF2F8F5B), Color(0xFFE8A33D),
)

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun MathNoteApp(controller: NotebookController) {
    val context = LocalContext.current
    val preferences = remember {
        context.applicationContext.getSharedPreferences("mathnote_settings", Context.MODE_PRIVATE)
    }
    var brush by rememberSaveable { mutableStateOf(InkBrush.Pen) }
    val widths = rememberSaveable { FloatArray(InkBrush.entries.size) { 1f } }
    val swatches = rememberSaveable { IntArray(InkBrush.entries.size) {
        if (it == InkBrush.Highlighter.ordinal) inkColors.lastIndex else 0
    } }
    var strokeSize by remember(brush) { mutableFloatStateOf(widths[brush.ordinal]) }
    var color by remember(brush) { mutableStateOf(inkColors[swatches[brush.ordinal]]) }
    var revision by remember { mutableIntStateOf(0) }
    var selectingNotebook by rememberSaveable { mutableStateOf(true) }
    var focused by rememberSaveable { mutableStateOf(false) }
    var pagesOpen by rememberSaveable { mutableStateOf(false) }
    var menu by remember { mutableStateOf(false) }
    var radius by rememberSaveable { mutableFloatStateOf(20f) }
    var grid by remember { mutableStateOf(preferences.getBoolean("paper_grid", false)) }
    var renameDraft by remember { mutableStateOf<String?>(null) }
    var confirmDelete by remember { mutableStateOf(false) }
    var confirmClear by remember { mutableStateOf(false) }
    var eraserSelected by rememberSaveable { mutableStateOf(false) }
    var stylusOnly by remember { mutableStateOf(preferences.getBoolean("stylus_only", false)) }

    BackHandler(enabled = !selectingNotebook) {
        if (pagesOpen) pagesOpen = false else if (focused) focused = false else selectingNotebook = true
    }

    if (selectingNotebook) {
        NotebookLibrary(
            notebooks = controller.notebooks,
            currentNotebookId = controller.currentNotebookId,
            persistenceFailed = controller.persistenceFailed,
            onCreate = {
                controller.createNotebook()
                selectingNotebook = false
                revision++
            },
            onSelect = { notebookId ->
                controller.openNotebook(notebookId)
                selectingNotebook = false
                revision++
            },
        )
        return
    }

    // NotebookController is plain Kotlin state and does not notify Compose by itself. Reading the
    // revision here makes this screen (top bar, page controls, ink surface) recompose after every
    // stroke, erase, undo/redo or page change.
    val pageRevision = revision
    val currentNotebook = controller.currentNotebook
    val currentPage = controller.currentPage
    val currentPageIndex = controller.currentPageIndex
    val pageCount = currentNotebook.pages.size
    val canUndo = controller.canUndo
    val canRedo = controller.canRedo
    val canClear = currentPage.strokes.isNotEmpty()
    val window = LocalConfiguration.current
    val wide = window.screenWidthDp >= 760 && window.screenWidthDp > window.screenHeightDp
    var fitWidth by rememberSaveable { mutableStateOf(true) }
    var position by rememberSaveable(currentNotebook.id, currentPage.id) { mutableFloatStateOf(0f) }

    if (renameDraft != null) {
        AlertDialog(
            onDismissRequest = { renameDraft = null },
            title = { Text("重命名笔记") },
            text = { OutlinedTextField(value = renameDraft.orEmpty(), onValueChange = { renameDraft = it },
                singleLine = true, label = { Text("笔记名称") }) },
            dismissButton = { TextButton(onClick = { renameDraft = null }) { Text("取消") } },
            confirmButton = {
                TextButton(enabled = !renameDraft.isNullOrBlank(), onClick = {
                    controller.renameCurrentNotebook(renameDraft.orEmpty())
                    renameDraft = null
                    revision++
                }) { Text("保存") }
            },
        )
    }
    if (confirmClear || confirmDelete) {
        val dismiss = { confirmClear = false; confirmDelete = false }
        AlertDialog(
            onDismissRequest = dismiss,
            title = { Text(if (confirmDelete) "删除第 ${currentPageIndex + 1} 页？" else "清空当前页笔迹？") },
            dismissButton = { TextButton(onClick = dismiss) { Text("取消") } },
            confirmButton = {
                TextButton(onClick = {
                    if (confirmDelete) controller.deleteCurrentPage() else controller.clearCurrentPage()
                    revision++
                    dismiss()
                }) { Text(if (confirmDelete) "删除" else "清空", color = MaterialTheme.colorScheme.error) }
            },
        )
    }

    val desk = MaterialTheme.colorScheme.surfaceContainer
    Column(Modifier.fillMaxSize().background(desk).safeDrawingPadding()) {
        val spacious = window.screenWidthDp >= 1140
        val compact = window.screenWidthDp < 900
        val stacked = window.screenWidthDp < 920
        val brushes: @Composable () -> Unit = {
            WritingBar(
                brush = if (eraserSelected) null else brush,
                swatch = inkColors.indexOf(color), colors = inkColors,
                width = if (eraserSelected) radius else strokeSize,
                compact = !stacked && !spacious || window.screenWidthDp < 700, narrow = window.screenWidthDp < 600,
                onBrush = { next ->
                    eraserSelected = next == null
                    if (next != null) brush = next
                },
                onColor = { index ->
                    swatches[brush.ordinal] = index
                    color = inkColors[index]
                },
                onWidth = { size ->
                    if (eraserSelected) radius = size else {
                        widths[brush.ordinal] = size
                        strokeSize = size
                    }
                },
            )
        }
        Row(Modifier.fillMaxWidth().padding(horizontal = if (compact) 8.dp else 18.dp, vertical = 8.dp),
            verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.SpaceBetween) {
            Box(Modifier.weight(1f), contentAlignment = Alignment.CenterStart) {
                ToolTray {
                    ToolButton(R.drawable.nav_back, "返回笔记库") {
                        pagesOpen = false
                        focused = false
                        selectingNotebook = true
                    }
                    ToolButton(R.drawable.nav_pages, "页面缩略图", selected = pagesOpen) {
                        pagesOpen = !pagesOpen
                    }
                    if (spacious || (stacked && window.screenWidthDp >= 460)) {
                        Column(Modifier.widthIn(max = 135.dp).clickable { renameDraft = currentNotebook.name }
                            .padding(start = 6.dp, end = 12.dp)) {
                            Text(currentNotebook.name, style = MaterialTheme.typography.titleSmall,
                                maxLines = 1, overflow = TextOverflow.Ellipsis)
                            Text("第 ${currentPageIndex + 1} / $pageCount 页", style = MaterialTheme.typography.labelSmall,
                                color = MaterialTheme.colorScheme.onSurfaceVariant)
                        }
                    }
                }
            }
            if (!stacked && !focused) brushes()
            Box(Modifier.weight(1f), contentAlignment = Alignment.CenterEnd) {
                ToolTray {
                    ToolButton(R.drawable.nav_undo, "撤销", canUndo) { if (controller.undo()) revision++ }
                    ToolButton(R.drawable.nav_redo, "重做", canRedo) { if (controller.redo()) revision++ }
                    if (spacious || window.screenWidthDp in 480..919) {
                        VerticalDivider(Modifier.height(20.dp))
                        ToolButton(R.drawable.nav_add, "新建页面") { controller.addPage(); revision++ }
                    }
                    Box {
                        ToolButton(if (focused) R.drawable.nav_settings else R.drawable.nav_more,
                            if (focused) "显示工具栏" else "更多") {
                            if (focused) focused = false else menu = true
                        }
                        DropdownMenu(expanded = menu, onDismissRequest = { menu = false },
                            containerColor = MaterialTheme.colorScheme.surface,
                            shape = RoundedCornerShape(18.dp), modifier = Modifier.width(228.dp)) {
                            fun done() { menu = false }
                            Text("${currentNotebook.name} · ${currentPageIndex + 1} / $pageCount",
                                Modifier.padding(horizontal = 16.dp, vertical = 8.dp), maxLines = 1,
                                overflow = TextOverflow.Ellipsis, style = MaterialTheme.typography.labelMedium)
                            DropdownMenuItem(text = { Text("重命名笔记") }, onClick = { done(); renameDraft = currentNotebook.name })
                            DropdownMenuItem(text = { Text("新建页面") }, onClick = { done(); controller.addPage(); revision++ })
                            DropdownMenuItem(text = { Text("仅手写笔") }, trailingIcon = { Switch(stylusOnly, null) }, onClick = {
                                stylusOnly = !stylusOnly
                                preferences.edit().putBoolean("stylus_only", stylusOnly).apply()
                            })
                            DropdownMenuItem(text = { Text("显示方格") }, trailingIcon = { Switch(grid, null) }, onClick = {
                                grid = !grid
                                preferences.edit().putBoolean("paper_grid", grid).apply()
                            })
                            if (wide) DropdownMenuItem(text = { Text(if (fitWidth) "显示整页" else "适宽书写") },
                                onClick = { done(); fitWidth = !fitWidth })
                            DropdownMenuItem(text = { Text("专注书写") }, onClick = { done(); pagesOpen = false; focused = true })
                            HorizontalDivider()
                            DropdownMenuItem(text = { Text("清空笔迹") }, enabled = canClear,
                                onClick = { done(); confirmClear = true })
                            DropdownMenuItem(text = { Text("删除本页") }, enabled = pageCount > 1,
                                onClick = { done(); confirmDelete = true })
                        }
                    }
                }
            }
        }
        if (stacked && !focused) Box(Modifier.align(Alignment.CenterHorizontally).padding(horizontal = 8.dp)) { brushes() }
        if (controller.persistenceFailed) Text("保存失败，请检查设备存储空间", color = MaterialTheme.colorScheme.error)
        Row(Modifier.fillMaxWidth().weight(1f)) {
            if (pagesOpen) {
                TabletPages(
                    currentNotebook,
                    onSelect = { controller.selectPage(it); revision++ },
                    onAdd = { controller.addPage(); revision++ },
                    onDelete = { confirmDelete = true },
                )
            }
            AndroidView(
                modifier = Modifier
                    .fillMaxHeight()
                    .padding(start = if (wide && fitWidth) 36.dp else 0.dp)
                    .clipToBounds()
                    .weight(1f),
                factory = { viewContext ->
                    InkSurfaceView(viewContext).apply {
                        onStrokeFinished = {
                            controller.replaceCurrentStrokes(it)
                            revision++
                        }
                    }
                },
                update = { view ->
                    view.loadPage(
                        currentNotebook.id,
                        currentPage.id,
                        currentPage.strokes,
                        pageRevision,
                    )
                    view.setViewport(wide && fitWidth, position)
                    view.deskColor = desk.toArgb()
                    view.paperGrid = grid
                    view.eraserRadius = radius
                    view.brush = brush
                    view.strokeSize = strokeSize
                    view.inkColor = color.toArgb()
                    view.isEraserTool = eraserSelected
                    view.stylusOnly = stylusOnly
                },
            )
            if (wide && fitWidth) {
                PaperScrollBar(position) { position = it }
            }
        }
    }
}
