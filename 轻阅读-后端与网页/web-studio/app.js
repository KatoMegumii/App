import { api } from './api.js';
import { StudioReader } from './reader.js';

const THEME_KEY = 'qread_studio_theme';
const ACCENT_KEY = 'qread_studio_accent';
const WEB_ACCENTS = [
  { id: 'terracotta', name: '温润暖陶', light: '#9E5436', dark: '#D68A65' },
  { id: 'sage', name: '莫兰迪绿', light: '#3B6B58', dark: '#6BB093' },
  { id: 'indigo', name: '靛海蓝', light: '#3F51B5', dark: '#8FA2FF' },
  { id: 'glacier', name: '冰川蓝', light: '#2B7BBA', dark: '#6BB6F0' },
  { id: 'plum', name: '雾霭紫', light: '#6B5B95', dark: '#B3A1E0' },
  { id: 'sakura', name: '樱花粉', light: '#B85474', dark: '#EA8DAA' },
];
const CLOTH_PALETTES = [
  'linear-gradient(155deg, #4B5D52 0%, #2F3E35 100%)', // sage linen
  'linear-gradient(155deg, #7A4438 0%, #4E2820 100%)', // burgundy terracotta
  'linear-gradient(155deg, #3E5368 0%, #263544 100%)', // slate indigo
  'linear-gradient(155deg, #8B6B43 0%, #594328 100%)', // warm ochre
  'linear-gradient(155deg, #5A4A5E 0%, #382D3B 100%)', // muted plum
  'linear-gradient(155deg, #4A443D 0%, #2B2622 100%)', // espresso cloth
];

const ICONS = {
  book: `<svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round"><path d="M4 19.5A2.5 2.5 0 0 1 6.5 17H20"/><path d="M6.5 2H20v20H6.5A2.5 2.5 0 0 1 4 19.5v-15A2.5 2.5 0 0 1 6.5 2z"/></svg>`,
  folder: `<svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round"><path d="M22 19a2 2 0 0 1-2 2H4a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2h5l2 3h9a2 2 0 0 1 2 2z"/></svg>`,
  manga: `<svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round"><rect x="3" y="3" width="18" height="18" rx="2"/><path d="M3 12h18"/><path d="M12 3v18"/></svg>`,
  sliders: `<svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round"><line x1="4" y1="21" x2="4" y2="14"/><line x1="4" y1="10" x2="4" y2="3"/><line x1="12" y1="21" x2="12" y2="12"/><line x1="12" y1="8" x2="12" y2="3"/><line x1="20" y1="21" x2="20" y2="16"/><line x1="20" y1="12" x2="20" y2="3"/><line x1="1" y1="14" x2="7" y2="14"/><line x1="9" y1="8" x2="15" y2="8"/><line x1="17" y1="16" x2="23" y2="16"/></svg>`,
  search: `<svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><circle cx="11" cy="11" r="8"/><line x1="21" y1="21" x2="16.65" y2="16.65"/></svg>`,
  upload: `<svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M21 15v4a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2v-4"/><polyline points="17 8 12 3 7 8"/><line x1="12" y1="3" x2="12" y2="15"/></svg>`,
  moon: `<svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M21 12.79A9 9 0 1 1 11.21 3 7 7 0 0 0 21 12.79z"/></svg>`,
  sun: `<svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><circle cx="12" cy="12" r="5"/><line x1="12" y1="1" x2="12" y2="3"/><line x1="12" y1="21" x2="12" y2="23"/><line x1="4.22" y1="4.22" x2="5.64" y2="5.64"/><line x1="18.36" y1="18.36" x2="19.78" y2="19.78"/><line x1="1" y1="12" x2="3" y2="12"/><line x1="21" y1="12" x2="23" y2="12"/><line x1="4.22" y1="19.78" x2="5.64" y2="18.36"/><line x1="18.36" y1="5.64" x2="19.78" y2="4.22"/></svg>`,
  more: `<svg width="15" height="15" viewBox="0 0 24 24" fill="currentColor"><circle cx="5" cy="12" r="2"/><circle cx="12" cy="12" r="2"/><circle cx="19" cy="12" r="2"/></svg>`,
  archive: `<svg width="15" height="15" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><polyline points="21 8 21 21 3 21 3 8"/><rect x="1" y="3" width="22" height="5"/><line x1="10" y1="12" x2="14" y2="12"/></svg>`,
};

function esc(s) {
  return String(s ?? '')
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;');
}

function hashPalette(str) {
  let h = 0;
  for (let i = 0; i < (str || '').length; i++) h = (h * 31 + str.charCodeAt(i)) | 0;
  return CLOTH_PALETTES[Math.abs(h) % CLOTH_PALETTES.length];
}

function formatSize(bytes) {
  if (!bytes) return '';
  if (bytes < 1024) return `${bytes} B`;
  if (bytes < 1024 * 1024) return `${(bytes / 1024).toFixed(1)} KB`;
  if (bytes < 1024 * 1024 * 1024) return `${(bytes / (1024 * 1024)).toFixed(1)} MB`;
  return `${(bytes / (1024 * 1024 * 1024)).toFixed(2)} GB`;
}

function bookBadge(book) {
  const u = (book.bookUrl || '').toLowerCase();
  const isLocal = book.origin === 'loc_book';
  const isManga = Number(book.type) === 2 || u.endsWith('.cbz') || u.endsWith('.zip');
  if (isManga) return { text: u.endsWith('.cbz') ? 'CBZ' : '漫画', cls: 'manga' };
  if (isLocal) {
    if (u.endsWith('.epub')) return { text: 'EPUB', cls: 'local' };
    if (u.endsWith('.txt')) return { text: 'TXT', cls: 'local' };
    return { text: '本地', cls: 'local' };
  }
  return { text: '连载', cls: '' };
}

function progressPct(book) {
  const total = Number(book.totalChapterNum || 0);
  if (!total) return 0;
  const cur = Number(book.durChapterIndex || 0) + 1;
  return Math.min(100, Math.max(0, Math.round((cur / total) * 100)));
}

function originDotHtml(book) {
  const b = bookBadge(book);
  const cls = b.cls === 'manga' ? 'manga' : (b.cls === 'local' ? 'local' : 'online');
  const tip = b.cls === 'manga' ? `漫画 (${b.text})` : (b.cls === 'local' ? `本地藏书 (${b.text})` : '网络连载');
  return `<span class="origin-dot ${cls}" title="${esc(tip)}"></span>`;
}

function probeImageResolution(resolvedUrl) {
  return new Promise(resolve => {
    if (!resolvedUrl) { resolve(null); return; }
    const img = new Image();
    let done = false;
    const finish = val => { if (!done) { done = true; resolve(val); } };
    const timer = setTimeout(() => finish(null), 5000);
    img.onload = () => {
      clearTimeout(timer);
      const w = img.naturalWidth || 0;
      const h = img.naturalHeight || 0;
      if (w < 60 || h < 80) { finish(null); return; }
      const ratio = w / h;
      const factor = (ratio >= 0.50 && ratio <= 0.88) ? 1.35 : (ratio > 1.25 ? 0.35 : 0.9);
      finish({ width: w, height: h, score: w * h * factor });
    };
    img.onerror = () => { clearTimeout(timer); finish(null); };
    img.src = resolvedUrl;
  });
}

async function pickClearestCoverUrl(candidates) {
  const seen = new Set();
  const list = [];
  for (const c of candidates) {
    const raw = (c?.coverUrl || '').trim();
    if (!raw) continue;
    const hd = api.upgradeHdCoverUrl(raw);
    if (seen.has(hd)) continue;
    seen.add(hd);
    list.push({ raw: hd, origin: c.origin || '' });
    if (list.length >= 10) break;
  }
  if (list.length === 0) return null;
  const probed = await Promise.all(list.map(async item => {
    const resolved = api.resolveImageUrl(item.raw, item.origin);
    const meta = await probeImageResolution(resolved);
    return meta ? { ...item, ...meta } : null;
  }));
  let best = null;
  for (const p of probed) {
    if (p && (!best || p.score > best.score)) best = p;
  }
  return best;
}

function renderCover(book, opts = {}) {
  const rawCover = (book.customCoverUrl || book.coverUrl || '').trim();
  const hdRaw = rawCover ? api.upgradeHdCoverUrl(rawCover) : '';
  const src = hdRaw ? api.resolveImageUrl(hdRaw, book.origin || '') : '';
  const origSrc = (rawCover && hdRaw !== rawCover) ? api.resolveImageUrl(rawCover, book.origin || '') : '';
  const pct = opts.hideProgress ? 0 : progressPct(book);
  const bg = hashPalette(book.name || book.title || '');
  const title = book.name || book.title || '未命名';
  const author = book.author || '';

  return `
    <div class="book-cover-frame">
      ${src
        ? `<img class="book-cover-img" src="${esc(src)}" ${origSrc ? `data-fb="${esc(origSrc)}"` : ''} loading="lazy" alt="" onerror="if(this.dataset.fb&&this.src!==this.dataset.fb){const f=this.dataset.fb;this.dataset.fb='';this.src=f;}else{this.style.display='none';this.nextElementSibling.style.display='flex';}">
           <div class="book-cover-fallback" style="display:none;background:${bg};">
             <div class="fallback-title">${esc(title)}</div>
             <div class="fallback-author">${esc(author || '私人藏书')}</div>
           </div>`
        : `<div class="book-cover-fallback" style="background:${bg};">
             <div class="fallback-title">${esc(title)}</div>
             <div class="fallback-author">${esc(author || '私人藏书')}</div>
           </div>`}
      ${opts.showMenu ? `<button class="book-quick-menu" data-book-menu="${esc(book.bookUrl)}" title="更多操作">${ICONS.more}</button>` : ''}
      ${pct > 0 ? `<div class="cover-progress-bar"><span style="width:${pct}%"></span></div>` : ''}
    </div>`;
}

// ===== Global App State =====
const state = {
  theme: localStorage.getItem(THEME_KEY) || 'light',
  accentId: localStorage.getItem(ACCENT_KEY) || 'terracotta',
  loggedIn: !!api.getToken(),
  username: api.getSavedUser(),
  tab: 'shelf', // shelf | warehouse | settings
  settingsSub: 'overview', // overview | sources | rules | archives

  // Bookshelf
  books: [],
  groups: [],
  shelfFilter: 'all', // all | local | manga | online | group:<name>
  shelfSort: 'recent', // recent | name | progress
  shelfView: 'grid', // grid | list
  loadingShelf: false,

  // NAS Warehouse (/vol4/1000/阅读)
  warehouseStatus: null,
  warehousePath: '',
  warehouseRecursive: false,
  warehouseKind: 'all', // all | book | manga
  warehouseItems: [],
  warehouseAllItems: [], // cached recursive scan for Manga gallery & instant search
  warehouseSelfIsManga: false,
  loadingWarehouse: false,

  // Settings data
  sources: [],
  sourceQuery: '',
  cdpInfo: null,
  rules: [],
  archiveTasks: [],

  // Active reader
  reader: null,
};

