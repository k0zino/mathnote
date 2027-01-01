import { isWritingTool } from './types'
import type { Point, Rect, Selection, Stroke, StrokeTool, Tool } from './types'
import { drawStroke, drawStrokesRegion, pressureToWidth, stampSegment, strokeHit, styleFor } from './render'
import { clampZoom, contains, documentRect, rasterScale, visibleRect } from './viewport'
import { cloneToolStyles, type ToolStyle } from './brushes'

export type { ToolStyle } from './brushes'

export interface Stats {
  fps: number
  eps: number
  latAvg: number
  latP95: number
  points: number
  pressure: number
}

export interface InkElements {
  page: HTMLElement
  viewport?: HTMLElement
  committed: HTMLCanvasElement
  live: HTMLCanvasElement
  overlay: HTMLCanvasElement
}

/** 文档坐标 = 未缩放的页面 CSS 像素 */
export const PAGE_WIDTH = 820
export const PAGE_HEIGHT = 1160

const clamp = (v: number, a: number, b: number) => Math.min(b, Math.max(a, v))
const TAU = Math.PI * 2

/** A straight diagonal selects two corners. A loop keeps its exact outline. */
export function isBoxSelection(points: readonly Point[]): boolean {
  if (points.length < 2) return false
  const first = points[0]
  const last = points[points.length - 1]
  const dx = last.x - first.x
  const dy = last.y - first.y
  const span = Math.hypot(dx, dy)
  const tolerance = span * Math.max(3, span * 0.045)
  return span > 12 && points.every(p =>
    Math.abs((p.x - first.x) * dy - (p.y - first.y) * dx) < tolerance)
}

export class InkEngine {
  private readonly page: HTMLElement
  private readonly viewport?: HTMLElement
  private surface: Rect = { x: 0, y: 0, w: 0, h: 0 }
  private density = 1
  private readonly committed: HTMLCanvasElement
  private readonly live: HTMLCanvasElement
  private readonly overlay: HTMLCanvasElement

  private readonly committedCtx: CanvasRenderingContext2D
  private readonly liveCtx: CanvasRenderingContext2D
  private readonly overlayCtx: CanvasRenderingContext2D

  private strokes: Stroke[] = []
  private undoStack: Stroke[][] = []
  private redoStack: Stroke[][] = []

  private tool: Tool = 'pen'
  private toolStyles: Record<StrokeTool, ToolStyle> = cloneToolStyles()
  private eraserRadius = 12
  private barrelEraser = true
  private accentColor = '#3b64dc'
  private penOnly = false
  private lastPenTs = -Infinity
  private zoom = 1
  private baseWidth = PAGE_WIDTH
  private baseHeight = PAGE_HEIGHT
  private infinite = false
  private cameraX = 0
  private cameraY = 0

  private drawing = false
  private current: Stroke | null = null
  private activePointer: number | null = null
  private activeType = ''

  private selecting = false
  private selectionMode: 'rect' | 'lasso' = 'rect'
  private selStart = { x: 0, y: 0 }
  private selRect: Rect | null = null
  private lassoPoints: Point[] = []

  private erasing = false
  private beforeErase: Stroke[] | null = null

  /** Chromium 支持 pointerrawupdate，能拿到更早、更密的原始事件 */
  private readonly hasRaw: boolean

  private frameCount = 0
  private eventCount = 0
  private latencies: number[] = []
  private lastPressure = 0
  private statsTimer = 0
  private started = false
  private statsFrame = 0

  onSelection: ((selection: Selection) => void) | null = null
  onStats: ((stats: Stats) => void) | null = null
  onChange: (() => void) | null = null
  /** A notebook can supply its own history spanning ink, page edits and imports. */
  onBeforeEdit: (() => void) | null = null

  constructor(elements: InkElements) {
    this.page = elements.page
    this.viewport = elements.viewport
    this.committed = elements.committed
    this.live = elements.live
    this.overlay = elements.overlay

    const committedCtx = this.committed.getContext('2d')
    const liveCtx = this.live.getContext('2d')
    const overlayCtx = this.overlay.getContext('2d')
    if (!committedCtx || !liveCtx || !overlayCtx) {
      throw new Error('无法创建 2D canvas context')
    }
    this.committedCtx = committedCtx
    this.liveCtx = liveCtx
    this.overlayCtx = overlayCtx

    this.hasRaw = 'onpointerrawupdate' in window
  }

