import { api } from './api.js';

const CLOUD_FONTS_KEY = 'qingread_custom_fonts_v1';
const IDB_NAME = 'qread_studio_fonts_db';
const IDB_STORE = 'fonts';

// Native browser IndexedDB cache for decoded font ArrayBuffers
function openFontDb() {
  return new Promise((resolve, reject) => {
    const req = indexedDB.open(IDB_NAME, 1);
    req.onupgradeneeded = () => {
      if (!req.result.objectStoreNames.contains(IDB_STORE)) {
        req.result.createObjectStore(IDB_STORE);
      }
    };
    req.onsuccess = () => resolve(req.result);
    req.onerror = () => reject(req.error);
  });
}

async function idbGet(key) {
  try {
    const db = await openFontDb();
    return await new Promise((resolve, reject) => {
      const tx = db.transaction(IDB_STORE, 'readonly');
      const r = tx.objectStore(IDB_STORE).get(key);
      r.onsuccess = () => resolve(r.result || null);
      r.onerror = () => reject(r.error);
    });
  } catch {
    return null;
  }
}

async function idbSet(key, val) {
  try {
    const db = await openFontDb();
    await new Promise((resolve, reject) => {
      const tx = db.transaction(IDB_STORE, 'readwrite');
      tx.objectStore(IDB_STORE).put(val, key);
      tx.oncomplete = () => resolve();
      tx.onerror = () => reject(tx.error);
    });
  } catch {}
}

async function idbDel(key) {
  try {
    const db = await openFontDb();
    await new Promise((resolve, reject) => {
      const tx = db.transaction(IDB_STORE, 'readwrite');
      tx.objectStore(IDB_STORE).delete(key);
      tx.oncomplete = () => resolve();
      tx.onerror = () => reject(tx.error);
    });
  } catch {}
}

function base64ToBytes(b64) {
  const bin = atob(b64);
  const out = new Uint8Array(bin.length);
  for (let i = 0; i < bin.length; i++) out[i] = bin.charCodeAt(i);
  return out;
}

function bytesToBase64(bytes) {
  let bin = '';
  const chunk = 0x8000;
  for (let i = 0; i < bytes.length; i += chunk) {
    bin += String.fromCharCode.apply(null, bytes.subarray(i, i + chunk));
  }
  return btoa(bin);
}

async function gunzipBytes(bytes) {
  if (typeof DecompressionStream === 'undefined') {
    throw new Error('当前浏览器不支持原生 GZip 解压，请使用新版 Chrome / Edge / Safari');
  }
  const ds = new DecompressionStream('gzip');
  const stream = new Blob([bytes]).stream().pipeThrough(ds);
  const ab = await new Response(stream).arrayBuffer();
  return new Uint8Array(ab);
}

async function gzipBytes(bytes) {
  if (typeof CompressionStream === 'undefined') {
    throw new Error('当前浏览器不支持原生 GZip 压缩');
  }
  const cs = new CompressionStream('gzip');
  const stream = new Blob([bytes]).stream().pipeThrough(cs);
  const ab = await new Response(stream).arrayBuffer();
  return new Uint8Array(ab);
}

class CloudFontService {
  constructor() {
    this.fonts = []; // [{ id, displayName, familyName, ext, remoteUrl, remoteChunks, remoteCompressed }]
    this.loadedFamilies = new Set();
    this.cloudActiveFont = '';
    this.syncedOnce = false;
  }

  async registerBuffer(familyName, buffer) {
    if (this.loadedFamilies.has(familyName)) return;
    const face = new FontFace(familyName, buffer);
    await face.load();
    document.fonts.add(face);
    this.loadedFamilies.add(familyName);
  }

  async fetchManifest() {
    const raw = await api.getItem(CLOUD_FONTS_KEY);
    if (!raw || !String(raw).trim()) {
      this.fonts = [];
      this.cloudActiveFont = '';
      this.syncedOnce = true;
      return this.fonts;
    }
    try {
      const parsed = JSON.parse(raw);
      this.cloudActiveFont = String(parsed?.activeFontFamily || '');
      this.fonts = Array.isArray(parsed?.fonts)
        ? parsed.fonts.filter(f => f && f.id && f.familyName)
        : [];
    } catch {
      this.fonts = [];
    }
    this.syncedOnce = true;
    return this.fonts;
  }