function applyTheme() {
  document.documentElement.setAttribute('data-theme', state.theme);
  localStorage.setItem(THEME_KEY, state.theme);
  const preset = WEB_ACCENTS.find(a => a.id === state.accentId) || WEB_ACCENTS[0];
  document.documentElement.style.setProperty('--accent', state.theme === 'dark' ? preset.dark : preset.light);
  localStorage.setItem(ACCENT_KEY, preset.id);
}

function toast(msg) {
  const root = document.getElementById('toast-root');
  const el = document.createElement('div');
  el.className = 'toast';
  el.textContent = msg;
  root.appendChild(el);
  setTimeout(() => el.remove(), 3200);
}

function closeContextMenus() {
  document.querySelectorAll('.ctx-menu').forEach(el => el.remove());
}

// ===== Data Loading =====
async function refreshShelf() {
  state.loadingShelf = true;
  render();
  try {
    const { books, groups } = await api.getBookshelf();
    state.books = books;
    state.groups = groups;
  } catch (e) {
    toast(e.message || '书架加载失败');
  } finally {
    state.loadingShelf = false;
    render();
  }
}

async function refreshWarehouse(path = state.warehousePath) {
  state.loadingWarehouse = true;
  state.warehousePath = path;
  render();
  try {
    const [st, data] = await Promise.all([
      api.libraryStatus().catch(err => ({ ok: false, error: err.message })),
      api.libraryList(path, '', state.warehouseRecursive ? 1 : 0),
    ]);
    state.warehouseStatus = st;
    state.warehouseItems = data?.items || [];
    state.warehouseSelfIsManga = !!data?.selfIsManga;
  } catch (e) {
    state.warehouseStatus = { ok: false, error: e.message };
    state.warehouseItems = [];
  } finally {
    state.loadingWarehouse = false;
    render();
  }
}

async function refreshWarehouseRecursive() {
  try {
    const data = await api.libraryList('', '', 1);
    state.warehouseAllItems = data?.items || [];
    if (state.tab === 'manga') render();
  } catch {}
}

async function loadSettingsData() {
  try {
    const [sources, rules, archives, cdp] = await Promise.all([
      api.getBookSources().catch(() => []),
      api.getReplaceRules().catch(() => []),
      api.archiveList().catch(() => []),
      api.cdpStatus().catch(() => null),
    ]);
    state.sources = sources || [];
    state.rules = rules || [];
    state.archiveTasks = archives || [];
    state.cdpInfo = cdp;
    render();
  } catch {}
}

async function bootstrapLoggedIn() {
  try {
    const info = await api.getUserInfo();
    if (info?.userInfo?.username) state.username = info.userInfo.username;
  } catch {}
  await Promise.all([refreshShelf(), refreshWarehouse(''), refreshWarehouseRecursive()]);
}

// ===== Reader Launcher =====
function openBookInReader(book) {
  closeContextMenus();
  const mount = document.createElement('div');
  mount.id = 'reader-overlay';
  document.body.appendChild(mount);

  state.reader = new StudioReader({
    mountEl: mount,
    book,
    toast,
    onClose: () => {
      state.reader?.destroy();
      mount.remove();
      state.reader = null;
      refreshShelf();
    },
    onArchive: (b) => openArchiveModal(b),
    onProgressSaved: (url, idx, title, total) => {
      const target = state.books.find(x => x.bookUrl === url);
      if (target) {
        target.durChapterIndex = idx;
        target.durChapterTitle = title;
        target.totalChapterNum = total;
        target.durChapterTime = Date.now();
      }
    },
  });
  state.reader.open();
}

async function openWarehouseItem(relPath, addToShelf = 1) {
  try {
    toast('正在打开 NAS 书籍…');
    const res = await api.libraryOpen(relPath, addToShelf);
    if (res?.book) {
      refreshShelf();
      openBookInReader(res.book);
    }
  } catch (e) {
    toast(e.message || '打开失败');
  }
}

// ===== Modals =====
function showModal(html, onBind) {
  const root = document.getElementById('modal-root');
  root.innerHTML = `<div class="modal-backdrop" id="active-modal">${html}</div>`;
  const backdrop = document.getElementById('active-modal');
  backdrop.addEventListener('click', e => {
    if (e.target === backdrop) closeModal();
  });
  backdrop.querySelectorAll('[data-close-modal]').forEach(b => b.addEventListener('click', closeModal));
  if (onBind) onBind(backdrop);
}

function closeModal() {
  document.getElementById('modal-root').innerHTML = '';
}

// Global Search Modal (Shelf + NAS Warehouse + Online Sources)
async function openSearchModal() {
  let mode = 'local'; // local | online
  let query = '';
  let onlineResults = [];
  let searching = false;
  let selectedSourceUrl = 'ALL';

  if (state.sources.length === 0) {
    api.getBookSources().then(s => { state.sources = s || []; }).catch(() => {});
  }
  if (state.warehouseAllItems.length === 0) {
    refreshWarehouseRecursive();
  }

  const renderSearch = () => {
    const q = query.trim().toLowerCase();
    let listHtml = '';

    if (mode === 'local') {
      const shelfHits = state.books.filter(b =>
        !q || (b.name || '').toLowerCase().includes(q) || (b.author || '').toLowerCase().includes(q)
      ).slice(0, 20);
      const nasHits = state.warehouseAllItems.filter(it =>
        !q || (it.title || it.name || '').toLowerCase().includes(q) || (it.author || '').toLowerCase().includes(q) || (it.path || '').toLowerCase().includes(q)
      ).slice(0, 25);

      listHtml = `
        <div style="margin-bottom:16px;">
          <div style="font-size:12px;color:var(--ink-3);font-weight:600;margin-bottom:8px;">我的书架 (${shelfHits.length})</div>
          ${shelfHits.length === 0 ? '<div style="font-size:13px;color:var(--ink-3);padding:8px 0;">未找到匹配的书架书籍</div>' : shelfHits.map(b => `
            <div class="search-result-item" data-open-shelf="${esc(b.bookUrl)}" style="cursor:pointer;">
              <div style="width:40px;flex-shrink:0;">${renderCover(b, { hideBadge: true, hideProgress: true })}</div>
              <div style="flex:1;min-width:0;">
                <div style="font-family:var(--font-serif);font-weight:600;font-size:14.5px;">${esc(b.name)}</div>
                <div style="font-size:12px;color:var(--ink-2);">${esc(b.author || '未知作者')} · ${esc(b.durChapterTitle || '未开始阅读')}</div>
              </div>
              <span class="tag">${esc(bookBadge(b).text)}</span>
            </div>`).join('')}
        </div>
        <div>
          <div style="font-size:12px;color:var(--ink-3);font-weight:600;margin-bottom:8px;">NAS 本地仓库 /vol4/1000/阅读 (${nasHits.length})</div>
          ${nasHits.length === 0 ? '<div style="font-size:13px;color:var(--ink-3);padding:8px 0;">仓库中未匹配到文件</div>' : nasHits.map(it => `
            <div class="search-result-item" data-open-nas="${esc(it.path)}" style="cursor:pointer;">
              <div class="folder-icon" style="width:36px;height:36px;">${it.isManga ? ICONS.manga : ICONS.book}</div>
              <div style="flex:1;min-width:0;">
                <div style="font-family:var(--font-serif);font-weight:600;font-size:14px;">${esc(it.title || it.name)}</div>
                <div style="font-size:12px;color:var(--ink-3);">${esc(it.path)} ${it.size ? '· ' + formatSize(it.size) : ''}</div>
              </div>
              <span class="tag ${it.isManga ? 'accent' : 'sage'}">${esc((it.format || '').toUpperCase())}</span>
            </div>`).join('')}
        </div>`;
    } else {
      const enabledSources = state.sources.filter(s => s.enabled);
      listHtml = `
        <div style="display:flex;gap:8px;align-items:center;margin-bottom:14px;flex-wrap:wrap;">
          <select class="select-clean" id="online-source-select" style="max-width:260px;">
            <option value="ALL">全部启用书源（前 10 个并发搜索）</option>
            ${enabledSources.map(s => `<option value="${esc(s.bookSourceUrl)}" ${selectedSourceUrl === s.bookSourceUrl ? 'selected' : ''}>${esc(s.bookSourceName)}</option>`).join('')}
          </select>
          <button class="btn btn-sm btn-primary" id="run-online-search" ${searching ? 'disabled' : ''}>${searching ? '搜索中…' : '全网搜索'}</button>
          <span style="font-size:12px;color:var(--ink-3);margin-left:auto;">共 ${enabledSources.length} 个可用书源</span>
        </div>
        ${searching && onlineResults.length === 0 ? '<div style="padding:36px 0;text-align:center;color:var(--ink-3);">正在向书源并发请求结果…</div>' : ''}
        ${!searching && onlineResults.length === 0 ? '<div style="padding:36px 0;text-align:center;color:var(--ink-3);">输入书名或作者名，点击「全网搜索」或按回车</div>' : ''}
        ${onlineResults.map((b, i) => `
          <div class="search-result-item">
            <div style="width:46px;flex-shrink:0;">${renderCover(b, { hideProgress: true })}</div>
            <div style="flex:1;min-width:0;">
              <div style="font-family:var(--font-serif);font-weight:600;font-size:15px;">${esc(b.name)}</div>
              <div style="font-size:12px;color:var(--ink-2);margin:2px 0;">${esc(b.author || '未知作者')} · <span style="color:var(--ink-3);">${esc(b.originName || '')}</span></div>
              <div style="font-size:12px;color:var(--ink-3);white-space:nowrap;overflow:hidden;text-overflow:ellipsis;">${esc(b.latestChapterTitle || b.intro || '')}</div>
            </div>
            <button class="btn btn-sm btn-primary" data-add-online="${i}">加入书架</button>
          </div>`).join('')}
      `;
    }

    showModal(`
      <div class="modal-panel search-modal-panel">
        <div class="search-input-bar">
          ${ICONS.search}
          <input id="global-search-input" placeholder="${mode === 'local' ? '即时搜索我的书架与 NAS 本地仓库…' : '输入网文 / 漫画名称按回车全网搜书…'}" value="${esc(query)}">
          <button class="btn btn-sm btn-ghost" data-close-modal>ESC</button>
        </div>
        <div style="display:flex;gap:8px;padding:10px 18px;border-bottom:1px solid var(--border);background:var(--surface-soft);">
          <button class="pill${mode === 'local' ? ' active' : ''}" data-search-mode="local">书架与 NAS 仓库</button>
          <button class="pill${mode === 'online' ? ' active' : ''}" data-search-mode="online">全网书源找书</button>
        </div>
        <div class="modal-body" style="min-height:320px;">${listHtml}</div>
      </div>
    `, (modal) => {
      const inp = modal.querySelector('#global-search-input');
      inp.focus();
      inp.setSelectionRange(inp.value.length, inp.value.length);
      inp.addEventListener('input', e => {
        query = e.target.value;
        if (mode === 'local') renderSearch();
      });
      inp.addEventListener('keydown', e => {
        if (e.key === 'Enter' && mode === 'online') runOnlineSearch();
      });
      modal.querySelectorAll('[data-search-mode]').forEach(btn => {
        btn.addEventListener('click', () => {
          mode = btn.dataset.searchMode;
          renderSearch();
        });
      });
      const sel = modal.querySelector('#online-source-select');
      if (sel) sel.addEventListener('change', e => { selectedSourceUrl = e.target.value; });
      const runBtn = modal.querySelector('#run-online-search');
      if (runBtn) runBtn.addEventListener('click', runOnlineSearch);

      modal.querySelectorAll('[data-open-shelf]').forEach(el => {
        el.addEventListener('click', () => {
          const b = state.books.find(x => x.bookUrl === el.dataset.openShelf);
          closeModal();
          if (b) openBookInReader(b);
        });
      });
      modal.querySelectorAll('[data-open-nas]').forEach(el => {
        el.addEventListener('click', () => {
          closeModal();
          openWarehouseItem(el.dataset.openNas, 1);
        });
      });
      modal.querySelectorAll('[data-add-online]').forEach(btn => {
        btn.addEventListener('click', async () => {
          const b = onlineResults[Number(btn.dataset.addOnline)];
          if (!b) return;
          btn.disabled = true;
          btn.textContent = '加入中…';
          try {
            await api.saveBook(b, 1);
            toast(`《${b.name}》已加入书架`);
            btn.textContent = '已加入 ✓';
            refreshShelf();
          } catch (e) {
            toast(e.message || '加入失败');
            btn.disabled = false;
            btn.textContent = '加入书架';
          }
        });
      });
    });
  };

  const runOnlineSearch = async () => {
    const q = query.trim();
    if (!q) { toast('请输入搜索关键词'); return; }
    if (state.sources.length === 0) {
      state.sources = await api.getBookSources().catch(() => []);
    }
    const targets = selectedSourceUrl === 'ALL'
      ? state.sources.filter(s => s.enabled).slice(0, 10)
      : state.sources.filter(s => s.bookSourceUrl === selectedSourceUrl);
    if (targets.length === 0) {
      toast('没有启用的书源，请先在设置中启用书源');
      return;
    }
    searching = true;
    onlineResults = [];
    renderSearch();

    const grouped = new Map();
    const rebuildGrouped = () => {
      const ql = q.toLowerCase();
      const arr = [];
      for (const items of grouped.values()) {
        const primary = { ...items[0] };
        const bestKnown = items._bestHdCover || primary.coverUrl || items.find(x => x.coverUrl)?.coverUrl || '';
        if (bestKnown) primary.coverUrl = api.upgradeHdCoverUrl(bestKnown);
        primary._sourceCount = items.length;
        arr.push(primary);
      }
      arr.sort((a, b) => {
        const ae = (a.name || '').toLowerCase() === ql ? 1 : 0;
        const be = (b.name || '').toLowerCase() === ql ? 1 : 0;
        if (ae !== be) return be - ae;
        return (b._sourceCount || 1) - (a._sourceCount || 1);
      });
      onlineResults = arr;
    };

    await Promise.allSettled(targets.map(async s => {
      try {
        const res = await api.searchBook(s.bookSourceUrl, q, 1);
        if (Array.isArray(res) && res.length > 0) {
          for (const item of res.slice(0, 10)) {
            const key = `${(item.name || '').trim()}||${(item.author || '').trim()}`;
            if (!grouped.has(key)) grouped.set(key, []);
            grouped.get(key).push(item);
          }
          rebuildGrouped();
          renderSearch();
        }
      } catch {}
    }));
    searching = false;
    rebuildGrouped();
    renderSearch();

    // Auto-select the sharpest HD cover across all sources for top search results
    const topGroups = Array.from(grouped.values()).slice(0, 14);
    await Promise.allSettled(topGroups.map(async items => {
      const best = await pickClearestCoverUrl(items);
      if (best && best.raw) {
        items._bestHdCover = best.raw;
      }
    }));
    rebuildGrouped();
    if (document.getElementById('global-search-input')) renderSearch();
  };

  renderSearch();
}

