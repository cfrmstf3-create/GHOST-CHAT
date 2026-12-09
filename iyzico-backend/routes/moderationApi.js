/**
 * Ghost Chat - Yapay Zeka Destekli Aktif İçerik Moderasyon API (/api/moderation/*)
 *
 * Metin/bağlantı risk skorunu MSSQL dbo.reports tablosundaki topluluk
 * rapor geçmişiyle birleştirerek (spam, şiddet, kripto dolandırıcılığı,
 * sahte doğrulama botu) aksiyon üretir.
 */

const express = require('express');
const authMiddleware = require('../middleware/authMiddleware');
const { generalLimiter } = require('../middleware/rateLimiters');
const { isMssqlConfigured, getPool, loadDriver } = require('../db/mssqlClient');
const metrics = require('../infra/prometheusMetrics');
const threatIntel = require('../security/ghostGuardThreatIntel');

const router = express.Router();

function resolvePythonMlBase() {
  const raw = String(process.env.PYTHON_ML_URL || '').trim().replace(/\/+$/, '');
  if (!raw) return '';
  return /^https?:\/\//i.test(raw) ? raw : `http://${raw}`;
}

async function scoreWithPythonMl(text) {
  const base = resolvePythonMlBase();
  if (!base) return null;
  try {
    const res = await fetch(`${base}/v1/moderate`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ text }),
      signal: AbortSignal.timeout(1500),
    });
    if (!res.ok) return null;
    return await res.json();
  } catch (_) {
    return null;
  }
}

const PATTERNS = {
  cryptoScam: [
    /\b(seed\s*phrase|mnemonic|12\s*kelime|24\s*kelime|private\s*key|wallet\s*connect|airdrop\s*claim|usdt\s*katla)\b/i,
  ],
  phishingBot: [
    /\b(doğrulama\s*botu|verify\s*bot|hesabın\s*kapatılacak|sms\s*kodunu|şifreni\s*doğrula)\b/i,
  ],
  violence: [
    /\b(öldüreceğim|öldürürüm|bomba\s*yap|silah\s*satışı|mass\s*shooting|terror\s*attack)\b/i,
  ],
  maliciousLink: [
    /(grabify\.link|iplogger\.|airdrop-claim|wallet-connect-auth|crypto-verify|ghost-verify|telegram-verify)/i,
  ],
};

function scoreText(text) {
  const clean = String(text || '').trim();
  if (!clean) return { score: 0, categories: [], reasons: [] };
  const categories = [];
  const reasons = [];
  let maxScore = 0;

  if (PATTERNS.maliciousLink.some((r) => r.test(clean))) {
    categories.push('maliciousLink');
    reasons.push('Şüpheli / oltalama bağlantısı tespit edildi');
    maxScore = Math.max(maxScore, 0.85);
  }
  if (PATTERNS.cryptoScam.some((r) => r.test(clean))) {
    categories.push('cryptoScam');
    reasons.push('Kripto para veya cüzdan dolandırıcılığı kalıbı');
    maxScore = Math.max(maxScore, 0.72);
  }
  if (PATTERNS.phishingBot.some((r) => r.test(clean))) {
    categories.push('phishingBot');
    reasons.push('Sahte doğrulama botu girişimi');
    maxScore = Math.max(maxScore, 0.70);
  }
  if (PATTERNS.violence.some((r) => r.test(clean))) {
    categories.push('violence');
    reasons.push('Şiddet veya tehdit içeriği');
    maxScore = Math.max(maxScore, 0.90);
  }

  return { score: maxScore, categories, reasons };
}

