import { api } from './api.js';
import { fontService } from './fonts.js';

const PREFS_KEY = 'qread_studio_reader_prefs_v2';
const CLOUD_PREFS_ITEM = 'qingread_studio_reader_prefs_v2';
const IMG_TAG_RE = /<img\b[^>]*\bsrc\s*=\s*["']([^"']+)["'][^>]*>/i;

// 1:1 matching kReaderThemes from Flutter client (models.dart)
export const READER_THEMES = [
  { name: '羊皮纸', bg: '#F5EFE0', text: '#2D261E', sub: '#7B6E5D', dark: false },
  { name: '素雅白', bg: '#FAFAFA', text: '#1F1F1F', sub: '#6E6E6E', dark: false },
  { name: '护眼绿', bg: '#DCECD5', text: '#1E2D1E', sub: '#566E56', dark: false },
  { name: '松雾青', bg: '#DCEAE7', text: '#1C2D2A', sub: '#54706B', dark: false },
  { name: '静谧灰', bg: '#E7E8EC', text: '#23252A', sub: '#646873', dark: false },
  { name: '暖杏黄', bg: '#F6E7CE', text: '#3A2918', sub: '#836A4E', dark: false },
  { name: '樱花粉', bg: '#F8EBF0', text: '#332028', sub: '#7E616D', dark: false },
  { name: '墨蓝夜', bg: '#161B22', text: '#C9D1D9', sub: '#7D8590', dark: true },
  { name: '深邃黑', bg: '#0E0F11', text: '#BFC4CC', sub: '#6F7682', dark: true },
];

export const BUILTIN_FONTS = [
  { id: '', label: '系统默认', stack: 'var(--font-sans)' },
  { id: 'serif', label: '宋体衬线', stack: '"Noto Serif SC", "Source Han Serif SC", "Songti SC", "STSong", "SimSun", Georgia, serif' },
  { id: 'kai', label: '楷体书卷', stack: '"Kaiti SC", "STKaiti", "KaiTi", "FangSong", serif' },
  { id: 'sans-serif', label: '清晰黑体', stack: '"PingFang SC", "Hiragino Sans GB", "Microsoft YaHei UI", -apple-system, sans-serif' },
  { id: 'monospace', label: '仿宋等宽', stack: '"FangSong", "STFangsong", "NSimSun", monospace' },
  { id: 'circle', label: '阿里方圆', stack: '"AlimamaFangYuan", var(--font-sans)' },
  { id: 'boldface', label: '阿里数黑', stack: '"AlimamaShuHei", var(--font-sans)' },
];

export const HF_OPTIONS = [
  { id: 'none', label: '不显示' },
  { id: 'bookTitle', label: '书名' },
  { id: 'chapterTitle', label: '章节名' },
  { id: 'chapterProgress', label: '章节数' },
  { id: 'bookPercent', label: '阅读进度%' },
  { id: 'pageNumber', label: '当前页码' },
  { id: 'time', label: '当前时间' },
  { id: 'chapterAndPercent', label: '章节+进度' },
];

export const DEFAULT_PREFS = {
  themeIndex: 0,
  useCustomColors: false,
  customBgColor: '#F5EFE0',
  customTextColor: '#2D261E',
  fontFamily: 'serif',
  fontSize: 19,
  fontWeightIndex: 1, // 0:300, 1:400, 2:500, 3:600
  lineHeight: 1.85,
  letterSpacing: 0.3,
  paragraphSpacing: 14,
  paragraphIndent: 2, // 0, 2, 4
  justifyText: true,
  contentWidth: 780,
  paddingLeft: 32,
  paddingRight: 32,
  paddingTop: 24,
  paddingBottom: 28,
  readMode: 'scroll', // scroll | paged | spread (2-col paged)
  scrollTwoCol: false,
  showHeader: true,
  showFooter: true,
  headerLeft: 'chapterTitle',
  headerCenter: 'none',
  headerRight: 'bookTitle',
  footerLeft: 'chapterAndPercent',
  footerCenter: 'time',
  footerRight: 'pageNumber',
  hfFontSize: 12,
  useReplaceRule: true,
  // Manga settings
  mangaLayout: 'strip', // strip | single | double
  mangaRtl: true,
  mangaCoverOffset: true,
  mangaStripWidth: 880,
};

function loadPrefs() {
  try {
    return Object.assign({}, DEFAULT_PREFS, JSON.parse(localStorage.getItem(PREFS_KEY) || '{}'));
  } catch {
    return { ...DEFAULT_PREFS };
  }
}

function savePrefs(p) {
  localStorage.setItem(PREFS_KEY, JSON.stringify(p));
}

function escapeHtml(s) {
  return String(s || '')
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;');
}

function isDarkHex(hex) {
  const c = String(hex || '').replace('#', '');
  if (c.length !== 6) return false;
  const r = parseInt(c.slice(0, 2), 16);
  const g = parseInt(c.slice(2, 4), 16);
  const b = parseInt(c.slice(4, 6), 16);
  return (0.299 * r + 0.587 * g + 0.114 * b) < 110;
}

function hexToRgba(hex, alpha) {
  const c = String(hex || '').replace('#', '');
  if (c.length !== 6) return `rgba(250,247,242,${alpha})`;
  const r = parseInt(c.slice(0, 2), 16);
  const g = parseInt(c.slice(2, 4), 16);
  const b = parseInt(c.slice(4, 6), 16);
  return `rgba(${r},${g},${b},${alpha})`;
}

export class StudioReader {
  constructor({ mountEl, book, onClose, onArchive, onProgressSaved, toast }) {
    this.mountEl = mountEl;
    this.book = book;
    this.onClose = onClose;
    this.onArchive = onArchive;
    this.onProgressSaved = onProgressSaved;
    this.toast = toast;
    this.prefs = loadPrefs();

    this.chapters = [];
    this.chapterIndex = Math.max(0, Number(book.durChapterIndex || 0));
    this.rawText = '';
    this.blocks = [];
    this.images = [];
    this.isManga = this.detectInitialManga(book);
    this.mangaPage = 0;
    this.mangaZoom = 1;

    // Paged novel state
    this.novelPage = 0;
    this.novelPageCount = 1;
    this.pendingLastPage = false;

    this.hudVisible = true;
    this.tocOpen = false;
    this.tocReverse = false;
    this.tocQuery = '';
    this.settingsOpen = false;
    this.settingsTab = 'typography'; // theme | typography | layout
    this.fontSyncBusy = false;
    this.fontSyncMsg = '';
    this.loading = true;
    this.error = '';

    this._onKeyDown = this._onKeyDown.bind(this);
    this._onResize = this._onResize.bind(this);
    this._clockTimer = null;
    this._wheelLock = 0;
  }

  detectInitialManga(book) {
    if (Number(book.type) === 2) return true;
    const u = (book.bookUrl || '').toLowerCase();
    const o = (book.originName || '').toLowerCase();
    return u.endsWith('.cbz') || u.endsWith('.zip') || o.includes('cbz') || o.includes('漫画');
  }

  async open() {
    window.addEventListener('keydown', this._onKeyDown);
    window.addEventListener('resize', this._onResize);
    this._clockTimer = setInterval(() => this.updateClockNodes(), 30000);
    this.render();

    // Load cloud custom fonts manifest & active font in background (syncs seamlessly with Flutter client!)
    this.initFontsAndCloudPrefs();

    try {
      const list = await api.getChapterList(
        this.book.origin || 'loc_book',
        this.book.bookUrl,
        this.book.name || '',
        this.prefs.useReplaceRule ? 1 : 0,
        0
      );
      this.chapters = Array.isArray(list) ? list : [];
      if (this.chapters.length === 0) {
        this.loading = false;
        this.error = '该书籍目录为空';
        this.render();
        return;
      }
      if (this.chapterIndex >= this.chapters.length) {
        this.chapterIndex = this.chapters.length - 1;
      }
      await this.loadChapter(this.chapterIndex);
    } catch (e) {
      this.loading = false;
      this.error = e.message || '加载目录失败';
      this.render();
    }
  }

