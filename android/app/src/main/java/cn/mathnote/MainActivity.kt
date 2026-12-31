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
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.*
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FilterChip
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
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
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.viewinterop.AndroidView
import cn.mathnote.ink.InkBrush
import cn.mathnote.ink.InkSurfaceView
import cn.mathnote.ui.MathNoteTheme
import kotlin.math.roundToInt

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
    var pressure by remember { mutableFloatStateOf(0f) }
    var revision by remember { mutableIntStateOf(0) }
    var selectingNotebook by rememberSaveable { mutableStateOf(true) }
    var focused by rememberSaveable { mutableStateOf(false) }
    var renameDraft by remember { mutableStateOf<String?>(null) }
    var confirmDelete by remember { mutableStateOf(false) }
    var confirmClear by remember { mutableStateOf(false) }
    var eraserSelected by rememberSaveable { mutableStateOf(false) }
    var erasing by remember { mutableStateOf(false) }
    var stylusOnly by remember { mutableStateOf(preferences.getBoolean("stylus_only", false)) }

    BackHandler(enabled = !selectingNotebook) {
        if (focused) focused = false else selectingNotebook = true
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

    Scaffold(
        topBar = {
            TopAppBar(
                navigationIcon = {
                    IconButton(onClick = { focused = false; selectingNotebook = true }) {
                        Icon(Icons.Default.Home, "返回笔记库")
                    }
                },
                title = {
                    Text(
                        currentNotebook.name,
                        modifier = Modifier.clickable(onClickLabel = "重命名笔记") { renameDraft = currentNotebook.name },
                        style = MaterialTheme.typography.titleMedium,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                },
                actions = {
                    if (wide) {
                        Text(if (erasing) "擦除中" else "压力 ${(pressure * 100).roundToInt()}%",
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                            style = MaterialTheme.typography.labelMedium)
                        TextButton(onClick = { fitWidth = !fitWidth }) { Text(if (fitWidth) "整页" else "适宽") }
                        TextButton(enabled = canClear, onClick = { confirmClear = true }) { Text("清空") }
                    }
                    TextButton(
                        enabled = canUndo,
                        onClick = {
                            if (controller.undo()) revision++
                        },
                    ) { Text("撤销") }
                    TextButton(
                        enabled = canRedo,
                        onClick = {
                            if (controller.redo()) revision++
                        },
                    ) { Text("重做") }
                    TextButton(onClick = { focused = !focused }) { Text(if (focused) "展开" else "专注") }
                },
            )
        },
    ) { padding ->
        Column(
            modifier = Modifier
                .fillMaxSize()
                .padding(padding),
        ) {
            if (controller.persistenceFailed) {
                Text(
                    "保存失败，请检查设备存储空间",
                    modifier = Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 4.dp),
                    color = MaterialTheme.colorScheme.error,
                    style = MaterialTheme.typography.bodySmall,
                )
            }
            Surface(shadowElevation = 2.dp) {
                Column(Modifier.fillMaxWidth(), horizontalAlignment = Alignment.CenterHorizontally) {
                    Row(
                        Modifier.horizontalScroll(rememberScrollState()).padding(horizontal = 12.dp, vertical = 4.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(if (window.screenWidthDp < 810) 1.dp else 5.dp),
                    ) {
                        InkBrush.entries.forEach { item ->
                            InkTool(item, !eraserSelected && brush == item) {
                                brush = item
                                eraserSelected = false
                            }
                        }
                        InkTool(null, eraserSelected) { eraserSelected = true }
                        if (!focused) {
                            if (!eraserSelected) {
                                inkColors.forEachIndexed { index, item ->
                                    Box(Modifier.size(40.dp)
                                        .semantics {
                                            contentDescription = listOf("黑色", "蓝色", "红色", "绿色", "黄色")[index]
                                            selected = color == item
                                        }
                                        .clickable {
                                            swatches[brush.ordinal] = index
                                            color = item
                                        }
                                        .padding(4.dp)
                                        .border(2.dp, if (color == item) MaterialTheme.colorScheme.primary
                                            else Color.Transparent, CircleShape)
                                        .padding(4.dp)
                                        .background(item, CircleShape))
                                }
                                listOf("细" to .6f, "中" to 1f, "粗" to 1.8f).forEach { (label, size) ->
                                    StrokeWidth(label, size, strokeSize == size) {
                                        widths[brush.ordinal] = size
                                        strokeSize = size
                                    }
                                }
                            }
                            FilterChip(
                                selected = stylusOnly,
                                onClick = {
                                    stylusOnly = !stylusOnly
                                    preferences.edit().putBoolean("stylus_only", stylusOnly).apply()
                                },
                                label = { Text("仅手写笔") },
                            )
                        }
                    }
                    if (!wide && !focused) {
                        Row(
                            modifier = Modifier.horizontalScroll(rememberScrollState()),
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            IconButton(enabled = currentPageIndex > 0, onClick = {
                                controller.selectPage(currentNotebook.pages[currentPageIndex - 1].id)
                                revision++
                            }) { Icon(Icons.Default.KeyboardArrowLeft, "上一页") }
                            Text("${currentPageIndex + 1} / $pageCount", style = MaterialTheme.typography.labelLarge)
                            IconButton(enabled = currentPageIndex < pageCount - 1, onClick = {
                                controller.selectPage(currentNotebook.pages[currentPageIndex + 1].id)
                                revision++
                            }) { Icon(Icons.Default.KeyboardArrowRight, "下一页") }
                            IconButton(onClick = { controller.addPage(); revision++ }) {
                                Icon(Icons.Default.Add, "新建页面", tint = MaterialTheme.colorScheme.primary)
                            }
                            TextButton(enabled = canClear, onClick = { confirmClear = true }) { Text("清空") }
                            TextButton(enabled = pageCount > 1, onClick = { confirmDelete = true }) { Text("删页") }
                        }
                    }
                }
            }
            Row(Modifier.fillMaxWidth().weight(1f)) {
                if (wide && !focused) {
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
                        .clipToBounds()
                        .weight(1f),
                    factory = { viewContext ->
                        InkSurfaceView(viewContext).apply {
                            onStrokeFinished = {
                                controller.replaceCurrentStrokes(it)
                                revision++
                            }
                            onPressureChanged = { pressure = it }
                            onErasingChanged = { erasing = it }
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
}
