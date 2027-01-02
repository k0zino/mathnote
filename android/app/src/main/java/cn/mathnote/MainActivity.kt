package cn.mathnote

import android.content.Context
import android.app.Application
import android.net.Uri
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.activity.viewModels
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import android.os.Bundle
import android.widget.Toast
import androidx.activity.ComponentActivity
import androidx.activity.compose.BackHandler
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.viewinterop.AndroidView
import cn.mathnote.ink.InkBrush
import cn.mathnote.ink.InkSurfaceView
import cn.mathnote.ink.QuestionSource
import cn.mathnote.data.PdfPaper
import cn.mathnote.data.PdfImportError
import cn.mathnote.study.*
import cn.mathnote.ui.MathNoteTheme
import kotlinx.coroutines.*

class NotebookSession(application: Application) : AndroidViewModel(application) {
    val controller = NotebookController(application)
    private val account = StudyAccount(application, viewModelScope)
    internal val assistant = StudyAssistant(account, viewModelScope)
    internal val side = StudyAssistant(account, viewModelScope)
    internal var panorama by mutableStateOf(Panorama())
    var importing by mutableStateOf(false)
        private set
    var imported by mutableStateOf(false)
    var importError by mutableStateOf<String?>(null)

    fun openPdf(uri: Uri) {
        if (importing) return
        importing = true
        viewModelScope.launch {
            try {
                val notebook = withContext(Dispatchers.IO) { PdfPaper.import(getApplication(), uri) }
                if (!controller.addImportedNotebook(notebook)) {
                    PdfPaper.delete(getApplication(), notebook.id)
                    throw PdfImportError("保存失败，请检查设备存储空间")
                }
                imported = true
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                importError = (e as? PdfImportError)?.message ?: "无法读取 PDF，请确认文件完整、未加密且允许访问。"
            } finally {
                importing = false
            }
        }
    }
}

