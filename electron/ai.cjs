/**
 * AI provider 适配。主进程负责请求、订阅凭据和流式传输。
 * 支持 OpenAI 兼容协议（覆盖绝大多数云端和本地服务）、Anthropic Messages，
 * 以及 Codex（ChatGPT 订阅登录，复用 Codex CLI 的 ~/.codex/auth.json）。
 */

const { randomUUID } = require('node:crypto')
const { CODEX_BASE_URL, getCodexAuth } = require('./codex-auth.cjs')

/** 没有会话 ID 时的兜底值，保证同一进程内稳定 */
const fallbackSessionId = randomUUID()

function baseHost(baseUrl) {
  try {
    return new URL(baseUrl).hostname.toLowerCase()
  } catch {
    return ''
  }
}

function sessionHeaderValue(request) {
  const raw = String(request.sessionId || fallbackSessionId)
  const clean = raw.replace(/[^\w.-]/g, '').slice(0, 128)
  return clean || fallbackSessionId
}

/** 某些服务要求客户端标识或会话头，按域名自动附加 */
function clientHeaders(baseUrl, request) {
  const host = baseHost(baseUrl)
  const headers = {}

  if (host === 'opencode.ai' || host.endsWith('.opencode.ai')) {
    // OpenCode Go 从 2026-09 起要求稳定的会话头，并建议客户端使用自己的 UA
    headers['user-agent'] = 'MathNote/0.1.0'
    headers['x-opencode-client'] = 'mathnote'
    headers['x-opencode-session'] = sessionHeaderValue(request)
  }

  if (host === 'openrouter.ai' || host.endsWith('.openrouter.ai')) {
    headers['http-referer'] = 'https://github.com/k0zino/mathnote'
    headers['x-title'] = 'MathNote'
  }

  return headers
}

function toOpenAIMessages(messages, system) {
  const out = []
  if (system) out.push({ role: 'system', content: system })

  for (const m of messages) {
    const images = m.images || []
    if (m.role === 'user' && images.length > 0) {
      out.push({
        role: 'user',
        content: [
          { type: 'text', text: m.content || '请看这张图。' },
          ...images.map((url) => ({ type: 'image_url', image_url: { url } })),
        ],
      })
    } else {
      out.push({ role: m.role, content: m.content })
    }
  }
  return out
}

function toAnthropicMessages(messages) {
  return messages.map((m) => {
    const images = m.images || []
    if (m.role === 'user' && images.length > 0) {
      return {
        role: 'user',
        content: [
          ...images.map((url) => ({
            type: 'image',
            source: {
              type: 'base64',
              media_type: 'image/png',
              data: String(url).replace(/^data:image\/png;base64,/, ''),
            },
          })),
          { type: 'text', text: m.content || '请看这张图。' },
        ],
      }
    }
    return { role: m.role, content: m.content }
  })
}

async function readSSE(response, onEvent) {
  if (!response.body) throw new Error('响应没有数据流')

  const reader = response.body.getReader()
  const decoder = new TextDecoder()
  let buffer = ''

  const dispatch = (event) => {
    const data = event
      .split(/\r\n|\r|\n/)
      .filter((line) => line.startsWith('data:'))
      .map((line) => line.slice(5).replace(/^ /, ''))
      .join('\n')
    if (!data) return true
    if (data === '[DONE]') return false

    let parsed
    try {
      parsed = JSON.parse(data)
    } catch {
      return true
    }
    onEvent(parsed)
    return true
  }

  try {
    for (;;) {
      const { done, value } = await reader.read()
      if (done) break
      buffer += decoder.decode(value, { stream: true })

      // A single CRLF is one line ending, even when split across packets.
      const boundary = /\r?\n\r?\n|\r\r/
      let separator = boundary.exec(buffer)
      while (separator) {
        const event = buffer.slice(0, separator.index)
        buffer = buffer.slice(separator.index + separator[0].length)
        if (!dispatch(event)) return
        separator = boundary.exec(buffer)
      }
    }
    buffer += decoder.decode()
    dispatch(buffer)
  } finally {
    await reader.cancel().catch(() => {})
    reader.releaseLock()
  }
}

