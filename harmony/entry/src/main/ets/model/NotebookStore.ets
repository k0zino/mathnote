// Local persistence: notebook library as JSON in the app sandbox files dir,
// and small UI preferences (stylus-only mode, per-tool color/size) via preferences.

import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { fileIo as fs } from '@kit.CoreFileKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { util } from '@kit.ArkTS';
import { InkStroke, NotePage, Notebook, NotebookLibrary, Paper, PAPERS, PAGE_WIDTH } from './Types';

const LIBRARY_FILE: string = 'mathnote_library.json';
const PREFERENCES_NAME: string = 'mathnote_prefs';

function copyStroke(raw: InkStroke): InkStroke | null {
  if (raw === null || raw === undefined) {
    return null;
  }
  if (!Array.isArray(raw.points)) {
    return null;
  }
  const points: number[] = [];
  for (let i = 0; i < raw.points.length; i++) {
    const value: number = raw.points[i];
    if (typeof value !== 'number' || !Number.isFinite(value)) {
      return null;
    }
    points.push(value);
  }
  // Ignore a trailing partial point, if any.
  const usable = points.length - (points.length % 4);
  points.length = usable;

  const stroke = new InkStroke();
  stroke.id = typeof raw.id === 'string' && raw.id.length > 0 ? raw.id : util.generateRandomUUID(true);
  stroke.brush = typeof raw.brush === 'number' && raw.brush >= 0 && raw.brush <= 3 ? raw.brush : 0;
  stroke.size = typeof raw.size === 'number' && Number.isFinite(raw.size) && raw.size > 0 ? raw.size : 1;
  stroke.color = typeof raw.color === 'string' && raw.color.length > 0 ? raw.color : '#1f2328';
  stroke.points = points;
  return stroke;
}

function copyPage(raw: NotePage): NotePage | null {
  if (raw === null || raw === undefined || !Array.isArray(raw.strokes)) {
    return null;
  }
  const page = new NotePage();
  page.id = typeof raw.id === 'string' ? raw.id : '';
  if (Number.isInteger(raw.pdfIndex) && raw.pdfIndex >= 0 && raw.pdfIndex < 2000) {
    page.pdfIndex = raw.pdfIndex;
    if (Number.isFinite(raw.height) && raw.height > 0) {
      page.height = Math.min(PAGE_WIDTH * 5, Math.max(PAGE_WIDTH / 5, raw.height));
    }
  }
  page.strokes = [];
  for (let i = 0; i < raw.strokes.length; i++) {
    const stroke = copyStroke(raw.strokes[i]);
    if (stroke !== null) {
      page.strokes.push(stroke);
    }
  }
  return page;
}

function copyNotebook(raw: Notebook, defaultPaper: Paper): Notebook | null {
  if (raw === null || raw === undefined || !Array.isArray(raw.pages)) {
    return null;
  }
  const notebook = new Notebook();
  notebook.id = typeof raw.id === 'string' ? raw.id : '';
  notebook.name = typeof raw.name === 'string' && raw.name.length > 0 ? raw.name : '未命名笔记';
  notebook.paper = PAPERS.includes(raw.paper) ? raw.paper : defaultPaper;
  notebook.pages = [];
  for (let i = 0; i < raw.pages.length; i++) {
    const page = copyPage(raw.pages[i]);
    if (page !== null) {
      notebook.pages.push(page);
    }
  }
  if (notebook.pages.length === 0) {
    return null;
  }
  notebook.currentPageId = typeof raw.currentPageId === 'string' ? raw.currentPageId : '';
  notebook.updatedAt = typeof raw.updatedAt === 'number' && Number.isFinite(raw.updatedAt) ? raw.updatedAt : 0;
  return notebook;
}

// Validates and revives the JSON produced by JSON.stringify(library).
export function reviveLibrary(text: string, defaultPaper: Paper = Paper.Plain): NotebookLibrary | null {
  let raw: NotebookLibrary;
  try {
    raw = JSON.parse(text) as NotebookLibrary;
  } catch (err) {
    return null;
  }
  if (raw === null || raw === undefined || !Array.isArray(raw.notebooks)) {
    return null;
  }
  const library = new NotebookLibrary();
  library.version = typeof raw.version === 'number' ? raw.version : 1;
  library.notebooks = [];
  for (let i = 0; i < raw.notebooks.length; i++) {
    const notebook = copyNotebook(raw.notebooks[i], defaultPaper);
    if (notebook !== null) {
      library.notebooks.push(notebook);
    }
  }
  if (library.notebooks.length === 0) {
    return null;
  }
  library.currentNotebookId = typeof raw.currentNotebookId === 'string' ? raw.currentNotebookId : '';
  return library;
}

