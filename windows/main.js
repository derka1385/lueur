// Lueur for Windows: the Mac app's night typewriter, without the local AI.
// Spelling comes from Windows itself (the same checker Word and Edge use), in French and English.
const { app, BrowserWindow, Menu, ipcMain, dialog, session, shell } = require('electron');
const fs = require('fs');
const path = require('path');
const os = require('os');

const folder = app.getPath('userData');
const file = path.join(folder, 'bibliotheque.json');

// The library: written atomically, a .bak copy once per launch, and an unreadable file is never overwritten.
let unreadable = false;
function load() {
  if (!fs.existsSync(file)) return null;
  try {
    const data = JSON.parse(fs.readFileSync(file, 'utf8'));
    fs.copyFileSync(file, file + '.bak');
    return data;
  } catch {
    unreadable = true;
    return null;
  }
}
function save(json) {
  if (unreadable) return false;
  fs.mkdirSync(folder, { recursive: true });
  const tmp = file + '.tmp';
  fs.writeFileSync(tmp, json);
  fs.renameSync(tmp, file);
  return true;
}

ipcMain.handle('load', () => ({ data: load(), unreadable, file, user: os.userInfo().username }));
ipcMain.handle('save', (_e, json) => { try { return save(json); } catch { return false; } });
// On close: synchronous, so the last words are on disk before the window goes.
ipcMain.on('save-sync', (e, json) => { try { e.returnValue = save(json); } catch { e.returnValue = false; } });

// Export: the renderer sends ready-to-print HTML (PDF) or plain text (Markdown, .txt).
ipcMain.handle('export', async (e, { kind, name, content }) => {
  const win = BrowserWindow.fromWebContents(e.sender);
  const ext = { pdf: 'pdf', md: 'md', txt: 'txt' }[kind];
  const { canceled, filePath } = await dialog.showSaveDialog(win, {
    defaultPath: path.join(app.getPath('documents'), `${name}.${ext}`),
    filters: [{ name: ext.toUpperCase(), extensions: [ext] }],
  });
  if (canceled || !filePath) return false;
  if (kind === 'pdf') {
    const paper = new BrowserWindow({ show: false, webPreferences: { javascript: false } });
    await paper.loadURL('data:text/html;charset=utf-8,' + encodeURIComponent(content));
    const pdf = await paper.webContents.printToPDF({ pageSize: 'A4', margins: { top: 0.98, bottom: 0.98, left: 0.98, right: 0.98 }, printBackground: true });
    paper.destroy();
    fs.writeFileSync(filePath, pdf);
  } else {
    fs.writeFileSync(filePath, content, 'utf8');
  }
  shell.showItemInFolder(filePath);
  return true;
});

function createWindow() {
  const win = new BrowserWindow({
    width: 1200, height: 800, minWidth: 720, minHeight: 520,
    backgroundColor: '#000000',
    title: 'Lueur',
    titleBarStyle: 'hidden',
    titleBarOverlay: { color: '#000000', symbolColor: '#5c5f66', height: 32 },
    show: false,
    webPreferences: { preload: path.join(__dirname, 'preload.js'), spellcheck: true },
  });
  win.once('ready-to-show', () => win.show());
  win.loadFile(path.join(__dirname, 'app', 'index.html'));

  // Right click on an underlined word: Windows' suggestions, then "add to dictionary".
  win.webContents.on('context-menu', (_e, p) => {
    const items = [];
    if (p.misspelledWord) {
      for (const s of p.dictionarySuggestions.slice(0, 5)) {
        items.push({ label: s, click: () => win.webContents.replaceMisspelling(s) });
      }
      if (!p.dictionarySuggestions.length) items.push({ label: 'Aucune suggestion', enabled: false });
      items.push({ type: 'separator' });
      items.push({ label: 'Ajouter au dictionnaire', click: () => session.defaultSession.addWordToSpellCheckerDictionary(p.misspelledWord) });
      items.push({ type: 'separator' });
    }
    if (p.isEditable) {
      items.push({ label: 'Couper', role: 'cut', enabled: p.editFlags.canCut });
      items.push({ label: 'Copier', role: 'copy', enabled: p.editFlags.canCopy });
      items.push({ label: 'Coller', role: 'paste', enabled: p.editFlags.canPaste });
      items.push({ label: 'Tout sélectionner', role: 'selectAll' });
    }
    if (items.length) Menu.buildFromTemplate(items).popup({ window: win });
  });

  // Links never open inside Lueur.
  win.webContents.setWindowOpenHandler(({ url }) => { shell.openExternal(url); return { action: 'deny' }; });
}

app.whenReady().then(() => {
  // French and English at once: Windows checks each word against both.
  const s = session.defaultSession;
  const wanted = ['fr-FR', 'fr', 'en-US', 'en-GB', 'en'];
  const have = s.availableSpellCheckerLanguages;
  const langs = have.length ? wanted.filter(l => have.includes(l)) : [];
  if (langs.length) s.setSpellCheckerLanguages(langs);
  Menu.setApplicationMenu(null);
  createWindow();
});

app.on('window-all-closed', () => app.quit());