  async initFontsAndCloudPrefs() {
    try {
      await fontService.fetchManifest();
      if (this.prefs.fontFamily && this.prefs.fontFamily.startsWith('custom_font_')) {
        await fontService.ensureFontLoaded(this.prefs.fontFamily);
        this.render();
      } else if (this.settingsOpen) {
        this.render();
      }
    } catch {}
  }

  destroy() {
    window.removeEventListener('keydown', this._onKeyDown);
    window.removeEventListener('resize', this._onResize);
    if (this._clockTimer) clearInterval(this._clockTimer);
    this.mountEl.innerHTML = '';
  }

  _onResize() {
    if (!this.isManga && this.prefs.readMode !== 'scroll') {
      requestAnimationFrame(() => this.recalcNovelPagination());
    }
  }

  updateClockNodes() {
    const now = this.formatTime();
    this.mountEl.querySelectorAll('[data-clock-node]').forEach(el => { el.textContent = now; });
  }

  formatTime() {
    const d = new Date();
    return `${String(d.getHours()).padStart(2, '0')}:${String(d.getMinutes()).padStart(2, '0')}`;
  }

  async loadChapter(idx, forceRefresh = false, startAtEnd = false) {
    if (idx < 0 || idx >= this.chapters.length) return;
    this.chapterIndex = idx;
    this.mangaPage = 0;
    this.mangaZoom = 1;
    this.novelPage = 0;
    this.novelPageCount = 1;
    this.pendingLastPage = startAtEnd;
    this.loading = true;
    this.error = '';
    this.render();

    const ch = this.chapters[idx];
    try {
      const res = await api.getBookContent(
        this.book.origin || 'loc_book',
        this.book.bookUrl,
        idx,
        this.book.name || '',
        this.prefs.useReplaceRule ? 1 : 0,
        forceRefresh ? 1 : 0
      );
      this.rawText = typeof res === 'string' ? res : (res?.text || '');
      this.parseBlocks(this.rawText);

      if (!this.isManga && this.images.length >= 4 && this.blocks.filter(b => b.type === 'text').length <= 2) {
        this.isManga = true;
      }

      this.loading = false;
      this.render();

      if (this.isManga) {
        this.preloadMangaPages(0);
      } else if (this.prefs.readMode !== 'scroll') {
        requestAnimationFrame(() => this.recalcNovelPagination());
      } else {
        const scroller = this.mountEl.querySelector('.reader-scroll');
        if (scroller) scroller.scrollTop = 0;
      }

      api.saveBookProgress(this.book.bookUrl, idx, ch?.title || '', 0).catch(() => {});
      if (this.onProgressSaved) {
        this.onProgressSaved(this.book.bookUrl, idx, ch?.title || '', this.chapters.length);
      }
    } catch (e) {
      this.loading = false;
      this.error = e.message || '加载正文失败';
      this.render();
    }
  }

  parseBlocks(text) {
    const blocks = [];
    const images = [];
    const lines = String(text || '').split(/\r?\n/);
    for (const raw of lines) {
      const line = raw.trim();
      if (!line) continue;
      if (IMG_TAG_RE.test(line)) {
        const parts = line.split(/(<img\b[^>]*>)/gi);
        for (const part of parts) {
          const t = part.trim();
          if (!t) continue;
          const m = t.match(IMG_TAG_RE);
          if (m && m[1]) {
            const resolved = api.resolveImageUrl(m[1], this.book.origin || '');
            blocks.push({ type: 'img', src: resolved });
            images.push(resolved);
          } else {
            blocks.push({ type: 'text', text: t });
          }
        }
      } else {
        blocks.push({ type: 'text', text: line });
      }
    }
    this.blocks = blocks;
    this.images = images;
  }

  // ===== Paged Novel Engine (CSS Multi-Column Horizontal Paging) =====
  recalcNovelPagination() {
    const viewport = this.mountEl.querySelector('.paged-viewport');
    const track = this.mountEl.querySelector('.paged-track');
    if (!viewport || !track) return;

    const vw = viewport.clientWidth;
    const vh = viewport.clientHeight;
    if (vw <= 0 || vh <= 0) return;

    const isSpread = this.prefs.readMode === 'spread' && vw >= 860;
    const gap = isSpread ? 56 : 48;
    const colWidth = isSpread ? Math.floor((vw - gap) / 2) : vw;

    track.style.height = `${vh}px`;
    track.style.columnWidth = `${colWidth}px`;
    track.style.columnGap = `${gap}px`;
    track.style.columnFill = 'auto';

    // Measure total pages based on scrollWidth
    const pageStride = isSpread ? (colWidth * 2 + gap * 2) : (colWidth + gap);
    const totalScroll = track.scrollWidth;
    const pages = Math.max(1, Math.ceil((totalScroll + gap - 4) / pageStride));
    this.novelPageCount = pages;
    if (this.pendingLastPage) {
      this.novelPage = pages - 1;
      this.pendingLastPage = false;
    } else if (this.novelPage >= pages) {
      this.novelPage = pages - 1;
    }
    this.applyNovelPageOffset(pageStride);
  }

  applyNovelPageOffset(strideOverride = null) {
    const viewport = this.mountEl.querySelector('.paged-viewport');
    const track = this.mountEl.querySelector('.paged-track');
    if (!viewport || !track) return;
    const vw = viewport.clientWidth;
    const isSpread = this.prefs.readMode === 'spread' && vw >= 860;
    const gap = isSpread ? 56 : 48;
    const colWidth = isSpread ? Math.floor((vw - gap) / 2) : vw;
    const stride = strideOverride || (isSpread ? (colWidth * 2 + gap * 2) : (colWidth + gap));

    track.style.transform = `translate3d(-${this.novelPage * stride}px, 0, 0)`;

    // Update page indicator nodes without full re-render
    const pageLabel = `${this.novelPage + 1} / ${this.novelPageCount}`;
    this.mountEl.querySelectorAll('[data-page-node]').forEach(el => { el.textContent = pageLabel; });
    const slider = this.mountEl.querySelector('[data-action="novel-page-slider"]');
    if (slider) {
      slider.max = String(Math.max(0, this.novelPageCount - 1));
      slider.value = String(this.novelPage);
    }
  }

  novelNextPage() {
    if (this.novelPage + 1 < this.novelPageCount) {
      this.novelPage++;
      this.applyNovelPageOffset();
    } else if (this.chapterIndex + 1 < this.chapters.length) {
      this.loadChapter(this.chapterIndex + 1, false, false);
    } else {
      this.toast('已经是最后一页了');
    }
  }

  novelPrevPage() {
    if (this.novelPage > 0) {
      this.novelPage--;
      this.applyNovelPageOffset();
    } else if (this.chapterIndex > 0) {
      this.loadChapter(this.chapterIndex - 1, false, true);
    } else {
      this.toast('已经是第一页了');
    }
  }

  // ===== Manga Paging =====
  preloadMangaPages(startIdx) {
    const end = Math.min(this.images.length, startIdx + 6);
    for (let i = startIdx; i < end; i++) {
      const img = new Image();
      img.src = this.images[i];
    }
  }

  getMangaStep() {
    if (this.prefs.mangaLayout !== 'double') return 1;
    if (this.prefs.mangaCoverOffset && this.mangaPage === 0) return 1;
    return 2;
  }

