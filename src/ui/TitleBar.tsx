import { useRef, type ReactNode } from 'react'
import type { Paper } from '../notebook'
import { MIN_ZOOM, MAX_ZOOM } from '../ink/viewport'
import { PanoramaSlider, type WorkspaceView } from './PanoramaWorkspace'
import {
  ArrowDownRight,
  BookOpen,
  Bug,
  Check,
  ChevronDown,
  Columns2,
  Columns3,
  Ellipsis,
  FilePlus,
  FileText,
  FolderOpen,
  ChevronLeft,
  Grid2x2,
  LoaderCircle,
  Maximize,
  Minus,
  Minimize,
  Sparkles,
  Palette,
  PanelLeft,
  Plus,
  RotateCcw,
  Save,
  Settings,
  Trash2,
} from 'lucide-react'

interface TitleBarProps {
  mode: 'home' | 'editor'
  docName: string
  dirty: boolean
  importing: boolean
  sidebarOpen: boolean
  infinite: boolean
  onToggleSidebar: () => void
  onGoHome: () => void
  onNewDocument: () => void
  onOpenDocument: () => void
  onSaveDocument: () => void
  onOpenPdf: () => void
  panorama: WorkspaceView
  tools: ReactNode
  onToggleAi: () => void
  onToggleFocus: () => void
  paper: Paper
  onPaperChange: (paper: Paper) => void
  onFit: (wholePage: boolean) => void
  zoom: number
  onZoom: (scale: number) => void
  onClear: () => void
  onOpenSettings: () => void
  onJumpPage: () => void
  onOpenAppearance: () => void
  debug: boolean
  onToggleDebug: () => void
}

