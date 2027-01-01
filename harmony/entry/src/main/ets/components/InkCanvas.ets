// Handwriting canvas: two stacked ArkUI canvases.
// - committedCtx: paper + all committed strokes (commands cached per stroke,
//   produced by the shared C++ core through libink.so).
// - liveCtx: the in-progress stroke (or the eraser ring). It is cleared and
//   redrawn on every input frame, so committed strokes are never recomputed while
//   writing.
// Stylus handling (pressure, coalesced historical points, tool classification,
// finger/stylus arbitration) lives in ink/Stylus.ets and handleXxx() below.

import { util } from '@kit.ArkTS';
import { AnimatorResult } from '@kit.ArkUI';
import { InkStroke, NotePage, Paper, PAGE_WIDTH, ToolKind, brushForTool } from '../model/Types';
import { PdfPageLayer, PdfRegion } from '../model/PdfPaper';
import { QuestionClip, QuestionSource, captureSelection, traceSelection } from '../ink/QuestionSelection';
import { renderStrokeCommands } from '../ink/InkNative';
import { drawInkCommands, alphaForBrush } from '../ink/InkRenderer';
import {
  PageTransform,
  PaperViewport,
  viewXToPage,
  viewYToPage,
  eraserRadiusForSize,
  strokeHitsPoint
} from '../ink/InkGeometry';
import {
  InputKind,
  StylusTool,
  FINGER_PRESSURE,
  pressureForCurrentTouch,
  pressureForHistoricalPoint,
  nanosToMillis
} from '../ink/Stylus';

@Component
export struct InkCanvas {
  @Prop documentId: string = '';
  // Read through the controller instead of deep-copying every page and pen
  // sample into an @Prop for each edit. Thumbnails provide a single sheet.
  readPages: () => NotePage[] = () => [];
  @Prop @Watch('queueSync') renderVersion: number = 0;
  @Prop @Watch('queueSync') jumpRequest: number = 0;
  @Prop tool: number = ToolKind.Pen;
  @Prop color: string = '#1f2328';
  @Prop strokeSize: number = 1;
  @Prop @Watch('cancelInput') stylusOnly: boolean = false;
  @Prop @Watch('cancelInput') selecting: boolean = false;
  onSelection: (clip?: QuestionClip) => void = () => {};
  @Prop @Watch('scheduleRedraw') paper: Paper = Paper.Plain;
  @Prop fitWidth: boolean = false;
  @Prop @Watch('resetView') fitRequest: number = 0;
  @Prop @Watch('adjustZoom') zoomSteps: number = 0;
  @Prop revealSource: QuestionSource = new QuestionSource('', '', 0, 0);
  @Prop @Watch('queueReveal') revealRequest: number = 0;
  private pendingReveal: boolean = false;
  onZoom: (percent: number) => void = () => {};
  @Prop interactive: boolean = false;
  @Prop pageIndex: number = 0;
  onRead: (index: number, settled: boolean) => void = () => {};
  onAppend: () => void = () => {};
  onStrokeCommitted: (page: string, stroke: InkStroke) => void = () => {};
  onEraseStrokes: (page: string, ids: string[]) => void = () => {};
  onInputHint: (hint: string) => void = (hint: string) => {};

  private committedCtx: CanvasRenderingContext2D =
    new CanvasRenderingContext2D(new RenderingContextSettings(true));
  private liveCtx: CanvasRenderingContext2D =
    new CanvasRenderingContext2D(new RenderingContextSettings(true));
  private committedReady: boolean = false;
  private liveReady: boolean = false;
  private commandCache: Map<number, Map<string, number[]>> = new Map();
  private redrawPending: boolean = false;
  private pdfs: Map<number, PdfPageLayer> = new Map();
  private sheets: NotePage[] = [];
  private editIndex: number = 0;
  private reportedPage: number = 0;
  private appliedJump: number = 0;
  private pendingSync: boolean = true;
  private visible: boolean = false;
  private disposed: boolean = false;
  private viewport: PaperViewport = new PaperViewport();
  private motion?: AnimatorResult;
  private returnTop?: number;
  private navigatingWith: number = 0;
  @State edgeHint: string = '';
  @State readyToAppend: boolean = false;
  @State magnification: number = 0;
  private appliedSteps: number = 0;
  private reportedZoom: number = 0;

