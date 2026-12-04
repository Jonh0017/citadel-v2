// Citadel para PC: o Citadel numa janela própria (Electron), como o Discord.
// - Sem a barra "está compartilhando sua tela" do navegador: o seletor de tela/janela é nosso.
// - Só abre o endereço do Citadel; links de fora vão para o navegador do sistema.
// - Fechar a janela deixa o Citadel na bandeja: a chamada continua enquanto se joga.
'use strict';

const {
  app, BrowserWindow, Menu, Notification, Tray, desktopCapturer, nativeTheme, protocol, session, shell,
} = require('electron');
const fs = require('node:fs');
const path = require('node:path');

// Telas locais (seletor de tela, "sem conexão") vêm de citadel-app://local/, que só entrega
// estes arquivos — o file:// fica sem privilégios (fuse GrantFileProtocolExtraPrivileges).
const LOCAL = 'citadel-app://local/';
const LOCAL_FILES = {
  'picker.html': 'text/html', 'picker.js': 'text/javascript', 'ui.css': 'text/css',
  'offline.html': 'text/html', 'offline.js': 'text/javascript',
};
protocol.registerSchemesAsPrivileged([{ scheme: 'citadel-app', privileges: { standard: true, secure: true } }]);

const HOME = new URL(loadConfig().url);
const DEV = HOME.hostname.endsWith('.localhost');
const ICON = path.join(__dirname, '..', 'assets', 'citadel.ico');
const BG = { dark: '#1a1b1f', light: '#ffffff' };
// O que o Citadel pode pedir ao Windows. O resto (localização, USB, leitura da área de
// transferência...) é negado sem perguntar.
const ALLOWED = new Set([
  'media', 'display-capture', 'notifications', 'fullscreen', 'clipboard-sanitized-write', 'speaker-selection',
]);

// Modo de teste: o servidor está no WSL deste PC e a voz só chega pelo localhost (TCP), e o
// Windows só liga loopback com loopback (docs/decisoes.md, ADR-037).
if (DEV) app.commandLine.appendSwitch('allow-loopback-in-peer-connection');
if (process.platform === 'win32') {
  app.setAppUserModelId('Citadel');
  // Perfil local (não "Roaming"). CITADEL_USER_DATA: só para testes (perfil descartável).
  app.setPath('userData', process.env.CITADEL_USER_DATA || path.join(process.env.LOCALAPPDATA, 'Citadel', 'App'));
}
app.enableSandbox();

let win = null;
let quitting = false;
let pickerOpen = false;
const state = readState();

if (!app.requestSingleInstanceLock()) {
  app.quit();
} else {
  app.on('second-instance', show);
  app.on('before-quit', () => { quitting = true; });
  app.whenReady().then(start);
}

function loadConfig() {
  try {
    const c = JSON.parse(fs.readFileSync(path.join(__dirname, '..', 'app-config.json'), 'utf8'));
    const u = new URL(c.url);
    if (u.protocol === 'https:') return { url: u.origin + '/' };
  } catch {
    // sem app-config.json: "npm start" no modo de teste
  }
  return { url: 'https://chat.citadel.localhost/' };
}

function isHome(url) {
  try {
    return new URL(url).origin === HOME.origin;
  } catch {
    return false;
  }
}

