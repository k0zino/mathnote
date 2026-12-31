import { useState } from 'react'
import { FileUp, FolderOpen, Library, Search, Star, LayoutGrid, List, ArrowUpDown,
  Plus, X, Notebook, Clock3, SearchX } from 'lucide-react'
import type { PaperMode } from '../notebook'
import { formatRelativeTime, type RecentDocument } from '../preferences'
import { BookCover } from './BookCover'
import './library.css'

interface HomeScreenProps {
  recents: RecentDocument[]
  onStar: (path: string) => void
  onCreate: (orientation: PaperMode) => void
  onOpenRecent: (path: string) => void
  onRemoveRecent: (path: string) => void
  onOpenFile: () => void
  onImportPdf: () => void
  importing: boolean
}

const modes = ['portrait', 'landscape', 'infinite'] as const
const labels = { portrait: '竖版笔记', landscape: '横版笔记', infinite: '无边画布' }
const tabs = [['笔记库', Library], ['最近打开', Clock3], ['星标笔记', Star]] as const

export function HomeScreen(props: HomeScreenProps) {
  const [tab, changeTab] = useState(0)
  const [query, search] = useState('')
  const [gallery, setGallery] = useState(() => localStorage.getItem('library-view') !== 'list')
  const [alphabetical, setSort] = useState(false)
  const term = query.trim().toLowerCase()
  const results = props.recents.filter(doc => (tab !== 2 || doc.starred) &&
    doc.name.toLowerCase().includes(term))
  if (alphabetical) results.sort((a, b) => a.name.localeCompare(b.name, 'zh'))
  const home = tab === 0 && !term

  return <div className="home">
    <aside>
      <button className="create" onClick={() => props.onCreate('portrait')}><Plus />新建笔记</button>
      {tabs.map(([text, Icon], index) => <button key={text} aria-current={tab === index}
        onClick={() => { changeTab(index); search('') }}><Icon />{text}</button>)}
      <hr />
      <button onClick={props.onOpenFile}><FolderOpen />打开文件<kbd>{navigator.platform.includes('Mac') ? '⌘O' : 'Ctrl O'}</kbd></button>
      <button onClick={props.onImportPdf} disabled={props.importing}><FileUp />{props.importing ? '导入中…' : '导入 PDF'}</button>
    </aside>
    <main className="shelf">
      <div className="shelf-inner">
        <header>
          <h1>{tabs[tab][0]}</h1>
          <label><Search size={16} />
            <input type="search" placeholder="搜索笔记" aria-label="搜索笔记" value={query}
              onChange={e => search(e.target.value)} onKeyDown={e => {
                if (e.key === 'Enter' && !e.nativeEvent.isComposing && results.length === 1)
                  props.onOpenRecent(results[0].path)
              }}/>
          </label>
        </header>
        {home && <section className="book-shelf" aria-label="快速新建">
          {modes.map(mode => <button key={mode} className="template-card" data-mode={mode}
            onClick={() => props.onCreate(mode)}>
            <BookCover mode={mode} />
            <b>{labels[mode]}</b>
            <small>{mode === 'infinite' ? '自由延展' : `A4 · ${mode === 'portrait' ? '纵向' : '横向'}`}</small>
          </button>)}
          <button className="template-card" onClick={props.onImportPdf} disabled={props.importing}>
            <span className="pdf-stack"><span>PDF</span><FileUp size={20} /></span>
            <b>导入 PDF</b><small>在文档上批注</small>
          </button>
        </section>}
        <div className="shelf-controls">
          <h2>{term ? '搜索结果' : tab === 2 ? '已加星标' : '最近打开'}</h2>
          <button onClick={() => setSort(!alphabetical)} title="切换排序方式">
            <ArrowUpDown size={15} />{alphabetical ? '名称' : '最近打开'}</button>
          <div>{[LayoutGrid, List].map((Icon, i) => (
            <button key={i} title={i ? '列表视图' : '画廊视图'} aria-pressed={gallery === !i} onClick={() => {
              setGallery(!i); localStorage.setItem('library-view', i ? 'list' : 'gallery')
            }}><Icon size={16}/></button>
          ))}</div>
        </div>
        {results.length ? <ul className={gallery ? 'gallery' : 'file-list'}>
          {results.map(doc => <li key={doc.path}>
            <button className="open-recent" title={doc.path} onClick={() => props.onOpenRecent(doc.path)}>
              {gallery ? <BookCover mode={doc.orientation} /> : <Notebook size={20} />}
              <span><b>{doc.name}</b><small>{doc.pageCount} 页 · {formatRelativeTime(doc.updatedAt)}</small></span>
            </button>
            <button className="star-file" aria-pressed={!!doc.starred}
              title={doc.starred ? '取消星标' : '添加星标'} onClick={() => props.onStar(doc.path)}><Star size={16}/></button>
            <button className="remove-recent" title="移除记录，保留本地文件" onClick={() => {
              props.onRemoveRecent(doc.path)
            }}><X size={16}/></button>
          </li>)}
        </ul> : <div className="empty-shelf" role="status">
          {term ? <><SearchX/>没有匹配的笔记<button onClick={() => search('')}>清除搜索</button></> :
            tab === 2 ? <><Star/>点击笔记旁的星标，把常用笔记放在这里</> :
            <><Notebook/>打开或保存过的笔记会显示在这里<button onClick={props.onOpenFile}>打开本地笔记</button></>}
        </div>}
      </div>
    </main>
  </div>
}
