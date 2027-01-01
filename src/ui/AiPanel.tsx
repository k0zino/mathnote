import {
  ArrowDownRight, ArrowUpRight, Check, CircleHelp, CircleStop, Copy, Lasso, Lightbulb, ListChecks,
  RotateCcw, Send, Settings2, Sigma, Sparkles, Trash, X, ZoomIn, ZoomOut,
} from 'lucide-react'
import { lazy, Suspense, useEffect, useLayoutEffect, useRef, useState, type ReactNode } from 'react'
import { backend, SYSTEM_PROMPT, type AiSettings, type Attachment, type QuestionSource } from '../ipc'
import { resolveProvider } from '../providers'
import { questionSource, studyMessages, type StudyTurn } from '../study'

const Markdown = lazy(() => import('./Markdown'))

const PRESETS = [
  { icon: ListChecks, text: '分步讲解这道题' },
  { icon: Lightbulb, text: '只给提示，先不说答案' },
  { icon: Check, text: '检查我的推导，指出第一处错误' },
  { icon: Sigma, text: '把这段手写转成 LaTeX' },
]
const FOLLOW_UPS = [
  { icon: CircleHelp, text: '这一步为什么成立？' },
  { icon: RotateCcw, text: '换一种方法讲解' },
  { icon: Lightbulb, text: '举一个类似的例子' },
]

interface AiPanelProps {
  side: boolean
  settings: AiSettings
  settingsForm?: ReactNode
  clip?: Attachment
  capturing: boolean
  reference?: StudyTurn
  latest?: StudyTurn
  locate?: { id: string }
  onBranch?: (turn: StudyTurn) => void
  onLocate: (turn: StudyTurn) => void
  onRemoveReference: () => void
  onReveal: (source: QuestionSource) => void
  onRemove: () => void
  onSelect: () => void
  onBusy: (busy: boolean) => void
  onAnswer: (turn: StudyTurn) => void
  onClear: () => void
  onOpenSettings: () => void
  onFocus: () => void
  onClose: () => void
}

function ClipPreview({ clip, close }: { clip: Attachment; close: () => void }) {
  const [zoom, setZoom] = useState(1)
  return (
    <div className="clip-preview">
      <div className="ai-head">
        <strong>{clip.label}</strong>
        <div className="ai-actions">
          <button title="缩小选区" disabled={zoom === 1} onClick={() => setZoom(zoom - 0.5)}><ZoomOut size={16} /></button>
          <button title="放大选区" disabled={zoom === 5} onClick={() => setZoom(zoom + 0.5)}><ZoomIn size={16} /></button>
          <button title="完成" onClick={close}><Check size={17} /></button>
        </div>
      </div>
      <div className="clip-scroll">
        <img src={clip.dataUrl} alt={clip.label} style={{ width: `${zoom * 100}%` }}
          onDoubleClick={() => setZoom(zoom === 1 ? 2 : 1)} />
      </div>
    </div>
  )
}

/** Keep the two streams, histories and draft text local to their panes. Only
 * completed turns are available as a branch, never a live stream or a crop. */
