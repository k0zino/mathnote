// Coordinate transforms (viewport vp <-> 820x1160 document units) and eraser hit testing.

import { InkStroke, PAGE_WIDTH, PAGE_HEIGHT } from '../model/Types';

export class PageTransform {
  scale: number = 1;
  offsetX: number = 0;
  offsetY: number = 0;
  pageW: number = PAGE_WIDTH;
  pageH: number = PAGE_HEIGHT;
}

const CANVAS_PADDING: number = 4;

export function computePageTransform(width: number, height: number,
  fitWidth: boolean = false, position: number = 0): PageTransform {
  const transform = new PageTransform();
  const w = width > 0 ? width : PAGE_WIDTH;
  const h = height > 0 ? height : PAGE_HEIGHT;
  const availW = Math.max(1, w - CANVAS_PADDING * 2);
  const availH = Math.max(1, h - CANVAS_PADDING * 2);
  transform.scale = fitWidth ? availW / PAGE_WIDTH : Math.min(availW / PAGE_WIDTH, availH / PAGE_HEIGHT);
  transform.pageW = PAGE_WIDTH * transform.scale;
  transform.pageH = PAGE_HEIGHT * transform.scale;
  transform.offsetX = (w - transform.pageW) / 2;
  transform.offsetY = transform.pageH > availH ?
    CANVAS_PADDING - (transform.pageH - availH) * position : (h - transform.pageH) / 2;
  return transform;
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
  return Math.min(PAGE_HEIGHT, Math.max(0, y));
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
