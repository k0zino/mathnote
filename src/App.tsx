import { useEffect, useLayoutEffect, useMemo, useRef, useState } from 'react'
import { flushSync } from 'react-dom'
import { ChevronLeft, ChevronRight, Plus, ZoomIn, ZoomOut } from 'lucide-react'
import { InkEngine, type Stats } from './ink/engine'
import { installNavigation, type Position } from './ink/navigation'
import { clampZoom, MAX_ZOOM, MIN_ZOOM, nearbyPages, nearestPage, PaperScroll, remapY, zoomAnchor } from './ink/viewport'
import type { Selection, StrokeTool, Tool } from './ink/types'
import {
  createPage,
  createPageForMode,
  paperModeForPages,
  readPaper,
  type Paper,
  type PaperMode,
  type PageData,
} from './notebook'
import { backend, DEFAULT_SETTINGS, type AiSettings, type QuestionSource } from './ipc'
import { getPdfPageSize, loadPdf, releasePdf, type PdfSource } from './pdf'
import { renderPageRegion } from './pageRender'
import { packNotebook, unpackNotebook } from './document'
import {
  addRecent,
  loadPreferences,
  removeRecent,
  savePreferences,
  type AppPreferences,
} from './preferences'
import { TitleBar } from './ui/TitleBar'
import { Toolbar } from './ui/Toolbar'
import { PageSidebar } from './ui/PageSidebar'
import { PageSheet } from './ui/PageSheet'
import type { ChatPane } from './panorama'
import { PanoramaWorkspace, usePanorama } from './ui/PanoramaWorkspace'
import { useStudyPanels } from './ui/useStudyPanels'
import { SettingsDialog } from './ui/SettingsDialog'
import { AppearanceDialog } from './ui/AppearanceDialog'
import { HomeScreen } from './ui/HomeScreen'
import { LeaveDialog } from './ui/LeaveDialog'
import { Hud } from './ui/Hud'
import { Presence } from './ui/Presence'

const PAGE_GAP = 12
const PAGE_PAD_X = 24
const PAGE_PAD_Y = 24

interface PageLayoutItem {
  top: number
  left: number
  width: number
  height: number
}

interface PageLayout {
  width: number
  height: number
  items: PageLayoutItem[]
}

interface HistoryEntry {
  pages: PageData[]
  index: number
  orientation: PaperMode
  paper: Paper
}

function buildPageLayout(pages: readonly PageData[], zoom: number): PageLayout {
  let maxWidth = 0
  for (const page of pages) maxWidth = Math.max(maxWidth, page.width)

  // CSS adds half a viewport on either side, so even a small page can be
  // moved off-centre. Opening a side panel preserves its horizontal offset.
  const width = maxWidth * zoom
  let top = PAGE_PAD_Y
  const items = pages.map((page) => {
    const itemWidth = page.width * zoom
    const itemHeight = page.height * zoom
    const item = {
      top,
      left: (width - itemWidth) / 2,
      width: itemWidth,
      height: itemHeight,
    }
    top += itemHeight + PAGE_GAP
    return item
  })

  return {
    width,
    height: top - PAGE_GAP + 60,
    items,
  }
}