export function AiPanel(props: AiPanelProps) {
  const { side, clip, reference, capturing, settings } = props
  const [turns, setTurns] = useState<StudyTurn[]>([])
  const [input, setInput] = useState('')
  const [pending, setPending] = useState<StudyTurn>()
  const [error, setError] = useState('')
  const [preview, setPreview] = useState(false)
  const [confirm, setConfirm] = useState(false)
  const [copiedId, setCopiedId] = useState('')
  const thread = useRef('')
  const request = useRef<{ cancel?: () => void } | null>(null)
  const scroll = useRef<HTMLDivElement>(null)
  const messages = useRef<HTMLDivElement>(null)
  const follow = useRef(true)
  const text = useRef<HTMLTextAreaElement>(null)
  const copiedTimer = useRef(0)
  const provider = resolveProvider(settings)
  const api = backend()
  const title = side ? '旁聊' : '主对话'

  useEffect(() => () => {
    window.clearTimeout(copiedTimer.current)
    const previous = request.current
    request.current = null
    previous?.cancel?.()
  }, [])

  useEffect(() => {
    setPreview(false)
    setConfirm(false)
    setError('')
  }, [reference, clip, settings])

  useLayoutEffect(() => {
    const list = scroll.current!
    const content = messages.current!
    let target = props.locate
    if (target) {
      setPreview(false)
      setConfirm(false)
      follow.current = false
    }
    // The list has no layout behind the crop preview or while the assistant
    // is closed. Consume the jump only once the requested row can be measured.
    function align() {
      if (!list.clientHeight || !content.childElementCount) return
      if (target) {
        const row = document.getElementById(`turn-${target.id}`)
        if (!row) return
        list.scrollTop = row.offsetTop - 16
        target = undefined
      } else if (follow.current) {
        list.scrollTop = list.scrollHeight
      }
    }
    // Streaming, lazy math typesetting and a divider drag can all reflow a
    // reply. Keep up only when the reader was already following the tail.
    const observer = new ResizeObserver(align)
    observer.observe(list)
    observer.observe(content)
    align()
    return () => observer.disconnect()
  }, [props.locate])

  function stop() {
    const active = request.current
    request.current = null
    active?.cancel?.()
    setPending(undefined)
    props.onBusy(false)
  }

  function clear() {
    stop()
    setTurns([])
    setInput('')
    setError('')
    setConfirm(false)
    thread.current = ''
    props.onClear()
  }

  function send() {
    if (request.current || capturing || !api || (!input.trim() && !clip)) return
    if (settings.provider !== 'codex' && !settings.apiKey &&
        !/^https?:\/\/(localhost|127\.0\.0\.1|\[::1\])(?::|\/|$)/i.test(settings.baseUrl)) {
      props.onOpenSettings()
      return
    }
    const question = input.trim() || '请分步讲解这道题。'
    const turn: StudyTurn = { id: crypto.randomUUID(), question, answer: '', source: questionSource(clip) }
    const active: { cancel?: () => void } = {}
    request.current = active
    thread.current ||= crypto.randomUUID()
    follow.current = true
    setPending(turn)
    setError('')
    props.onBusy(true)

    let answer = ''
    const finish = (message?: string, aborted = false) => {
      if (request.current !== active) return
      request.current = null
      props.onBusy(false)
      setPending(undefined)
      if (aborted) return
      if (message || !answer.trim()) {
        setError(message || '未收到可显示的回答，请检查模型设置。')
        return
      }
      const completed = { ...turn, answer }
      setTurns(previous => [...previous, completed])
      setInput('')
      props.onAnswer(completed)
    }
    try {
      active.cancel = api.chat({
        settings, sessionId: thread.current, system: SYSTEM_PROMPT,
        messages: studyMessages(turns, reference, question, clip),
      }, {
        onDelta: delta => {
          if (request.current !== active) return
          answer += delta
          setPending({ ...turn, answer })
        },
        onDone: () => finish(),
        onError: finish,
      })
    } catch {
      finish('无法连接到 AI 服务，请检查设置后重试。')
    }
  }

  async function copy(turn: StudyTurn) {
    try {
      await navigator.clipboard.writeText(turn.answer)
      setCopiedId(turn.id)
      window.clearTimeout(copiedTimer.current)
      copiedTimer.current = window.setTimeout(() => setCopiedId(''), 1500)
    } catch {
      setError('无法写入剪贴板，请选中文字后手动复制。')
    }
  }

  const context = reference ? '引用和最近 2 轮旁聊' : `最近 3 轮${side ? '旁聊' : '对话'}`
  const disclosure = clip ? `发送此选区、${context}` : `发送问题、${context}`
  const ready = !pending && !capturing && !!api && (!!input.trim() || !!clip)
  const canClear = !!(turns.length || input || clip || reference || pending)
  return (
    <aside className="ai-panel" aria-label={title} onFocusCapture={event => {
      if (event.target.matches('textarea, input, select, :focus-visible')) props.onFocus()
    }}>
      {props.settingsForm}
      {preview && clip && !props.settingsForm && <ClipPreview clip={clip} close={() => setPreview(false)} />}
      <div className="conversation" hidden={!!props.settingsForm || (preview && !!clip)}>
        <div className="ai-head">
          {confirm ? <>
            <strong>清空{title}？</strong>
            <div className="ai-actions confirm-clear">
              <button onClick={() => setConfirm(false)}>取消</button>
              <button onClick={clear}>清空</button>
            </div>
          </> : <>
            <div className="ai-title">
              {side ? <ArrowDownRight size={17} /> : <Sparkles size={17} />}
              {title}
            </div>
            <div className="ai-actions">
              <button title="AI 设置" disabled={!!pending} onClick={props.onOpenSettings}><Settings2 size={16} /></button>
              <button title={`清空${title}`} disabled={!canClear} onClick={() => setConfirm(true)}><Trash size={15} /></button>
              <button title={side ? '收起旁聊' : '关闭助手'} onClick={props.onClose}><X size={17} /></button>
            </div>
          </>}
        </div>
        <div className="ai-messages" ref={scroll} onScroll={event => {
          const el = event.currentTarget
          if (el.clientHeight) follow.current = el.scrollHeight - el.clientHeight - el.scrollTop < 32
        }}>
          {!turns.length && !pending && (
            <div className="ai-empty">
              <h3>{reference ? '想追问哪一步？' : clip ? '想先弄懂哪一步？' : side ? '单独聊一个问题' : '从一道题开始'}</h3>
              {clip || reference ? (
                <div className="presets">
                  {(reference ? FOLLOW_UPS : PRESETS).map(({ icon: Icon, text: prompt }) => (
                    <button key={prompt} aria-label={prompt} onClick={() => { setInput(prompt); text.current?.focus() }}>
                      <Icon size={16} />{prompt}
                    </button>
                  ))}
                </div>
              ) : <>
                <p>{side ? '从主对话引用一条回答，或在这里另起话题。旁聊内容只留在这里。'
                  : '在 PDF 或手写笔记上圈出题目，也可以直接输入问题。'}</p>
                {side && props.latest && <button className="study-link" onClick={() => props.onBranch?.(props.latest!)}>
                  <ArrowDownRight size={15} />引用主对话最新回答
                </button>}
                <button className="study-link" onClick={props.onSelect} disabled={capturing}>
                  <Lasso size={16} />圈选提问
                </button>
              </>}
            </div>
          )}
          <div className="study-turns" ref={messages}>
            {(pending ? [...turns, pending] : turns).map(turn => (
              <article className="study-turn" key={turn.id} id={`turn-${turn.id}`}>
                {turn.source && <button className="study-link source-link" title="回到题目"
                  onClick={() => props.onReveal(turn.source!)}>
                  {turn.source.label} <ArrowUpRight size={14} />
                </button>}
                <div className="msg user"><div className="msg-text">{turn.question}</div></div>
                {turn.answer ? (
                  <Suspense fallback={<div className="msg-text">{turn.answer}</div>}>
                    <Markdown>{turn.answer}</Markdown>
                  </Suspense>
                ) : <div className="typing" aria-label="正在思考"><span /><span /><span /></div>}
                {turn !== pending && (
                  <div className="turn-actions">
                    {!side && <button className="study-link" disabled={!props.onBranch} onClick={() => props.onBranch?.(turn)}>
                      <ArrowDownRight size={14} />在旁聊追问
                    </button>}
                    <button className="msg-copy" title="复制原文（含 LaTeX）" onClick={() => void copy(turn)}>
                      {copiedId === turn.id ? <Check size={13} /> : <Copy size={13} />}
                      {copiedId === turn.id ? '已复制' : '复制'}
                    </button>
                  </div>
                )}
              </article>
            ))}
          </div>
        </div>
        <div className="composer">
          {error && <div className="study-error" role="alert">
            <span>{error}</span><button onClick={send} disabled={!ready}>重试</button>
          </div>}
          {reference && <div className="context-row">
            <button className="context-source" title="查看原回答" onClick={() => props.onLocate(reference)}>
              引用主对话 · 查看原回答
              <Suspense fallback={<small>{reference.question}</small>}>
                <Markdown excerpt>{reference.answer}</Markdown>
              </Suspense>
            </button>
            <button className="tb-icon" title="移除引用" disabled={!!pending} onClick={props.onRemoveReference}><X size={15} /></button>
          </div>}
          {clip && <div className="context-row">
            <button title="预览选区" onClick={() => setPreview(true)}><img src={clip.dataUrl} alt="选区" /></button>
            <button className="context-source" onClick={() => props.onReveal(clip)}>{clip.label}<small>定位原页</small></button>
            <button className="tb-icon" title="移除选区" disabled={!!pending} onClick={props.onRemove}><X size={15} /></button>
          </div>}
          <textarea ref={text} value={input} rows={1} disabled={!!pending} aria-label={`输入${title}问题`}
            placeholder={side ? '输入旁聊问题…' : clip ? '这道题怎么做？' : '输入问题或追问…'}
            onChange={event => setInput(event.target.value)}
            onKeyDown={event => {
              if (event.key === 'Enter' && !event.shiftKey && !event.nativeEvent.isComposing) {
                event.preventDefault()
                send()
              }
            }} />
          <div className="composer-foot">
            <button className="tb-icon" title={side ? '为旁聊圈选' : '重新圈选'}
              disabled={!!pending || capturing} onClick={props.onSelect}><Lasso size={17} /></button>
            <button className="model-name" title={provider.label} onClick={props.onOpenSettings} disabled={!!pending}>
              {settings.model || '设置图像模型'}
            </button>
            {pending
              ? <button className="send stop" title="停止生成" onClick={stop}><CircleStop size={17} /></button>
              : <button className="send" title={side ? '发送旁聊' : '发送'} disabled={!ready} onClick={send}><Send size={15} /></button>}
          </div>
          <div className="study-disclosure" title="Enter 发送 · Shift+Enter 换行">
            {!api ? 'AI 需要在桌面应用中运行' : capturing ? '正在提取选区…' : disclosure}
          </div>
        </div>
      </div>
    </aside>
  )
}
