const http = require('node:http')
const fs = require('node:fs')
const os = require('node:os')
const path = require('node:path')
const assert = require('node:assert')
const { streamChat } = require('../electron/ai.cjs')

let openaiBody = null
let anthropicBody = null
let codexRequest = null
let codexErrorRequest = null
let codex401OldToken = ''
const codex401Requests = []
let forwarded = false

function fakeJwt(payload) {
  const encode = (value) => Buffer.from(JSON.stringify(value)).toString('base64url')
  return `${encode({ alg: 'none', typ: 'JWT' })}.${encode(payload)}.test-signature`
}

const server = http.createServer((request, response) => {
  let body = ''
  request.on('data', (chunk) => {
    body += chunk
  })
  request.on('end', () => {
    const payload = JSON.parse(body || '{}')

    if (request.url.startsWith('/redirect/')) {
      response.writeHead(307, { location: '/unexpected' })
      response.end()
      return
    }
    if (request.url === '/unexpected') forwarded = true
    if (request.url === '/limited/chat/completions') {
      response.writeHead(429)
      response.end(`rate limited: ${body}`)
      return
    }

    if (request.url === '/v1/chat/completions') {
      openaiBody = payload
      response.writeHead(200, { 'content-type': 'text/event-stream' })
      response.write('data: {"choices":[{"delta":{"content":"$x^2$"}}]}\n\n')
      response.write('data: {"choices":[{"delta":{"content":" 的导数是 "}}]}\n\n')
      response.write('data: {"choices":[{"delta":{"content":"$2x$"}}]}\n\n')
      response.end('data: [DONE]\n\n')
      return
    }

    if (request.url === '/multiline/chat/completions') {
      response.writeHead(200, { 'content-type': 'text/event-stream' })
      response.write('data: {"choices":[\r\n')
      response.write('data: {"delta":{"content":"多行"}}]}\r\n\r\n')
      response.end('data: {"choices":[{"delta":{"content":" 事件"}}]}')
      return
    }

    if (request.url === '/v1/messages') {
      anthropicBody = payload
      response.writeHead(200, { 'content-type': 'text/event-stream' })
      response.write(
        'event: content_block_delta\ndata: {"type":"content_block_delta","delta":{"type":"text_delta","text":"$$2x$$"}}\n\n',
      )
      response.end()
      return
    }

    if (request.url === '/codex/responses') {
      codexRequest = { headers: request.headers, body: payload }
      response.writeHead(200, { 'content-type': 'text/event-stream' })
      response.write('data: {"type":"response.created","response":{"id":"resp_mock"}}\n\n')
      response.write(
        'data: {"type":"response.output_text.delta","delta":"$$x^2$$"}\n\n',
      )
      response.write(
        'data: {"type":"response.output_text.delta","delta":" 的导数是 "}\n\n',
      )
      response.write(
        'data: {"type":"response.output_text.delta","delta":"$$2x$$"}\n\n',
      )
      response.write(
        'data: {"type":"response.completed","response":{"status":"completed","output":[]}}\n\n',
      )
      response.end()
      return
    }

    if (request.url === '/codex-error/codex/responses') {
      codexErrorRequest = { headers: request.headers, body: payload }
      response.writeHead(200, { 'content-type': 'text/event-stream' })
      response.write('data: {"type":"response.created","response":{"id":"resp_mock"}}\n\n')
      response.write(
        'data: {"type":"response.failed","response":{"error":{"code":"server_error","message":"mock upstream failure"}}}\n\n',
      )
      response.end()
      return
    }

    if (request.url === '/codex-401/codex/responses') {
      codex401Requests.push(request.headers.authorization)
      if (request.headers.authorization === `Bearer ${codex401OldToken}`) {
        response.writeHead(401, { 'content-type': 'application/json' })
        response.end('{"error":{"message":"token expired","code":"invalid_token"}}')
        return
      }
      response.writeHead(200, { 'content-type': 'text/event-stream' })
      response.write('data: {"type":"response.created","response":{"id":"resp_mock"}}\n\n')
      response.write('data: {"type":"response.output_text.delta","delta":"重试成功"}\n\n')
      response.end('data: {"type":"response.completed","response":{"status":"completed","output":[]}}\n\n')
      return
    }

    response.writeHead(404)
    response.end()
  })
})