async function checkResponse(response) {
  if (response.ok) return
  // Avoid echoing HTML error pages, authorization headers or base64 crops.
  await response.body?.cancel().catch(() => {})
  const status = response.status
  if (status === 401 || status === 403) throw new Error(`请检查 API Key 和模型权限（HTTP ${status}）`)
  if (status === 429) throw new Error('请求过于频繁或额度不足，请稍后重试（HTTP 429）')
  if ([400, 413, 422].includes(status)) {
    throw new Error(`请检查模型名称和图片支持，或缩小选区后重试（HTTP ${status}）`)
  }
  throw new Error(`AI 服务返回 HTTP ${status}，请检查接口地址和模型。`)
}

// ------------------------------------------------------------------ Codex

function codexUrl(baseUrl) {
  const raw = String(baseUrl || '').trim() || CODEX_BASE_URL
  const normalized = raw.replace(/\/+$/, '')
  if (normalized.endsWith('/codex/responses')) return normalized
  if (normalized.endsWith('/codex')) return `${normalized}/responses`
  return `${normalized}/codex/responses`
}

function toCodexInput(messages, system) {
  const input = []
  if (system) {
    input.push({
      role: 'developer',
      content: [{ type: 'input_text', text: system }],
    })
  }

  for (const m of messages) {
    const images = Array.isArray(m.images) ? m.images : []
    const text = typeof m.content === 'string' ? m.content : ''

    if (m.role === 'assistant') {
      if (text) {
        input.push({
          role: 'assistant',
          content: [{ type: 'output_text', text }],
        })
      }
      continue
    }

    const content = []
    const textPart = text || (images.length > 0 ? '请看这张图。' : '')
    if (textPart) content.push({ type: 'input_text', text: textPart })
    for (const url of images) {
      content.push({ type: 'input_image', image_url: url, detail: 'auto' })
    }
    if (content.length === 0) continue
    input.push({ role: m.role === 'system' ? 'developer' : 'user', content })
  }
  return input
}

function extractResponseText(response) {
  const chunks = []
  for (const item of response?.output || []) {
    if (item?.type !== 'message') continue
    for (const part of item.content || []) {
      if (part?.type === 'output_text' && typeof part.text === 'string') {
        chunks.push(part.text)
      }
    }
  }
  return chunks.join('')
}

async function codexErrorMessage(response) {
  const text = await response.text().catch(() => '')
  let detail = text.trim()
  try {
    const parsed = JSON.parse(text)
    const err = parsed?.error && typeof parsed.error === 'object' ? parsed.error : parsed
    const message = err?.message || err?.detail || err?.error || err?.code
    if (typeof message === 'string' && message) detail = message
  } catch {}
  const compact = detail.replace(/\s+/g, ' ').slice(0, 800)
  if (response.status === 429) {
    return `Codex 使用额度受限（HTTP 429）${compact ? `：${compact}` : '，请稍后再试。'}`
  }
  return `Codex 请求失败（HTTP ${response.status}）${compact ? `：${compact}` : ''}`
}

