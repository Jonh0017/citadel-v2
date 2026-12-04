// Ponte mínima do seletor de tela: lista as fontes e devolve a escolha. Nada além disso.
'use strict';

const { contextBridge, ipcRenderer } = require('electron');

contextBridge.exposeInMainWorld('citadelPicker', {
  sources: () => ipcRenderer.invoke('picker:sources'),
  choose: (id, audio) => ipcRenderer.send('picker:choose', String(id), Boolean(audio)),
  cancel: () => ipcRenderer.send('picker:cancel'),
});