server.listen(0, '127.0.0.1', async () => {
  const port = server.address().port
  const base = `http://127.0.0.1:${port}`
  const signal = new AbortController().signal
  const image = 'data:image/png;base64,AAAA'

  try {
    let openaiText = ''
    await streamChat(
      {
        settings: { provider: 'openai', baseUrl: `${base}/v1`, apiKey: 'key', model: 'mock' },
        system: '你是数学助教',
        messages: [{ role: 'user', content: '求导', images: [image] }],
      },
      { signal, onDelta: (text) => (openaiText += text) },
    )

    assert.strictEqual(openaiText, '$x^2$ 的导数是 $2x$')
    assert.strictEqual(openaiBody.model, 'mock')
    assert.strictEqual(openaiBody.stream, true)
    assert.strictEqual(openaiBody.messages[0].role, 'system')
    assert.ok(Array.isArray(openaiBody.messages[1].content))
    assert.strictEqual(openaiBody.messages[1].content[1].type, 'image_url')
    assert.strictEqual(openaiBody.messages[1].content[1].image_url.url, image)

    let multilineText = ''
    await streamChat(
      {
        settings: {
          provider: 'openai',
          baseUrl: `${base}/multiline`,
          apiKey: 'key',
          model: 'mock',
        },
        system: '你是数学助教',
        messages: [{ role: 'user', content: '测试多行 SSE' }],
      },
      { signal, onDelta: (text) => (multilineText += text) },
    )
    assert.strictEqual(multilineText, '多行 事件')

    for (const provider of ['openai', 'anthropic']) {
      await assert.rejects(streamChat({
        settings: { provider, baseUrl: `${base}/redirect`, apiKey: 'key', model: 'mock' },
        messages: [{ role: 'user', content: '题目', images: [image] }],
      }, { signal, onDelta: () => {} }))
    }
    assert.strictEqual(forwarded, false, 'redirect must not forward a request body or credential')
    await assert.rejects(streamChat({
      settings: { provider: 'openai', baseUrl: `${base}/limited`, model: 'mock' },
      messages: [{ role: 'user', content: '题目', images: [image] }],
    }, { signal, onDelta: () => {} }), error => /429/.test(error.message) && !error.message.includes(image))

    let anthropicText = ''
    await streamChat(
      {
        settings: {
          provider: 'anthropic',
          baseUrl: base,
          apiKey: 'key',
          model: 'mock',
        },
        system: '你是数学助教',
        messages: [{ role: 'user', content: '求导', images: [image] }],
      },
      { signal, onDelta: (text) => (anthropicText += text) },
    )

    assert.strictEqual(anthropicText, '$$2x$$')
    assert.strictEqual(anthropicBody.system, '你是数学助教')
    assert.strictEqual(anthropicBody.messages[0].content[0].type, 'image')
    assert.strictEqual(anthropicBody.messages[0].content[0].source.data, 'AAAA')
    assert.strictEqual(anthropicBody.messages[0].content[1].type, 'text')

    // Codex（ChatGPT 订阅）：fixture auth.json + 本地 mock SSE
    const previousCodexHome = process.env.CODEX_HOME
    const codexHome = fs.mkdtempSync(path.join(os.tmpdir(), 'mathnote-codex-test-'))
    const accountId = 'acct-mock-123'
    const exp = Math.floor(Date.now() / 1000) + 3600
    const accessToken = fakeJwt({
      exp,
      'https://api.openai.com/auth': {
        chatgpt_account_id: accountId,
        chatgpt_plan_type: 'plus',
      },
    })
    const idToken = fakeJwt({
      email: 'tester@example.com',
      'https://api.openai.com/auth': {
        chatgpt_account_id: accountId,
        chatgpt_plan_type: 'plus',
      },
    })
    fs.writeFileSync(
      path.join(codexHome, 'auth.json'),
      JSON.stringify({
        auth_mode: 'chatgpt',
        OPENAI_API_KEY: null,
        tokens: {
          id_token: idToken,
          access_token: accessToken,
          refresh_token: 'mock-refresh',
          account_id: accountId,
        },
      }),
    )
    process.env.CODEX_HOME = codexHome

    try {
      let codexText = ''
      const sessionId = 'session-codex-test'
      await streamChat(
        {
          settings: {
            presetId: 'codex',
            provider: 'codex',
            baseUrl: `${base}/codex`,
            apiKey: '',
            model: 'mock-codex',
          },
          system: '你是数学助教',
          sessionId,
          messages: [
            { role: 'user', content: '求导', images: [image] },
            { role: 'assistant', content: '上一轮回答' },
            { role: 'user', content: '再解释一下' },
          ],
        },
        { signal, onDelta: (text) => (codexText += text) },
      )

      assert.strictEqual(codexText, '$$x^2$$ 的导数是 $$2x$$')
      assert.strictEqual(codexRequest.headers.authorization, `Bearer ${accessToken}`)
      assert.strictEqual(codexRequest.headers['chatgpt-account-id'], accountId)
      assert.strictEqual(codexRequest.headers.originator, 'mathnote')
      assert.strictEqual(codexRequest.headers['openai-beta'], 'responses=experimental')
      assert.strictEqual(codexRequest.headers['session-id'], sessionId)
      assert.ok(String(codexRequest.headers.accept).includes('text/event-stream'))
      assert.strictEqual(codexRequest.body.model, 'mock-codex')
      assert.strictEqual(codexRequest.body.store, false)
      assert.strictEqual(codexRequest.body.stream, true)
      assert.strictEqual(codexRequest.body.prompt_cache_key, sessionId)
      assert.strictEqual(codexRequest.body.input[0].role, 'developer')
      assert.strictEqual(codexRequest.body.input[0].content[0].text, '你是数学助教')
      assert.strictEqual(codexRequest.body.input[1].role, 'user')
      assert.deepStrictEqual(codexRequest.body.input[1].content[0], {
        type: 'input_text',
        text: '求导',
      })
      assert.deepStrictEqual(codexRequest.body.input[1].content[1], {
        type: 'input_image',
        image_url: image,
        detail: 'auto',
      })
      assert.deepStrictEqual(codexRequest.body.input[2], {
        role: 'assistant',
        content: [{ type: 'output_text', text: '上一轮回答' }],
      })
      assert.strictEqual(codexRequest.body.input[3].content[0].text, '再解释一下')

      let codexError = null
      try {
        await streamChat(
          {
            settings: {
              presetId: 'codex',
              provider: 'codex',
              baseUrl: `${base}/codex-error`,
              apiKey: '',
              model: 'mock-codex',
            },
            system: '你是数学助教',
            messages: [{ role: 'user', content: '触发错误' }],
          },
          { signal, onDelta: () => {} },
        )
      } catch (error) {
        codexError = error
      }
      assert.ok(codexError, 'response.failed 应该抛出错误')
      assert.ok(codexError.message.includes('mock upstream failure'), codexError.message)
      assert.ok(codexErrorRequest)

      // Codex 401：强制刷新令牌后自动重试一次，并把新令牌写回 auth.json
      codex401OldToken = accessToken
      const refreshedAccountId = 'acct-mock-123'
      const refreshedAccess = fakeJwt({
        exp: Math.floor(Date.now() / 1000) + 7200,
        'https://api.openai.com/auth': {
          chatgpt_account_id: refreshedAccountId,
          chatgpt_plan_type: 'plus',
        },
      })
      const refreshedId = fakeJwt({
        email: 'refreshed@example.com',
        'https://api.openai.com/auth': {
          chatgpt_account_id: refreshedAccountId,
          chatgpt_plan_type: 'plus',
        },
      })
      const realFetch = globalThis.fetch
      globalThis.fetch = async (url, init) => {
        if (String(url) === 'https://auth.openai.com/oauth/token') {
          const body = new URLSearchParams(init.body)
          assert.strictEqual(body.get('grant_type'), 'refresh_token')
          assert.strictEqual(body.get('refresh_token'), 'mock-refresh')
          return new Response(
            JSON.stringify({
              access_token: refreshedAccess,
              refresh_token: 'mock-refresh-2',
              id_token: refreshedId,
              expires_in: 7200,
            }),
            { status: 200, headers: { 'content-type': 'application/json' } },
          )
        }
        return realFetch(url, init)
      }
      try {
        let refreshedText = ''
        await streamChat(
          {
            settings: {
              presetId: 'codex',
              provider: 'codex',
              baseUrl: `${base}/codex-401`,
              apiKey: '',
              model: 'mock-codex',
            },
            system: '你是数学助教',
            messages: [{ role: 'user', content: '测试 401 重试' }],
          },
          { signal, onDelta: (text) => (refreshedText += text) },
        )
        assert.strictEqual(refreshedText, '重试成功')
        assert.deepStrictEqual(codex401Requests, [
          `Bearer ${accessToken}`,
          `Bearer ${refreshedAccess}`,
        ])
        const storedAfterRefresh = JSON.parse(
          fs.readFileSync(path.join(codexHome, 'auth.json'), 'utf8'),
        )
        assert.strictEqual(storedAfterRefresh.tokens.access_token, refreshedAccess)
        assert.strictEqual(storedAfterRefresh.tokens.refresh_token, 'mock-refresh-2')
      } finally {
        globalThis.fetch = realFetch
      }

      console.log('AI stream tests passed')
      console.log('  openai    :', JSON.stringify(openaiText))
      console.log('  anthropic :', JSON.stringify(anthropicText))
      console.log('  codex     :', JSON.stringify(codexText))
    } finally {
      if (previousCodexHome === undefined) delete process.env.CODEX_HOME
      else process.env.CODEX_HOME = previousCodexHome
      fs.rmSync(codexHome, { recursive: true, force: true })
    }
  } catch (error) {
    console.error('AI stream tests failed')
    console.error(error)
    process.exitCode = 1
  } finally {
    server.close()
  }
})
