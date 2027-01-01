import { common } from '@kit.AbilityKit';
import { fileIo as fs, picker } from '@kit.CoreFileKit';
import { taskpool, util } from '@kit.ArkTS';
import { image } from '@kit.ImageKit';
import { pdfService } from '@kit.PDFKit';
import { Notebook, NotePage, PAGE_WIDTH } from './Types';

// A worker owns each PDF Kit document, including the corresponding release.
// Only dimensions or one raster cross the thread boundary; the file stays local.
@Concurrent
function pageRatios(path: string): number[] {
  const pdf = new pdfService.PdfDocument();
  try {
    const status = pdf.loadDocument(path);
    if (status === pdfService.ParseResult.PARSE_ERROR_PASSWORD) {
      return [-1];
    }
    if (status !== pdfService.ParseResult.PARSE_SUCCESS) {
      return [];
    }
    const count = pdf.getPageCount();
    if (count > 2000) {
      return [-2];
    }
    const ratios: number[] = [];
    for (let index = 0; index < count; index++) {
      const page = pdf.getPage(index);
      try {
        const ratio = page.getHeight() / page.getWidth();
        if (!Number.isFinite(ratio) || ratio <= 0) {
          return [];
        }
        ratios.push(ratio);
      } finally {
        page.release();
      }
    }
    return ratios;
  } finally {
    pdf.releaseDocument();
  }
}

// PDF Kit's matrix describes the magnified full page. The bitmap passed to
// getAreaPixelMap only needs to hold the visible rectangle at (x, y).
export class PdfRegion {
  fullWidth: number;
  fullHeight: number;
  x: number;
  y: number;
  width: number;
  height: number;

  constructor(left: number, top: number, width: number, height: number,
    viewportW: number, viewportH: number, density: number) {
    // Bound a single detailed raster to about 19 MB even on a large display.
    const factor = Math.min(density, 4000 / Math.max(viewportW, viewportH),
      Math.sqrt(4800000 / (viewportW * viewportH)));
    this.fullWidth = Math.round(width * factor);
    this.fullHeight = Math.round(height * factor);
    this.x = Math.max(0, Math.floor(-left * factor) - 2);
    this.y = Math.max(0, Math.floor(-top * factor) - 2);
    this.width = Math.min(this.fullWidth, Math.ceil((viewportW - left) * factor) + 2) - this.x;
    this.height = Math.min(this.fullHeight, Math.ceil((viewportH - top) * factor) + 2) - this.y;
  }

  matches(other?: PdfRegion): boolean {
    return !!other && this.fullWidth === other.fullWidth && this.fullHeight === other.fullHeight &&
      this.x === other.x && this.y === other.y && this.width === other.width && this.height === other.height;
  }
}

@Concurrent
function renderPage(path: string, index: number, side: number, region: number[]): image.PixelMap {
  const pdf = new pdfService.PdfDocument();
  try {
    if (pdf.loadDocument(path) !== pdfService.ParseResult.PARSE_SUCCESS || index >= pdf.getPageCount()) {
      throw new Error('无法打开 PDF 原件');
    }
    const page = pdf.getPage(index);
    try {
      const area = new pdfService.PdfMatrix();
      area.rotate = 0;
      if (region.length === 6) {
        area.width = region[0];
        area.height = region[1];
        area.x = region[2];
        area.y = region[3];
        return page.getAreaPixelMap(area, region[4], region[5], false, true);
      }
      const scale = side / Math.max(page.getWidth(), page.getHeight());
      const width = Math.max(1, Math.round(page.getWidth() * scale));
      const height = Math.max(1, Math.round(page.getHeight() * scale));
      area.x = 0;
      area.y = 0;
      area.width = width;
      area.height = height;
      return page.getAreaPixelMap(area, width, height, false, true);
    } finally {
      page.release();
    }
  } finally {
    pdf.releaseDocument();
  }
}

async function pdfBitmap(folder: string, id: string, index: number, edge: number,
  region?: PdfRegion): Promise<image.PixelMap> {
  if (!/^[a-f0-9-]{36}$/i.test(id) || index < 0) {
    throw new Error('PDF 原件不可用');
  }
  try {
    const values: number[] = region ?
      [region.fullWidth, region.fullHeight, region.x, region.y, region.width, region.height] : [];
    return await taskpool.execute(renderPage, `${folder}/${id}.pdf`, index, edge, values) as image.PixelMap;
  } catch (_) {
    throw new Error('无法读取 PDF 页面');
  }
}

// An editor can straddle several pages. Each visible PDF has a separate
// original, preview and pending region so late worker results cannot cross pages.
export class PdfPageLayer {
  preview?: image.PixelMap;
  width: number = 0;
  height: number = 0;
  failed: boolean = false;
  region?: PdfRegion;
  detail?: image.PixelMap;
  private requested?: PdfRegion;
  private detailTimer: number = -1;
  private edge: number = 0;
  private loading: boolean = false;
  private disposed: boolean = false;
  private dir: string;
  private documentId: string;
  private index: number;
  private redraw: () => void;