  getMangaCurrentSlice() {
    if (this.images.length === 0) return [];
    if (this.prefs.mangaLayout !== 'double') return [this.images[this.mangaPage]].filter(Boolean);
    if (this.prefs.mangaCoverOffset && this.mangaPage === 0) return [this.images[0]];
    return [this.images[this.mangaPage], this.images[this.mangaPage + 1]].filter(Boolean);
  }

  mangaNextPage() {
    const step = this.getMangaStep();
    if (this.mangaPage + step < this.images.length) {
      this.mangaPage += step;
      this.preloadMangaPages(this.mangaPage);
      this.render();
    } else if (this.chapterIndex + 1 < this.chapters.length) {
      this.loadChapter(this.chapterIndex + 1);
    } else {
      this.toast('已经是最后一页了');
    }
  }

  mangaPrevPage() {
    if (this.mangaPage > 0) {
      if (this.prefs.mangaLayout === 'double') {
        this.mangaPage = (this.prefs.mangaCoverOffset && this.mangaPage === 1) ? 0 : Math.max(0, this.mangaPage - 2);
      } else {
        this.mangaPage = Math.max(0, this.mangaPage - 1);
      }
      this.render();
    } else if (this.chapterIndex > 0) {
      this.loadChapter(this.chapterIndex - 1);
    } else {
      this.toast('已经是第一页了');
    }
  }

  _onKeyDown(e) {
    if (e.target && ['INPUT', 'TEXTAREA', 'SELECT'].includes(e.target.tagName)) return;
    if (e.key === 'Escape') {
      if (this.tocOpen || this.settingsOpen) {
        this.tocOpen = false;
        this.settingsOpen = false;
        this.render();
      } else {
        this.onClose();
      }
      return;
    }
    if (e.key === 't' || e.key === 'T') {
      this.tocOpen = !this.tocOpen;
      this.settingsOpen = false;
      this.render();
      return;
    }
    if (this.isManga && this.prefs.mangaLayout !== 'strip') {
      if (e.key === 'ArrowRight') this.prefs.mangaRtl ? this.mangaPrevPage() : this.mangaNextPage();
      else if (e.key === 'ArrowLeft') this.prefs.mangaRtl ? this.mangaNextPage() : this.mangaPrevPage();
      else if (e.key === ' ') { e.preventDefault(); this.mangaNextPage(); }
    } else if (!this.isManga && this.prefs.readMode !== 'scroll') {
      if (e.key === 'ArrowRight' || e.key === ' ' || e.key === 'PageDown') {
        e.preventDefault();
        this.novelNextPage();
      } else if (e.key === 'ArrowLeft' || e.key === 'PageUp') {
        e.preventDefault();
        this.novelPrevPage();
      }
    } else {
      if (e.key === 'ArrowLeft') this.loadChapter(this.chapterIndex - 1);
      else if (e.key === 'ArrowRight') this.loadChapter(this.chapterIndex + 1);
    }
  }

  // ===== Resolved Theme & Font Styles =====
  resolveColors() {
    if (this.isManga) {
      return { bg: '#0E0E0F', text: '#EAE6DF', sub: '#9A958E', bar: 'rgba(16,16,18,0.92)', dark: true };
    }
    if (this.prefs.useCustomColors) {
      const bg = this.prefs.customBgColor || '#F5EFE0';
      const text = this.prefs.customTextColor || '#2D261E';
      const dark = isDarkHex(bg);
      return { bg, text, sub: hexToRgba(text, 0.58), bar: hexToRgba(bg, 0.93), dark };
    }
    const idx = Math.max(0, Math.min(READER_THEMES.length - 1, Number(this.prefs.themeIndex || 0)));
    const t = READER_THEMES[idx];
    return { bg: t.bg, text: t.text, sub: t.sub, bar: hexToRgba(t.bg, 0.93), dark: t.dark };
  }

  resolveFontStack() {
    const f = this.prefs.fontFamily || '';
    if (f.startsWith('custom_font_')) {
      return `"${f}", "Noto Serif SC", "PingFang SC", "Microsoft YaHei UI", serif`;
    }
    const found = BUILTIN_FONTS.find(b => b.id === f);
    return found ? found.stack : BUILTIN_FONTS[0].stack;
  }

  resolveFontWeight() {
    return [300, 400, 500, 600][this.prefs.fontWeightIndex] || 400;
  }

  resolveFauxBoldShadow(textColor) {
    if (!String(this.prefs.fontFamily || '').startsWith('custom_font_')) return 'none';
    if (this.prefs.fontWeightIndex === 2) return `0.35px 0 0 ${textColor}`;
    if (this.prefs.fontWeightIndex === 3) return `0.6px 0 0 ${textColor}, -0.2px 0 0 ${textColor}`;
    return 'none';
  }

  hfValue(kind) {
    const ch = this.chapters[this.chapterIndex];
    const total = this.chapters.length || 1;
    const pct = Math.round(((this.chapterIndex + 1) / total) * 100);
    switch (kind) {
      case 'bookTitle': return escapeHtml(this.book.name || '');
      case 'chapterTitle': return escapeHtml(ch?.title || '');
      case 'chapterProgress': return `${this.chapterIndex + 1} / ${total}`;
      case 'bookPercent': return `${pct}%`;
      case 'pageNumber': return `<span data-page-node>${this.novelPage + 1} / ${this.novelPageCount}</span>`;
      case 'time': return `<span data-clock-node>${this.formatTime()}</span>`;
      case 'chapterAndPercent': return `${this.chapterIndex + 1}/${total} · ${pct}%`;
      default: return '';
    }
  }

  openLightbox(src) {
    const lb = document.createElement('div');
    lb.className = 'lightbox';
    lb.innerHTML = `<img src="${escapeHtml(src)}" alt="">`;
    lb.onclick = () => lb.remove();
    document.body.appendChild(lb);
  }

  async selectFont(familyId) {
    this.prefs.fontFamily = familyId;
    savePrefs(this.prefs);
    if (familyId.startsWith('custom_font_')) {
      this.toast('正在加载云端字体…');
      try {
        await fontService.ensureFontLoaded(familyId);
        this.toast('字体已加载生效');
      } catch (e) {
        this.toast(e.message || '加载云端字体失败');
      }
    }
    this.render();
    if (!this.isManga && this.prefs.readMode !== 'scroll') {
      requestAnimationFrame(() => this.recalcNovelPagination());
    }
  }

  async syncCloudFontsNow() {
    this.fontSyncBusy = true;
    this.fontSyncMsg = '正在从 NAS 拉取客户端云端字体…';
    this.render();
    try {
      const list = await fontService.fetchManifest();
      this.fontSyncMsg = list.length > 0
        ? `已同步 ${list.length} 款云端自定义字体，点击即可使用`
        : 'NAS 云端暂无自定义字体，可点下方直接上传 .ttf / .otf';
      if (fontService.cloudActiveFont && fontService.cloudActiveFont.startsWith('custom_font_')) {
        await fontService.ensureFontLoaded(fontService.cloudActiveFont).catch(() => {});
      }
    } catch (e) {
      this.fontSyncMsg = '同步失败：' + (e.message || '');
    } finally {
      this.fontSyncBusy = false;
      this.render();
    }
  }

  async uploadNewFont(file) {
    if (!file) return;
    this.fontSyncBusy = true;
    this.fontSyncMsg = `正在读取 ${file.name}…`;
    this.render();
    try {
      const item = await fontService.uploadFontFile(file, msg => {
        this.fontSyncMsg = msg;
        const msgEl = this.mountEl.querySelector('#font-sync-msg');
        if (msgEl) msgEl.textContent = msg;
      });
      this.prefs.fontFamily = item.familyName;
      savePrefs(this.prefs);
      this.fontSyncMsg = `《${item.displayName}》已导入并同步至 NAS 云端！`;
      this.toast(`字体《${item.displayName}》已生效并同步到云端`);
    } catch (e) {
      this.fontSyncMsg = '导入失败：' + (e.message || '');
      this.toast(this.fontSyncMsg);
    } finally {
      this.fontSyncBusy = false;
      this.render();
    }
  }