async function streamCodex(request, { signal, onDelta }) {
  const { settings, messages, system } = request
  if (!settings.model) throw new Error('还没有配置模型名。')

  const url = codexUrl(settings.baseUrl)
  const sessionId = sessionHeaderValue(request)
  const body = {
    model: settings.model,
    store: false,
    stream: true,
    input: toCodexInput(messages, system),
    text: { verbosity: 'low' },
    include: ['reasoning.encrypted_content'],
    prompt_cache_key: sessionId,
  }

  const send = (auth) =>
    fetch(url, {
      method: 'POST',
      redirect: 'error',
      signal,
      headers: {
        'content-type': 'application/json',
        accept: 'text/event-stream',
        authorization: `Bearer ${auth.accessToken}`,
        'chatgpt-account-id': auth.accountId,
        originator: 'mathnote',
        'OpenAI-Beta': 'responses=experimental',
        'session-id': sessionId,
        'x-client-request-id': sessionId,
        'user-agent': 'MathNote/0.1.0',
      },
      body: JSON.stringify(body),
    })

  let auth = await getCodexAuth()
  let response = await send(auth)
  if (response.status === 401) {
    await response.body?.cancel?.().catch(() => {})
    auth = await getCodexAuth({ forceRefresh: true })
    response = await send(auth)
  }
  if (!response.ok) throw new Error(await codexErrorMessage(response))

  let sawText = false
  await readSSE(response, (event) => {
    const type = event?.type
    if (type === 'response.output_text.delta' || type === 'response.refusal.delta') {
      if (typeof event.delta === 'string' && event.delta) {
        sawText = true
        onDelta(event.delta)
      }
      return
    }
    if (type === 'error') {
      const err = event.error && typeof event.error === 'object' ? event.error : event
      throw new Error(`Codex 错误：${err.message || err.code || '未知错误'}`)
    }
    if (type === 'response.failed') {
      const err = event.response?.error
      throw new Error(`Codex 请求失败：${err?.message || err?.code || '未知错误'}`)
    }
    if (type === 'response.completed' || type === 'response.incomplete') {
      if (!sawText) {
        const text = extractResponseText(event.response)
        if (text) {
          sawText = true
          onDelta(text)
        }
      }
    }
  })
}

async function streamChat(request, { signal, onDelta }) {
  const { settings, messages, system } = request
  if (settings.provider === 'codex') {
    return streamCodex(request, { signal, onDelta })
  }

  const baseUrl = String(settings.baseUrl || '').replace(/\/+$/, '')
  const local = /^https?:\/\/(localhost|127\.0\.0\.1|\[::1\])(?::|\/|$)/i.test(baseUrl)
  const headers = clientHeaders(baseUrl, request)

  if (!settings.apiKey && !local) throw new Error('还没有配置 API Key，点右上角设置填写。')
  if (!baseUrl) throw new Error('还没有配置 Base URL。')
  if (!settings.model) throw new Error('还没有配置模型名。')

  if (settings.provider === 'anthropic') {
    const response = await fetch(`${baseUrl}/v1/messages`, {
      method: 'POST',
      redirect: 'error',
      signal,
      headers: {
        'content-type': 'application/json',
        ...headers,
        ...(settings.apiKey ? { 'x-api-key': settings.apiKey } : {}),
        'anthropic-version': '2023-06-01',
      },
      body: JSON.stringify({
        model: settings.model,
        max_tokens: 4096,
        stream: true,
        system,
        messages: toAnthropicMessages(messages),
      }),
    })
    await checkResponse(response)

    await readSSE(response, (event) => {
      if (event.type === 'content_block_delta' && event.delta?.type === 'text_delta') {
        onDelta(event.delta.text)
      }
      if (event.type === 'error') {
        throw new Error(event.error?.message || 'Anthropic 返回错误')
      }
    })
    return
  }

  const response = await fetch(`${baseUrl}/chat/completions`, {
    method: 'POST',
    redirect: 'error',
    signal,
    headers: {
      'content-type': 'application/json',
      ...headers,
      ...(settings.apiKey ? { authorization: `Bearer ${settings.apiKey}` } : {}),
    },
    body: JSON.stringify({
      model: settings.model,
      stream: true,
      messages: toOpenAIMessages(messages, system),
    }),
  })
  await checkResponse(response)

  await readSSE(response, (event) => {
    if (event.error) throw new Error('AI 服务中断了回答，请检查模型与请求额度后重试。')
    const delta = event.choices?.[0]?.delta?.content
    if (typeof delta === 'string') onDelta(delta)
  })
}

module.exports = { streamChat }