// Archive Online Book/Manga -> NAS Local Book Modal
function openArchiveModal(book) {
  const isManga = Number(book.type) === 2;
  let format = isManga ? 'cbz' : 'epub';
  let useReplaceRule = true;
  let replaceOnShelf = true;
  let targetDir = '归档';
  let activeTask = null;
  let pollTimer = null;

  const stopPoll = () => { if (pollTimer) { clearInterval(pollTimer); pollTimer = null; } };

  const renderArchive = () => {
    const isRunning = activeTask && !['done', 'error'].includes(activeTask.status);
    const pct = activeTask && activeTask.total > 0
      ? Math.round((activeTask.current / activeTask.total) * 100) : 0;

    showModal(`
      <div class="modal-panel" style="max-width:520px;">
        <div class="modal-header">
          <h3 class="modal-title">归档为 NAS 本地电子书</h3>
          <button class="btn btn-sm btn-ghost" data-close-modal>✕</button>
        </div>
        <div class="modal-body">
          <div style="display:flex;gap:14px;align-items:center;margin-bottom:18px;padding:12px;border-radius:12px;background:var(--surface-soft);">
            <div style="width:48px;flex-shrink:0;">${renderCover(book, { hideBadge: true, hideProgress: true })}</div>
            <div style="min-width:0;">
              <div style="font-family:var(--font-serif);font-weight:700;font-size:15.5px;">${esc(book.name)}</div>
              <div style="font-size:12.5px;color:var(--ink-2);">${esc(book.author || '未知作者')} · 共 ${book.totalChapterNum || '?'} 章</div>
            </div>
          </div>

          ${!activeTask ? `
            <div class="field">
              <label>归档格式</label>
              <div class="pill-group">
                <button class="pill${format === 'epub' ? ' active' : ''}" data-fmt="epub">标准 EPUB（含封面/目录/插图）</button>
                <button class="pill${format === 'cbz' ? ' active' : ''}" data-fmt="cbz">CBZ 漫画包</button>
                <button class="pill${format === 'txt' ? ' active' : ''}" data-fmt="txt">纯文本 TXT</button>
              </div>
            </div>
            <div class="field">
              <label>存入 NAS 仓库子目录（位于 /vol4/1000/阅读/ 下）</label>
              <input class="input" id="archive-dir" value="${esc(targetDir)}" placeholder="归档">
            </div>
            <div class="field">
              <label style="display:flex;align-items:center;gap:8px;cursor:pointer;">
                <input type="checkbox" id="archive-replace-rule" ${useReplaceRule ? 'checked' : ''}>
                归档时应用我的净化替换规则
              </label>
            </div>
            <div class="field">
              <label style="display:flex;align-items:center;gap:8px;cursor:pointer;">
                <input type="checkbox" id="archive-replace-shelf" ${replaceOnShelf ? 'checked' : ''}>
                归档完成后无缝替换书架上的网文版本（保留当前阅读进度）
              </label>
            </div>
          ` : `
            <div style="padding:10px 0;">
              <div style="font-size:14px;font-weight:600;margin-bottom:8px;">
                ${activeTask.status === 'done' ? '✅ 归档完成' : activeTask.status === 'error' ? '❌ 归档失败' : '⏳ 正在后台转换并写入 NAS…'}
              </div>
              <div style="font-size:13px;color:var(--ink-2);margin-bottom:12px;">${esc(activeTask.message || '')}</div>
              <div class="progress-track" style="height:8px;margin-bottom:8px;">
                <div class="progress-fill" style="width:${activeTask.status === 'done' ? 100 : pct}%;"></div>
              </div>
              <div style="font-size:12px;color:var(--ink-3);">
                ${activeTask.total > 0 ? `章节进度：${activeTask.current} / ${activeTask.total} (${pct}%)` : ''}
              </div>
            </div>
          `}
        </div>
        <div class="modal-footer">
          ${!activeTask ? `
            <button class="btn btn-secondary" data-close-modal>取消</button>
            <button class="btn btn-primary" id="start-archive-btn">开始归档存 NAS</button>
          ` : activeTask.status === 'done' ? `
            <button class="btn btn-secondary" data-close-modal>关闭</button>
            <button class="btn btn-primary" id="open-archived-btn">立即打开本地归档书</button>
          ` : `
            <button class="btn btn-secondary" data-close-modal>${isRunning ? '转入后台运行' : '关闭'}</button>
          `}
        </div>
      </div>
    `, (modal) => {
      modal.querySelectorAll('[data-close-modal]').forEach(b => b.addEventListener('click', stopPoll));
      modal.querySelectorAll('[data-fmt]').forEach(b => b.addEventListener('click', () => {
        format = b.dataset.fmt;
        renderArchive();
      }));
      const startBtn = modal.querySelector('#start-archive-btn');
      if (startBtn) {
        startBtn.addEventListener('click', async () => {
          targetDir = modal.querySelector('#archive-dir')?.value?.trim() || '归档';
          useReplaceRule = !!modal.querySelector('#archive-replace-rule')?.checked;
          replaceOnShelf = !!modal.querySelector('#archive-replace-shelf')?.checked;
          try {
            activeTask = await api.archiveStart({
              bookUrl: book.bookUrl,
              format,
              useReplaceRule: useReplaceRule ? 1 : 0,
              replaceOnShelf: replaceOnShelf ? 1 : 0,
              targetDir,
            });
            renderArchive();
            pollTimer = setInterval(async () => {
              try {
                activeTask = await api.archiveStatus(activeTask.taskId);
                renderArchive();
                if (activeTask.status === 'done' || activeTask.status === 'error') {
                  stopPoll();
                  if (activeTask.status === 'done') {
                    refreshShelf();
                    refreshWarehouse();
                    refreshWarehouseRecursive();
                  }
                }
              } catch { stopPoll(); }
            }, 1200);
          } catch (e) {
            toast(e.message || '启动归档失败');
          }
        });
      }
      const openBtn = modal.querySelector('#open-archived-btn');
      if (openBtn && activeTask?.savedPath) {
        openBtn.addEventListener('click', () => {
          stopPoll();
          closeModal();
          openWarehouseItem(activeTask.savedPath, 1);
        });
      }
    });
  };

  renderArchive();
}

