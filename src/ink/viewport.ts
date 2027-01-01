import type { Rect } from './types'

export const MIN_ZOOM = 0.2
export const MAX_ZOOM = 8

export function clampZoom(scale: number) {
  return Math.max(MIN_ZOOM, Math.min(MAX_ZOOM, scale))
}

/** Page-local CSS pixels. Round outwards to cover fractional scroll positions. */
export function visibleRect(page: Rect, width: number, height: number, margin = 0): Rect | undefined {
  if (width <= 0 || height <= 0 || page.w <= 0 || page.h <= 0 ||
      page.x >= width || page.y >= height || page.x + page.w <= 0 || page.y + page.h <= 0) return
  const x = Math.max(0, Math.floor(-page.x - margin))
  const y = Math.max(0, Math.floor(-page.y - margin))
  const right = Math.min(page.w, Math.ceil(width - page.x + margin))
  const bottom = Math.min(page.h, Math.ceil(height - page.y + margin))
  return { x, y, w: right - x, h: bottom - y }
}

export function contains(outer: Rect, inner: Rect) {
  return outer.x <= inner.x && outer.y <= inner.y &&
    outer.x + outer.w >= inner.x + inner.w && outer.y + outer.h >= inner.y + inner.h
}

/** Each ink layer and detailed PDF raster uses at most about 19 MiB. */
export function rasterScale({ w, h }: Rect, density: number) {
  return Math.min(density, 4000 / Math.max(w, h), Math.sqrt(4_800_000 / (w * h)))
}

export function documentRect(rect: Rect, zoom: number): Rect {
  return { x: rect.x / zoom, y: rect.y / zoom, w: rect.w / zoom, h: rect.h / zoom }
}

/** Keep the centre fixed, falling back to the visible paper when displaced. */
export function zoomAnchor(start: number, size: number, paperStart: number, paperSize: number) {
  const center = start + size / 2
  const left = Math.max(start, paperStart)
  const right = Math.min(start + size, paperStart + paperSize)
  return left >= right || (center >= left && center <= right) ? center : (left + right) / 2
}

/** Chromium rounds scroll positions to physical pixels. Keep the remainder
 * between pinch/wheel events; a real scrollbar movement supersedes it. */
export class PaperScroll {
  private element?: HTMLElement
  private left = 0
  private top = 0
  private x = 0
  private y = 0

  read(view: HTMLElement) {
    const left = view.scrollLeft
    const top = view.scrollTop
    return view === this.element && left === this.left && top === this.top
      ? { x: this.x, y: this.y } : { x: left, y: top }
  }

  move(view: HTMLElement, x: number, y: number) {
    const bottom = Math.max(0, view.scrollHeight - view.clientHeight)
    this.element = view
    this.x = Math.max(0, Math.min(view.scrollWidth - view.clientWidth, x))
    this.y = Math.max(0, Math.min(bottom, y))
    view.scrollLeft = this.x
    view.scrollTop = this.y
    this.left = view.scrollLeft
    this.top = view.scrollTop
    return y - this.y
  }
}

interface Sheet {
  top: number
  height: number
}

/** Gaps are split at their midpoint. Even a large jump through a long book
 * only needs a binary search over the precomputed sheet origins. */
export function nearestPage(items: readonly Sheet[], y: number) {
  let low = 0
  let high = items.length - 1
  while (low < high) {
    const mid = (low + high + 1) >>> 1
    const previous = items[mid - 1]
    const boundary = (previous.top + previous.height + items[mid].top) / 2
    if (y < boundary) high = mid - 1
    else low = mid
  }
  return low
}

/** Zoom relative to the sheet under the gesture. The margins and gaps keep
 * their screen size, including when a neighbouring page owns the live pen. */
export function remapY(before: readonly Sheet[], after: readonly Sheet[], y: number) {
  const index = nearestPage(before, y)
  const sheet = before[index]
  const target = after[index]
  const local = y - sheet.top
  if (local <= 0) return target.top + local
  if (local >= sheet.height) return target.top + target.height + (local - sheet.height)
  return target.top + local * target.height / sheet.height
}

/** The active page may be much taller than the screen. Include enough
 * neighbours on either side to cover a full viewport, even for short pages. */
export function nearbyPages(items: readonly Sheet[], index: number, distance: number) {
  const current = items[index]
  let first = index
  let last = index
  const top = current.top - distance
  const bottom = current.top + current.height + distance
  while (first > 0 && items[first - 1].top + items[first - 1].height >= top) first--
  while (last + 1 < items.length && items[last + 1].top <= bottom) last++
  return { first, last }
}