  // Active gesture state.
  private activePointerId: number = -1;
  private activeKind: InputKind = InputKind.Other;
  private drawingStroke: boolean = false;
  private erasing: boolean = false;
  private liveBrush: number = 0;
  private liveSize: number = 1;
  private liveColor: string = '#1f2328';
  private livePoints: number[] = [];
  private liveLastPressure: number = FINGER_PRESSURE;
  private erasedIds: string[] = [];

  // ---- @Watch / redraw scheduling ----

  aboutToAppear(): void {
    this.disposed = false;
    this.appliedSteps = this.zoomSteps;
    this.visible = this.interactive;
    this.pendingSync = true;
  }

  aboutToDisappear(): void {
    this.disposed = true;
    this.visible = false;
    this.releasePages();
    this.stopMotion();
  }

  private releasePages(): void {
    this.pdfs.forEach((layer: PdfPageLayer) => { layer.dispose(); });
    this.pdfs.clear();
    this.commandCache.clear();
  }

  private syncSheets(): void {
    if (!this.pendingSync) {
      return;
    }
    this.pendingSync = false;
    const pages = this.readPages();
    if (pages.length === 0) {
      this.releasePages();
      this.sheets = [];
      return;
    }
    const index = Math.min(this.pageIndex, pages.length - 1);
    const changed = pages.length !== this.sheets.length ||
      pages.some((page: NotePage, i: number) => this.sheets[i].id !== page.id);
    if (changed || this.appliedJump !== this.jumpRequest) {
      this.stopMotion();
      this.cancelActive(false);
      this.editIndex = index;
      if (changed) {
        this.releasePages();
        this.viewport.setPages(pages.map((p: NotePage) => p.height), index);
      } else {
        this.viewport.jump(index);
      }
    } else if (!this.pendingReveal && this.reportedPage !== index && !this.viewport.isVisible(index)) {
      this.viewport.jump(index);
    }
    this.sheets = pages.slice();
    this.appliedJump = this.jumpRequest;
    this.reportedPage = index;
  }

  private preparePages(first: number, last: number): void {
    const margin: number = this.interactive ? 150 : 0;
    const start = this.viewport.nearest(-margin);
    const end = this.viewport.nearest(this.committedCtx.height + margin);
    this.pdfs.forEach((layer: PdfPageLayer, index: number) => {
      if (index < start || index > end) {
        layer.dispose();
        this.pdfs.delete(index);
      } else if (index < first || index > last) {
        layer.clearDetail();
      }
    });
    this.commandCache.forEach((cache: Map<string, number[]>, index: number) => {
      if (index < start || index > end) {
        this.commandCache.delete(index);
      }
    });
    const moving = this.viewport.moving || this.motion !== undefined;
    for (let i = start; i <= end; i++) {
      const page = this.sheets[i];
      if (page.pdfIndex < 0) {
        continue;
      }
      let pdf = this.pdfs.get(i);
      if (!pdf) {
        const dir = this.getUIContext().getHostContext()?.filesDir;
        if (!dir) {
          continue;
        }
        pdf = new PdfPageLayer(dir, this.documentId, page.pdfIndex, () => { this.scheduleRedraw(); });
        this.pdfs.set(i, pdf);
      }
      const side = this.getUIContext().vp2px(Math.max(PAGE_WIDTH, page.height) * this.viewport.transform.scale);
      const target = side < 720 ? 960 : side < 1350 ? 1600 : 2560;
      pdf.prepare(this.interactive ? target : 380, moving);
    }
  }

  cancelInput(): void {
    this.stopMotion();
    this.viewport.stop();
    this.navigatingWith = 0;
    this.magnification = 0;
    this.edgeHint = '';
    this.cancelActive(true);
  }

  resetView(): void {
    this.cancelInput();
    this.viewport.reset(this.fitWidth, this.pageIndex);
    this.scheduleRedraw();
  }

  adjustZoom(): void {
    const steps = this.zoomSteps - this.appliedSteps;
    this.appliedSteps = this.zoomSteps;
    if (steps === 0 || !this.interactive) {
      return;
    }
    this.cancelInput();
    this.viewport.zoomBy(Math.pow(1.25, steps));
    this.scheduleRedraw();
  }

  queueReveal(): void {
    this.cancelInput();
    this.pendingReveal = true;
    this.scheduleRedraw();
  }

  queueSync(): void {
    this.pendingSync = true;
    this.scheduleRedraw();
  }

