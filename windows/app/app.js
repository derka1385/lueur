// Lueur for Windows. One lit line, a library by matière, the typewriter's sound.
// Outside Electron (a plain browser, for testing) the library lives in localStorage.
const $ = id => document.getElementById(id);
const api = window.lueur ?? {
  load: async () => ({ data: JSON.parse(localStorage.getItem('bibliotheque') || 'null'), unreadable: false, user: '' }),
  save: async json => (localStorage.setItem('bibliotheque', json), true),
  saveNow: json => (localStorage.setItem('bibliotheque', json), true),
  export: async () => false,
};
const reduceMotion = matchMedia('(prefers-reduced-motion: reduce)').matches;
const sleep = ms => new Promise(r => setTimeout(r, ms));

// ── Library ──────────────────────────────────────────────────────────
let store = { courses: [], docs: [], currentID: null };
let user = '', unreadable = false;
const live = () => store.docs.filter(d => !d.trashed);
const current = () => store.docs.find(d => d.id === store.currentID && !d.trashed);
// A devoir whose matière is gone falls back into Brouillons rather than disappearing.
const docsIn = course => {
  const known = new Set(store.courses.map(c => c.id));
  return live().filter(d => course === null ? !known.has(d.courseID) : d.courseID === course).sort((a, b) => b.modified - a.modified);
};
const courseName = id => id === null ? 'Brouillons' : store.courses.find(c => c.id === id)?.name ?? 'Brouillons';

