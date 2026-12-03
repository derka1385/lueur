const { contextBridge, ipcRenderer } = require('electron');

contextBridge.exposeInMainWorld('lueur', {
  load: () => ipcRenderer.invoke('load'),
  save: json => ipcRenderer.invoke('save', json),
  saveNow: json => ipcRenderer.sendSync('save-sync', json),
  export: (kind, name, content) => ipcRenderer.invoke('export', { kind, name, content }),
});
