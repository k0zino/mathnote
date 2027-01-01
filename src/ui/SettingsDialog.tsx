import { useCallback, useEffect, useRef, useState, type FormEvent } from 'react'
import { X } from 'lucide-react'
import type { AiSettings, CodexLoginStart, CodexLoginState, CodexStatus } from '../ipc'
import { backend } from '../ipc'
import {
  PROVIDERS,
  PROVIDER_GROUPS,
  resolveProvider,
  settingsForProvider,
  visionLabel,
} from '../providers'

interface SettingsDialogProps {
  initial: AiSettings
  inline?: boolean
  animations: boolean
  onSave: (settings: AiSettings, animations: boolean) => void
  onClose: () => void
}

interface LoginSession extends CodexLoginStart {
  status: 'pending' | 'failed'
  error?: string | null
}

const PLAN_LABELS: Record<string, string> = {
  free: 'Free',
  plus: 'Plus',
  pro: 'Pro',
  team: 'Team',
  business: 'Business',
  enterprise: 'Enterprise',
  edu: 'Edu',
}

function planLabel(plan: string | undefined): string {
  if (!plan) return ''
  return PLAN_LABELS[plan.toLowerCase()] || plan.charAt(0).toUpperCase() + plan.slice(1)
}

function formatExpiry(timestamp: number | null | undefined): string {
  if (!timestamp) return ''
  return new Date(timestamp).toLocaleString('zh-CN', {
    month: 'numeric',
    day: 'numeric',
    hour: '2-digit',
    minute: '2-digit',
  })
}

function displayPath(file: string | undefined): string {
  if (!file) return '~/.codex/auth.json'
  const normalized = file.replace(/\\/g, '/')
  const marker = '/.codex/auth.json'
  if (normalized.endsWith(marker)) return `~${marker}`
  return file
}

function errorMessage(error: unknown): string {
  return error instanceof Error ? error.message : String(error)
}

