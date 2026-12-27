import {
  ArrowRight,
  FilePlus,
  FileText,
  FolderOpen,
  House,
  Infinity as InfinityIcon,
  Palette,
  Settings,
  Sparkles,
  Trash,
} from 'lucide-react'
import { useRef } from 'react'
import type { PaperMode } from '../notebook'
import { formatRelativeTime, type RecentDocument } from '../preferences'

interface HomeScreenProps {
  recents: RecentDocument[]
  onCreate: (orientation: PaperMode) => void
  onOpenRecent: (path: string) => void
  onRemoveRecent: (path: string) => void
  onOpenFile: () => void
  onImportPdf: () => void
  onOpenTheme: () => void
  onOpenSettings: () => void
}

function orientationLabel(orientation: PaperMode): string {
  if (orientation === 'infinite') return '无边'
  return orientation === 'landscape' ? '横版' : '竖版'
}

export function HomeScreen(props: HomeScreenProps) {
  const mainRef = useRef<HTMLElement>(null)

  const scrollToTop = () => {
    mainRef.current?.scrollTo({ top: 0, behavior: 'smooth' })
  }

  return (
    <div className="home">
      <aside className="home-nav">
        <div className="home-nav-label">文件</div>
        <button className="active" onClick={scrollToTop}>
          <House size={15} />
          开始
        </button>
        <button onClick={props.onOpenFile}>
          <FolderOpen size={15} />
          打开 .mnote
        </button>
        <button onClick={props.onImportPdf}>
          <FilePlus size={15} />
          导入 PDF
        </button>

        <div className="home-nav-spacer" />

        <button onClick={props.onOpenTheme}>
          <Palette size={15} />
          主题色
        </button>
        <button onClick={props.onOpenSettings}>
          <Settings size={15} />
          设置
        </button>
      </aside>

      <main className="home-main" ref={mainRef}>
        <div className="home-main-inner">
          <header className="home-hero">
            <div className="home-title">
              <span className="home-eyebrow">
                <Sparkles size={12} />
                手写 · 圈选 · AI
              </span>
              <h1>开始新的推导</h1>
              <p>选择一种纸张开始书写，或从下面的最近文件继续。</p>
            </div>
            <div className="home-hero-actions">
              <button className="home-action primary" onClick={props.onOpenFile}>
                <FolderOpen size={15} />
                打开 .mnote
              </button>
              <button className="home-action" onClick={props.onImportPdf}>
                <FilePlus size={15} />
                导入 PDF
              </button>
            </div>
          </header>

          <div className="home-section-head">
            <h2>新建纸张</h2>
            <span>选好版式，马上动笔</span>
          </div>

          <div className="template-grid">
            <button
              className="template-card"
              data-mode="portrait"
              onClick={() => props.onCreate('portrait')}
              title="新建竖版 A4"
            >
              <span className="template-visual">
                <span className="template-paper portrait">
                  <span />
                </span>
              </span>
              <span className="template-meta">
                <strong>空白竖版</strong>
                <small>A4 纵向 · 820 × 1160</small>
              </span>
              <span className="template-cta">
                新建笔记
                <ArrowRight size={13} />
              </span>
            </button>

            <button
              className="template-card"
              data-mode="landscape"
              onClick={() => props.onCreate('landscape')}
              title="新建横版 A4"
            >
              <span className="template-visual">
                <span className="template-paper landscape">
                  <span />
                </span>
              </span>
              <span className="template-meta">
                <strong>空白横版</strong>
                <small>A4 横向 · 1160 × 820</small>
              </span>
              <span className="template-cta">
                新建笔记
                <ArrowRight size={13} />
              </span>
            </button>

            <button
              className="template-card"
              data-mode="infinite"
              onClick={() => props.onCreate('infinite')}
              title="新建无边画布"
            >
              <span className="template-visual">
                <span className="template-paper infinite">
                  <InfinityIcon size={24} />
                </span>
              </span>
              <span className="template-meta">
                <strong>无边画布</strong>
                <small>大画布 · 可滚动书写</small>
              </span>
              <span className="template-cta">
                新建笔记
                <ArrowRight size={13} />
              </span>
            </button>
          </div>

          <section className="recent-section">
            <div className="recent-section-head">
              <div className="recent-section-title">
                <h2>最近</h2>
                <span className="recent-count">{props.recents.length}</span>
              </div>
              <span className="recent-section-hint">
                {props.recents.length > 0 ? '继续上次的推导' : '还没有最近文件'}
              </span>
            </div>

            <div className="recent-table">
              <div className="recent-header">
                <span />
                <span>名称</span>
                <span>页数</span>
                <span>方向</span>
                <span>最近修改</span>
                <span />
              </div>

              {props.recents.length > 0 ? (
                props.recents.map((recent) => (
                  <div
                    key={recent.path}
                    className="recent-row"
                    role="button"
                    tabIndex={0}
                    onClick={() => props.onOpenRecent(recent.path)}
                    onKeyDown={(event) => {
                      if (event.key === 'Enter' || event.key === ' ') {
                        event.preventDefault()
                        props.onOpenRecent(recent.path)
                      }
                    }}
                  >
                    <div className="recent-doc-icon">
                      <FileText size={15} />
                    </div>
                    <div className="recent-name">
                      <b title={recent.name}>{recent.name}</b>
                      <small title={recent.path}>{recent.path}</small>
                    </div>
                    <span className="recent-col">{recent.pageCount} 页</span>
                    <span className="recent-col">{orientationLabel(recent.orientation)}</span>
                    <span className="recent-col">{formatRelativeTime(recent.updatedAt)}</span>
                    <button
                      className="recent-remove"
                      title="从最近列表中移除"
                      onClick={(event) => {
                        event.stopPropagation()
                        props.onRemoveRecent(recent.path)
                      }}
                    >
                      <Trash size={13} />
                    </button>
                  </div>
                ))
              ) : (
                <div className="recent-empty-row">
                  <span className="recent-empty-icon">
                    <FilePlus size={18} />
                  </span>
                  <div className="recent-empty-text">
                    <b>还没有最近文件</b>
                    <span>从上方选一种纸张新建一页，或打开已有的 .mnote。</span>
                  </div>
                </div>
              )}
            </div>
          </section>
        </div>
      </main>
    </div>
  )
}
