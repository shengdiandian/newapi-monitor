const { app, BrowserWindow, ipcMain, screen, Menu, Tray, nativeImage, dialog } = require('electron')
const fs = require('fs')
const path = require('path')
const os = require('os')

let mainWindow = null
let rankingWindow = null
let settingsWindow = null
let tray = null
let timer = null
let rankingTimer = null
let isRefreshing = false
let isRefreshingRankings = false
let hovered = false
let tick = 0

const sizes = {
  ultra: { height: 30, minWidth: 124, labelFont: 9, numberFont: 12, spacing: 6, padding: 8, divider: 12 },
  small: { height: 34, minWidth: 148, labelFont: 10.5, numberFont: 14, spacing: 9, padding: 12, divider: 15 },
  medium: { height: 42, minWidth: 180, labelFont: 12, numberFont: 17, spacing: 12, padding: 16, divider: 19 },
}

function configPath() {
  return path.join(os.homedir(), '.config', 'newapi-widget', 'config.json')
}

function defaultSettings() {
  return { sites: [], activeSiteId: null, style: 'system', size: 'ultra', alwaysOnTop: true, showOnAllSpaces: true }
}

function normalizeURL(raw) {
  try {
    const url = new URL(String(raw || '').trim())
    if (url.protocol !== 'http:' && url.protocol !== 'https:') return null
    url.search = ''
    url.hash = ''
    return url.toString().replace(/\/+$/, '')
  } catch {
    return null
  }
}

function siteNameFromURL(raw) {
  try { return new URL(raw).host || '默认站点' } catch { return '默认站点' }
}

function loadSettings() {
  const file = configPath()
  if (!fs.existsSync(file)) return defaultSettings()
  try {
    const parsed = JSON.parse(fs.readFileSync(file, 'utf8'))
    if (Array.isArray(parsed.sites)) {
      return { ...defaultSettings(), ...parsed }
    }
    if (parsed.url && parsed.token) {
      const site = { id: Date.now().toString(36) + Math.random().toString(36).slice(2), name: siteNameFromURL(parsed.url), url: parsed.url, token: parsed.token }
      const settings = { ...defaultSettings(), sites: [site], activeSiteId: site.id }
      saveSettings(settings)
      return settings
    }
  } catch {}
  return defaultSettings()
}

function saveSettings(settings) {
  const file = configPath()
  try {
    fs.mkdirSync(path.dirname(file), { recursive: true })
    fs.writeFileSync(file, JSON.stringify(settings, null, 2))
  } catch {}
}

function state() {
  return { settings, activeSite: activeSite(), stats: lastStats, ranking: lastRanking, rankingError: rankingError }
}

function activeSite() {
  if (!settings.activeSiteId) return settings.sites[0] || null
  return settings.sites.find(site => site.id === settings.activeSiteId) || settings.sites[0] || null
}

let settings = defaultSettings()
let lastStats = { rpm: '--', tpm: '--', error: '', updatedAt: 0 }
let lastRanking = { users: [], models: [] }
let rankingError = ''

function formatNumber(value) {
  return Math.round(Math.max(0, Number(value) || 0)).toLocaleString('en-US')
}

function siteBase(site) {
  return String(site.url || '').trim().replace(/\/+$/, '')
}

async function jsonFetch(url, token) {
  const response = await fetch(url, {
    headers: { Authorization: `Bearer ${token}`, Accept: 'application/json' },
    signal: AbortSignal.timeout(8000),
  })
  if (!response.ok) throw new Error(response.status === 401 || response.status === 403 ? '访问令牌无效或无管理员权限' : `HTTP ${response.status}`)
  return response.json()
}

async function refreshStats() {
  if (isRefreshing) return
  const site = activeSite()
  if (!site) {
    lastStats = { rpm: '--', tpm: '--', error: '未配置站点', updatedAt: 0 }
    broadcast()
    return
  }
  isRefreshing = true
  try {
    const end = Math.floor(Date.now() / 1000)
    const payload = await jsonFetch(`${siteBase(site)}/api/log/stat?type=2&start_timestamp=${end - 60}&end_timestamp=${end}`, site.token)
    if (!payload || payload.success !== true || !payload.data) throw new Error(payload?.message || '接口返回失败')
    lastStats = { rpm: formatNumber(payload.data.rpm), tpm: formatNumber(payload.data.tpm), error: '', updatedAt: Date.now() }
  } catch (error) {
    lastStats = { ...lastStats, error: error.message || '请求失败', updatedAt: Date.now() }
  } finally {
    isRefreshing = false
    broadcast()
  }
}