// Book Detail & Actions Modal
function openBookDetailModal(book) {
  const isOnline = book.origin && book.origin !== 'loc_book';
  const pct = progressPct(book);
  showModal(`
    <div class="modal-panel" style="max-width:560px;">
      <div class="modal-header">
        <h3 class="modal-title">书籍详情</h3>
        <button class="btn btn-sm btn-ghost" data-close-modal>✕</button>
      </div>
      <div class="modal-body">
        <div style="display:flex;gap:20px;margin-bottom:20px;">
          <div style="width:110px;flex-shrink:0;">${renderCover(book, { hideProgress: true })}</div>
          <div style="flex:1;min-width:0;">
            <h2 style="font-family:var(--font-serif);margin:0 0 6px;font-size:20px;">${esc(book.name)}</h2>
            <div style="font-size:13.5px;color:var(--ink-2);margin-bottom:10px;">${esc(book.author || '未知作者')}</div>
            <div style="display:flex;gap:6px;flex-wrap:wrap;margin-bottom:12px;">
              <span class="tag ${bookBadge(book).cls === 'manga' ? 'accent' : 'sage'}">${esc(bookBadge(book).text)}</span>
              ${book.bookgroup ? `<span class="tag">${esc(book.bookgroup)}</span>` : ''}
              <span class="tag">已读 ${pct}% (${(book.durChapterIndex || 0) + 1}/${book.totalChapterNum || 0})</span>
            </div>
            <div style="font-size:12.5px;color:var(--ink-3);margin-bottom:10px;">当前进度：${esc(book.durChapterTitle || '尚未阅读')}</div>
            <button class="btn btn-sm btn-secondary" id="detail-hd-cover-btn">✨ 自动匹配最高清封面</button>
          </div>
        </div>
        <div style="font-size:13.5px;line-height:1.75;color:var(--ink-2);background:var(--surface-soft);padding:14px 16px;border-radius:12px;margin-bottom:16px;max-height:160px;overflow-y:auto;">
          ${esc(book.customIntro || book.intro || '暂无简介')}
        </div>
        <div class="field">
          <label>所属书架分组</label>
          <div style="display:flex;gap:8px;">
            <select class="select-clean" id="detail-group-select" style="flex:1;padding:8px 12px;">
              <option value="">未分组</option>
              ${state.groups.map(g => `<option value="${esc(g.bookgroup)}" ${book.bookgroup === g.bookgroup ? 'selected' : ''}>${esc(g.bookgroup)}</option>`).join('')}
            </select>
            <button class="btn btn-sm btn-secondary" id="save-group-btn">保存分组</button>
          </div>
        </div>
      </div>
      <div class="modal-footer" style="justify-content:space-between;">
        <button class="btn btn-danger" id="detail-delete-btn">移出书架</button>
        <div style="display:flex;gap:8px;">
          ${isOnline ? `<button class="btn btn-sage" id="detail-archive-btn">📦 归档存 NAS</button>` : ''}
          <button class="btn btn-primary" id="detail-read-btn">开始阅读</button>
        </div>
      </div>
    </div>
  `, (modal) => {
    modal.querySelector('#detail-read-btn').addEventListener('click', () => {
      closeModal();
      openBookInReader(book);
    });
    const hdCoverBtn = modal.querySelector('#detail-hd-cover-btn');
    if (hdCoverBtn) {
      hdCoverBtn.addEventListener('click', async () => {
        hdCoverBtn.disabled = true;
        hdCoverBtn.textContent = '正在全源筛选最清晰封面…';
        try {
          if (state.sources.length === 0) {
            state.sources = await api.getBookSources().catch(() => []);
          }
          const srcs = state.sources.filter(s => s.enabled).slice(0, 14);
          const candidates = [];
          if (book.coverUrl) candidates.push({ coverUrl: book.coverUrl, origin: book.origin || '' });
          const kw = (book.name || '').trim();
          await Promise.allSettled(srcs.map(async s => {
            try {
              const list = await api.searchBook(s.bookSourceUrl, kw, 1);
              for (const item of (list || [])) {
                if (item.coverUrl && ((item.name || '').includes(kw) || kw.includes(item.name || ''))) {
                  candidates.push(item);
                }
              }
            } catch {}
          }));
          const best = await pickClearestCoverUrl(candidates);
          if (!best) {
            toast('未找到更高清的可用封面');
            hdCoverBtn.disabled = false;
            hdCoverBtn.textContent = '✨ 自动匹配最高清封面';
            return;
          }
          const updated = { ...book, coverUrl: best.raw, customCoverUrl: best.raw };
          await api.saveBookInfo(updated);
          book.coverUrl = best.raw;
          book.customCoverUrl = best.raw;
          toast(`已换为最清晰封面（${best.width}×${best.height}）`);
          refreshShelf();
          openBookDetailModal(book);
        } catch (e) {
          toast(e.message || '匹配高清封面失败');
          hdCoverBtn.disabled = false;
          hdCoverBtn.textContent = '✨ 自动匹配最高清封面';
        }
      });
    }
    const archBtn = modal.querySelector('#detail-archive-btn');
    if (archBtn) {
      archBtn.addEventListener('click', () => { closeModal(); openArchiveModal(book); });
    }
    modal.querySelector('#save-group-btn').addEventListener('click', async () => {
      const grp = modal.querySelector('#detail-group-select').value;
      try {
        await api.setGroup(book.bookUrl, grp);
        toast('分组已更新');
        refreshShelf();
      } catch (e) { toast(e.message); }
    });
    modal.querySelector('#detail-delete-btn').addEventListener('click', async () => {
      const isNas = (book.bookUrl || '').startsWith('nas://');
      const ok = confirm(isNas
        ? `确定将《${book.name}》移出书架吗？（NAS 仓库中的原文件会保留，不会被删除）`
        : `确定将《${book.name}》移出书架并清理缓存吗？`);
      if (!ok) return;
      try {
        await api.deleteBook(book.bookUrl);
        toast(`已移出《${book.name}》`);
        closeModal();
        refreshShelf();
      } catch (e) { toast(e.message); }
    });
  });
}

// Book Context Menu
function openBookContextMenu(e, book) {
  e.preventDefault();
  e.stopPropagation();
  closeContextMenus();
  const isOnline = book.origin && book.origin !== 'loc_book';
  const menu = document.createElement('div');
  menu.className = 'ctx-menu';
  const x = Math.min(e.clientX, window.innerWidth - 210);
  const y = Math.min(e.clientY, window.innerHeight - 220);
  menu.style.left = `${x}px`;
  menu.style.top = `${y}px`;
  menu.innerHTML = `
    <button class="ctx-item" data-act="read">📖 继续阅读</button>
    <button class="ctx-item" data-act="detail">ℹ️ 详情与分组</button>
    ${isOnline ? `<button class="ctx-item" data-act="archive">📦 归档为本地书存 NAS</button>` : ''}
    <button class="ctx-item danger" data-act="delete">🗑️ 移出书架</button>
  `;
  document.body.appendChild(menu);

  menu.querySelectorAll('[data-act]').forEach(btn => {
    btn.addEventListener('click', async () => {
      closeContextMenus();
      const a = btn.dataset.act;
      if (a === 'read') openBookInReader(book);
      else if (a === 'detail') openBookDetailModal(book);
      else if (a === 'archive') openArchiveModal(book);
      else if (a === 'delete') {
        const isNas = (book.bookUrl || '').startsWith('nas://');
        if (!confirm(isNas ? `将《${book.name}》移出书架？（保留 NAS 原文件）` : `将《${book.name}》移出书架并清理缓存？`)) return;
        try {
          await api.deleteBook(book.bookUrl);
          toast(`已移出《${book.name}》`);
          refreshShelf();
        } catch (err) { toast(err.message); }
      }
    });
  });
}

// Source Debug Modal
function openSourceDebugModal(source) {
  let key = source.checkKeyWord || '诡秘之主';
  let result = null;
  let running = false;

  const renderDebug = () => {
    showModal(`
      <div class="modal-panel" style="max-width:660px;">
        <div class="modal-header">
          <h3 class="modal-title">调试书源：${esc(source.bookSourceName)}</h3>
          <button class="btn btn-sm btn-ghost" data-close-modal>✕</button>
        </div>
        <div class="modal-body">
          <div style="display:flex;gap:8px;margin-bottom:16px;">
            <input class="input" id="dbg-key" value="${esc(key)}" placeholder="输入测试书名…">
            <button class="btn btn-primary" id="dbg-run" ${running ? 'disabled' : ''}>${running ? '调试中…' : '运行全链路测试'}</button>
          </div>
          ${result ? `
            <pre style="background:var(--surface-soft);padding:14px;border-radius:10px;font-size:12px;font-family:var(--font-mono);overflow:auto;max-height:420px;white-space:pre-wrap;word-break:break-word;">${esc(JSON.stringify(result, null, 2))}</pre>
          ` : `<div style="color:var(--ink-3);font-size:13px;">点击「运行全链路测试」将依次验证：搜索 → 详情 → 目录 → 正文，并展示每步耗时与报错。</div>`}
        </div>
      </div>
    `, (modal) => {
      modal.querySelector('#dbg-run').addEventListener('click', async () => {
        key = modal.querySelector('#dbg-key').value.trim() || '诡秘之主';
        running = true;
        renderDebug();
        try {
          result = await api.debugSource(source.bookSourceUrl, key);
        } catch (e) {
          result = { error: e.message };
        }
        running = false;
        renderDebug();
      });
    });
  };
  renderDebug();
}

// ===== View Renderers =====
function renderLogin() {
  return `
    <div class="login-shell">
      <div class="login-card">
        <div class="login-crest"><img src="/studio/logo.png?v=4" alt="轻阅读" class="brand-logo-img"></div>
        <h1 class="login-title">轻阅读</h1>
        <p class="login-sub">私人 NAS 电子书与漫画书房</p>
        <form id="login-form">
          <div class="field">
            <label>账号或邮箱</label>
            <input class="input" id="login-user" value="${esc(state.username)}" placeholder="请输入用户名或邮箱" required autofocus>
          </div>
          <div class="field">
            <label>密码</label>
            <input class="input" id="login-pass" type="password" placeholder="请输入密码" required>
          </div>
          <button type="submit" class="btn btn-primary btn-block" id="login-submit" style="margin-top:8px;">进入书房</button>
        </form>
        <div style="display:flex;justify-content:flex-end;align-items:center;margin-top:20px;font-size:12.5px;color:var(--ink-3);">
          <button type="button" class="btn btn-sm btn-ghost" data-toggle-theme>
            ${state.theme === 'dark' ? ICONS.sun + ' 暖白纸感' : ICONS.moon + ' 午夜书房'}
          </button>
        </div>
      </div>
    </div>`;
}

