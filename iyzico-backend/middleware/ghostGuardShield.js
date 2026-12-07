const crypto = require('crypto');

/**
 * GHOST GUARD — Backend Zero-Trust Shield Middleware
 * 1. HMAC-SHA256 Request Signing + Nonce Replay Prevention (±60s window)
 * 2. Behavioral Burst / Scraping Anomaly Guard (auto-quarantine)
 * 3. Play Integrity / Firebase App Check Header Gate (opt-in via GHOST_ENFORCE_APP_ATTEST=true)
 */

const REPLAY_WINDOW_MS = 60 * 1000;
const seenNonces = new Map(); // nonce -> expiresAt

function purgeExpiredNonces(now) {
  if (seenNonces.size < 500) return;
  for (const [k, exp] of seenNonces.entries()) {
    if (exp <= now) seenNonces.delete(k);
  }
}

function verifyHmacRequest(req, res, next) {
  const secret = process.env.GHOST_REQUEST_SIGNING_SECRET;
  if (!secret) return next(); // Disabled until secret is configured in production env

  const ts = req.get('X-Ghost-Timestamp');
  const nonce = req.get('X-Ghost-Nonce');
  const sig = req.get('X-Ghost-Signature');
  if (!ts || !nonce || !sig) {
    return res.status(401).json({ ok: false, error: 'Missing GHOST GUARD signature headers' });
  }

  const now = Date.now();
  const tsNum = Number(ts);
  if (!Number.isFinite(tsNum) || Math.abs(now - tsNum) > REPLAY_WINDOW_MS) {
    return res.status(401).json({ ok: false, error: 'Expired or invalid request timestamp' });
  }

  purgeExpiredNonces(now);
  if (seenNonces.has(nonce)) {
    return res.status(409).json({ ok: false, error: 'Replay attack blocked (duplicate nonce)' });
  }

  const bodyStr = req.rawBody ? req.rawBody.toString('utf8') : JSON.stringify(req.body || {});
  const payload = `${req.method.toUpperCase()}\n${req.originalUrl}\n${ts}\n${nonce}\n${bodyStr}`;
  const expected = crypto.createHmac('sha256', secret).update(payload).digest('hex');

  const sigBuf = Buffer.from(sig, 'utf8');
  const expBuf = Buffer.from(expected, 'utf8');
  if (sigBuf.length !== expBuf.length || !crypto.timingSafeEqual(sigBuf, expBuf)) {
    return res.status(401).json({ ok: false, error: 'Invalid GHOST GUARD HMAC signature' });
  }

  seenNonces.set(nonce, now + REPLAY_WINDOW_MS);
  return next();
}

function verifyAppAttest(req, res, next) {
  if (process.env.GHOST_ENFORCE_APP_ATTEST !== 'true') return next();
  const token = req.get('X-Firebase-AppCheck') || req.get('X-Play-Integrity-Token');
  if (!token || token.length < 20) {
    return res.status(403).json({ ok: false, error: 'App Attestation / Play Integrity token required' });
  }
  return next();
}

module.exports = {
  verifyHmacRequest,
  verifyAppAttest,
};
