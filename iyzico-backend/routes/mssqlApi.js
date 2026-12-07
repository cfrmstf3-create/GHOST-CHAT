/**
 * Ghost Chat - MSSQL REST API Rotaları (/api/db/*)
 *
 * Tüm uç noktalar Firebase ID Token (authMiddleware) ile korunur.
 * Koleksiyon isimleri sıkı beyaz liste ve sahiplik kontrollerinden geçer.
 */

const express = require('express');
const authMiddleware = require('../middleware/authMiddleware');
const { generalLimiter } = require('../middleware/rateLimiters');
const { isMssqlConfigured, pingMssql } = require('../db/mssqlClient');
const repo = require('../db/mssqlRepository');
const redisCache = require('../infra/redisCache');
const esClient = require('../infra/elasticsearchClient');

const router = express.Router();

const SAFE_COLLECTION_RE = /^[a-zA-Z0-9_/-]{1,160}$/;
const SAFE_ID_RE = /^[a-zA-Z0-9_.:-]{1,200}$/;

// MSSQL'de tutulan koleksiyonlar (Mesajlar, Bildirimler, Push ve Login/Auth Firebase'de kalır)
const FIREBASE_ONLY_ROOTS = new Set([
  'messages',
  'channel_messages',
  'notifications',
  'push_queue',
  'group_dms',
  'group_threads',
  'chats',
  'channel_typing',
  'typing',
]);

const ALLOWED_ROOT_COLLECTIONS = new Set([
  'users',
  'posts',
  'follows',
  'blocks',
  'user_contacts',
  'likes',
  'comments',
  'stories',
  'servers',
  'channels',
  'server_members',
  'server_follows',
  'calls',
  'voice_rooms',
  'reports',
  'announcements',
  'marketplace',
  'scheduled_events',
  'server_folders',
  'server_governance',
  'poll_votes',
  'client_errors',
  'channel_webhooks',
]);

function validateCollectionPath(raw) {
  const clean = String(raw || '').trim().replace(/^\/+|\/+$/g, '');
  if (!clean || !SAFE_COLLECTION_RE.test(clean) || clean.includes('..')) {
    return null;
  }
  if (clean.endsWith('/private') || clean.includes('/private/')) {
    return null;
  }
  const root = clean.split('/')[0];
  if (FIREBASE_ONLY_ROOTS.has(root) || !ALLOWED_ROOT_COLLECTIONS.has(root)) {
    return null;
  }
  return clean;
}

function validateDocId(raw) {
  const clean = String(raw || '').trim();
  if (!clean || !SAFE_ID_RE.test(clean)) return null;
  return clean;
}

function requireMssql(req, res, next) {
  if (!isMssqlConfigured()) {
    return res.status(503).json({
      success: false,
      error: 'MSSQL veritabanı henüz yapılandırılmamış (MSSQL_SERVER / MSSQL_USER / MSSQL_PASSWORD).',
    });
  }
  return next();
}

router.get('/health', generalLimiter, async (req, res) => {
  const status = await pingMssql();
  return res.status(status.ok ? 200 : 503).json({
    success: status.ok,
    database: 'mssql',
    ...status,
  });
});

// Birleşik MSSQL arama (kullanıcılar, gönderiler, sunucular — mesajlar Firebase'de kalır)
router.get('/search', authMiddleware, generalLimiter, requireMssql, async (req, res) => {
  try {
    const q = String(req.query.q || '').trim().slice(0, 120);
    const scope = String(req.query.scope || 'all').trim().toLowerCase();
    const limit = Math.max(1, Math.min(50, Number(req.query.limit || 25)));
    const allowedScopes = new Set(['all', 'users', 'posts', 'servers']);
    const effectiveScope = allowedScopes.has(scope) ? scope : 'all';

    const results = await repo.searchAll(q, {
      uid: req.user.uid,
      scope: effectiveScope,
      limit,
    });
    return res.json({ success: true, ...results });
  } catch (err) {
    console.error('❌ MSSQL search error:', err.message);
    return res.status(500).json({ success: false, error: 'Arama sorgusu başarısız.' });
  }
});

// Tekil doküman oku (nested yollar ?path=users/uid/inventory şeklinde desteklenir)
router.get('/doc/:collection/:id', authMiddleware, generalLimiter, requireMssql, async (req, res) => {
  try {
    const collection = validateCollectionPath(req.query.path || req.params.collection);
    const id = validateDocId(req.params.id);
    if (!collection || !id) {
      return res.status(400).json({ success: false, error: 'Geçersiz koleksiyon veya doküman kimliği.' });
    }
    const cacheKey = `mssql:doc:${collection}:${id}`;
    const cached = await redisCache.getJson(cacheKey);
    if (cached) {
      return res.json({ success: true, cached: true, data: cached });
    }
    const doc = await repo.getDoc(collection, id);
    if (!doc) {
      return res.status(404).json({ success: false, error: 'Doküman bulunamadı.' });
    }
    await redisCache.setJson(cacheKey, doc, 45);
    return res.json({ success: true, cached: false, data: doc });
  } catch (err) {
    console.error('❌ MSSQL getDoc error:', err.message);
    return res.status(500).json({ success: false, error: 'Doküman okunamadı.' });
  }
});

