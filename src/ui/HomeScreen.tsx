import { useState } from 'react'
import { FileUp, FolderOpen, History, Notebook, Plus, Search, SearchX, X } from 'lucide-react'
import type { PaperMode } from '../notebook'
import { formatRelativeTime, type RecentDocument } from '../preferences'
import { PaperArt } from './PaperArt'
import './library.css'

interface HomeScreenProps {
  recents: RecentDocument[]
  onCreate: (orientation: PaperMode) => void
  onOpenRecent: (path: string) => void
  onRemoveRecent: (path: string) => void
  onOpenFile: () => void
  onImportPdf: () => void
  importing: boolean
}

const papers = {
  portrait: ['竖版笔记', 'A4 · 纵向'],
  landscape: ['横版笔记', 'A4 · 横向'],
  infinite: ['无边画布', '自由延展'],
}

export function HomeScreen(props: HomeScreenProps) {
  const [query, setQuery] = useState('')
  const term = query.trim().toLowerCase()
  const results = props.recents.filter(doc => doc.name.toLowerCase().includes(term))

  return (
    <main className="home">
      <div className="library">
        <header>
          <h1>笔记库</h1>
          <button className="home-action" onClick={props.onImportPdf} disabled={props.importing}>
            <FileUp size={17} />{props.importing ? '正在导入…' : '导入 PDF'}
          </button>
          <button className="home-action primary" onClick={props.onOpenFile} title="打开 .mnote 文件">
            <FolderOpen size={17} />打开笔记
          </button>
        </header>
        <h2><Plus size={19} />新建笔记</h2>
        <div className="template-grid">
          {(Object.keys(papers) as PaperMode[]).map(mode => (
            <button key={mode} className="template-card" data-mode={mode}
              onClick={() => props.onCreate(mode)}>
              <strong>{papers[mode][0]}</strong>
              <small>{papers[mode][1]}</small>
              <span><Plus size={19} /></span>
              <PaperArt mode={mode} />
            </button>
          ))}
        </div>
        <div className="recent-heading">
          <h2><History size={18} />最近打开</h2>
          {!!props.recents.length && (
            <label className="library-search">
              <Search size={16} />
              <input type="search" aria-label="搜索最近笔记" placeholder="搜索最近笔记"
                value={query} onChange={e => setQuery(e.target.value)}
                onKeyDown={e => {
                  if (e.key === 'Enter' && !e.nativeEvent.isComposing && results.length === 1)
                    props.onOpenRecent(results[0].path)
                }} />
            </label>
          )}
        </div>
        {results.length ? (
          <ul className="recent-list">
            {results.map(doc => (
              <li key={doc.path}>
                <button className="open-recent" onClick={() => props.onOpenRecent(doc.path)} title={doc.path}>
                  <Notebook size={20} />
                  <span><b>{doc.name}</b><small>{doc.path}</small></span>
                  <span>{papers[doc.orientation]?.[0]}</span>
                  <span>{doc.pageCount} 页</span>
                  <time>{formatRelativeTime(doc.updatedAt)}</time>
                </button>
                <button className="remove-recent" title="从最近列表移除，保留本地文件"
                  aria-label={`从最近列表移除 ${doc.name}`}
                  onClick={() => {
                    if (props.recents.length === 1) setQuery('')
                    props.onRemoveRecent(doc.path)
                  }}><X size={16} /></button>
              </li>
            ))}
          </ul>
        ) : (
          <div className="library-empty" role="status">
            {props.recents.length ? <>
              <SearchX size={32} />
              <b>没有匹配的笔记</b>
              <button onClick={() => setQuery('')}>清除搜索</button>
            </> : <>
              <svg width="112" height="78" viewBox="0 0 112 78" fill="none" aria-hidden="true">
                <ellipse cx="55" cy="69" rx="42" ry="4" fill="#e7edf8"/>
                <g stroke="#93a9d6" strokeWidth="1.6" strokeLinejoin="round">
                  <rect x="37" y="9" width="43" height="55" rx="5" fill="#e3ebff" transform="rotate(14 58 36)"/>
                  <g transform="rotate(-9 51 38)">
                    <rect x="29" y="11" width="43" height="55" rx="5" fill="white"/>
                    <path d="M38 11v55M26 22h6m-6 10h6m-6 10h6m-6 10h6M45 26h19M45 33h13" strokeLinecap="round"/>
                    <path d="M44 53q6-20 11-6t10-5" stroke="#537de1" strokeWidth="2"/>
                  </g>
                  <path d="M13 34h7m-3.5-3.5v7M90 19h11m-5.5-5.5v11M87 56h6m-3-3v6"/>
                </g>
              </svg>
              <b>还没有最近打开的笔记</b>
              <span>选择上方的纸张开始书写，或打开已有的 .mnote 文件</span>
            </>}
          </div>
        )}
      </div>
    </main>
  )
}