  start(): void {
    if (this.started) return
    this.started = true

    this.resize()

    const page = this.page
    page.addEventListener('pointerdown', this.pointerDown)
    page.addEventListener('pointermove', this.onMove)
    page.addEventListener('pointerup', this.onUp)
    page.addEventListener('pointercancel', this.onCancel)
    page.addEventListener('lostpointercapture', this.onCancel)
    page.addEventListener('contextmenu', this.preventMenu)
    window.addEventListener('blur', this.cancelGesture)

    if (this.hasRaw) {
      page.addEventListener('pointerrawupdate' as never, this.onRaw as EventListener)
    }

    const tick = () => {
      this.frameCount++
      this.statsFrame = requestAnimationFrame(tick)
    }
    this.statsFrame = requestAnimationFrame(tick)

    this.statsTimer = window.setInterval(() => this.flushStats(), 500)
  }

  dispose(): void {
    this.started = false
    this.cancelGesture()
    cancelAnimationFrame(this.statsFrame)
    window.clearInterval(this.statsTimer)
    const page = this.page
    page.removeEventListener('pointerdown', this.pointerDown)
    page.removeEventListener('pointermove', this.onMove)
    page.removeEventListener('pointerup', this.onUp)
    page.removeEventListener('pointercancel', this.onCancel)
    page.removeEventListener('lostpointercapture', this.onCancel)
    page.removeEventListener('contextmenu', this.preventMenu)
    window.removeEventListener('blur', this.cancelGesture)
    if (this.hasRaw) {
      page.removeEventListener('pointerrawupdate' as never, this.onRaw as EventListener)
    }
  }

  resize(): void {
    if (!this.infinite) {
      this.page.style.width = `${this.baseWidth * this.zoom}px`
      this.page.style.height = `${this.baseHeight * this.zoom}px`
    }
    this.updateViewport(true)
  }

  /** Keep a small buffer around the view so a short scroll can reuse all
   * three layers. Pointer coordinates always remain relative to the page. */
  updateViewport(force = false): void {
    const root = this.viewport
    let area: Rect = { x: 0, y: 0, w: this.baseWidth * this.zoom, h: this.baseHeight * this.zoom }
    if (this.infinite) {
      area.w = Math.max(1, this.page.clientWidth)
      area.h = Math.max(1, this.page.clientHeight)
    } else if (root) {
      const page = this.page.getBoundingClientRect()
      const frame = root.getBoundingClientRect()
      area.x = page.left - frame.left
      area.y = page.top - frame.top
      const visible = visibleRect(area, root.clientWidth, root.clientHeight)
      if (!force && (!visible || contains(this.surface, visible))) return
      area = visibleRect(area, root.clientWidth, root.clientHeight, 96) ?? { x: 0, y: 0, w: 1, h: 1 }
    }

    this.surface = area
    this.density = rasterScale(area, window.devicePixelRatio || 1)
    const w = Math.max(1, Math.round(area.w * this.density))
    const h = Math.max(1, Math.round(area.h * this.density))
    for (const canvas of [this.committed, this.live, this.overlay]) {
      if (canvas.width !== w) canvas.width = w
      if (canvas.height !== h) canvas.height = h
      if (canvas.style) {
        canvas.style.left = `${area.x}px`
        canvas.style.top = `${area.y}px`
        canvas.style.width = `${area.w}px`
        canvas.style.height = `${area.h}px`
      }
    }

    this.applyTransform()
    this.clearLive()
    this.clearOverlay()
    this.redrawAll()
    if (this.drawing) this.renderLiveStroke()
    if (this.selecting) this.drawSelection()
    this.updateGrid()
  }

  private applyTransform(): void {
    // Use the rounded backing dimensions, including at fractional zoom.
    const sx = this.committed.width / this.surface.w
    const sy = this.committed.height / this.surface.h
    const x = this.infinite ? this.cameraX * this.zoom : this.surface.x
    const y = this.infinite ? this.cameraY * this.zoom : this.surface.y

    for (const ctx of [this.committedCtx, this.liveCtx, this.overlayCtx]) {
      ctx.setTransform(this.zoom * sx, 0, 0, this.zoom * sy, -x * sx, -y * sy)
      ctx.lineCap = 'round'
      ctx.lineJoin = 'round'
    }
  }

