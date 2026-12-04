/**
 * Ghost Chat - Gerçek Zamanlı Ses/Video Altyapı API (/api/livekit/token, /api/turn/credentials)
 *
 * - LiveKit Cloud SFU (500 kişi kapasite + dahili TURN) için HS256 JWT üretimi
 * - Dinamik TURN ICE kimlik bilgileri (Cloudflare Calls -> Metered -> Statik TURN)
 */

const express = require('express');
const crypto = require('crypto');
const authMiddleware = require('../middleware/authMiddleware');
const { generalLimiter } = require('../middleware/rateLimiters');

const router = express.Router();

function signLiveKitJwt({ apiKey, apiSecret, identity, name, room, ttlSeconds = 3600 }) {
  const b64url = (obj) =>
    Buffer.from(JSON.stringify(obj))
      .toString('base64')
      .replace(/=/g, '')
      .replace(/\+/g, '-')
      .replace(/\//g, '_');
  const now = Math.floor(Date.now() / 1000);
  const header = b64url({ alg: 'HS256', typ: 'JWT' });
  const payload = b64url({
    iss: apiKey,
    sub: identity,
    name: name || identity,
    nbf: now - 5,
    exp: now + ttlSeconds,
    video: {
      roomJoin: true,
      room,
      canPublish: true,
      canSubscribe: true,
      canPublishData: true,
    },
  });
  const sig = crypto
    .createHmac('sha256', apiSecret)
    .update(`${header}.${payload}`)
    .digest('base64')
    .replace(/=/g, '')
    .replace(/\+/g, '-')
    .replace(/\//g, '_');
  return `${header}.${payload}.${sig}`;
}

router.post('/livekit/token', authMiddleware, generalLimiter, (req, res) => {
  const apiKey = process.env.LIVEKIT_API_KEY || 'APIHb2jotQtbZz5';
  const apiSecret = process.env.LIVEKIT_API_SECRET || '';
  const livekitUrl =
    process.env.LIVEKIT_URL || 'wss://ghost-chat-9ek9qk4e.livekit.cloud';

  if (!apiSecret) {
    return res.status(503).json({
      success: false,
      error: 'LIVEKIT_API_SECRET sunucuda tanımlı değil.',
    });
  }

  const room = String(req.body?.room || '').trim().slice(0, 128);
  const participantName = String(
    req.body?.name || req.user?.name || req.user?.uid || 'ghost'
  )
    .trim()
    .slice(0, 64);

  if (!room) {
    return res.status(400).json({ success: false, error: 'Oda adı gerekli.' });
  }

  const token = signLiveKitJwt({
    apiKey,
    apiSecret,
    identity: req.user.uid,
    name: participantName,
    room,
  });

  return res.json({
    success: true,
    url: livekitUrl,
    token,
    room,
    identity: req.user.uid,
  });
});

router.get('/turn/credentials', authMiddleware, generalLimiter, async (req, res) => {
  try {
    const cfTokenId = (process.env.CLOUDFLARE_TURN_TOKEN_ID || '').trim();
    const cfApiToken = (process.env.CLOUDFLARE_TURN_API_TOKEN || '').trim();
    if (cfTokenId && cfApiToken) {
      const cfResp = await fetch(
        `https://rtc.live.cloudflare.com/v1/turn/keys/${encodeURIComponent(cfTokenId)}/credentials/generate-ice-servers`,
        {
          method: 'POST',
          headers: {
            Authorization: `Bearer ${cfApiToken}`,
            'Content-Type': 'application/json',
          },
          body: JSON.stringify({ ttl: 3600 }),
          signal: AbortSignal.timeout(6000),
        }
      );
      if (cfResp.ok) {
        const data = await cfResp.json();
        const iceServers = Array.isArray(data?.iceServers) ? data.iceServers : [];
        if (iceServers.length > 0) {
          return res.json({ success: true, provider: 'cloudflare', iceServers });
        }
      }
    }

    const meteredDomain = (process.env.METERED_DOMAIN || '').trim();
    const meteredApiKey = (process.env.METERED_API_KEY || '').trim();
    if (meteredDomain && meteredApiKey) {
      const mResp = await fetch(
        `https://${encodeURIComponent(meteredDomain)}/api/v1/turn/credentials?apiKey=${encodeURIComponent(meteredApiKey)}`,
        { signal: AbortSignal.timeout(6000) }
      );
      if (mResp.ok) {
        const iceServers = await mResp.json();
        if (Array.isArray(iceServers) && iceServers.length > 0) {
          return res.json({ success: true, provider: 'metered', iceServers });
        }
      }
    }

    const turnUrl = (process.env.TURN_URL || '').trim();
    if (turnUrl) {
      const turnUsername = (process.env.TURN_USERNAME || '').trim();
      const turnCredential = (process.env.TURN_CREDENTIAL || '').trim();
      const urls = turnUrl.includes('transport=')
        ? [turnUrl]
        : [turnUrl, `${turnUrl}?transport=tcp`];
      const serverEntry = {
        urls,
        ...(turnUsername ? { username: turnUsername } : {}),
        ...(turnCredential ? { credential: turnCredential } : {}),
      };
      return res.json({
        success: true,
        provider: 'static',
        iceServers: [serverEntry],
      });
    }

    return res.status(503).json({
      success: false,
      error: 'TURN sunucusu yapılandırılmamış (LiveKit SFU fallback aktif).',
    });
  } catch (error) {
    console.error('❌ TURN credential error:', error.message);
    return res.status(502).json({
      success: false,
      error: 'TURN kimlik bilgileri alınamadı.',
    });
  }
});

module.exports = {
  router,
  signLiveKitJwt,
};