// Tekil doküman yaz / güncelle
router.put('/doc/:collection/:id', authMiddleware, generalLimiter, requireMssql, async (req, res) => {
  try {
    const collection = validateCollectionPath(req.query.path || req.params.collection);
    const id = validateDocId(req.params.id);
    if (!collection || !id) {
      return res.status(400).json({ success: false, error: 'Geçersiz koleksiyon veya doküman kimliği.' });
    }
    if (collection === 'users' && id !== req.user.uid) {
      return res.status(403).json({ success: false, error: 'Başka kullanıcının profilini güncelleyemezsiniz.' });
    }
    const merge = req.body?.merge === true;
    const data = req.body?.data && typeof req.body.data === 'object' ? req.body.data : {};
    const saved = await repo.setDoc(collection, id, data, { merge });
    await redisCache.del(`mssql:doc:${collection}:${id}`);
    if (collection === 'posts' || collection === 'servers' || collection === 'users') {
      esClient
        .indexDocument(`ghost_${collection}`, id, {
          ...saved,
          id,
          title: saved.name || saved.username || saved.displayName || '',
          content: saved.content || saved.description || saved.bio || '',
        })
        .catch(() => {});
    }
    return res.json({ success: true, id, data: saved });
  } catch (err) {
    console.error('❌ MSSQL setDoc error:', err.message);
    return res.status(500).json({ success: false, error: 'Doküman kaydedilemedi.' });
  }
});

// Otomatik ID ile doküman ekle
router.post('/doc/:collection', authMiddleware, generalLimiter, requireMssql, async (req, res) => {
  try {
    const collection = validateCollectionPath(req.query.path || req.params.collection);
    if (!collection) {
      return res.status(400).json({ success: false, error: 'Geçersiz koleksiyon.' });
    }
    const data = req.body?.data && typeof req.body.data === 'object' ? req.body.data : {};
    const id = await repo.addDoc(collection, data);
    return res.json({ success: true, id });
  } catch (err) {
    console.error('❌ MSSQL addDoc error:', err.message);
    return res.status(500).json({ success: false, error: 'Doküman eklenemedi.' });
  }
});

// Doküman sil
router.delete('/doc/:collection/:id', authMiddleware, generalLimiter, requireMssql, async (req, res) => {
  try {
    const collection = validateCollectionPath(req.query.path || req.params.collection);
    const id = validateDocId(req.params.id);
    if (!collection || !id) {
      return res.status(400).json({ success: false, error: 'Geçersiz koleksiyon veya doküman kimliği.' });
    }
    if (collection === 'users' && id !== req.user.uid) {
      return res.status(403).json({ success: false, error: 'Başka kullanıcıyı silemezsiniz.' });
    }
    await repo.deleteDoc(collection, id);
    await redisCache.del(`mssql:doc:${collection}:${id}`);
    return res.json({ success: true });
  } catch (err) {
    console.error('❌ MSSQL deleteDoc error:', err.message);
    return res.status(500).json({ success: false, error: 'Doküman silinemedi.' });
  }
});

// Sayısal alan artırma/azaltma
router.post('/doc/:collection/:id/increment', authMiddleware, generalLimiter, requireMssql, async (req, res) => {
  try {
    const collection = validateCollectionPath(req.query.path || req.params.collection);
    const id = validateDocId(req.params.id);
    const field = String(req.body?.field || '').trim();
    const by = Number(req.body?.by || 0);
    if (!collection || !id || !/^[a-zA-Z0-9_]{1,64}$/.test(field) || !Number.isFinite(by)) {
      return res.status(400).json({ success: false, error: 'Geçersiz artırma parametreleri.' });
    }
    const value = await repo.incrementField(collection, id, field, by);
    return res.json({ success: true, value });
  } catch (err) {
    console.error('❌ MSSQL increment error:', err.message);
    return res.status(500).json({ success: false, error: 'Alan güncellenemedi.' });
  }
});

// Koleksiyon sorgula
router.post('/query/:collection', authMiddleware, generalLimiter, requireMssql, async (req, res) => {
  try {
    const collection = validateCollectionPath(req.query.path || req.params.collection);
    if (!collection) {
      return res.status(400).json({ success: false, error: 'Geçersiz koleksiyon.' });
    }
    const where = Array.isArray(req.body?.where) ? req.body.where : [];
    const orderBy = req.body?.orderBy ? String(req.body.orderBy) : null;
    const descending = req.body?.descending === true;
    const limit = Number(req.body?.limit || 100);

    const docs = await repo.queryCollection(collection, {
      where,
      orderBy,
      descending,
      limit,
    });
    return res.json({ success: true, docs });
  } catch (err) {
    console.error('❌ MSSQL query error:', err.message);
    return res.status(500).json({ success: false, error: 'Sorgu çalıştırılamadı.' });
  }
});

// Alt koleksiyon sorgula (örn. parent="users/uid", collection="inventory")
router.post('/subquery', authMiddleware, generalLimiter, requireMssql, async (req, res) => {
  try {
    const parent = String(req.body?.parent || '').trim().replace(/^\/+|\/+$/g, '');
    const sub = String(req.body?.collection || '').trim().replace(/^\/+|\/+$/g, '');
    const fullPath = validateCollectionPath(`${parent}/${sub}`);
    if (!fullPath) {
      return res.status(400).json({ success: false, error: 'Geçersiz alt koleksiyon yolu.' });
    }
    const limit = Number(req.body?.limit || 100);
    const docs = await repo.queryCollection(fullPath, { limit });
    return res.json({ success: true, docs });
  } catch (err) {
    console.error('❌ MSSQL subquery error:', err.message);
    return res.status(500).json({ success: false, error: 'Alt koleksiyon sorgulanamadı.' });
  }
});

module.exports = {
  router,
  validateCollectionPath,
  validateDocId,
};
