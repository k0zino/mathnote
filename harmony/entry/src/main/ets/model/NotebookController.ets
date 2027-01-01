// Notebook / page / stroke state machine with per-notebook undo-redo history and
// synchronous autosave to the JSON library file. Mirrors the Android controller.

import { common } from '@kit.AbilityKit';
import { util } from '@kit.ArkTS';
import { InkStroke, NotePage, Notebook, NotebookLibrary, Paper } from './Types';
import { NotebookStore } from './NotebookStore';

const MAX_HISTORY: number = 50;

class NotebookSnapshot {
  pages: NotePage[] = [];
  currentPageId: string = '';
}

class NotebookHistory {
  undo: NotebookSnapshot[] = [];
  redo: NotebookSnapshot[] = [];
}

// Replace only the edited page. All other pages and their stroke arrays can
// be shared across history, even in a long textbook.
function withStrokes(page: NotePage, strokes: InkStroke[]): NotePage {
  const copy = new NotePage();
  copy.id = page.id;
  copy.pdfIndex = page.pdfIndex;
  copy.height = page.height;
  copy.strokes = strokes;
  return copy;
}

function copyStrokeForStorage(stroke: InkStroke): InkStroke {
  const copy = new InkStroke();
  copy.id = stroke.id;
  copy.brush = stroke.brush;
  copy.size = stroke.size;
  copy.color = stroke.color;
  copy.points = stroke.points.slice();
  return copy;
}

export class NotebookController {
  private store: NotebookStore | null = null;
  private library: NotebookLibrary = new NotebookLibrary();
  private histories: Map<string, NotebookHistory> = new Map();
  private readingChanged: boolean = false;
  persistenceFailed: boolean = false;
  lastSavedAt: number = 0;

  // Called once from Index.aboutToAppear with the UIAbility context.
  init(context: common.UIAbilityContext): void {
    if (this.store !== null) {
      return;
    }
    this.store = new NotebookStore(context);
    const stored = this.store.loadLibrary();
    if (stored !== null) {
      this.library = stored;
    }
    if (this.library.notebooks.length === 0) {
      const notebook = this.buildNotebook(this.nextNotebookName());
      this.library.notebooks.push(notebook);
      this.library.currentNotebookId = notebook.id;
      this.persist();
    }
    this.ensureActive();
  }

  private newId(): string {
    return util.generateRandomUUID(true);
  }

  private buildPage(): NotePage {
    const page = new NotePage();
    page.id = this.newId();
    return page;
  }

  private buildNotebook(name: string): Notebook {
    const notebook = new Notebook();
    notebook.id = this.newId();
    notebook.name = name;
    const page = this.buildPage();
    notebook.pages.push(page);
    notebook.currentPageId = page.id;
    notebook.updatedAt = Date.now();
    return notebook;
  }

  private nextNotebookName(): string {
    let number = this.library.notebooks.length + 1;
    let name = `未命名笔记 ${number}`;
    while (this.hasNotebookName(name)) {
      number++;
      name = `未命名笔记 ${number}`;
    }
    return name;
  }

  private hasNotebookName(name: string): boolean {
    for (let i = 0; i < this.library.notebooks.length; i++) {
      if (this.library.notebooks[i].name === name) {
        return true;
      }
    }
    return false;
  }

  private ensureActive(): Notebook {
    let notebook: Notebook | null = null;
    for (let i = 0; i < this.library.notebooks.length; i++) {
      if (this.library.notebooks[i].id === this.library.currentNotebookId) {
        notebook = this.library.notebooks[i];
        break;
      }
    }
    if (notebook === null) {
      notebook = this.library.notebooks[0];
      this.library.currentNotebookId = notebook.id;
    }
    if (notebook.pages.length === 0) {
      const page = this.buildPage();
      notebook.pages.push(page);
      notebook.currentPageId = page.id;
    }
    let pageFound = false;
    for (let i = 0; i < notebook.pages.length; i++) {
      if (notebook.pages[i].id === notebook.currentPageId) {
        pageFound = true;
        break;
      }
    }
    if (!pageFound) {
      notebook.currentPageId = notebook.pages[0].id;
    }
    return notebook;
  }

  // ---- Queries ----

  get notebooks(): Notebook[] {
    return this.library.notebooks;
  }

  currentNotebook(): Notebook {
    return this.ensureActive();
  }

  currentPageIndex(): number {
    const notebook = this.ensureActive();
    for (let i = 0; i < notebook.pages.length; i++) {
      if (notebook.pages[i].id === notebook.currentPageId) {
        return i;
      }
    }
    return 0;
  }