function start() {
  Menu.setApplicationMenu(null);
  protocol.handle('citadel-app', (request) => {
    const { host, pathname } = new URL(request.url);
    const name = pathname.replace(/^\//, '');
    const type = host === 'local' && Object.hasOwn(LOCAL_FILES, name) && LOCAL_FILES[name];
    if (!type) return new Response('não encontrado', { status: 404 });
    return new Response(fs.readFileSync(path.join(__dirname, name)), {
      headers: { 'content-type': `${type}; charset=utf-8` },
    });
  });
  const ses = session.defaultSession;
  ses.setSpellCheckerDictionaryDownloadURL('https://localhost.invalid/'); // nunca baixar dicionário de terceiros
  ses.setPermissionRequestHandler((wc, permission, callback, details) => {
    callback(ALLOWED.has(permission) && isHome(details.requestingUrl || wc.getURL()));
  });
  ses.setPermissionCheckHandler((_wc, permission, origin) => ALLOWED.has(permission) && isHome(origin));
  ses.setDevicePermissionHandler(() => false);
  ses.setDisplayMediaRequestHandler(handleDisplayMedia, { useSystemPicker: false });
  app.on('web-contents-created', (_e, wc) => harden(wc));
  createWindow();
  createTray();
}

// Toda página (janela principal e seletor) só navega no Citadel e não abre janelas.
function harden(wc) {
  wc.on('will-attach-webview', (e) => e.preventDefault());
  wc.setWindowOpenHandler(({ url }) => {
    if (isHome(url) && win) win.loadURL(url);
    else openOutside(url);
    return { action: 'deny' };
  });
  const guard = (e, url) => {
    if (isHome(url)) return;
    e.preventDefault();
    openOutside(url);
  };
  wc.on('will-navigate', guard);
  wc.on('will-redirect', guard);
}

function openOutside(url) {
  try {
    const { protocol } = new URL(url);
    if (protocol === 'https:' || protocol === 'http:' || protocol === 'mailto:') shell.openExternal(url);
  } catch {
    // endereço inválido: ignora
  }
}

function createWindow() {
  win = new BrowserWindow({
    width: state.width || 1280,
    height: state.height || 800,
    minWidth: 940,
    minHeight: 560,
    show: false,
    title: 'Citadel',
    icon: ICON,
    autoHideMenuBar: true,
    backgroundColor: nativeTheme.shouldUseDarkColors ? BG.dark : BG.light,
    webPreferences: { contextIsolation: true, sandbox: true, nodeIntegration: false, spellcheck: true },
  });
  win.removeMenu();
  if (state.maximized) win.maximize();
  win.once('ready-to-show', () => win.show());
  win.on('close', (e) => {
    saveState();
    if (quitting) return;
    e.preventDefault();
    win.hide();
    trayHint();
  });
  win.webContents.on('did-fail-load', (_e, code, description, _url, isMainFrame) => {
    if (!isMainFrame || code === -3) return; // -3: navegação trocada por outra
    win.loadURL(`${LOCAL}offline.html?${new URLSearchParams({ u: HOME.href, e: description })}`);
  });
  win.webContents.on('context-menu', contextMenu);
  win.webContents.on('before-input-event', shortcuts);
  win.loadURL(HOME.href);
}

function show() {
  if (!win) return;
  if (win.isMinimized()) win.restore();
  win.show();
  win.focus();
}

function createTray() {
  const tray = new Tray(ICON);
  tray.setToolTip('Citadel');
  tray.setContextMenu(Menu.buildFromTemplate([
    { label: 'Abrir o Citadel', click: show },
    { type: 'separator' },
    { label: `Citadel ${app.getVersion()}`, enabled: false },
    { label: 'Sair', click: () => app.quit() },
  ]));
  tray.on('click', show);
}

// Na primeira vez que a janela fecha, explica que o Citadel continua na bandeja.
function trayHint() {
  if (state.hinted || !Notification.isSupported()) return;
  state.hinted = true;
  saveState();
  new Notification({
    title: 'O Citadel continua aberto',
    body: 'Ficou na bandeja, perto do relógio: a chamada continua. Para fechar de vez: botão direito no ícone → Sair.',
    silent: true,
  }).show();
}

// --- Compartilhar tela: seletor próprio, no lugar do do navegador ---

function handleDisplayMedia(request, callback) {
  const origin = request.securityOrigin || (request.frame && request.frame.url) || '';
  if (!isHome(origin) || pickerOpen) {
    callback({});
    return;
  }
  pickSource(Boolean(request.audioRequested))
    .then((choice) => {
      if (!choice) callback({});
      else if (choice.audio) callback({ video: choice.source, audio: 'loopback' });
      else callback({ video: choice.source });
    })
    .catch(() => callback({}));
}

async function pickSource(audioRequested) {
  pickerOpen = true;
  try {
    const sources = await desktopCapturer.getSources({
      types: ['screen', 'window'], thumbnailSize: { width: 320, height: 180 }, fetchWindowIcons: true,
    });
    // As janelas do próprio Citadel ficam de fora (evita o "espelho infinito").
    const own = new Set(BrowserWindow.getAllWindows().map((w) => w.getMediaSourceId()));
    const usable = sources.filter((s) => !own.has(s.id));
    const items = usable.map((s) => ({
      id: s.id,
      name: s.name,
      kind: s.id.startsWith('screen:') ? 'screen' : 'window',
      thumb: s.thumbnail.isEmpty() ? '' : s.thumbnail.toDataURL(),
      icon: s.appIcon && !s.appIcon.isEmpty() ? s.appIcon.resize({ width: 16, height: 16 }).toDataURL() : '',
    }));
    const choice = await showPicker(items, audioRequested);
    const source = choice && usable.find((s) => s.id === choice.id);
    return source ? { source, audio: choice.audio && audioRequested } : null;
  } finally {
    pickerOpen = false;
  }
}

function showPicker(items, audioRequested) {
  return new Promise((resolve) => {
    const picker = new BrowserWindow({
      parent: win,
      modal: true,
      show: false,
      width: 880,
      height: 620,
      minWidth: 620,
      minHeight: 440,
      title: 'Compartilhar tela',
      icon: ICON,
      autoHideMenuBar: true,
      minimizable: false,
      maximizable: false,
      backgroundColor: nativeTheme.shouldUseDarkColors ? BG.dark : BG.light,
      webPreferences: {
        preload: path.join(__dirname, 'picker-preload.js'),
        contextIsolation: true,
        sandbox: true,
        nodeIntegration: false,
        spellcheck: false,
      },
    });
    picker.removeMenu();
    let settled = false;
    const finish = (value) => {
      if (settled) return;
      settled = true;
      resolve(value);
      if (!picker.isDestroyed()) picker.destroy();
    };
    const ipc = picker.webContents.ipc;
    ipc.handle('picker:sources', () => ({ items, audioRequested }));
    ipc.on('picker:choose', (_e, id, audio) => finish({ id: String(id), audio: Boolean(audio) }));
    ipc.on('picker:cancel', () => finish(null));
    picker.on('closed', () => finish(null));
    picker.once('ready-to-show', () => picker.show());
    picker.loadURL(`${LOCAL}picker.html`);
  });
}

// --- Detalhes de app: menu de contexto, atalhos, tamanho da janela ---

function contextMenu(_e, p) {
  const items = [];
  if (p.misspelledWord) {
    for (const s of p.dictionarySuggestions.slice(0, 5)) {
      items.push({ label: s, click: () => win.webContents.replaceMisspelling(s) });
    }
    if (items.length) items.push({ type: 'separator' });
  }
  if (p.isEditable) {
    items.push(
      { role: 'cut', label: 'Recortar', enabled: p.editFlags.canCut },
      { role: 'copy', label: 'Copiar', enabled: p.editFlags.canCopy },
      { role: 'paste', label: 'Colar', enabled: p.editFlags.canPaste },
      { type: 'separator' },
      { role: 'selectAll', label: 'Selecionar tudo' },
    );
  } else if (p.selectionText) {
    items.push({ role: 'copy', label: 'Copiar' });
  }
  if (items.length) Menu.buildFromTemplate(items).popup({ window: win });
}

function shortcuts(event, input) {
  if (input.type !== 'keyDown') return;
  const ctrl = input.control || input.meta;
  const key = input.key.toLowerCase();
  const wc = win.webContents;
  if (ctrl && key === 'r') wc.reload();
  else if (input.key === 'F11') win.setFullScreen(!win.isFullScreen());
  else if (ctrl && (key === '=' || key === '+')) wc.setZoomLevel(wc.getZoomLevel() + 0.5);
  else if (ctrl && key === '-') wc.setZoomLevel(wc.getZoomLevel() - 0.5);
  else if (ctrl && key === '0') wc.setZoomLevel(0);
  else if (!app.isPackaged && ctrl && input.shift && key === 'i') wc.toggleDevTools();
  else return;
  event.preventDefault();
}

function stateFile() {
  return path.join(app.getPath('userData'), 'janela.json');
}

function readState() {
  try {
    return JSON.parse(fs.readFileSync(stateFile(), 'utf8'));
  } catch {
    return {};
  }
}

function saveState() {
  if (win && !win.isDestroyed()) {
    state.maximized = win.isMaximized();
    if (!state.maximized && !win.isMinimized() && !win.isFullScreen()) {
      const { width, height } = win.getBounds();
      Object.assign(state, { width, height });
    }
  }
  try {
    fs.mkdirSync(path.dirname(stateFile()), { recursive: true });
    fs.writeFileSync(stateFile(), JSON.stringify(state));
  } catch {
    // sem disco para isso: só não lembra o tamanho
  }
}