async function refreshRankings() {
  if (isRefreshingRankings) return
  const site = activeSite()
  if (!site) return
  isRefreshingRankings = true
  try {
    const end = Math.floor(Date.now() / 1000)
    const payload = await jsonFetch(`${siteBase(site)}/api/log/?type=2&start_timestamp=${end - 60}&end_timestamp=${end}&p=1&page_size=100`, site.token)
    if (!payload || payload.success !== true) throw new Error(payload?.message || '加载失败')
    const users = new Map()
    const models = new Map()
    for (const item of payload.data?.items || []) {
      const tokens = Math.max(0, Number(item.prompt_tokens) || 0) + (Number(item.completion_tokens) || 0)
      if (item.username) users.set(item.username, (users.get(item.username) || 0) + tokens)
      if (item.model_name) models.set(item.model_name, (models.get(item.model_name) || 0) + tokens)
    }
    const top = map => [...map.entries()].sort((a, b) => b[1] - a[1]).slice(0, 5).map(([name, value]) => ({ name, value: formatNumber(value) }))
    lastRanking = { users: top(users), models: top(models) }
    rankingError = ''
  } catch (error) {
    rankingError = error.message || '加载失败'
  } finally {
    isRefreshingRankings = false
    broadcast()
  }
}

function broadcast() {
  const data = state()
  for (const win of [mainWindow, rankingWindow, settingsWindow]) {
    if (win && !win.isDestroyed()) win.webContents.send('state', data)
  }
}

function openSettingsWindow() {
  if (!settingsWindow || settingsWindow.isDestroyed()) {
    settingsWindow = new BrowserWindow({
      width: 640,
      height: 420,
      minWidth: 560,
      minHeight: 380,
      title: 'NewAPI 站点管理',
      icon: path.join(__dirname, 'assets', 'icon-512.png'),
      show: false,
      webPreferences: {
        preload: path.join(__dirname, 'preload.js'),
        contextIsolation: true,
        nodeIntegration: false,
      },
    })
    settingsWindow.loadFile(path.join(__dirname, 'settings.html'))
    settingsWindow.once('ready-to-show', () => {
      settingsWindow.show()
      broadcast()
    })
    settingsWindow.on('closed', () => { settingsWindow = null })
  } else {
    settingsWindow.show()
    settingsWindow.focus()
    broadcast()
  }
}

function currentPreset() {
  return sizes[settings.size] || sizes.ultra
}

function createMainWindow() {
  const preset = currentPreset()
  const iconPath = path.join(__dirname, 'assets', 'icon-512.png')
  mainWindow = new BrowserWindow({
    width: preset.minWidth,
    height: preset.height,
    icon: iconPath,
    frame: false,
    transparent: true,
    resizable: false,
    alwaysOnTop: !!settings.alwaysOnTop,
    skipTaskbar: true,
    show: false,
    hasShadow: false,
    movable: true,
    webPreferences: {
      preload: path.join(__dirname, 'preload.js'),
      contextIsolation: true,
      nodeIntegration: false,
    },
  })
  mainWindow.setVisibleOnAllWorkspaces(!!settings.showOnAllSpaces)
  mainWindow.loadFile(path.join(__dirname, 'index.html'))
  mainWindow.once('ready-to-show', () => {
    mainWindow.showInactive()
    broadcast()
  })
  mainWindow.on('closed', () => { mainWindow = null })
}

function createRankingWindow() {
  rankingWindow = new BrowserWindow({
    width: 300,
    height: 400,
    frame: false,
    transparent: true,
    resizable: false,
    alwaysOnTop: true,
    skipTaskbar: true,
    show: false,
    focusable: false,
    webPreferences: {
      preload: path.join(__dirname, 'preload.js'),
      contextIsolation: true,
      nodeIntegration: false,
    },
  })
  rankingWindow.setIgnoreMouseEvents(true)
  rankingWindow.loadFile(path.join(__dirname, 'ranking.html'))
}

function showRankingWindow() {
  if (!rankingWindow || rankingWindow.isDestroyed()) createRankingWindow()
  const win = rankingWindow
  win.webContents.once('did-finish-load', () => {
    if (!hovered) return
    win.showInactive()
    broadcast()
    setTimeout(positionRankingWindow, 30)
  })
  if (!win.isVisible()) win.showInactive()
  positionRankingWindow()
}

function positionRankingWindow() {
  if (!mainWindow || !rankingWindow || rankingWindow.isDestroyed()) return
  const main = mainWindow.getBounds()
  const display = screen.getDisplayMatching(main).workArea
  const width = 300
  const height = 360
  let x = main.x
  if (x + width > display.x + display.width - 8) x = display.x + display.width - width - 8
  if (x < display.x + 8) x = display.x + 8
  let y = main.y - height - 8
  if (y < display.y + 8) y = main.y + main.height + 8
  rankingWindow.setBounds({ x, y, width, height })
}

function hideRankingWindow() {
  if (rankingWindow && !rankingWindow.isDestroyed()) rankingWindow.hide()
}

