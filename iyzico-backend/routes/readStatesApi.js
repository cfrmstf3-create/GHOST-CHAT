/**
 * Ghost Chat - Read States API (/api/read-states/*)
 *
 * - RUST_READ_STATES_URL tanımlıysa sıfır-GC, `lil` kilitli Rust Read-States
 *   mikroservisine yönlendirir (Discord Read States mimarisi).
 * - Harici Rust servisi çalışmıyorsa Redis / bellek katmanında yerel olarak çalışır.
 */

const express = require('express');
const authMiddleware = require('../middleware/authMiddleware');
const { generalLimiter } = require('../middleware/rateLimiters');
const redisCache = require('../infra/redisCache');
const metrics = require('../infra/prometheusMetrics');

const router = express.Router();

const SAFE_CHANNEL_RE = /^[a-zA-Z0-9_:-]{1,128}$/;

function getRustBaseUrl() {
  return String(process.env.RUST_READ_STATES_URL || '').trim().replace(/\/+$/, '');
}

async function proxyRust(path, options = {}) {
  const base = getRustBaseUrl();
  if (!base) return null;
  try {
    const res = await fetch(`${base}${path}`, {
      ...options,
      headers: {
        'Content-Type': 'application/json',
        ...(options.headers || {}),
      },
      signal: AbortSignal.timeout(1500),
    });
    if (!res.ok) return null;
    return await res.json();
  } catch (_) {
    return null;
  }
}

router.get('/', authMiddleware, generalLimiter, async (req, res) => {
  const uid = req.user.uid;
  const rustData = await proxyRust(`/v1/read-states/${encodeURIComponent(uid)}`);
  if (rustData) {
    return res.json({ success: true, engine: 'rust-read-states', states: rustData.states || {} });
  }
  const states = (await redisCache.getJson(`read_states:${uid}`)) || {};
  return res.json({ success: true, engine: redisCache.isRedisConfigured() ? 'redis' : 'memory', states });
});

router.post('/:channelId/ack', authMiddleware, generalLimiter, async (req, res) => {
  const uid = req.user.uid;
  const channelId = String(req.params.channelId || '').trim();
  const lastMessageId = String(req.body?.lastMessageId || '').trim().slice(0, 128);
  if (!SAFE_CHANNEL_RE.test(channelId) || !lastMessageId) {
    return res.status(400).json({ success: false, error: 'Geçersiz kanal veya mesaj kimliği.' });
  }

  metrics.recordReadStateAck();

  const rustData = await proxyRust(
    `/v1/read-states/${encodeURIComponent(uid)}/${encodeURIComponent(channelId)}/ack`,
    {
      method: 'POST',
      body: JSON.stringify({ last_message_id: lastMessageId }),
    }
  );
  if (rustData) {
    return res.json({ success: true, engine: 'rust-read-states', state: rustData });
  }

  const key = `read_states:${uid}`;
  const states = (await redisCache.getJson(key)) || {};
  states[channelId] = {
    lastMessageId,
    unreadCount: 0,
    mentionCount: 0,
    updatedAt: new Date().toISOString(),
  };
  await redisCache.setJson(key, states, 86400 * 7);
  return res.json({
    success: true,
    engine: redisCache.isRedisConfigured() ? 'redis' : 'memory',
    state: states[channelId],
  });
});

router.post('/:channelId/unread', authMiddleware, generalLimiter, async (req, res) => {
  const uid = req.user.uid;
  const channelId = String(req.params.channelId || '').trim();
  if (!SAFE_CHANNEL_RE.test(channelId)) {
    return res.status(400).json({ success: false, error: 'Geçersiz kanal kimliği.' });
  }
  const mention = req.body?.mention === true;

  const rustData = await proxyRust(
    `/v1/read-states/${encodeURIComponent(uid)}/${encodeURIComponent(channelId)}/unread`,
    {
      method: 'POST',
      body: JSON.stringify({ mention }),
    }
  );
  if (rustData) {
    return res.json({ success: true, engine: 'rust-read-states', state: rustData });
  }

  const key = `read_states:${uid}`;
  const states = (await redisCache.getJson(key)) || {};
  const prev = states[channelId] || { lastMessageId: '', unreadCount: 0, mentionCount: 0 };
  states[channelId] = {
    ...prev,
    unreadCount: Number(prev.unreadCount || 0) + 1,
    mentionCount: Number(prev.mentionCount || 0) + (mention ? 1 : 0),
    updatedAt: new Date().toISOString(),
  };
  await redisCache.setJson(key, states, 86400 * 7);
  return res.json({
    success: true,
    engine: redisCache.isRedisConfigured() ? 'redis' : 'memory',
    state: states[channelId],
  });
});

module.exports = {
  router,
  getRustBaseUrl,
};