  render() {
    const p = this.prefs;
    const colors = this.resolveColors();
    const ch = this.chapters[this.chapterIndex];
    const isOnline = this.book.origin && this.book.origin !== 'loc_book';
    const isLastChapter = this.chapters.length > 0 && this.chapterIndex === this.chapters.length - 1;
    const shellClass = `reader-shell${this.isManga ? ' manga-mode' : ''}`;
    const hudClass = this.hudVisible ? '' : ' hidden-hud';

    const weight = this.resolveFontWeight();
    const fauxShadow = this.resolveFauxBoldShadow(colors.text);
    const textOpacity = (String(p.fontFamily).startsWith('custom_font_') && p.fontWeightIndex === 0) ? 0.8 : 1;

    const shellStyle = [
      `--r-bg:${colors.bg}`,
      `--r-ink:${colors.text}`,
      `--r-sub:${colors.sub}`,
      `--r-bar:${colors.bar}`,
      `--r-width:${p.contentWidth}px`,
      `--r-size:${p.fontSize}px`,
      `--r-weight:${weight}`,
      `--r-lh:${p.lineHeight}`,
      `--r-ls:${p.letterSpacing}px`,
      `--r-ps:${p.paragraphSpacing}px`,
      `--r-indent:${p.paragraphIndent}em`,
      `--r-align:${p.justifyText ? 'justify' : 'left'}`,
      `--r-font:${this.resolveFontStack()}`,
      `--r-shadow:${fauxShadow}`,
      `--r-opacity:${textOpacity}`,
      `--r-pl:${p.paddingLeft}px`,
      `--r-pr:${p.paddingRight}px`,
      `--r-pt:${p.paddingTop}px`,
      `--r-pb:${p.paddingBottom}px`,
      `--r-hf-size:${p.hfFontSize}px`,
    ].join(';');

    const headerBarHtml = (!this.isManga && p.showHeader) ? `
      <div class="reader-hf-bar top">
        <span>${this.hfValue(p.headerLeft)}</span>
        <span>${this.hfValue(p.headerCenter)}</span>
        <span>${this.hfValue(p.headerRight)}</span>
      </div>` : '';

    const footerBarHtml = (!this.isManga && p.showFooter) ? `
      <div class="reader-hf-bar bottom">
        <span>${this.hfValue(p.footerLeft)}</span>
        <span>${this.hfValue(p.footerCenter)}</span>
        <span>${this.hfValue(p.footerRight)}</span>
      </div>` : '';

    const blocksHtml = this.blocks.map(b => {
      if (b.type === 'img') {
        return `<div class="novel-img-wrap"><img src="${escapeHtml(b.src)}" loading="lazy" data-lightbox="${escapeHtml(b.src)}" alt=""></div>`;
      }
      return `<p>${escapeHtml(b.text)}</p>`;
    }).join('');

    let mainBody = '';
    if (this.loading) {
      mainBody = `<div class="reader-scroll" style="display:grid;place-items:center;"><div style="text-align:center;color:var(--r-sub);">正在加载章节内容…</div></div>`;
    } else if (this.error) {
      mainBody = `
        <div class="reader-scroll" style="display:grid;place-items:center;">
          <div style="text-align:center;max-width:380px;">
            <p style="color:var(--danger);margin-bottom:14px;">${escapeHtml(this.error)}</p>
            <button class="btn btn-primary" data-action="reload-ch">重新加载</button>
          </div>
        </div>`;
    } else if (this.isManga && p.mangaLayout !== 'strip') {
      const slice = this.getMangaCurrentSlice();
      const spreadClass = `manga-spread${p.mangaLayout === 'double' && slice.length > 1 ? ' double' : ''}${p.mangaRtl ? ' rtl' : ''}`;
      mainBody = `
        <div class="manga-stage" data-action="toggle-hud">
          <div class="manga-tap-zone left" data-action="manga-left" title="${p.mangaRtl ? '下一页' : '上一页'}"></div>
          <div class="manga-tap-zone right" data-action="manga-right" title="${p.mangaRtl ? '上一页' : '下一页'}"></div>
          <div class="${spreadClass}" style="transform:scale(${this.mangaZoom});">
            ${slice.length > 0
              ? slice.map(src => `<img src="${escapeHtml(src)}" alt="" draggable="false">`).join('')
              : '<div style="color:var(--r-sub);">本话暂无图片</div>'}
          </div>
        </div>`;
    } else if (this.isManga) {
      mainBody = `
        <div class="reader-scroll" style="padding-top:56px;" data-action="toggle-hud">
          <div class="manga-strip" style="--m-width:${p.mangaStripWidth}px;">
            ${this.images.length > 0
              ? this.images.map(src => `<img src="${escapeHtml(src)}" loading="lazy" alt="">`).join('')
              : '<div style="padding:80px 0;color:var(--r-sub);">本话暂无图片</div>'}
          </div>
          <div class="chapter-footer-nav" style="--r-width:${p.mangaStripWidth}px;">
            <button class="btn btn-secondary" data-action="prev-ch" ${this.chapterIndex <= 0 ? 'disabled' : ''}>← 上一话</button>
            <span style="font-size:13px;color:var(--r-sub);">${this.chapterIndex + 1} / ${this.chapters.length}</span>
            <button class="btn btn-primary" data-action="next-ch" ${isLastChapter ? 'disabled' : ''}>下一话 →</button>
          </div>
          ${isOnline && isLastChapter ? this.renderArchiveCompleteCard() : ''}
        </div>`;
    } else if (p.readMode !== 'scroll') {
      // Paged Single-Column or Two-Column Spread Mode
      mainBody = `
        <div class="paged-stage" data-action="toggle-hud">
          ${headerBarHtml}
          <div class="paged-tap-zone left" data-action="novel-prev-page" title="上一页"></div>
          <div class="paged-tap-zone right" data-action="novel-next-page" title="下一页"></div>
          <div class="paged-frame">
            <div class="paged-viewport">
              <article class="novel-article paged-track">
                <h1 class="novel-chapter-heading">${escapeHtml(ch?.title || '')}</h1>
                ${blocksHtml || '<p style="color:var(--r-sub);text-indent:0;">本章内容为空</p>'}
              </article>
            </div>
          </div>
          ${footerBarHtml}
        </div>`;
    } else {
      // Classic Scroll Mode (with full typography & optional two-column)
      const articleClass = `novel-article${p.scrollTwoCol ? ' two-col' : ''}`;
      mainBody = `
        <div class="reader-scroll-wrap">
          ${headerBarHtml}
          <div class="reader-scroll novel-scroll" data-action="toggle-hud">
            <article class="${articleClass}">
              <h1 class="novel-chapter-heading">${escapeHtml(ch?.title || '')}</h1>
              ${blocksHtml || '<p style="color:var(--r-sub);text-indent:0;">本章内容为空</p>'}
            </article>
            <div class="chapter-footer-nav">
              <button class="btn btn-secondary" data-action="prev-ch" ${this.chapterIndex <= 0 ? 'disabled' : ''}>← 上一章</button>
              <span style="font-size:13px;color:var(--r-sub);">第 ${this.chapterIndex + 1} / ${this.chapters.length} 章</span>
              <button class="btn btn-primary" data-action="next-ch" ${isLastChapter ? 'disabled' : ''}>下一章 →</button>
            </div>
            ${isOnline && isLastChapter ? this.renderArchiveCompleteCard() : ''}
          </div>
          ${footerBarHtml}
        </div>`;
    }

    let bottomBar = '';
    if (this.isManga && p.mangaLayout !== 'strip') {
      bottomBar = `
        <div class="reader-bottombar${hudClass}">
          <div style="display:flex;align-items:center;gap:8px;">
            <button class="btn btn-sm btn-secondary" data-action="prev-ch" ${this.chapterIndex <= 0 ? 'disabled' : ''}>上一话</button>
            <button class="btn btn-sm btn-secondary" data-action="next-ch" ${isLastChapter ? 'disabled' : ''}>下一话</button>
          </div>
          <div style="flex:1;display:flex;align-items:center;gap:12px;max-width:460px;">
            <span style="font-size:12px;color:var(--r-sub);white-space:nowrap;">${this.images.length ? this.mangaPage + 1 : 0} / ${this.images.length} 页</span>
            <input type="range" min="0" max="${Math.max(0, this.images.length - 1)}" value="${this.mangaPage}" data-action="manga-slider" style="flex:1;accent-color:var(--accent);">
          </div>
          <div style="display:flex;align-items:center;gap:6px;">
            <button class="btn btn-sm btn-secondary" data-action="zoom-out">－</button>
            <span style="font-size:12px;min-width:40px;text-align:center;">${Math.round(this.mangaZoom * 100)}%</span>
            <button class="btn btn-sm btn-secondary" data-action="zoom-in">＋</button>
          </div>
        </div>`;
    } else if (!this.isManga && p.readMode !== 'scroll') {
      bottomBar = `
        <div class="reader-bottombar${hudClass}">
          <div style="display:flex;align-items:center;gap:6px;">
            <button class="btn btn-sm btn-secondary" data-action="prev-ch" ${this.chapterIndex <= 0 ? 'disabled' : ''}>上一章</button>
            <button class="btn btn-sm btn-secondary" data-action="next-ch" ${isLastChapter ? 'disabled' : ''}>下一章</button>
          </div>
          <div style="flex:1;display:flex;align-items:center;gap:12px;max-width:440px;">
            <span style="font-size:12px;color:var(--r-sub);white-space:nowrap;" data-page-node>${this.novelPage + 1} / ${this.novelPageCount}</span>
            <input type="range" min="0" max="${Math.max(0, this.novelPageCount - 1)}" value="${this.novelPage}" data-action="novel-page-slider" style="flex:1;accent-color:var(--accent);">
          </div>
          <span style="font-size:12px;color:var(--r-sub);">第 ${this.chapterIndex + 1}/${this.chapters.length} 章</span>
        </div>`;
    } else {
      bottomBar = `
        <div class="reader-bottombar${hudClass}">
          <button class="btn btn-sm btn-secondary" data-action="prev-ch" ${this.chapterIndex <= 0 ? 'disabled' : ''}>← 上一${this.isManga ? '话' : '章'}</button>
          <div style="flex:1;display:flex;align-items:center;gap:12px;max-width:420px;">
            <input type="range" min="0" max="${Math.max(0, this.chapters.length - 1)}" value="${this.chapterIndex}" data-action="ch-slider" style="flex:1;accent-color:var(--accent);">
            <span style="font-size:12px;color:var(--r-sub);white-space:nowrap;">${this.chapterIndex + 1} / ${this.chapters.length}</span>
          </div>
          <button class="btn btn-sm btn-secondary" data-action="next-ch" ${isLastChapter ? 'disabled' : ''}>下一${this.isManga ? '话' : '章'} →</button>
        </div>`;
    }

    this.mountEl.innerHTML = `
      <div class="${shellClass}" style="${shellStyle}">
        <header class="reader-topbar${hudClass}">
          <div style="display:flex;align-items:center;gap:10px;min-width:0;flex:1;">
            <button class="btn btn-sm btn-secondary" data-action="close">← 返回书库</button>
            <div class="reader-title-block">
              <div class="reader-book-name">${escapeHtml(this.book.name || '阅读')}</div>
              <div class="reader-ch-name">${escapeHtml(ch?.title || '')}</div>
            </div>
          </div>
          <div style="display:flex;align-items:center;gap:8px;flex-wrap:wrap;">
            <button class="btn btn-sm btn-secondary" data-action="toggle-mode">
              ${this.isManga ? '📖 切图文' : '🎨 切漫画'}
            </button>
            ${isOnline ? `<button class="btn btn-sm btn-sage" data-action="archive">📦 归档存NAS</button>` : ''}
            <button class="btn btn-sm btn-secondary" data-action="reload-ch" title="强制刷新本章">刷新</button>
            <button class="btn btn-sm btn-secondary" data-action="toggle-toc">目录 (${this.chapters.length})</button>
            <button class="btn btn-sm btn-primary" data-action="toggle-settings">字体与排版</button>
          </div>
        </header>

        ${mainBody}
        ${bottomBar}
        ${this.tocOpen ? this.renderTocDrawer() : ''}
        ${this.settingsOpen ? this.renderSettingsDrawer() : ''}
      </div>
    `;

    this.bindEvents();
    if (!this.loading && !this.error && !this.isManga && p.readMode !== 'scroll') {
      requestAnimationFrame(() => this.recalcNovelPagination());
    }
  }