  async ensureFontLoaded(familyName) {
    if (!familyName || !familyName.startsWith('custom_font_')) return true;
    if (this.loadedFamilies.has(familyName)) return true;

    // 1. Try local IndexedDB cache first (instant!)
    const cached = await idbGet(familyName);
    if (cached && cached.byteLength > 0) {
      await this.registerBuffer(familyName, cached);
      return true;
    }

    // 2. Find font entry in cloud manifest
    if (!this.syncedOnce) {
      await this.fetchManifest().catch(() => {});
    }
    const item = this.fonts.find(f => f.familyName === familyName || f.id === familyName);
    if (!item) return false;

    const chunks = Array.isArray(item.remoteChunks) ? item.remoteChunks.filter(Boolean) : [];
    let rawBytes = null;

    if (chunks.length > 0 && String(chunks[0]).startsWith('item:')) {
      const parts = [];
      let totalLen = 0;
      for (const ref of chunks) {
        const key = String(ref).slice('item:'.length);
        const b64 = await api.getItem(key);
        if (!b64) throw new Error(`云端字体分片缺失: ${key}`);
        const bytes = base64ToBytes(b64);
        parts.push(bytes);
        totalLen += bytes.length;
      }
      rawBytes = new Uint8Array(totalLen);
      let off = 0;
      for (const p of parts) {
        rawBytes.set(p, off);
        off += p.length;
      }
    } else if (chunks.length > 0 || item.remoteUrl) {
      const urls = chunks.length > 0 ? chunks : [item.remoteUrl];
      const parts = [];
      let totalLen = 0;
      for (const u of urls) {
        const resolved = String(u).startsWith('http') ? u : (String(u).startsWith('/') ? u : `/${u}`);
        const res = await fetch(resolved);
        if (!res.ok) throw new Error(`下载字体失败 (HTTP ${res.status})`);
        const b = new Uint8Array(await res.arrayBuffer());
        parts.push(b);
        totalLen += b.length;
      }
      rawBytes = new Uint8Array(totalLen);
      let off = 0;
      for (const p of parts) {
        rawBytes.set(p, off);
        off += p.length;
      }
    } else {
      return false;
    }

    if (item.remoteCompressed) {
      rawBytes = await gunzipBytes(rawBytes);
    }

    const buffer = rawBytes.buffer.slice(rawBytes.byteOffset, rawBytes.byteOffset + rawBytes.byteLength);
    await idbSet(familyName, buffer);
    await this.registerBuffer(familyName, buffer);
    return true;
  }

  async uploadFontFile(file, onProgress) {
    const cleanName = file.name.replace(/\.(ttf|otf|woff2?)$/i, '').trim() || '自定义字体';
    const extMatch = file.name.match(/\.(ttf|otf|woff2?)$/i);
    const ext = extMatch ? extMatch[1].toLowerCase() : 'ttf';
    const id = String(Date.now());
    const familyName = `custom_font_${id}`;

    const rawBuf = await file.arrayBuffer();
    const rawBytes = new Uint8Array(rawBuf);

    // Register immediately in browser + IndexedDB
    await idbSet(familyName, rawBuf);
    await this.registerBuffer(familyName, rawBuf);

    // Compress & split into 450KB base64 chunks (exact format compatible with Flutter client!)
    if (onProgress) onProgress('正在压缩字体并同步到 NAS 云端…');
    const compressed = await gzipBytes(rawBytes);
    const chunkSize = 450 * 1024;
    const chunkKeys = [];
    const totalChunks = Math.ceil(compressed.length / chunkSize);

    for (let i = 0; i < totalChunks; i++) {
      const slice = compressed.subarray(i * chunkSize, Math.min(compressed.length, (i + 1) * chunkSize));
      const key = `qingread_font_chunk_${id}_${i}`;
      if (onProgress) onProgress(`上传云端分片 (${i + 1}/${totalChunks})…`);
      await api.setItem(key, bytesToBase64(slice));
      chunkKeys.push(`item:${key}`);
    }

    await this.fetchManifest().catch(() => {});
    const newItem = {
      id,
      displayName: cleanName,
      familyName,
      ext,
      remoteUrl: '',
      remoteChunks: chunkKeys,
      remoteCompressed: true,
    };
    this.fonts = [...this.fonts.filter(f => f.id !== id), newItem];
    await api.setItem(CLOUD_FONTS_KEY, JSON.stringify({
      fonts: this.fonts,
      activeFontFamily: familyName,
      updatedAt: Date.now(),
    }));
    return newItem;
  }

  async deleteCloudFont(id) {
    await this.fetchManifest().catch(() => {});
    const target = this.fonts.find(f => f.id === id);
    this.fonts = this.fonts.filter(f => f.id !== id);
    if (target) await idbDel(target.familyName);
    await api.setItem(CLOUD_FONTS_KEY, JSON.stringify({
      fonts: this.fonts,
      activeFontFamily: '',
      updatedAt: Date.now(),
    }));
  }
}

export const fontService = new CloudFontService();
