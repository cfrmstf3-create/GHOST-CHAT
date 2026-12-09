/**
 * GHOST GUARD — OWASP Top 10 Birleşik Kalkanı:
 *   1. SQL Injection, XSS & Path Traversal WAF (OWASP CRS kuralları)
 *   2. Session Hijacking Koruması (Token/Fingerprint bağlama + anlık oturum iptali)
 *   3. Broken Access Control / IDOR Koruması (Casbin RBAC + kaynak sahipliği denetimi)
 */

const crypto = require('crypto');
const path = require('path');
const { newEnforcer } = require('casbin');
const metrics = require('../infra/prometheusMetrics');

// OWASP CRS tabanlı SQLi, XSS ve Path Traversal kalıpları
const WAF_RULES = [
  {
    id: 'SQLI_UNION_SELECT',
    category: 'SQL Injection',
    pattern: /\bunion\s+(?:all\s+)?select\b/i,
  },
  {
    id: 'SQLI_TAUTOLOGY',
    category: 'SQL Injection',
    pattern: /(?:'|")\s*(?:or|and)\s+(?:'?\d+'?\s*=\s*'?\d+'?|true)\b/i,
  },
  {
    id: 'SQLI_STACKED_DDL',
    category: 'SQL Injection',
    pattern: /;\s*(?:drop|truncate|alter|exec|execute|xp_cmdshell|waitfor\s+delay|pg_sleep)\b/i,
  },
  {
    id: 'XSS_SCRIPT_TAG',
    category: 'XSS',
    pattern: /<\s*script\b|javascript\s*:|on(?:error|load|click|mouseover)\s*=/i,
  },
  {
    id: 'PATH_TRAVERSAL',
    category: 'Path Traversal',
    pattern: /(?:\.\.[\\/]|%2e%2e(?:%2f|%5c|\/|\\))/i,
  },
];

function collectStrings(value, out = [], depth = 0) {
  if (depth > 5 || value == null) return out;
  if (typeof value === 'string') {
    // Base64 medya alanlarını atla (yanlış pozitif önleme)
    if (value.length <= 8000) out.push(value);
    return out;
  }
  if (Array.isArray(value)) {
    for (const item of value.slice(0, 50)) collectStrings(item, out, depth + 1);
    return out;
  }
  if (typeof value === 'object') {
    for (const [k, v] of Object.entries(value)) {
      if (k === 'imageBase64' || k === 'fileBase64' || k === 'sdp') continue;
      collectStrings(v, out, depth + 1);
    }
  }
  return out;
}

function inspectForWafThreat(req) {
  const targets = [
    req.originalUrl || '',
    ...collectStrings(req.query),
    ...collectStrings(req.params),
    ...collectStrings(req.body),
  ];
  for (const text of targets) {
    for (const rule of WAF_RULES) {
      if (rule.pattern.test(text)) {
        return rule;
      }
    }
  }
  return null;
}

function owaspWafMiddleware(req, res, next) {
  const hit = inspectForWafThreat(req);
  if (hit) {
    metrics.recordModeration('block', `waf-${hit.id.toLowerCase()}`);
    return res.status(403).json({
      success: false,
      error: `GHOST GUARD WAF saldırıyı engelledi (${hit.category}: ${hit.id}).`,
      ruleId: hit.id,
    });
  }
  return next();
}

// ── Session Hijacking Koruması (Fingerprint Binding + Revocation) ──
const activeSessionBindings = new Map(); // tokenHash -> { uid, uaHash, boundAt }
const revokedUids = new Set();

function hashStr(v) {
  return crypto.createHash('sha256').update(String(v || '')).digest('hex').slice(0, 24);
}

function revokeUserSessions(uid) {
  if (uid) revokedUids.add(String(uid));
}

function clearRevokedUser(uid) {
  if (uid) revokedUids.delete(String(uid));
}

function verifySessionBinding({ token, uid, userAgent }) {
  if (revokedUids.has(String(uid))) {
    return { ok: false, reason: 'Oturum güvenlik nedeniyle iptal edildi.' };
  }
  const tokenHash = hashStr(token);
  const uaHash = hashStr(userAgent || 'unknown');
  const existing = activeSessionBindings.get(tokenHash);
  if (existing && existing.uaHash !== uaHash) {
    metrics.recordModeration('block', 'session-hijack');
    return {
      ok: false,
      reason: 'GHOST GUARD oturum çalma (Session Hijacking) şüphesi tespit etti.',
    };
  }
  if (!existing) {
    if (activeSessionBindings.size > 5000) activeSessionBindings.clear();
    activeSessionBindings.set(tokenHash, { uid: String(uid), uaHash, boundAt: Date.now() });
  }
  return { ok: true };
}

// ── Broken Access Control / IDOR Koruması (Casbin RBAC) ──
let _enforcerPromise = null;

function getCasbinEnforcer() {
  if (!_enforcerPromise) {
    const modelPath = path.join(__dirname, '..', 'security', 'casbin_model.conf');
    const policyPath = path.join(__dirname, '..', 'security', 'casbin_policy.csv');
    _enforcerPromise = newEnforcer(modelPath, policyPath);
  }
  return _enforcerPromise;
}

async function checkAccessControl({ role = 'user', resource, action = 'GET', actorUid, ownerUid }) {
  const enforcer = await getCasbinEnforcer();
  const allowedByRole = await enforcer.enforce(String(role), String(resource), String(action).toUpperCase());
  if (!allowedByRole) {
    metrics.recordModeration('block', 'casbin-rbac');
    return { allowed: false, reason: 'Yetkisiz erişim (Broken Access Control engellendi).' };
  }
  // IDOR kontrolü: Admin/Founder değilse başka kullanıcının kaynağına yazamaz
  if (
    ownerUid &&
    actorUid &&
    String(ownerUid) !== String(actorUid) &&
    role !== 'admin' &&
    role !== 'founder'
  ) {
    metrics.recordModeration('block', 'idor-guard');
    return { allowed: false, reason: 'IDOR engellendi: Yalnızca kendi kaynağınızda işlem yapabilirsiniz.' };
  }
  return { allowed: true };
}

module.exports = {
  owaspWafMiddleware,
  inspectForWafThreat,
  verifySessionBinding,
  revokeUserSessions,
  clearRevokedUser,
  checkAccessControl,
};