function buildMenu() {
  const siteItems = settings.sites.length
    ? settings.sites.map(site => ({ label: site.name, type: 'radio', checked: site.id === activeSite()?.id, click: () => { settings.activeSiteId = site.id; saveSettings(settings); resetSiteState(); refreshStats(); buildMenu() } }))
    : [{ label: '暂无站点', enabled: false }]
  const template = [
    { label: `站点：${activeSite()?.name || '未配置'}`, enabled: false },
    { type: 'separator' },
    { label: '站点', submenu: siteItems },
    { label: '管理站点…', click: () => openSettingsWindow() },
    { type: 'separator' },
    {
      label: '尺寸', submenu: [['ultra', '超小'], ['small', '小'], ['medium', '中']].map(([key, label]) => ({
        label, type: 'radio', checked: settings.size === key, click: () => { settings.size = key; saveSettings(settings); applyPreset(); buildMenu() },
      })),
    },
    {
      label: '样式', submenu: [['system', '跟随系统'], ['light', '浅色'], ['dark', '深色']].map(([key, label]) => ({
        label, type: 'radio', checked: settings.style === key, click: () => { settings.style = key; saveSettings(settings); broadcast(); buildMenu() },
      })),
    },
    { label: '始终置顶', type: 'checkbox', checked: !!settings.alwaysOnTop, click: item => { settings.alwaysOnTop = item.checked; saveSettings(settings); mainWindow?.setAlwaysOnTop(!!settings.alwaysOnTop); buildMenu() } },
    { label: '所有桌面显示', type: 'checkbox', checked: !!settings.showOnAllSpaces, click: item => { settings.showOnAllSpaces = item.checked; saveSettings(settings); mainWindow?.setVisibleOnAllWorkspaces(!!settings.showOnAllSpaces); buildMenu() } },
    { type: 'separator' },
    { label: '立即刷新', click: () => refreshStats() },
    { type: 'separator' },
    { label: '退出 NewAPI 悬浮条', click: () => app.quit() },
  ]
  Menu.setApplicationMenu(Menu.buildFromTemplate(template))
  return Menu.buildFromTemplate(template)
}

function resetSiteState() {
  lastStats = { rpm: '--', tpm: '--', error: '', updatedAt: 0 }
  lastRanking = { users: [], models: [] }
  rankingError = ''
  broadcast()
}

function applyPreset() {
  if (!mainWindow) return
  const preset = currentPreset()
  const bounds = mainWindow.getBounds()
  const width = Math.max(preset.minWidth, bounds.width)
  const height = preset.height
  mainWindow.setBounds({ x: bounds.x, y: bounds.y + (bounds.height - height), width, height })
  broadcast()
}

ipcMain.on('show-context-menu', () => {
  if (!mainWindow || mainWindow.isDestroyed()) return
  const menu = buildMenu()
  menu.popup({ window: mainWindow })
})

ipcMain.on('main-resize', (_, width) => {
  if (!mainWindow) return
  const preset = currentPreset()
  const bounds = mainWindow.getBounds()
  const nextWidth = Math.max(preset.minWidth, Math.min(320, Math.ceil(width)))
  if (bounds.width !== nextWidth || bounds.height !== preset.height) {
    mainWindow.setBounds({ x: bounds.x, y: bounds.y + (bounds.height - preset.height), width: nextWidth, height: preset.height })
  }
})

ipcMain.on('show-ranking', () => {
  hovered = true
  showRankingWindow()
  if (Date.now() - lastStats.updatedAt > 4500) refreshRankings()
  if (!rankingTimer) {
    refreshRankings()
    rankingTimer = setInterval(refreshRankings, 5000)
  }
})

ipcMain.on('hide-ranking', () => {
  hovered = false
  hideRankingWindow()
  if (rankingTimer) {
    clearInterval(rankingTimer)
    rankingTimer = null
  }
})

ipcMain.on('close-settings', () => {
  if (settingsWindow && !settingsWindow.isDestroyed()) settingsWindow.close()
})

ipcMain.on('save-settings', (_, nextSettings) => {
  settings = { ...defaultSettings(), ...nextSettings }
  saveSettings(settings)
  resetSiteState()
  if (!mainWindow) createMainWindow()
  buildMenu()
  refreshStats()
})

app.whenReady().then(() => {
  settings = loadSettings()
  if (!settings.activeSiteId || !settings.sites.some(s => s.id === settings.activeSiteId)) settings.activeSiteId = settings.sites[0]?.id || null
  createMainWindow()
  buildMenu()
  timer = setInterval(refreshStats, 2000)
  refreshStats()
  if (settings.sites.length === 0 && mainWindow) {
    mainWindow.webContents.once('did-finish-load', () => openSettingsWindow())
  }
})

app.on('before-quit', () => {
  if (timer) clearInterval(timer)
  if (rankingTimer) clearInterval(rankingTimer)
})

app.on('window-all-closed', () => app.quit())