class MainActivity : ComponentActivity() {
    private val session: NotebookSession by viewModels()

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        setContent {
            MathNoteTheme {
                MathNoteApp(session)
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
fun MathNoteApp(session: NotebookSession) {
    val controller = session.controller
    val assistant = session.assistant
    val side = session.side
    val panorama = session.panorama
    val focus = androidx.compose.ui.platform.LocalFocusManager.current
    val context = LocalContext.current
    val preferences = remember {
        context.applicationContext.getSharedPreferences("mathnote_settings", Context.MODE_PRIVATE)
    }
    var brush by rememberSaveable { mutableStateOf(InkBrush.Pen) }
    val widths = rememberSaveable { FloatArray(InkBrush.entries.size) { 1f } }
    var swatches by rememberSaveable { mutableStateOf(IntArray(InkBrush.entries.size) {
        if (it == InkBrush.Highlighter.ordinal) inkColors.lastIndex else 0
    }) }
    var strokeSize by remember(brush) { mutableFloatStateOf(widths[brush.ordinal]) }
    val color = inkColors[swatches[brush.ordinal]]
    var revision by remember { mutableIntStateOf(0) }
    var selectingNotebook by rememberSaveable { mutableStateOf(true) }
    var focused by rememberSaveable { mutableStateOf(false) }
    var pagesOpen by rememberSaveable { mutableStateOf(false) }
    var selecting by rememberSaveable { mutableStateOf(false) }
    var selectSide by rememberSaveable { mutableStateOf(false) }
    var menu by remember { mutableStateOf(false) }
    var radius by rememberSaveable { mutableFloatStateOf(20f) }
    var renameDraft by remember { mutableStateOf<String?>(null) }
    var jumpDraft by rememberSaveable { mutableStateOf<String?>(null) }
    var confirmDelete by remember { mutableStateOf(false) }
    var confirmClear by remember { mutableStateOf(false) }
    var eraserSelected by rememberSaveable { mutableStateOf(false) }
    // Start tablets in reading mode. Keep the user's choice across resizes
    // and rotations, even when the app moves into a narrow split window.
    var stylusOnly by rememberSaveable {
        val tablet = context.applicationContext.resources.configuration.smallestScreenWidthDp >= 600
        mutableStateOf(preferences.getBoolean("stylus_only", tablet))
    }
    fun togglePen() {
        stylusOnly = !stylusOnly
        preferences.edit().putBoolean("stylus_only", stylusOnly).apply()
        Toast.makeText(context, if (stylusOnly) "仅手写笔书写 · 单指上下滑动" else "可用手指书写 · 双指移动或缩放",
            Toast.LENGTH_SHORT).show()
    }

    fun library() {
        assistant.clear()
        side.clear()
        session.panorama = Panorama()
        selectSide = false
        selecting = false
        pagesOpen = false
        focused = false
        selectingNotebook = true
    }

    fun show(target: Viewpoint) {
        focus.clearFocus()
        session.panorama = session.panorama.show(target)
    }

    fun hideAssistant() {
        focus.clearFocus()
        session.panorama = session.panorama.hide()
    }

    fun returnToMain() {
        focus.clearFocus()
        session.panorama = session.panorama.returnToMain()
    }

    fun togglePages() {
        pagesOpen = !pagesOpen
        if (pagesOpen && panorama.open) show(Viewpoint.Notes)
    }

    fun startSelection(forSide: Boolean) {
        selectSide = forSide
        selecting = true
        if (session.panorama.open) show(Viewpoint.Notes)
        Toast.makeText(context, "用笔或手指圈住题目，或沿对角线拖动框选",
            Toast.LENGTH_SHORT).show()
    }

    BackHandler(enabled = !selectingNotebook) {
        when {
            selecting -> selecting = false
            panorama.open && panorama.focus == Viewpoint.Side -> returnToMain()
            panorama.open -> hideAssistant()
            pagesOpen -> pagesOpen = false
            focused -> focused = false
            else -> library()
        }
    }

    val picker = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { uri ->
        uri?.let(session::openPdf)
    }
    LaunchedEffect(session.imported) {
        if (session.imported) {
            session.imported = false
            selectingNotebook = false
            revision++
        }
    }
    if (selectingNotebook) {
        NotebookLibrary(
            notebooks = remember(revision) { controller.notebooks },
            currentNotebookId = controller.currentNotebookId,
            persistenceFailed = controller.persistenceFailed,
            onCreate = {
                controller.createNotebook()
                selectingNotebook = false
                revision++
            },
            onImport = { picker.launch(arrayOf("application/pdf")) },
            onDelete = { id ->
                controller.deleteNotebook(context, id)
                revision++
            },
            onSelect = { notebookId ->
                controller.openNotebook(notebookId)
                selectingNotebook = false
                revision++
            },
        )
        if (session.importing) AlertDialog(onDismissRequest = {}, confirmButton = {}, text = {
            Column(verticalArrangement = Arrangement.spacedBy(14.dp)) {
                Text("正在导入 PDF…")
                LinearProgressIndicator(Modifier.fillMaxWidth())
            }
        })
        session.importError?.let { message ->
            AlertDialog(onDismissRequest = { session.importError = null }, title = { Text("导入失败") },
                text = { Text(message) }, confirmButton = {
                    TextButton(onClick = { session.importError = null }) { Text("好") }
                })
        }
        return
    }

    // NotebookController is plain Kotlin state and does not notify Compose by itself. Reading the
    // revision here makes this screen (top bar, page controls, ink surface) recompose after every
    // stroke, erase, undo/redo or page change.
    val currentNotebook = remember(controller, revision) { controller.currentNotebook }
    val currentPage = controller.currentPage
    val currentPageIndex = controller.currentPageIndex
    val pageCount = currentNotebook.pages.size
    val canUndo = controller.canUndo
    val canRedo = controller.canRedo
    val canClear = currentPage.strokes.isNotEmpty()
    var fitWidth by rememberSaveable { mutableStateOf(true) }
    var fitRequest by remember { mutableIntStateOf(0) }
    var zoomSteps by remember { mutableIntStateOf(0) }
    var zoomPercent by remember { mutableIntStateOf(100) }
    var source by remember { mutableStateOf<QuestionSource?>(null) }
    var revealRequest by remember { mutableIntStateOf(0) }
    var pageRequest by remember { mutableIntStateOf(0) }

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
    if (jumpDraft != null) {
        val target = jumpDraft?.trim()?.toIntOrNull()
        val valid = target != null && target in 1..pageCount
        AlertDialog(
            onDismissRequest = { jumpDraft = null },
            title = { Text("跳转到页码") },
            text = {
                OutlinedTextField(
                    value = jumpDraft.orEmpty(),
                    onValueChange = { jumpDraft = it.filter { c -> c.isDigit() }.take(4) },
                    singleLine = true,
                    label = { Text("页码（1–$pageCount）") },
                    isError = jumpDraft.orEmpty().isNotEmpty() && !valid,
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number),
                )
            },
            dismissButton = { TextButton(onClick = { jumpDraft = null }) { Text("取消") } },
            confirmButton = {
                TextButton(enabled = valid, onClick = {
                    val page = target ?: 1
                    controller.selectPage(currentNotebook.pages[page - 1].id)
                    pageRequest++
                    revision++
                    jumpDraft = null
                }) { Text("跳转") }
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
        val brushes: @Composable () -> Unit = {
            WritingBar(
                brush = if (eraserSelected) null else brush,
                selecting = selecting,
                swatches = swatches, colors = inkColors,
                width = if (eraserSelected) radius else strokeSize,
                onBrush = { next ->
                    selecting = false
                    eraserSelected = next == null
                    if (next != null) brush = next
                },
                onColor = { index ->
                    selecting = false
                    swatches = swatches.copyOf().also { it[brush.ordinal] = index }
                },
                onWidth = { size ->
                    selecting = false
                    if (eraserSelected) radius = size else {
                        widths[brush.ordinal] = size
                        strokeSize = size
                    }
                },
            )
        }
        BoxWithConstraints(Modifier.fillMaxWidth().background(MaterialTheme.colorScheme.surface)) {
            val stacked = maxWidth < 752.dp
            val sliderWidth = when {
                !panorama.open -> 0.dp
                maxWidth >= 1230.dp -> 144.dp
                maxWidth >= 950.dp -> 118.dp
                maxWidth >= 540.dp -> 106.dp
                else -> 90.dp
            }
            val available = maxWidth - sliderWidth
            val pagesVisible = available >= 308.dp
            val undoVisible = available >= 356.dp
            val penVisible = available >= 404.dp && (stacked || focused || available >= 700.dp)
            val redoVisible = available >= 452.dp && (stacked || focused || available >= 752.dp)
            val showTitle = available >= 1230.dp || (stacked || focused) && available >= 580.dp
            val showAdd = available >= 1280.dp || stacked && available >= 648.dp
            val workspaceWidth = maxWidth.value
            Row(Modifier.fillMaxWidth().padding(horizontal = 6.dp), verticalAlignment = Alignment.CenterVertically) {
                ToolTray {
                    ToolButton(R.drawable.nav_back, "返回笔记库", action = ::library)
                    if (pagesVisible) ToolButton(R.drawable.nav_pages, "页面缩略图", selected = pagesOpen, action = ::togglePages)
                    if (panorama.open) PanoramaSlider(panorama, workspaceWidth, Modifier.width(sliderWidth)) { change ->
                        session.panorama = change(session.panorama)
                    }
                    if (showTitle) {
                        Column(Modifier.widthIn(max = 128.dp).clickable { renameDraft = currentNotebook.name }
                            .padding(start = 6.dp, end = 12.dp)) {
                            Text(currentNotebook.name, style = MaterialTheme.typography.titleSmall,
                                maxLines = 1, overflow = TextOverflow.Ellipsis)
                            Text("第 ${currentPageIndex + 1} / $pageCount 页", style = MaterialTheme.typography.labelSmall,
                                color = MaterialTheme.colorScheme.onSurfaceVariant)
                        }
                    }
                }
                Box(Modifier.weight(1f), contentAlignment = Alignment.Center) {
                    if (!stacked && !focused) brushes()
                }
                ToolTray {
                    ToolButton(R.drawable.nav_lasso, "圈选提问", selecting || assistant.pending == null, selecting) {
                        if (selecting) selecting = false else startSelection(false)
                    }
                    if (undoVisible) ToolButton(R.drawable.nav_undo, "撤销", canUndo) { if (controller.undo()) revision++ }
                    if (redoVisible) ToolButton(R.drawable.nav_redo, "重做", canRedo) { if (controller.redo()) revision++ }
                    if (penVisible) {
                        ToolButton(if (stylusOnly) R.drawable.nav_penonly else R.drawable.nav_finger,
                            "仅手写笔", selected = stylusOnly, action = ::togglePen)
                    }
                    PaperMenu(currentNotebook.paper, zoomPercent, onZoom = { zoomSteps += it }, onPaper = {
                        controller.setPaper(it)
                        revision++
                    }, onFit = {
                        fitWidth = it
                        fitRequest++
                    })
                    if (showAdd) {
                        ToolButton(R.drawable.nav_add, "新建页面") { controller.addPage(); revision++ }
                    }
                    ToolButton(R.drawable.nav_ai, "AI 助手", selected = panorama.open) {
                        if (panorama.open) hideAssistant() else {
                            pagesOpen = false
                            show(Viewpoint.Reading)
                        }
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
                            if (panorama.open) {
                                if (workspaceWidth >= 920) {
                                    DropdownMenuItem(text = { Text(if (panorama.fit) "全景滚动" else "三栏同屏") },
                                        onClick = {
                                            done()
                                            session.panorama = panorama.copy(fit = !panorama.fit, progress = null)
                                        })
                                }
                                DropdownMenuItem(text = { Text("回到笔记") }, onClick = { done(); show(Viewpoint.Notes) })
                                DropdownMenuItem(text = { Text("主对话") }, onClick = { done(); show(Viewpoint.Main) })
                                DropdownMenuItem(text = { Text("旁聊") }, onClick = { done(); show(Viewpoint.Side) })
                                DropdownMenuItem(text = { Text("恢复默认宽度") }, onClick = {
                                    done()
                                    val reading = panorama.show(Viewpoint.Reading)
                                    session.panorama = if (panorama.fit && workspaceWidth >= 920)
                                        reading.copy(fitted = Dividers()) else reading.copy(wide = Dividers())
                                })
                                HorizontalDivider()
                            }
                            if (!pagesVisible) DropdownMenuItem(text = { Text("页面缩略图") },
                                onClick = { done(); togglePages() })
                            if (!undoVisible) DropdownMenuItem(text = { Text("撤销") }, enabled = canUndo,
                                onClick = { done(); if (controller.undo()) revision++ })
                            if (!redoVisible) DropdownMenuItem(text = { Text("重做") }, enabled = canRedo,
                                onClick = { done(); if (controller.redo()) revision++ })
                            DropdownMenuItem(text = { Text("跳转到页码") }, onClick = { done(); jumpDraft = "${currentPageIndex + 1}" })
                            DropdownMenuItem(text = { Text("重命名笔记") }, onClick = { done(); renameDraft = currentNotebook.name })
                            DropdownMenuItem(text = { Text("新建页面") }, onClick = { done(); controller.addPage(); revision++ })
                            DropdownMenuItem(text = { Text("仅手写笔") }, trailingIcon = { Switch(stylusOnly, null) },
                                onClick = { done(); togglePen() })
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
            if (stacked && !focused) Box(Modifier.align(Alignment.TopCenter).padding(top = 52.dp)) { brushes() }
        }
        HorizontalDivider(color = MaterialTheme.colorScheme.outlineVariant.copy(alpha = .5f))
        if (controller.persistenceFailed) Text("保存失败，请检查设备存储空间", color = MaterialTheme.colorScheme.error)
        PanoramaWorkspace(panorama, { session.panorama = it }, Modifier.fillMaxWidth().weight(1f), notes = {
            Row(Modifier.fillMaxSize()) {
            if (pagesOpen) {
                TabletPages(
                    currentNotebook,
                    onSelect = { controller.selectPage(it); pageRequest++; revision++ },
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
                        isFocusableInTouchMode = true
                        onZoom = { zoomPercent = it }
                        onRead = { id, settled ->
                            if (controller.followPage(id, settled)) revision++
                        }
                        onAppend = { controller.addPage(); revision++ }
                        onPenShortcut = { selecting = false; eraserSelected = !eraserSelected }
                        onSelection = { clip ->
                            if (clip == null) {
                                Toast.makeText(context, "请等页面加载完成，再圈选一个更大的区域", Toast.LENGTH_SHORT).show()
                            } else {
                                val target = if (selectSide) side else assistant
                                target.clip = clip
                                target.error = null
                                target.showSettings = false
                                selecting = false
                                pagesOpen = false
                                show(if (selectSide) Viewpoint.Side else Viewpoint.Reading)
                            }
                        }
                        onStrokeFinished = { pageId, strokes ->
                            controller.replacePageStrokes(pageId, strokes)
                            revision++
                        }
                    }
                },
                update = { view ->
                    view.loadNotebook(currentNotebook, currentPageIndex, pageRequest)
                    view.selecting = selecting
                    view.setViewport(fitWidth, fitRequest, zoomSteps)
                    source?.let { view.reveal(it, revealRequest) }
                    view.deskColor = desk.toArgb()
                    view.paper = currentNotebook.paper
                    view.eraserRadius = radius
                    view.brush = brush
                    view.strokeSize = strokeSize
                    view.inkColor = color.toArgb()
                    view.isEraserTool = eraserSelected
                    view.stylusOnly = stylusOnly
                },
            )
            }
        }) { isSide, ensureVisible ->
            StudyPanel(
                assistant = if (isSide) side else assistant,
                side = isSide,
                canBranch = side.pending == null,
                latest = assistant.turns.lastOrNull(),
                branch = { turn ->
                    side.reference = turn
                    side.error = null
                    side.showSettings = false
                    show(Viewpoint.Side)
                },
                locate = { turn ->
                    assistant.showSettings = false
                    assistant.locate = turn
                    show(Viewpoint.Main)
                },
                select = { startSelection(isSide) },
                reveal = { anchor ->
                    if (currentNotebook.pages.any { it.id == anchor.pageId }) {
                        controller.selectPage(anchor.pageId)
                        source = anchor
                        revealRequest++
                        revision++
                        show(Viewpoint.Notes)
                    } else Toast.makeText(context, "原页已被删除", Toast.LENGTH_SHORT).show()
                },
                clear = {
                    if (isSide) side.clear() else {
                        assistant.clear()
                        side.reference = null
                    }
                },
                close = { if (isSide) returnToMain() else hideAssistant() },
                onFocus = ensureVisible,
            )
        }
    }
}
