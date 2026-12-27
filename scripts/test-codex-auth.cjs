const fs = require('node:fs')
const os = require('node:os')
const path = require('node:path')
const http = require('node:http')
const assert = require('node:assert')

function httpGet(url) {
  return new Promise((resolve, reject) => {
    const request = http.get(url, (response) => {
      let body = ''
      response.setEncoding('utf8')
      response.on('data', (chunk) => (body += chunk))
      response.on('end', () => resolve({ status: response.statusCode, body }))
    })
    request.on('error', reject)
  })
}

function fakeJwt(payload) {
  const encode = (value) => Buffer.from(JSON.stringify(value)).toString('base64url')
  return `${encode({ alg: 'none', typ: 'JWT' })}.${encode(payload)}.test-signature`
}

function makeTokens(overrides = {}) {
  const accountId = overrides.accountId || 'acct-codex-test'
  return {
    id_token: fakeJwt({
      email: overrides.email || 'codex@example.com',
      'https://api.openai.com/auth': {
        chatgpt_account_id: accountId,
        chatgpt_plan_type: overrides.plan || 'plus',
      },
    }),
    access_token: fakeJwt({
      exp: overrides.exp ?? Math.floor(Date.now() / 1000) + 3600,
      'https://api.openai.com/auth': {
        chatgpt_account_id: accountId,
        chatgpt_plan_type: overrides.plan || 'plus',
      },
    }),
    refresh_token: overrides.refresh || 'refresh-token-1',
    account_id: accountId,
    oauth_provenance: {
      issuer: 'https://auth.openai.com',
      client_id: 'app_EMoamEEZ73f0CkXaXp7hrann',
    },
  }
}