  // Coalesce the watcher notifications of one state update into a single repaint
  // on the next macrotask, after all @Prop values have been refreshed.
  private scheduleRedraw(): void {
    if (this.redrawPending || !this.visible || this.disposed) {
      return;
    }
    this.redrawPending = true;
    setTimeout(() => {
      this.redrawPending = false;
      if (this.disposed) {
        return;
      }
      const idle = this.activePointerId < 0;
      if (idle) {
        this.erasedIds = [];
      }
      this.drawCommitted();
      if (idle) {
        this.clearLive();
      }
    }, 0);
  }

  // ---- Drawing ----

  private currentTransform(): PageTransform {
    const w = this.committedCtx.width > 0 ? this.committedCtx.width : this.liveCtx.width;
    const h = this.committedCtx.height > 0 ? this.committedCtx.height : this.liveCtx.height;
    this.viewport.resize(w, h, this.interactive ? 12 : 4, this.fitWidth);
    return this.viewport.sheet(this.editIndex);
  }

  private commandsFor(index: number, stroke: InkStroke): number[] {
    let cache = this.commandCache.get(index);
    if (!cache) {
      cache = new Map<string, number[]>();
      this.commandCache.set(index, cache);
    }
    const cached = cache.get(stroke.id);
    if (cached !== undefined) {
      return cached;
    }
    const computed = renderStrokeCommands(stroke.points, stroke.brush, stroke.size);
    cache.set(stroke.id, computed);
    return computed;
  }

  private drawCommitted(): void {
    if (!this.committedReady || !this.visible || this.disposed) {
      return;
    }
    const ctx = this.committedCtx;
    const width = ctx.width;
    const height = ctx.height;
    if (width <= 0 || height <= 0) {
      return;
    }
    this.syncSheets();
    if (this.sheets.length === 0) {
      ctx.clearRect(0, 0, width, height);
      return;
    }
    this.viewport.resize(width, height, this.interactive ? 12 : 4, this.fitWidth);
    if (this.pendingReveal) {
      const target = this.sheets.findIndex((p: NotePage) => p.id === this.revealSource.pageId);
      if (target >= 0) {
        this.pendingReveal = false;
        this.viewport.reveal(this.revealSource.x, this.revealSource.y, target);
        this.reportedPage = target;
      }
    }
    if (this.interactive && !this.viewport.moving && this.reportedZoom !== this.viewport.zoomPercent()) {
      this.reportedZoom = this.viewport.zoomPercent();
      this.onZoom(this.reportedZoom);
    }
    ctx.clearRect(0, 0, width, height);
    const first = this.viewport.nearest(0);
    const last = this.viewport.nearest(height);
    this.preparePages(first, last);
    for (let i = first; i <= last; i++) {
      this.drawSheet(ctx, i, this.viewport.sheet(i));
    }
  }

  private drawSheet(ctx: CanvasRenderingContext2D, index: number, transform: PageTransform): void {
    ctx.save();
    ctx.fillStyle = this.sheets[index].pdfIndex < 0 && this.paper === Paper.Cream ? '#fff6d7' : '#ffffff';
    if (this.interactive) {
      ctx.shadowColor = 'rgba(21, 31, 42, 0.13)';
      ctx.shadowBlur = 7;
      ctx.shadowOffsetY = 2;
    }
    ctx.fillRect(transform.offsetX, transform.offsetY, transform.pageW, transform.pageH);
    ctx.restore();
    ctx.save();
    ctx.strokeStyle = 'rgba(41, 48, 64, 0.12)';
    ctx.lineWidth = 0.5;
    ctx.strokeRect(transform.offsetX, transform.offsetY, transform.pageW, transform.pageH);
    ctx.restore();

    this.drawPage(ctx, transform, index, true);
  }

