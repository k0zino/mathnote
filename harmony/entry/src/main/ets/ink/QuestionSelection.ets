import { LengthMetricsUnit } from '@kit.ArkUI';
import { image } from '@kit.ImageKit';
import { PageTransform, pageXToView, pageYToView } from './InkGeometry';

// Keep a source link in the transcript without retaining the image or sending
// document identifiers or coordinates to a provider.
export class QuestionSource {
  pageId: string;
  label: string;
  x: number;
  y: number;

  constructor(pageId: string, label: string, x: number, y: number) {
    this.pageId = pageId;
    this.label = label;
    this.x = x;
    this.y = y;
  }
}

export class QuestionClip {
  source: QuestionSource;
  bitmap: image.PixelMap;

  constructor(source: QuestionSource, bitmap: image.PixelMap) {
    this.source = source;
    this.bitmap = bitmap;
  }

  get label(): string {
    return this.source.label;
  }
}

// A straight diagonal stroke defines opposite corners. Any loop, including
// an irregular one, is clipped to exactly the outline shown while drawing.
export function isBoxSelection(points: number[]): boolean {
  const end = points.length - 4;
  if (end < 4) {
    return false;
  }
  const dx = points[end] - points[0];
  const dy = points[end + 1] - points[1];
  const distance = Math.hypot(dx, dy);
  if (distance <= 12) {
    return false;
  }
  const tolerance = distance * Math.max(3, distance * 0.045);
  for (let i = 4; i < end; i += 4) {
    if (Math.abs((points[i] - points[0]) * dy - (points[i + 1] - points[1]) * dx) >= tolerance) {
      return false;
    }
  }
  return true;
}

export function traceSelection(ctx: CanvasRenderer, points: number[], transform: PageTransform): void {
  const end = points.length - 4;
  ctx.beginPath();
  if (end < 0) {
    return;
  }
  const x = pageXToView(transform, points[0]);
  const y = pageYToView(transform, points[1]);
  if (isBoxSelection(points)) {
    const x2 = pageXToView(transform, points[end]);
    const y2 = pageYToView(transform, points[end + 1]);
    ctx.rect(Math.min(x, x2), Math.min(y, y2), Math.abs(x2 - x), Math.abs(y2 - y));
  } else {
    ctx.moveTo(x, y);
    for (let i = 4; i <= end; i += 4) {
      ctx.lineTo(pageXToView(transform, points[i]), pageYToView(transform, points[i + 1]));
    }
    ctx.closePath();
  }
}

export function captureSelection(points: number[], pageWidth: number, pageHeight: number,
  pageId: string, label: string, pageScale: number,
  paint: (ctx: OffscreenCanvasRenderingContext2D, transform: PageTransform) => void): QuestionClip | undefined {
  let left = pageWidth;
  let top = pageHeight;
  let right = 0;
  let bottom = 0;
  for (let i = 0; i < points.length; i += 4) {
    left = Math.min(left, points[i]);
    top = Math.min(top, points[i + 1]);
    right = Math.max(right, points[i]);
    bottom = Math.max(bottom, points[i + 1]);
  }
  if (right - left < 6 || bottom - top < 6) {
    return undefined;
  }
  const scale = Math.min(12, Math.max(3, pageScale), 1760 / (Math.max(right - left, bottom - top) + 12));
  const width = Math.ceil((right - left + 12) * scale);
  const height = Math.ceil((bottom - top + 12) * scale);
  const transform = new PageTransform();
  transform.offsetX = (6 - left) * scale;
  transform.offsetY = (6 - top) * scale;
  transform.pageW = pageWidth * scale;
  transform.pageH = pageHeight * scale;
  transform.scale = scale;
  const ctx = new OffscreenCanvasRenderingContext2D(width, height, new RenderingContextSettings(true), LengthMetricsUnit.PX);
  ctx.fillStyle = '#ffffff';
  ctx.fillRect(0, 0, width, height);
  traceSelection(ctx, points, transform);
  ctx.clip('evenodd');
  paint(ctx, transform);
  const source = new QuestionSource(pageId, label, (left + right) / 2, (top + bottom) / 2);
  return new QuestionClip(source, ctx.getPixelMap(0, 0, width, height));
}