export function SettingsDialog({
  initial,
  inline,
  animations,
  onSave,
  onClose,
}: SettingsDialogProps) {
  const [draft, setDraft] = useState<AiSettings>(() => {
    const preset = resolveProvider(initial)
    return { ...initial, presetId: preset.id }
  })
  const [animated, setAnimated] = useState(animations)

  const [codex, setCodex] = useState<CodexStatus | null>(null)
  const [statusError, setStatusError] = useState<string | null>(null)
  const [login, setLogin] = useState<LoginSession | null>(null)
  const [loginError, setLoginError] = useState<string | null>(null)
  const [loginNotice, setLoginNotice] = useState<string | null>(null)
  const [manualInput, setManualInput] = useState('')
  const [submitting, setSubmitting] = useState(false)
  const [startingLogin, setStartingLogin] = useState(false)
  const manualInputRef = useRef<HTMLInputElement>(null)

  const preset = resolveProvider(draft)
  const isCodex = draft.provider === 'codex'
  const update = (patch: Partial<AiSettings>) => setDraft((prev) => ({ ...prev, ...patch }))

  const refreshCodexStatus = useCallback(async () => {
    const api = backend()
    if (!api) return
    try {
      const status = await api.codexStatus()
      setCodex(status)
      setStatusError(null)
    } catch (error) {
      setStatusError(errorMessage(error))
    }
  }, [])

  useEffect(() => {
    void refreshCodexStatus()
  }, [refreshCodexStatus])

  const applyLoginState = useCallback(
    (state: CodexLoginState) => {
      if (state.status === 'completed') {
        setLogin(null)
        setManualInput('')
        setLoginError(null)
        setSubmitting(false)
        setLoginNotice('已登录 Codex，可以保存设置并开始提问了。')
        if (state.codex) setCodex(state.codex)
        else void refreshCodexStatus()
        return
      }
      if (state.status === 'failed' || state.status === 'expired') {
        setSubmitting(false)
        setLogin((prev) =>
          prev
            ? { ...prev, status: 'failed', error: state.error || '登录失败，请重试。' }
            : prev,
        )
      }
    },
    [refreshCodexStatus],
  )

  useEffect(() => {
    const api = backend()
    if (!api || !login || login.status !== 'pending') return
    let disposed = false
    const timer = window.setInterval(() => {
      api
        .codexLoginState(login.id)
        .then((state) => {
          if (!disposed) applyLoginState(state)
        })
        .catch((error) => {
          if (!disposed) setLoginError(errorMessage(error))
        })
    }, 1200)
    return () => {
      disposed = true
      window.clearInterval(timer)
    }
  }, [login, applyLoginState])

  async function startLogin() {
    if (startingLogin) return
    const api = backend()
    if (!api) {
      setLoginError('AI 登录需要在 Electron 应用中完成。')
      return
    }
    setStartingLogin(true)
    setLoginError(null)
    setLoginNotice(null)
    setManualInput('')
    try {
      const started = await api.codexLoginStart()
      setLogin({ ...started, status: 'pending' })
    } catch (error) {
      setLoginError(errorMessage(error))
    } finally {
      setStartingLogin(false)
    }
  }

  async function cancelLogin() {
    if (!login) return
    const id = login.id
    setLogin(null)
    setSubmitting(false)
    setLoginError(null)
    setManualInput('')
    try {
      await backend()?.codexLoginCancel(id)
    } catch {
      // 会话已结束时忽略
    }
  }

  async function submitManual(event: FormEvent) {
    event.preventDefault()
    const api = backend()
    if (!api || !login || !manualInput.trim() || submitting) return
    setSubmitting(true)
    setLoginError(null)
    try {
      const state = await api.codexLoginSubmit(login.id, manualInput.trim())
      setSubmitting(false)
      applyLoginState(state)
    } catch (error) {
      setSubmitting(false)
      setLoginError(errorMessage(error))
      manualInputRef.current?.focus()
    }
  }

  async function copyLoginUrl() {
    if (!login) return
    try {
      await navigator.clipboard.writeText(login.authUrl)
      setLoginError(null)
    } catch {
      setLoginError('无法写入剪贴板，请直接在弹出的浏览器里完成登录。')
    }
  }

  const loggedIn = Boolean(codex?.loggedIn)
  const statusText = statusError || codex?.error || null

  return (
    <div className={inline ? 'inline-settings' : 'modal-backdrop'} onClick={inline ? undefined : onClose}>
      <div className={inline ? 'settings-page' : 'modal'} onClick={(event) => event.stopPropagation()}>
        <div className="modal-head">
          <h2>{inline ? 'AI 设置' : '设置'}</h2>
          <button className="tb-icon" onClick={onClose} title="关闭">
            <X size={16} />
          </button>
        </div>

        <div className="modal-body">
          {!inline && <div className="settings-section">
            <div className="settings-section-title">界面</div>
            <div className="switch-field">
              <div>
                <span>界面动画</span>
                <p className="field-hint">
                  侧栏、AI 面板和对话框展开 / 收起时的过渡动画。关闭后立即切换，适合低配设备。
                </p>
              </div>
              <button
                type="button"
                role="switch"
                aria-checked={animated}
                title={animated ? '关闭界面动画' : '开启界面动画'}
                className={`switch ${animated ? 'on' : ''}`}
                onClick={() => setAnimated((value) => !value)}
              >
                <span className="switch-thumb" />
              </button>
            </div>
          </div>}

          <div className="settings-section">
            <div className="settings-section-title">AI 提供商</div>

            <label className="field">
              <span>供应商</span>
              <select
                value={draft.presetId}
                onChange={(event) => {
                  const next = PROVIDERS.find((item) => item.id === event.target.value)
                  if (!next) return
                  if (login) void backend()?.codexLoginCancel(login.id).catch(() => {})
                  setLogin(null)
                  setLoginNotice(null)
                  setLoginError(null)
                  setManualInput('')
                  setDraft((prev) => ({
                    ...settingsForProvider(next, prev),
                    apiKey: next.id === prev.presetId ? prev.apiKey : '',
                  }))
                  if (next.id === 'codex') {
                    setStatusError(null)
                    void refreshCodexStatus()
                  }
                }}
              >
                {PROVIDER_GROUPS.map((group) => {
                  const items = PROVIDERS.filter((provider) => provider.group === group)
                  if (items.length === 0) return null
                  return (
                    <optgroup key={group} label={group}>
                      {items.map((provider) => (
                        <option key={provider.id} value={provider.id}>
                          {provider.label}
                        </option>
                      ))}
                    </optgroup>
                  )
                })}
              </select>
            </label>

            {isCodex ? (
              <>
                <div className={`codex-card ${loggedIn ? 'connected' : ''}`}>
                  <div className="codex-card-head">
                    <div className="codex-card-title">
                      <span className={`codex-dot ${loggedIn ? 'on' : ''}`} />
                      <span>Codex 登录</span>
                      {loggedIn ? (
                        <span className="codex-plan">
                          {planLabel(codex?.plan) || 'ChatGPT'}
                        </span>
                      ) : null}
                    </div>
                    <button
                      type="button"
                      className="codex-link"
                      onClick={() => void refreshCodexStatus()}
                    >
                      重新检测
                    </button>
                  </div>

                  {login ? (
                    <div className="codex-login-flow">
                      {login.status === 'pending' ? (
                        <>
                          <p className="codex-status-line waiting">
                            <span className="codex-spinner" />
                            已打开浏览器，请在浏览器中完成 ChatGPT 登录…
                          </p>
                          <p className="field-hint">
                            登录页由 OpenAI 提供，完成后会自动跳回本机并写入{' '}
                            <code>~/.codex/auth.json</code>。如果浏览器没有自动跳回，把地址栏里的完整回调地址粘贴到下面。
                          </p>
                          <form className="codex-manual" onSubmit={submitManual}>
                            <input
                              ref={manualInputRef}
                              value={manualInput}
                              onChange={(event) => setManualInput(event.target.value)}
                              placeholder="http://localhost:1455/auth/callback?code=..."
                              spellCheck={false}
                              disabled={submitting}
                            />
                            <button
                              type="submit"
                              className="btn primary"
                              disabled={submitting || !manualInput.trim()}
                            >
                              {submitting ? '登录中…' : '提交'}
                            </button>
                          </form>
                          <div className="codex-actions">
                            <button type="button" className="btn" onClick={() => void copyLoginUrl()}>
                              复制登录链接
                            </button>
                            <button type="button" className="btn" onClick={() => void cancelLogin()}>
                              取消登录
                            </button>
                          </div>
                          {!login.callbackReady ? (
                            <p className="codex-error">
                              本机 1455 端口被占用，自动回调不可用（可能另一个 codex login 正在等待）。请在浏览器完成后复制回调地址手动提交。
                            </p>
                          ) : null}
                        </>
                      ) : (
                        <>
                          <p className="codex-error">
                            登录失败：{login.error || '未知错误'}
                          </p>
                          <div className="codex-actions">
                            <button
                              type="button"
                              className="btn primary"
                              disabled={startingLogin}
                              onClick={() => void startLogin()}
                            >
                              {startingLogin ? '正在打开浏览器…' : '重新登录 Codex'}
                            </button>
                            <button type="button" className="btn" onClick={() => void cancelLogin()}>
                              关闭
                            </button>
                          </div>
                        </>
                      )}
                      {loginError ? <p className="codex-error">{loginError}</p> : null}
                    </div>
                  ) : (
                    <>
                      {loggedIn ? (
                        <>
                          <p className="codex-account">
                            {codex?.email || 'ChatGPT 账号'}
                            {codex?.expiresAt ? (
                              <span className="codex-expiry">
                                令牌有效至 {formatExpiry(codex.expiresAt)}
                                {codex.needsRefresh ? '（下次请求会自动刷新）' : ''}
                              </span>
                            ) : null}
                          </p>
                        </>
                      ) : (
                        <p className="codex-status-line">
                          {statusText || '未检测到 Codex 登录。点下方按钮登录 ChatGPT 订阅账号，或先在终端运行 codex login。'}
                        </p>
                      )}
                      {loggedIn && statusText ? <p className="codex-error">{statusText}</p> : null}
                      <p className="field-hint">
                        直接读写 {displayPath(codex?.authFile)}，与 Codex CLI / pi / OpenCode 共用同一份 ChatGPT 订阅登录，不需要 API Key；令牌过期会自动刷新并写回。
                      </p>
                      <div className="codex-actions">
                        <button
                          type="button"
                          className="btn primary"
                          disabled={startingLogin}
                          onClick={() => void startLogin()}
                        >
                          {startingLogin
                            ? '正在打开浏览器…'
                            : loggedIn
                              ? '重新登录 Codex'
                              : '登录 Codex'}
                        </button>
                      </div>
                      {loginError ? <p className="codex-error">{loginError}</p> : null}
                      {loginNotice ? <p className="codex-notice">{loginNotice}</p> : null}
                    </>
                  )}
                </div>

                <label className="field">
                  <span>模型</span>
                  <input
                    value={draft.model}
                    list="model-options"
                    onChange={(event) => update({ model: event.target.value })}
                    placeholder="gpt-6.3-astra"
                    spellCheck={false}
                  />
                  <datalist id="model-options">
                    {preset.models.map((model) => (
                      <option key={model} value={model} />
                    ))}
                  </datalist>
                </label>
              </>
            ) : (
              <>
                <label className="field">
                  <span>接口协议</span>
                  <select
                    value={draft.provider}
                    onChange={(event) =>
                      update({ provider: event.target.value as AiSettings['provider'] })
                    }
                  >
                    <option value="openai">OpenAI 兼容</option>
                    <option value="anthropic">Anthropic Messages</option>
                  </select>
                </label>

                <label className="field">
                  <span>Base URL</span>
                  <input
                    value={draft.baseUrl}
                    onChange={(event) => update({ baseUrl: event.target.value, apiKey: '' })}
                    placeholder="https://api.deepseek.com/v1"
                    spellCheck={false}
                  />
                </label>

                <label className="field">
                  <span>模型</span>
                  <input
                    value={draft.model}
                    list="model-options"
                    onChange={(event) => update({ model: event.target.value })}
                    placeholder="deepseek-chat"
                    spellCheck={false}
                  />
                  <datalist id="model-options">
                    {preset.models.map((model) => (
                      <option key={model} value={model} />
                    ))}
                  </datalist>
                </label>

                <label className="field">
                  <span>API Key</span>
                  <input
                    type="password"
                    value={draft.apiKey}
                    onChange={(event) => update({ apiKey: event.target.value })}
                    placeholder={
                      preset.id === 'ollama' || preset.id === 'lmstudio'
                        ? '本地服务可留空'
                        : 'sk-...'
                    }
                    spellCheck={false}
                  />
                </label>
              </>
            )}

            <div className={`vision-badge ${preset.vision}`}>{visionLabel(preset.vision)}</div>
            <p className="field-hint">{preset.hint}</p>
            <p className="field-hint">
              手写截图需要<strong>支持图片输入的多模态模型</strong>。
              {isCodex ? (
                <> Codex 凭据由主进程读取和刷新，不会进入渲染进程。</>
              ) : (
                <>
                  密钥使用系统密钥存储加密，无法加密时仅在本次运行中使用。修改接口地址后需重新输入密钥。
                  {preset.id === 'opencode-go' && (
                    <> OpenCode Go 的 <code>x-opencode-session</code> 头由应用自动发送。</>
                  )}
                </>
              )}
            </p>
          </div>
        </div>

        <div className="modal-foot">
          <button className="btn" onClick={onClose}>
            取消
          </button>
          <button className="btn primary" onClick={() => onSave(draft, animated)}>
            保存
          </button>
        </div>
      </div>
    </div>
  )
}
