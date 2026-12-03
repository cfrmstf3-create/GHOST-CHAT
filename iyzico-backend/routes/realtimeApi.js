/**
 * Ghost Chat - Bellek İçi Yönlendirme (Mnesia modeli), Geçici Teslimat Kuyruğu
 * ve Kompakt İkili Çerçeve API Rotaları (/api/realtime/*)
 */

const express = require('express');
const authMiddleware = require('../middleware/authMiddleware');
const { generalLimiter } = require('../middleware/rateLimiters');
const { routerInstance } = require('../realtime/inMemoryRouter');
const { encodeFrame, decodeFrame } = require('../realtime/binaryFrameCodec');

const router = express.Router();

// RAM üzerinde çevrimiçi durum & yazıyor bilgisi güncelle
router.post('/presence', authMiddleware, generalLimiter, async (req, res) => {
  const result = await routerInstance.runIsolated('presence', async () => {
    const status = String(req.body?.status || 'online');
    const typingTo = req.body?.typingTo ? String(req.body.typingTo) : null;
    return routerInstance.setPresence(req.user.uid, { status, typingTo });
  });
  if (result?.isolatedError) {
    return res.status(500).json({ success: false, error: 'Durum güncellenemedi.' });
  }
  return res.json({ success: true, presence: result });
});

// RAM üzerinden O(1) çevrimiçi durum sorgula
router.get('/presence/:uid', authMiddleware, generalLimiter, (req, res) => {
  const uid = String(req.params.uid || '').trim().slice(0, 128);
  return res.json({ success: true, presence: routerInstance.getPresence(uid) });
});

// Geçici teslimat kuyruğuna mesaj bırak (JSON veya base64 ikili çerçeve)
router.post('/enqueue', authMiddleware, generalLimiter, async (req, res) => {
  const result = await routerInstance.runIsolated('enqueue', async () => {
    let payload = req.body?.payload && typeof req.body.payload === 'object' ? req.body.payload : {};
    let binaryB64 = typeof req.body?.binaryFrame === 'string' ? req.body.binaryFrame : null;

    if (binaryB64) {
      const decoded = decodeFrame(Buffer.from(binaryB64, 'base64'));
      payload = { ...decoded, ...payload };
    } else {
      binaryB64 = encodeFrame({
        type: 'msg',
        id: String(req.body?.id || ''),
        senderUid: req.user.uid,
        receiverUid: String(req.body?.receiverUid || ''),
        text: String(payload.text || ''),
        timestamp: Date.now(),
        ephemeral: true,
      }).toString('base64');
    }

    const receiverUid = String(req.body?.receiverUid || payload.receiverUid || '').trim();
    if (!receiverUid) {
      throw new Error('receiverUid zorunludur');
    }

    return routerInstance.enqueueEphemeral({
      id: req.body?.id || payload.id,
      senderUid: req.user.uid,
      receiverUid,
      payload,
      binaryB64,
    });
  });

  if (result?.isolatedError) {
    return res.status(400).json({ success: false, error: result.error });
  }
  return res.json({
    success: true,
    id: result.id,
    queuedAt: result.queuedAt,
    ephemeral: true,
  });
});

// Çevrimdışıyken birikmiş geçici mesajları çek
router.get('/drain', authMiddleware, generalLimiter, (req, res) => {
  const items = routerInstance.drainQueue(req.user.uid);
  return res.json({ success: true, messages: items });
});

// Teslim onayı (ACK): onaylanan mesajlar sunucu belleğinden anında silinir
router.post('/ack', authMiddleware, generalLimiter, (req, res) => {
  const ids = Array.isArray(req.body?.messageIds) ? req.body.messageIds.slice(0, 200) : [];
  const purged = routerInstance.ackAndPurge(req.user.uid, ids);
  return res.json({ success: true, purged });
});

// RAM yönlendirme & süpervizör istatistikleri
router.get('/stats', authMiddleware, generalLimiter, (req, res) => {
  return res.json({ success: true, ...routerInstance.getStats() });
});

module.exports = {
  router,
};
