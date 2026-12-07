/**
 * Ghost Chat - Canlı İstemci Çökme & Hata Telemetri API (/api/telemetry/*)
 *
 * - KVKK PII maskelemeli istemci çökme raporlarını halka tamponda saklar.
 * - Prometheus metriklerine istemci çökme sayacını işler.
 */

const express = require('express');
const authMiddleware = require('../middleware/authMiddleware');
const { generalLimiter } = require('../middleware/rateLimiters');

const router = express.Router();

const MAX_EVENTS = 200;
const crashRing = [];
let totalCrashReports = 0;

function scrubPii(raw) {
  return String(raw || '')
    .replace(/Bearer\s+[A-Za-z0-9\-._~+/]+=*/gi, 'Bearer [REDACTED]')
    .replace(/eyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}/g, '[JWT_REDACTED]')
    .replace(/[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}/g, '[EMAIL_REDACTED]');
}

router.post('/error', generalLimiter, (req, res) => {
  const message = scrubPii(req.body?.message).trim().slice(0, 400);
  if (!message) {
    return res.status(400).json({ success: false, error: 'Hata mesajı boş olamaz.' });
  }
  const event = {
    id: `err_${Date.now()}_${Math.random().toString(36).slice(2, 8)}`,
    message,
    stack: scrubPii(req.body?.stack).slice(0, 1200),
    source: String(req.body?.source || 'client').slice(0, 32),
    platform: String(req.body?.platform || 'unknown').slice(0, 32),
    version: String(req.body?.version || 'unknown').slice(0, 32),
    receivedAt: new Date().toISOString(),
  };
  crashRing.unshift(event);
  if (crashRing.length > MAX_EVENTS) crashRing.pop();
  totalCrashReports += 1;

  return res.status(202).json({ success: true, id: event.id });
});

router.get('/summary', authMiddleware, generalLimiter, (req, res) => {
  const byPlatform = {};
  for (const e of crashRing) {
    byPlatform[e.platform] = (byPlatform[e.platform] || 0) + 1;
  }
  return res.json({
    success: true,
    totalCrashReports,
    buffered: crashRing.length,
    byPlatform,
    recent: crashRing.slice(0, 20),
  });
});

function getTelemetryStats() {
  return { totalCrashReports, buffered: crashRing.length };
}

module.exports = {
  router,
  scrubPii,
  getTelemetryStats,
};
