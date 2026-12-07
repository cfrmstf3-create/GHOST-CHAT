import { applyGameAction, createGameState, publicGameView } from './generated/server_games_engine.js';

const FIREBASE_CERTS_URL =
  'https://www.googleapis.com/service_accounts/v1/jwk/securetoken@system.gserviceaccount.com';
const MAX_BODY_BYTES = 8192;
const TOKEN_TTL_SECONDS = 3600;
const ADMIN_BOOTSTRAP_EMAILS = new Set([
  'cfrmstf@gmail.com',
  'cfrmstf3@gmail.com',
]);

class HttpError extends Error {
  constructor(status, code) {
    super(code);
    this.status = status;
    this.code = code;
  }
}

const base64UrlEncode = (value) => {
  const bytes = typeof value === 'string' ? new TextEncoder().encode(value) : value;
  let binary = '';
  for (const byte of bytes) binary += String.fromCharCode(byte);
  return btoa(binary).replace(/=/g, '').replace(/\+/g, '-').replace(/\//g, '_');
};

const base64UrlDecodeBytes = (value) => {
  const normalized = value.replace(/-/g, '+').replace(/_/g, '/');
  const binary = atob(normalized + '='.repeat((4 - normalized.length % 4) % 4));
  return Uint8Array.from(binary, (char) => char.charCodeAt(0));
};

const decodeJsonSegment = (value) => {
  try {
    return JSON.parse(new TextDecoder().decode(base64UrlDecodeBytes(value)));
  } catch {
    throw new HttpError(401, 'unauthenticated');
  }
};

const getFirebaseKeys = async (fetchImpl, cache, forceRefresh = false) => {
  const cacheKey = new Request(FIREBASE_CERTS_URL);
  if (forceRefresh && cache) {
    try { await cache.delete(cacheKey); } catch { /* Fall back to the fetched response. */ }
  }
  let response = cache ? await cache.match(cacheKey) : null;
  const fromCache = Boolean(response);
  if (!fromCache) {
    response = await fetchImpl(FIREBASE_CERTS_URL, {
      headers: { Accept: 'application/json' },
    });
  }
  if (!response.ok) throw new HttpError(503, 'auth-key-service-unavailable');
  if (cache && !fromCache) {
    try { await cache.put(cacheKey, response.clone()); } catch { /* Key verification can continue uncached. */ }
  }
  const body = await response.json();
  if (!Array.isArray(body.keys)) throw new HttpError(503, 'auth-key-service-invalid-response');
  return body.keys;
};

export const verifyFirebaseIdToken = async (token, projectId, fetchImpl = fetch, cache = globalThis.caches?.default) => {
  if (typeof token !== 'string' || token.length > 10000) {
    throw new HttpError(401, 'unauthenticated');
  }
  const parts = token.split('.');
  if (parts.length !== 3) throw new HttpError(401, 'unauthenticated');
  const header = decodeJsonSegment(parts[0]);
  const claims = decodeJsonSegment(parts[1]);
  if (header.alg !== 'RS256' || typeof header.kid !== 'string') {
    throw new HttpError(401, 'unauthenticated');
  }

  const now = Math.floor(Date.now() / 1000);
  if (
    claims.aud !== projectId ||
    claims.iss !== `https://securetoken.google.com/${projectId}` ||
    typeof claims.sub !== 'string' ||
    !claims.sub ||
    claims.sub.length > 128 ||
    !Number.isInteger(claims.exp) || claims.exp <= now ||
    !Number.isInteger(claims.iat) || claims.iat > now ||
    !Number.isInteger(claims.auth_time) || claims.auth_time > now
  ) {
    throw new HttpError(401, 'unauthenticated');
  }

  let keys = await getFirebaseKeys(fetchImpl, cache);
  let jwk = keys.find((key) => key.kid === header.kid && key.alg === 'RS256');
  if (!jwk) {
    keys = await getFirebaseKeys(fetchImpl, cache, true);
    jwk = keys.find((key) => key.kid === header.kid && key.alg === 'RS256');
  }
  if (!jwk) throw new HttpError(401, 'unauthenticated');

  let valid = false;
  try {
    const publicKey = await crypto.subtle.importKey(
      'jwk',
      jwk,
      { name: 'RSASSA-PKCS1-v1_5', hash: 'SHA-256' },
      false,
      ['verify'],
    );
    valid = await crypto.subtle.verify(
      'RSASSA-PKCS1-v1_5',
      publicKey,
      base64UrlDecodeBytes(parts[2]),
      new TextEncoder().encode(`${parts[0]}.${parts[1]}`),
    );
  } catch {
    throw new HttpError(401, 'unauthenticated');
  }
  if (!valid) throw new HttpError(401, 'unauthenticated');
  return claims;
};

const getFirestoreDoc = async (collection, id, idToken, projectId, fetchImpl) => {
  const url = `https://firestore.googleapis.com/v1/projects/${encodeURIComponent(projectId)}/databases/(default)/documents/${collection}/${encodeURIComponent(id)}`;
  const response = await fetchImpl(url, {
    headers: { Authorization: `Bearer ${idToken}` },
  });
  if (response.status === 404) return null;
  if (response.status === 401 || response.status === 403) {
    throw new HttpError(403, 'permission-denied');
  }
  if (!response.ok) throw new HttpError(503, 'firestore-unavailable');
  return response.json();
};

const stringField = (doc, field) => doc?.fields?.[field]?.stringValue || '';
const stringArrayField = (doc, field) => {
  const values = doc?.fields?.[field]?.arrayValue?.values || [];
  return values.map((entry) => entry.stringValue).filter((value) => typeof value === 'string');
};

const isAdmin = (claims) => {
  if (claims.admin === true || claims.role === 'admin') return true;
  const email = typeof claims.email === 'string' ? claims.email.trim().toLowerCase() : '';
  return claims.email_verified === true && ADMIN_BOOTSTRAP_EMAILS.has(email);
};

const verifyRoomAccess = async (room, claims, idToken, projectId, fetchImpl) => {
  const uid = claims.sub;
  if (room.startsWith('call_')) {
    const callId = room.slice('call_'.length);
    if (!callId) throw new HttpError(400, 'invalid-argument');
    const call = await getFirestoreDoc('calls', callId, idToken, projectId, fetchImpl);
    if (!call) throw new HttpError(404, 'not-found');
    if (stringField(call, 'callerUid') !== uid && stringField(call, 'receiverUid') !== uid) {
      throw new HttpError(403, 'permission-denied');
    }
    return;
  }

  const channel = await getFirestoreDoc('channels', room, idToken, projectId, fetchImpl);
  if (!channel) throw new HttpError(404, 'not-found');
  const serverId = stringField(channel, 'serverId');
  if (!serverId) throw new HttpError(403, 'permission-denied');
  const world = stringField(channel, 'world').trim();
  if (world && !isAdmin(claims)) throw new HttpError(403, 'permission-denied');

  const server = await getFirestoreDoc('servers', serverId, idToken, projectId, fetchImpl);
  if (!server) throw new HttpError(404, 'not-found');
  if (stringArrayField(server, 'bannedIds').includes(uid)) {
    throw new HttpError(403, 'permission-denied');
  }
  if (stringField(server, 'ownerId') === uid || isAdmin(claims)) return;

  const member = await getFirestoreDoc(
    'server_members',
    `${serverId}_${uid}`,
    idToken,
    projectId,
    fetchImpl,
  );
  if (!member) throw new HttpError(403, 'permission-denied');
};

const verifyServerMembership = async (serverId, claims, idToken, projectId, fetchImpl) => {
  if (!/^[a-zA-Z0-9_-]{1,128}$/.test(serverId)) throw new HttpError(400, 'invalid-argument');
  const server = await getFirestoreDoc('servers', serverId, idToken, projectId, fetchImpl);
  if (!server) throw new HttpError(404, 'not-found');
  const uid = claims.sub;
  if (stringArrayField(server, 'bannedIds').includes(uid)) throw new HttpError(403, 'permission-denied');
  if (stringField(server, 'ownerId') === uid || isAdmin(claims)) return;
  const member = await getFirestoreDoc('server_members', `${serverId}_${uid}`, idToken, projectId, fetchImpl);
  if (!member) throw new HttpError(403, 'permission-denied');
};

const handleGameRequest = async (body, claims, env) => {
  const serverId = typeof body.serverId === 'string' ? body.serverId.trim() : '';
  const action = typeof body.action === 'string' ? body.action : '';
  if (!/^[a-zA-Z0-9_-]{1,128}$/.test(serverId) || !['list', 'create', 'join', 'leave', 'start', 'get', 'move', 'cancel'].includes(action)) {
    throw new HttpError(400, 'invalid-argument');
  }
  if (!env.GAME_ROOMS) throw new HttpError(503, 'service-not-configured');
  const id = env.GAME_ROOMS.idFromName(serverId);
  const stub = env.GAME_ROOMS.get(id);
  const response = await stub.fetch('https://game-room.internal/action', {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ ...body, action, uid: claims.sub }),
  });
  const data = await response.json();
  if (!response.ok) throw new HttpError(response.status, data.error || 'internal');
  return data;
};