router.post('/analyze', authMiddleware, generalLimiter, async (req, res) => {
  try {
    const text = String(req.body?.text || '').slice(0, 4000);
    const targetId = String(req.body?.targetId || '').trim().slice(0, 128);
    const base = scoreText(text);
    const mlResult = await scoreWithPythonMl(text);
    const mlScore = mlResult ? Number(mlResult.risk_score || 0) : 0;
    const engine = mlResult ? 'python-ml+node' : 'node-heuristic';

    let reportCount = 0;
    if (targetId && isMssqlConfigured()) {
      try {
        const pool = await getPool();
        const sql = loadDriver();
        const r = await pool
          .request()
          .input('target_id', sql.NVarChar(128), targetId)
          .query(`
            SELECT COUNT(*) AS cnt
            FROM dbo.reports
            WHERE status = N'open' AND (target_uid = @target_id OR target_id = @target_id)
          `);
        reportCount = Number(r.recordset[0]?.cnt || 0);
      } catch (_) {}
    }

    const reportBoost = Math.min(0.36, reportCount * 0.12);
    const totalScore = Math.min(1.0, Math.max(base.score, mlScore) + reportBoost);
    const action =
      totalScore >= 0.78
        ? 'block'
        : totalScore >= 0.50
          ? 'blur'
          : totalScore >= 0.32
            ? 'warn'
            : 'allow';

    metrics.recordModeration(action, engine);

    return res.json({
      success: true,
      engine,
      riskScore: Number(totalScore.toFixed(2)),
      action,
      categories: Array.from(new Set([...base.categories, ...(mlResult?.categories || [])])),
      reasons: Array.from(new Set([...base.reasons, ...(mlResult?.reasons || [])])),
      reportCount,
    });
  } catch (err) {
    console.error('❌ Moderation analyze error:', err.message);
    return res.status(500).json({ success: false, error: 'Moderasyon analizi başarısız.' });
  }
});

async function analyzeImageWithGemini(base64Data, mimeType) {
  const apiKey = String(process.env.GEMINI_API_KEY || '').trim();
  if (!apiKey) return null;
  try {
    const url = `https://generativelanguage.googleapis.com/v1beta/models/gemini-2.0-flash:generateContent?key=${encodeURIComponent(apiKey)}`;
    const prompt =
      'You are GHOST GUARD, a strict content safety classifier. Inspect this image for: ' +
      '(1) explicit nudity/pornography/sexual acts (NSFW), ' +
      '(2) extreme gore, heavy blood, execution, beheading, mutilation, or graphic violence. ' +
      'Respond ONLY with compact JSON: {"blocked":true|false,"category":"NSFW / Müstehcen"|"Kanlı / İnfaz / Şiddet (Gore)"|"Güvenli","confidence":0.0-1.0,"reason":"short Turkish explanation"}';
    const res = await fetch(url, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        contents: [
          {
            parts: [
              { text: prompt },
              { inline_data: { mime_type: mimeType || 'image/jpeg', data: base64Data } },
            ],
          },
        ],
        generationConfig: { temperature: 0, maxOutputTokens: 160 },
      }),
      signal: AbortSignal.timeout(4500),
    });
    if (!res.ok) return null;
    const json = await res.json();
    const raw = json?.candidates?.[0]?.content?.parts?.[0]?.text || '';
    const match = raw.match(/\{[\s\S]*\}/);
    if (!match) return null;
    const parsed = JSON.parse(match[0]);
    return {
      provider: 'gemini-2.0-flash',
      blocked: Boolean(parsed.blocked),
      category: String(parsed.category || (parsed.blocked ? 'NSFW / Şiddet' : 'Güvenli')),
      confidence: Number(parsed.confidence || (parsed.blocked ? 0.92 : 0.05)),
      reason: String(parsed.reason || 'Ghost Guard AI görseli değerlendirdi.'),
    };
  } catch (_) {
    return null;
  }
}

