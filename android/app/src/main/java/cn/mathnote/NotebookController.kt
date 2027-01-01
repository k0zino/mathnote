package cn.mathnote

import android.content.Context
import cn.mathnote.data.NotebookStore
import cn.mathnote.data.PdfPaper
import cn.mathnote.ink.InkStroke
import cn.mathnote.ink.PAGE_HEIGHT
import cn.mathnote.ink.PAGE_WIDTH
import cn.mathnote.ink.Paper
import java.io.IOException
import java.util.UUID

data class NotePage(
    val id: String,
    val width: Float = PAGE_WIDTH,
    val height: Float = PAGE_HEIGHT,
    val strokes: List<InkStroke> = emptyList(),
    val pdfIndex: Int? = null,
)

data class Notebook(
    val id: String,
    val name: String,
    val pages: List<NotePage>,
    val currentPageId: String = pages.first().id,
    val paper: Paper = Paper.Plain,
)

private data class NotebookSnapshot(
    val pages: List<NotePage>,
    val currentPageId: String,
)

private class NotebookHistory {
    val undo = ArrayDeque<NotebookSnapshot>()
    val redo = ArrayDeque<NotebookSnapshot>()
}

class NotebookController(context: Context) {
    private val store = NotebookStore(context.applicationContext)
    private val items = mutableListOf<Notebook>()
    private val histories = mutableMapOf<String, NotebookHistory>()
    private var activeNotebookId = ""

    var persistenceFailed = false
        private set

    init {
        val stored = store.load()
        items += stored?.notebooks.orEmpty().ifEmpty {
            listOf(Notebook(newId(), "未命名笔记", listOf(blankPage())))
        }
        activeNotebookId = stored?.currentNotebookId
            ?.takeIf { id -> items.any { it.id == id } }
            ?: items.first().id
        if (stored == null) persist()
    }

    val notebooks: List<Notebook>
        get() = items.toList()

    val currentNotebookId: String
        get() = activeNotebookId

    val currentNotebook: Notebook
        get() = items.first { it.id == activeNotebookId }

    val currentPageIndex: Int
        get() = currentNotebook.pages.indexOfFirst { it.id == currentNotebook.currentPageId }
            .coerceAtLeast(0)

    val currentPage: NotePage
        get() = currentNotebook.pages[currentPageIndex]

    val canUndo: Boolean
        get() = history().undo.isNotEmpty()

    val canRedo: Boolean
        get() = history().redo.isNotEmpty()

    fun replacePageStrokes(pageId: String, strokes: List<InkStroke>) {
        // A pen can land on either visible page before the scroll midpoint
        // crosses the gutter. Give undo the same target as the pen.
        if (currentNotebook.pages.none { it.id == pageId }) return
        followPage(pageId, settled = false)
        recordHistory()
        replaceCurrentPage(currentPage.copy(strokes = strokes.toList()))
        persist()
    }

    fun clearCurrentPage() {
        if (currentPage.strokes.isEmpty()) return
        replacePageStrokes(currentPage.id, emptyList())
    }

    fun setPaper(paper: Paper) {
        if (currentNotebook.paper == paper) return
        replaceCurrentNotebook(currentNotebook.copy(paper = paper))
        persist()
    }

    fun addPage() {
        recordHistory()
        val page = blankPage()
        replaceCurrentNotebook(
            currentNotebook.copy(
                pages = currentNotebook.pages + page,
                currentPageId = page.id,
            ),
        )
        persist()
    }

    fun deleteCurrentPage() {
        if (currentNotebook.pages.size <= 1) return
        recordHistory()
        val remaining = currentNotebook.pages.filterNot { it.id == currentPage.id }
        val index = currentPageIndex.coerceAtMost(remaining.lastIndex)
        replaceCurrentNotebook(
            currentNotebook.copy(
                pages = remaining,
                currentPageId = remaining[index].id,
            ),
        )
        persist()
    }

    private var readingChanged = false

    // Highlight thumbnails while scrolling; write the library only at rest.
    fun followPage(pageId: String, settled: Boolean): Boolean {
        val changed = currentNotebook.currentPageId != pageId
        if (changed) {
            if (currentNotebook.pages.none { it.id == pageId }) return false
            replaceCurrentNotebook(currentNotebook.copy(currentPageId = pageId))
            readingChanged = true
        }
        if (settled && readingChanged) persist()
        return changed
    }