const createLiveKitToken = async (claims, room, name, env) => {
  const now = Math.floor(Date.now() / 1000);
  const header = base64UrlEncode(JSON.stringify({ alg: 'HS256', typ: 'JWT' }));
  const payload = base64UrlEncode(JSON.stringify({
    iss: env.LIVEKIT_API_KEY,
    sub: claims.sub,
    jti: claims.sub,
    iat: now,
    nbf: now,
    exp: now + TOKEN_TTL_SECONDS,
    video: {
      roomJoin: true,
      room,
      canPublish: true,
      canSubscribe: true,
      canPublishData: true,
    },
    ...(name ? { name: name.slice(0, 80) } : {}),
  }));
  const signingInput = `${header}.${payload}`;
  const key = await crypto.subtle.importKey(
    'raw',
    new TextEncoder().encode(env.LIVEKIT_API_SECRET),
    { name: 'HMAC', hash: 'SHA-256' },
    false,
    ['sign'],
  );
  const signature = await crypto.subtle.sign(
    'HMAC',
    key,
    new TextEncoder().encode(signingInput),
  );
  return `${signingInput}.${base64UrlEncode(new Uint8Array(signature))}`;
};

const corsHeaders = (request, env) => {
  const origin = request.headers.get('Origin');
  if (!origin) return {};
  const allowed = String(env.ALLOWED_ORIGINS || '')
    .split(',')
    .map((value) => value.trim())
    .filter(Boolean);
  if (!allowed.includes(origin)) throw new HttpError(403, 'origin-not-allowed');
  return {
    'Access-Control-Allow-Origin': origin,
    'Access-Control-Allow-Methods': 'POST, OPTIONS',
    'Access-Control-Allow-Headers': 'Authorization, Content-Type',
    'Access-Control-Max-Age': '600',
    Vary: 'Origin',
  };
};