async function main() {
  const codexHome = fs.mkdtempSync(path.join(os.tmpdir(), 'mathnote-codex-auth-'))
  const previousCodexHome = process.env.CODEX_HOME
  const realFetch = globalThis.fetch
  process.env.CODEX_HOME = codexHome

  try {
    const authFile = path.join(codexHome, 'auth.json')
    const expiredTokens = makeTokens({
      exp: Math.floor(Date.now() / 1000) - 60,
      email: 'old@example.com',
    })
    fs.writeFileSync(
      authFile,
      JSON.stringify(
        {
          auth_mode: 'chatgpt',
          OPENAI_API_KEY: null,
          custom_preserved: { ok: true },
          tokens: expiredTokens,
          last_refresh: '2020-01-01T00:00:00.000Z',
        },
        null,
        2,
      ),
    )

    const codex = require('../electron/codex-auth.cjs')

    const before = codex.getCodexStatus()
    assert.strictEqual(before.loggedIn, true)
    assert.strictEqual(before.needsRefresh, true)
    assert.strictEqual(before.email, 'old@example.com')
    assert.strictEqual(before.plan, 'plus')
    assert.strictEqual(before.accountId, 'acct-codex-test')
    assert.strictEqual(before.canRefresh, true)

    const refreshCalls = []
    let nextTokens = makeTokens({ email: 'new@example.com', refresh: 'refresh-token-2' })
    globalThis.fetch = async (url, init) => {
      assert.strictEqual(String(url), 'https://auth.openai.com/oauth/token')
      const body = new URLSearchParams(init.body)
      refreshCalls.push({
        method: init.method,
        contentType: init.headers['content-type'],
        body,
      })
      return new Response(
        JSON.stringify({
          access_token: nextTokens.access_token,
          refresh_token: nextTokens.refresh_token,
          id_token: nextTokens.id_token,
          expires_in: 3600,
        }),
        { status: 200, headers: { 'content-type': 'application/json' } },
      )
    }

    const credentials = await codex.getCodexAuth()
    assert.strictEqual(credentials.accessToken, nextTokens.access_token)
    assert.strictEqual(credentials.accountId, 'acct-codex-test')
    assert.strictEqual(refreshCalls.length, 1)
    assert.strictEqual(refreshCalls[0].method, 'POST')
    assert.strictEqual(refreshCalls[0].contentType, 'application/x-www-form-urlencoded')
    assert.strictEqual(refreshCalls[0].body.get('grant_type'), 'refresh_token')
    assert.strictEqual(refreshCalls[0].body.get('refresh_token'), 'refresh-token-1')
    assert.strictEqual(refreshCalls[0].body.get('client_id'), 'app_EMoamEEZ73f0CkXaXp7hrann')

    let stored = JSON.parse(fs.readFileSync(authFile, 'utf8'))
    assert.strictEqual(stored.auth_mode, 'chatgpt')
    assert.strictEqual(stored.tokens.access_token, nextTokens.access_token)
    assert.strictEqual(stored.tokens.refresh_token, 'refresh-token-2')
    assert.strictEqual(stored.tokens.id_token, nextTokens.id_token)
    assert.strictEqual(stored.tokens.account_id, 'acct-codex-test')
    assert.deepStrictEqual(stored.tokens.oauth_provenance, expiredTokens.oauth_provenance)
    assert.deepStrictEqual(stored.custom_preserved, { ok: true })
    assert.notStrictEqual(stored.last_refresh, '2020-01-01T00:00:00.000Z')

    const after = codex.getCodexStatus()
    assert.strictEqual(after.needsRefresh, false)
    assert.strictEqual(after.email, 'new@example.com')

    // 401 强制刷新：不走本地过期判断，直接用当前 refresh_token 换新令牌
    nextTokens = makeTokens({ email: 'forced@example.com', refresh: 'refresh-token-3' })
    const forced = await codex.getCodexAuth({ forceRefresh: true })
    assert.strictEqual(refreshCalls.length, 2)
    assert.strictEqual(refreshCalls[1].body.get('refresh_token'), 'refresh-token-2')
    assert.strictEqual(forced.accessToken, nextTokens.access_token)
    stored = JSON.parse(fs.readFileSync(authFile, 'utf8'))
    assert.strictEqual(stored.tokens.refresh_token, 'refresh-token-3')

    // 刷新失败时给出可操作的错误信息，不破坏原登录文件
    globalThis.fetch = async () =>
      new Response(JSON.stringify({ error: 'invalid_grant', error_description: 'refresh token reused' }), {
        status: 400,
        headers: { 'content-type': 'application/json' },
      })
    let refreshError = null
    try {
      await codex.getCodexAuth({ forceRefresh: true })
    } catch (error) {
      refreshError = error
    }
    assert.ok(refreshError, '刷新失败应该抛错')
    assert.ok(refreshError.message.includes('refresh token reused'), refreshError.message)
    assert.ok(refreshError.message.includes('codex login'), refreshError.message)
    stored = JSON.parse(fs.readFileSync(authFile, 'utf8'))
    assert.strictEqual(stored.tokens.refresh_token, 'refresh-token-3')

    // 未登录提示
    fs.rmSync(authFile)
    const missing = codex.getCodexStatus()
    assert.strictEqual(missing.loggedIn, false)
    let noLoginError = null
    try {
      await codex.getCodexAuth()
    } catch (error) {
      noLoginError = error
    }
    assert.ok(noLoginError && noLoginError.message.includes('codex login'), String(noLoginError))

    // 浏览器登录：生成 PKCE 授权链接、监听回调端口、取消会话
    const started = await codex.startCodexLogin()
    const url = new URL(started.authUrl)
    assert.strictEqual(`${url.origin}${url.pathname}`, 'https://auth.openai.com/oauth/authorize')
    assert.strictEqual(url.searchParams.get('response_type'), 'code')
    assert.strictEqual(url.searchParams.get('client_id'), 'app_EMoamEEZ73f0CkXaXp7hrann')
    assert.strictEqual(url.searchParams.get('redirect_uri'), 'http://localhost:1455/auth/callback')
    assert.strictEqual(url.searchParams.get('scope'), 'openid profile email offline_access')
    assert.strictEqual(url.searchParams.get('code_challenge_method'), 'S256')
    assert.ok((url.searchParams.get('code_challenge') || '').length >= 40)
    assert.ok((url.searchParams.get('state') || '').length >= 16)
    assert.strictEqual(url.searchParams.get('codex_cli_simplified_flow'), 'true')
    assert.strictEqual(url.searchParams.get('originator'), 'mathnote')
    assert.strictEqual(typeof started.callbackReady, 'boolean')
    assert.strictEqual(codex.getCodexLoginState(started.id).status, 'pending')
    assert.strictEqual(codex.cancelCodexLogin(started.id), true)
    assert.strictEqual(codex.getCodexLoginState(started.id).status, 'expired')

    // 模拟浏览器回调：授权码换令牌并写入 auth.json
    const loginRequests = []
    const loginTokens = makeTokens({ email: 'login@example.com', refresh: 'login-refresh-1' })
    globalThis.fetch = async (url, init) => {
      assert.strictEqual(String(url), 'https://auth.openai.com/oauth/token')
      const body = new URLSearchParams(init.body)
      loginRequests.push(body)
      return new Response(
        JSON.stringify({
          access_token: loginTokens.access_token,
          refresh_token: loginTokens.refresh_token,
          id_token: loginTokens.id_token,
          expires_in: 3600,
        }),
        { status: 200, headers: { 'content-type': 'application/json' } },
      )
    }

    const browserLogin = await codex.startCodexLogin()
    assert.strictEqual(browserLogin.callbackReady, true)
    const browserState = new URL(browserLogin.authUrl).searchParams.get('state')
    const callback = await httpGet(
      `http://127.0.0.1:1455/auth/callback?code=browser-code&state=${browserState}`,
    )
    assert.strictEqual(callback.status, 200)
    assert.ok(callback.body.includes('登录成功'))
    const completed = codex.getCodexLoginState(browserLogin.id)
    assert.strictEqual(completed.status, 'completed')
    assert.strictEqual(completed.codex.loggedIn, true)
    assert.strictEqual(completed.codex.email, 'login@example.com')
    assert.strictEqual(loginRequests.length, 1)
    assert.strictEqual(loginRequests[0].get('grant_type'), 'authorization_code')
    assert.strictEqual(loginRequests[0].get('code'), 'browser-code')
    assert.strictEqual(loginRequests[0].get('redirect_uri'), 'http://localhost:1455/auth/callback')
    assert.strictEqual(loginRequests[0].get('client_id'), 'app_EMoamEEZ73f0CkXaXp7hrann')
    assert.ok((loginRequests[0].get('code_verifier') || '').length >= 40)
    stored = JSON.parse(fs.readFileSync(authFile, 'utf8'))
    assert.strictEqual(stored.auth_mode, 'chatgpt')
    assert.strictEqual(stored.tokens.access_token, loginTokens.access_token)
    assert.strictEqual(stored.tokens.refresh_token, 'login-refresh-1')
    assert.strictEqual(stored.tokens.account_id, 'acct-codex-test')

    // 端口占用 / 浏览器没跳回时：手动粘贴回调地址
    const manualLogin = await codex.startCodexLogin()
    const manualState = new URL(manualLogin.authUrl).searchParams.get('state')
    let stateError = null
    try {
      await codex.submitCodexLogin(
        manualLogin.id,
        'http://localhost:1455/auth/callback?code=wrong&state=not-the-state',
      )
    } catch (error) {
      stateError = error
    }
    assert.ok(stateError && stateError.message.includes('state'), String(stateError))
    assert.strictEqual(codex.getCodexLoginState(manualLogin.id).status, 'pending')
    const manual = await codex.submitCodexLogin(
      manualLogin.id,
      `http://localhost:1455/auth/callback?code=manual-code&state=${manualState}`,
    )
    assert.strictEqual(manual.status, 'completed')
    assert.strictEqual(loginRequests.length, 2)
    assert.strictEqual(loginRequests[1].get('code'), 'manual-code')

    console.log('Codex auth tests passed')
    console.log('  status   : email/plan/refresh 判断正常')
    console.log('  refresh  : 刷新令牌并写回 auth.json，保留其它字段')
    console.log('  login    : PKCE 回调、授权码换令牌、手动粘贴回调地址均正常')
  } finally {
    globalThis.fetch = realFetch
    if (previousCodexHome === undefined) delete process.env.CODEX_HOME
    else process.env.CODEX_HOME = previousCodexHome
    fs.rmSync(codexHome, { recursive: true, force: true })
  }
}

main().catch((error) => {
  console.error('Codex auth tests failed')
  console.error(error)
  process.exitCode = 1
})
