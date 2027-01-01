/**
 * Codex（ChatGPT 订阅）登录：直接读写 Codex CLI 的 ~/.codex/auth.json。
 * 这样 MathNote 和 codex CLI / pi / OpenCode 共用同一份 ChatGPT 订阅登录，
 * 刷新令牌后也会写回原文件，避免两边的登录状态互相失效。
 */

const fs = require('node:fs')
const os = require('node:os')
const path = require('node:path')
const http = require('node:http')
const { randomUUID, randomBytes, createHash } = require('node:crypto')

const CLIENT_ID = 'app_EMoamEEZ73f0CkXaXp7hrann'
const AUTH_ISSUER = 'https://auth.openai.com'
const AUTHORIZE_URL = `${AUTH_ISSUER}/oauth/authorize`
const REDIRECT_PORT = 1455
const CALLBACK_PATH = '/auth/callback'
const REDIRECT_URI = `http://localhost:${REDIRECT_PORT}${CALLBACK_PATH}`
const SCOPE = 'openid profile email offline_access'
const JWT_AUTH_CLAIM = 'https://api.openai.com/auth'
const REFRESH_MARGIN_MS = 3 * 60 * 1000
const LOGIN_TIMEOUT_MS = 10 * 60 * 1000
const SESSION_TTL_MS = 20 * 60 * 1000
const CODEX_BASE_URL = 'https://chatgpt.com/backend-api/codex'
const NO_LOGIN_MESSAGE =
  '还没有登录 Codex。请在「设置 → 供应商 → Codex」里登录 ChatGPT，或先在终端运行 codex login。'

function codexHome() {
  const override = process.env.CODEX_HOME
  if (typeof override === 'string' && override.trim()) return override.trim()
  return path.join(os.homedir(), '.codex')
}

function authFilePath() {
  return path.join(codexHome(), 'auth.json')
}

// ------------------------------------------------------------------ JWT 工具

function decodeJwt(token) {
  if (typeof token !== 'string') return null
  const parts = token.split('.')
  if (parts.length !== 3) return null
  try {
    return JSON.parse(Buffer.from(parts[1], 'base64url').toString('utf8'))
  } catch {
    return null
  }
}

function authClaims(payload) {
  const claims = payload && typeof payload === 'object' ? payload[JWT_AUTH_CLAIM] : null
  return claims && typeof claims === 'object' ? claims : {}
}

function accountIdFromTokens(tokens) {
  if (typeof tokens?.account_id === 'string' && tokens.account_id.trim()) {
    return tokens.account_id.trim()
  }
  for (const token of [tokens?.id_token, tokens?.access_token]) {
    const id = authClaims(decodeJwt(token)).chatgpt_account_id
    if (typeof id === 'string' && id.trim()) return id.trim()
  }
  return ''
}

function planFromTokens(tokens) {
  for (const token of [tokens?.access_token, tokens?.id_token]) {
    const plan = authClaims(decodeJwt(token)).chatgpt_plan_type
    if (typeof plan === 'string' && plan) return plan
  }
  return ''
}

function emailFromTokens(tokens) {
  for (const token of [tokens?.id_token, tokens?.access_token]) {
    const email = decodeJwt(token)?.email
    if (typeof email === 'string' && email) return email
  }
  return ''
}

function accessTokenExpiry(tokens) {
  const exp = decodeJwt(tokens?.access_token)?.exp
  return typeof exp === 'number' && Number.isFinite(exp) ? exp * 1000 : 0
}

// ------------------------------------------------------------------ auth.json

function loadAuthFile() {
  const file = authFilePath()
  let raw
  try {
    raw = fs.readFileSync(file, 'utf8')
  } catch (error) {
    if (error?.code === 'ENOENT') return { auth: null, error: null }
    return { auth: null, error: `无法读取 ${file}：${error?.message || error}` }
  }
  try {
    const auth = JSON.parse(raw)
    if (!auth || typeof auth !== 'object' || Array.isArray(auth)) {
      return { auth: null, error: `${file} 不是有效的 Codex 登录文件` }
    }
    return { auth, error: null }
  } catch {
    return { auth: null, error: `${file} 不是有效的 JSON` }
  }
}