  private updateGrid(): void {
    if (!this.infinite) return
    this.page.style.setProperty('--page-zoom', String(this.zoom))
    this.page.style.backgroundPosition = `${-this.cameraX * this.zoom}px ${
      -this.cameraY * this.zoom
    }px`
  }

  setInfinite(enabled: boolean): void {
    if (this.infinite === enabled) return
    this.infinite = enabled
    this.cameraX = 0
    this.cameraY = 0
    this.resize()
    if (enabled) this.centerContent()
  }

  isInfinite(): boolean {
    return this.infinite
  }

  panBy(dx: number, dy: number): void {
    if (!this.infinite) return
    this.cameraX += dx / this.zoom
    this.cameraY += dy / this.zoom
    this.applyTransform()
    this.redrawAll()
    this.clearLive()
    this.clearOverlay()
    this.updateGrid()
  }

  zoomAt(clientX: number, clientY: number, zoom: number): void {
    const next = clampZoom(zoom)
    if (!this.infinite) {
      this.setZoom(next)
      return
    }

    const rect = this.page.getBoundingClientRect()
    const screenX = clientX - rect.left
    const screenY = clientY - rect.top
    const worldX = screenX / this.zoom + this.cameraX
    const worldY = screenY / this.zoom + this.cameraY

    this.zoom = next
    this.cameraX = worldX - screenX / next
    this.cameraY = worldY - screenY / next
    this.resize()
  }

  resetInfiniteView(): void {
    if (!this.infinite) return
    this.zoom = 1
    this.centerContent()
  }

  revealRegion(region: Rect): void {
    if (!this.infinite) return
    this.cancelGesture()
    const x = (region.x + region.w / 2 - this.cameraX) * this.zoom - this.page.clientWidth / 2
    const y = (region.y + region.h / 2 - this.cameraY) * this.zoom - this.page.clientHeight / 2
    this.panBy(x, y)
  }

  private centerContent(): void {
    if (!this.infinite) return
    const rect = this.page.getBoundingClientRect()
    let minX = Infinity
    let minY = Infinity
    let maxX = -Infinity
    let maxY = -Infinity

    for (const stroke of this.strokes) {
      for (const point of stroke.points) {
        if (point.x < minX) minX = point.x
        if (point.y < minY) minY = point.y
        if (point.x > maxX) maxX = point.x
        if (point.y > maxY) maxY = point.y
      }
    }

    if (Number.isFinite(minX)) {
      this.cameraX = (minX + maxX) / 2 - rect.width / (2 * this.zoom)
      this.cameraY = (minY + maxY) / 2 - rect.height / (2 * this.zoom)
    } else {
      this.cameraX = -rect.width / (2 * this.zoom)
      this.cameraY = -rect.height / (2 * this.zoom)
    }

    this.applyTransform()
    this.redrawAll()
    this.clearLive()
    this.clearOverlay()
    this.updateGrid()
  }

  setZoom(zoom: number): void {
    const next = clampZoom(zoom)
    if (next === this.zoom) return
    this.zoom = next
    this.resize()
  }

  getZoom(): number {
    return this.zoom
  }

  getPageSize(): { w: number; h: number } {
    return { w: this.baseWidth, h: this.baseHeight }
  }

  setTool(tool: Tool): void {
    this.tool = tool
    this.cancelGesture()
  }

  getTool(): Tool {
    return this.tool
  }

  setToolStyle(tool: StrokeTool, style: Partial<ToolStyle>): void {
    const current = this.toolStyles[tool]
    this.toolStyles[tool] = {
      color: style.color ?? current.color,
      size: clamp(style.size ?? current.size, 0.4, 3),
      curve: style.curve ? [...style.curve] : current.curve,
    }
  }

  getToolStyle(tool: StrokeTool): ToolStyle {
    const style = this.toolStyles[tool]
    return { ...style, curve: [...style.curve] }
  }

  setEraserRadius(radius: number): void {
    this.eraserRadius = clamp(radius, 4, 48)
  }

