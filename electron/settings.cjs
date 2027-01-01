const fs = require('node:fs')
const path = require('node:path')
const { app, safeStorage } = require('electron')

const DEFAULTS = {
  presetId: 'deepseek',
  provider: 'openai',
  baseUrl: 'https://api.deepseek.com/v1',
  model: 'deepseek-chat',
  apiKey: '',
}

function settingsPath() {
  return path.join(app.getPath('userData'), 'settings.json')
}

function getSettings() {
  try {
    const raw = JSON.parse(fs.readFileSync(settingsPath(), 'utf8'))
    const out = { ...DEFAULTS, ...raw }
    if (!raw.presetId) out.presetId = 'custom'
    delete out.apiKeyEnc

    if (raw.apiKeyEnc) {
      try {
        out.apiKey = safeStorage.decryptString(Buffer.from(raw.apiKeyEnc, 'base64'))
      } catch {
        out.apiKey = ''
      }
    }
    return out
  } catch {
    return { ...DEFAULTS }
  }
}

function setSettings(settings) {
  const { apiKey, ...rest } = settings || {}
  const data = { ...DEFAULTS, ...rest }
  delete data.apiKeyEnc

  if (apiKey) {
    // Never fall back to writing a plaintext key. The editor keeps the
    // settings in memory and tells the user if secure storage is unavailable.
    if (!safeStorage.isEncryptionAvailable() ||
        (process.platform === 'linux' && safeStorage.getSelectedStorageBackend() === 'basic_text')) {
      throw new Error('系统密钥存储不可用')
    }
    data.apiKeyEnc = safeStorage.encryptString(apiKey).toString('base64')
  }

  fs.mkdirSync(path.dirname(settingsPath()), { recursive: true })
  fs.writeFileSync(settingsPath(), JSON.stringify(data, null, 2), { mode: 0o600 })
  return getSettings()
}

module.exports = { getSettings, setSettings, DEFAULTS }