function writeAuthFile(auth) {
  const file = authFilePath()
  const dir = path.dirname(file)
  fs.mkdirSync(dir, { recursive: true })
  const temp = path.join(dir, `.auth.json.mathnote-${process.pid}-${Date.now()}.tmp`)
  fs.writeFileSync(temp, `${JSON.stringify(auth, null, 2)}\n`, { mode: 0o600 })
  try {
    fs.renameSync(temp, file)
  } catch (error) {
    try {
      fs.rmSync(temp, { force: true })
    } catch {}
    throw error
  }
  try {
    fs.chmodSync(file, 0o600)
  } catch {}
}

// ------------------------------------------------------------------ 状态

function getCodexStatus() {
  const file = authFilePath()
  const { auth, error } = loadAuthFile()
  if (error) return { loggedIn: false, error, authFile: file }
  if (!auth) return { loggedIn: false, error: null, authFile: file }

  const tokens = auth.tokens && typeof auth.tokens === 'object' ? auth.tokens : null
  if (!tokens || typeof tokens.access_token !== 'string' || !tokens.access_token) {
    return {
      loggedIn: false,
      error: null,
      authFile: file,
      hint:
        typeof auth.OPENAI_API_KEY === 'string' && auth.OPENAI_API_KEY
          ? 'apikey'
          : null,
    }
  }

  const expiresAt = accessTokenExpiry(tokens)
  return {
    loggedIn: true,
    email: emailFromTokens(tokens),
    plan: planFromTokens(tokens),
    accountId: accountIdFromTokens(tokens),
    expiresAt: expiresAt || null,
    needsRefresh: !expiresAt || expiresAt - Date.now() < REFRESH_MARGIN_MS,
    canRefresh: Boolean(tokens.refresh_token),
    authFile: file,
    error: null,
  }
}

function credentialsFromAuth(auth) {
  const tokens = auth?.tokens
  if (!tokens || typeof tokens.access_token !== 'string' || !tokens.access_token) {
    throw new Error(NO_LOGIN_MESSAGE)
  }
  const accountId = accountIdFromTokens(tokens)
  if (!accountId) {
    throw new Error('Codex 登录凭据缺少账号信息，请重新登录 Codex。')
  }
  return {
    accessToken: tokens.access_token,
    accountId,
    plan: planFromTokens(tokens),
    email: emailFromTokens(tokens),
  }
}

// ------------------------------------------------------------------ 刷新令牌

async function readResponsePayload(response) {
  const text = await response.text().catch(() => '')
  if (!text.trim()) return {}
  try {
    const parsed = JSON.parse(text)
    return parsed && typeof parsed === 'object' ? parsed : {}
  } catch {
    return Object.fromEntries(new URLSearchParams(text))
  }
}

function summarizeTokenError(payload, fallback) {
  const body = payload?.error && typeof payload.error === 'object' ? payload.error : payload
  const message = body?.message || body?.error_description || body?.error || fallback
  const code = body?.code && body.code !== message ? `（${body.code}）` : ''
  return `${String(message || '未知错误').slice(0, 300)}${code}`
}

async function requestToken(body) {
  const response = await fetch(`${AUTH_ISSUER}/oauth/token`, {
    method: 'POST',
    redirect: 'error',
    headers: {
      accept: 'application/json',
      'content-type': 'application/x-www-form-urlencoded',
    },
    body: new URLSearchParams(body).toString(),
  })
  const payload = await readResponsePayload(response)
  if (!response.ok) {
    throw new Error(
      `Codex 登录请求失败（HTTP ${response.status}）：${summarizeTokenError(payload, response.statusText)}`,
    )
  }
  if (typeof payload.access_token !== 'string' || !payload.access_token) {
    throw new Error('Codex 登录响应缺少 access_token。')
  }
  return payload
}