const jsonResponse = (body, status, headers = {}) => new Response(JSON.stringify(body), {
  status,
  headers: { 'Content-Type': 'application/json; charset=utf-8', ...headers },
});

export const handleRequest = async (request, env, fetchImpl = fetch, cache = globalThis.caches?.default) => {
  let cors;
  try {
    cors = corsHeaders(request, env);
  } catch (error) {
    return jsonResponse({ error: error.code }, error.status);
  }
  if (request.method === 'OPTIONS') return new Response(null, { status: 204, headers: cors });
  if (request.method !== 'POST') {
    return jsonResponse({ error: 'method-not-allowed' }, 405, cors);
  }

  const authHeader = request.headers.get('Authorization') || '';
  const tokenMatch = /^Bearer\s+(.+)$/i.exec(authHeader.trim());
  if (!tokenMatch) return jsonResponse({ error: 'unauthenticated' }, 401, cors);

  const contentLength = Number(request.headers.get('Content-Length') || 0);
  if (contentLength > MAX_BODY_BYTES) return jsonResponse({ error: 'request-too-large' }, 413, cors);
  let body;
  try {
    const raw = await request.text();
    if (new TextEncoder().encode(raw).byteLength > MAX_BODY_BYTES) {
      return jsonResponse({ error: 'request-too-large' }, 413, cors);
    }
    body = JSON.parse(raw);
  } catch {
    return jsonResponse({ error: 'invalid-argument' }, 400, cors);
  }
  const projectId = String(env.FIREBASE_PROJECT_ID || '').trim();
  if (!projectId) return jsonResponse({ error: 'service-not-configured' }, 503, cors);

  try {
    const claims = await verifyFirebaseIdToken(tokenMatch[1], projectId, fetchImpl, cache);
    if (new URL(request.url).pathname.replace(/\/$/, '') === '/games') {
      const serverId = typeof body?.serverId === 'string' ? body.serverId.trim() : '';
      await verifyServerMembership(serverId, claims, tokenMatch[1], projectId, fetchImpl);
      const result = await handleGameRequest(body, claims, env);
      return jsonResponse(result, 200, cors);
    }
    const room = typeof body?.room === 'string' ? body.room.trim() : '';
    if (!room || room.length > 128 || !/^[a-zA-Z0-9_-]+$/.test(room)) {
      throw new HttpError(400, 'invalid-argument');
    }
    const liveKitUrl = String(env.LIVEKIT_URL || '').trim();
    const apiKey = String(env.LIVEKIT_API_KEY || '').trim();
    const apiSecret = String(env.LIVEKIT_API_SECRET || '').trim();
    if (!liveKitUrl || !apiKey || !apiSecret) throw new HttpError(503, 'service-not-configured');
    await verifyRoomAccess(room, claims, tokenMatch[1], projectId, fetchImpl);
    const name = typeof body.name === 'string' ? body.name.trim() : '';
    const token = await createLiveKitToken(claims, room, name, {
      LIVEKIT_API_KEY: apiKey,
      LIVEKIT_API_SECRET: apiSecret,
    });
    return jsonResponse({ token, url: liveKitUrl, room, identity: claims.sub }, 200, cors);
  } catch (error) {
    const status = error instanceof HttpError ? error.status : 500;
    const code = error instanceof HttpError ? error.code : 'internal';
    return jsonResponse({ error: code }, status, cors);
  }
};