function getFilteredBooks() {
  let list = state.books.slice();
  if (state.shelfFilter === 'local') {
    list = list.filter(b => b.origin === 'loc_book');
  } else if (state.shelfFilter === 'manga') {
    list = list.filter(b => Number(b.type) === 2 || (b.bookUrl || '').toLowerCase().endsWith('.cbz'));
  } else if (state.shelfFilter === 'online') {
    list = list.filter(b => b.origin !== 'loc_book');
  } else if (state.shelfFilter.startsWith('group:')) {
    const g = state.shelfFilter.slice(6);
    list = list.filter(b => (b.bookgroup || '') === g);
  }

  if (state.shelfSort === 'name') {
    list.sort((a, b) => (a.name || '').localeCompare(b.name || '', 'zh-CN'));
  } else if (state.shelfSort === 'progress') {
    list.sort((a, b) => progressPct(b) - progressPct(a));
  } else {
    list.sort((a, b) => Number(b.durChapterTime || 0) - Number(a.durChapterTime || 0));
  }
  return list;
}

function renderShelfView() {
  const sortedByRecent = state.books.slice().sort((a, b) => Number(b.durChapterTime || 0) - Number(a.durChapterTime || 0));
  const hero = sortedByRecent[0];
  const books = getFilteredBooks();

  const heroHtml = hero ? (() => {
    const pct = progressPct(hero);
    const isOnline = hero.origin && hero.origin !== 'loc_book';
    return `
      <section class="hero-card">
        <div class="hero-cover-wrap" data-open-book="${esc(hero.bookUrl)}">
          ${renderCover(hero, { hideProgress: true })}
        </div>
        <div class="hero-info">
          <div class="hero-eyebrow" style="display:inline-flex;align-items:center;gap:7px;">
            <span>继续阅读 · 最近翻阅</span>
            ${originDotHtml(hero)}
            <span style="color:var(--ink-3);font-weight:600;letter-spacing:0;">${esc(bookBadge(hero).text)}</span>
          </div>
          <h2 class="hero-title">${esc(hero.name)}</h2>
          <p class="hero-sub">${esc(hero.author || '未知作者')} · ${esc(hero.durChapterTitle || '准备开始阅读')}</p>
          <div class="hero-progress-row">
            <div class="progress-track"><div class="progress-fill" style="width:${pct}%"></div></div>
            <span class="progress-label">已读 ${pct}% · 第 ${(hero.durChapterIndex || 0) + 1}/${hero.totalChapterNum || 0} 章</span>
          </div>
          <div class="hero-actions">
            <button class="btn btn-primary" data-open-book="${esc(hero.bookUrl)}">继续阅读</button>
            <button class="btn btn-secondary" data-detail-book="${esc(hero.bookUrl)}">书籍详情</button>
            ${isOnline ? `<button class="btn btn-sage" data-archive-book="${esc(hero.bookUrl)}">${ICONS.archive} 归档为本地书存 NAS</button>` : ''}
          </div>
        </div>
      </section>`;
  })() : '';

  const customGroups = state.groups.map(g => g.bookgroup).filter(g => g && g !== '全部' && g !== '未分组');
  const filterHtml = `
    <div class="filter-bar">
      <div class="pill-group">
        <button class="pill${state.shelfFilter === 'all' ? ' active' : ''}" data-shelf-filter="all">全部 (${state.books.length})</button>
        <button class="pill${state.shelfFilter === 'local' ? ' active' : ''}" data-shelf-filter="local">本地藏书</button>
        <button class="pill${state.shelfFilter === 'manga' ? ' active' : ''}" data-shelf-filter="manga">漫画</button>
        <button class="pill${state.shelfFilter === 'online' ? ' active' : ''}" data-shelf-filter="online">网文连载</button>
        ${customGroups.map(g => `<button class="pill${state.shelfFilter === 'group:' + g ? ' active' : ''}" data-shelf-filter="group:${esc(g)}">${esc(g)}</button>`).join('')}
      </div>
      <div class="filter-right">
        <select class="select-clean" id="shelf-sort">
          <option value="recent" ${state.shelfSort === 'recent' ? 'selected' : ''}>最近阅读</option>
          <option value="name" ${state.shelfSort === 'name' ? 'selected' : ''}>按书名</option>
          <option value="progress" ${state.shelfSort === 'progress' ? 'selected' : ''}>按阅读进度</option>
        </select>
        <button class="btn btn-sm btn-secondary" data-toggle-shelf-view>${state.shelfView === 'grid' ? '列表视图' : '封面墙'}</button>
      </div>
    </div>`;

  if (state.loadingShelf && state.books.length === 0) {
    return `<div class="empty-state"><h3>正在整理书架…</h3></div>`;
  }
  if (books.length === 0) {
    return `${heroHtml}${filterHtml}
      <div class="empty-state">
        <h3>书架这里空空如也</h3>
        <p>你可以从「NAS 本地仓库」直接调用 /vol4/1000/阅读 里的书和漫画，或者点击右上角搜索全网找书。</p>
        <div style="display:flex;gap:10px;justify-content:center;">
          <button class="btn btn-primary" data-go-tab="warehouse">前往 NAS 本地仓库</button>
          <button class="btn btn-secondary" data-open-search>右上角搜索找书</button>
        </div>
      </div>`;
  }

  const collectionHtml = state.shelfView === 'grid'
    ? `<div class="book-grid">
        ${books.map(b => `
          <div class="book-card" data-open-book="${esc(b.bookUrl)}" data-ctx-book="${esc(b.bookUrl)}">
            ${renderCover(b, { showMenu: true })}
            <div class="book-title">${esc(b.name)}</div>
            <div class="book-meta">${originDotHtml(b)}<span class="book-meta-text">${esc(b.author || '未知作者')} · ${progressPct(b)}%</span></div>
          </div>`).join('')}
      </div>`
    : `<div class="book-list">
        ${books.map(b => `
          <div class="book-list-row" data-open-book="${esc(b.bookUrl)}" data-ctx-book="${esc(b.bookUrl)}">
            <div class="book-list-cover">${renderCover(b, { hideBadge: true, hideProgress: true })}</div>
            <div class="book-list-main">
              <div class="book-list-title">${esc(b.name)}</div>
              <div class="book-list-sub">${esc(b.author || '未知作者')} · ${esc(b.durChapterTitle || '未开始阅读')}</div>
            </div>
            <span class="tag ${bookBadge(b).cls === 'manga' ? 'accent' : 'sage'}">${esc(bookBadge(b).text)}</span>
            <span style="font-size:12.5px;color:var(--ink-3);min-width:44px;text-align:right;">${progressPct(b)}%</span>
            <button class="btn btn-icon btn-ghost" data-book-menu="${esc(b.bookUrl)}">${ICONS.more}</button>
          </div>`).join('')}
      </div>`;

  return `${heroHtml}${filterHtml}${collectionHtml}`;
}

function renderWarehouseView() {
  const st = state.warehouseStatus;
  const ok = st?.ok === true;
  const parts = state.warehousePath ? state.warehousePath.split('/').filter(Boolean) : [];
  const dirs = state.warehouseKind === 'all'
    ? state.warehouseItems.filter(i => i.isDir && !i.isManga)
    : [];
  const mangaDirs = state.warehouseItems.filter(i => i.isDir && i.isManga);
  const files = state.warehouseItems.filter(i => !i.isDir);
  const allReadable = [...mangaDirs, ...files];
  const readableItems = state.warehouseKind === 'manga'
    ? allReadable.filter(i => i.isManga)
    : (state.warehouseKind === 'book' ? allReadable.filter(i => !i.isManga) : allReadable);

  let accPath = '';
  const crumbsHtml = `
    <div class="breadcrumbs">
      <button class="crumb${parts.length === 0 ? ' current' : ''}" data-nas-dir="">仓库根目录</button>
      ${parts.map((p, idx) => {
        accPath = accPath ? `${accPath}/${p}` : p;
        return `<span>/</span><button class="crumb${idx === parts.length - 1 ? ' current' : ''}" data-nas-dir="${esc(accPath)}">${esc(p)}</button>`;
      }).join('')}
      ${state.warehouseSelfIsManga ? `<button class="btn btn-sm btn-primary" style="margin-left:auto;" data-nas-open="${esc(state.warehousePath)}">🎨 将当前目录作为漫画阅读</button>` : ''}
    </div>`;

  return `
    <div class="warehouse-banner">
      <div style="display:flex;align-items:center;gap:12px;flex-wrap:wrap;">
        <span class="warehouse-path-pill">
          <span class="dot ${ok ? 'ok' : 'err'}"></span>
          NAS 目录：/vol4/1000/阅读${state.warehousePath ? '/' + esc(state.warehousePath) : ''}
        </span>
        <span style="font-size:12.5px;color:var(--ink-3);">
          ${ok ? '直连就绪 · 放进目录的 EPUB / TXT / CBZ / ZIP / 漫画文件夹均可直接阅读' : '连接异常：' + esc(st?.error || '仓库服务未启动')}
        </span>
      </div>
      <div style="display:flex;gap:8px;flex-wrap:wrap;align-items:center;">
        <button class="pill${state.warehouseKind === 'all' ? ' active' : ''}" data-nas-kind="all">全部</button>
        <button class="pill${state.warehouseKind === 'book' ? ' active' : ''}" data-nas-kind="book">电子书</button>
        <button class="pill${state.warehouseKind === 'manga' ? ' active' : ''}" data-nas-kind="manga">漫画</button>
        <button class="btn btn-sm ${state.warehouseRecursive ? 'btn-sage' : 'btn-secondary'}" id="nas-toggle-recursive" title="切换按目录浏览或递归展开全部子文件夹">
          ${state.warehouseRecursive ? '📂 已展开全部子目录' : '📁 按目录浏览'}
        </button>
        <button class="btn btn-sm btn-secondary" id="nas-mkdir-btn">新建文件夹</button>
        <button class="btn btn-sm btn-secondary" id="nas-refresh-btn">刷新扫描</button>
        <button class="btn btn-sm btn-primary" id="nas-upload-btn">${ICONS.upload} 上传到此目录</button>
        <input type="file" id="nas-file-input" multiple accept=".epub,.txt,.cbz,.zip" style="display:none;">
      </div>
    </div>

    ${crumbsHtml}

    <div class="dropzone-hint" id="nas-dropzone">
      拖拽 <strong>EPUB / TXT / CBZ / ZIP</strong> 文件到此处，直接存入 NAS 的 <code>/vol4/1000/阅读${state.warehousePath ? '/' + esc(state.warehousePath) : ''}</code>
    </div>

    ${state.loadingWarehouse ? '<div class="empty-state"><h3>正在扫描 NAS 目录…</h3></div>' : `
      ${dirs.length > 0 ? `
        <div style="font-size:12.5px;color:var(--ink-3);font-weight:600;margin-bottom:10px;">子文件夹 (${dirs.length})</div>
        <div class="folder-grid">
          ${dirs.map(d => `
            <div class="folder-card" data-nas-dir="${esc(d.path)}">
              <div class="folder-icon">${ICONS.folder}</div>
              <div style="min-width:0;flex:1;">
                <div class="folder-name">${esc(d.name)}</div>
                <div class="folder-meta">${d.childCount || 0} 项内容</div>
              </div>
            </div>`).join('')}
        </div>` : ''}

      ${readableItems.length > 0 ? `
        <div style="font-size:12.5px;color:var(--ink-3);font-weight:600;margin-bottom:14px;">书籍与漫画 (${readableItems.length})</div>
        <div class="book-grid">
          ${readableItems.map(it => {
            const pseudo = {
              name: it.title || it.name,
              author: it.author || (it.isManga ? (it.subMangaChapters ? `${it.subMangaChapters} 话` : `${it.directImageCount || ''} 漫画`) : formatSize(it.size)),
              coverUrl: it.coverUrl || '',
              bookUrl: it.bookUrl,
              origin: 'loc_book',
              type: it.isManga ? 2 : 0,
              durChapterIndex: it.durChapterIndex || 0,
              totalChapterNum: it.totalChapterNum || 0,
            };
            return `
              <div class="book-card" data-nas-open="${esc(it.path)}">
                ${renderCover(pseudo, { hideProgress: !it.inShelf })}
                <div class="book-title">${esc(pseudo.name)}</div>
                <div class="book-meta" style="justify-content:space-between;gap:6px;">
                  <span style="display:inline-flex;align-items:center;gap:5px;overflow:hidden;min-width:0;flex:1;">
                    ${originDotHtml(pseudo)}
                    <span class="book-meta-text">${esc(bookBadge(pseudo).text)} · ${it.inShelf ? '已在书架' : esc(pseudo.author || formatSize(it.size))}</span>
                  </span>
                  <span style="display:inline-flex;gap:4px;flex-shrink:0;">
                    ${it.isDir ? `<button class="btn btn-sm btn-ghost" style="padding:1px 5px;font-size:11px;" data-nas-enter="${esc(it.path)}" title="进入目录">目录</button>` : ''}
                    ${!it.isDir ? `<a class="btn btn-sm btn-ghost" style="padding:1px 5px;font-size:11px;color:var(--ink-3);" href="${api.libraryDownloadUrl(it.path)}" data-stop-prop title="下载原文件">↓</a>` : ''}
                    <button class="btn btn-sm btn-ghost" style="padding:1px 5px;font-size:11px;color:var(--danger);" data-nas-del="${esc(it.path)}" title="删除">✕</button>
                  </span>
                </div>
              </div>`;
          }).join('')}
        </div>` : (dirs.length === 0 ? `
          <div class="empty-state">
            <h3>当前目录暂无电子书或漫画</h3>
            <p>你可以直接通过飞牛文件管理 / SMB 把 EPUB、TXT、CBZ、ZIP 或漫画图片文件夹放进 <code>/vol4/1000/阅读</code>，或直接把文件拖到上方虚线框上传。</p>
          </div>` : '')}
    `}
  `;
}