let refreshInFlight = null

function refreshCodexTokens(staleAccessToken) {
  if (!refreshInFlight) {
    refreshInFlight = doRefreshCodexTokens(staleAccessToken).finally(() => {
      refreshInFlight = null
    })
  }
  return refreshInFlight
}

async function doRefreshCodexTokens(staleAccessToken) {
  const first = loadAuthFile()
  if (first.error) throw new Error(first.error)
  const firstTokens = first.auth?.tokens
  if (!firstTokens || typeof firstTokens.refresh_token !== 'string' || !firstTokens.refresh_token) {
    throw new Error('Codex 登录已过期，且没有可用的刷新令牌。请重新登录 Codex。')
  }

  // 另一个进程（codex CLI 等）可能刚刚刷新过同一份 auth.json，直接复用它的新令牌。
  if (
    staleAccessToken &&
    firstTokens.access_token &&
    firstTokens.access_token !== staleAccessToken
  ) {
    const expiresAt = accessTokenExpiry(firstTokens)
    if (!expiresAt || expiresAt - Date.now() > 30_000) {
      return credentialsFromAuth(first.auth)
    }
  }

  const clientId =
    typeof firstTokens.oauth_provenance?.client_id === 'string' &&
    firstTokens.oauth_provenance.client_id
      ? firstTokens.oauth_provenance.client_id
      : CLIENT_ID
  const issuer =
    typeof firstTokens.oauth_provenance?.issuer === 'string' &&
    firstTokens.oauth_provenance.issuer
      ? firstTokens.oauth_provenance.issuer.replace(/\/+$/, '')
      : AUTH_ISSUER

  let payload
  try {
    const response = await fetch(`${issuer}/oauth/token`, {
      method: 'POST',
      redirect: 'error',
      headers: {
        accept: 'application/json',
        'content-type': 'application/x-www-form-urlencoded',
      },
      body: new URLSearchParams({
        grant_type: 'refresh_token',
        refresh_token: firstTokens.refresh_token,
        client_id: clientId,
      }).toString(),
    })
    payload = await readResponsePayload(response)
    if (!response.ok) {
      throw new Error(summarizeTokenError(payload, response.statusText))
    }
  } catch (error) {
    throw new Error(
      `刷新 Codex 登录失败：${error?.message || error}。请在「设置 → 供应商 → Codex」重新登录，或运行 codex login。`,
    )
  }
  if (typeof payload.access_token !== 'string' || !payload.access_token) {
    throw new Error('刷新 Codex 登录失败：响应缺少 access_token。请重新登录 Codex。')
  }

  // 写回前重新读取，保留其它进程或 Codex CLI 写入的字段。
  const latest = loadAuthFile()
  const base = latest.auth && typeof latest.auth === 'object' ? latest.auth : first.auth
  const tokens = { ...(base.tokens || {}) }
  tokens.access_token = payload.access_token
  if (typeof payload.refresh_token === 'string' && payload.refresh_token) {
    tokens.refresh_token = payload.refresh_token
  }
  if (typeof payload.id_token === 'string' && payload.id_token) {
    tokens.id_token = payload.id_token
  }
  const accountId = accountIdFromTokens(tokens)
  if (accountId) tokens.account_id = accountId
  if (!tokens.oauth_provenance || typeof tokens.oauth_provenance !== 'object') {
    tokens.oauth_provenance = { issuer: AUTH_ISSUER, client_id: CLIENT_ID }
  }

  const updated = {
    ...base,
    auth_mode: 'chatgpt',
    OPENAI_API_KEY: base.OPENAI_API_KEY ?? null,
    tokens,
    last_refresh: new Date().toISOString(),
  }
  try {
    writeAuthFile(updated)
  } catch (error) {
    throw new Error(`刷新后的 Codex 登录无法写回 ${authFilePath()}：${error?.message || error}`)
  }
  return credentialsFromAuth(updated)
}

