import Foundation
import Combine

/// Single source of truth for the library, the opened notebook, undo/redo and autosave.
///
/// Canvas coordination: `canvasRevision` is bumped whenever the canvas must reload from the
/// model (open, add/delete page, undo, redo, clear). Strokes committed by the
/// canvas are written through `commitPageStrokes(_:on:)` without bumping the revision, because
/// the canvas already displays them — this avoids re-entrant reloads while finishing a stroke.
final class NotebookController: ObservableObject {
    @Published private(set) var currentNotebook: Notebook?
    @Published private(set) var summaries: [NotebookSummary] = []
    @Published private(set) var canvasRevision: Int = 0
    @Published private(set) var pageJump: Int = 0
    @Published private(set) var canUndo: Bool = false
    @Published private(set) var canRedo: Bool = false
    @Published private(set) var persistenceFailed: Bool = false
    @Published private(set) var lastOpenedId: String?

    private struct Snapshot {
        var pages: [NotePage]
        var currentPageId: String
    }

    private struct History {
        var undo: [Snapshot] = []
        var redo: [Snapshot] = []
    }

    private static let maxUndoDepth = 60

    private let store: NotebookStore
    private var notebooks: [String: Notebook] = [:]
    private var order: [String] = []
    private var histories: [String: History] = [:]
    private var readingChanged = false

    init(store: NotebookStore = NotebookStore()) {
        self.store = store
        let loaded = store.loadWorkspace()
        for notebook in loaded.notebooks {
            notebooks[notebook.id] = notebook
        }
        order = loaded.notebooks.map(\.id)
        if let last = loaded.index.lastOpenedId, notebooks[last] != nil {
            lastOpenedId = last
        }

        if notebooks.isEmpty {
            let notebook = Notebook.newBlank(name: "未命名笔记")
            notebooks[notebook.id] = notebook
            order = [notebook.id]
            persistNotebook(notebook)
            persistIndex()
        } else if loaded.index.notebookOrder != order || loaded.index.lastOpenedId != lastOpenedId {
            persistIndex()
        }
        refreshSummaries()
    }

    // MARK: - Library

    /// Creates a new blank notebook, makes it the most recent entry and opens it.
    @discardableResult
    func createNotebook() -> String {
        let notebook = Notebook.newBlank(name: nextNotebookName())
        notebooks[notebook.id] = notebook
        order.insert(notebook.id, at: 0)
        histories[notebook.id] = History()
        persistNotebook(notebook)
        openNotebook(notebook.id)
        return notebook.id
    }

    /// Only publish the new notebook once both its PDF and metadata are durable.
    func addImportedNotebook(_ notebook: Notebook) throws {
        guard notebooks[notebook.id] == nil else { throw CocoaError(.fileWriteFileExists) }
        try store.saveNotebook(notebook)
        notebooks[notebook.id] = notebook
        order.insert(notebook.id, at: 0)
        openNotebook(notebook.id)
    }

    func openNotebook(_ id: String) {
        guard let notebook = notebooks[id] else { return }
        saveReadingPosition()
        currentNotebook = notebook
        lastOpenedId = id
        canvasRevision &+= 1
        refreshHistoryFlags()
        refreshSummaries()
        persistIndex()
    }

    func closeNotebook() {
        guard currentNotebook != nil else { return }
        saveReadingPosition()
        currentNotebook = nil
        refreshSummaries()
    }

    func renameNotebook(_ id: String, to rawName: String) {
        let trimmed = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, var notebook = notebooks[id] else { return }
        let name = String(trimmed.prefix(60))
        guard notebook.name != name else { return }
        notebook.name = name
        notebook.updatedAt = Date.now.timeIntervalSince1970
        notebooks[id] = notebook
        if currentNotebook?.id == id {
            currentNotebook = notebook
        }
        persistNotebook(notebook)
        refreshSummaries()
    }

    func renameCurrentNotebook(to name: String) {
        guard let id = currentNotebook?.id else { return }
        renameNotebook(id, to: name)
    }