  currentPage(): NotePage {
    const notebook = this.ensureActive();
    return notebook.pages[this.currentPageIndex()];
  }

  canUndo(): boolean {
    const history = this.histories.get(this.ensureActive().id);
    return history !== undefined && history.undo.length > 0;
  }

  canRedo(): boolean {
    const history = this.histories.get(this.ensureActive().id);
    return history !== undefined && history.redo.length > 0;
  }

  // ---- History ----

  private history(notebookId: string): NotebookHistory {
    const existing = this.histories.get(notebookId);
    if (existing !== undefined) {
      return existing;
    }
    const created = new NotebookHistory();
    this.histories.set(notebookId, created);
    return created;
  }

  private snapshot(notebook: Notebook, reverse?: NotebookSnapshot): NotebookSnapshot {
    const snap = new NotebookSnapshot();
    // Scrolling away after an edit must not retarget the opposite action.
    snap.currentPageId = reverse && reverse.pages.length === notebook.pages.length ?
      reverse.currentPageId : notebook.currentPageId;
    snap.pages = notebook.pages.slice();
    return snap;
  }

  private recordHistory(notebook: Notebook): void {
    const history = this.history(notebook.id);
    history.undo.push(this.snapshot(notebook));
    while (history.undo.length > MAX_HISTORY) {
      history.undo.shift();
    }
    history.redo = [];
  }

  private restore(notebook: Notebook, snap: NotebookSnapshot): void {
    notebook.pages = snap.pages;
    notebook.currentPageId = snap.currentPageId;
    notebook.updatedAt = Date.now();
  }

  // ---- Notebook operations ----

  createNotebook(): Notebook {
    const notebook = this.buildNotebook(this.nextNotebookName());
    this.library.notebooks.unshift(notebook);
    this.library.currentNotebookId = notebook.id;
    this.persist();
    return notebook;
  }

  addImportedNotebook(notebook: Notebook): boolean {
    const previous = this.library.currentNotebookId;
    this.library.notebooks.unshift(notebook);
    this.library.currentNotebookId = notebook.id;
    this.persist();
    if (this.persistenceFailed) {
      this.library.notebooks.shift();
      this.library.currentNotebookId = previous;
      this.store?.removeOriginal(notebook.id);
      return false;
    }
    return true;
  }

  renameNotebook(id: string, name: string): void {
    const title = name.trim();
    if (!title) {
      return;
    }
    for (const book of this.library.notebooks) {
      if (book.id === id && book.name !== title) {
        book.name = title;
        book.updatedAt = Date.now();
        this.persist();
        break;
      }
    }
  }

  openNotebook(id: string): boolean {
    let found = false;
    for (let i = 0; i < this.library.notebooks.length; i++) {
      if (this.library.notebooks[i].id === id) {
        found = true;
        break;
      }
    }
    if (!found) {
      return false;
    }
    this.library.currentNotebookId = id;
    this.ensureActive();
    this.persist();
    return true;
  }

  deleteNotebook(id: string): boolean {
    let index = -1;
    for (let i = 0; i < this.library.notebooks.length; i++) {
      if (this.library.notebooks[i].id === id) {
        index = i;
        break;
      }
    }
    if (index < 0) {
      return false;
    }
    const previous = this.library.currentNotebookId;
    const before = this.library.notebooks.slice();
    this.library.notebooks.splice(index, 1);
    if (this.library.notebooks.length === 0) {
      const fresh = this.buildNotebook(this.nextNotebookName());
      this.library.notebooks.push(fresh);
      this.library.currentNotebookId = fresh.id;
    } else if (this.library.currentNotebookId === id) {
      this.library.currentNotebookId = this.library.notebooks[0].id;
    }
    this.ensureActive();
    this.persist();
    if (this.persistenceFailed) {
      this.library.notebooks = before;
      this.library.currentNotebookId = previous;
      return false;
    }
    this.histories.delete(id);
    this.store?.removeOriginal(id);
    return true;
  }

  // ---- Page operations ----

  // The template belongs to this notebook, independently of ink history.
  setPaper(paper: Paper): void {
    const notebook = this.ensureActive();
    if (notebook.paper === paper) {
      return;
    }
    notebook.paper = paper;
    notebook.updatedAt = Date.now();
    this.persist();
  }

  addPage(): boolean {
    const notebook = this.ensureActive();
    this.recordHistory(notebook);
    const page = this.buildPage();
    notebook.pages.push(page);
    notebook.currentPageId = page.id;
    notebook.updatedAt = Date.now();
    this.persist();
    return true;
  }

