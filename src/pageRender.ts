import { drawStrokesRegion } from './ink/render'
import type { Point, Rect } from './ink/types'
import type { PageData, Paper } from './notebook'
import { renderPdfRegion, type PdfSource } from './pdf'

function tracePolygon(context: CanvasRenderingContext2D, polygon: readonly Point[]): void {
  context.beginPath()
  context.moveTo(polygon[0].x, polygon[0].y)
  for (let i = 1; i < polygon.length; i++) {
    context.lineTo(polygon[i].x, polygon[i].y)
  }
  context.closePath()
}

function drawPaper(ctx: CanvasRenderingContext2D, rect: Rect, paper: Paper, scale: number) {
  if (paper === 'plain') return
  if (paper === 'creamGrid') {
    ctx.fillStyle = '#fff6d7'
    ctx.fillRect(rect.x, rect.y, rect.w, rect.h)
  }
  const step = paper === 'dots' ? 24 : 20
  const x0 = Math.floor(rect.x / step) * step
  const y0 = Math.floor(rect.y / step) * step
  const right = rect.x + rect.w
  const bottom = rect.y + rect.h
  if (paper === 'dots') {
    ctx.fillStyle = '#d9d9d3'
    for (let x = x0 + step / 2; x < right; x += step) {
      for (let y = y0 + step / 2; y < bottom; y += step) ctx.fillRect(x - 1, y - 1, 2, 2)
    }
    return
  }
  ctx.fillStyle = paper === 'creamGrid' ? '#e7d9af' : '#e0e8f3'
  const line = Math.max(0.65, 0.5 / scale)
  for (let x = x0; x < right; x += step) ctx.fillRect(x, rect.y, line, rect.h)
  for (let y = y0; y < bottom; y += step) ctx.fillRect(rect.x, y, rect.w, line)
}

/**
 * 页面区域统一渲染：先合成 PDF 背景，再叠加手写笔迹。
 * 屏幕背景、侧栏缩略图和发给 AI 的选区都走这条路径，避免只看到墨迹而丢了题干。
 * 套索选区会按多边形裁剪，矩形选区传 polygon = undefined。
 */
export async function renderPageRegion(
  page: PageData,
  pdf: PdfSource | undefined,
  rect: Rect,
  scale: number,
  includeStrokes = true,
  polygon?: readonly Point[],
  paper: Paper = 'plain',
  signal?: AbortSignal,
): Promise<HTMLCanvasElement> {
  signal?.throwIfAborted()
  if (page.background && !pdf) throw new Error('PDF 原件不可用')
  // Bound raster memory on high-density screens and unusually tall pages.
  scale = Math.min(scale, 6144 / Math.max(rect.w, rect.h), Math.sqrt(12_000_000 / (rect.w * rect.h)))
  const canvas = document.createElement('canvas')
  canvas.width = Math.max(1, Math.ceil(rect.w * scale))
  canvas.height = Math.max(1, Math.ceil(rect.h * scale))

  const context = canvas.getContext('2d')
  if (!context) throw new Error('无法生成页面图片')

  context.fillStyle = '#ffffff'
  context.fillRect(0, 0, canvas.width, canvas.height)

  const clipped = polygon && polygon.length > 2

  if (page.background?.type === 'pdf' && pdf) {
    if (clipped) {
      const background = document.createElement('canvas')
      background.width = canvas.width
      background.height = canvas.height
      await renderPdfRegion(pdf, page.background.pageNumber, page.width, rect, scale, background, signal)

      context.save()
      context.setTransform(scale, 0, 0, scale, -rect.x * scale, -rect.y * scale)
      tracePolygon(context, polygon)
      context.clip('evenodd')
      context.setTransform(1, 0, 0, 1, 0, 0)
      context.drawImage(background, 0, 0)
      context.restore()
    } else {
      await renderPdfRegion(pdf, page.background.pageNumber, page.width, rect, scale, canvas, signal)
    }
  }

  if (includeStrokes || !page.background) {
    context.save()
    context.setTransform(scale, 0, 0, scale, -rect.x * scale, -rect.y * scale)
    if (clipped) {
      tracePolygon(context, polygon)
      context.clip('evenodd')
    }
    if (!page.background) drawPaper(context, rect, paper, scale)
    if (includeStrokes) drawStrokesRegion(context, page.strokes, rect)
    context.restore()
  }

  return canvas
}