function renderMangaView() {
  const shelfManga = state.books.filter(b => Number(b.type) === 2 || (b.bookUrl || '').toLowerCase().endsWith('.cbz'));
  const shelfUrls = new Set(shelfManga.map(b => b.bookUrl));
  const nasManga = state.warehouseAllItems.filter(it => it.isManga && !shelfUrls.has(it.bookUrl));

  return `
    <div style="margin-bottom:26px;">
      <div style="display:flex;align-items:baseline;justify-content:space-between;margin-bottom:14px;">
        <h3 style="font-family:var(--font-serif);margin:0;font-size:17px;">正在追看的漫画 (${shelfManga.length})</h3>
        <button class="btn btn-sm btn-secondary" data-open-search>搜索在线漫源</button>
      </div>
      ${shelfManga.length === 0
        ? `<div class="empty-state" style="padding:36px 20px;"><h3>书架中还没有漫画</h3><p>把 CBZ / ZIP / 漫画图片文件夹放进 NAS <code>/vol4/1000/阅读</code>，或通过右上角搜索添加在线漫画。</p></div>`
        : `<div class="book-grid">
            ${shelfManga.map(b => `
              <div class="book-card" data-open-book="${esc(b.bookUrl)}" data-ctx-book="${esc(b.bookUrl)}">
                ${renderCover(b, { showMenu: true })}
                <div class="book-title">${esc(b.name)}</div>
                <div class="book-meta">${esc(b.durChapterTitle || b.author || '漫画')}</div>
              </div>`).join('')}
          </div>`}
    </div>

    <div>
      <div style="display:flex;align-items:baseline;justify-content:space-between;margin-bottom:14px;">
        <h3 style="font-family:var(--font-serif);margin:0;font-size:17px;">NAS 仓库中的本地漫画 (${nasManga.length})</h3>
        <button class="btn btn-sm btn-secondary" data-go-tab="warehouse">管理仓库文件</button>
      </div>
      ${nasManga.length === 0
        ? `<div style="font-size:13px;color:var(--ink-3);padding:12px 0;">暂无未入架的本地漫画（支持 .cbz、.zip 及直接存放图片的漫画文件夹）</div>`
        : `<div class="book-grid">
            ${nasManga.map(it => {
              const pseudo = {
                name: it.title || it.name,
                author: it.subMangaChapters ? `${it.subMangaChapters} 话` : formatSize(it.size),
                coverUrl: it.coverUrl || '',
                bookUrl: it.bookUrl,
                origin: 'loc_book',
                type: 2,
              };
              return `
                <div class="book-card" data-nas-open="${esc(it.path)}">
                  ${renderCover(pseudo, { hideProgress: true })}
                  <div class="book-title">${esc(pseudo.name)}</div>
                  <div class="book-meta">${esc(it.path)}</div>
                </div>`;
            }).join('')}
          </div>`}
    </div>`;
}

function renderSettingsView() {
  const sub = state.settingsSub;
  let body = '';

  if (sub === 'overview') {
    const localCount = state.books.filter(b => b.origin === 'loc_book').length;
    const mangaCount = state.books.filter(b => Number(b.type) === 2).length;
    const onlineCount = state.books.length - localCount;
    body = `
      <div style="display:grid;grid-template-columns:repeat(auto-fit,minmax(170px,1fr));gap:14px;margin-bottom:18px;">
        <div class="card-box" style="margin:0;"><div style="font-size:12px;color:var(--ink-3);">书架总藏书</div><div style="font-family:var(--font-serif);font-size:28px;font-weight:700;margin-top:4px;">${state.books.length}</div></div>
        <div class="card-box" style="margin:0;"><div style="font-size:12px;color:var(--ink-3);">本地藏书</div><div style="font-family:var(--font-serif);font-size:28px;font-weight:700;margin-top:4px;color:var(--sage);">${localCount}</div></div>
        <div class="card-box" style="margin:0;"><div style="font-size:12px;color:var(--ink-3);">漫画收藏</div><div style="font-family:var(--font-serif);font-size:28px;font-weight:700;margin-top:4px;color:var(--accent);">${mangaCount}</div></div>
        <div class="card-box" style="margin:0;"><div style="font-size:12px;color:var(--ink-3);">在线网文</div><div style="font-family:var(--font-serif);font-size:28px;font-weight:700;margin-top:4px;">${onlineCount}</div></div>
      </div>

      <div class="card-box">
        <h3>外观与系统状态</h3>
        <div class="table-row">
          <div style="flex:1;"><div style="font-weight:600;font-size:14px;">书房明暗模式</div><div style="font-size:12px;color:var(--ink-3);">暗色底色会自动融入当前所选主题色的氛围微调</div></div>
          <button class="btn btn-secondary" data-toggle-theme>${state.theme === 'dark' ? ICONS.sun + ' 切换浅色' : ICONS.moon + ' 切换暗色'}</button>
        </div>
        <div class="table-row" style="flex-wrap:wrap;gap:10px;">
          <div style="flex:1;min-width:180px;"><div style="font-weight:600;font-size:14px;">主题色与暗色氛围</div><div style="font-size:12px;color:var(--ink-3);">切换主题色后，明暗底色与按钮高亮会整体联动</div></div>
          <div class="pill-group">
            ${WEB_ACCENTS.map(a => `
              <button class="pill${state.accentId === a.id ? ' active' : ''}" data-web-accent="${a.id}" style="display:inline-flex;align-items:center;gap:6px;">
                <span style="width:10px;height:10px;border-radius:99px;background:${a.light};display:inline-block;"></span>
                ${a.name}
              </button>`).join('')}
          </div>
        </div>
        <div class="table-row">
          <div style="flex:1;"><div style="font-weight:600;font-size:14px;">NAS 本地仓库</div><div style="font-size:12px;color:var(--ink-3);">/vol4/1000/阅读</div></div>
          <span class="tag ${state.warehouseStatus?.ok ? 'sage' : 'danger'}">${state.warehouseStatus?.ok ? '运行正常' : '未连接'}</span>
        </div>
        <div class="table-row">
          <div style="flex:1;"><div style="font-weight:600;font-size:14px;">WebView 无头浏览器引擎 (CDP)</div><div style="font-size:12px;color:var(--ink-3);">用于执行需要 JS 渲染的动态书源</div></div>
          <span class="tag ${state.cdpInfo?.available ? 'sage' : ''}">${state.cdpInfo?.available ? '在线就绪' : '检测中 / 未启用'}</span>
        </div>
      </div>`;
  } else if (sub === 'sources') {
    const q = state.sourceQuery.trim().toLowerCase();
    const list = state.sources.filter(s =>
      !q || (s.bookSourceName || '').toLowerCase().includes(q) || (s.bookSourceGroup || '').toLowerCase().includes(q) || (s.bookSourceUrl || '').toLowerCase().includes(q)
    );
    body = `
      <div class="card-box">
        <div style="display:flex;justify-content:space-between;align-items:center;gap:10px;flex-wrap:wrap;margin-bottom:14px;">
          <input class="input" id="source-search-input" value="${esc(state.sourceQuery)}" placeholder="筛选书源名称 / 分组 / 域名…" style="max-width:300px;padding:8px 12px;">
          <div style="display:flex;gap:8px;">
            <button class="btn btn-sm btn-primary" id="import-source-btn">导入 JSON 书源</button>
          </div>
        </div>
        <div style="max-height:540px;overflow-y:auto;">
          ${list.length === 0 ? '<div style="padding:24px;text-align:center;color:var(--ink-3);">暂无匹配的书源</div>' : list.map((s, idx) => `
            <div class="table-row">
              <div style="flex:1;min-width:0;">
                <div style="font-weight:600;font-size:14px;">${esc(s.bookSourceName)} ${s.bookSourceGroup ? `<span class="tag">${esc(s.bookSourceGroup)}</span>` : ''}</div>
                <div style="font-size:12px;color:var(--ink-3);white-space:nowrap;overflow:hidden;text-overflow:ellipsis;">${esc(s.bookSourceUrl)}</div>
              </div>
              <button class="btn btn-sm btn-secondary" data-debug-src="${esc(s.bookSourceUrl)}">调试</button>
              <button class="btn btn-sm ${s.enabled ? 'btn-sage' : 'btn-secondary'}" data-toggle-src="${esc(s.bookSourceUrl)}" data-enabled="${s.enabled ? '1' : '0'}">${s.enabled ? '已启用' : '已停用'}</button>
              <button class="btn btn-sm btn-danger" data-del-src="${esc(s.bookSourceUrl)}">删除</button>
            </div>`).join('')}
        </div>
      </div>`;
  } else if (sub === 'rules') {
    body = `
      <div class="card-box">
        <div style="display:flex;justify-content:space-between;align-items:center;margin-bottom:14px;">
          <h3 style="margin:0;">正文净化替换规则 (${state.rules.length})</h3>
          <button class="btn btn-sm btn-primary" id="add-rule-btn">新增规则</button>
        </div>
        ${state.rules.length === 0 ? '<div style="padding:24px;text-align:center;color:var(--ink-3);">暂无净化规则</div>' : state.rules.map(r => `
          <div class="table-row">
            <div style="flex:1;min-width:0;">
              <div style="font-weight:600;font-size:14px;">${esc(r.name)} ${r.isRegex ? '<span class="tag">正则</span>' : ''}</div>
              <div style="font-size:12px;color:var(--ink-3);font-family:var(--font-mono);white-space:nowrap;overflow:hidden;text-overflow:ellipsis;">${esc(r.pattern)} → ${esc(r.replacement || '(删除)')}</div>
            </div>
            <button class="btn btn-sm ${r.isEnabled ? 'btn-sage' : 'btn-secondary'}" data-toggle-rule="${esc(r.id)}" data-enabled="${r.isEnabled ? '1' : '0'}">${r.isEnabled ? '启用' : '停用'}</button>
            <button class="btn btn-sm btn-danger" data-del-rule="${esc(r.id)}">删除</button>
          </div>`).join('')}
      </div>`;
  } else if (sub === 'archives') {
    body = `
      <div class="card-box">
        <div style="display:flex;justify-content:space-between;align-items:center;margin-bottom:14px;">
          <h3 style="margin:0;">网文 / 漫画归档任务记录</h3>
          <button class="btn btn-sm btn-secondary" id="refresh-archives-btn">刷新</button>
        </div>
        ${state.archiveTasks.length === 0
          ? '<div style="padding:24px;text-align:center;color:var(--ink-3);">暂无归档任务。在书架右键任意网文或阅读到最后一章即可一键归档为本地 EPUB / CBZ 存入 NAS。</div>'
          : state.archiveTasks.map(t => `
            <div class="table-row">
              <div style="flex:1;min-width:0;">
                <div style="font-weight:600;font-size:14px;">${esc(t.bookName)} <span class="tag">${esc((t.format || '').toUpperCase())}</span></div>
                <div style="font-size:12px;color:var(--ink-3);">${esc(t.message)}</div>
              </div>
              <span class="tag ${t.status === 'done' ? 'sage' : t.status === 'error' ? 'danger' : 'accent'}">${esc(t.status)}</span>
              ${t.savedPath ? `<button class="btn btn-sm btn-primary" data-nas-open="${esc(t.savedPath)}">打开</button>` : ''}
            </div>`).join('')}
      </div>`;
  }

  return `
    <div class="settings-tabs">
      <button class="pill${sub === 'overview' ? ' active' : ''}" data-settings-sub="overview">书房概览与外观</button>
      <button class="pill${sub === 'archives' ? ' active' : ''}" data-settings-sub="archives">归档任务中心</button>
      <button class="pill${sub === 'sources' ? ' active' : ''}" data-settings-sub="sources">书源管理与调试 (${state.sources.length})</button>
      <button class="pill${sub === 'rules' ? ' active' : ''}" data-settings-sub="rules">净化替换规则 (${state.rules.length})</button>
    </div>
    ${body}`;
}