  deleteCurrentPage(): boolean {
    const notebook = this.ensureActive();
    if (notebook.pages.length <= 1) {
      return false;
    }
    this.recordHistory(notebook);
    const index = this.currentPageIndex();
    const remaining: NotePage[] = [];
    for (let i = 0; i < notebook.pages.length; i++) {
      if (i !== index) {
        remaining.push(notebook.pages[i]);
      }
    }
    notebook.pages = remaining;
    const nextIndex = Math.min(index, notebook.pages.length - 1);
    notebook.currentPageId = notebook.pages[nextIndex].id;
    notebook.updatedAt = Date.now();
    this.persist();
    return true;
  }

  selectPage(pageId: string, settled: boolean = true): boolean {
    const notebook = this.ensureActive();
    let found = false;
    for (let i = 0; i < notebook.pages.length; i++) {
      if (notebook.pages[i].id === pageId) {
        found = true;
        break;
      }
    }
    if (!found) {
      return false;
    }
    if (notebook.currentPageId !== pageId) {
      notebook.currentPageId = pageId;
      this.readingChanged = true;
    }
    // A long fling can cross many pages. Only persist its final position.
    if (settled && this.readingChanged) {
      this.persist();
    }
    return true;
  }

  // ---- Stroke operations ----

  addStroke(stroke: InkStroke): boolean {
    if (stroke.points.length < 4) {
      return false;
    }
    const notebook = this.ensureActive();
    const index = this.currentPageIndex();
    const page = notebook.pages[index];
    this.recordHistory(notebook);
    notebook.pages[index] = withStrokes(page, page.strokes.concat([copyStrokeForStorage(stroke)]));
    notebook.updatedAt = Date.now();
    this.persist();
    return true;
  }

  eraseStrokes(ids: string[]): boolean {
    if (ids.length === 0) {
      return false;
    }
    const notebook = this.ensureActive();
    const index = this.currentPageIndex();
    const page = notebook.pages[index];
    const kept: InkStroke[] = [];
    let removed = 0;
    for (let i = 0; i < page.strokes.length; i++) {
      if (ids.indexOf(page.strokes[i].id) >= 0) {
        removed++;
      } else {
        kept.push(page.strokes[i]);
      }
    }
    if (removed === 0) {
      return false;
    }
    this.recordHistory(notebook);
    notebook.pages[index] = withStrokes(page, kept);
    notebook.updatedAt = Date.now();
    this.persist();
    return true;
  }

  clearCurrentPage(): boolean {
    const notebook = this.ensureActive();
    const index = this.currentPageIndex();
    const page = notebook.pages[index];
    if (page.strokes.length === 0) {
      return false;
    }
    this.recordHistory(notebook);
    notebook.pages[index] = withStrokes(page, []);
    notebook.updatedAt = Date.now();
    this.persist();
    return true;
  }

  undo(): boolean {
    const notebook = this.ensureActive();
    const history = this.history(notebook.id);
    const snap = history.undo.pop();
    if (snap === undefined) {
      return false;
    }
    history.redo.push(this.snapshot(notebook, snap));
    this.restore(notebook, snap);
    this.persist();
    return true;
  }

  redo(): boolean {
    const notebook = this.ensureActive();
    const history = this.history(notebook.id);
    const snap = history.redo.pop();
    if (snap === undefined) {
      return false;
    }
    history.undo.push(this.snapshot(notebook, snap));
    this.restore(notebook, snap);
    this.persist();
    return true;
  }

  // ---- Persistence ----

  private persist(): void {
    this.readingChanged = false;
    this.library.version = 1;
    if (this.store === null) {
      this.persistenceFailed = true;
      return;
    }
    const ok = this.store.saveLibrary(this.library);
    this.persistenceFailed = !ok;
    if (ok) {
      this.lastSavedAt = Date.now();
    }
  }

  getPrefBool(key: string, fallback: boolean): boolean {
    return this.store !== null ? this.store.getBool(key, fallback) : fallback;
  }

  setPrefBool(key: string, value: boolean): void {
    if (this.store !== null) {
      this.store.putBool(key, value);
    }
  }

  getPrefNumber(key: string, fallback: number): number {
    return this.store !== null ? this.store.getNumber(key, fallback) : fallback;
  }

  setPrefNumber(key: string, value: number): void {
    if (this.store !== null) {
      this.store.putNumber(key, value);
    }
  }

  getPrefString(key: string, fallback: string): string {
    return this.store !== null ? this.store.getString(key, fallback) : fallback;
  }

  setPrefString(key: string, value: string): void {
    if (this.store !== null) {
      this.store.putString(key, value);
    }
  }
}