  // The source for the assistant is the page itself. Never include UI elements
  // or the lasso overlay, and never sample the on-screen, downscaled thumbnail.
  private drawPage(ctx: CanvasRenderer, transform: PageTransform, index: number, display: boolean = false): void {
    const page = this.sheets[index];
    ctx.save();
    ctx.beginPath();
    ctx.rect(transform.offsetX, transform.offsetY, transform.pageW, transform.pageH);
    ctx.clip();
    if (page.pdfIndex >= 0) {
      const pdf = this.pdfs.get(index);
      if (pdf && pdf.preview) {
        const fit = Math.min(transform.pageW / pdf.width, transform.pageH / pdf.height);
        const w = pdf.width * fit;
        const h = pdf.height * fit;
        const x = transform.offsetX + (transform.pageW - w) / 2;
        const y = transform.offsetY + (transform.pageH - h) / 2;
        if (display && this.interactive && !this.viewport.moving && !this.motion) {
          pdf.refine(new PdfRegion(x, y, w, h, this.committedCtx.width, this.committedCtx.height,
            this.getUIContext().vp2px(1)));
        }
        ctx.drawImage(pdf.preview, x, y, w, h);
        const region = pdf.region;
        if (pdf.detail && region) {
          const sx = w / region.fullWidth;
          const sy = h / region.fullHeight;
          ctx.drawImage(pdf.detail, x + region.x * sx, y + region.y * sy, region.width * sx, region.height * sy);
        }
      } else if (this.interactive) {
        ctx.fillStyle = '#5e6470';
        ctx.font = '15px AdwaitaSans, sans-serif';
        ctx.fillText(!pdf || pdf.failed ? 'PDF 原件不可用 · 仅显示批注' : '正在打开 PDF…',
          transform.offsetX + 20, transform.offsetY + 36);
      }
    } else if (this.paper !== Paper.Plain && transform.pageW >= 90) {
      if (this.paper === Paper.Cream) {
        ctx.fillStyle = '#fff6d7';
        ctx.fillRect(transform.offsetX, transform.offsetY, transform.pageW, transform.pageH);
      }
      const step = 20 * transform.scale;
      ctx.beginPath();
      ctx.strokeStyle = this.paper === Paper.Cream ? '#dfcfa5' : '#cedcec';
      ctx.lineWidth = Math.max(0.35, 0.55 * transform.scale);
      for (let dx = step; dx < transform.pageW; dx += step) {
        ctx.moveTo(transform.offsetX + dx, 0);
        ctx.lineTo(transform.offsetX + dx, transform.offsetY + transform.pageH);
      }
      for (let dy = step; dy < transform.pageH; dy += step) {
        ctx.moveTo(0, transform.offsetY + dy);
        ctx.lineTo(transform.offsetX + transform.pageW, transform.offsetY + dy);
      }
      ctx.stroke();
    }
    for (let i = 0; i < page.strokes.length; i++) {
      const stroke = page.strokes[i];
      if (index === this.editIndex && this.erasedIds.indexOf(stroke.id) >= 0) {
        continue;
      }
      drawInkCommands(ctx, this.commandsFor(index, stroke), stroke.color, transform, alphaForBrush(stroke.brush));
    }
    ctx.restore();
  }

  private drawLiveStroke(): void {
    if (!this.liveReady) {
      return;
    }
    const ctx = this.liveCtx;
    const transform = this.currentTransform();
    ctx.clearRect(0, 0, ctx.width, ctx.height);
    if (this.livePoints.length < 4) {
      return;
    }
    if (this.selecting) {
      ctx.save();
      traceSelection(ctx, this.livePoints, transform);
      ctx.fillStyle = 'rgba(58, 105, 217, 0.09)';
      ctx.fill('evenodd');
      ctx.lineWidth = 1.5;
      ctx.setLineDash([6, 4]);
      ctx.strokeStyle = '#3867d9';
      ctx.stroke();
      ctx.restore();
      return;
    }
    const commands = renderStrokeCommands(this.livePoints, this.liveBrush, this.liveSize);
    ctx.save();
    ctx.beginPath();
    ctx.rect(transform.offsetX, transform.offsetY, transform.pageW, transform.pageH);
    ctx.clip();
    drawInkCommands(ctx, commands, this.liveColor, transform, alphaForBrush(this.liveBrush));
    ctx.restore();
  }

  private drawEraserRing(pageX: number, pageY: number): void {
    if (!this.liveReady) {
      return;
    }
    const ctx = this.liveCtx;
    const transform = this.currentTransform();
    ctx.clearRect(0, 0, ctx.width, ctx.height);
    const cx = transform.offsetX + pageX * transform.scale;
    const cy = transform.offsetY + pageY * transform.scale;
    const radius = Math.max(2, eraserRadiusForSize(this.strokeSize) * transform.scale);
    ctx.save();
    ctx.beginPath();
    ctx.arc(cx, cy, radius, 0, Math.PI * 2);
    ctx.fillStyle = 'rgba(209, 36, 47, 0.12)';
    ctx.fill();
    ctx.strokeStyle = 'rgba(209, 36, 47, 0.75)';
    ctx.lineWidth = 1.5;
    ctx.stroke();
    ctx.restore();
  }