export class NotebookStore {
  private context: common.UIAbilityContext;
  private libraryPath: string = '';
  private prefs: preferences.Preferences | null = null;

  constructor(context: common.UIAbilityContext) {
    this.context = context;
    this.libraryPath = context.filesDir + '/' + LIBRARY_FILE;
  }

  loadLibrary(): NotebookLibrary | null {
    try {
      if (!fs.accessSync(this.libraryPath)) {
        return null;
      }
      const text: string = fs.readTextSync(this.libraryPath);
      return reviveLibrary(text, this.getBool('paperGrid', false) ? Paper.Grid : Paper.Plain);
    } catch (err) {
      const error = err as BusinessError;
      console.error(`MathNote: failed to read library: ${error.code} ${error.message}`);
      return null;
    }
  }

  saveLibrary(library: NotebookLibrary): boolean {
    // Replace the previous library only after writing the full new revision.
    const temporary = `${this.libraryPath}.tmp`;
    try {
      const text: string = JSON.stringify(library);
      const file = fs.openSync(temporary,
        fs.OpenMode.READ_WRITE | fs.OpenMode.CREATE | fs.OpenMode.TRUNC);
      try {
        const bytes = new util.TextEncoder().encodeInto(text);
        if (fs.writeSync(file.fd, bytes.buffer) !== bytes.byteLength) {
          return false;
        }
      } finally {
        fs.closeSync(file);
      }
      fs.renameSync(temporary, this.libraryPath);
      return true;
    } catch (err) {
      const error = err as BusinessError;
      console.error(`MathNote: failed to write library: ${error.code} ${error.message}`);
      return false;
    }
  }

  removeOriginal(id: string): void {
    if (!/^[a-f0-9-]{36}$/i.test(id)) {
      return;
    }
    try {
      const path = `${this.context.filesDir}/${id}.pdf`;
      if (fs.accessSync(path)) {
        fs.unlinkSync(path);
      }
    } catch (_) {
      // The original may already have been removed outside the app.
    }
  }

  private getPrefs(): preferences.Preferences | null {
    if (this.prefs !== null) {
      return this.prefs;
    }
    try {
      const options: preferences.Options = { name: PREFERENCES_NAME };
      this.prefs = preferences.getPreferencesSync(this.context, options);
    } catch (err) {
      const error = err as BusinessError;
      console.error(`MathNote: failed to open preferences: ${error.code} ${error.message}`);
      this.prefs = null;
    }
    return this.prefs;
  }

  getBool(key: string, fallback: boolean): boolean {
    const prefs = this.getPrefs();
    if (prefs === null) {
      return fallback;
    }
    try {
      const value = prefs.getSync(key, fallback);
      if (typeof value === 'boolean') {
        return value;
      }
    } catch (err) {
      return fallback;
    }
    return fallback;
  }

  putBool(key: string, value: boolean): void {
    const prefs = this.getPrefs();
    if (prefs === null) {
      return;
    }
    try {
      prefs.putSync(key, value);
      prefs.flush();
    } catch (err) {
      const error = err as BusinessError;
      console.error(`MathNote: failed to save preference ${key}: ${error.code} ${error.message}`);
    }
  }

  getNumber(key: string, fallback: number): number {
    const prefs = this.getPrefs();
    if (prefs === null) {
      return fallback;
    }
    try {
      const value = prefs.getSync(key, fallback);
      if (typeof value === 'number' && Number.isFinite(value)) {
        return value;
      }
    } catch (err) {
      return fallback;
    }
    return fallback;
  }

  putNumber(key: string, value: number): void {
    const prefs = this.getPrefs();
    if (prefs === null) {
      return;
    }
    try {
      prefs.putSync(key, value);
      prefs.flush();
    } catch (err) {
      const error = err as BusinessError;
      console.error(`MathNote: failed to save preference ${key}: ${error.code} ${error.message}`);
    }
  }

  getString(key: string, fallback: string): string {
    const prefs = this.getPrefs();
    if (prefs === null) {
      return fallback;
    }
    try {
      const value = prefs.getSync(key, fallback);
      if (typeof value === 'string') {
        return value;
      }
    } catch (err) {
      return fallback;
    }
    return fallback;
  }

  putString(key: string, value: string): void {
    const prefs = this.getPrefs();
    if (prefs === null) {
      return;
    }
    try {
      prefs.putSync(key, value);
      prefs.flush();
    } catch (err) {
      const error = err as BusinessError;
      console.error(`MathNote: failed to save preference ${key}: ${error.code} ${error.message}`);
    }
  }
}
