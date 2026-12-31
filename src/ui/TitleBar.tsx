import { useRef } from 'react'
import {
  Bug,
  ChevronDown,
  Ellipsis,
  FilePlus,
  FileText,
  FolderOpen,
  ChevronLeft,
  Grid2x2,
  LoaderCircle,
  Maximize,
  Minimize,
  Sparkles,
  Palette,
  PanelLeft,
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
  aiOpen: boolean
  onToggleAi: () => void
  onToggleFocus: () => void
  grid: boolean
  onToggleGrid: () => void
  onClear: () => void
  onOpenSettings: () => void
  onOpenAppearance: () => void
  debug: boolean
  onToggleDebug: () => void
}

export function TitleBar(props: TitleBarProps) {
  const editor = props.mode === 'editor'
  const focused = !props.sidebarOpen && !props.aiOpen
  const fileMenu = useRef<HTMLDivElement>(null)
  const moreMenu = useRef<HTMLDivElement>(null)
  const shortcut = navigator.platform.includes('Mac') ? '⌘' : 'Ctrl+'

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
              <button onClick={props.onOpenPdf} disabled={props.importing}><FilePlus/>导入 PDF</button>
            </div>
          </> : <div className="brand">
            <img className="brand-logo" alt="" src="./favicon.svg" />
            <span>MathNote</span>
          </div>}
        </div>
        <div className="titlebar-right">
          {editor ? <>
            <button className="tb-icon" onClick={props.onSaveDocument} title="保存笔记">
              {props.importing ? <LoaderCircle className="spin" size={17} /> : <Save size={17}/>}
            </button>
            {!props.infinite && <button className={`tb-icon ${props.grid ? 'on' : ''}`}
              aria-pressed={props.grid} title="显示方格辅助线" onClick={props.onToggleGrid}>
              <Grid2x2 size={17} />
            </button>}
            <button className="tb-icon" onClick={props.onToggleFocus} title={focused ? '恢复侧栏' : '专注书写 · 收起侧栏'}>
              {focused ? <Minimize size={17}/> : <Maximize size={17}/>}
            </button>
            <button className={`tb-icon ai-trigger ${props.aiOpen ? 'on' : ''}`}
              onClick={props.onToggleAi} title="AI 助手"><Sparkles size={16}/> AI 助手</button>
            <button className="tb-icon" popoverTarget="more-actions" title="更多"><Ellipsis size={19}/></button>
            <div id="more-actions" className="title-menu" popover="auto" ref={moreMenu}
              onClick={() => moreMenu.current?.hidePopover()}>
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