/** 取得可用的 Codex 凭据；过期或 forceRefresh 时自动刷新并写回 auth.json。 */
async function getCodexAuth(options = {}) {
  const { auth, error } = loadAuthFile()
  if (error) throw new Error(error)
  const tokens = auth?.tokens
  if (!tokens || typeof tokens.access_token !== 'string' || !tokens.access_token) {
    throw new Error(NO_LOGIN_MESSAGE)
  }

  const expiresAt = accessTokenExpiry(tokens)
  const expiring = !expiresAt || expiresAt - Date.now() < REFRESH_MARGIN_MS
  if (Boolean(options.forceRefresh) || expiring) {
    if (typeof tokens.refresh_token === 'string' && tokens.refresh_token) {
      return refreshCodexTokens(tokens.access_token)
    }
    if (options.forceRefresh || (expiresAt && expiresAt <= Date.now())) {
      throw new Error('Codex 登录已过期，请重新登录 Codex。')
    }
  }
  return credentialsFromAuth(auth)
}

// ------------------------------------------------------------------ 浏览器 OAuth 登录

const loginSessions = new Map()

function cleanupOldLoginSessions() {
  const now = Date.now()
  for (const [id, session] of loginSessions) {
    if (now - session.createdAt > SESSION_TTL_MS) {
      closeLoginSession(session)
      loginSessions.delete(id)
    }
  }
}

function closeLoginSession(session) {
  if (session.timer) {
    clearTimeout(session.timer)
    session.timer = null
  }
  for (const server of session.servers || []) {
    try {
      server.close()
      server.closeAllConnections?.()
    } catch {}
  }
  session.servers = []
}

function htmlPage(title, detail) {
  return `<!doctype html>
<html lang="zh-CN"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>${title}</title>
<style>
  body{margin:0;min-height:100vh;display:grid;place-items:center;background:#f7f7f5;color:#1d1f23;font:15px/1.6 -apple-system,BlinkMacSystemFont,"Segoe UI","PingFang SC",sans-serif}
  main{max-width:420px;padding:32px 36px;background:#fff;border:1px solid #e4e4e0;border-radius:14px;box-shadow:0 12px 40px rgb(0 0 0 / 8%)}
  h1{margin:0 0 10px;font-size:18px}
  p{margin:0;color:#6a6f76;word-break:break-word}
</style></head>
<body><main><h1>${title}</h1><p>${detail}</p></main></body></html>`
}

function sendHtml(response, status, html, onDone) {
  response.writeHead(status, {
    'content-type': 'text/html; charset=utf-8',
    'cache-control': 'no-store',
  })
  response.end(html, onDone)
}

