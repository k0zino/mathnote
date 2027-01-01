const { app, BrowserWindow, ipcMain, dialog, nativeTheme, shell } = require('electron')
const path = require('node:path')
const fs = require('node:fs/promises')
const { getSettings, setSettings } = require('./settings.cjs')
const { streamChat } = require('./ai.cjs')
const codexAuth = require('./codex-auth.cjs')

// macOS 菜单栏 / 关于面板显示应用名（开发模式默认是 Electron）
if (process.platform === 'darwin') app.setName('MathNote')

// 应用是浅色 UI：同步 Chromium 原生控件/颜色提供器为浅色，
// 否则系统深色模式下 WCO 按钮的悬停底色会是白色，在白色标题栏上不可见。
nativeTheme.themeSource = 'light'

const devUrl = !app.isPackaged && process.env.VITE_DEV_SERVER_URL
const activeChats = new Map()
const dirtyDocuments = new Map()
const closePrompts = new Set()

function createWindow() {
  const win = new BrowserWindow({
    width: 1560,
    height: 1000,
    minWidth: 1000,
    minHeight: 640,
    title: 'MathNote',
    // 自绘标题栏内容，窗口按钮由系统绘制（Window Controls Overlay）
    titleBarStyle: 'hidden',
    ...(process.platform === 'darwin'
      ? {
          // 让红绿灯按钮在 40px 自定义标题栏里垂直居中
          trafficLightPosition: { x: 14, y: 13 },
        }
      : {
          titleBarOverlay: {
            // 不透明背景色：系统据此计算最小化/最大化的悬停底色
            color: '#ffffff',
            symbolColor: '#3a3f46',
            height: 40,
          },
        }),
    roundedCorners: true,
    backgroundColor: '#ffffff',
    hasShadow: true,
    webPreferences: {
      preload: path.join(__dirname, 'preload.cjs'),
      contextIsolation: true,
      nodeIntegration: false,
      sandbox: true,
    },
  })

  // Documents and answers stay in the workspace. OAuth is opened explicitly
  // by the main process, never via renderer links or a secondary window.
  win.webContents.setWindowOpenHandler(() => ({ action: 'deny' }))
  win.webContents.on('will-navigate', event => event.preventDefault())
  const sender = win.webContents
  sender.once('destroyed', () => {
    for (const chat of activeChats.values()) {
      if (chat.sender === sender) chat.controller.abort()
    }
  })

  if (devUrl) {
    win.loadURL(devUrl)
  } else {
    win.loadFile(path.join(__dirname, '..', 'dist', 'index.html'))
  }

  win.on('maximize', () => win.webContents.send('window:maximized', true))
  win.on('unmaximize', () => win.webContents.send('window:maximized', false))
  win.on('enter-full-screen', () => win.webContents.send('window:maximized', true))
  win.on('leave-full-screen', () => win.webContents.send('window:maximized', false))

  win.on('close', (event) => {
    if (!dirtyDocuments.get(win.id)) return
    event.preventDefault()
    if (closePrompts.has(win.id)) return

    closePrompts.add(win.id)
    dialog
      .showMessageBox(win, {
        type: 'warning',
        title: '未保存的修改',
        message: '当前笔记还有未保存的修改，确定要关闭吗？',
        buttons: ['取消', '丢弃修改并关闭'],
        defaultId: 0,
        cancelId: 0,
        noLink: true,
      })
      .then(({ response }) => {
        if (response === 1) {
          dirtyDocuments.set(win.id, false)
          win.close()
        }
      })
      .finally(() => closePrompts.delete(win.id))
  })
  win.on('closed', () => {
    dirtyDocuments.delete(win.id)
    closePrompts.delete(win.id)
  })
}

app.whenReady().then(() => {
  createWindow()
  app.on('activate', () => {
    if (BrowserWindow.getAllWindows().length === 0) createWindow()
  })
})

app.on('window-all-closed', () => {
  if (process.platform !== 'darwin') app.quit()
})

// ------------------------------------------------------------------ 窗口

function windowFrom(event) {
  return BrowserWindow.fromWebContents(event.sender)
}

ipcMain.on('window:minimize', (event) => windowFrom(event)?.minimize())

ipcMain.on('window:toggle-maximize', (event) => {
  const win = windowFrom(event)
  if (!win) return
  if (win.isMaximized()) win.unmaximize()
  else win.maximize()
})

ipcMain.on('window:close', (event) => windowFrom(event)?.close())

ipcMain.on('document:dirty', (event, dirty) => {
  const win = windowFrom(event)
  if (win) dirtyDocuments.set(win.id, Boolean(dirty))
})

ipcMain.handle('window:is-maximized', (event) => {
  return Boolean(windowFrom(event)?.isMaximized())
})

// ------------------------------------------------------------------ 文件

ipcMain.handle('save-png', async (_event, dataUrl) => {
  const { canceled, filePath } = await dialog.showSaveDialog({
    title: '保存选区',
    defaultPath: 'selection.png',
    filters: [{ name: 'PNG', extensions: ['png'] }],
  })
  if (canceled || !filePath) return null

  const base64 = String(dataUrl).replace(/^data:image\/png;base64,/, '')
  await fs.writeFile(filePath, Buffer.from(base64, 'base64'))
  return filePath
})

