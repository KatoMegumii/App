// QingRead Studio API Client (/api/5)
const API_BASE = '/api/5';
const TOKEN_KEY = 'qread_studio_token';
const USER_KEY = 'qread_studio_user';

export const api = {
  getToken() {
    return localStorage.getItem(TOKEN_KEY) || '';
  },
  setToken(token, username) {
    if (token) {
      localStorage.setItem(TOKEN_KEY, token);
      if (username) localStorage.setItem(USER_KEY, username);
    } else {
      localStorage.removeItem(TOKEN_KEY);
      localStorage.removeItem(USER_KEY);
    }
  },
  getSavedUser() {
    return localStorage.getItem(USER_KEY) || '';
  },

  async req(path, { method = 'GET', params = {}, body = null, isForm = false, isJson = false } = {}) {
    const q = new URLSearchParams();
    const token = this.getToken();
    if (token && params.accessToken === undefined) {
      q.set('accessToken', token);
    }
    for (const [k, v] of Object.entries(params)) {
      if (v !== undefined && v !== null) q.set(k, String(v));
    }
    const qs = q.toString();
    const url = `${API_BASE}${path}${qs ? '?' + qs : ''}`;
    const opts = { method };
    if (isJson && body !== null) {
      opts.headers = { 'Content-Type': 'application/json; charset=utf-8' };
      opts.body = JSON.stringify(body);
    } else if (isForm && body instanceof FormData) {
      opts.body = body;
    } else if (body !== null && method === 'POST') {
      const form = new URLSearchParams();
      for (const [k, v] of Object.entries(body)) {
        if (v !== undefined && v !== null) form.set(k, String(v));
      }
      opts.headers = { 'Content-Type': 'application/x-www-form-urlencoded; charset=utf-8' };
      opts.body = form.toString();
    }
    const res = await fetch(url, opts);
    const data = await res.json().catch(() => ({ isSuccess: false, errorMsg: `HTTP ${res.status}` }));
    if (data && data.errorMsg === 'NEED_LOGIN') {
      this.setToken('');
      window.dispatchEvent(new CustomEvent('qread:logout'));
      throw new Error('登录已过期，请重新登录');
    }
    if (!data || data.isSuccess === false) {
      throw new Error((data && data.errorMsg) || '请求失败');
    }
    return data.data;
  },

  // Auth
  async login(username, password) {
    const data = await this.req('/login', {
      method: 'POST',
      params: { accessToken: null },
      body: { username, password, model: 'QingRead Studio Web' },
    });
    this.setToken(data.accessToken, username);
    return data;
  },
  async getUserInfo() {
    return this.req('/getUserInfo');
  },

  // Bookshelf & Groups
  async getBookshelf() {
    const pageInfo = await this.req('/getBookshelfPage');
    const totalPages = pageInfo?.page || 1;
    const md5 = pageInfo?.md5 || '';
    const all = [];
    for (let p = 1; p <= totalPages; p++) {
      const list = await this.req('/getBookshelfNew', { params: { md5, page: p } });
      if (Array.isArray(list)) all.push(...list);
    }
    const groups = await this.req('/getgroupNew', { params: { md5 } }).catch(() => []);
    return { books: all, groups: Array.isArray(groups) ? groups : [] };
  },
  async deleteBook(bookUrl) {
    return this.req('/deleteBook', { method: 'POST', body: { bookUrl } });
  },
  async setGroup(url, name) {
    return this.req('/setgroup', { method: 'POST', params: { url, name } });
  },
  async addGroup(name) {
    return this.req('/addgroup', { method: 'POST', params: { name } });
  },
  async saveBook(searchBook, useReplaceRule = 1) {
    return this.req('/saveBook', {
      method: 'POST',
      params: { useReplaceRule },
      isJson: true,
      body: searchBook,
    });
  },
  async saveBookInfo(book) {
    return this.req('/saveBookInfo', {
      method: 'POST',
      isJson: true,
      body: book,
    });
  },
  async searchBook(bookSourceUrl, key, page = 1) {
    return this.req('/searchBook', { params: { bookSourceUrl, key, page } });
  },

  // Reading
  async getChapterList(bookSourceUrl, url, bookname = '', useReplaceRule = 1, needRefresh = 0) {
    return this.req('/getChapterListNew', {
      params: { bookSourceUrl, url, bookname, useReplaceRule, needRefresh },
    });
  },
  async getBookContent(bookSourceUrl, url, index, bookname = '', useReplaceRule = 1, type = 0) {
    return this.req('/getBookContentNew', {
      params: { bookSourceUrl, url, index, type, bookname, useReplaceRule },
    });
  },
  async saveBookProgress(url, index, title, pos = 0) {
    return this.req('/saveBookProgress', {
      method: 'POST',
      params: { url, index, title, pos },
    });
  },

  // NAS Warehouse (/vol4/1000/阅读)
  async libraryStatus() {
    return this.req('/library/status');
  },
  async libraryList(path = '', q = '', recursive = 0) {
    return this.req('/library/list', { params: { path, q, recursive } });
  },
  async libraryOpen(path, addToShelf = 1) {
    return this.req('/library/open', { method: 'POST', params: { path, addToShelf } });
  },
  async libraryUpload(path, file, addToShelf = 0) {
    const fd = new FormData();
    fd.append('file', file);
    return this.req('/library/upload', {
      method: 'POST',
      params: { path, addToShelf },
      body: fd,
      isForm: true,
    });
  },
  async libraryMkdir(path) {
    return this.req('/library/mkdir', { method: 'POST', params: { path } });
  },
  async libraryDelete(path) {
    return this.req('/library/delete', { method: 'POST', params: { path } });
  },
  libraryDownloadUrl(path) {
    return `${API_BASE}/library/download?accessToken=${encodeURIComponent(this.getToken())}&path=${encodeURIComponent(path)}`;
  },

  // Archive Online Book/Manga -> NAS Warehouse
  async archiveStart({ bookUrl, format = 'auto', useReplaceRule = 1, replaceOnShelf = 1, targetDir = '归档' }) {
    return this.req('/archive/start', {
      method: 'POST',
      params: { bookUrl, format, useReplaceRule, replaceOnShelf, targetDir },
    });
  },
  async archiveStatus(taskId) {
    return this.req('/archive/status', { params: { taskId } });
  },
  async archiveList() {
    return this.req('/archive/list');
  },

  // Book Sources & Debug (tucked in Settings / Search)
  async getBookSources() {
    const pageInfo = await this.req('/getBookSourcesPage');
    const totalPages = pageInfo?.page || 1;
    const md5 = pageInfo?.md5 || '';
    const all = [];
    for (let p = 1; p <= totalPages; p++) {
      const list = await this.req('/getBookSourcesNew', { params: { md5, page: p } });
      if (Array.isArray(list)) all.push(...list);
    }
    return all;
  },
  async toggleBookSource(id, enabled) {
    return this.req('/stopbookSource', { params: { id, st: enabled ? '1' : '0' } });
  },
  async deleteBookSources(urls) {
    return this.req('/delbookSources', { method: 'POST', isJson: true, body: urls });
  },
  async saveBookSources(jsonStr) {
    const token = this.getToken();
    const res = await fetch(`${API_BASE}/saveBookSources?accessToken=${encodeURIComponent(token)}`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json; charset=utf-8' },
      body: jsonStr,
    });
    const data = await res.json().catch(() => ({ isSuccess: false, errorMsg: '解析响应失败' }));
    if (!data.isSuccess) throw new Error(data.errorMsg || '导入书源失败');
    return data.data;
  },
  async debugSource(bookSourceUrl, key) {
    return this.req('/debugSource', { params: { bookSourceUrl, key } });
  },
  async cdpStatus() {
    return this.req('/cdpStatus');
  },

  // Cloud KV Items (shared with Flutter client: custom fonts, reader presets)
  async getItem(name) {
    return this.req('/getitem', { params: { name } });
  },
  async setItem(name, value) {
    return this.req('/setitem', { method: 'POST', body: { name, value } });
  },

  // Replace Rules
  async getReplaceRules() {
    const pageInfo = await this.req('/getReplaceRulesPage');
    const totalPages = pageInfo?.page || 1;
    const md5 = pageInfo?.md5 || '';
    const all = [];
    for (let p = 1; p <= totalPages; p++) {
      const list = await this.req('/getReplaceRulesNew', { params: { md5, page: p } });
      if (Array.isArray(list)) all.push(...list);
    }
    return all;
  },
  async addReplaceRule(rule) {
    return this.req('/addReplaceRule', { method: 'POST', isJson: true, body: rule });
  },
  async toggleReplaceRule(id, enabled) {
    return this.req('/stopReplaceRules', { params: { id, st: enabled ? 1 : 0 } });
  },
  async deleteReplaceRule(id) {
    return this.req('/delReplaceRule', { params: { id } });
  },

  upgradeHdCoverUrl(rawSrc) {
    if (!rawSrc) return '';
    let out = rawSrc.trim();
    const qm = out.match(/^(https?:\/\/(?:bookcover\.yuewen\.com|qidian\.qpic\.cn)\/qdbimg\/[^?#]+\/)(?:90|120|150|180)(?:\.jpg|\.jpeg|\.webp)?$/i);
    if (qm) return `${qm[1]}600`;
    if (out.includes('doubanio.com/view/subject/')) {
      out = out.replace(/\/view\/subject\/(?:s|m)\//, '/view/subject/l/');
    }
    if (out.includes('wfqqreader') && out.includes('myqcloud.com')) {
      out = out.replace(/\/(?:s|t6)_/, '/t7_');
    }
    const om = out.match(/([?&])x-oss-process=image\/resize,[^&]*w_(\d+)[^&]*/i);
    if (om && Number(om[2]) < 400) {
      out = out.replace(om[0], '').replace(/[?&]$/, '');
    }
    return out;
  },

  // Image URL helper (auto-proxies remote manga/book images with source headers)
  resolveImageUrl(rawSrc, bookSourceUrl = '') {
    if (!rawSrc) return '';
    const s = rawSrc.trim();
    if (s.startsWith('/') || s.startsWith('data:')) return s;
    if (s.startsWith('http//')) return '/' + s.slice(6);
    if (s.startsWith('baseurl/')) return `${API_BASE}/${s.slice(8)}`;
    if (s.startsWith('http://') || s.startsWith('https://')) {
      const params = new URLSearchParams({ url: s });
      if (bookSourceUrl && bookSourceUrl !== 'loc_book') {
        params.set('bookSourceUrl', bookSourceUrl);
      }
      const tok = this.getToken();
      if (tok) params.set('accessToken', tok);
      return `${API_BASE}/proxyImage?${params.toString()}`;
    }
    return s;
  },
};
