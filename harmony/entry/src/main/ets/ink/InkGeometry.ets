// Coordinates use an 820-unit page width. PDF pages keep their individual aspect ratios.

import { InkStroke, PAGE_WIDTH, PAGE_HEIGHT } from '../model/Types';

export class PageTransform {
  scale: number = 1;
  offsetX: number = 0;
  offsetY: number = 0;
  pageW: number = PAGE_WIDTH;
  pageH: number = PAGE_HEIGHT;
}

function clamp(value: number, low: number, high: number): number {
  return Math.min(high, Math.max(low, value));
}

// Distances are in viewport vp, never document units. The first 120 vp of
// deliberate travel beyond an edge expose about 52 vp of the desk.
export const APPEND_DISTANCE: number = 52;
export const MAX_ZOOM: number = 8;

// Only the paper scales. A pivot can also sit partway through a fixed gap.
class PaperAnchor {
  paper: number;
  fixed: number;

  constructor(paper: number, fixed: number) {
    this.paper = paper;
    this.fixed = fixed;
  }

  offset(scale: number): number {
    return this.paper * scale + this.fixed;
  }
}

export class PaperViewport {
  transform: PageTransform = new PageTransform();
  moving: boolean = false;
  pull: number = 0;
  velocity: number = 0;
  pinching: boolean = false;
  private width: number = 0;
  private height: number = 0;
  private starts: number[] = [0, PAGE_HEIGHT];
  private reference: number = 0;
  private padding: number = 0;
  private preset: boolean = true;
  private fitWidth: boolean = false;
  private startX: number = 0;
  private startY: number = 0;
  private startSpan: number = 0;
  private startScale: number = 1;
  private startLeft: number = 0;
  private anchorY: PaperAnchor = new PaperAnchor(0, 0);
  private lastY: number = 0;
  private lastTime: number = 0;

  private widthScale(): number {
    return Math.max(1, this.width - 2 * this.padding) / PAGE_WIDTH;
  }

  private wholeScale(): number {
    return Math.min(this.widthScale(), Math.max(1, this.height - 2 * this.padding) / this.pageHeight(this.reference));
  }

  // The notebook moves as one object. Only page origins have a screen-space
  // gutter; all ink and PDF coordinates stay relative to the original page.
  setPages(heights: number[], index: number): void {
    this.starts = [0];
    for (let i = 0; i < heights.length; i++) {
      this.starts.push(this.starts[i] + heights[i]);
    }
    this.jump(index);
  }

  private pageHeight(index: number): number {
    return this.starts[index + 1] - this.starts[index];
  }

  private offset(index: number): number {
    return this.starts[index] * this.transform.scale + index * this.padding;
  }

  sheet(index: number): PageTransform {
    const page = new PageTransform();
    page.scale = this.transform.scale;
    page.offsetX = this.transform.offsetX;
    page.offsetY = this.transform.offsetY + this.offset(index);
    page.pageW = this.transform.pageW;
    page.pageH = this.pageHeight(index) * page.scale;
    return page;
  }

  nearest(y: number = this.height / 2): number {
    let low = 0;
    let high = this.starts.length - 2;
    while (low < high) {
      const mid = Math.floor((low + high + 1) / 2);
      if (this.transform.offsetY + this.offset(mid) - this.padding / 2 <= y) {
        low = mid;
      } else {
        high = mid - 1;
      }
    }
    return low;
  }

  hit(x: number, y: number): number {
    const index = this.nearest(y);
    const t = this.sheet(index);
    return x < t.offsetX || x > t.offsetX + t.pageW || y < t.offsetY || y > t.offsetY + t.pageH ? -1 : index;
  }

  // A sheet preloaded just beyond the gutter can still be completely offscreen.
  isVisible(index: number): boolean {
    const page = this.sheet(index);
    return page.offsetY < this.height - 0.5 && page.offsetY + page.pageH > 0.5;
  }

  private anchor(y: number): PaperAnchor {
    const index = this.nearest(y);
    const distance = y - this.transform.offsetY;
    const paper = clamp((distance - index * this.padding) / this.transform.scale,
      this.starts[index], this.starts[index + 1]);
    return new PaperAnchor(paper, distance - paper * this.transform.scale);
  }

  zoomPercent(): number {
    return Math.round(100 * this.transform.scale / this.widthScale());
  }

  private scaleTo(scale: number): void {
    this.transform.scale = scale;
    this.transform.pageW = PAGE_WIDTH * scale;
    this.transform.pageH = this.offset(this.starts.length - 1) - this.padding;
  }