  setBarrelEraser(enabled: boolean): void {
    this.barrelEraser = enabled
  }

  setAccentColor(color: string): void {
    this.accentColor = color
  }

  isInteracting(): boolean {
    return this.drawing || this.erasing || this.selecting
  }

  setPenOnly(enabled: boolean): void {
    if (enabled && this.activeType !== 'pen' && this.activeType !== 'eraser') this.cancelGesture()
    this.penOnly = enabled
  }

  touchMode(): 'ignore' | 'navigate' | 'ink' {
    if (this.activeType === 'pen' || this.activeType === 'eraser' ||
        this.activeType === 'mouse' || performance.now() - this.lastPenTs < 320) return 'ignore'
    return this.penOnly && !this.selectionTool ? 'navigate' : 'ink'
  }

  private get selectionTool() {
    return this.tool === 'select' || this.tool === 'lasso'
  }

  getStrokes(): readonly Stroke[] {
    // A finger might still become a pinch, or the OS may reject a palm.
    return this.beforeErase ?? this.strokes
  }

  loadStrokes(
    strokes: readonly Stroke[],
    width = this.baseWidth,
    height = this.baseHeight,
    preserveCamera = false,
  ): void {
    this.cancelGesture()
    this.baseWidth = width
    this.baseHeight = height
    this.strokes = strokes.slice()
    this.undoStack = []
    this.redoStack = []
    this.resize()
    if (this.infinite && !preserveCamera) this.centerContent()
  }

  undo(): void {
    this.cancelGesture()
    const prev = this.undoStack.pop()
    if (!prev) return
    this.redoStack.push(this.strokes.slice())
    this.strokes = prev
    this.redrawAll()
    this.notifyChange()
  }

  redo(): void {
    this.cancelGesture()
    const next = this.redoStack.pop()
    if (!next) return
    this.undoStack.push(this.strokes.slice())
    this.strokes = next
    this.redrawAll()
    this.notifyChange()
  }

  clear(): void {
    this.cancelGesture()
    if (this.strokes.length === 0) return
    this.pushUndo()
    this.strokes = []
    this.redrawAll()
    this.notifyChange()
  }

  private notifyChange(): void {
    this.onChange?.()
  }

  // ---------------------------------------------------------------- pointer

  private readonly preventMenu = (event: MouseEvent): void => event.preventDefault()

  readonly pointerDown = (e: PointerEvent): void => {
    if (!this.accept(e)) return
    if (e.pointerType === 'pen' || e.pointerType === 'eraser') {
      if (this.activeType === 'touch') this.cancelGesture()
      this.lastPenTs = performance.now()
    }
    if (this.activePointer !== null) return

    const pt = this.toPoint(e, true)
    this.page.setPointerCapture(e.pointerId)
    this.activePointer = e.pointerId
    this.activeType = e.pointerType

    // 数位笔橡皮端 / 橡皮按钮：临时擦除，不改变当前工具
    if (this.isEraserEvent(e)) {
      this.erasing = true
      this.eraseAt(pt.x, pt.y)
      return
    }

    if (isWritingTool(this.tool)) {
      const strokeTool: StrokeTool = this.tool
      const style = this.toolStyles[strokeTool]
      this.drawing = true
      this.current = {
        points: [pt],
        color: style.color,
        size: style.size,
        tool: strokeTool,
        curve: style.curve,
      }
      if (strokeTool === 'highlighter') {
        this.renderLiveStroke()
      } else {
        this.liveCtx.fillStyle = style.color
        this.drawDot(pt, style)
      }
      this.record(e, pt.p)
      return
    }

    if (this.selectionTool) {
      this.selecting = true
      this.selectionMode = this.tool === 'lasso' ? 'lasso' : 'rect'
      this.selStart = { x: pt.x, y: pt.y }
      this.selRect = { x: pt.x, y: pt.y, w: 0, h: 0 }
      this.lassoPoints = this.selectionMode === 'lasso' ? [pt] : []
      this.drawSelection()
      return
    }

    this.erasing = true
    this.eraseAt(pt.x, pt.y)
  }

  private readonly onMove = (e: PointerEvent): void => {
    if (this.hasRaw) return
    this.handleMove(e)
  }