export function TitleBar(props: TitleBarProps) {
  const editor = props.mode === 'editor'
  const view = props.panorama
  const focused = !props.sidebarOpen && !view.state.open
  const fileMenu = useRef<HTMLDivElement>(null)
  const moreMenu = useRef<HTMLDivElement>(null)
  const paperMenu = useRef<HTMLDivElement>(null)
  const shortcut = navigator.platform.includes('Mac') ? '⌘' : 'Ctrl+'
  const alternate = navigator.platform.includes('Mac') ? '⌥' : 'Alt+'

  return (
    <header className={`titlebar ${editor ? '' : 'library-bar'}`}>
      <div className="titlebar-inner">
        <div className="titlebar-left">
          {editor ? <>
            <button className="tb-icon" onClick={props.onGoHome} title="返回笔记库">
              <ChevronLeft size={20} />
            </button>
            {!props.infinite && <button className={`tb-icon ${props.sidebarOpen ? 'on' : ''}`}
              onClick={props.onToggleSidebar} title="页面侧栏"><PanelLeft size={18} /></button>}
            {view.state.open && <PanoramaSlider view={view} />}
            <button className="doc-title" popoverTarget="file-actions" title="文件操作">
              <span>{props.docName}</span>
              {props.dirty && <i className="dirty-dot" title="有未保存的修改" />}
              <ChevronDown size={14} />
            </button>
            <div id="file-actions" className="title-menu" popover="auto" ref={fileMenu}
              onClick={() => fileMenu.current?.hidePopover()}>
              <button onClick={props.onNewDocument}><FileText/>新建笔记<kbd>{shortcut}N</kbd></button>
              <button onClick={props.onOpenDocument}><FolderOpen/>打开笔记<kbd>{shortcut}O</kbd></button>
              <button onClick={props.onSaveDocument}><Save/>保存笔记<kbd>{shortcut}S</kbd></button>
              {!props.infinite && <button onClick={props.onOpenPdf} disabled={props.importing}><FilePlus/>导入 PDF</button>}
            </div>
          </> : <div className="brand">
            <img className="brand-logo" alt="" src="./favicon.svg" />
            <span>MathNote</span>
          </div>}
        </div>
        {editor && <div className="titlebar-tools">{props.tools}</div>}
        <div className="titlebar-right">
          {editor ? <>
            <button className="tb-icon" onClick={props.onSaveDocument} title="保存笔记">
              {props.importing ? <LoaderCircle className="spin" size={17} /> : <Save size={17}/>}
            </button>
            <button className="tb-icon" title="纸张与缩放" popoverTarget="paper-actions">
              <Grid2x2 size={17} />
            </button>
            <div id="paper-actions" className="title-menu" popover="auto" ref={paperMenu}
              onClick={() => paperMenu.current?.hidePopover()}>
              {(['plain', 'grid', 'creamGrid', 'dots'] as const).map((kind, index) => (
                <button key={kind} aria-pressed={props.paper === kind} onClick={() => props.onPaperChange(kind)}>
                  <i className={`sample-paper paper-${kind}`} />{['白纸', '白色方格', '淡黄方格', '点阵纸'][index]}
                  {props.paper === kind && <Check size={15} />}
                </button>
              ))}
              <hr />
              <div className="paper-zoom" onClick={event => event.stopPropagation()}>
                <button title="缩小纸张" disabled={props.zoom <= MIN_ZOOM} onClick={() => props.onZoom(props.zoom / 1.25)}>
                  <Minus />
                </button>
                <output>{Math.round(props.zoom * 100)}%</output>
                <button title="放大纸张" disabled={props.zoom >= MAX_ZOOM} onClick={() => props.onZoom(props.zoom * 1.25)}>
                  <Plus />
                </button>
              </div>
              <button onClick={() => props.onFit(false)}>{props.infinite ? '回到笔迹中心' : '适宽书写'}</button>
              {!props.infinite && <button onClick={() => props.onFit(true)}>显示整页</button>}
            </div>
            <button className="tb-icon" onClick={props.onToggleFocus} title={focused ? '恢复侧栏' : '专注书写 · 收起侧栏'}>
              {focused ? <Minimize size={17}/> : <Maximize size={17}/>}
            </button>
            <button className={`tb-icon ai-trigger ${view.state.open ? 'on' : ''}`}
              aria-pressed={view.state.open} onClick={props.onToggleAi} title="AI 助手">
              <Sparkles size={16}/><span>AI 助手</span>
            </button>
            <button className="tb-icon" popoverTarget="more-actions" title="更多"><Ellipsis size={19}/></button>
            <div id="more-actions" className="title-menu" popover="auto" ref={moreMenu}
              onClick={() => moreMenu.current?.hidePopover()}>
              {view.state.open && <>
                {view.layout.canFit && <button onClick={view.toggleFit}>
                  {view.layout.fitted ? <Columns2 /> : <Columns3 />}
                  {view.layout.fitted ? '全景滚动' : '三栏同屏'}
                </button>}
                <button onClick={() => view.show('notes')}><BookOpen />回到笔记<kbd>{alternate}1</kbd></button>
                <button onClick={() => view.show('main')}><Sparkles />主对话<kbd>{alternate}2</kbd></button>
                <button onClick={() => view.show('side')}><ArrowDownRight />旁聊<kbd>{alternate}3</kbd></button>
                <button onClick={view.reset}><RotateCcw />恢复默认宽度</button>
                <hr />
              </>}
              <button onClick={props.onJumpPage} disabled={props.infinite}><BookOpen/>跳转到页码<kbd>{shortcut}G</kbd></button>
              <button onClick={props.onOpenAppearance}><Palette/>主题色</button>
              <button onClick={props.onOpenSettings}><Settings/>设置</button>
              <button onClick={props.onToggleDebug}><Bug/>{props.debug ? '隐藏' : '显示'}调试信息</button>
              <button className="clear-page" onClick={props.onClear}><Trash2/>清空本页笔迹</button>
            </div>
          </> : <>
            <button className="tb-icon" onClick={props.onOpenAppearance} title="主题色"><Palette size={18}/></button>
            <button className="tb-icon" onClick={props.onOpenSettings} title="设置"><Settings size={18}/></button>
          </>}
        </div>
      </div>
    </header>
  )
}