function renderShell() {
  const titles = {
    shelf: ['我的书架', `共 ${state.books.length} 本藏书`],
    warehouse: ['NAS 书库', '/vol4/1000/阅读 · 电子书与漫画'],
    settings: ['设置与书源工具', '外观 · 归档 · 书源 · 净化'],
  };
  const [title, meta] = titles[state.tab] || titles.shelf;
  const content = state.tab === 'shelf' ? renderShelfView()
    : state.tab === 'warehouse' ? renderWarehouseView()
    : renderSettingsView();

  return `
    <div class="studio-shell">
      <aside class="sidebar">
        <div class="brand">
          <div class="brand-mark"><img src="/studio/logo.png?v=4" alt="轻阅读" class="brand-logo-img"></div>
          <div>
            <div class="brand-name">轻阅读</div>
            <div class="brand-tag">私人书房 · NAS 书库</div>
          </div>
        </div>

        <div class="nav-section-label">藏书与阅读</div>
        <button class="nav-item${state.tab === 'shelf' ? ' active' : ''}" data-go-tab="shelf">
          ${ICONS.book} <span>我的书架</span>
          <span class="nav-badge">${state.books.length}</span>
        </button>
        <button class="nav-item${state.tab === 'warehouse' ? ' active' : ''}" data-go-tab="warehouse">
          ${ICONS.folder} <span>NAS 书库</span>
        </button>

        <div class="nav-section-label">管理</div>
        <button class="nav-item${state.tab === 'settings' ? ' active' : ''}" data-go-tab="settings">
          ${ICONS.sliders} <span>设置与书源</span>
        </button>

        <div class="sidebar-footer">
          <div class="user-pill">
            <div class="avatar">${esc((state.username || 'U').slice(0, 1).toUpperCase())}</div>
            <div class="user-meta">
              <div class="user-name">${esc(state.username || '书房主人')}</div>
              <div class="user-sub">NAS 私有库</div>
            </div>
            <button class="btn btn-icon btn-ghost" data-toggle-theme title="切换深浅主题">
              ${state.theme === 'dark' ? ICONS.sun : ICONS.moon}
            </button>
          </div>
          <button class="btn btn-sm btn-ghost" id="logout-btn" style="justify-content:flex-start;color:var(--ink-3);">退出登录</button>
        </div>
      </aside>

      <div class="main-area">
        <header class="topbar">
          <div class="topbar-left">
            <h1 class="page-title">${esc(title)}</h1>
            <span class="page-meta">${esc(meta)}</span>
          </div>
          <div class="topbar-right">
            <button class="search-trigger" data-open-search title="搜索书架、NAS仓库或在线书源 (Ctrl+K)">
              ${ICONS.search}
              <span class="search-label">搜索书架、仓库或找书…</span>
              <span class="kbd">⌘K</span>
            </button>
            <button class="btn btn-sm btn-secondary" id="quick-upload-btn" title="快速上传电子书或漫画到 NAS 仓库">
              ${ICONS.upload} <span class="search-label">入库</span>
            </button>
            <input type="file" id="quick-upload-input" multiple accept=".epub,.txt,.cbz,.zip" style="display:none;">
          </div>
        </header>

        <main class="content">${content}</main>
      </div>
    </div>

    <nav class="mobile-nav">
      <button class="mobile-nav-btn${state.tab === 'shelf' ? ' active' : ''}" data-go-tab="shelf">${ICONS.book}<span>书架</span></button>
      <button class="mobile-nav-btn${state.tab === 'warehouse' ? ' active' : ''}" data-go-tab="warehouse">${ICONS.folder}<span>书库</span></button>
      <button class="mobile-nav-btn${state.tab === 'settings' ? ' active' : ''}" data-go-tab="settings">${ICONS.sliders}<span>设置</span></button>
    </nav>
  `;
}

// ===== Main Render & Event Binding =====
function render() {
  const app = document.getElementById('app');
  if (!state.loggedIn) {
    app.innerHTML = renderLogin();
    bindLoginEvents();
    return;
  }
  app.innerHTML = renderShell();
  bindShellEvents();
}

function bindLoginEvents() {
  const form = document.getElementById('login-form');
  form?.addEventListener('submit', async e => {
    e.preventDefault();
    const u = document.getElementById('login-user').value.trim();
    const p = document.getElementById('login-pass').value;
    const btn = document.getElementById('login-submit');
    btn.disabled = true;
    btn.textContent = '正在进入书房…';
    try {
      await api.login(u, p);
      state.loggedIn = true;
      state.username = u;
      render();
      bootstrapLoggedIn();
    } catch (err) {
      toast(err.message || '登录失败');
      btn.disabled = false;
      btn.textContent = '进入书房';
    }
  });
  document.querySelectorAll('[data-toggle-theme]').forEach(b => b.addEventListener('click', () => {
    state.theme = state.theme === 'dark' ? 'light' : 'dark';
    applyTheme();
    render();
  }));
}

async function handleFileUploads(files, targetDir) {
  if (!files || files.length === 0) return;
  let okCount = 0;
  for (const f of Array.from(files)) {
    try {
      toast(`正在上传 ${f.name} 到 NAS…`);
      await api.libraryUpload(targetDir, f, 1);
      okCount++;
    } catch (e) {
      toast(`上传 ${f.name} 失败：${e.message}`);
    }
  }
  if (okCount > 0) {
    toast(`成功上传 ${okCount} 个文件到 /vol4/1000/阅读${targetDir ? '/' + targetDir : ''}`);
    await Promise.all([refreshShelf(), refreshWarehouse(state.warehousePath), refreshWarehouseRecursive()]);
  }
}