export default function App() {
  const [prefs, setPrefs] = useState<AppPreferences>(() => loadPreferences())
  const [view, setView] = useState<'home' | 'editor'>('home')
  const [themeOpen, setThemeOpen] = useState(false)
  const [leaveOpen, setLeaveOpen] = useState(false)

  const [sidebarOpen, setSidebarOpen] = useState(false)
  const panorama = usePanorama()
  const aiOpen = panorama.state.open
  const [paper, setPaper] = useState<Paper>('plain')
  const paperRef = useRef<Paper>('plain')
  const previousPanels = useRef({ sidebar: true, ai: true })

  function toggleAi() {
    if (aiOpen) panorama.hide()
    else panorama.show('reading')
  }

  function toggleFocus() {
    if (sidebarOpen || aiOpen) {
      previousPanels.current = { sidebar: sidebarOpen, ai: aiOpen }
      setSidebarOpen(false)
      panorama.hide()
    } else {
      setSidebarOpen(previousPanels.current.sidebar)
      if (previousPanels.current.ai) panorama.show('reading')
    }
  }
  const [settingsOpen, setSettingsOpen] = useState(false)
  const [jumpOpen, setJumpOpen] = useState(false)
  const [jumpDraft, setJumpDraft] = useState('')
  const [jumpInvalid, setJumpInvalid] = useState(false)
  const [debug, setDebug] = useState(false)
  const [maximized, setMaximized] = useState(false)

  const [docName, setDocName] = useState('未命名笔记')
  const [dirty, setDirty] = useState(false)
  const [importing, setImporting] = useState(false)
  const [notice, setNotice] = useState<string | null>(null)

  const [tool, setTool] = useState<Tool>('pen')
  const toolStyles = prefs.brushes
  const [eraserRadius, setEraserRadius] = useState(12)
  const [barrelEraser, setBarrelEraser] = useState(true)
  const [zoom, setZoom] = useState(1)

  const [pageIndex, setPageIndexState] = useState(0)
  const [pageVersion, setPageVersion] = useState(0)
  const [revealTick, setRevealTick] = useState(0)
  const selectionTarget = useRef<ChatPane>('main')
  const previousTool = useRef<Tool>('pen')
  const history = useRef<{ undo: HistoryEntry[]; redo: HistoryEntry[] }>({ undo: [], redo: [] })
  const [settings, setSettings] = useState<AiSettings>(DEFAULT_SETTINGS)
  const study = useStudyPanels({
    view: panorama, settings, animations: prefs.animations, saveSettings,
    select: target => chooseTool('lasso', target),
    reveal: revealSelection,
  })
  const [stats, setStats] = useState<Stats | null>(null)

  const pagesRef = useRef<PageData[]>([])
  if (!pagesRef.current.length) pagesRef.current.push(createPageForMode('portrait'))
  const pdfMapRef = useRef(new Map<string, PdfSource>())
  const pageIndexRef = useRef(0)
  const debugRef = useRef(false)
  const userZoomedRef = useRef(false)
  const wholePageRef = useRef(false)
  const zoomRef = useRef(1)
  const noticeTimerRef = useRef(0)
  const dirtyRef = useRef(false)
  const documentId = useRef(0)
  const revision = useRef(0)
  const saving = useRef(false)
  const docNameRef = useRef('未命名笔记')
  const orientationRef = useRef<PaperMode>('portrait')
  const viewRef = useRef<'home' | 'editor'>('home')
  const filePathRef = useRef<string | null>(null)
  const pageLayout = useMemo(() => buildPageLayout(pagesRef.current, zoom), [pageVersion, zoom])
  const pageLayoutRef = useRef(pageLayout)
  const reading = useRef(new PaperScroll())
  const revealedTop = useRef<number | undefined>(undefined)
  const revealRequestRef = useRef<{ index: number; center: boolean; region?: QuestionSource['rect'] } | null>(null)

  const workspaceRef = useRef<HTMLElement>(null)
  const scrollRef = useRef<HTMLDivElement>(null)
  const fileInputRef = useRef<HTMLInputElement>(null)
  const documentInputRef = useRef<HTMLInputElement>(null)
  const pageRef = useRef<HTMLDivElement>(null)
  const committedRef = useRef<HTMLCanvasElement>(null)
  const liveRef = useRef<HTMLCanvasElement>(null)
  const overlayRef = useRef<HTMLCanvasElement>(null)
  const engineRef = useRef<InkEngine | null>(null)

  debugRef.current = debug
  paperRef.current = paper
  if (tool !== 'select' && tool !== 'lasso') previousTool.current = tool
  dirtyRef.current = dirty
  docNameRef.current = docName
  viewRef.current = view
  zoomRef.current = zoom

  pageLayoutRef.current = pageLayout
  const currentInfinite = pagesRef.current[pageIndex]?.infinite ?? false

  function markDirty() {
    revision.current++
    dirtyRef.current = true
    setDirty(true)
  }

  function markSaved() {
    dirtyRef.current = false
    setDirty(false)
  }

  function setPageIndex(index: number) {
    pageIndexRef.current = index
    setPageIndexState(index)
  }

  function showNotice(text: string) {
    setNotice(text)
    window.clearTimeout(noticeTimerRef.current)
    noticeTimerRef.current = window.setTimeout(() => setNotice(null), 4000)
  }

  function recordRecent(path: string, name: string, pageCount: number, mode: PaperMode) {
    setPrefs((prev) => ({
      ...prev,
      recents: addRecent(prev.recents, {
        path,
        name,
        pageCount,
        orientation: mode,
        updatedAt: Date.now(),
      }),
    }))
  }

  useEffect(() => {
    document.documentElement.style.setProperty('--accent', prefs.themeColor)
    engineRef.current?.setAccentColor(prefs.themeColor)
  }, [prefs.themeColor])

  useEffect(() => {
    savePreferences(prefs)
  }, [prefs])

  function flushCurrentPage() {
    const engine = engineRef.current
    if (!engine) return
    const page = pagesRef.current[pageIndexRef.current]
    if (page) pagesRef.current[pageIndexRef.current] = { ...page, strokes: [...engine.getStrokes()] }
  }

  function beginDocument(nextPaper: Paper) {
    documentId.current++
    reading.current = new PaperScroll()
    revealedTop.current = undefined
    study.reset()
    selectionTarget.current = 'main'
    setTool(previousTool.current)
    history.current = { undo: [], redo: [] }
    wholePageRef.current = false
    setPaper(nextPaper)
    paperRef.current = nextPaper
    pdfMapRef.current.forEach(releasePdf)
    pdfMapRef.current.clear()
  }

  // Only the changed page and its stroke list are replaced. Other pages, PDF
  // sources and immutable stroke points are shared by all history entries.
  function snapshot(): HistoryEntry {
    return { pages: pagesRef.current.slice(), index: pageIndexRef.current,
      orientation: orientationRef.current, paper: paperRef.current }
  }

  function rememberEdit() {
    const stack = history.current
    stack.undo.push(snapshot())
    if (stack.undo.length > 120) stack.undo.shift()
    stack.redo = []
  }

  function changePaper(next: Paper) {
    if (paperRef.current === next) return
    rememberEdit()
    setPaper(next)
    paperRef.current = next
    markDirty()
  }

  function restoreEdit(direction: 'undo' | 'redo') {
    const stack = history.current
    const entry = stack[direction].pop()
    if (!entry) return
    engineRef.current?.cancelGesture()
    const reverse = snapshot()
    const sameSheets = reverse.pages.length === entry.pages.length
    if (sameSheets) reverse.index = entry.index
    stack[direction === 'undo' ? 'redo' : 'undo'].push(reverse)
    const oldId = pagesRef.current[pageIndexRef.current].id
    const page = entry.pages[entry.index]
    pagesRef.current = entry.pages
    orientationRef.current = entry.orientation
    paperRef.current = entry.paper
    setPaper(entry.paper)
    engineRef.current?.loadStrokes(page.strokes, page.width, page.height, oldId === page.id)
    setPageIndex(entry.index)
    setPageVersion(v => v + 1)
    markDirty()
    const scroll = scrollRef.current
    const item = pageLayoutRef.current.items[entry.index]
    if (!sameSheets || (oldId !== page.id && scroll && item &&
        (item.top >= scroll.scrollTop + scroll.clientHeight || item.top + item.height <= scroll.scrollTop))) {
      requestReveal(entry.index)
    }
  }

  function getPdfForPage(page: PageData): PdfSource | undefined {
    return page.background ? pdfMapRef.current.get(page.background.pdfId) : undefined
  }

  function handleSelection(selection: Selection) {
    const engine = engineRef.current
    const target = selectionTarget.current
    if (!engine || study.busy.current[target]) return

    const { rect, polygon } = selection
    const index = pageIndexRef.current
    const page = pagesRef.current[index]
    const label = page.background ? `PDF 第 ${page.background.pageNumber} 页` : `笔记第 ${index + 1} 页`
    const snapshot: PageData = { ...page, strokes: [...engine.getStrokes()] }
    const scale = Math.min(12, Math.max(4, engine.getZoom() * window.devicePixelRatio),
      1760 / Math.max(rect.w, rect.h))
    setTool(previousTool.current)
    void study.capture(target, async () => {
      const canvas = await renderPageRegion(snapshot, getPdfForPage(snapshot), rect, scale, true, polygon, paperRef.current)
      if (!pagesRef.current.some(p => p.id === page.id)) return
      const dataUrl = canvas.toDataURL('image/png')
      if (!dataUrl.startsWith('data:image/png;base64,')) throw new Error('无法生成图片')
      return { id: crypto.randomUUID(), dataUrl, pageId: page.id, label, rect }
    }).catch(error => {
      console.error('选区导出失败', error)
      showNotice('选区导出失败，请重试')
    })
  }

  function revealSelection(clip: QuestionSource) {
    const index = pagesRef.current.findIndex(page => page.id === clip.pageId)
    if (index < 0) return showNotice('原页已被删除')
    panorama.show('notes')
    goToPage(index)
    requestReveal(index, true, clip.rect)
  }

  function chooseTool(next: Tool, target?: ChatPane) {
    if (next === 'select' || next === 'lasso') {
      if (!target && engineRef.current?.getTool() === next) return setTool(previousTool.current)
      selectionTarget.current = target ?? 'main'
      if (study.busy.current[selectionTarget.current]) return showNotice('请等当前回答结束或停止生成后再圈选')
      if (aiOpen) panorama.show('notes')
    }
    setTool(next)
  }

  function fitWorkspace(preservePosition = false) {
    const page = pagesRef.current[pageIndexRef.current]
    if (!page) return

    if (page.infinite) {
      if (preservePosition) return
      userZoomedRef.current = false
      setZoom(1)
      engineRef.current?.resetInfiniteView()
      return
    }

    const scroll = scrollRef.current
    if (!scroll) return
    const available = Math.max(120, scroll.clientWidth - PAGE_PAD_X * 2)
    const limit = wholePageRef.current ? (scroll.clientHeight - PAGE_PAD_Y * 2) / page.height : MAX_ZOOM
    const next = Math.floor(clampZoom(Math.min(limit, available / page.width)) * 1000) / 1000
    if (next === zoomRef.current) return
    if (preservePosition) {
      const index = pageIndexRef.current
      const before = pageLayoutRef.current.items
      // Hold the first readable line even if it belongs to the previous page.
      const y = reading.current.read(scroll).y + PAGE_PAD_Y
      flushSync(() => setZoom(next))
      const target = pageLayoutRef.current.items[index]
      reading.current.move(scroll, target.left + target.width / 2,
        remapY(before, pageLayoutRef.current.items, y) - PAGE_PAD_Y)
    } else setZoom(next)
  }

  function fit(wholePage: boolean) {
    wholePageRef.current = wholePage
    userZoomedRef.current = false
    fitWorkspace()
    requestReveal(pageIndexRef.current, true)
  }

  function moveView(from: Position, to: Position, scale: number): number {
    const scroll = scrollRef.current
    const engine = engineRef.current
    if (!scroll || !engine || engine.isInteracting()) return 0
    const next = clampZoom(scale)
    const old = zoomRef.current
    if (next !== old || from.x !== to.x) userZoomedRef.current = true
    if (engine.isInfinite()) {
      if (next !== old) {
        engine.zoomAt(from.x, from.y, next)
        zoomRef.current = next
        setZoom(next)
      }
      engine.panBy(from.x - to.x, from.y - to.y)
      return 0
    }
    const origin = reading.current.read(scroll)
    let x = origin.x + from.x - to.x
    let y = origin.y + from.y - to.y
    if (next !== old) {
      const bounds = scroll.getBoundingClientRect()
      const before = pageLayoutRef.current.items
      const anchorY = origin.y + from.y - bounds.top
      const index = nearestPage(before, anchorY)
      const item = before[index]
      const cx = bounds.left + scroll.clientWidth / 2
      const docX = (origin.x + from.x - cx - item.left) / old
      flushSync(() => setZoom(next))
      const target = pageLayoutRef.current.items[index]
      x = target.left + docX * next + cx - to.x
      y = remapY(before, pageLayoutRef.current.items, anchorY) + bounds.top - to.y
    }
    return reading.current.move(scroll, x, y)
  }

  function setManualZoom(next: number) {
    const scroll = scrollRef.current
    const sheet = pageRef.current?.getBoundingClientRect()
    if (!scroll || !sheet) return
    const bounds = scroll.getBoundingClientRect()
    const center = {
      x: zoomAnchor(bounds.left, scroll.clientWidth, sheet.left, sheet.width),
      y: zoomAnchor(bounds.top, scroll.clientHeight, sheet.top, sheet.height),
    }
    moveView(center, center, next)
  }

  function requestReveal(index: number, center = false, region?: QuestionSource['rect']) {
    revealRequestRef.current = { index, center, region }
    setRevealTick((value) => value + 1)
  }

  function refitSoon() {
    const id = documentId.current
    requestAnimationFrame(() => {
      if (id !== documentId.current) return
      engineRef.current?.resize()
      if (!userZoomedRef.current) fitWorkspace()
      requestReveal(pageIndexRef.current, true)
    })
  }

  useLayoutEffect(() => {
    const request = revealRequestRef.current
    if (!request) return
    revealRequestRef.current = null
    const scroll = scrollRef.current
    const item = pageLayoutRef.current.items[request.index]
    if (!scroll || !item) return
    const region = request.region
    if (pagesRef.current[request.index]?.infinite) {
      if (region) engineRef.current?.revealRegion(region)
      return
    }
    if (region) {
      const half = Math.min(item.width / 2, scroll.clientWidth / 2 - PAGE_PAD_X)
      reading.current.move(scroll,
        item.left + Math.max(half, Math.min(item.width - half, (region.x + region.w / 2) * zoom)),
        item.top + (region.y + region.h / 2) * zoom - scroll.clientHeight / 2)
      userZoomedRef.current = true
    } else {
      const x = request.center || !userZoomedRef.current ? item.left + item.width / 2 : reading.current.read(scroll).x
      const padding = Math.max(PAGE_PAD_Y, (scroll.clientHeight - item.height) / 2)
      reading.current.move(scroll, x, item.top - padding)
    }
    // With multiple short pages in view, clamping at the book's edge can put
    // a different sheet at the midpoint. Keep the explicit jump until scrolling.
    revealedTop.current = scroll.scrollTop
  }, [revealTick])

  // ------------------------------------------------------------- 引擎生命周期

  useEffect(() => {
    if (!pageRef.current) return

    const engine = new InkEngine({
      page: pageRef.current,
      viewport: scrollRef.current!,
      committed: committedRef.current!,
      live: liveRef.current!,
      overlay: overlayRef.current!,
    })
    engineRef.current = engine
    engine.setInfinite(currentInfinite)

    engine.onBeforeEdit = rememberEdit
    engine.onChange = () => {
      flushCurrentPage()
      markDirty()
      setPageVersion((v) => v + 1)
    }
    engine.onStats = (value) => {
      if (debugRef.current) setStats(value)
    }
    engine.onSelection = handleSelection

    engine.start()
    engine.setAccentColor(prefs.themeColor)
    engine.setPenOnly(prefs.penOnly)
    engine.setTool(tool)
    engine.setEraserRadius(eraserRadius)
    engine.setBarrelEraser(barrelEraser)
    engine.setZoom(zoom)
    for (const [name, style] of Object.entries(toolStyles)) engine.setToolStyle(name as StrokeTool, style)
    const page = pagesRef.current[pageIndexRef.current]
    engine.loadStrokes(page.strokes, page.width, page.height)

    const uninstall = installNavigation(scrollRef.current!, engine, {
      activate(index, event) {
        if (index === pageIndexRef.current || !pagesRef.current[index]) return
        flushSync(() => goToPage(index))
        engine.pointerDown(event)
      },
      move: moveView,
      append: addPage,
    })

    if (import.meta.env.DEV) {
      ;(window as unknown as { __mathnoteEngine?: InkEngine }).__mathnoteEngine = engine
    }

    return () => {
      uninstall()
      engine.dispose()
      engineRef.current = null
    }
  }, [currentInfinite])

  useEffect(() => {
    engineRef.current?.setTool(tool)
  }, [tool])

  useEffect(() => {
    const engine = engineRef.current
    if (!engine) return
    for (const [name, style] of Object.entries(toolStyles)) {
      engine.setToolStyle(name as StrokeTool, style)
    }
  }, [toolStyles])

  useEffect(() => {
    engineRef.current?.setEraserRadius(eraserRadius)
  }, [eraserRadius])

  useEffect(() => {
    engineRef.current?.setBarrelEraser(barrelEraser)
  }, [barrelEraser])

  useEffect(() => {
    engineRef.current?.setPenOnly(prefs.penOnly)
  }, [prefs.penOnly])

  useLayoutEffect(() => {
    engineRef.current?.setZoom(zoom)
  }, [zoom])

  useLayoutEffect(() => {
    engineRef.current?.updateViewport()
  }, [pageIndex, pageVersion, revealTick])

  useEffect(() => {
    if (view !== 'editor') return
    const frame = requestAnimationFrame(() => {
      engineRef.current?.resize()
      if (!userZoomedRef.current) fitWorkspace()
      requestReveal(
        pageIndexRef.current,
        pagesRef.current[pageIndexRef.current]?.infinite,
      )
    })
    return () => cancelAnimationFrame(frame)
  }, [view])

  useEffect(() => {
    const workspace = workspaceRef.current
    if (!workspace) return

    // Resize the drawing surface during a drag, then refit when motion stops.
    let frame = 0
    let timer = 0
    function refit() {
      if (viewRef.current !== 'editor' || userZoomedRef.current) return
      if (engineRef.current?.isInteracting()) timer = window.setTimeout(refit, 120)
      else fitWorkspace(true)
    }
    const observer = new ResizeObserver(() => {
      cancelAnimationFrame(frame)
      frame = requestAnimationFrame(() => engineRef.current?.updateViewport())
      window.clearTimeout(timer)
      timer = window.setTimeout(refit, 120)
    })
    observer.observe(workspace)

    return () => {
      observer.disconnect()
      cancelAnimationFrame(frame)
      window.clearTimeout(timer)
    }
  }, [])

  // Ctrl/⌘ + 滚轮缩放，保持鼠标下的文档坐标不动
  useEffect(() => {
    const scroll = scrollRef.current
    if (!scroll) return

    const onWheel = (event: WheelEvent) => {
      const engine = engineRef.current
      if (!engine) return
      if (engine.isInteracting()) {
        event.preventDefault()
        return
      }
      if (!event.ctrlKey && !event.metaKey) {
        // Some platforms already translate Shift+wheel into a horizontal delta.
        if (event.shiftKey && !event.deltaX && event.deltaY) {
          event.preventDefault()
          const unit = event.deltaMode === WheelEvent.DOM_DELTA_PAGE ? scroll.clientWidth
            : event.deltaMode === WheelEvent.DOM_DELTA_LINE ? 16 : 1
          moveView({ x: event.deltaY * unit, y: 0 }, { x: 0, y: 0 }, zoomRef.current)
          return
        }
        if (event.deltaX) userZoomedRef.current = true
        if (engine.isInfinite()) {
          event.preventDefault()
          engine.panBy(event.deltaX, event.deltaY)
        }
        return
      }
      event.preventDefault()
      const point = { x: event.clientX, y: event.clientY }
      const factor = Math.exp(-event.deltaY * 0.0015)
      moveView(point, point, Math.round(zoomRef.current * factor * 1000) / 1000)
    }

    scroll.addEventListener('wheel', onWheel, { passive: false })
    return () => scroll.removeEventListener('wheel', onWheel)
  }, [currentInfinite])

  // 连续滚动：视口中心落到哪一页，就把哪一页设为活动页
  function handleScroll() {
    const scroll = scrollRef.current
    if (!scroll) return
    engineRef.current?.updateViewport()
    if (scroll.scrollTop === revealedTop.current || engineRef.current?.isInteracting()) return
    revealedTop.current = undefined

    const layout = pageLayoutRef.current
    const center = scroll.scrollTop + scroll.clientHeight / 2
    const best = nearestPage(layout.items, center)
    if (best !== pageIndexRef.current) goToPage(best)
  }

  useEffect(() => {
    if (view !== 'editor') return
    const page = pagesRef.current[pageIndexRef.current]
    if (!page?.infinite) return
    userZoomedRef.current = false
    setZoom(1)
    engineRef.current?.resetInfiniteView()
  }, [view, pageIndex])

  useEffect(() => () => window.clearTimeout(noticeTimerRef.current), [])

  // ------------------------------------------------------------------ 窗口

  useEffect(() => {
    const controls = backend()?.windowControls
    if (!controls) return
    controls.isMaximized().then(setMaximized).catch(() => {})
    return controls.onMaximizeChange(setMaximized)
  }, [])

  useEffect(() => {
    backend()?.setDocumentDirty(dirty)
  }, [dirty])

  // ------------------------------------------------------------------ 设置

  useEffect(() => {
    backend()
      ?.getSettings()
      .then(setSettings)
      .catch(() => {})
  }, [])

  async function saveSettings(next: AiSettings, animations: boolean) {
    setSettings(next)
    setPrefs((prev) =>
      prev.animations === animations ? prev : { ...prev, animations },
    )
    setSettingsOpen(false)
    try {
      await backend()?.setSettings(next)
    } catch {
      showNotice('设置只在本次运行中生效，请检查本机密钥存储权限')
    }
  }

  // ------------------------------------------------------------- 文档保存/打开

  async function saveDocument(saveAs = false): Promise<boolean> {
    if (saving.current) return false
    saving.current = true
    const start = revision.current
    const id = documentId.current
    try {
      flushCurrentPage()
      const usedPdfIds = new Set(
        pagesRef.current
          .map((page) => page.background?.pdfId)
          .filter((id): id is string => Boolean(id)),
      )
      const pdfs = [...pdfMapRef.current.values()].filter((pdf) => usedPdfIds.has(pdf.id))
      const data = packNotebook({
        name: docNameRef.current,
        currentPage: pageIndexRef.current,
        orientation: orientationRef.current,
        paper: paperRef.current,
        pages: pagesRef.current,
        pdfs,
      })

      const api = backend()
      if (api) {
        const result = await api.saveDocument({
          data,
          filePath: saveAs ? null : filePathRef.current,
          suggestedName: docNameRef.current,
        })
        if (!result || documentId.current !== id) return false
        filePathRef.current = result.path
        const savedName = result.name.replace(/\.mnote$/i, '')
        setDocName(savedName)
        recordRecent(
          result.path,
          savedName,
          pagesRef.current.length,
          orientationRef.current,
        )
      } else {
        const copy = data.slice()
        const blob = new Blob([copy.buffer as ArrayBuffer], { type: 'application/zip' })
        const url = URL.createObjectURL(blob)
        const link = document.createElement('a')
        link.href = url
        link.download = `${docNameRef.current || '未命名笔记'}.mnote`
        link.click()
        window.setTimeout(() => URL.revokeObjectURL(url), 1000)
      }

      if (revision.current !== start) {
        showNotice('已保存上一版本，还有新修改待保存')
        return false
      }
      markSaved()
      showNotice('笔记已保存')
      return true
    } catch (error) {
      console.error('保存笔记失败', error)
      showNotice(`保存失败：${error instanceof Error ? error.message : String(error)}`)
      return false
    } finally {
      saving.current = false
    }
  }

  async function confirmDiscardIfNeeded(): Promise<boolean> {
    if (!dirtyRef.current) return true
    const api = backend()
    if (api) return api.confirmDiscard()
    return window.confirm('当前笔记有未保存的修改，继续操作会丢弃这些修改。')
  }

  async function loadNotebook(data: Uint8Array, filePath: string | null) {
    const id = documentId.current
    const start = revision.current
    setImporting(true)
    try {
      const notebook = await unpackNotebook(data)
      if (id !== documentId.current || start !== revision.current) {
        notebook.pdfs.forEach(releasePdf)
        return showNotice('当前笔记有新修改，请重新打开文件')
      }
      beginDocument(notebook.paper)
      pagesRef.current = notebook.pages
      pdfMapRef.current = new Map(notebook.pdfs.map((pdf) => [pdf.id, pdf] as const))

      const page = pagesRef.current[notebook.currentPage]
      engineRef.current?.loadStrokes(page.strokes, page.width, page.height)
      filePathRef.current = filePath
      orientationRef.current = notebook.orientation
      userZoomedRef.current = false
      setPageIndex(notebook.currentPage)
      setDocName(notebook.name)
      setView('editor')
      markSaved()
      setPageVersion((v) => v + 1)
      if (filePath) {
        recordRecent(filePath, notebook.name, notebook.pages.length, notebook.orientation)
      }
      refitSoon()
      showNotice(`已打开 ${notebook.pages.length} 页笔记`)
    } catch (error) {
      console.error('打开笔记失败', error)
      showNotice(`打开失败：${error instanceof Error ? error.message : String(error)}`)
    } finally {
      setImporting(false)
    }
  }

  async function openDocument() {
    const api = backend()
    if (!api) {
      documentInputRef.current?.click()
      return
    }

    try {
      const result = await api.openDocument()
      if (!result) return
      if (!(await confirmDiscardIfNeeded())) return
      await loadNotebook(new Uint8Array(result.data), result.path)
    } catch (error) {
      console.error('打开笔记失败', error)
      showNotice('无法打开笔记文件')
    }
  }

  async function openRecent(path: string) {
    if (!(await confirmDiscardIfNeeded())) return
    const api = backend()
    if (!api) return

    try {
      const result = await api.openDocumentPath(path)
      if (!result) {
        showNotice('找不到这个笔记文件')
        return
      }
      await loadNotebook(new Uint8Array(result.data), result.path)
    } catch (error) {
      console.error('打开最近笔记失败', error)
      showNotice('无法打开最近笔记，文件可能已被移动')
    }
  }

  function goHome() {
    flushCurrentPage()
    if (dirtyRef.current) setLeaveOpen(true)
    else enterHome()
  }

  function enterHome() {
    beginDocument('plain')
    const page = createPageForMode(orientationRef.current)
    pagesRef.current = [page]
    engineRef.current?.loadStrokes(page.strokes, page.width, page.height)
    filePathRef.current = null
    userZoomedRef.current = false
    setPageIndex(0)
    setDocName('未命名笔记')
    setLeaveOpen(false)
    markSaved()
    setPageVersion((v) => v + 1)
    setView('home')
  }

  async function leaveAndSave() {
    if (await saveDocument()) enterHome()
  }

  function leaveAndDiscard() {
    enterHome()
  }

  async function newDocument(mode: PaperMode = orientationRef.current) {
    if (!(await confirmDiscardIfNeeded())) return

    beginDocument(readPaper(undefined, mode))
    const page = createPageForMode(mode)
    pagesRef.current = [page]
    engineRef.current?.loadStrokes(page.strokes, page.width, page.height)
    filePathRef.current = null
    orientationRef.current = mode
    userZoomedRef.current = false
    setPageIndex(0)
    setDocName('未命名笔记')
    setView('editor')
    markSaved()
    setPageVersion((v) => v + 1)
    refitSoon()
  }

  // --------------------------------------------------------------- PDF 导入

  async function importPdf(data: Uint8Array, name: string) {
    const id = documentId.current
    let source: PdfSource | undefined
    setImporting(true)
    try {
      source = await loadPdf(data, name)

      const imported: PageData[] = []
      for (let pageNumber = 1; pageNumber <= source.document.numPages; pageNumber++) {
        const pageSize = await getPdfPageSize(source.document, pageNumber)
        if (id !== documentId.current) return
        imported.push(
          createPage(pageSize.width, pageSize.height, {
            type: 'pdf',
            pdfId: source.id,
            pageNumber,
          }),
        )
      }

      flushCurrentPage()
      const fromHome = viewRef.current === 'home'
      const pristine = fromHome || (
        !dirtyRef.current && !filePathRef.current &&
        pagesRef.current.length === 1 &&
        pagesRef.current[0].strokes.length === 0 &&
        !pagesRef.current[0].background)

      let target: number
      if (fromHome) beginDocument('plain')
      else rememberEdit()
      pdfMapRef.current.set(source.id, source)
      source = undefined
      if (pristine) {
        pagesRef.current = imported
        target = 0
        orientationRef.current = paperModeForPages(imported)
        setDocName(name.replace(/\.pdf$/i, ''))
      } else {
        target = pagesRef.current.length
        pagesRef.current.push(...imported)
      }

      const page = pagesRef.current[target]
      engineRef.current?.loadStrokes(page.strokes, page.width, page.height)
      userZoomedRef.current = false
      setPageIndex(target)
      setView('editor')
      setPageVersion((v) => v + 1)
      markDirty()
      refitSoon()
      showNotice(`已导入 ${imported.length} 页 PDF`)
    } catch (error) {
      console.error('PDF 导入失败', error)
      showNotice(`PDF 导入失败：${error instanceof Error ? error.message : String(error)}`)
    } finally {
      if (source) releasePdf(source)
      setImporting(false)
    }
  }

  async function openPdf() {
    if (viewRef.current === 'editor' && pagesRef.current[pageIndexRef.current].infinite) {
      showNotice('请在笔记库或分页笔记中导入 PDF')
      return
    }
    const api = backend()
    if (!api) {
      fileInputRef.current?.click()
      return
    }

    try {
      const result = await api.openPdf()
      if (result) await importPdf(new Uint8Array(result.data), result.name)
    } catch (error) {
      console.error('打开 PDF 失败', error)
      showNotice(error instanceof Error && error.message.includes('200 MB') ? 'PDF 文件不能超过 200 MB' : '无法打开 PDF 文件')
    }
  }

  // ------------------------------------------------------------------ 翻页

  function openJump() {
    if (pagesRef.current[pageIndexRef.current]?.infinite) return
    setJumpDraft(String(pageIndexRef.current + 1))
    setJumpInvalid(false)
    setJumpOpen(true)
  }

  function submitJump() {
    const text = jumpDraft.trim()
    const total = pagesRef.current.length
    if (!/^\d+$/.test(text) || Number(text) < 1 || Number(text) > total) {
      setJumpInvalid(true)
      return
    }
    goToPage(Number(text) - 1, true)
    setJumpOpen(false)
  }

  useEffect(() => {
    if (!jumpOpen) return
    const input = document.getElementById('page-jump-input') as HTMLInputElement | null
    input?.focus()
    input?.select()
  }, [jumpOpen])

  function goToPage(index: number, scrollTo = false) {
    if (index < 0 || index >= pagesRef.current.length) return

    if (scrollTo) requestReveal(index, true)

    if (index === pageIndexRef.current) return
    // The engine writes through on every completed edit. Merely scrolling
    // across a sheet must leave its PDF, ink and thumbnail identities intact.
    const page = pagesRef.current[index]
    engineRef.current?.loadStrokes(page.strokes, page.width, page.height)
    setPageIndex(index)
  }

  function addPage() {
    if (viewRef.current !== 'editor' || pagesRef.current[pageIndexRef.current].infinite) return
    flushCurrentPage()
    rememberEdit()
    pagesRef.current.push(createPageForMode(orientationRef.current))
    const index = pagesRef.current.length - 1
    const page = pagesRef.current[index]
    engineRef.current?.loadStrokes(page.strokes, page.width, page.height)
    setPageIndex(index)
    setPageVersion((v) => v + 1)
    markDirty()
    requestReveal(index, page.infinite)
  }

  function deletePage(index: number) {
    const pages = pagesRef.current
    if (pages.length <= 1) return

    flushCurrentPage()
    rememberEdit()
    const current = pageIndexRef.current
    pages.splice(index, 1)

    let next = current
    if (index === current) next = Math.min(index, pages.length - 1)
    else if (index < current) next = current - 1

    const page = pages[next]
    engineRef.current?.loadStrokes(page.strokes, page.width, page.height)
    setPageIndex(next)
    setPageVersion((v) => v + 1)
    markDirty()
    requestReveal(next, page.infinite)
  }

  // ------------------------------------------------------------------ 快捷键

  useEffect(() => {
    const onKey = (event: KeyboardEvent) => {
      const target = event.target as HTMLElement | null
      if (event.defaultPrevented || event.isComposing || settingsOpen || themeOpen || leaveOpen) return
      if (viewRef.current === 'editor' && event.altKey && !event.ctrlKey && !event.metaKey) {
        const destination = { Digit1: 'notes', Digit2: 'main', Digit3: 'side' } as const
        const focus = destination[event.code as keyof typeof destination]
        if (focus) {
          event.preventDefault()
          if (focus === 'notes' && !aiOpen) return
          panorama.show(focus)
          if (target?.closest('.chat-pane')) target.blur()
          return
        }
      }
      if (target?.closest('textarea, input:not(.view-slider), select, [contenteditable="true"]')) return

      if (viewRef.current === 'home') {
        if ((event.ctrlKey || event.metaKey) && event.key.toLowerCase() === 'o') {
          event.preventDefault()
          void openDocument()
        }
        return
      }

      if (event.ctrlKey || event.metaKey) {
        const key = event.key.toLowerCase()
        if (key === 's') {
          event.preventDefault()
          void saveDocument(event.shiftKey)
          return
        }
        if (key === 'o') {
          event.preventDefault()
          void openDocument()
          return
        }
        if (key === 'g') {
          event.preventDefault()
          openJump()
          return
        }
        if (key === 'n') {
          event.preventDefault()
          void newDocument()
          return
        }
        if (key === 'z' || key === 'y') {
          event.preventDefault()
          restoreEdit(key === 'y' || event.shiftKey ? 'redo' : 'undo')
          return
        }
        if (key === '=' || key === '+' || key === '-' || key === '0') {
          event.preventDefault()
          if (key === '0') fit(false)
          else setManualZoom(zoomRef.current * (key === '-' ? 0.8 : 1.25))
          return
        }
        return
      }
      if (event.altKey) return

      const key = event.key.toLowerCase()
      const shortcuts: Record<string, Tool> = {
        p: 'pen', b: 'ballpoint', f: 'fountain', h: 'highlighter', e: 'eraser', s: 'select', l: 'lasso',
      }
      if (!event.repeat && shortcuts[key]) chooseTool(shortcuts[key])
      if (key === 'escape' && ['lasso', 'select'].includes(engineRef.current?.getTool() ?? '')) {
        setTool(previousTool.current)
      }
    }

    window.addEventListener('keydown', onKey)
    return () => window.removeEventListener('keydown', onKey)
  }, [aiOpen, settingsOpen, themeOpen, leaveOpen])

  const pageCount = pagesRef.current.length
  const currentPage = pagesRef.current[pageIndex] ?? pagesRef.current[0]
  const activeLayout = pageLayout.items[pageIndex] ?? pageLayout.items[0]
  const { first, last } = nearbyPages(pageLayout.items, pageIndex, window.innerHeight + 320)
  const platform = backend()?.platform ?? 'browser'

  // Zooming the sheet and sliding the strip never change the thumbnails.
  const sidebar = useMemo(() => !currentInfinite && (
    <PageSidebar pages={pagesRef.current} paper={paper} current={pageIndex}
      hidden={!sidebarOpen} getPdf={getPdfForPage}
      onSelect={index => {
        if (aiOpen) panorama.show('notes')
        goToPage(index, true)
      }}
      onAdd={addPage}
      onDelete={deletePage}
    />
  ), [currentInfinite, pageVersion, pageIndex, paper, sidebarOpen, aiOpen])

  return (
    <div
      className={`app ${maximized ? 'maximized' : ''} ${
        prefs.animations ? '' : 'no-animations'
      } platform-${platform}`}
    >
      <TitleBar
        mode={view}
        docName={docName}
        dirty={dirty}
        importing={importing}
        infinite={!!currentPage.infinite}
        sidebarOpen={sidebarOpen && !currentPage.infinite}
        onToggleSidebar={() => {
          if (!sidebarOpen && aiOpen) panorama.show('notes')
          setSidebarOpen(v => !v)
        }}
        onGoHome={goHome}
        onNewDocument={() => void newDocument()}
        onOpenDocument={() => void openDocument()}
        onSaveDocument={() => void saveDocument()}
        onOpenPdf={() => void openPdf()}
        panorama={panorama}
        onToggleAi={toggleAi}
        onToggleFocus={currentPage.infinite ? toggleAi : toggleFocus}
        paper={paper}
        onPaperChange={changePaper}
        onFit={fit}
        zoom={zoom}
        onZoom={setManualZoom}
        tools={
          <Toolbar
            tool={tool}
            onToolChange={chooseTool}
            forSide={selectionTarget.current === 'side'}
            styles={toolStyles}
            onStyleChange={(name, patch) =>
              setPrefs(prev => ({
                ...prev,
                brushes: {
                  ...prev.brushes,
                  [name]: { ...prev.brushes[name], ...patch },
                },
              }))
            }
            eraserRadius={eraserRadius}
            onEraserRadiusChange={setEraserRadius}
            barrelEraser={barrelEraser}
            onBarrelEraserChange={setBarrelEraser}
            penOnly={prefs.penOnly}
            onPenOnlyChange={enabled => setPrefs(prev => ({ ...prev, penOnly: enabled }))}
            canUndo={!!history.current.undo.length}
            canRedo={!!history.current.redo.length}
            onUndo={() => restoreEdit('undo')}
            onRedo={() => restoreEdit('redo')}
          />
        }
        onClear={() => {
          if (window.confirm('清空本页的全部笔迹？可用撤销恢复。')) engineRef.current?.clear()
        }}
        onOpenSettings={view === 'editor' ? study.openSettings : () => setSettingsOpen(true)}
        onJumpPage={openJump}
        onOpenAppearance={() => setThemeOpen(true)}
        debug={debug}
        onToggleDebug={() => setDebug((v) => !v)}
      />

      <div className={`app-body ${view === 'home' ? 'is-hidden' : ''}`}>
        {sidebar}

        <PanoramaWorkspace view={panorama} main={study.main} side={study.side}>
        <main className="workspace" ref={workspaceRef}>
          {currentPage.infinite ? (
            <div className="pages-scroll infinite-scroll" ref={scrollRef}>
              <div className="infinite-stage">
                <div id="page" ref={pageRef} className={`infinite paper-${paper}`}>
                  <canvas ref={committedRef} />
                  <canvas ref={liveRef} />
                  <canvas ref={overlayRef} className="overlay" />
                </div>
              </div>
            </div>
          ) : (
            <div className="pages-scroll" ref={scrollRef} onScroll={handleScroll}>
              <div
                className="pages-stack"
                style={{ width: pageLayout.width, height: pageLayout.height, '--page-zoom': zoom } as React.CSSProperties}
              >
                {pagesRef.current.slice(first, last + 1).map((page, row) => {
                  const index = first + row
                  return (
                    <PageSheet
                      key={page.id}
                      index={index}
                      frame={pageLayout.items[index]}
                      active={index === pageIndex}
                      page={page}
                      paper={paper}
                      pdf={getPdfForPage(page)}
                      zoom={zoom}
                    />
                  )
                })}

                <div
                  id="page"
                  ref={pageRef}
                  style={activeLayout}
                >
                  <canvas ref={committedRef} />
                  <canvas ref={liveRef} />
                  <canvas ref={overlayRef} className="overlay" />
                </div>

                <button
                  className="add-page-inline"
                  style={{
                    top:
                      (pageLayout.items[pageLayout.items.length - 1]?.top ?? 0) +
                      (pageLayout.items[pageLayout.items.length - 1]?.height ?? 0) +
                      10,
                  }}
                  onClick={addPage}
                  title="在笔记末尾添加一页"
                >
                  <Plus size={16} />
                  添加页面
                </button>
              </div>
            </div>
          )}

          <div className="pull-hint" hidden />
          {jumpOpen && !currentPage.infinite && view === 'editor' && (
            <form
              className="page-jump"
              onSubmit={event => {
                event.preventDefault()
                submitJump()
              }}
              onKeyDown={event => {
                if (event.key === 'Escape') {
                  event.preventDefault()
                  event.stopPropagation()
                  setJumpOpen(false)
                }
              }}
            >
              <div className="page-jump-head">
                <span>跳转到页码</span>
                <button type="button" onClick={() => setJumpOpen(false)} title="关闭跳转">×</button>
              </div>
              <div className="page-jump-row">
                <input
                  id="page-jump-input"
                  type="text"
                  inputMode="numeric"
                  aria-label="目标页码"
                  value={jumpDraft}
                  onChange={event => {
                    setJumpDraft(event.target.value)
                    setJumpInvalid(false)
                  }}
                />
                <span>共 {pageCount} 页</span>
              </div>
              {jumpInvalid && <p className="page-jump-error">请输入 1 到 {pageCount} 之间的整数页码</p>}
              <div className="page-jump-actions">
                <button type="button" onClick={() => setJumpOpen(false)}>取消</button>
                <button type="submit" className="primary">跳转</button>
              </div>
            </form>
          )}
          <div className="statusbar">
            {!currentPage.infinite && (
              <div className="page-nav">
                <button
                  disabled={pageIndex === 0}
                  title="上一页"
                  onClick={() => goToPage(pageIndex - 1, true)}
                >
                  <ChevronLeft size={14} />
                </button>
                <button className="page-jump-label" type="button" title="跳转到指定页" onClick={openJump}>
                  {pageIndex + 1} / {pageCount}
                </button>
                <button
                  disabled={pageIndex >= pageCount - 1}
                  title="下一页"
                  onClick={() => goToPage(pageIndex + 1, true)}
                >
                  <ChevronRight size={14} />
                </button>
              </div>
            )}
            <div className="zoom-controls">
              <button title="缩小" disabled={zoom <= MIN_ZOOM} onClick={() => setManualZoom(zoom / 1.25)}>
                <ZoomOut size={14} />
              </button>
              <button
                className="zoom-value"
                title="Ctrl+滚轮缩放 · 点击适应工作区宽度"
                onClick={() => fit(false)}
              >
                {Math.round(zoom * 100)}%
              </button>
              <button title="放大" disabled={zoom >= MAX_ZOOM} onClick={() => setManualZoom(zoom * 1.25)}>
                <ZoomIn size={14} />
              </button>
            </div>
          </div>

          {debug && <Hud stats={stats} />}
        </main>
        </PanoramaWorkspace>
      </div>

      {view === 'home' && (
        <HomeScreen
          recents={prefs.recents}
          onStar={path => setPrefs(prev => ({
            ...prev,
            recents: prev.recents.map(doc => doc.path === path ? {...doc, starred: !doc.starred} : doc),
          }))}
          onCreate={(mode) => void newDocument(mode)}
          onOpenRecent={(path) => void openRecent(path)}
          onRemoveRecent={(path) =>
            setPrefs((prev) => ({ ...prev, recents: removeRecent(prev.recents, path) }))
          }
          onOpenFile={() => void openDocument()}
          onImportPdf={() => void openPdf()}
          importing={importing}
        />
      )}

      <input
        ref={fileInputRef}
        type="file"
        accept="application/pdf,.pdf"
        hidden
        onChange={(event) => {
          const file = event.target.files?.[0]
          if (file) {
            void file.arrayBuffer().then((buffer) => importPdf(new Uint8Array(buffer), file.name))
          }
          event.target.value = ''
        }}
      />

      <input
        ref={documentInputRef}
        type="file"
        accept=".mnote,application/zip"
        hidden
        onChange={(event) => {
          const file = event.target.files?.[0]
          if (file) {
            void file.arrayBuffer().then(async (buffer) => {
              if (await confirmDiscardIfNeeded()) {
                await loadNotebook(new Uint8Array(buffer), null)
              }
            })
          }
          event.target.value = ''
        }}
      />

      {notice && <div className="toast" role="status">{notice}</div>}
      <Presence open={settingsOpen} duration={prefs.animations ? 180 : 0}>
        <SettingsDialog
          initial={settings}
          animations={prefs.animations}
          onSave={saveSettings}
          onClose={() => setSettingsOpen(false)}
        />
      </Presence>

      <Presence open={themeOpen} duration={prefs.animations ? 180 : 0}>
        <AppearanceDialog
          themeColor={prefs.themeColor}
          onChange={(color) => setPrefs((prev) => ({ ...prev, themeColor: color }))}
          onClose={() => setThemeOpen(false)}
        />
      </Presence>

      <Presence open={leaveOpen} duration={prefs.animations ? 180 : 0}>
        <LeaveDialog
          onSave={leaveAndSave}
          onDiscard={leaveAndDiscard}
          onCancel={() => setLeaveOpen(false)}
        />
      </Presence>
    </div>
  )
}