  private boundedScale(scale: number): number {
    return clamp(scale, Math.min(this.wholeScale(), this.widthScale() * 0.35), this.widthScale() * MAX_ZOOM);
  }

  // Keep the centre fixed. When the sheet is off to one side, use its visible part.
  zoomBy(factor: number): void {
    if (this.width <= 0 || this.height <= 0) {
      return;
    }
    this.stop();
    const t = this.transform;
    const cx = t.offsetX <= this.width / 2 && t.offsetX + t.pageW >= this.width / 2 ?
      this.width / 2 : (Math.max(0, t.offsetX) + Math.min(this.width, t.offsetX + t.pageW)) / 2;
    const cy = t.offsetY <= this.height / 2 && t.offsetY + t.pageH >= this.height / 2 ?
      this.height / 2 : (Math.max(0, t.offsetY) + Math.min(this.height, t.offsetY + t.pageH)) / 2;
    const before = t.scale;
    const point = this.anchor(cy);
    this.scaleTo(this.boundedScale(before * factor));
    t.offsetX = this.boundedLeft(cx - (cx - t.offsetX) * t.scale / before);
    t.offsetY = clamp(cy - point.offset(t.scale), this.minY(), this.maxY());
    this.preset = false;
  }

  reveal(x: number, y: number, index: number): void {
    this.stop();
    const t = this.transform;
    const spaceX = this.width - t.pageW;
    const spaceY = this.height - t.pageH;
    t.offsetX = spaceX >= 2 * this.padding ? spaceX / 2 :
      clamp(this.width / 2 - x * t.scale, spaceX - this.padding, this.padding);
    t.offsetY = spaceY >= 2 * this.padding ? spaceY / 2 :
      clamp(this.height / 2 - y * t.scale - this.offset(index), this.minY(), this.maxY());
  }

  private boundedLeft(left: number): number {
    // Leave enough of the paper to grab even when the sheet fits on screen.
    const space = this.width - this.transform.pageW;
    const slack = 0.32 * Math.min(this.width, this.transform.pageW);
    return clamp(left, Math.min(0, space) - slack, Math.max(0, space) + slack);
  }

  private minY(): number {
    return Math.min(this.padding, this.height - this.transform.pageH - this.padding);
  }

  private maxY(): number {
    return Math.max(this.padding, this.height - this.transform.pageH - this.padding);
  }

  resize(width: number, height: number, padding: number, fitWidth: boolean): void {
    if (width <= 0 || height <= 0 || (this.width === width && this.height === height &&
      this.padding === padding && this.fitWidth === fitWidth)) {
      return;
    }
    this.stop();
    const t = this.transform;
    const oldScale = t.scale;
    const centerX = (this.width / 2 - t.offsetX) / oldScale;
    const top = this.anchor(this.padding);
    const zoom = oldScale / this.widthScale();
    const reset = !this.width || this.fitWidth !== fitWidth;
    this.width = width;
    this.height = height;
    this.padding = padding;
    this.fitWidth = fitWidth;
    if (reset) {
      this.reset(fitWidth, this.reference);
      return;
    }
    this.scaleTo(this.preset && !fitWidth ? this.wholeScale() : this.boundedScale(this.widthScale() * zoom));
    t.offsetX = this.boundedLeft(width / 2 - centerX * t.scale);
    t.offsetY = this.preset && t.pageH <= height - 2 * padding ?
      (height - t.pageH) / 2 : clamp(padding - top.offset(t.scale), this.minY(), this.maxY());
  }

  reset(fitWidth: boolean, index: number): void {
    this.stop();
    this.reference = index;
    this.fitWidth = fitWidth;
    this.preset = true;
    this.scaleTo(fitWidth ? this.widthScale() : this.wholeScale());
    this.transform.offsetX = (this.width - this.transform.pageW) / 2;
    this.jump(index);
  }

  jump(index: number): void {
    this.stop();
    this.reference = index;
    if (this.preset && !this.fitWidth) {
      this.scaleTo(this.wholeScale());
      this.transform.offsetX = (this.width - this.transform.pageW) / 2;
    } else {
      this.scaleTo(this.transform.scale);
    }
    const space = this.height - this.transform.pageH;
    const start = Math.max(this.padding, (this.height - this.pageHeight(index) * this.transform.scale) / 2);
    this.transform.offsetY = space >= 2 * this.padding ? space / 2 :
      clamp(start - this.offset(index), this.minY(), this.maxY());
  }