function bindShellEvents() {
  document.querySelectorAll('[data-go-tab]').forEach(el => {
    el.addEventListener('click', () => {
      state.tab = el.dataset.goTab;
      render();
      if (state.tab === 'warehouse') refreshWarehouse(state.warehousePath);
      if (state.tab === 'manga') refreshWarehouseRecursive();
      if (state.tab === 'settings') loadSettingsData();
    });
  });

  document.querySelectorAll('[data-toggle-theme]').forEach(b => b.addEventListener('click', () => {
    state.theme = state.theme === 'dark' ? 'light' : 'dark';
    applyTheme();
    render();
  }));

  document.querySelectorAll('[data-open-search]').forEach(b => b.addEventListener('click', openSearchModal));

  document.getElementById('logout-btn')?.addEventListener('click', () => {
    api.setToken('');
    state.loggedIn = false;
    state.books = [];
    render();
  });

  const qUpBtn = document.getElementById('quick-upload-btn');
  const qUpInp = document.getElementById('quick-upload-input');
  qUpBtn?.addEventListener('click', () => qUpInp?.click());
  qUpInp?.addEventListener('change', e => { handleFileUploads(e.target.files, state.warehousePath || ''); e.target.value = ''; });

  // Shelf interactions
  document.querySelectorAll('[data-shelf-filter]').forEach(b => b.addEventListener('click', () => {
    state.shelfFilter = b.dataset.shelfFilter;
    render();
  }));
  document.getElementById('shelf-sort')?.addEventListener('change', e => {
    state.shelfSort = e.target.value;
    render();
  });
  document.querySelectorAll('[data-toggle-shelf-view]').forEach(b => b.addEventListener('click', () => {
    state.shelfView = state.shelfView === 'grid' ? 'list' : 'grid';
    render();
  }));

  document.querySelectorAll('[data-open-book]').forEach(el => {
    el.addEventListener('click', e => {
      if (e.target.closest('[data-book-menu], button:not([data-open-book])')) return;
      const b = state.books.find(x => x.bookUrl === el.dataset.openBook);
      if (b) openBookInReader(b);
    });
  });
  document.querySelectorAll('[data-detail-book]').forEach(el => {
    el.addEventListener('click', e => {
      e.stopPropagation();
      const b = state.books.find(x => x.bookUrl === el.dataset.detailBook);
      if (b) openBookDetailModal(b);
    });
  });
  document.querySelectorAll('[data-archive-book]').forEach(el => {
    el.addEventListener('click', e => {
      e.stopPropagation();
      const b = state.books.find(x => x.bookUrl === el.dataset.archiveBook);
      if (b) openArchiveModal(b);
    });
  });
  document.querySelectorAll('[data-ctx-book]').forEach(el => {
    el.addEventListener('contextmenu', e => {
      const b = state.books.find(x => x.bookUrl === el.dataset.ctxBook);
      if (b) openBookContextMenu(e, b);
    });
  });
  document.querySelectorAll('[data-book-menu]').forEach(el => {
    el.addEventListener('click', e => {
      e.stopPropagation();
      const b = state.books.find(x => x.bookUrl === el.dataset.bookMenu);
      if (b) openBookContextMenu(e, b);
    });
  });

  // NAS Warehouse interactions
  document.querySelectorAll('[data-nas-dir]').forEach(el => {
    el.addEventListener('click', () => refreshWarehouse(el.dataset.nasDir));
  });
  document.querySelectorAll('[data-nas-enter]').forEach(el => {
    el.addEventListener('click', e => { e.stopPropagation(); refreshWarehouse(el.dataset.nasEnter); });
  });
  document.querySelectorAll('[data-stop-prop]').forEach(el => {
    el.addEventListener('click', e => e.stopPropagation());
  });
  document.querySelectorAll('[data-nas-open]').forEach(el => {
    el.addEventListener('click', e => {
      if (e.target.closest('button:not([data-nas-open]), a')) return;
      openWarehouseItem(el.dataset.nasOpen, 1);
    });
  });
  document.querySelectorAll('[data-nas-del]').forEach(el => {
    el.addEventListener('click', async e => {
      e.stopPropagation();
      const p = el.dataset.nasDel;
      if (!confirm(`确定要从 NAS 仓库永久删除 "${p}" 吗？此操作不可恢复。`)) return;
      try {
        await api.libraryDelete(p);
        toast('已从 NAS 仓库删除');
        await Promise.all([refreshWarehouse(state.warehousePath), refreshShelf(), refreshWarehouseRecursive()]);
      } catch (err) { toast(err.message); }
    });
  });
  document.querySelectorAll('[data-web-accent]').forEach(b => b.addEventListener('click', () => {
    state.accentId = b.dataset.webAccent;
    applyTheme();
    render();
  }));
  document.querySelectorAll('[data-nas-kind]').forEach(b => b.addEventListener('click', () => {
    state.warehouseKind = b.dataset.nasKind;
    if (state.warehouseKind !== 'all' && !state.warehouseRecursive) {
      state.warehouseRecursive = true;
      refreshWarehouse(state.warehousePath);
    } else {
      render();
    }
  }));
  document.getElementById('nas-toggle-recursive')?.addEventListener('click', () => {
    state.warehouseRecursive = !state.warehouseRecursive;
    refreshWarehouse(state.warehousePath);
  });
  document.getElementById('nas-refresh-btn')?.addEventListener('click', () => {
    refreshWarehouse(state.warehousePath);
    refreshWarehouseRecursive();
  });
  document.getElementById('nas-mkdir-btn')?.addEventListener('click', async () => {
    const name = prompt('请输入新文件夹名称：');
    if (!name || !name.trim()) return;
    const p = state.warehousePath ? `${state.warehousePath}/${name.trim()}` : name.trim();
    try {
      await api.libraryMkdir(p);
      toast('文件夹已创建');
      refreshWarehouse(state.warehousePath);
    } catch (e) { toast(e.message); }
  });
  const nasUpBtn = document.getElementById('nas-upload-btn');
  const nasUpInp = document.getElementById('nas-file-input');
  nasUpBtn?.addEventListener('click', () => nasUpInp?.click());
  nasUpInp?.addEventListener('change', e => { handleFileUploads(e.target.files, state.warehousePath); e.target.value = ''; });

  const dz = document.getElementById('nas-dropzone');
  if (dz) {
    dz.addEventListener('dragover', e => { e.preventDefault(); dz.classList.add('dragover'); });
    dz.addEventListener('dragleave', () => dz.classList.remove('dragover'));
    dz.addEventListener('drop', e => {
      e.preventDefault();
      dz.classList.remove('dragover');
      handleFileUploads(e.dataTransfer.files, state.warehousePath);
    });
  }

  // Settings Workbench interactions
  document.querySelectorAll('[data-settings-sub]').forEach(b => b.addEventListener('click', () => {
    state.settingsSub = b.dataset.settingsSub;
    render();
  }));
  const srcSearch = document.getElementById('source-search-input');
  if (srcSearch) {
    srcSearch.addEventListener('input', e => {
      state.sourceQuery = e.target.value;
      const pos = e.target.selectionStart;
      render();
      const inp = document.getElementById('source-search-input');
      if (inp) { inp.focus(); inp.setSelectionRange(pos, pos); }
    });
  }
  document.querySelectorAll('[data-debug-src]').forEach(b => b.addEventListener('click', () => {
    const s = state.sources.find(x => x.bookSourceUrl === b.dataset.debugSrc);
    if (s) openSourceDebugModal(s);
  }));
  document.querySelectorAll('[data-toggle-src]').forEach(b => b.addEventListener('click', async () => {
    const url = b.dataset.toggleSrc;
    const next = b.dataset.enabled !== '1';
    try {
      await api.toggleBookSource(url, next);
      toast(next ? '已启用书源' : '已停用书源');
      loadSettingsData();
    } catch (e) { toast(e.message); }
  }));
  document.querySelectorAll('[data-del-src]').forEach(b => b.addEventListener('click', async () => {
    const url = b.dataset.delSrc;
    if (!confirm('确定删除该书源吗？')) return;
    try {
      await api.deleteBookSources([url]);
      toast('书源已删除');
      loadSettingsData();
    } catch (e) { toast(e.message); }
  }));
  document.getElementById('import-source-btn')?.addEventListener('click', () => {
    showModal(`
      <div class="modal-panel" style="max-width:580px;">
        <div class="modal-header"><h3 class="modal-title">导入书源 JSON</h3><button class="btn btn-sm btn-ghost" data-close-modal>✕</button></div>
        <div class="modal-body">
          <textarea class="input" id="src-json-input" rows="10" placeholder="粘贴 Legado 书源 JSON（单个对象或数组）…"></textarea>
        </div>
        <div class="modal-footer">
          <button class="btn btn-secondary" data-close-modal>取消</button>
          <button class="btn btn-primary" id="do-import-src">导入</button>
        </div>
      </div>
    `, (modal) => {
      modal.querySelector('#do-import-src').addEventListener('click', async () => {
        const raw = modal.querySelector('#src-json-input').value.trim();
        if (!raw) return;
        try {
          await api.saveBookSources(raw);
          toast('书源导入成功');
          closeModal();
          loadSettingsData();
        } catch (e) { toast(e.message); }
      });
    });
  });

  document.getElementById('add-rule-btn')?.addEventListener('click', () => {
    showModal(`
      <div class="modal-panel" style="max-width:480px;">
        <div class="modal-header"><h3 class="modal-title">新增净化替换规则</h3><button class="btn btn-sm btn-ghost" data-close-modal>✕</button></div>
        <div class="modal-body">
          <div class="field"><label>规则名称</label><input class="input" id="r-name" placeholder="例如：去除广告水印"></div>
          <div class="field"><label>匹配内容 / 正则</label><input class="input" id="r-pat" placeholder="例如：本章未完.*"></div>
          <div class="field"><label>替换为（留空即删除）</label><input class="input" id="r-rep" placeholder=""></div>
          <div class="field"><label style="display:flex;align-items:center;gap:8px;"><input type="checkbox" id="r-regex" checked> 使用正则表达式</label></div>
        </div>
        <div class="modal-footer">
          <button class="btn btn-secondary" data-close-modal>取消</button>
          <button class="btn btn-primary" id="do-add-rule">保存规则</button>
        </div>
      </div>
    `, (modal) => {
      modal.querySelector('#do-add-rule').addEventListener('click', async () => {
        const name = modal.querySelector('#r-name').value.trim();
        const pattern = modal.querySelector('#r-pat').value;
        const replacement = modal.querySelector('#r-rep').value;
        const isRegex = modal.querySelector('#r-regex').checked;
        if (!name || !pattern) { toast('请填写名称与匹配规则'); return; }
        try {
          await api.addReplaceRule({ name, pattern, replacement, isRegex, scopeContent: true, scopeTitle: false, isEnabled: true });
          toast('规则已保存');
          closeModal();
          loadSettingsData();
        } catch (e) { toast(e.message); }
      });
    });
  });
  document.querySelectorAll('[data-toggle-rule]').forEach(b => b.addEventListener('click', async () => {
    const id = b.dataset.toggleRule;
    const next = b.dataset.enabled !== '1';
    try { await api.toggleReplaceRule(id, next); loadSettingsData(); } catch (e) { toast(e.message); }
  }));
  document.querySelectorAll('[data-del-rule]').forEach(b => b.addEventListener('click', async () => {
    if (!confirm('确定删除该规则吗？')) return;
    try { await api.deleteReplaceRule(b.dataset.delRule); toast('规则已删除'); loadSettingsData(); } catch (e) { toast(e.message); }
  }));
  document.getElementById('refresh-archives-btn')?.addEventListener('click', loadSettingsData);
}

// Global Shortcuts & Events
document.addEventListener('click', closeContextMenus);
window.addEventListener('keydown', e => {
  if ((e.ctrlKey || e.metaKey) && e.key.toLowerCase() === 'k') {
    e.preventDefault();
    if (state.loggedIn && !state.reader) openSearchModal();
  }
});
window.addEventListener('qread:logout', () => {
  state.loggedIn = false;
  state.reader?.destroy();
  state.reader = null;
  render();
});

// Boot
applyTheme();
render();
if (state.loggedIn) bootstrapLoggedIn();
