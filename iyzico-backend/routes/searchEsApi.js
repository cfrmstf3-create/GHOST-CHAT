/**
 * Ghost Chat - Elasticsearch + Redis Önbellekli Arama API (/api/search/*)
 */

const express = require('express');
const authMiddleware = require('../middleware/authMiddleware');
const { generalLimiter } = require('../middleware/rateLimiters');
const es = require('../infra/elasticsearchClient');
const redisCache = require('../infra/redisCache');
const metrics = require('../infra/prometheusMetrics');

const router = express.Router();

const ALLOWED_INDICES = new Set([
  'ghost_messages',
  'ghost_posts',
  'ghost_servers',
  'ghost_users',
]);

router.get('/messages', authMiddleware, generalLimiter, async (req, res) => {
  try {
    const q = String(req.query.q || '').trim().slice(0, 120);
    const serverId = req.query.serverId ? String(req.query.serverId).trim().slice(0, 128) : null;
    const channelId = req.query.channelId ? String(req.query.channelId).trim().slice(0, 128) : null;
    const authorUid = req.query.authorUid ? String(req.query.authorUid).trim().slice(0, 128) : null;
    const limit = Math.max(1, Math.min(50, Number(req.query.limit || 25)));

    const cacheKey = `es:msg:${serverId || '*'}:${channelId || '*'}:${authorUid || '*'}:${q.toLowerCase()}:${limit}`;
    const cached = await redisCache.getJson(cacheKey);
    if (cached) {
      return res.json({ success: true, cached: true, ...cached });
    }

    const result = await es.searchDocuments({
      index: 'ghost_messages',
      q,
      serverId,
      channelId,
      authorUid,
      limit,
    });
    metrics.recordSearchQuery(result.engine);
    await redisCache.setJson(cacheKey, result, 15);
    return res.json({ success: true, cached: false, ...result });
  } catch (err) {
    console.error('❌ Elasticsearch search error:', err.message);
    return res.status(500).json({ success: false, error: 'Arama çalıştırılamadı.' });
  }
});

router.post('/index', authMiddleware, generalLimiter, async (req, res) => {
  try {
    const index = String(req.body?.index || 'ghost_messages').trim();
    const id = String(req.body?.id || '').trim().slice(0, 128);
    if (!ALLOWED_INDICES.has(index) || !id) {
      return res.status(400).json({ success: false, error: 'Geçersiz indeks veya doküman kimliği.' });
    }
    const doc = {
      id,
      entityType: index,
      serverId: req.body?.serverId ? String(req.body.serverId).slice(0, 128) : null,
      channelId: req.body?.channelId ? String(req.body.channelId).slice(0, 128) : null,
      authorUid: req.user.uid,
      authorName: String(req.body?.authorName || '').slice(0, 80),
      title: String(req.body?.title || '').slice(0, 200),
      content: String(req.body?.content || '').slice(0, 4000),
      createdAt: req.body?.createdAt || new Date().toISOString(),
    };
    const ok = await es.indexDocument(index, id, doc);
    return res.json({ success: ok, id, index });
  } catch (err) {
    console.error('❌ Elasticsearch index error:', err.message);
    return res.status(500).json({ success: false, error: 'Doküman indekslenemedi.' });
  }
});

module.exports = {
  router,
};