  private clearLive(): void {
    if (!this.liveReady) {
      return;
    }
    this.liveCtx.clearRect(0, 0, this.liveCtx.width, this.liveCtx.height);
  }

  // ---- Gesture handling ----

  private followReader(settled: boolean): void {
    const page = this.viewport.nearest();
    if (page !== this.reportedPage || settled) {
      this.reportedPage = page;
      this.onRead(page, settled);
    }
    this.edgeHint = settled || this.sheets.length < 2 ? '' : `${page + 1} / ${this.sheets.length}`;
  }

  private stopMotion(): void {
    if (this.motion) {
      const animation = this.motion;
      this.motion = undefined;
      animation.cancel();
      if (this.returnTop !== undefined) {
        this.viewport.transform.offsetY = this.returnTop;
      }
      this.returnTop = undefined;
      this.edgeHint = '';
    }
  }

  private animateTop(start: number, end: number, duration: number, spring: boolean = true): void {
    this.stopMotion();
    if (Math.abs(start - end) < 0.5) {
      this.viewport.transform.offsetY = end;
      this.followReader(true);
      this.scheduleRedraw();
      return;
    }
    this.viewport.transform.offsetY = start;
    this.returnTop = spring ? end : undefined;
    const animation = this.getUIContext().createAnimator({
      duration: duration, delay: 0, easing: 'ease-out', fill: 'forwards',
      direction: 'normal', iterations: 1, begin: 0, end: 1
    });
    this.motion = animation;
    animation.onFrame = (progress: number) => {
      if (this.motion === animation) {
        this.viewport.transform.offsetY = start + (end - start) * progress;
        this.followReader(false);
        this.drawCommitted();
      }
    };
    animation.onFinish = () => {
      if (this.motion === animation) {
        this.motion = undefined;
        this.returnTop = undefined;
        this.viewport.transform.offsetY = end;
        this.followReader(true);
        this.drawCommitted();
      }
    };
    animation.play();
  }

  private navigate(event: TouchEvent): void {
    const touches = event.touches;
    const count = Math.min(2, touches.length);
    if (count < 1) {
      return;
    }
    const a = touches[0];
    const b = touches[count - 1];
    const cx = (a.x + b.x) / 2;
    const cy = (a.y + b.y) / 2;
    const span = count === 2 ? Math.max(1, Math.hypot(a.x - b.x, a.y - b.y)) : 0;
    const time = nanosToMillis(event.timestamp);
    if (count !== this.navigatingWith || event.type === TouchType.Down) {
      this.cancelActive(true);
      this.pdfs.forEach((pdf: PdfPageLayer) => { pdf.pause(); });
      this.navigatingWith = count;
      this.viewport.begin(cx, cy, span, time);
    } else {
      this.viewport.move(cx, cy, span, time);
    }
    this.magnification = this.viewport.pinching ? this.viewport.zoomPercent() : 0;
    const pull = this.viewport.pull;
    this.followReader(false);
    this.readyToAppend = this.viewport.appendReady();
    if (pull < -17) {
      this.edgeHint = this.readyToAppend ? '松手新建一页' : '继续上拉，新建一页';
    }
    this.scheduleRedraw();
  }

  private endNavigation(event: TouchEvent): void {
    this.edgeHint = '';
    this.magnification = 0;
    this.navigatingWith = 0;
    this.readyToAppend = false;
    if (event.type === TouchType.Up && this.viewport.appendReady()) {
      this.viewport.stop();
      this.onAppend();
    } else {
      const start = this.viewport.transform.offsetY;
      const spring = this.viewport.pull !== 0;
      const distance = this.viewport.settle(event.type === TouchType.Up ?
        nanosToMillis(event.timestamp) : Number.MAX_VALUE);
      this.animateTop(start, start + distance, spring ? 180 : 340, spring);
    }
  }

  private handleTouch(event: TouchEvent): void {
    if (!this.interactive || this.sheets.length === 0) {
      return;
    }
    const kind = StylusTool.classify(event.sourceTool);
    if (event.type === TouchType.Down) {
      this.stopMotion();
      if (StylusTool.isStylus(kind) && this.navigatingWith > 0) {
        this.cancelInput();
      }
    }
    if (!StylusTool.isStylus(this.activeKind) && !StylusTool.isStylus(kind)) {
      if (this.navigatingWith > 0 && (event.type === TouchType.Up || event.type === TouchType.Cancel)) {
        this.endNavigation(event);
        return;
      }
      if (event.type === TouchType.Down && ((this.stylusOnly && !this.selecting) || event.touches.length >= 2)) {
        this.navigate(event);
        return;
      }
      if (event.type === TouchType.Move && (this.navigatingWith > 0 || event.touches.length >= 2)) {
        this.navigate(event);
        return;
      }
    }
    if (event.type === TouchType.Down) {
      this.handleDown(event, kind);
    } else if (event.type === TouchType.Move) {
      this.handleMove(event);
    } else if (event.type === TouchType.Up) {
      this.handleUp(event);
    } else if (event.type === TouchType.Cancel) {
      this.handleCancel(event);
    }
  }