export class GameRoom {
  constructor(ctx) {
    this.ctx = ctx;
    this.sql = ctx.storage.sql;
    this.sql.exec(`CREATE TABLE IF NOT EXISTS game_events (
      id TEXT PRIMARY KEY,
      event_json TEXT NOT NULL,
      state_json TEXT,
      updated_at INTEGER NOT NULL
    )`);
  }

  _row(id) {
    return this.sql.exec('SELECT event_json, state_json FROM game_events WHERE id = ?', id).toArray()[0] || null;
  }

  _save(event, state = null) {
    this.sql.exec(
      'INSERT INTO game_events (id, event_json, state_json, updated_at) VALUES (?, ?, ?, ?) ON CONFLICT(id) DO UPDATE SET event_json=excluded.event_json, state_json=excluded.state_json, updated_at=excluded.updated_at',
      event.id, JSON.stringify(event), state ? JSON.stringify(state) : null, Date.now(),
    );
  }

  async fetch(request) {
    try {
      const { action, uid, ...input } = await request.json();
      if (action === 'list') {
        const rows = this.sql.exec("SELECT event_json FROM game_events ORDER BY updated_at DESC LIMIT 50").toArray();
        return Response.json({ events: rows.map((row) => JSON.parse(row.event_json)).filter((event) => ['open', 'playing'].includes(event.status)) });
      }
      const eventId = typeof input.eventId === 'string' ? input.eventId : '';
      if (!/^[a-zA-Z0-9_-]{1,128}$/.test(eventId)) throw new HttpError(400, 'invalid-argument');
      if (action === 'create') {
        const game = input.game;
        if (!['okey_classic', 'okey_101', 'tavla'].includes(game) || typeof input.title !== 'string' || !input.title.trim() || input.title.length > 80) throw new HttpError(400, 'invalid-argument');
        const event = {
          id: eventId, serverId: input.serverId, game, title: input.title.trim(),
          hostUid: uid, hostName: String(input.hostName || 'Oyuncu').trim().slice(0, 40),
          startsAt: input.startsAt || new Date().toISOString(), playerUids: [uid],
          status: 'open', turnUid: null, winnerUid: null, lastAction: '',
        };
        if (this._row(eventId)) throw new HttpError(409, 'already-exists');
        this._save(event);
        return Response.json({ event });
      }
      const row = this._row(eventId);
      if (!row) throw new HttpError(404, 'not-found');
      const event = JSON.parse(row.event_json);
      let state = row.state_json ? JSON.parse(row.state_json) : null;
      if (action === 'join' || action === 'leave') {
        if (event.status !== 'open') throw new HttpError(409, 'failed-precondition');
        const players = new Set(event.playerUids);
        if (action === 'join') {
          if (!players.has(uid) && players.size >= (event.game === 'tavla' ? 2 : 4)) throw new HttpError(409, 'resource-exhausted');
          players.add(uid);
        } else {
          if (uid === event.hostUid) throw new HttpError(403, 'failed-precondition');
          players.delete(uid);
        }
        event.playerUids = [...players];
        this._save(event);
        return Response.json({ event });
      }
      if (action === 'cancel') {
        if (uid !== event.hostUid || event.status !== 'open') throw new HttpError(403, 'permission-denied');
        event.status = 'cancelled'; this._save(event); return Response.json({ event });
      }
      if (action === 'start') {
        if (uid !== event.hostUid || event.status !== 'open' || event.playerUids.length !== (event.game === 'tavla' ? 2 : 4)) throw new HttpError(409, 'failed-precondition');
        state = createGameState(event.game, event.playerUids);
        event.status = 'playing'; event.turnUid = state.players[state.turnIndex];
        event.lastAction = state.lastAction || 'Oyun başladı';
        this._save(event, state);
        return Response.json({ ...publicGameView(state, uid), event });
      }
      if (event.status !== 'playing' || !state || !event.playerUids.includes(uid)) throw new HttpError(403, 'failed-precondition');
      if (action === 'get') return Response.json({ ...publicGameView(state, uid), event });
      if (action === 'move') {
        state = applyGameAction(state, uid, input.move);
        event.status = state.status; event.turnUid = state.status === 'finished' ? null : state.players[state.turnIndex];
        event.winnerUid = state.winnerUid || null; event.lastAction = state.lastAction || '';
        this._save(event, state);
        return Response.json({ ...publicGameView(state, uid), event });
      }
      throw new HttpError(400, 'invalid-argument');
    } catch (error) {
      const status = error instanceof HttpError ? error.status : 400;
      const code = error instanceof HttpError ? error.code : (error.message || 'invalid-argument');
      return Response.json({ error: code }, { status });
    }
  }
}

export default {
  fetch(request, env) {
    return handleRequest(request, env);
  },
};
