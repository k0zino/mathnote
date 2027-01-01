// Shared data model for the MathNote HarmonyOS app.
// Document coordinates mirror the desktop/Android apps: 820 x 1160 per page.

export const PAGE_WIDTH: number = 820;
export const PAGE_HEIGHT: number = 1160;

export enum Paper {
  Plain = 'plain',
  Grid = 'grid',
  Cream = 'creamGrid'
}

export const PAPERS: Paper[] = [Paper.Plain, Paper.Grid, Paper.Cream];

export function paperName(paper: Paper): string {
  return paper === Paper.Cream ? '淡黄方格' : paper === Paper.Grid ? '白色方格' : '白纸';
}

// Must match mathnote::ink::Brush in android/core/ink_core.hpp.
export enum Brush {
  Pen = 0,
  Ballpoint = 1,
  Fountain = 2,
  Highlighter = 3,
}

export enum ToolKind {
  Pen = 0,
  Ballpoint = 1,
  Fountain = 2,
  Highlighter = 3,
  Eraser = 4,
}

export const ALL_TOOLS: ToolKind[] = [
  ToolKind.Pen,
  ToolKind.Ballpoint,
  ToolKind.Fountain,
  ToolKind.Highlighter,
  ToolKind.Eraser,
];

export const HIGHLIGHTER_ALPHA: number = 0.45;

export const PALETTE: string[] = [
  '#1f2328', // 墨黑
  '#1a56db', // 蓝
  '#d1242f', // 红
  '#1a7f37', // 绿
  '#8250df', // 紫
  '#f59f00', // 琥珀黄（荧光笔常用）
];

export const DEFAULT_COLORS: string[] = [
  '#1f2328',
  '#1f2328',
  '#1f2328',
  '#f59f00',
  '#1f2328',
];

export const DEFAULT_SIZES: number[] = [
  1.0,
  1.0,
  1.0,
  1.0,
  1.0,
];

export function toolLabel(tool: number): string {
  if (tool === ToolKind.Pen) {
    return '压感笔';
  }
  if (tool === ToolKind.Ballpoint) {
    return '圆珠笔';
  }
  if (tool === ToolKind.Fountain) {
    return '钢笔';
  }
  if (tool === ToolKind.Highlighter) {
    return '荧光笔';
  }
  return '橡皮';
}

export function toolShortLabel(tool: number): string {
  if (tool === ToolKind.Pen) {
    return '压感';
  }
  if (tool === ToolKind.Ballpoint) {
    return '圆珠';
  }
  if (tool === ToolKind.Fountain) {
    return '钢笔';
  }
  if (tool === ToolKind.Highlighter) {
    return '荧光';
  }
  return '橡皮';
}

export function brushForTool(tool: number): Brush {
  if (tool === ToolKind.Ballpoint) {
    return Brush.Ballpoint;
  }
  if (tool === ToolKind.Fountain) {
    return Brush.Fountain;
  }
  if (tool === ToolKind.Highlighter) {
    return Brush.Highlighter;
  }
  return Brush.Pen;
}

// A committed stroke. `points` is a flat array: [x, y, pressure, tMs, ...].
export class InkStroke {
  id: string = '';
  brush: number = 0;
  size: number = 1;
  color: string = '#1f2328';
  points: number[] = [];
}

export class NotePage {
  id: string = '';
  // Original PDF page number (zero based). Blank pages can be mixed in freely.
  pdfIndex: number = -1;
  height: number = PAGE_HEIGHT;
  strokes: InkStroke[] = [];
}

export class Notebook {
  id: string = '';
  name: string = '';
  paper: Paper = Paper.Plain;
  pages: NotePage[] = [];
  currentPageId: string = '';
  updatedAt: number = 0;
}

export class NotebookLibrary {
  version: number = 1;
  notebooks: Notebook[] = [];
  currentNotebookId: string = '';
}