    /// Deletes a notebook (and its file). The library never becomes empty: a fresh blank
    /// notebook is created instead of leaving zero notebooks.
    func deleteNotebook(_ id: String) {
        guard notebooks[id] != nil else { return }
        notebooks[id] = nil
        order.removeAll { $0 == id }
        histories[id] = nil
        do {
            try store.deleteNotebook(id: id)
        } catch {
            persistenceFailed = true
        }
        if currentNotebook?.id == id {
            readingChanged = false
            currentNotebook = nil
            canvasRevision &+= 1
        }
        if lastOpenedId == id {
            lastOpenedId = nil
        }
        if notebooks.isEmpty {
            let replacement = Notebook.newBlank(name: "未命名笔记")
            notebooks[replacement.id] = replacement
            order = [replacement.id]
            persistNotebook(replacement)
        }
        refreshHistoryFlags()
        refreshSummaries()
        persistIndex()
    }

    // MARK: - Page editing (active notebook)

    /// Called by the canvas when a stroke was drawn or strokes were erased. The canvas already
    /// shows the new state, so `canvasRevision` is intentionally not bumped.
    func commitPageStrokes(_ strokes: [InkStroke], on pageId: String? = nil) {
        guard let notebook = currentNotebook,
              let index = notebook.pages.firstIndex(where: { $0.id == (pageId ?? notebook.currentPageId) }) else { return }
        guard notebook.pages[index].strokes != strokes else { return }
        // An adjacent sheet can be edited while the midpoint is on another
        // page. Record the touched page in the undo snapshot as well.
        followPage(notebook.pages[index].id, settled: false)
        applyMutation(recordHistory: true, bumpCanvas: false) { draft in
            draft.pages[index].strokes = strokes
        }
    }

    func clearCurrentPage() {
        guard let notebook = currentNotebook, !notebook.currentPage.strokes.isEmpty else { return }
        applyMutation(recordHistory: true, bumpCanvas: true) { draft in
            guard let pageIndex = draft.pages.firstIndex(where: { $0.id == draft.currentPageId }) else { return }
            draft.pages[pageIndex].strokes = []
        }
    }

    func setPaper(_ paper: Paper) {
        guard currentNotebook?.paper != paper else { return }
        applyMutation(recordHistory: false, bumpCanvas: false) { $0.paper = paper }
    }

    func addPage() {
        applyMutation(recordHistory: true, bumpCanvas: true) { draft in
            let page = NotePage.blank()
            draft.pages.append(page)
            draft.currentPageId = page.id
        }
    }

    func deleteCurrentPage() {
        guard let id = currentNotebook?.currentPageId else { return }
        deletePage(id)
    }

    func deletePage(_ pageId: String) {
        guard let notebook = currentNotebook, notebook.pages.count > 1,
              notebook.pages.contains(where: { $0.id == pageId }) else { return }
        applyMutation(recordHistory: true, bumpCanvas: true) { draft in
            guard let index = draft.pages.firstIndex(where: { $0.id == pageId }) else { return }
            draft.pages.remove(at: index)
            if draft.currentPageId == pageId {
                let nextIndex = min(index, draft.pages.count - 1)
                draft.currentPageId = draft.pages[nextIndex].id
            }
        }
    }

    func selectPage(_ pageId: String) {
        guard currentNotebook?.pages.contains(where: { $0.id == pageId }) == true else { return }
        followPage(pageId, settled: true)
        pageJump &+= 1
    }

    /// Reading changes the active thumbnail without requesting a scroll or an
    /// ink reload. A fling across multiple pages only writes once, at rest.
    func followPage(_ pageId: String, settled: Bool) {
        guard var notebook = currentNotebook else { return }
        if notebook.currentPageId != pageId {
            guard notebook.pages.contains(where: { $0.id == pageId }) else { return }
            notebook.currentPageId = pageId
            notebooks[notebook.id] = notebook
            currentNotebook = notebook
            readingChanged = true
        }
        if settled { saveReadingPosition() }
    }

    private func saveReadingPosition() {
        if readingChanged, let notebook = currentNotebook {
            persistNotebook(notebook)
        }
    }

    // MARK: - Undo / redo

    func undo() {
        guard let id = currentNotebook?.id,
              var history = histories[id],
              let snapshot = history.undo.popLast(),
              var notebook = notebooks[id] else { return }
        history.redo.append(inverse(of: snapshot, in: notebook))
        histories[id] = history
        restore(snapshot, into: &notebook)
        finishRestore(notebook)
    }

    func redo() {
        guard let id = currentNotebook?.id,
              var history = histories[id],
              let snapshot = history.redo.popLast(),
              var notebook = notebooks[id] else { return }
        history.undo.append(inverse(of: snapshot, in: notebook))
        histories[id] = history
        restore(snapshot, into: &notebook)
        finishRestore(notebook)
    }