    fun selectPage(pageId: String) {
        followPage(pageId, settled = true)
    }

    fun createNotebook() {
        var number = items.size + 1
        var name = "未命名笔记 $number"
        while (items.any { it.name == name }) {
            number++
            name = "未命名笔记 $number"
        }
        val notebook = Notebook(newId(), name, listOf(blankPage()))
        items += notebook
        activeNotebookId = notebook.id
        persist()
    }

    fun addImportedNotebook(notebook: Notebook): Boolean {
        val previous = activeNotebookId
        items += notebook
        activeNotebookId = notebook.id
        persist()
        if (!persistenceFailed) return true
        items.removeAt(items.lastIndex)
        activeNotebookId = previous
        return false
    }

    fun deleteNotebook(context: Context, id: String) {
        val index = items.indexOfFirst { it.id == id }
        if (index == -1) return
        val previous = activeNotebookId
        val deleted = items.removeAt(index)
        val empty = items.isEmpty()
        if (empty) items.add(Notebook(newId(), "未命名笔记", listOf(blankPage())))
        if (id == previous) activeNotebookId = items.first().id
        persist()
        if (persistenceFailed) {
            if (empty) items.clear()
            items.add(index, deleted)
            activeNotebookId = previous
        } else {
            histories.remove(id)
            PdfPaper.delete(context, id)
        }
    }

    fun openNotebook(notebookId: String) {
        if (items.none { it.id == notebookId }) return
        activeNotebookId = notebookId
        persist()
    }

    fun renameCurrentNotebook(name: String) {
        val title = name.trim()
        if (title.isEmpty() || title == currentNotebook.name) return
        replaceCurrentNotebook(currentNotebook.copy(name = title))
        persist()
    }

    fun undo(): Boolean {
        val history = history()
        if (history.undo.isEmpty()) return false
        val entry = history.undo.removeLast()
        history.redo.addLast(snapshot(entry))
        restore(entry)
        persist()
        return true
    }

    fun redo(): Boolean {
        val history = history()
        if (history.redo.isEmpty()) return false
        val entry = history.redo.removeLast()
        history.undo.addLast(snapshot(entry))
        restore(entry)
        persist()
        return true
    }

    private fun history() = histories.getOrPut(activeNotebookId) { NotebookHistory() }

    // Page edits replace the page list, so a snapshot shares every unchanged
    // stroke. Both directions of an ink edit target the original sheet, even
    // when the reader has scrolled away before pressing undo/redo.
    private fun snapshot(reverse: NotebookSnapshot? = null): NotebookSnapshot {
        val notebook = currentNotebook
        val target = reverse?.takeIf { it.pages.size == notebook.pages.size }?.currentPageId
        return NotebookSnapshot(notebook.pages, target ?: notebook.currentPageId)
    }

    private fun recordHistory() {
        val history = history()
        history.undo.addLast(snapshot())
        while (history.undo.size > 50) history.undo.removeFirst()
        history.redo.clear()
    }

    private fun restore(snapshot: NotebookSnapshot) {
        replaceCurrentNotebook(
            currentNotebook.copy(
                pages = snapshot.pages,
                currentPageId = snapshot.currentPageId,
            ),
        )
    }

    private fun replaceCurrentPage(page: NotePage) {
        val index = currentPageIndex
        replaceCurrentNotebook(
            currentNotebook.copy(
                pages = currentNotebook.pages.mapIndexed { pageIndex, item ->
                    if (pageIndex == index) page else item
                },
            ),
        )
    }

    private fun replaceCurrentNotebook(notebook: Notebook) {
        val index = items.indexOfFirst { it.id == activeNotebookId }
        items[index] = notebook
    }

    private fun persist() {
        readingChanged = false
        persistenceFailed = try {
            store.save(items, activeNotebookId)
            false
        } catch (_: IOException) {
            true
        } catch (_: SecurityException) {
            true
        }
    }

    private fun blankPage() = NotePage(id = newId())

    private fun newId(): String = UUID.randomUUID().toString()
}
