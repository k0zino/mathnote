// Handwriting canvas: two stacked ArkUI canvases.
// - committedCtx: white paper + all committed strokes (commands cached per stroke,
//   produced by the shared C++ core through libink.so).
// - liveCtx: the in-progress stroke (or the eraser ring). It is cleared and
//   redrawn on every input frame, so committed strokes are never recomputed while
//   writing.
// Stylus handling (pressure, coalesced historical points, tool classification,
// finger/stylus arbitration) lives in ink/Stylus.ets and handleXxx() below.

import { util } from '@kit.ArkTS';
import { InkStroke, ToolKind, brushForTool } from '../model/Types';
import { renderStrokeCommands } from '../ink/InkNative';
import { drawInkCommands, alphaForBrush } from '../ink/InkRenderer';
import {
  PageTransform,
  computePageTransform,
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
  @Prop @Watch('onPageKeyChanged') pageKey: string = '';
  @Prop @Watch('onStrokesChanged') strokes: InkStroke[] = [];
  @Prop @Watch('onRenderVersionChanged') renderVersion: number = 0;
  @Prop tool: number = ToolKind.Pen;
  @Prop color: string = '#1f2328';
  @Prop strokeSize: number = 1;
  @Prop stylusOnly: boolean = false;
  @Prop @Watch('onViewportChanged') paperGrid: boolean = false;
  @Prop @Watch('onViewportChanged') fitWidth: boolean = false;
  @Prop @Watch('onViewportChanged') scrollFraction: number = 0;

  onStrokeCommitted: (stroke: InkStroke) => void = (stroke: InkStroke) => {};
  onEraseStrokes: (ids: string[]) => void = (ids: string[]) => {};
  onInputHint: (hint: string) => void = (hint: string) => {};

  private committedCtx: CanvasRenderingContext2D =
    new CanvasRenderingContext2D(new RenderingContextSettings(true));
  private liveCtx: CanvasRenderingContext2D =
    new CanvasRenderingContext2D(new RenderingContextSettings(true));
  private committedReady: boolean = false;
  private liveReady: boolean = false;
  private commandCache: Map<string, number[]> = new Map();
  private redrawPending: boolean = false;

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

  onViewportChanged(): void {
    this.cancelActive(false);
    this.scheduleRedraw();
  }

  onPageKeyChanged(): void {
    // Committed stroke objects are immutable, but a page switch drops the cache so
    // memory stays bounded by the active page.
    this.commandCache.clear();
    this.cancelActive(false);
    this.scheduleRedraw();
  }

  onStrokesChanged(): void {
    this.scheduleRedraw();
  }

  onRenderVersionChanged(): void {
    this.scheduleRedraw();
  }

  // Coalesce the watcher notifications of one state update into a single repaint
  // on the next macrotask, after all @Prop values have been refreshed.
  private scheduleRedraw(): void {
    if (this.redrawPending) {
      return;
    }
    this.redrawPending = true;
    setTimeout(() => {
      this.redrawPending = false;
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
    return computePageTransform(w, h, this.fitWidth, this.scrollFraction);
  }

  private commandsFor(stroke: InkStroke): number[] {
    const cached = this.commandCache.get(stroke.id);
    if (cached !== undefined) {
      return cached;
    }
    const computed = renderStrokeCommands(stroke.points, stroke.brush, stroke.size);
    this.commandCache.set(stroke.id, computed);
    return computed;
  }

  private drawCommitted(): void {
    if (!this.committedReady) {
      return;
    }
    const ctx = this.committedCtx;
    const width = ctx.width;
    const height = ctx.height;
    if (width <= 0 || height <= 0) {
      return;
    }
    const transform = computePageTransform(width, height, this.fitWidth, this.scrollFraction);
    ctx.clearRect(0, 0, width, height);

    // Paper sheet.
    ctx.save();
    ctx.fillStyle = '#ffffff';
    ctx.fillRect(transform.offsetX, transform.offsetY, transform.pageW, transform.pageH);
    ctx.strokeStyle = '#d4dbe7';
    ctx.lineWidth = 1;
    ctx.strokeRect(transform.offsetX + 0.5, transform.offsetY + 0.5,
      transform.pageW - 1, transform.pageH - 1);
    ctx.restore();

    // Strokes, clipped to the page.
    ctx.save();
    ctx.beginPath();
    ctx.rect(transform.offsetX, transform.offsetY, transform.pageW, transform.pageH);
    ctx.clip();
    if (this.paperGrid) {
      const step = 20 * transform.scale;
      ctx.beginPath();
      ctx.strokeStyle = '#e2e8f3';
      ctx.lineWidth = 0.55 * transform.scale;
      for (let dx = step; dx < transform.pageW; dx += step) {
        ctx.moveTo(transform.offsetX + dx, 0);
        ctx.lineTo(transform.offsetX + dx, height);
      }
      for (let dy = step; dy < transform.pageH; dy += step) {
        ctx.moveTo(0, transform.offsetY + dy);
        ctx.lineTo(width, transform.offsetY + dy);
      }
      ctx.stroke();
    }
    for (let i = 0; i < this.strokes.length; i++) {
      const stroke = this.strokes[i];
      if (this.erasedIds.indexOf(stroke.id) >= 0) {
        continue;
      }
      drawInkCommands(ctx, this.commandsFor(stroke), stroke.color, transform, alphaForBrush(stroke.brush));
    }
    ctx.restore();
  }

  private drawLiveStroke(): void {
    if (!this.liveReady) {
      return;
    }
    const ctx = this.liveCtx;
    const transform = computePageTransform(ctx.width, ctx.height, this.fitWidth, this.scrollFraction);
    ctx.clearRect(0, 0, ctx.width, ctx.height);
    if (this.livePoints.length < 4) {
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
    const transform = computePageTransform(ctx.width, ctx.height, this.fitWidth, this.scrollFraction);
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

  private handleTouch(event: TouchEvent): void {
    const kind = StylusTool.classify(event.sourceTool);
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
    if (!StylusTool.acceptsDrawing(kind, this.stylusOnly)) {
      return;
    }
    if (event.changedTouches.length === 0) {
      return;
    }
    const touch: TouchObject = event.changedTouches[0];
    this.activePointerId = touch.id;
    this.activeKind = kind;

    const useEraser = kind === InputKind.StylusEraser || this.tool === ToolKind.Eraser;
    const transform = this.currentTransform();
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
    for (let i = 0; i < this.strokes.length; i++) {
      const stroke = this.strokes[i];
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
    this.onStrokeCommitted(stroke);
  }

  private finishErase(): void {
    this.erasing = false;
    if (this.erasedIds.length === 0) {
      this.clearLive();
      return;
    }
    const ids = this.erasedIds.slice();
    // erasedIds is cleared by the scheduled redraw after the parent removes them.
    this.onEraseStrokes(ids);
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
    .backgroundColor($r('sys.color.background_primary'))
    .onAreaChange(() => {
      this.scheduleRedraw();
    })
    .onTouch((event: TouchEvent) => {
      this.handleTouch(event);
    })
  }
}
