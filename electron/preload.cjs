const { contextBridge, ipcRenderer } = require('electron')

/** 主进程把结果包成 { ok, data | error }，这里拆开并抛出干净的 Error */
async function invokeCodex(channel, ...args) {
  const result = await ipcRenderer.invoke(channel, ...args)
  if (result && typeof result === 'object' && 'ok' in result) {
    if (!result.ok) throw new Error(result.error || 'Codex 请求失败')
    return result.data
  }
  return result
}

contextBridge.exposeInMainWorld('mathnote', {
  platform: process.platform,

  savePng: (dataUrl) => ipcRenderer.invoke('save-png', dataUrl),

  getSettings: () => ipcRenderer.invoke('settings:get'),
  setSettings: (settings) => ipcRenderer.invoke('settings:set', settings),
  openPdf: () => ipcRenderer.invoke('dialog:open-pdf'),
  saveDocument: (payload) => ipcRenderer.invoke('document:save', payload),
  openDocument: () => ipcRenderer.invoke('document:open'),
  openDocumentPath: (filePath) => ipcRenderer.invoke('document:open-path', filePath),
  confirmDiscard: () => ipcRenderer.invoke('dialog:confirm-discard'),
  setDocumentDirty: (dirty) => ipcRenderer.send('document:dirty', dirty),

  codexStatus: () => invokeCodex('codex:status'),
  codexLoginStart: () => invokeCodex('codex:login-start'),
  codexLoginState: (id) => invokeCodex('codex:login-state', id),
  codexLoginSubmit: (id, input) => invokeCodex('codex:login-submit', { id, input }),
  codexLoginCancel: (id) => invokeCodex('codex:login-cancel', id),

  /**
   * 启动一次流式对话，返回取消函数。
   * handlers: { onDelta(text), onDone(), onError(message) }
   */
  chat: (request, handlers) => {
    const id = `chat-${Date.now()}-${Math.random().toString(36).slice(2, 9)}`

    const cleanup = () => ipcRenderer.removeListener('ai:event', listener)
    const listener = (_event, msg) => {
      if (!msg || msg.id !== id) return
      if (msg.type === 'delta') handlers.onDelta?.(msg.text)
      else if (msg.type === 'done') {
        cleanup()
        handlers.onDone?.()
      } else if (msg.type === 'error') {
        cleanup()
        handlers.onError?.(msg.message, msg.aborted)
      }
    }

    ipcRenderer.on('ai:event', listener)
    ipcRenderer.send('ai:start', { id, request })

    return () => {
      cleanup()
      ipcRenderer.send('ai:cancel', { id })
    }
  },

  windowControls: {
    minimize: () => ipcRenderer.send('window:minimize'),
    toggleMaximize: () => ipcRenderer.send('window:toggle-maximize'),
    close: () => ipcRenderer.send('window:close'),
    isMaximized: () => ipcRenderer.invoke('window:is-maximized'),
    onMaximizeChange: (callback) => {
      const listener = (_event, maximized) => callback(maximized)
      ipcRenderer.on('window:maximized', listener)
      return () => ipcRenderer.removeListener('window:maximized', listener)
    },
  },
})