  renderArchiveCompleteCard() {
    const fmt = this.isManga ? 'CBZ 漫画包' : 'EPUB 电子书';
    return `
      <div class="archive-complete-card">
        <div>
          <div style="font-family:var(--font-serif);font-size:16px;font-weight:700;margin-bottom:4px;">已读到最新章节</div>
          <div style="font-size:13px;color:var(--r-sub);">将本书一键转换打包为本地 ${fmt}，永久存入你的 NAS 书库（/vol4/1000/阅读/归档），不再担心书源失效。</div>
        </div>
        <button class="btn btn-primary" data-action="archive">📦 一键归档存入 NAS</button>
      </div>`;
  }

  renderTocDrawer() {
    const q = this.tocQuery.trim().toLowerCase();
    let items = this.chapters.map((c, idx) => ({ idx, title: c.title || `第 ${idx + 1} 章` }));
    if (q) items = items.filter(x => x.title.toLowerCase().includes(q));
    if (this.tocReverse) items = items.slice().reverse();

    return `
      <div class="side-drawer-backdrop" data-action="close-drawers"></div>
      <aside class="side-drawer left">
        <div class="modal-header">
          <h3 class="modal-title">目录 (${this.chapters.length})</h3>
          <div style="display:flex;gap:6px;">
            <button class="btn btn-sm btn-secondary" data-action="toc-reverse">${this.tocReverse ? '正序' : '倒序'}</button>
            <button class="btn btn-sm btn-ghost" data-action="close-drawers">✕</button>
          </div>
        </div>
        <div style="padding:10px 12px;border-bottom:1px solid var(--border);">
          <input class="input" placeholder="筛选章节标题…" value="${escapeHtml(this.tocQuery)}" data-action="toc-search" style="padding:8px 12px;">
        </div>
        <div class="toc-list">
          ${items.map(x => `
            <button class="toc-item${x.idx === this.chapterIndex ? ' active' : ''}" data-ch-idx="${x.idx}">
              ${escapeHtml(x.title)}
            </button>`).join('')}
        </div>
      </aside>`;
  }