function escapeHtml(value) {
  return String(value).replace(/[&<>"']/g, (char) => {
    return { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[char]
  })
}

function parseAuthorizationInput(input) {
  const value = String(input || '').trim()
  if (!value) return {}

  if (/^https?:\/\//i.test(value)) {
    try {
      const url = new URL(value)
      return {
        code: url.searchParams.get('code') || undefined,
        state: url.searchParams.get('state') || undefined,
        error: url.searchParams.get('error') || undefined,
        errorDescription: url.searchParams.get('error_description') || undefined,
      }
    } catch {}
  }

  if (value.includes('#')) {
    const [code, state] = value.split('#', 2)
    return { code: code || undefined, state: state || undefined }
  }

  if (value.includes('code=')) {
    const params = new URLSearchParams(value.replace(/^\?/, ''))
    return {
      code: params.get('code') || undefined,
      state: params.get('state') || undefined,
      error: params.get('error') || undefined,
      errorDescription: params.get('error_description') || undefined,
    }
  }

  return { code: value }
}

function loginState(session) {
  return {
    id: session.id,
    status: session.status,
    error: session.error || null,
    codex: session.status === 'completed' ? getCodexStatus() : undefined,
  }
}

async function completeLogin(session, code) {
  if (session.completion) return session.completion
  session.completion = (async () => {
    try {
      const payload = await requestToken({
        grant_type: 'authorization_code',
        client_id: CLIENT_ID,
        code,
        code_verifier: session.verifier,
        redirect_uri: REDIRECT_URI,
      })
      if (typeof payload.refresh_token !== 'string' || !payload.refresh_token) {
        throw new Error('Codex 登录响应缺少 refresh_token，请重试。')
      }
      const tokens = {
        access_token: payload.access_token,
        refresh_token: payload.refresh_token,
        oauth_provenance: { issuer: AUTH_ISSUER, client_id: CLIENT_ID },
      }
      if (typeof payload.id_token === 'string' && payload.id_token) {
        tokens.id_token = payload.id_token
      }
      const accountId = accountIdFromTokens(tokens)
      if (!accountId) {
        throw new Error('无法从 Codex 登录令牌中读取 ChatGPT 账号 ID。')
      }
      tokens.account_id = accountId

      if (session.canceled) {
        session.status = 'failed'
        session.error = '已取消登录'
        return
      }

      const existing = loadAuthFile().auth
      const nextAuth = {
        ...(existing && typeof existing === 'object' ? existing : {}),
        auth_mode: 'chatgpt',
        OPENAI_API_KEY: null,
        tokens,
        last_refresh: new Date().toISOString(),
      }
      writeAuthFile(nextAuth)
      session.status = 'completed'
      session.error = null
    } catch (error) {
      if (!session.canceled) {
        session.status = 'failed'
        session.error = String(error?.message || error)
      }
    }
  })()
  return session.completion
}

function startCallbackServer(session) {
  const handler = (request, response) => {
    let url
    try {
      url = new URL(request.url || '/', REDIRECT_URI)
    } catch {
      response.writeHead(400).end('Bad request')
      return
    }
    if (url.pathname !== CALLBACK_PATH) {
      response.writeHead(404, { 'content-type': 'text/plain; charset=utf-8' })
      response.end('Not found')
      return
    }
    if (session.status !== 'pending') {
      sendHtml(response, 410, htmlPage('Codex 登录', '这次登录已经结束，请回到 MathNote 查看状态。'))
      return
    }
    const error = url.searchParams.get('error')
    if (error) {
      const description = url.searchParams.get('error_description') || error
      session.status = 'failed'
      session.error = description
      sendHtml(
        response,
        400,
        htmlPage('Codex 登录失败', escapeHtml(description)),
        () => closeLoginSession(session),
      )
      return
    }
    const state = url.searchParams.get('state')
    if (!state || state !== session.state) {
      sendHtml(
        response,
        400,
        htmlPage('Codex 登录失败', 'state 不匹配。请回到 MathNote 重新发起登录。'),
      )
      return
    }
    const code = url.searchParams.get('code')
    if (!code) {
      sendHtml(response, 400, htmlPage('Codex 登录失败', '回调地址里没有授权码。'))
      return
    }
    completeLogin(session, code).then(() => {
      const ok = session.status === 'completed'
      sendHtml(
        response,
        ok ? 200 : 500,
        ok
          ? htmlPage('Codex 登录成功', '可以关闭此页面，回到 MathNote 继续使用。')
          : htmlPage('Codex 登录失败', escapeHtml(session.error || '未知错误')),
        () => closeLoginSession(session),
      )
    })
  }

  const listen = (host) =>
    new Promise((resolve) => {
      const server = http.createServer(handler)
      const onError = () => resolve(null)
      server.once('error', onError)
      try {
        server.listen(REDIRECT_PORT, host, () => {
          server.removeListener('error', onError)
          server.on('error', () => {})
          resolve(server)
        })
      } catch {
        resolve(null)
      }
    })

  return Promise.all([listen('127.0.0.1'), listen('::1')]).then((servers) => {
    session.servers = servers.filter(Boolean)
    return session.servers.length > 0
  })
}

/** 发起 Codex 浏览器登录，返回 authUrl，由主进程用系统浏览器打开。 */
async function startCodexLogin() {
  cleanupOldLoginSessions()
  if (typeof fetch !== 'function') throw new Error('当前运行环境不支持网络请求。')

  // 新的登录会取代仍在等待旧登录，释放 1455 回调端口
  for (const [oldId, old] of loginSessions) {
    if (old.status !== 'pending') continue
    old.canceled = true
    old.status = 'failed'
    old.error = '已被新的登录取代'
    closeLoginSession(old)
    loginSessions.delete(oldId)
  }

  const id = randomUUID()
  const verifier = randomBytes(32).toString('base64url')
  const challenge = createHash('sha256').update(verifier).digest('base64url')
  const state = randomBytes(16).toString('hex')

  const params = new URLSearchParams({
    response_type: 'code',
    client_id: CLIENT_ID,
    redirect_uri: REDIRECT_URI,
    scope: SCOPE,
    code_challenge: challenge,
    code_challenge_method: 'S256',
    state,
    id_token_add_organizations: 'true',
    codex_cli_simplified_flow: 'true',
    originator: 'mathnote',
  })

  const session = {
    id,
    verifier,
    state,
    status: 'pending',
    error: null,
    servers: [],
    timer: null,
    createdAt: Date.now(),
    completion: null,
  }
  loginSessions.set(id, session)

  const callbackReady = await startCallbackServer(session)
  if (session.status === 'pending') {
    session.timer = setTimeout(() => {
      if (session.status !== 'pending') return
      session.status = 'failed'
      session.error = '登录超时，请重新发起。'
      closeLoginSession(session)
    }, LOGIN_TIMEOUT_MS)
    session.timer.unref?.()
  }

  return { id, authUrl: `${AUTHORIZE_URL}?${params.toString()}`, callbackReady }
}

function getCodexLoginState(id) {
  cleanupOldLoginSessions()
  const session = loginSessions.get(id)
  if (!session) return { id, status: 'expired', error: '登录会话已过期，请重新发起。' }
  return loginState(session)
}

async function submitCodexLogin(id, input) {
  cleanupOldLoginSessions()
  const session = loginSessions.get(id)
  if (!session) throw new Error('登录会话已过期，请重新发起登录。')
  if (session.status !== 'pending') return loginState(session)
  if (session.completion) {
    await session.completion
    return loginState(session)
  }

  const parsed = parseAuthorizationInput(input)
  if (parsed.error) {
    throw new Error(parsed.errorDescription || parsed.error)
  }
  if (parsed.state && parsed.state !== session.state) {
    throw new Error('回调地址里的 state 与当前登录不匹配，请复制完整的回调地址。')
  }
  if (!parsed.code) {
    throw new Error('没有在输入中找到授权码。请粘贴浏览器地址栏里的完整回调地址。')
  }
  await completeLogin(session, parsed.code)
  closeLoginSession(session)
  return loginState(session)
}

function cancelCodexLogin(id) {
  const session = loginSessions.get(id)
  if (!session) return false
  session.canceled = true
  if (session.status === 'pending') {
    session.status = 'failed'
    session.error = '已取消登录'
  }
  closeLoginSession(session)
  loginSessions.delete(id)
  return true
}

module.exports = {
  CODEX_BASE_URL,
  NO_LOGIN_MESSAGE,
  authFilePath,
  getCodexStatus,
  getCodexAuth,
  startCodexLogin,
  getCodexLoginState,
  submitCodexLogin,
  cancelCodexLogin,
}