  private readonly onRaw = (e: Event): void => {
    this.handleMove(e as PointerEvent)
  }

  private handleMove(e: PointerEvent): void {
    if (e.pointerId !== this.activePointer) return
    if (e.pointerType === 'pen') this.lastPenTs = performance.now()

    if (this.drawing && this.isEraserEvent(e)) {
      this.drawing = false
      this.current = null
      this.clearLive()
      this.erasing = true
    }

    if (this.drawing) {
      for (const ev of this.coalesce(e)) this.extend(ev)
      return
    }

    if (this.selecting) {
      if (this.selectionMode === 'lasso') this.updateLasso(e)
      else this.updateSelection(e)
      return
    }

    if (this.erasing) {
      const pt = this.toPoint(e, false)
      this.eraseAt(pt.x, pt.y)
    }
  }

  private readonly onUp = (e: PointerEvent): void => {
    if (e.pointerId !== this.activePointer) return

    if (this.activeType === 'pen' || this.activeType === 'eraser') this.lastPenTs = performance.now()
    if (this.drawing) {
      this.extend(e)
      this.finishStroke()
    } else if (this.selecting) {
      if (this.selectionMode === 'lasso') this.updateLasso(e)
      else this.updateSelection(e)
      this.finishSelection()
    } else if (this.erasing) {
      this.erasing = false
      if (this.beforeErase) {
        this.pushUndo(this.beforeErase)
        this.beforeErase = null
        this.notifyChange()
      }
    }

    this.activePointer = null
    this.activeType = ''
    try {
      this.page.releasePointerCapture(e.pointerId)
    } catch {
      // 指针可能已经释放
    }
  }

  private readonly onCancel = (event: PointerEvent): void => {
    if (event.pointerId === this.activePointer) this.cancelGesture()
  }

  readonly cancelGesture = (): void => {
    if (this.activeType === 'pen' || this.activeType === 'eraser') this.lastPenTs = performance.now()
    if (this.drawing) {
      this.drawing = false
      this.current = null
      this.clearLive()
    }
    if (this.beforeErase) {
      this.strokes = this.beforeErase
      this.beforeErase = null
      this.redrawAll()
    }
    this.selecting = false
    this.selRect = null
    this.erasing = false
    this.activePointer = null
    this.activeType = ''
    this.lassoPoints = []
    this.clearOverlay()
  }

  private accept(e: PointerEvent): boolean {
    if (e.pointerType === 'touch') return this.touchMode() === 'ink'

    if (e.pointerType === 'mouse') {
      if (e.button !== 0) return false
      // 笔刚离开时，鼠标事件常常是同一支笔的模拟事件
      if (performance.now() - this.lastPenTs < 1200) return false
    }

    // 数位笔的非主按钮：只接受橡皮端/橡皮按钮，其他侧键不画线
    if (e.pointerType === 'pen' && e.button !== 0 && !this.isEraserEvent(e)) {
      return false
    }

    if (this.penOnly && !this.selectionTool && e.pointerType !== 'pen' && e.pointerType !== 'eraser') {
      return false
    }
    return true
  }

  /** 数位笔橡皮端，或笔杆上的橡皮按钮 */
  private isEraserEvent(e: PointerEvent): boolean {
    if (e.pointerType === 'eraser') return true
    if (e.pointerType !== 'pen') return false
    if (e.button === 5 || (e.buttons & 32) !== 0) return true
    return this.barrelEraser && (e.button === 2 || (e.buttons & 2) !== 0)
  }

  private coalesce(e: PointerEvent): PointerEvent[] {
    if (typeof e.getCoalescedEvents !== 'function') return [e]
    const list = e.getCoalescedEvents()
    return list.length > 0 ? list : [e]
  }

  private toPoint(e: PointerEvent, first: boolean): Point {
    const rect = this.page.getBoundingClientRect()
    let p: number

    if (e.pointerType === 'mouse' || e.pointerType === 'touch') {
      p = 0.5
    } else {
      p = clamp(e.pressure, 0.05, 1)
      // 很多数位板落笔第一帧压力为 0，直接用会起笔成一个尖
      if (e.type === 'pointerup') p = this.current?.points.at(-1)?.p ?? 0.5
      else if (first && p < 0.25) p = 0.25
    }

    return {
      x: (e.clientX - rect.left) / this.zoom + (this.infinite ? this.cameraX : 0),
      y: (e.clientY - rect.top) / this.zoom + (this.infinite ? this.cameraY : 0),
      p,
      t: e.timeStamp,
    }
  }