  renderSettingsDrawer() {
    const p = this.prefs;
    if (this.isManga) {
      return `
        <div class="side-drawer-backdrop" data-action="close-drawers"></div>
        <aside class="side-drawer right" style="width:380px;">
          <div class="modal-header">
            <h3 class="modal-title">漫画阅读设置</h3>
            <button class="btn btn-sm btn-ghost" data-action="close-drawers">✕</button>
          </div>
          <div class="modal-body">
            <div class="field">
              <label>漫画阅读模式</label>
              <div class="pill-group">
                <button class="pill${p.mangaLayout === 'strip' ? ' active' : ''}" data-pref="mangaLayout" data-val="strip">条漫瀑布流</button>
                <button class="pill${p.mangaLayout === 'single' ? ' active' : ''}" data-pref="mangaLayout" data-val="single">单页翻页</button>
                <button class="pill${p.mangaLayout === 'double' ? ' active' : ''}" data-pref="mangaLayout" data-val="double">双页跨页</button>
              </div>
            </div>
            ${p.mangaLayout !== 'strip' ? `
              <div class="field">
                <label>翻页方向</label>
                <div class="pill-group">
                  <button class="pill${p.mangaRtl ? ' active' : ''}" data-pref="mangaRtl" data-val="true">日漫右开 (左点下页)</button>
                  <button class="pill${!p.mangaRtl ? ' active' : ''}" data-pref="mangaRtl" data-val="false">常规左开 (右点下页)</button>
                </div>
              </div>
              ${p.mangaLayout === 'double' ? `
                <div class="field">
                  <label style="display:flex;align-items:center;gap:8px;cursor:pointer;">
                    <input type="checkbox" ${p.mangaCoverOffset ? 'checked' : ''} data-toggle="mangaCoverOffset">
                    首张封面单独成页（跨页对齐）
                  </label>
                </div>` : ''}
            ` : `
              <div class="field">
                <label>条漫页面宽度：${p.mangaStripWidth}px</label>
                <input type="range" min="520" max="1400" step="40" value="${p.mangaStripWidth}" data-range="mangaStripWidth" style="width:100%;accent-color:var(--accent);">
              </div>
            `}
          </div>
        </aside>`;
    }

    const tab = this.settingsTab;
    let panel = '';

    if (tab === 'theme') {
      panel = `
        <div class="field">
          <label>客户端同款 9 套护眼配色</label>
          <div class="theme-swatch-grid">
            ${READER_THEMES.map((t, idx) => `
              <button class="theme-swatch${!p.useCustomColors && p.themeIndex === idx ? ' active' : ''}"
                style="background:${t.bg};color:${t.text};"
                data-select-theme="${idx}">
                <span class="swatch-aa">Aa</span>
                <span class="swatch-name">${t.name}</span>
              </button>`).join('')}
          </div>
        </div>
        <div class="field" style="margin-top:18px;padding-top:14px;border-top:1px solid var(--border);">
          <label style="display:flex;align-items:center;gap:8px;cursor:pointer;">
            <input type="checkbox" ${p.useCustomColors ? 'checked' : ''} data-toggle="useCustomColors">
            启用自定义背景色 / 文字色
          </label>
          ${p.useCustomColors ? `
            <div style="display:grid;grid-template-columns:1fr 1fr;gap:12px;margin-top:10px;">
              <div>
                <div style="font-size:12px;color:var(--ink-3);margin-bottom:4px;">背景色 ${escapeHtml(p.customBgColor)}</div>
                <input type="color" value="${escapeHtml(p.customBgColor)}" data-color="customBgColor" style="width:100%;height:36px;border-radius:8px;border:1px solid var(--border);cursor:pointer;">
              </div>
              <div>
                <div style="font-size:12px;color:var(--ink-3);margin-bottom:4px;">文字色 ${escapeHtml(p.customTextColor)}</div>
                <input type="color" value="${escapeHtml(p.customTextColor)}" data-color="customTextColor" style="width:100%;height:36px;border-radius:8px;border:1px solid var(--border);cursor:pointer;">
              </div>
            </div>` : ''}
        </div>`;
    } else if (tab === 'typography') {
      const cloudFonts = fontService.fonts || [];
      panel = `
        <div class="field">
          <div style="display:flex;align-items:center;justify-content:space-between;margin-bottom:6px;">
            <label style="margin:0;">内置与云端字体</label>
            <div style="display:flex;gap:6px;">
              <button class="btn btn-sm btn-secondary" data-action="sync-cloud-fonts" ${this.fontSyncBusy ? 'disabled' : ''}>同步客户端字体</button>
              <button class="btn btn-sm btn-primary" data-action="pick-font-file" ${this.fontSyncBusy ? 'disabled' : ''}>导入字体</button>
              <input type="file" id="reader-font-input" accept=".ttf,.otf,.woff,.woff2" style="display:none;">
            </div>
          </div>
          ${this.fontSyncMsg ? `<div id="font-sync-msg" style="font-size:12px;color:var(--accent);margin-bottom:8px;">${escapeHtml(this.fontSyncMsg)}</div>` : ''}
          <div class="pill-group" style="margin-bottom:8px;">
            ${BUILTIN_FONTS.map(f => `
              <button class="pill${p.fontFamily === f.id ? ' active' : ''}" data-select-font="${escapeHtml(f.id)}">${escapeHtml(f.label)}</button>
            `).join('')}
          </div>
          ${cloudFonts.length > 0 ? `
            <div style="font-size:11.5px;color:var(--ink-3);margin:8px 0 6px;">NAS 云端自定义字体（与客户端互通）</div>
            <div style="display:flex;flex-direction:column;gap:6px;">
              ${cloudFonts.map(f => `
                <div style="display:flex;align-items:center;gap:6px;">
                  <button class="pill${p.fontFamily === f.familyName ? ' active' : ''}" style="flex:1;text-align:left;" data-select-font="${escapeHtml(f.familyName)}">
                    ${escapeHtml(f.displayName)} ${fontService.loadedFamilies.has(f.familyName) ? '· 已就绪' : '· 云端'}
                  </button>
                  <button class="btn btn-sm btn-ghost" style="color:var(--danger);padding:4px 7px;" data-del-font="${escapeHtml(f.id)}" title="删除云端字体">✕</button>
                </div>`).join('')}
            </div>` : ''}
        </div>

        <div class="field">
          <div style="display:flex;justify-content:space-between;align-items:center;margin-bottom:4px;">
            <label style="margin:0;">字号：${p.fontSize}px</label>
            <div style="display:flex;gap:6px;">
              <button class="btn btn-sm btn-secondary" data-step-pref="fontSize" data-step="-1">A-</button>
              <button class="btn btn-sm btn-secondary" data-step-pref="fontSize" data-step="1">A+</button>
            </div>
          </div>
          <input type="range" min="12" max="36" step="1" value="${p.fontSize}" data-range="fontSize" style="width:100%;accent-color:var(--accent);">
        </div>

        <div class="field">
          <label>字重（自定义字体自动启用仿粗）</label>
          <div class="pill-group">
            ${['细体', '常规', '中等', '半粗'].map((lbl, idx) => `
              <button class="pill${p.fontWeightIndex === idx ? ' active' : ''}" data-num-pref="fontWeightIndex" data-val="${idx}">${lbl}</button>
            `).join('')}
          </div>
        </div>

        <div class="field">
          <label>行距：${Number(p.lineHeight).toFixed(2)}</label>
          <input type="range" min="1.2" max="2.6" step="0.05" value="${p.lineHeight}" data-range="lineHeight" style="width:100%;accent-color:var(--accent);">
        </div>

        <div class="field">
          <label>字间距：${Number(p.letterSpacing).toFixed(1)}px</label>
          <input type="range" min="-0.5" max="4" step="0.1" value="${p.letterSpacing}" data-range="letterSpacing" style="width:100%;accent-color:var(--accent);">
        </div>

        <div class="field">
          <label>段间距：${p.paragraphSpacing}px</label>
          <input type="range" min="0" max="40" step="2" value="${p.paragraphSpacing}" data-range="paragraphSpacing" style="width:100%;accent-color:var(--accent);">
        </div>

        <div class="field">
          <label>段首缩进与对齐</label>
          <div class="pill-group">
            <button class="pill${p.paragraphIndent === 0 ? ' active' : ''}" data-num-pref="paragraphIndent" data-val="0">无缩进</button>
            <button class="pill${p.paragraphIndent === 2 ? ' active' : ''}" data-num-pref="paragraphIndent" data-val="2">缩进2字</button>
            <button class="pill${p.paragraphIndent === 4 ? ' active' : ''}" data-num-pref="paragraphIndent" data-val="4">缩进4字</button>
            <button class="pill${p.justifyText ? ' active' : ''}" data-pref="justifyText" data-val="true">两端对齐</button>
            <button class="pill${!p.justifyText ? ' active' : ''}" data-pref="justifyText" data-val="false">左对齐</button>
          </div>
        </div>

        <div class="field">
          <label>版心最大宽度：${p.contentWidth}px</label>
          <input type="range" min="540" max="1240" step="20" value="${p.contentWidth}" data-range="contentWidth" style="width:100%;accent-color:var(--accent);">
        </div>

        <div style="display:grid;grid-template-columns:1fr 1fr;gap:12px;">
          <div class="field">
            <label>左边距：${p.paddingLeft}px</label>
            <input type="range" min="12" max="140" step="4" value="${p.paddingLeft}" data-range="paddingLeft" style="width:100%;accent-color:var(--accent);">
          </div>
          <div class="field">
            <label>右边距：${p.paddingRight}px</label>
            <input type="range" min="12" max="140" step="4" value="${p.paddingRight}" data-range="paddingRight" style="width:100%;accent-color:var(--accent);">
          </div>
          <div class="field">
            <label>上边距：${p.paddingTop}px</label>
            <input type="range" min="10" max="96" step="4" value="${p.paddingTop}" data-range="paddingTop" style="width:100%;accent-color:var(--accent);">
          </div>
          <div class="field">
            <label>下边距：${p.paddingBottom}px</label>
            <input type="range" min="10" max="96" step="4" value="${p.paddingBottom}" data-range="paddingBottom" style="width:100%;accent-color:var(--accent);">
          </div>
        </div>
      `;
    } else {
      const renderHfSelect = (key, cur) => `
        <select class="select-clean" data-select-pref="${key}" style="width:100%;">
          ${HF_OPTIONS.map(o => `<option value="${o.id}" ${cur === o.id ? 'selected' : ''}>${o.label}</option>`).join('')}
        </select>`;

      panel = `
        <div class="field">
          <label>翻页与版式模式</label>
          <div class="pill-group">
            <button class="pill${p.readMode === 'scroll' ? ' active' : ''}" data-pref="readMode" data-val="scroll">上下滚动</button>
            <button class="pill${p.readMode === 'paged' ? ' active' : ''}" data-pref="readMode" data-val="paged">左右分页</button>
            <button class="pill${p.readMode === 'spread' ? ' active' : ''}" data-pref="readMode" data-val="spread">双页纸书</button>
          </div>
          <div style="font-size:11.5px;color:var(--ink-3);margin-top:6px;">
            分页 / 双页模式下，点击页面左右两侧或按方向键 ← / → / 空格即可流畅翻页。
          </div>
        </div>

        ${p.readMode === 'scroll' ? `
          <div class="field">
            <label style="display:flex;align-items:center;gap:8px;cursor:pointer;">
              <input type="checkbox" ${p.scrollTwoCol ? 'checked' : ''} data-toggle="scrollTwoCol">
              滚动模式下启用双栏排版
            </label>
          </div>` : ''}

        <div class="field" style="padding-top:12px;border-top:1px solid var(--border);">
          <label style="display:flex;align-items:center;gap:8px;cursor:pointer;">
            <input type="checkbox" ${p.showHeader ? 'checked' : ''} data-toggle="showHeader">
            显示页眉信息栏
          </label>
          ${p.showHeader ? `
            <div style="display:grid;grid-template-columns:1fr 1fr 1fr;gap:6px;margin-top:6px;">
              ${renderHfSelect('headerLeft', p.headerLeft)}
              ${renderHfSelect('headerCenter', p.headerCenter)}
              ${renderHfSelect('headerRight', p.headerRight)}
            </div>` : ''}
        </div>

        <div class="field">
          <label style="display:flex;align-items:center;gap:8px;cursor:pointer;">
            <input type="checkbox" ${p.showFooter ? 'checked' : ''} data-toggle="showFooter">
            显示页脚信息栏
          </label>
          ${p.showFooter ? `
            <div style="display:grid;grid-template-columns:1fr 1fr 1fr;gap:6px;margin-top:6px;">
              ${renderHfSelect('footerLeft', p.footerLeft)}
              ${renderHfSelect('footerCenter', p.footerCenter)}
              ${renderHfSelect('footerRight', p.footerRight)}
            </div>` : ''}
        </div>

        <div class="field">
          <label>页眉页脚字号：${p.hfFontSize}px</label>
          <input type="range" min="10" max="16" step="1" value="${p.hfFontSize}" data-range="hfFontSize" style="width:100%;accent-color:var(--accent);">
        </div>

        <div class="field" style="padding-top:12px;border-top:1px solid var(--border);">
          <label style="display:flex;align-items:center;gap:8px;cursor:pointer;">
            <input type="checkbox" ${p.useReplaceRule ? 'checked' : ''} data-toggle="useReplaceRule">
            启用正文净化替换规则
          </label>
        </div>

        <div class="field" style="padding-top:12px;border-top:1px solid var(--border);display:flex;gap:8px;flex-wrap:wrap;">
          <button class="btn btn-sm btn-secondary" data-action="save-cloud-prefs">保存排版到云端</button>
          <button class="btn btn-sm btn-secondary" data-action="load-cloud-prefs">拉取云端排版</button>
          <button class="btn btn-sm btn-danger" data-action="reset-prefs">恢复默认</button>
        </div>
      `;
    }

    return `
      <div class="side-drawer-backdrop" data-action="close-drawers"></div>
      <aside class="side-drawer right" style="width:400px;">
        <div class="modal-header">
          <h3 class="modal-title">字体与排版</h3>
          <button class="btn btn-sm btn-ghost" data-action="close-drawers">✕</button>
        </div>
        <div style="display:flex;gap:6px;padding:10px 16px;border-bottom:1px solid var(--border);background:var(--surface-soft);">
          <button class="pill${tab === 'typography' ? ' active' : ''}" data-stab="typography">字体与间距</button>
          <button class="pill${tab === 'theme' ? ' active' : ''}" data-stab="theme">主题配色</button>
          <button class="pill${tab === 'layout' ? ' active' : ''}" data-stab="layout">翻页与页眉</button>
        </div>
        <div class="modal-body">${panel}</div>
      </aside>`;
  }

