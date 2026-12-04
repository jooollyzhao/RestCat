const { contextBridge, ipcRenderer } = require('electron');

contextBridge.exposeInMainWorld('rest', {
  done: (ml) => ipcRenderer.send('break:done', ml),
  emergency: () => ipcRenderer.send('break:emergency'),
  getSettings: () => ipcRenderer.invoke('settings:get'),
  saveSettings: (s) => ipcRenderer.send('settings:save', s),
  closeSettings: () => ipcRenderer.send('settings:close'),
  logWater: (ml) => ipcRenderer.send('water:log', ml),
  onPillText: (cb) => ipcRenderer.on('pill:text', (_e, s) => cb(s)),
});