// ------------------------------------------------------------------ 设置

ipcMain.handle('settings:get', () => getSettings())
ipcMain.handle('settings:set', (_event, settings) => setSettings(settings))

ipcMain.handle('dialog:open-pdf', async () => {
  const { canceled, filePaths } = await dialog.showOpenDialog({
    title: '导入 PDF',
    properties: ['openFile'],
    filters: [{ name: 'PDF', extensions: ['pdf'] }],
  })
  if (canceled || filePaths.length === 0) return null

  const filePath = filePaths[0]
  if ((await fs.stat(filePath)).size > 200 * 1024 * 1024) throw new Error('PDF 文件不能超过 200 MB')
  const data = await fs.readFile(filePath)
  return { name: path.basename(filePath), data }
})

ipcMain.handle('document:save', async (_event, payload) => {
  let filePath = payload.filePath
  if (!filePath) {
    const result = await dialog.showSaveDialog({
      title: '保存 MathNote 笔记',
      defaultPath: `${payload.suggestedName || '未命名笔记'}.mnote`,
      filters: [{ name: 'MathNote 笔记', extensions: ['mnote'] }],
    })
    if (result.canceled) return null
    filePath = result.filePath
  }
  if (!filePath) return null

  await fs.writeFile(filePath, Buffer.from(payload.data))
  return { path: filePath, name: path.basename(filePath) }
})

ipcMain.handle('document:open', async () => {
  const { canceled, filePaths } = await dialog.showOpenDialog({
    title: '打开 MathNote 笔记',
    properties: ['openFile'],
    filters: [{ name: 'MathNote 笔记', extensions: ['mnote'] }],
  })
  if (canceled || filePaths.length === 0) return null

  const filePath = filePaths[0]
  const data = await fs.readFile(filePath)
  return { path: filePath, name: path.basename(filePath), data }
})

ipcMain.handle('document:open-path', async (_event, filePath) => {
  if (typeof filePath !== 'string' || !filePath) return null
  const data = await fs.readFile(filePath)
  return { path: filePath, name: path.basename(filePath), data }
})

ipcMain.handle('dialog:confirm-discard', async (event) => {
  const win = BrowserWindow.fromWebContents(event.sender)
  if (!win) return false
  const { response } = await dialog.showMessageBox(win, {
    type: 'warning',
    title: '未保存的修改',
    message: '当前笔记有未保存的修改，继续操作会丢弃这些修改。',
    buttons: ['取消', '丢弃修改并继续'],
    defaultId: 0,
    cancelId: 0,
    noLink: true,
  })
  return response === 1
})

// ------------------------------------------------------------------ AI

ipcMain.on('ai:start', (event, { id, request }) => {
  if (activeChats.has(id)) return
  const controller = new AbortController()
  activeChats.set(id, { controller, sender: event.sender })

  // Subscription credentials are always for the built-in Codex endpoint.
  if (request.settings?.provider === 'codex') request.settings.baseUrl = codexAuth.CODEX_BASE_URL

  const send = (type, payload = {}) => {
    if (!event.sender.isDestroyed()) {
      event.sender.send('ai:event', { id, type, ...payload })
    }
  }

  streamChat(request, {
    signal: controller.signal,
    onDelta: (text) => send('delta', { text }),
  })
    .then(() => send('done'))
    .catch((error) => {
      const aborted = error?.name === 'AbortError'
      send('error', {
        message: aborted ? '已停止生成' : String(error?.message || error),
        aborted,
      })
    })
    .finally(() => activeChats.delete(id))
})

ipcMain.on('ai:cancel', (event, { id }) => {
  const chat = activeChats.get(id)
  if (chat?.sender === event.sender) chat.controller.abort()
})

// ------------------------------------------------------------------ Codex 登录

function codexResult(fn) {
  return Promise.resolve()
    .then(fn)
    .then((data) => ({ ok: true, data }))
    .catch((error) => ({ ok: false, error: String(error?.message || error) }))
}

ipcMain.handle('codex:status', () => codexResult(() => codexAuth.getCodexStatus()))

ipcMain.handle('codex:login-start', () =>
  codexResult(async () => {
    const started = await codexAuth.startCodexLogin()
    try {
      await shell.openExternal(started.authUrl)
    } catch {
      // 浏览器没打开时用户仍可复制回调地址，手动完成
    }
    return started
  }),
)

ipcMain.handle('codex:login-state', (_event, id) =>
  codexResult(() => codexAuth.getCodexLoginState(id)),
)

ipcMain.handle('codex:login-submit', (_event, payload) =>
  codexResult(() => codexAuth.submitCodexLogin(payload?.id, payload?.input)),
)

ipcMain.handle('codex:login-cancel', (_event, id) =>
  codexResult(() => codexAuth.cancelCodexLogin(id)),
)
