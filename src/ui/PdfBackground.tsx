import { useEffect, useRef } from 'react'
import { documentRect, rasterScale, visibleRect } from '../ink/viewport'
import type { Rect } from '../ink/types'
import type { PageData } from '../notebook'
import { renderPdfRegion, type PdfSource } from '../pdf'

interface PdfBackgroundProps {
  page: PageData
  pdf: PdfSource | undefined
  zoom: number
}

function raster(rect: Rect, scale: number) {
  const canvas = document.createElement('canvas')
  canvas.width = Math.max(1, Math.ceil(rect.w * scale))
  canvas.height = Math.max(1, Math.ceil(rect.h * scale))
  return canvas
}

/** The two PDF layers sit under the ink. Keep a stable full-page preview
 * during gestures, then replace just the visible part with a vector redraw. */
export function PdfBackground({ page, pdf, zoom }: PdfBackgroundProps) {
  const preview = useRef<HTMLDivElement>(null)
  const detail = useRef<HTMLDivElement>(null)
  const { width, height } = page
  const number = page.background?.pageNumber
  // At book overview scale more pages fit on screen. Use a smaller stable
  // preview there, without rebuilding the full raster on every zoom step.
  const previewScale = Math.min(zoom * window.devicePixelRatio < 0.75 ? 1 : 2,
    2560 / Math.max(width, height), Math.sqrt(4_000_000 / (width * height)))

  useEffect(() => {
    if (!pdf || !number) return
    const controller = new AbortController()
    const { signal } = controller
    const rect = { x: 0, y: 0, w: width, h: height }
    const canvas = raster(rect, previewScale)
    canvas.className = 'pdf-background'
    renderPdfRegion(pdf, number, width, rect, previewScale, canvas, signal)
      .then(() => {
        if (!signal.aborted) preview.current?.replaceChildren(canvas)
      })
      .catch(error => { if (!signal.aborted) console.error('PDF 背景渲染失败', error) })
    return () => controller.abort()
  }, [pdf, number, width, height, previewScale])

  useEffect(() => {
    const layer = detail.current
    const sheet = layer?.parentElement
    const scroll = sheet?.closest<HTMLElement>('.pages-scroll')
    if (!layer || !sheet || !scroll || !pdf || !number) return
    let timer = 0
    let job: AbortController | undefined
    const schedule = () => {
      clearTimeout(timer)
      job?.abort()
      if (zoom * window.devicePixelRatio <= previewScale * 1.05) {
        layer.replaceChildren()
        return
      }
      timer = window.setTimeout(() => {
        const bounds = sheet.getBoundingClientRect()
        const viewport = scroll.getBoundingClientRect()
        const area = visibleRect({
          x: bounds.left - viewport.left, y: bounds.top - viewport.top, w: width * zoom, h: height * zoom,
        }, scroll.clientWidth, scroll.clientHeight, 4)
        if (!area) {
          layer.replaceChildren()
          return
        }
        const scale = zoom * rasterScale(area, window.devicePixelRatio)
        if (scale <= previewScale * 1.05) {
          layer.replaceChildren()
          return
        }
        const rect = documentRect(area, zoom)
        const canvas = raster(rect, scale)
        canvas.className = 'pdf-detail'
        // Percentage positioning keeps the previous detail aligned while pinching.
        canvas.style.left = `${100 * rect.x / width}%`
        canvas.style.top = `${100 * rect.y / height}%`
        canvas.style.width = `${100 * canvas.width / scale / width}%`
        canvas.style.height = `${100 * canvas.height / scale / height}%`
        job = new AbortController()
        const { signal } = job
        renderPdfRegion(pdf, number, width, rect, scale, canvas, signal)
          .then(() => {
            if (!signal.aborted) layer.replaceChildren(canvas)
          })
          .catch(error => { if (!signal.aborted) console.error('PDF 局部渲染失败', error) })
      }, 100)
    }

    const observer = new ResizeObserver(schedule)
    observer.observe(scroll)
    scroll.addEventListener('scroll', schedule, { passive: true })
    window.addEventListener('resize', schedule)
    return () => {
      observer.disconnect()
      scroll.removeEventListener('scroll', schedule)
      window.removeEventListener('resize', schedule)
      clearTimeout(timer)
      job?.abort()
    }
  }, [pdf, number, width, height, previewScale, zoom])

  return <><div aria-hidden ref={preview} /><div aria-hidden ref={detail} /></>
}