    /// Redo targets the same sheet as undo even if the reader has scrolled
    /// between actions. A page insertion/deletion has a different destination.
    private func inverse(of snapshot: Snapshot, in notebook: Notebook) -> Snapshot {
        let target = snapshot.pages.count == notebook.pages.count ? snapshot.currentPageId : notebook.currentPageId
        return Snapshot(pages: notebook.pages, currentPageId: target)
    }

    private func restore(_ snapshot: Snapshot, into notebook: inout Notebook) {
        notebook.pages = snapshot.pages.isEmpty ? [NotePage.blank()] : snapshot.pages
        if notebook.pages.contains(where: { $0.id == snapshot.currentPageId }) {
            notebook.currentPageId = snapshot.currentPageId
        } else {
            notebook.currentPageId = notebook.pages[0].id
        }
    }

    private func finishRestore(_ notebook: Notebook) {
        var updated = notebook
        updated.updatedAt = Date.now.timeIntervalSince1970
        notebooks[updated.id] = updated
        currentNotebook = updated
        canvasRevision &+= 1
        refreshHistoryFlags()
        persistNotebook(updated)
        refreshSummaries()
    }

    // MARK: - Mutation plumbing

    private func applyMutation(recordHistory: Bool, bumpCanvas: Bool, _ body: (inout Notebook) -> Void) {
        guard let id = currentNotebook?.id, var notebook = notebooks[id] else { return }
        if recordHistory {
            pushUndo(for: id, snapshot: Snapshot(pages: notebook.pages, currentPageId: notebook.currentPageId))
        }
        body(&notebook)
        if notebook.pages.isEmpty {
            notebook.pages = [NotePage.blank()]
        }
        if !notebook.pages.contains(where: { $0.id == notebook.currentPageId }) {
            notebook.currentPageId = notebook.pages[0].id
        }
        notebook.updatedAt = Date.now.timeIntervalSince1970
        notebooks[id] = notebook
        currentNotebook = notebook
        if bumpCanvas {
            canvasRevision &+= 1
        }
        refreshHistoryFlags()
        persistNotebook(notebook)
        refreshSummaries()
    }

    private func pushUndo(for id: String, snapshot: Snapshot) {
        var history = histories[id] ?? History()
        history.undo.append(snapshot)
        if history.undo.count > Self.maxUndoDepth {
            history.undo.removeFirst(history.undo.count - Self.maxUndoDepth)
        }
        history.redo.removeAll()
        histories[id] = history
    }

    private func refreshHistoryFlags() {
        if let id = currentNotebook?.id, let history = histories[id] {
            canUndo = !history.undo.isEmpty
            canRedo = !history.redo.isEmpty
        } else {
            canUndo = false
            canRedo = false
        }
    }

    private func nextNotebookName() -> String {
        let names = Set(notebooks.values.map(\.name))
        if !names.contains("未命名笔记") {
            return "未命名笔记"
        }
        var number = notebooks.count + 1
        while names.contains("未命名笔记 \(number)") {
            number += 1
        }
        return "未命名笔记 \(number)"
    }

    private func refreshSummaries() {
        let list: [NotebookSummary] = order.compactMap { id in
            guard let notebook = notebooks[id] else { return nil }
            return NotebookSummary(
                id: notebook.id,
                name: notebook.name,
                pageCount: notebook.pages.count,
                strokeCount: notebook.totalStrokeCount,
                createdAt: notebook.createdAt,
                updatedAt: notebook.updatedAt,
                previewPage: notebook.previewPage,
                paper: notebook.paper,
                isLastOpened: notebook.id == lastOpenedId
            )
        }
        summaries = list.sorted { lhs, rhs in
            if lhs.updatedAt != rhs.updatedAt { return lhs.updatedAt > rhs.updatedAt }
            return lhs.createdAt > rhs.createdAt
        }
    }

    // MARK: - Persistence

    private func persistNotebook(_ notebook: Notebook) {
        if currentNotebook?.id == notebook.id { readingChanged = false }
        do {
            try store.saveNotebook(notebook)
            persistenceFailed = false
        } catch {
            persistenceFailed = true
        }
    }

    private func persistIndex() {
        var index = WorkspaceIndex()
        index.notebookOrder = order
        index.lastOpenedId = lastOpenedId
        index.savedAt = Date.now.timeIntervalSince1970
        do {
            try store.saveIndex(index)
        } catch {
            persistenceFailed = true
        }
    }
}
