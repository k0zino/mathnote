import { memo, useEffect, useLayoutEffect, useRef, useState } from 'react'
import { drawStrokesRegion } from '../ink/render'
import type { Rect } from '../ink/types'
import { contains, documentRect, rasterScale, visibleRect } from '../ink/viewport'
import type { PageData, Paper } from '../notebook'
import type { PdfSource } from '../pdf'
import { PdfBackground } from './PdfBackground'

interface SheetProps {
  page: PageData
  paper: Paper
  index: number
  active: boolean
  frame: { top: number; left: number; width: number; height: number }
  pdf?: PdfSource
  zoom: number
}

/** The sheet owns its PDF for its entire time on screen. Crossing the midpoint
 * moves just the transparent input surface, leaving both PDF rasters in place. */
export const PageSheet = memo(function PageSheet({ page, paper, index, active, frame, pdf, zoom }: SheetProps) {
  const sheet = useRef<HTMLDivElement>(null)
  const [nearby, setNearby] = useState(false)

  useEffect(() => {
    const node = sheet.current!
    const observer = new IntersectionObserver(
      ([entry]) => setNearby(entry.isIntersecting),
      { root: node.closest('.pages-scroll'), rootMargin: '320px 0px' },
    )
    observer.observe(node)
    return () => observer.disconnect()
  }, [])

  return (
    <div ref={sheet} data-page-index={index} aria-current={active ? 'page' : undefined}
      className={`page-sheet ${page.background ? '' : `paper-${paper}`}`} style={frame}>
      {(active || nearby) && page.background && <PdfBackground page={page} pdf={pdf} zoom={zoom} />}
      {!active && nearby && page.strokes.length > 0 && <InkPreview page={page} zoom={zoom} />}
    </div>
  )
})

/** Paint the outgoing sheet's ink before the browser displays the new active
 * page. Only the visible region needs a backing store, even at 800%. */
function InkPreview({ page, zoom }: { page: PageData; zoom: number }) {
  const ref = useRef<HTMLCanvasElement>(null)
  useLayoutEffect(() => {
    const canvas = ref.current!
    const sheet = canvas.parentElement!
    const root = sheet.closest<HTMLElement>('.pages-scroll')!
    let buffer: Rect | undefined
    const draw = () => {
      const bounds = sheet.getBoundingClientRect()
      const viewport = root.getBoundingClientRect()
      const frame = { x: bounds.left - viewport.left, y: bounds.top - viewport.top,
        w: page.width * zoom, h: page.height * zoom }
      const visible = visibleRect(frame, root.clientWidth, root.clientHeight)
      if (!visible || (buffer && contains(buffer, visible))) return
      const area = visibleRect(frame, root.clientWidth, root.clientHeight, 128)!
      buffer = area
      const density = rasterScale(area, window.devicePixelRatio)
      canvas.width = Math.max(1, Math.round(area.w * density))
      canvas.height = Math.max(1, Math.round(area.h * density))
      canvas.style.left = `${area.x}px`
      canvas.style.top = `${area.y}px`
      canvas.style.width = `${area.w}px`
      canvas.style.height = `${area.h}px`
      const context = canvas.getContext('2d')!
      const x = canvas.width / area.w
      const y = canvas.height / area.h
      context.setTransform(zoom * x, 0, 0, zoom * y, -area.x * x, -area.y * y)
      drawStrokesRegion(context, page.strokes, documentRect(area, zoom))
    }
    draw()
    const observer = new ResizeObserver(draw)
    observer.observe(root)
    root.addEventListener('scroll', draw, { passive: true })
    return () => {
      observer.disconnect()
      root.removeEventListener('scroll', draw)
    }
  }, [page, zoom])

  return <canvas aria-hidden ref={ref} className="page-preview-canvas" />
}