  private extend(e: PointerEvent): void {
    const stroke = this.current
    if (!stroke) return

    const pt = this.toPoint(e, false)
    const last = stroke.points[stroke.points.length - 1]
    if (last && Math.hypot(pt.x - last.x, pt.y - last.y) < 0.3) return

    stroke.points.push(pt)

    if (stroke.tool === 'highlighter') {
      // 半透明笔迹不能增量叠加，否则自相交处会越来越脏
      this.renderLiveStroke()
    } else if (last) {
      this.liveCtx.fillStyle = stroke.color
      stampSegment(this.liveCtx, last, pt, styleFor(stroke.tool), stroke.size, stroke.curve)
    }
    this.record(e, pt.p)
  }

  private drawDot(pt: Point, style: ToolStyle): void {
    const penStyle = styleFor(this.current?.tool ?? 'pen')
    const r = (pressureToWidth(pt.p, penStyle, style.curve) * style.size) / 2
    this.liveCtx.beginPath()
    this.liveCtx.arc(pt.x, pt.y, Math.max(r, 0.3), 0, TAU)
    this.liveCtx.fill()
  }

  private renderLiveStroke(): void {
    if (!this.current) return
    this.clearLive()
    drawStroke(this.liveCtx, this.current)
  }

  private finishStroke(): void {
    const stroke = this.current
    this.current = null
    this.drawing = false
    if (!stroke) return

    this.pushUndo()
    this.strokes.push(stroke)
    this.clearLive()
    drawStroke(this.committedCtx, stroke)
    this.notifyChange()
  }

  // -------------------------------------------------------------- selection

  private updateSelection(e: PointerEvent): void {
    const pt = this.toPoint(e, false)
    const x = Math.min(this.selStart.x, pt.x)
    const y = Math.min(this.selStart.y, pt.y)
    this.selRect = {
      x,
      y,
      w: Math.abs(pt.x - this.selStart.x),
      h: Math.abs(pt.y - this.selStart.y),
    }
    this.drawSelection()
  }

  private updateLasso(e: PointerEvent): void {
    const pt = this.toPoint(e, false)
    const last = this.lassoPoints[this.lassoPoints.length - 1]
    if (last && Math.hypot(pt.x - last.x, pt.y - last.y) < 1.5) return

    this.lassoPoints.push(pt)

    let minX = Infinity
    let minY = Infinity
    let maxX = -Infinity
    let maxY = -Infinity
    for (const point of this.lassoPoints) {
      if (point.x < minX) minX = point.x
      if (point.y < minY) minY = point.y
      if (point.x > maxX) maxX = point.x
      if (point.y > maxY) maxY = point.y
    }

    if (isBoxSelection(this.lassoPoints)) {
      this.updateSelection(e)
    } else {
      this.selRect = { x: minX, y: minY, w: maxX - minX, h: maxY - minY }
      this.drawSelection()
    }
  }

  private drawSelection(): void {
    const ctx = this.overlayCtx
    this.clearOverlay()
    const r = this.selRect
    if (!r) return

    ctx.save()
    ctx.fillStyle = this.accentColor
    ctx.globalAlpha = 0.07
    ctx.strokeStyle = this.accentColor
    ctx.lineWidth = 1.2 / this.zoom

    if (this.selectionMode === 'lasso' && this.lassoPoints.length > 1 && !isBoxSelection(this.lassoPoints)) {
      ctx.beginPath()
      ctx.moveTo(this.lassoPoints[0].x, this.lassoPoints[0].y)
      for (let i = 1; i < this.lassoPoints.length; i++) {
        ctx.lineTo(this.lassoPoints[i].x, this.lassoPoints[i].y)
      }
      ctx.closePath()
      ctx.fill('evenodd')
      ctx.globalAlpha = 1
      ctx.stroke()
    } else {
      ctx.fillRect(r.x, r.y, r.w, r.h)
      ctx.globalAlpha = 1
      ctx.setLineDash([5 / this.zoom, 4 / this.zoom])
      ctx.strokeRect(r.x, r.y, Math.max(r.w, 0), Math.max(r.h, 0))
    }
    ctx.restore()
  }