  constructor(dir: string, id: string, index: number, redraw: () => void) {
    this.dir = dir;
    this.documentId = id;
    this.index = index;
    this.redraw = redraw;
  }

  prepare(edge: number, moving: boolean): void {
    if (this.loading || this.failed || edge <= this.edge || (moving && this.preview)) {
      return;
    }
    this.loading = true;
    this.edge = edge;
    pdfBitmap(this.dir, this.documentId, this.index, edge).then((bitmap: image.PixelMap) => {
      if (this.disposed) {
        bitmap.release();
        return;
      }
      const size = bitmap.getImageInfoSync().size;
      this.width = size.width;
      this.height = size.height;
      this.preview?.release();
      this.preview = bitmap;
      this.loading = false;
      this.redraw();
    }).catch(() => {
      if (!this.disposed) {
        this.failed = true;
        this.redraw();
      }
    });
  }

  refine(area: PdfRegion): void {
    if (Math.max(area.fullWidth, area.fullHeight) < 2560 * 1.1 || area.width < 1 || area.height < 1) {
      this.clearDetail();
      return;
    }
    if (area.matches(this.requested)) {
      return;
    }
    clearTimeout(this.detailTimer);
    this.requested = area;
    if (area.matches(this.region)) {
      return;
    }
    this.detailTimer = setTimeout(() => {
      if (this.requested !== area || this.disposed) {
        return;
      }
      pdfBitmap(this.dir, this.documentId, this.index, 2560, area).then((bitmap: image.PixelMap) => {
        if (this.requested !== area || this.disposed) {
          bitmap.release();
          return;
        }
        this.detail?.release();
        this.region = area;
        this.detail = bitmap;
        this.redraw();
      }).catch(() => {
        // Keep the preview when PDF Kit cannot refine a region.
      });
    }, 100);
  }

  pause(): void {
    clearTimeout(this.detailTimer);
    this.requested = this.region;
  }

  clearDetail(): void {
    this.region = undefined;
    this.pause();
    this.detail?.release();
    this.detail = undefined;
  }

  dispose(): void {
    this.disposed = true;
    this.clearDetail();
    this.preview?.release();
    this.preview = undefined;
  }
}

export class PdfImportError extends Error {}

export async function choosePdf(context: common.UIAbilityContext): Promise<string> {
  const options = new picker.DocumentSelectOptions();
  options.fileSuffixFilters = ['PDF 文档|.pdf'];
  options.maxSelectNumber = 1;
  const uris = await new picker.DocumentViewPicker(context).select(options);
  return uris.length ? uris[0] : '';
}

export async function importPdf(folder: string, uri: string): Promise<Notebook> {
  const notebook = new Notebook();
  notebook.id = util.generateRandomUUID(true);
  const path = `${folder}/${notebook.id}.pdf`;
  const maximum = 200 * 1024 * 1024;
  try {
    const file = await fs.open(uri, fs.OpenMode.READ_ONLY);
    try {
      notebook.name = file.name.replace(/\.pdf$/i, '').trim().slice(0, 80) || 'PDF 笔记';
      if ((await fs.stat(file.fd)).size > maximum) {
        throw new PdfImportError('请使用不超过 200 MB 的 PDF');
      }
      await fs.copyFile(file.fd, path);
    } finally {
      await fs.close(file);
    }
    if ((await fs.stat(path)).size > maximum) {
      throw new PdfImportError('请使用不超过 200 MB 的 PDF');
    }
    const ratios = await taskpool.execute(pageRatios, path) as number[];
    if (ratios[0] === -1) {
      throw new PdfImportError('这份 PDF 有密码保护，请先解锁后导入');
    }
    if (ratios[0] === -2) {
      throw new PdfImportError('请使用不超过 2000 页的 PDF');
    }
    if (!ratios.length) {
      throw new PdfImportError('无法读取这份 PDF，请检查文件是否完整');
    }
    notebook.pages = ratios.map((ratio: number, index: number) => {
      const page = new NotePage();
      page.id = util.generateRandomUUID(true);
      page.height = PAGE_WIDTH * Math.max(0.2, Math.min(5, ratio));
      page.pdfIndex = index;
      return page;
    });
    notebook.currentPageId = notebook.pages[0].id;
    notebook.updatedAt = Date.now();
    return notebook;
  } catch (err) {
    try {
      if (fs.accessSync(path)) {
        fs.unlinkSync(path);
      }
    } catch (_) {
      // Keep the original import failure for the user.
    }
    throw err as Error;
  }
}
