const { contextBridge, ipcRenderer } = require('electron')

contextBridge.exposeInMainWorld('monitor', {
  onState: callback => ipcRenderer.on('state', (_, data) => callback(data)),
  onOpenSettings: callback => ipcRenderer.on('open-settings', () => callback()),
  resize: width => ipcRenderer.send('main-resize', width),
  showRanking: () => ipcRenderer.send('show-ranking'),
  hideRanking: () => ipcRenderer.send('hide-ranking'),
  showContextMenu: () => ipcRenderer.send('show-context-menu'),
  saveSettings: settings => ipcRenderer.send('save-settings', settings),
  closeSettings: () => ipcRenderer.send('close-settings'),
})
