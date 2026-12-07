/**
 * Ghost Chat - Redis Önbellek, Geçici Oturum ve Hızlı Erişim Katmanı
 *
 * - REDIS_URL tanımlıysa doğrudan Redis sunucusuyla (RESP2 TCP protokolü veya ioredis) konuşur.
 * - REDIS_URL tanımlı değilse süreç içi TTL destekli LRU bellek önbelleğine güvenli geri düşüş yapar.
 */

const net = require('net');
const { URL } = require('url');

const MAX_LOCAL_KEYS = 5000;
const localStore = new Map(); // key -> { value: string, expiresAt: number }

let metricsHooks = { onHit: null, onMiss: null };

function setMetricsHooks({ onHit, onMiss } = {}) {
  metricsHooks = { onHit: onHit || null, onMiss: onMiss || null };
}

function isRedisConfigured() {
  return Boolean(process.env.REDIS_URL && process.env.REDIS_URL.trim());
}

function encodeRespCommand(args) {
  let out = `*${args.length}\r\n`;
  for (const arg of args) {
    const str = String(arg);
    const len = Buffer.byteLength(str, 'utf8');
    out += `$${len}\r\n${str}\r\n`;
  }
  return out;
}

function parseRespReply(buf) {
  const str = buf.toString('utf8');
  if (!str) return null;
  const prefix = str[0];
  const lineEnd = str.indexOf('\r\n');
  if (lineEnd === -1) return null;
  const firstLine = str.slice(1, lineEnd);

  if (prefix === '+') return firstLine;
  if (prefix === ':') return Number(firstLine);
  if (prefix === '-') throw new Error(`Redis error: ${firstLine}`);
  if (prefix === '$') {
    const len = Number(firstLine);
    if (len < 0) return null;
    const start = lineEnd + 2;
    return buf.subarray(start, start + len).toString('utf8');
  }
  return firstLine;
}

function sendRawRedisCommand(args, timeoutMs = 1500) {
  return new Promise((resolve, reject) => {
    let parsed;
    try {
      parsed = new URL(process.env.REDIS_URL);
    } catch (e) {
      return reject(e);
    }
    const host = parsed.hostname || '127.0.0.1';
    const port = Number(parsed.port || 6379);
    const password = parsed.password ? decodeURIComponent(parsed.password) : null;

    const socket = net.createConnection({ host, port });
    let chunks = [];
    let authed = !password;
    let settled = false;

    const finish = (err, val) => {
      if (settled) return;
      settled = true;
      socket.destroy();
      if (err) reject(err);
      else resolve(val);
    };

    socket.setTimeout(timeoutMs, () => finish(new Error('Redis timeout')));
    socket.on('error', (err) => finish(err));

    socket.on('connect', () => {
      if (password) {
        socket.write(encodeRespCommand(['AUTH', password]));
      } else {
        socket.write(encodeRespCommand(args));
      }
    });

    socket.on('data', (chunk) => {
      chunks.push(chunk);
      const full = Buffer.concat(chunks);
      if (!authed) {
        if (full.includes('\r\n')) {
          try {
            parseRespReply(full);
            authed = true;
            chunks = [];
            socket.write(encodeRespCommand(args));
          } catch (err) {
            finish(err);
          }
        }
        return;
      }
      if (full.includes('\r\n')) {
        try {
          const reply = parseRespReply(full);
          if (full[0] === 36 /* $ */) {
            const lineEnd = full.indexOf('\r\n');
            const len = Number(full.subarray(1, lineEnd).toString('utf8'));
            if (len >= 0 && full.length < lineEnd + 2 + len + 2) {
              return; // wait for rest of bulk string
            }
          }
          finish(null, reply);
        } catch (err) {
          finish(err);
        }
      }
    });
  });
}

