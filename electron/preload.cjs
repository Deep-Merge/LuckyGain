const { contextBridge, ipcRenderer } = require("electron");

contextBridge.exposeInMainWorld("luckygain", {
  saveBackup: (bytes, suggestedName) =>
    ipcRenderer.invoke("backup:save", { bytes, suggestedName }),
  helloAvailable: () => ipcRenderer.invoke("hello:available"),
  helloUnlock: () => ipcRenderer.invoke("hello:unlock"),
  wifiToken: () => ipcRenderer.invoke("wifi:token"),
});