  private handleDown(event: TouchEvent, kind: InputKind): void {
    // One active pointer at a time. A finger / palm stroke in progress is preempted
    // by a stylus Down (the system also sends Cancel to the finger, which may arrive
    // after this event). Stylus gestures are never preempted by fingers.
    if (this.activePointerId >= 0) {
      const activeIsStylus = this.activeKind === InputKind.Stylus || this.activeKind === InputKind.StylusEraser;
      const incomingIsStylus = kind === InputKind.Stylus || kind === InputKind.StylusEraser;
      if (activeIsStylus || !incomingIsStylus) {
        return;
      }
      this.cancelActive(true);
    }
    if (!StylusTool.acceptsDrawing(kind, this.stylusOnly && !this.selecting)) {
      return;
    }
    if (event.changedTouches.length === 0) {
      return;
    }
    const touch: TouchObject = event.changedTouches[0];
    const index = this.viewport.hit(touch.x, touch.y);
    if (index < 0) {
      return;
    }
    // Pin the entire gesture to the sheet under the original pen contact.
    this.editIndex = index;
    const transform = this.currentTransform();
    this.activePointerId = touch.id;
    this.activeKind = kind;

    const useEraser = !this.selecting && (kind === InputKind.StylusEraser || this.tool === ToolKind.Eraser);
    const x = viewXToPage(transform, touch.x);
    const y = viewYToPage(transform, touch.y);

    if (useEraser) {
      this.erasing = true;
      this.drawingStroke = false;
      this.erasedIds = [];
      this.onInputHint('橡皮擦');
      this.eraseAt(x, y);
      this.drawEraserRing(x, y);
    } else {
      this.erasing = false;
      this.drawingStroke = true;
      this.livePoints = [];
      this.liveBrush = brushForTool(this.tool);
      this.liveSize = this.strokeSize;
      this.liveColor = this.color;
      this.liveLastPressure = FINGER_PRESSURE;
      const pressure = kind === InputKind.Stylus ? pressureForCurrentTouch(event) : FINGER_PRESSURE;
      this.appendPoint(x, y, pressure, nanosToMillis(event.timestamp));
      this.onInputHint(StylusTool.hint(kind));
      this.drawLiveStroke();
    }
  }

  private handleMove(event: TouchEvent): void {
    if (this.activePointerId < 0) {
      return;
    }
    const transform = this.currentTransform();

    if (this.drawingStroke) {
      const isStylus = this.activeKind === InputKind.Stylus;
      // Coalesced points of the current frame (HistoricalPoint, API 10+). Each row's
      // `force` is raw [0, 65535). Filtered to the active pointer so palm / finger
      // samples never leak into a stylus stroke.
      const history: HistoricalPoint[] = event.getHistoricalPoints();
      for (let i = 0; i < history.length; i++) {
        const point: HistoricalPoint = history[i];
        if (point.touchObject.id !== this.activePointerId) {
          continue;
        }
        const hx = viewXToPage(transform, point.touchObject.x);
        const hy = viewYToPage(transform, point.touchObject.y);
        let hp = FINGER_PRESSURE;
        if (isStylus) {
          // A zero force means the device did not report pressure for this coalesced
          // sample; keep the previous stylus pressure instead of jumping to 0.5.
          hp = point.force > 0 ? pressureForHistoricalPoint(point) : this.liveLastPressure;
        }
        this.appendPoint(hx, hy, hp, nanosToMillis(point.timestamp));
      }

      let consumed = false;
      for (let i = 0; i < event.changedTouches.length; i++) {
        const touch: TouchObject = event.changedTouches[i];
        if (touch.id !== this.activePointerId) {
          continue;
        }
        const x = viewXToPage(transform, touch.x);
        const y = viewYToPage(transform, touch.y);
        const pressure = isStylus ? pressureForCurrentTouch(event) : FINGER_PRESSURE;
        this.appendPoint(x, y, pressure, nanosToMillis(event.timestamp));
        consumed = true;
      }
      if (consumed) {
        this.drawLiveStroke();
      }
    } else if (this.erasing) {
      let hasPoint = false;
      let lastX = 0;
      let lastY = 0;
      const history: HistoricalPoint[] = event.getHistoricalPoints();
      for (let i = 0; i < history.length; i++) {
        const point: HistoricalPoint = history[i];
        if (point.touchObject.id !== this.activePointerId) {
          continue;
        }
        lastX = viewXToPage(transform, point.touchObject.x);
        lastY = viewYToPage(transform, point.touchObject.y);
        hasPoint = true;
        this.eraseAt(lastX, lastY);
      }
      for (let i = 0; i < event.changedTouches.length; i++) {
        const touch: TouchObject = event.changedTouches[i];
        if (touch.id !== this.activePointerId) {
          continue;
        }
        lastX = viewXToPage(transform, touch.x);
        lastY = viewYToPage(transform, touch.y);
        hasPoint = true;
        this.eraseAt(lastX, lastY);
      }
      if (hasPoint) {
        this.drawEraserRing(lastX, lastY);
      }
    }
  }

