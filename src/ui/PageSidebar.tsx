import { Plus, Trash } from 'lucide-react'
import { memo, useEffect, useLayoutEffect, useRef, useState } from 'react'
import { drawStrokesRegion } from '../ink/render'
import type { PageData, Paper } from '../notebook'
import { renderPageRegion } from '../pageRender'
import type { PdfSource } from '../pdf'

const THUMB_WIDTH = 128

interface ThumbnailProps {
  page: PageData
  paper: Paper
  pdf: PdfSource | undefined
}

const Thumbnail = memo(function Thumbnail({ page, paper, pdf }: ThumbnailProps) {
  const ref = useRef<HTMLCanvasElement>(null)
  const [visible, setVisible] = useState(false)
  const background = useRef<HTMLCanvasElement | null>(null)

  useEffect(() => {
    const canvas = ref.current
    if (!canvas) return
    const observer = new IntersectionObserver(
      ([entry]) => setVisible(entry.isIntersecting),
      { root: canvas.closest('.page-list'), rootMargin: '240px 0px' },
    )
    observer.observe(canvas)
    return () => observer.disconnect()
  }, [])

  useEffect(() => {
    background.current = null
  }, [paper, pdf, page.id])

  useEffect(() => {
    if (!visible) {
      background.current = null
      if (ref.current) ref.current.width = ref.current.height = 0
      return
    }
    const controller = new AbortController()
    const { signal } = controller
    const scale = THUMB_WIDTH / page.width
    const rect = { x: 0, y: 0, w: page.width, h: page.height }

    const draw = async () => {
      const source = background.current ?? await renderPageRegion(page, pdf, rect, scale, false, undefined, paper, signal)
      if (signal.aborted) return
      background.current = source

      const canvas = ref.current
      if (!canvas) return
      canvas.width = source.width
      canvas.height = source.height

      const context = canvas.getContext('2d')
      if (!context) return
      context.drawImage(source, 0, 0)
      context.setTransform(scale, 0, 0, scale, 0, 0)
      drawStrokesRegion(context, page.strokes, rect)
    }

    draw().catch((error) => { if (!signal.aborted) console.error('页面缩略图渲染失败', error) })

    return () => {
      controller.abort()
    }
  }, [visible, page, paper, pdf])

  return <canvas ref={ref} className="thumb-canvas" style={{ aspectRatio: page.width / page.height }} />
})

interface PageSidebarProps {
  pages: PageData[]
  paper: Paper
  current: number
  hidden?: boolean
  getPdf: (page: PageData) => PdfSource | undefined
  onSelect: (index: number) => void
  onAdd: () => void
  onDelete: (index: number) => void
}

export function PageSidebar(props: PageSidebarProps) {
  const list = useRef<HTMLDivElement>(null)
  const active = props.pages[props.current]?.id
  // Keep the page visible on open or page change. Scrolling the thumbnail
  // rail independently, drawing, and resizing the notebook do not refocus it.
  useLayoutEffect(() => {
    const rail = list.current
    const item = rail?.querySelector('.active')
    if (props.hidden || !rail || !item) return
    const bounds = rail.getBoundingClientRect()
    const rect = item.getBoundingClientRect()
    if (rect.top < bounds.top || rect.bottom > bounds.bottom) {
      rail.scrollTop += rect.top - bounds.top - Math.max(0, (bounds.height - rect.height) / 2)
    }
  }, [props.hidden, props.current, active])

  return (
    <aside
      className={`sidebar ${props.hidden ? 'is-collapsed' : ''}`}
      aria-hidden={props.hidden || undefined}
    >
      <div className="sidebar-head">
        <span>页面</span>
        <span className="count">{props.pages.length}</span>
      </div>

      <div className="page-list" ref={list}>
        {!props.hidden && props.pages.map((page, index) => (
          <div
            key={page.id}
            className={`page-item ${index === props.current ? 'active' : ''}`}
            onClick={() => props.onSelect(index)}
          >
            <Thumbnail page={page} pdf={props.getPdf(page)} paper={props.paper} />
            <div className="page-item-foot">
              <span>第 {index + 1} 页</span>
              {props.pages.length > 1 && (
                <button
                  className="page-delete"
                  title="删除本页"
                  onClick={(event) => {
                    event.stopPropagation()
                    props.onDelete(index)
                  }}
                >
                  <Trash size={12} />
                </button>
              )}
            </div>
          </div>
        ))}
      </div>

      <button className="add-page" onClick={props.onAdd}>
        <Plus size={14} />
        新建页面
      </button>
    </aside>
  )
}