  bindEvents() {
    const root = this.mountEl;

    // Mouse wheel support in paged mode
    const pagedStage = root.querySelector('.paged-stage');
    if (pagedStage) {
      pagedStage.addEventListener('wheel', e => {
        if (Math.abs(e.deltaY) < 12 && Math.abs(e.deltaX) < 12) return;
        e.preventDefault();
        const now = Date.now();
        if (now - this._wheelLock < 220) return;
        this._wheelLock = now;
        if (e.deltaY > 0 || e.deltaX > 0) this.novelNextPage();
        else this.novelPrevPage();
      }, { passive: false });
    }

    root.querySelectorAll('[data-action]').forEach(el => {
      const act = el.dataset.action;
      if (act === 'toc-search') {
        el.addEventListener('input', e => {
          this.tocQuery = e.target.value;
          const pos = e.target.selectionStart;
          this.render();
          const inp = this.mountEl.querySelector('[data-action="toc-search"]');
          if (inp) { inp.focus(); inp.setSelectionRange(pos, pos); }
        });
        return;
      }
      if (act === 'ch-slider') {
        el.addEventListener('change', e => this.loadChapter(Number(e.target.value)));
        return;
      }
      if (act === 'novel-page-slider') {
        el.addEventListener('input', e => {
          this.novelPage = Number(e.target.value);
          this.applyNovelPageOffset();
        });
        return;
      }
      if (act === 'manga-slider') {
        el.addEventListener('input', e => {
          this.mangaPage = Number(e.target.value);
          this.preloadMangaPages(this.mangaPage);
          this.render();
        });
        return;
      }
      el.addEventListener('click', async e => {
        if (act === 'toggle-hud') {
          if (e.target.closest('button, a, input, select, [data-lightbox], .manga-tap-zone, .paged-tap-zone')) return;
          this.hudVisible = !this.hudVisible;
          this.render();
          return;
        }
        e.stopPropagation();
        if (act === 'close') this.onClose();
        else if (act === 'prev-ch') this.loadChapter(this.chapterIndex - 1);
        else if (act === 'next-ch') this.loadChapter(this.chapterIndex + 1);
        else if (act === 'reload-ch') this.loadChapter(this.chapterIndex, true);
        else if (act === 'toggle-toc') { this.tocOpen = !this.tocOpen; this.settingsOpen = false; this.render(); }
        else if (act === 'toggle-settings') { this.settingsOpen = !this.settingsOpen; this.tocOpen = false; this.render(); }
        else if (act === 'close-drawers') { this.tocOpen = false; this.settingsOpen = false; this.render(); }
        else if (act === 'toc-reverse') { this.tocReverse = !this.tocReverse; this.render(); }
        else if (act === 'toggle-mode') { this.isManga = !this.isManga; this.render(); }
        else if (act === 'archive') { if (this.onArchive) this.onArchive(this.book); }
        else if (act === 'novel-next-page') this.novelNextPage();
        else if (act === 'novel-prev-page') this.novelPrevPage();
        else if (act === 'manga-left') { this.prefs.mangaRtl ? this.mangaNextPage() : this.mangaPrevPage(); }
        else if (act === 'manga-right') { this.prefs.mangaRtl ? this.mangaPrevPage() : this.mangaNextPage(); }
        else if (act === 'zoom-in') { this.mangaZoom = Math.min(2.4, +(this.mangaZoom + 0.2).toFixed(1)); this.render(); }
        else if (act === 'zoom-out') { this.mangaZoom = Math.max(0.6, +(this.mangaZoom - 0.2).toFixed(1)); this.render(); }
        else if (act === 'sync-cloud-fonts') this.syncCloudFontsNow();
        else if (act === 'pick-font-file') root.querySelector('#reader-font-input')?.click();
        else if (act === 'save-cloud-prefs') {
          try {
            await api.setItem(CLOUD_PREFS_ITEM, JSON.stringify(this.prefs));
            this.toast('当前排版配置已保存到 NAS 云端');
          } catch (err) { this.toast(err.message); }
        } else if (act === 'load-cloud-prefs') {
          try {
            const raw = await api.getItem(CLOUD_PREFS_ITEM);
            if (!raw) { this.toast('云端暂无已保存的网页排版配置'); return; }
            this.prefs = Object.assign({}, DEFAULT_PREFS, JSON.parse(raw));
            savePrefs(this.prefs);
            if (this.prefs.fontFamily?.startsWith('custom_font_')) {
              await fontService.ensureFontLoaded(this.prefs.fontFamily).catch(() => {});
            }
            this.toast('已从云端恢复排版配置');
            this.render();
          } catch (err) { this.toast(err.message); }
        } else if (act === 'reset-prefs') {
          this.prefs = { ...DEFAULT_PREFS };
          savePrefs(this.prefs);
          this.toast('已恢复默认排版');
          this.render();
        }
      });
    });

    const fontInput = root.querySelector('#reader-font-input');
    if (fontInput) {
      fontInput.addEventListener('change', e => {
        const f = e.target.files?.[0];
        e.target.value = '';
        if (f) this.uploadNewFont(f);
      });
    }

    root.querySelectorAll('[data-stab]').forEach(b => b.addEventListener('click', () => {
      this.settingsTab = b.dataset.stab;
      this.render();
    }));

    root.querySelectorAll('[data-select-theme]').forEach(b => b.addEventListener('click', () => {
      this.prefs.themeIndex = Number(b.dataset.selectTheme);
      this.prefs.useCustomColors = false;
      savePrefs(this.prefs);
      this.render();
    }));

    root.querySelectorAll('[data-color]').forEach(inp => inp.addEventListener('input', e => {
      this.prefs[inp.dataset.color] = e.target.value;
      savePrefs(this.prefs);
      this.render();
    }));

    root.querySelectorAll('[data-select-font]').forEach(b => b.addEventListener('click', () => {
      this.selectFont(b.dataset.selectFont);
    }));

    root.querySelectorAll('[data-del-font]').forEach(b => b.addEventListener('click', async () => {
      if (!confirm('确定从 NAS 云端删除该自定义字体吗？')) return;
      try {
        await fontService.deleteCloudFont(b.dataset.delFont);
        this.toast('已删除云端字体');
        this.render();
      } catch (e) { this.toast(e.message); }
    }));

    root.querySelectorAll('[data-step-pref]').forEach(b => b.addEventListener('click', () => {
      const k = b.dataset.stepPref;
      const step = Number(b.dataset.step);
      this.prefs[k] = Math.min(36, Math.max(12, Number(this.prefs[k]) + step));
      savePrefs(this.prefs);
      this.render();
    }));

    root.querySelectorAll('[data-num-pref]').forEach(b => b.addEventListener('click', () => {
      this.prefs[b.dataset.numPref] = Number(b.dataset.val);
      savePrefs(this.prefs);
      this.render();
    }));

    root.querySelectorAll('[data-select-pref]').forEach(sel => sel.addEventListener('change', e => {
      this.prefs[sel.dataset.selectPref] = e.target.value;
      savePrefs(this.prefs);
      this.render();
    }));

    root.querySelectorAll('[data-ch-idx]').forEach(el => {
      el.addEventListener('click', () => {
        this.tocOpen = false;
        this.loadChapter(Number(el.dataset.chIdx));
      });
    });

    root.querySelectorAll('[data-lightbox]').forEach(el => {
      el.addEventListener('click', e => {
        e.stopPropagation();
        this.openLightbox(el.dataset.lightbox);
      });
    });

    root.querySelectorAll('[data-pref]').forEach(el => {
      el.addEventListener('click', () => {
        const k = el.dataset.pref;
        let v = el.dataset.val;
        if (v === 'true') v = true;
        if (v === 'false') v = false;
        this.prefs[k] = v;
        savePrefs(this.prefs);
        this.render();
      });
    });

    root.querySelectorAll('[data-range]').forEach(el => {
      el.addEventListener('input', e => {
        this.prefs[el.dataset.range] = Number(e.target.value);
        savePrefs(this.prefs);
        this.render();
      });
    });

    root.querySelectorAll('[data-toggle]').forEach(el => {
      el.addEventListener('change', e => {
        const k = el.dataset.toggle;
        this.prefs[k] = e.target.checked;
        savePrefs(this.prefs);
        if (k === 'useReplaceRule') this.loadChapter(this.chapterIndex, true);
        else this.render();
      });
    });

    if (this.tocOpen) {
      const active = root.querySelector('.toc-item.active');
      if (active) active.scrollIntoView({ block: 'center' });
    }
  }
}