  private handleUp(event: TouchEvent): void {
    if (this.activePointerId < 0) {
      return;
    }
    const transform = this.currentTransform();
    let found = false;

    if (this.drawingStroke) {
      const isStylus = this.activeKind === InputKind.Stylus;
      for (let i = 0; i < event.changedTouches.length; i++) {
        const touch: TouchObject = event.changedTouches[i];
        if (touch.id !== this.activePointerId) {
          continue;
        }
        found = true;
        const x = viewXToPage(transform, touch.x);
        const y = viewYToPage(transform, touch.y);
        const pressure = isStylus ? pressureForCurrentTouch(event) : FINGER_PRESSURE;
        this.appendPoint(x, y, pressure, nanosToMillis(event.timestamp));
      }
    } else if (this.erasing) {
      let hasPoint = false;
      let lastX = 0;
      let lastY = 0;
      for (let i = 0; i < event.changedTouches.length; i++) {
        const touch: TouchObject = event.changedTouches[i];
        if (touch.id !== this.activePointerId) {
          continue;
        }
        found = true;
        lastX = viewXToPage(transform, touch.x);
        lastY = viewYToPage(transform, touch.y);
        hasPoint = true;
        this.eraseAt(lastX, lastY);
      }
      if (hasPoint) {
        this.drawEraserRing(lastX, lastY);
      }
    }

    // If the lifted touch is not ours, keep the gesture alive (multi-touch).
    if (!found) {
      let stillDown = false;
      for (let i = 0; i < event.touches.length; i++) {
        if (event.touches[i].id === this.activePointerId) {
          stillDown = true;
          break;
        }
      }
      if (stillDown) {
        return;
      }
    }

    if (this.drawingStroke) {
      this.finishStroke();
    } else if (this.erasing) {
      this.finishErase();
    }
    this.resetActive();
  }

  private handleCancel(event: TouchEvent): void {
    if (this.activePointerId < 0) {
      return;
    }
    // Cancel is also delivered when a finger gesture is interrupted by a stylus
    // (see TouchType.Cancel docs). If the event does not concern our active pointer,
    // keep drawing.
    let listed = false;
    for (let i = 0; i < event.changedTouches.length; i++) {
      if (event.changedTouches[i].id === this.activePointerId) {
        listed = true;
        break;
      }
    }
    let stillDown = false;
    for (let i = 0; i < event.touches.length; i++) {
      if (event.touches[i].id === this.activePointerId) {
        stillDown = true;
        break;
      }
    }
    if (!listed && stillDown) {
      return;
    }
    this.cancelActive(true);
  }

  private appendPoint(x: number, y: number, pressure: number, timeMs: number): void {
    const n = this.livePoints.length;
    if (n >= 4) {
      const lastX = this.livePoints[n - 4];
      const lastY = this.livePoints[n - 3];
      if (Math.abs(lastX - x) < 0.001 && Math.abs(lastY - y) < 0.001) {
        return;
      }
    }
    this.livePoints.push(x);
    this.livePoints.push(y);
    this.livePoints.push(pressure);
    this.livePoints.push(timeMs);
    this.liveLastPressure = pressure;
  }