const strip = s => s.replace(/^#{1,2}\s+/, '').replace(/==(\{[rojvm]\})?|\*\*|(^|\s)_|_(?=\s|$)/g, '$2');
function title(d) {
  const line = d.text.split('\n').find(l => l.trim()) ?? '';
  const t = strip(line).trim();
  return t ? (t.length > 60 ? t.slice(0, 59) + '…' : t) : 'Sans titre';
}
const words = s => (s.match(/[\p{L}\p{N}'’-]+/gu) ?? []).length;

let saveTimer = 0;
function scheduleSave() { clearTimeout(saveTimer); saveTimer = setTimeout(saveNow, 400); }
async function saveNow() {
  clearTimeout(saveTimer);
  const ok = !unreadable && await api.save(JSON.stringify(store));
  $('status').textContent = unreadable ? 'bibliothèque illisible : rien n’est écrasé' : ok ? '' : 'non enregistré';
}
addEventListener('beforeunload', () => { if (!unreadable) api.saveNow(JSON.stringify(store)); });

function newDoc(course) {
  const d = { id: crypto.randomUUID(), courseID: course, text: '', created: Date.now(), modified: Date.now(), trashed: null };
  store.docs.push(d);
  open(d.id);
}
function newCourse() {
  const c = { id: crypto.randomUUID(), name: 'Nouvelle matière' };
  store.courses.push(c);
  scheduleSave();
  return c.id;
}

// ── Writing ──────────────────────────────────────────────────────────
const ta = $('ta'), page = $('page'), writer = $('writer'), mirror = $('mirror');
let rail = 0, shift = 0, light = 0;

function open(id) {
  store.currentID = id;
  const d = current();
  ta.value = d?.text ?? '';
  ta.setSelectionRange(ta.value.length, ta.value.length);
  shift = 0;
  scheduleSave();
  layout(true);
}

// The line you write always sits on the rail; the text moves up like a carriage, the lamp follows the caret.
function layout(instant = false) {
  rail = Math.round(innerHeight * 0.62);
  document.documentElement.style.setProperty('--rail', rail + 'px');
  ta.style.height = 'auto';
  ta.style.height = ta.scrollHeight + 'px';
  mirror.style.width = ta.clientWidth + 'px';
  mirror.textContent = ta.value.slice(0, ta.selectionEnd);
  const mark = document.createElement('span');
  mark.textContent = '​';
  mirror.appendChild(mark);
  const top = mark.offsetTop, left = mark.offsetLeft;
  shift = Math.max(-(ta.scrollHeight - top - 34), Math.min(top, shift));
  if (instant) page.style.transition = 'none';
  page.style.transform = `translate(-50%, ${rail - 36 - top + shift}px)`;
  const col = ta.clientWidth;
  writer.style.setProperty('--x', Math.round((innerWidth - col) / 2 + left + 5) + 'px');
  if (instant) requestAnimationFrame(() => { page.style.transition = ''; });
  const n = words(ta.value);
  $('count').textContent = `${n} ${n > 1 ? 'mots' : 'mot'}`;
}

ta.addEventListener('input', () => {
  const d = current();
  if (!d) return;
  d.text = ta.value;
  d.modified = Date.now();
  shift = 0;
  scheduleSave();
  layout();
});
ta.addEventListener('keydown', e => {
  const s = Typewriter.stroke(e);
  if (s) Typewriter.play(s);
  if (!e.ctrlKey) writer.classList.add('typing');
});
document.addEventListener('selectionchange', () => { if (document.activeElement === ta) layout(); });
addEventListener('mousemove', () => writer.classList.remove('typing'));
addEventListener('resize', () => { layout(true); if (!$('home').hidden) renderHome(); });
// Reading back: the wheel slides the page; the next key brings it back to the rail.
writer.addEventListener('wheel', e => { shift -= e.deltaY; layout(); }, { passive: true });

function cycleLight() {
  light = (light + 1) % 3;
  writer.dataset.light = light;
}

// ── Library screen: the shelf in the dark ────────────────────────────
const home = $('home');
let column = 0, row = 0, renaming = null, played = false, trashedStack = [];
const shelves = () => [null, ...store.courses.map(c => c.id)];

function greeting() {
  const h = new Date().getHours();
  const hello = h < 5 ? 'Bonne nuit' : h < 18 ? 'Bonjour' : 'Bonsoir';
  const name = /^[\p{L}-]{2,}$/u.test(user) ? user[0].toUpperCase() + user.slice(1).toLowerCase() : '';
  return name ? `${hello}, ${name}.` : `${hello}.`;
}
function ago(t) {
  const s = (Date.now() - t) / 1000;
  if (s < 60) return 'à l’instant';
  if (s < 3600) return `${Math.floor(s / 60)} min`;
  if (s < 86400) return `${Math.floor(s / 3600)} h`;
  if (s < 86400 * 7) return `${Math.floor(s / 86400)} j`;
  return new Date(t).toLocaleDateString('fr-FR', { day: 'numeric', month: 'short' });
}

function renderHome() {
  const w = innerWidth, h = innerHeight, r = Math.round(h * 0.62), sh = shelves();
  column = Math.max(0, Math.min(sh.length - 1, column));
  const colW = Math.min(380, Math.max(280, (w - 120) / sh.length)), total = colW * sh.length;
  const start = total <= w - 120 ? (w - total) / 2 : Math.min(60, Math.max(w - 60 - total, w / 2 - colW * (column + 0.5)));
  const x = i => start + colW * (i + 0.5);
  const rows = Math.max(3, Math.min(8, Math.floor((r - 200) / 38)));
  const width = colW - 36;

  const date = new Date().toLocaleDateString('fr-FR', { weekday: 'long', day: 'numeric', month: 'long' });
  const n = live().length;
  $('sub').textContent = `${date} · ${n} ${n > 1 ? 'devoirs' : 'devoir'}`;
  $('sub').className = 'fade';

  const beam = $('hbeam');
  Object.assign(beam.style, { width: colW * 1.15 + 'px', height: r - 150 + 'px', left: x(column) - colW * 0.575 + 'px', top: 150 - 14 + 4 + 'px' });
  $('hrail').style.top = r + 'px';
  Object.assign($('hlamp').style, { left: x(column) + 'px', top: r - 4.3 + 'px' });

  const box = $('shelves');
  box.textContent = '';
  sh.forEach((course, i) => {
    const lit = i === column, list = docsIn(course).slice(0, rows);
    const stack = document.createElement('div');
    stack.className = 'shelf fade';
    Object.assign(stack.style, { left: x(i) - width / 2 + 'px', width: width + 'px', top: r - 18 - rows * 38 + 'px', height: rows * 38 + 'px' });
    if (!list.length) {
      const empty = document.createElement('div');
      empty.className = 'row';
      empty.style.cursor = 'default';
      empty.style.opacity = lit ? 0.6 : 0.08;
      empty.style.fontSize = '13px';
      empty.textContent = lit ? 'Vide. N pour commencer un devoir ici' : 'Vide';
      stack.appendChild(empty);
    }
    // Newest at the bottom, nearest the lamp: the light fades as the pile rises.
    [...list.entries()].reverse().forEach(([k, d]) => {
      const b = document.createElement('button');
      b.className = 'row' + (lit && k === row ? ' on' : '');
      b.style.opacity = lit ? 1 - k * 0.09 : 0.075;
      const t = document.createElement('span'); t.textContent = title(d);
      const m = document.createElement('small'); m.textContent = lit ? ago(d.modified) : '';
      b.append(t, m);
      b.onclick = () => { column = i; row = k; openSelected(); };
      b.onmouseenter = () => { if (column !== i || row !== k) { column = i; row = k; renderHome(); } };
      stack.appendChild(b);
    });
    const label = document.createElement('div');
    label.className = 'label fade' + (lit ? ' on' : '');
    Object.assign(label.style, { left: x(i) + 'px', top: r + 8 + 'px' });
    if (renaming === course && course) {
      const input = document.createElement('input');
      input.value = courseName(course);
      input.onkeydown = e => {
        e.stopPropagation();
        if (e.key === 'Enter') { const v = input.value.trim(); if (v) store.courses.find(c => c.id === course).name = v; renaming = null; scheduleSave(); renderHome(); home.focus(); }
        if (e.key === 'Escape') { renaming = null; renderHome(); home.focus(); }
      };
      label.appendChild(input);
      requestAnimationFrame(() => { input.focus(); input.select(); });
    } else {
      label.textContent = courseName(course);
      const c = document.createElement('small'); c.textContent = docsIn(course).length;
      label.appendChild(c);
      label.onclick = () => { column = i; row = 0; renderHome(); };
      label.ondblclick = () => { if (course) { renaming = course; renderHome(); } };
    }
    box.append(stack, label);
  });

  const cur = current();
  const resume = cur ? `Échap reprendre « ${title(cur).length > 26 ? title(cur).slice(0, 25) + '…' : title(cur)} »` : '';
  $('hints').textContent = `← → matière    ↑ ↓ devoir    Entrée ouvrir    N nouveau devoir    F1 plus    ${resume}`;
  $('hints').classList.add('fade');
}

function showHome() {
  const cur = current(), sh = shelves();
  if (cur) {
    column = Math.max(0, sh.indexOf(store.courses.some(c => c.id === cur.courseID) ? cur.courseID : null));
    row = Math.max(0, docsIn(sh[column]).findIndex(d => d.id === cur.id));
  }
  home.hidden = false;
  renderHome();
  home.focus();
  playOpening();
}
function leaveHome() {
  if (!current()) return;
  home.hidden = true;
  closeCard();
  ta.focus();
  layout(true);
}
function openSelected() {
  const list = docsIn(shelves()[column]);
  if (list[row]) open(list[row].id); else newDoc(shelves()[column]);
  leaveHome();
}

// About 1.3 s at launch: like switching on a desk lamp in a dark room. Later (Ctrl+O) the shelf is simply there.
let intro = null;
async function playOpening() {
  const greet = $('greet'), text = greeting();
  const beam = $('hbeam'), lamp = $('hlamp'), hrail = $('hrail');
  if (played || reduceMotion) { finishOpening(); return; }
  played = true;
  const token = intro = {};
  home.classList.add('dim');
  greet.textContent = '';
  beam.style.transition = 'none'; beam.style.transform = 'scale(0.55, 0.001)'; beam.style.opacity = 0;
  lamp.style.opacity = 0;
  hrail.style.transition = 'none'; hrail.style.transform = 'scaleX(0.001)';
  await sleep(30);
  hrail.style.transition = 'transform 0.55s var(--ease)'; hrail.style.transform = 'scaleX(1)';
  await sleep(380);
  Typewriter.play('erase');
  for (const [level, ms] of [[0.75, 50], [0.1, 70], [0.9, 40], [0.3, 60], [1, 0]]) {
    if (intro !== token) return;
    lamp.style.opacity = level;
    await sleep(ms);
  }
  beam.style.transition = 'transform 0.6s var(--ease), opacity 0.6s var(--ease), left 0.22s var(--ease)';
  beam.style.transform = 'scale(1)'; beam.style.opacity = 0.3;
  await sleep(220);
  if (intro !== token) return;
  home.classList.remove('dim');
  for (let i = 1; i <= text.length; i++) {
    if (intro !== token) return;
    greet.textContent = text.slice(0, i);
    await sleep(42);
  }
  intro = null;
}
function finishOpening() {
  intro = null;
  home.classList.remove('dim');
  $('greet').textContent = greeting();
  Object.assign($('hbeam').style, { transform: 'scale(1)', opacity: 0.3 });
  $('hlamp').style.opacity = 1;
  $('hrail').style.transform = 'scaleX(1)';
}

home.tabIndex = -1;
home.addEventListener('keydown', e => {
  if (renaming || cardKind) return;
  if (intro) finishOpening();
  const sh = shelves(), list = docsIn(sh[column]);
  const k = e.key;
  if (k === 'ArrowLeft' || k === 'ArrowRight') {
    const next = Math.max(0, Math.min(sh.length - 1, column + (k === 'ArrowLeft' ? -1 : 1)));
    if (next !== column) { column = next; row = 0; Typewriter.play('space'); }
  } else if (k === 'ArrowUp') row = Math.min(row + 1, Math.max(0, list.length - 1));
  else if (k === 'ArrowDown') row = Math.max(row - 1, 0);
  else if (k === 'Enter') return openSelected();
  else if (k === 'Escape') return leaveHome();
  else if (e.ctrlKey && e.shiftKey && k.toLowerCase() === 'n') { const id = newCourse(); column = shelves().indexOf(id); row = 0; renaming = id; }
  else if (!e.ctrlKey && k.toLowerCase() === 'n') { newDoc(sh[column]); return leaveHome(); }
  else if (k === 'F2' && sh[column]) renaming = sh[column];
  else if (k === 'Delete' && list[row]) {
    list[row].trashed = Date.now();
    trashedStack.push(list[row].id);
    if (store.currentID === list[row].id) store.currentID = null;
    row = Math.max(0, row - 1);
    scheduleSave();
  } else if (e.ctrlKey && k.toLowerCase() === 'z' && trashedStack.length) {
    const d = store.docs.find(x => x.id === trashedStack.pop());
    if (d) { d.trashed = null; scheduleSave(); }
  } else return;
  e.preventDefault();
  renderHome();
});

// ── Cards: help and export ───────────────────────────────────────────
const card = $('card');
let cardKind = null;
function closeCard() { card.hidden = true; cardKind = null; }
function showCard(kind, html) {
  cardKind = kind;
  card.innerHTML = html;
  card.hidden = false;
}
const HELP = `<h2>Raccourcis</h2><dl>
<dt>Ctrl O</dt><dd>la bibliothèque</dd>
<dt>Ctrl N</dt><dd>nouveau devoir</dd>
<dt>Ctrl Maj N</dt><dd>nouvelle matière (dans la bibliothèque)</dd>
<dt>F2</dt><dd>renommer la matière</dd>
<dt>Suppr</dt><dd>mettre le devoir à la corbeille (Ctrl Z le rend)</dd>
<dt>Ctrl L</dt><dd>grande lampe, plein jour, puis la lampe</dd>
<dt>Ctrl E</dt><dd>exporter en PDF, Markdown ou texte</dd>
<dt>Ctrl M</dt><dd>sons de frappe</dd>
<dt>F11</dt><dd>plein écran</dd>
<dt>Clic droit</dt><dd>sur un mot souligné : les corrections</dd>
<dt>Échap</dt><dd>referme ce qui est ouvert</dd></dl>`;
const EXPORT = `<h2>Exporter</h2><dl>
<dt>P</dt><dd>PDF, prêt à rendre</dd>
<dt>M</dt><dd>Markdown, pour Notion ou Obsidian</dd>
<dt>T</dt><dd>texte brut</dd></dl>`;

function paperHTML(text, name) {
  const esc = s => s.replace(/[&<>"]/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' })[c]);
  const tint = { r: '#ffd0d3', o: '#ffe2c4', j: '#fff3b0', v: '#d4f5d0', m: '#f6d2f4' };
  const inline = s => esc(s)
    .replace(/==(?:\{([rojvm])\})?(.+?)==/g, (_, c, t) => `<mark style="background:${tint[c] ?? '#d6e4ff'}">${t}</mark>`)
    .replace(/\*\*(.+?)\*\*/g, '<b>$1</b>')
    .replace(/(^|\s)_(.+?)_(?=\s|$|[.,;:!?])/g, '$1<i>$2</i>');
  const body = text.split('\n').map(l =>
    /^## /.test(l) ? `<h2>${inline(l.slice(3))}</h2>` : /^# /.test(l) ? `<h1>${inline(l.slice(2))}</h1>` : `<p>${l.trim() ? inline(l) : '&nbsp;'}</p>`).join('');
  return `<!doctype html><html lang="fr"><meta charset="utf-8"><title>${esc(name)}</title><style>
body{font:12pt/1.35 "Courier New",Courier,monospace;color:#000;background:#fff;margin:0}
p{margin:0}h1{font-size:16pt;margin:0 0 .6em}h2{font-size:13pt;margin:.8em 0 .4em}mark{color:inherit;padding:0 .1em}
</style><body>${body}</body></html>`;
}
async function exportAs(kind) {
  const d = current();
  closeCard();
  if (!d) return;
  const name = title(d).replace(/[\\/:*?"<>|]/g, '').slice(0, 80) || 'Devoir';
  const content = kind === 'pdf' ? paperHTML(d.text, name)
    : kind === 'md' ? d.text.replace(/==\{[rojvm]\}/g, '==')
    : d.text.split('\n').map(strip).join('\n');
  await api.export(kind, name, content);
  ta.focus();
}

// ── Keys everywhere ──────────────────────────────────────────────────
addEventListener('keydown', e => {
  const k = e.key.toLowerCase();
  if (cardKind === 'export' && !e.ctrlKey) {
    const kind = { p: 'pdf', m: 'md', t: 'txt' }[k];
    if (kind) { e.preventDefault(); exportAs(kind); return; }
  }
  if (e.key === 'Escape' && cardKind) { e.preventDefault(); closeCard(); ta.focus(); return; }
  if (e.key === 'F1') { e.preventDefault(); cardKind === 'help' ? closeCard() : showCard('help', HELP); return; }
  if (e.key === 'F11') { e.preventDefault(); document.fullscreenElement ? document.exitFullscreen() : document.documentElement.requestFullscreen(); return; }
  if (!e.ctrlKey || e.altKey) return;
  if (k === 'o') { e.preventDefault(); home.hidden ? showHome() : leaveHome(); }
  else if (k === 'n' && !e.shiftKey && home.hidden) { e.preventDefault(); newDoc(current()?.courseID ?? null); ta.focus(); }
  else if (k === 'l' && home.hidden) { e.preventDefault(); cycleLight(); }
  else if (k === 'e' && home.hidden) { e.preventDefault(); showCard('export', EXPORT); }
  else if (k === 'm') { e.preventDefault(); $('status').textContent = Typewriter.toggle() ? 'sons de frappe' : 'sans son'; setTimeout(() => { if (/son/.test($('status').textContent)) $('status').textContent = ''; }, 1500); }
});

// ── Start ────────────────────────────────────────────────────────────
(async () => {
  const res = await api.load();
  user = res.user ?? '';
  unreadable = res.unreadable;
  if (res.data?.docs) store = res.data;
  if (!live().length) {
    store.docs.push({ id: crypto.randomUUID(), courseID: null, text: 'Ici, une seule chose est éclairée : la ligne que tu écris.\n\n', created: Date.now(), modified: Date.now(), trashed: null });
  }
  if (!current()) store.currentID = live().sort((a, b) => b.modified - a.modified)[0].id;
  open(store.currentID);
  if (unreadable) $('status').textContent = 'bibliothèque illisible : rien n’est écrasé';
  showHome();
})();