async function analyzeImageWithOpenAi(base64Data, mimeType) {
  const apiKey = String(process.env.OPENAI_API_KEY || '').trim();
  if (!apiKey) return null;
  try {
    const res = await fetch('https://api.openai.com/v1/moderations', {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        Authorization: `Bearer ${apiKey}`,
      },
      body: JSON.stringify({
        model: 'omni-moderation-latest',
        input: [
          {
            type: 'image_url',
            image_url: { url: `data:${mimeType || 'image/jpeg'};base64,${base64Data}` },
          },
        ],
      }),
      signal: AbortSignal.timeout(4500),
    });
    if (!res.ok) return null;
    const json = await res.json();
    const r = json?.results?.[0];
    if (!r) return null;
    const cats = r.categories || {};
    const scores = r.category_scores || {};
    const isGore = Boolean(cats['violence/graphic'] || (scores['violence/graphic'] || 0) >= 0.45);
    const isNsfw = Boolean(
      cats.sexual ||
        cats['sexual/minors'] ||
        (scores.sexual || 0) >= 0.55 ||
        (scores['sexual/minors'] || 0) >= 0.2
    );
    const blocked = isGore || isNsfw;
    return {
      provider: 'openai-omni-moderation',
      blocked,
      category: isGore
        ? 'Kanlı / İnfaz / Şiddet (Gore)'
        : isNsfw
          ? 'Müstehcen / NSFW'
          : 'Güvenli',
      confidence: Number(
        Math.max(
          scores['violence/graphic'] || 0,
          scores.sexual || 0,
          scores['sexual/minors'] || 0
        ).toFixed(2)
      ),
      reason: isGore
        ? 'Ghost Guard AI kanlı/şiddet içeren (gore) görseli engelledi.'
        : isNsfw
          ? 'Ghost Guard AI müstehcen (NSFW) görseli engelledi.'
          : 'Görsel güvenli.',
    };
  } catch (_) {
    return null;
  }
}

async function analyzeImageWithPythonMl(base64Data) {
  const base = resolvePythonMlBase();
  if (!base) return null;
  try {
    const res = await fetch(`${base}/v1/moderate/image`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ image_b64: base64Data }),
      signal: AbortSignal.timeout(3500),
    });
    if (!res.ok) return null;
    return await res.json();
  } catch (_) {
    return null;
  }
}

router.post('/analyze-media', generalLimiter, async (req, res) => {
  try {
    const base64 = String(req.body?.imageBase64 || '').trim();
    const mimeType = String(req.body?.mimeType || 'image/jpeg').trim();
    if (!base64 || base64.length > 500000) {
      return res.status(400).json({ success: false, error: 'Geçersiz görsel verisi.' });
    }

    const aiResult =
      (await analyzeImageWithPythonMl(base64)) ||
      (await analyzeImageWithGemini(base64, mimeType)) ||
      (await analyzeImageWithOpenAi(base64, mimeType));

    if (!aiResult) {
      return res.json({
        success: true,
        provider: 'local-fallback',
        blocked: false,
        category: 'Güvenli',
        confidence: 0,
        reason: 'Bulut AI anahtarı tanımlı değil; cihaz içi Ghost Guard kullanıldı.',
      });
    }

    metrics.recordModeration(aiResult.blocked ? 'block' : 'allow', aiResult.provider);
    return res.json({ success: true, ...aiResult });
  } catch (err) {
    console.error('❌ Media AI moderation error:', err.message);
    return res.status(500).json({ success: false, error: 'Görsel AI analizi başarısız.' });
  }
});

router.get('/threat-intel/stats', (_req, res) => {
  return res.json({ success: true, ...threatIntel.getStats() });
});

router.post('/scan-url', generalLimiter, (req, res) => {
  const url = String(req.body?.url || '').trim();
  const verdict = threatIntel.scanUrlForPhishing(url);
  if (verdict.blocked) metrics.recordModeration('block', verdict.source);
  return res.json({ success: true, ...verdict });
});

router.post('/scan-file', generalLimiter, (req, res) => {
  const b64 = String(req.body?.fileBase64 || '').trim();
  const fileName = String(req.body?.fileName || '').trim();
  if (!b64 || b64.length > 1500000) {
    return res.status(400).json({ success: false, error: 'Geçersiz dosya verisi.' });
  }
  const buf = Buffer.from(b64, 'base64');
  const verdict = threatIntel.scanBufferForRat(buf, fileName);
  if (verdict.blocked) metrics.recordModeration('block', verdict.source);
  return res.json({ success: true, ...verdict });
});

module.exports = {
  router,
  scoreText,
  analyzeImageWithGemini,
  analyzeImageWithOpenAi,
};