  begin(x: number, y: number, span: number, time: number): void {
    this.stop();
    this.moving = true;
    this.startX = x;
    this.startY = y;
    this.startSpan = span;
    this.startScale = this.transform.scale;
    this.startLeft = this.transform.offsetX;
    this.anchorY = this.anchor(y);
    this.lastY = y;
    this.lastTime = time;
  }

  move(x: number, y: number, span: number, time: number): void {
    if (!this.moving) {
      return;
    }
    const t = this.transform;
    if (this.startSpan > 0 && span > 0) {
      if (Math.abs(span - this.startSpan) > 5) {
        this.pinching = true;
      }
      if (this.pinching) {
        this.scaleTo(this.boundedScale(this.startScale * span / this.startSpan));
      }
      t.offsetX = this.boundedLeft(x - (this.startX - this.startLeft) * t.scale / this.startScale);
      this.preset = false;
    }
    // The document point between the fingers follows their moving midpoint.
    const targetY = y - this.anchorY.offset(t.scale);
    const limited = clamp(targetY, this.minY(), this.maxY());
    const excess = targetY - limited;
    const vertical = Math.abs(y - this.startY) > Math.abs(x - this.startX);
    this.pull = this.pinching || !vertical ? 0 : 100 * excess / (110 + Math.abs(excess));
    t.offsetY = limited + this.pull;
    const dt = time - this.lastTime;
    if (dt > 0) {
      this.velocity = dt > 100 ? 0 : 0.65 * this.velocity + 0.35 * (y - this.lastY) / dt;
      this.lastY = y;
      this.lastTime = time;
    }
  }

  // Only a deliberate release beyond the bottom of the entire notebook appends.
  appendReady(): boolean {
    return this.moving && !this.pinching && this.pull <= -APPEND_DISTANCE;
  }

  settle(time: number): number {
    const top = this.transform.offsetY;
    const coast = this.pinching || this.pull !== 0 || time - this.lastTime > 90 ?
      0 : clamp(this.velocity, -6.5, 6.5) * 220;
    this.stop();
    return clamp(this.transform.offsetY + coast, this.minY(), this.maxY()) - top;
  }

  stop(): void {
    this.transform.offsetY -= this.pull;
    this.moving = false;
    this.pinching = false;
    this.pull = 0;
    this.velocity = 0;
  }
}

export function pageXToView(transform: PageTransform, x: number): number {
  return transform.offsetX + x * transform.scale;
}

export function pageYToView(transform: PageTransform, y: number): number {
  return transform.offsetY + y * transform.scale;
}

export function viewXToPage(transform: PageTransform, vx: number): number {
  const x = (vx - transform.offsetX) / transform.scale;
  return Math.min(PAGE_WIDTH, Math.max(0, x));
}

export function viewYToPage(transform: PageTransform, vy: number): number {
  const y = (vy - transform.offsetY) / transform.scale;
  return Math.min(transform.pageH / transform.scale, Math.max(0, y));
}

// Eraser radius in document units.
export function eraserRadiusForSize(size: number): number {
  const safe = size > 0 ? size : 1;
  return 10 + safe * 7;
}

function distanceToSegmentSquared(px: number, py: number, ax: number, ay: number,
  bx: number, by: number): number {
  const dx = bx - ax;
  const dy = by - ay;
  const lengthSquared = dx * dx + dy * dy;
  let t = 0;
  if (lengthSquared > 0) {
    t = ((px - ax) * dx + (py - ay) * dy) / lengthSquared;
    t = Math.min(1, Math.max(0, t));
  }
  const cx = ax + t * dx;
  const cy = ay + t * dy;
  const ex = px - cx;
  const ey = py - cy;
  return ex * ex + ey * ey;
}

// True when the circle (x, y, radius) touches any segment of the stroke polyline.
export function strokeHitsPoint(stroke: InkStroke, x: number, y: number, radius: number): boolean {
  const pts = stroke.points;
  const count = Math.floor(pts.length / 4);
  if (count <= 0) {
    return false;
  }
  const r = radius + 2;
  const r2 = r * r;
  if (count === 1) {
    const dx = pts[0] - x;
    const dy = pts[1] - y;
    return dx * dx + dy * dy <= r2;
  }
  for (let i = 0; i < count - 1; i++) {
    const base = i * 4;
    const next = base + 4;
    if (distanceToSegmentSquared(x, y, pts[base], pts[base + 1], pts[next], pts[next + 1]) <= r2) {
      return true;
    }
  }
  return false;
}