  private finishSelection(): void {
    const rect = this.selRect
    const polygon =
      this.selectionMode === 'lasso' && this.lassoPoints.length > 2 && !isBoxSelection(this.lassoPoints)
        ? this.lassoPoints.slice()
        : undefined

    this.selecting = false
    this.selRect = null
    this.lassoPoints = []
    this.clearOverlay()
    if (!rect || rect.w < 4 || rect.h < 4) return

    const right = rect.x + rect.w
    const bottom = rect.y + rect.h
    // 页面边缘处分别裁剪左右/上下，避免只裁掉左边距却把右边距加宽导致选区整体偏移
    const x = this.infinite ? rect.x : Math.max(0, rect.x)
    const y = this.infinite ? rect.y : Math.max(0, rect.y)
    const x2 = this.infinite ? right : Math.min(this.baseWidth, right)
    const y2 = this.infinite ? bottom : Math.min(this.baseHeight, bottom)
    if (x2 - x < 4 || y2 - y < 4) return

    this.onSelection?.({ rect: { x, y, w: x2 - x, h: y2 - y }, polygon })
  }

  // ----------------------------------------------------------------- eraser

  private eraseAt(x: number, y: number): void {
    const index = this.strokes.findIndex((s) => strokeHit(s, x, y, this.eraserRadius))
    if (index < 0) return

    this.beforeErase ??= this.strokes.slice()
    this.strokes.splice(index, 1)
    this.redrawAll()
  }

  // ---------------------------------------------------------------- drawing

  private pushUndo(previous = this.strokes): void {
    if (this.onBeforeEdit) {
      this.onBeforeEdit()
      return
    }
    this.redoStack = []
    this.undoStack.push(previous.slice())
    if (this.undoStack.length > 120) this.undoStack.shift()
  }

  private redrawAll(): void {
    const ctx = this.committedCtx
    ctx.save()
    ctx.setTransform(1, 0, 0, 1, 0, 0)
    ctx.clearRect(0, 0, this.committed.width, this.committed.height)
    ctx.restore()

    const region = documentRect(this.surface, this.zoom)
    if (this.infinite) {
      region.x = this.cameraX
      region.y = this.cameraY
    }
    drawStrokesRegion(ctx, this.strokes, region)
  }

  private clearLive(): void {
    const ctx = this.liveCtx
    ctx.save()
    ctx.setTransform(1, 0, 0, 1, 0, 0)
    ctx.clearRect(0, 0, this.live.width, this.live.height)
    ctx.restore()
  }

  private clearOverlay(): void {
    const ctx = this.overlayCtx
    ctx.save()
    ctx.setTransform(1, 0, 0, 1, 0, 0)
    ctx.clearRect(0, 0, this.overlay.width, this.overlay.height)
    ctx.restore()
  }

  // ------------------------------------------------------------------ stats

  private record(e: PointerEvent, pressure: number): void {
    this.eventCount++
    this.lastPressure = pressure

    const latency = performance.now() - e.timeStamp
    if (Number.isFinite(latency) && latency >= 0 && latency < 500) {
      this.latencies.push(latency)
      if (this.latencies.length > 600) this.latencies.shift()
    }
  }

  private flushStats(): void {
    const fps = this.frameCount * 2
    const eps = this.eventCount * 2
    this.frameCount = 0
    this.eventCount = 0

    let latAvg = 0
    let latP95 = 0
    if (this.latencies.length > 0) {
      const sorted = [...this.latencies].sort((a, b) => a - b)
      latAvg = sorted.reduce((sum, v) => sum + v, 0) / sorted.length
      latP95 = sorted[Math.min(sorted.length - 1, Math.floor(sorted.length * 0.95))]
    }

    this.onStats?.({
      fps,
      eps,
      latAvg,
      latP95,
      points: this.strokes.reduce((sum, s) => sum + s.points.length, 0),
      pressure: this.lastPressure,
    })
  }
}
