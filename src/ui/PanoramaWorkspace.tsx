import { useEffect, useLayoutEffect, useRef, useState, type ReactNode } from 'react'
import {
  initialView, limits, nearSnapPoint, paneLayout, resetWidths, resizePanes, settleSlider, showPane, slide,
  type PaneLayout, type Panorama, type Viewpoint,
} from '../panorama'

export function usePanorama() {
  const viewport = useRef<HTMLDivElement>(null)
  const [width, setWidth] = useState(() => window.innerWidth)
  const [state, setState] = useState(initialView)
  const layout = paneLayout(width, state)

  useLayoutEffect(() => {
    const node = viewport.current!
    const observer = new ResizeObserver(([entry]) => setWidth(entry.contentRect.width))
    observer.observe(node)
    return () => observer.disconnect()
  }, [])

  return {
    viewport, state, layout,
    show: (target: Viewpoint) => setState(current => showPane(current, target)),
    hide: () => setState(current => ({ ...current, open: false, progress: undefined })),
    closeSide: () => setState(current => showPane({ ...current, fit: false }, 'reading')),
    toggleFit: () => setState(current => ({ ...current, fit: !current.fit, progress: undefined })),
    slide: (value: number) => setState(current => slide(current, width, value)),
    settle: () => setState(current => settleSlider(current, width)),
    resize: (start: PaneLayout, first: boolean, delta: number) => {
      if (start.width === layout.width && start.fitted === layout.fitted) {
        setState(current => resizePanes(current, start, first, delta))
      }
    },
    reset: () => setState(current => resetWidths(current, layout.fitted)),
    clear: () => setState(initialView),
  }
}

export type WorkspaceView = ReturnType<typeof usePanorama>

export function PanoramaSlider({ view }: { view: WorkspaceView }) {
  const settle = useRef(view.settle)
  settle.current = view.settle
  const dragging = useRef(false)
  useEffect(() => {
    const up = () => {
      if (!dragging.current) return
      dragging.current = false
      settle.current()
    }
    window.addEventListener('pointerup', up)
    window.addEventListener('pointercancel', up)
    return () => {
      window.removeEventListener('pointerup', up)
      window.removeEventListener('pointercancel', up)
    }
  }, [])
  return (
    <input type="range" className={`view-slider${view.state.progress != null && nearSnapPoint(view.layout) ? ' snap-ready' : ''}`} min={0} max={1000} step={1}
      aria-label="左右移动视角" title="向左看笔记，向右看旁聊。靠近栏边松手可自动对齐"
      value={Math.round(view.layout.fraction * 1000)}
      onChange={event => view.slide(event.target.valueAsNumber / 1000)}
      onPointerDown={event => { if (event.isPrimary && event.button === 0) dragging.current = true }}
      onKeyDown={event => {
        if (event.key === 'ArrowRight' || event.key === 'ArrowLeft') {
          event.preventDefault()
          view.slide(view.layout.fraction + (event.key === 'ArrowRight' ? 0.05 : -0.05))
        }
      }} />
  )
}

function DividerGrip({ first, view }: { first: boolean; view: WorkspaceView }) {
  const start = useRef<{ x: number; frame: PaneLayout } | null>(null)
  const frame = view.layout
  const { min, max } = limits(frame, first)
  const size = first ? frame.note : frame.main
  const center = (first ? frame.mainX : frame.sideX) - frame.gap / 2 - frame.offset
  return (
    <div className="pane-grip" role="separator" aria-orientation="vertical" style={{ width: frame.gap }}
      aria-label={first ? '调整笔记与主对话宽度' : '调整主对话与旁聊宽度'}
      aria-controls={first ? 'notes-pane' : 'main-pane'}
      aria-valuemin={Math.round(size + min)} aria-valuemax={Math.round(size + max)}
      aria-valuenow={Math.round(size)} title="拖动调整宽度，双击恢复默认宽度"
      tabIndex={center >= 0 && center <= frame.width ? 0 : -1}
      onDoubleClick={view.reset}
      onPointerDown={event => {
        if (event.button !== 0 || !event.isPrimary) return
        event.currentTarget.setPointerCapture(event.pointerId)
        start.current = { x: event.clientX, frame }
      }}
      onPointerMove={event => {
        if (start.current && event.currentTarget.hasPointerCapture(event.pointerId)) {
          view.resize(start.current.frame, first, event.clientX - start.current.x)
        }
      }}
      onLostPointerCapture={() => { start.current = null }}
      onKeyDown={event => {
        const step = event.shiftKey ? 48 : 12
        switch (event.key) {
          case 'ArrowLeft': view.resize(frame, first, -step); break
          case 'ArrowRight': view.resize(frame, first, step); break
          case 'Home': view.resize(frame, first, min); break
          case 'End': view.resize(frame, first, max); break
          case 'Enter': view.reset(); break
          default: return
        }
        event.preventDefault()
      }} />
  )
}

interface WorkspaceProps {
  view: WorkspaceView
  children: ReactNode
  main: ReactNode
  side: ReactNode
}

function paneVisible(frame: PaneLayout, state: Panorama, side: boolean) {
  const x = side ? frame.sideX : frame.mainX
  const w = side ? frame.side : frame.main
  return state.open && x < frame.offset + frame.width && x + w > frame.offset
}

/** Keep the paper mounted, and move the whole strip with a single transform.
 * No horizontal scroll recognizer competes with a stroke or a paper pinch. */
export function PanoramaWorkspace({ view, children, main, side }: WorkspaceProps) {
  const { layout, state } = view
  const glide = state.open && !layout.fitted && state.progress == null
  return (
    <div ref={view.viewport} className={`panorama${state.open ? ' split' : ''}`}>
      <div className="pane-window" style={{ inset: layout.inset }}>
        <div className={`pane-strip${glide ? ' glide' : ''}`}
          style={{ transform: `translateX(${-layout.offset}px)` }}>
          <div className="notes-pane" id="notes-pane" style={{ width: layout.note }}
            inert={layout.offset >= layout.note}>{children}</div>
          {state.open && <DividerGrip first view={view} />}
          <div id="main-pane" className="chat-pane" style={{ width: layout.main }}
            hidden={!state.open} inert={!paneVisible(layout, state, false)}>{main}</div>
          {state.open && <DividerGrip first={false} view={view} />}
          <div id="side-pane" className="chat-pane" style={{ width: layout.side }}
            hidden={!state.open} inert={!paneVisible(layout, state, true)}>{side}</div>
        </div>
      </div>
    </div>
  )
}
