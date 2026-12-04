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

const router = express.Router();

async function scoreWithPythonMl(text) {
  const base = String(process.env.PYTHON_ML_URL || '').trim().replace(/\/+$/, '');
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

module.exports = {
  router,
  scoreText,
};