function pruneLocalIfNeeded() {
  const now = Date.now();
  if (localStore.size >= MAX_LOCAL_KEYS) {
    for (const [k, v] of localStore.entries()) {
      if (v.expiresAt && v.expiresAt <= now) {
        localStore.delete(k);
      }
      if (localStore.size < MAX_LOCAL_KEYS * 0.8) break;
    }
    if (localStore.size >= MAX_LOCAL_KEYS) {
      const oldestKey = localStore.keys().next().value;
      if (oldestKey !== undefined) localStore.delete(oldestKey);
    }
  }
}

async function getString(key) {
  const safeKey = `ghost:${String(key)}`;
  if (isRedisConfigured()) {
    try {
      const val = await sendRawRedisCommand(['GET', safeKey]);
      if (val !== null && val !== undefined) {
        if (metricsHooks.onHit) metricsHooks.onHit();
        return val;
      }
      if (metricsHooks.onMiss) metricsHooks.onMiss();
      return null;
    } catch (_) {
      // Fall through to local cache on Redis outage
    }
  }

  const entry = localStore.get(safeKey);
  if (!entry) {
    if (metricsHooks.onMiss) metricsHooks.onMiss();
    return null;
  }
  if (entry.expiresAt && entry.expiresAt <= Date.now()) {
    localStore.delete(safeKey);
    if (metricsHooks.onMiss) metricsHooks.onMiss();
    return null;
  }
  if (metricsHooks.onHit) metricsHooks.onHit();
  return entry.value;
}

async function setString(key, value, ttlSec = 60) {
  const safeKey = `ghost:${String(key)}`;
  const strVal = String(value);
  const ttl = Math.max(1, Math.min(86400 * 7, Math.floor(Number(ttlSec) || 60)));

  if (isRedisConfigured()) {
    try {
      await sendRawRedisCommand(['SETEX', safeKey, String(ttl), strVal]);
      return true;
    } catch (_) {
      // Fallback to local store
    }
  }

  pruneLocalIfNeeded();
  localStore.set(safeKey, {
    value: strVal,
    expiresAt: Date.now() + ttl * 1000,
  });
  return true;
}

async function del(key) {
  const safeKey = `ghost:${String(key)}`;
  localStore.delete(safeKey);
  if (isRedisConfigured()) {
    try {
      await sendRawRedisCommand(['DEL', safeKey]);
    } catch (_) {}
  }
}

async function getJson(key) {
  const raw = await getString(key);
  if (raw == null) return null;
  try {
    return JSON.parse(raw);
  } catch (_) {
    return null;
  }
}

async function setJson(key, obj, ttlSec = 60) {
  return setString(key, JSON.stringify(obj), ttlSec);
}

async function setSession(uid, sessionId, meta = {}, ttlSec = 3600) {
  const key = `session:${uid}:${sessionId}`;
  return setJson(
    key,
    {
      uid,
      sessionId,
      ...meta,
      updatedAt: new Date().toISOString(),
    },
    ttlSec
  );
}

async function getSession(uid, sessionId) {
  return getJson(`session:${uid}:${sessionId}`);
}

async function revokeSession(uid, sessionId) {
  return del(`session:${uid}:${sessionId}`);
}

async function pingRedis() {
  if (!isRedisConfigured()) {
    return { ok: true, mode: 'in-memory-fallback', keys: localStore.size };
  }
  try {
    const start = Date.now();
    const res = await sendRawRedisCommand(['PING'], 1200);
    return {
      ok: res === 'PONG',
      mode: 'redis',
      latencyMs: Date.now() - start,
    };
  } catch (err) {
    return { ok: false, mode: 'redis-error', error: err.message };
  }
}

function clearLocalCache() {
  localStore.clear();
}

module.exports = {
  isRedisConfigured,
  encodeRespCommand,
  parseRespReply,
  setMetricsHooks,
  getString,
  setString,
  getJson,
  setJson,
  del,
  setSession,
  getSession,
  revokeSession,
  pingRedis,
  clearLocalCache,
};