  private eraseAt(x: number, y: number): void {
    const radius = eraserRadiusForSize(this.strokeSize);
    let changed = false;
    const strokes = this.sheets[this.editIndex].strokes;
    for (let i = 0; i < strokes.length; i++) {
      const stroke = strokes[i];
      if (this.erasedIds.indexOf(stroke.id) >= 0) {
        continue;
      }
      if (strokeHitsPoint(stroke, x, y, radius)) {
        this.erasedIds.push(stroke.id);
        changed = true;
      }
    }
    if (changed) {
      this.drawCommitted();
    }
  }

  private finishStroke(): void {
    this.drawingStroke = false;
    const points = this.livePoints;
    this.livePoints = [];
    if (this.selecting) {
      this.clearLive();
      let clip: QuestionClip | undefined = undefined;
      try {
        const page = this.sheets[this.editIndex];
        if (page.pdfIndex < 0 || this.pdfs.get(this.editIndex)?.preview) {
          const label = page.pdfIndex >= 0 ? `PDF 第 ${page.pdfIndex + 1} 页` : `笔记第 ${this.editIndex + 1} 页`;
          const scale = this.getUIContext().vp2px(this.viewport.transform.scale);
          clip = captureSelection(points, PAGE_WIDTH, page.height, page.id, label, scale,
            (ctx: OffscreenCanvasRenderingContext2D, transform: PageTransform) => {
              this.drawPage(ctx, transform, this.editIndex);
            });
        }
      } catch (_) {
        // Reject an unavailable region instead of sending a blank attachment.
      }
      if (clip) {
        this.reportedPage = this.editIndex;
        this.onRead(this.editIndex, true);
      }
      this.onSelection(clip);
      return;
    }
    if (points.length < 4) {
      this.clearLive();
      return;
    }
    const stroke = new InkStroke();
    stroke.id = util.generateRandomUUID(true);
    stroke.brush = this.liveBrush;
    stroke.size = this.liveSize;
    stroke.color = this.liveColor;
    stroke.points = points;
    // The live canvas keeps showing the stroke until the parent bumps
    // renderVersion, which schedules a committed repaint and then clears live.
    this.onStrokeCommitted(this.sheets[this.editIndex].id, stroke);
  }

  private finishErase(): void {
    this.erasing = false;
    if (this.erasedIds.length === 0) {
      this.clearLive();
      return;
    }
    const ids = this.erasedIds.slice();
    // erasedIds is cleared by the scheduled redraw after the parent removes them.
    this.onEraseStrokes(this.sheets[this.editIndex].id, ids);
  }

  private resetActive(): void {
    this.activePointerId = -1;
    this.activeKind = InputKind.Other;
  }

  private cancelActive(redraw: boolean): void {
    this.drawingStroke = false;
    this.erasing = false;
    this.livePoints = [];
    this.erasedIds = [];
    this.resetActive();
    if (redraw) {
      this.drawCommitted();
    }
    this.clearLive();
  }

  build() {
    Stack() {
      Canvas(this.committedCtx)
        .width('100%')
        .height('100%')
        .onReady(() => {
          this.committedReady = true;
          this.drawCommitted();
        })
      Canvas(this.liveCtx)
        .width('100%')
        .height('100%')
        .onReady(() => {
          this.liveReady = true;
        })
    }
    .width('100%')
    .height('100%')
    .onAreaChange(() => {
      this.stopMotion();
      this.scheduleRedraw();
    })
    .onVisibleAreaChange([0], (visible: boolean) => {
      if (!this.interactive && this.visible !== visible) {
        this.visible = visible;
        if (visible) {
          this.queueSync();
        } else {
          this.releasePages();
        }
      }
    })
    .onTouch((event: TouchEvent) => {
      this.handleTouch(event);
    })
    .overlay(this.feedback(), { align: this.magnification > 0 ? Alignment.Top : Alignment.Bottom })
  }

  @Builder
  feedback() {
    if (this.edgeHint || this.magnification > 0) {
      Text(this.magnification > 0 ? `${this.magnification}%` : this.edgeHint)
        .fontSize(14).fontWeight(FontWeight.Medium)
        .fontColor(this.readyToAppend ? $r('sys.color.font_emphasize') : $r('sys.color.font_secondary'))
        .padding({ left: 16, right: 16, top: 8, bottom: 8 })
        .backgroundColor($r('sys.color.comp_background_list_card'))
        .borderRadius(22).margin(10).hitTestBehavior(HitTestMode.None)
    }
  }
}
