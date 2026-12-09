import assert from 'node:assert/strict';
import { generateKeyPairSync, sign } from 'node:crypto';
import { afterEach, test } from 'node:test';
import { GameRoom, handleRequest } from '../src/index.js';

const projectId = 'ghost-chat-ae9f9';
const firebaseKeyPair = generateKeyPairSync('rsa', { modulusLength: 2048 });
const firebaseKid = 'test-firebase-key';
const firebaseJwk = { ...firebaseKeyPair.publicKey.export({ format: 'jwk' }), kid: firebaseKid, alg: 'RS256' };
const liveKitApiKey = 'test-livekit-key';
const liveKitApiSecret = 'test-livekit-secret';

const base64url = (value) => Buffer.from(value).toString('base64url');
const signFirebaseToken = (claims = {}) => {
  const header = base64url(JSON.stringify({ alg: 'RS256', typ: 'JWT', kid: firebaseKid }));
  const payload = base64url(JSON.stringify({
    aud: projectId,
    iss: `https://securetoken.google.com/${projectId}`,
    sub: 'uid_test_123',
    iat: Math.floor(Date.now() / 1000) - 10,
    auth_time: Math.floor(Date.now() / 1000) - 60,
    exp: Math.floor(Date.now() / 1000) + 3600,
    ...claims,
  }));
  const input = `${header}.${payload}`;
  const signature = sign('RSA-SHA256', Buffer.from(input), firebaseKeyPair.privateKey);
  return `${input}.${signature.toString('base64url')}`;
};

const env = {
  FIREBASE_PROJECT_ID: projectId,
  LIVEKIT_URL: 'wss://test.livekit.cloud',
  LIVEKIT_API_KEY: liveKitApiKey,
  LIVEKIT_API_SECRET: liveKitApiSecret,
  ALLOWED_ORIGINS: 'https://ghost-chat-ae9f9.web.app',
};

const firebaseDoc = (fields) => ({
  fields: Object.fromEntries(Object.entries(fields).map(([key, value]) => [key,
    Array.isArray(value)
      ? { arrayValue: { values: value.map((item) => ({ stringValue: item })) } }
      : { stringValue: value },
  ])),
});

const keyCache = new Map();
const cache = {
  async match(request) {
    return keyCache.get(String(request))?.clone() ?? null;
  },
  async put(request, response) {
    keyCache.set(String(request), response.clone());
  },
  async delete(request) {
    return keyCache.delete(String(request));
  },
};

const fakeFetch = async (url, init = {}) => {
  const address = String(url);
  if (address.includes('securetoken@system.gserviceaccount.com')) {
    return Response.json({ keys: [firebaseJwk] }, { headers: { 'Cache-Control': 'public, max-age=300' } });
  }
  if (address.endsWith('/calls/ok')) {
    assert.match(init.headers.Authorization, /^Bearer /);
    return Response.json(firebaseDoc({ callerUid: 'uid_test_123', receiverUid: 'uid_other' }));
  }
  if (address.endsWith('/channels/voice-room')) {
    return Response.json(firebaseDoc({ serverId: 'server1', world: '' }));
  }
  if (address.endsWith('/servers/server1')) {
    return Response.json(firebaseDoc({ ownerId: 'uid_owner', bannedIds: ['uid_banned'] }));
  }
  if (address.endsWith('/server_members/server1_uid_test_123')) {
    return Response.json(firebaseDoc({ userId: 'uid_test_123', serverId: 'server1' }));
  }
  if (address.endsWith('/server_members/server1_uid_not_member')) {
    return new Response(null, { status: 404 });
  }
  if (address.endsWith('/server_members/server1_uid_banned')) {
    return Response.json(firebaseDoc({ userId: 'uid_banned', serverId: 'server1' }));
  }
  return new Response(null, { status: 404 });
};

const makeRequest = (token, options = {}) => new Request('https://worker.example/token', {
  method: options.method || 'POST',
  headers: {
    ...(token ? { Authorization: `Bearer ${token}` } : {}),
    'Content-Type': 'application/json',
    ...(options.origin ? { Origin: options.origin } : {}),
  },
  body: options.method === 'OPTIONS' ? undefined : JSON.stringify(options.body ?? { room: 'call_ok' }),
});
const makeGameRequest = (token, body) => new Request('https://worker.example/games', {
  method: 'POST',
  headers: { Authorization: `Bearer ${token}`, 'Content-Type': 'application/json' },
  body: JSON.stringify(body),
});

class MemorySql {
  rows = new Map();
  exec(query, ...values) {
    if (query.startsWith('SELECT event_json, state_json')) {
      const row = this.rows.get(values[0]);
      return { toArray: () => row ? [{ event_json: row.event_json, state_json: row.state_json }] : [] };
    }
    if (query.startsWith('SELECT event_json FROM')) {
      return { toArray: () => [...this.rows.values()].map((row) => ({ event_json: row.event_json })) };
    }
    if (query.startsWith('INSERT INTO')) {
      this.rows.set(values[0], { event_json: values[1], state_json: values[2], updated_at: values[3] });
    }
    return { toArray: () => [] };
  }
}

const doRequest = (room, data) => room.fetch(new Request('https://game-room.internal/action', {
  method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(data),
}));

afterEach(() => keyCache.clear());

test('rejects requests without Firebase auth', async () => {
  const response = await handleRequest(makeRequest(null), env, fakeFetch, cache);
  assert.equal(response.status, 401);
  assert.deepEqual(await response.json(), { error: 'unauthenticated' });
});

test('rejects invalid Firebase ID token signature', async () => {
  const token = signFirebaseToken();
  const [header, payload, signature] = token.split('.');
  const alteredSignature = `${signature[0] === 'A' ? 'B' : 'A'}${signature.slice(1)}`;
  const altered = `${header}.${payload}.${alteredSignature}`;
  const response = await handleRequest(makeRequest(altered), env, fakeFetch, cache);
  assert.equal(response.status, 401);
});

test('issues a short lived LiveKit token for an authorized call participant', async () => {
  const response = await handleRequest(
    makeRequest(signFirebaseToken(), { origin: 'https://ghost-chat-ae9f9.web.app' }),
    env,
    fakeFetch,
    cache,
  );
  assert.equal(response.status, 200);
  assert.equal(response.headers.get('Access-Control-Allow-Origin'), 'https://ghost-chat-ae9f9.web.app');
  const result = await response.json();
  assert.equal(result.url, env.LIVEKIT_URL);
  assert.equal(result.room, 'call_ok');
  assert.equal(result.identity, 'uid_test_123');
  const [header, payload, signature] = result.token.split('.');
  const signingKey = await crypto.subtle.importKey('raw', new TextEncoder().encode(liveKitApiSecret), { name: 'HMAC', hash: 'SHA-256' }, false, ['verify']);
  assert.equal(await crypto.subtle.verify('HMAC', signingKey, Buffer.from(signature, 'base64url'), new TextEncoder().encode(`${header}.${payload}`)), true);
  const claims = JSON.parse(Buffer.from(payload, 'base64url').toString('utf8'));
  assert.equal(claims.sub, 'uid_test_123');
  assert.equal(claims.video.room, 'call_ok');
  assert.equal(claims.exp - claims.iat, 3600);
});

test('rejects an authenticated user who is not a call participant', async () => {
  const response = await handleRequest(
    makeRequest(signFirebaseToken({ sub: 'uid_not_invited' })),
    env,
    fakeFetch,
    cache,
  );
  assert.equal(response.status, 403);
  assert.deepEqual(await response.json(), { error: 'permission-denied' });
});

test('issues a token for a non-banned channel member', async () => {
  const response = await handleRequest(
    makeRequest(signFirebaseToken(), { body: { room: 'voice-room' } }),
    env,
    fakeFetch,
    cache,
  );
  assert.equal(response.status, 200);
  assert.equal((await response.json()).room, 'voice-room');
});

test('rejects a user without server membership', async () => {
  const response = await handleRequest(
    makeRequest(signFirebaseToken({ sub: 'uid_not_member' }), { body: { room: 'voice-room' } }),
    env,
    fakeFetch,
    cache,
  );
  assert.equal(response.status, 403);
});

test('rejects a user banned from the voice server', async () => {
  const response = await handleRequest(
    makeRequest(signFirebaseToken({ sub: 'uid_banned' }), { body: { room: 'voice-room' } }),
    env,
    fakeFetch,
    cache,
  );
  assert.equal(response.status, 403);
});

test('rejects browser origins outside the configured allowlist', async () => {
  const response = await handleRequest(
    makeRequest(signFirebaseToken(), { origin: 'https://attacker.example' }),
    env,
    fakeFetch,
    cache,
  );
  assert.equal(response.status, 403);
});

test('handles CORS preflight for the configured web app', async () => {
  const response = await handleRequest(
    makeRequest(null, { method: 'OPTIONS', origin: 'https://ghost-chat-ae9f9.web.app' }),
    env,
    fakeFetch,
    cache,
  );
  assert.equal(response.status, 204);
  assert.equal(response.headers.get('Access-Control-Allow-Methods'), 'POST, OPTIONS');
});

test('persists a server lobby, enforces seats, starts a private-hand game, and returns only the requesting hand', async () => {
  const room = new GameRoom({ storage: { sql: new MemorySql() } });
  const host = 'uid_host';
  const created = await (await doRequest(room, {
    action: 'create', uid: host, serverId: 'server1', eventId: 'game_test',
    game: 'okey_classic', title: 'Akşam masası', hostName: 'Host',
  })).json();
  assert.equal(created.event.playerUids.length, 1);

  for (const uid of ['uid_two', 'uid_three', 'uid_four']) {
    const response = await doRequest(room, { action: 'join', uid, eventId: 'game_test' });
    assert.equal(response.status, 200);
  }
  const full = await doRequest(room, { action: 'join', uid: 'uid_five', eventId: 'game_test' });
  assert.equal(full.status, 409);

  const started = await (await doRequest(room, { action: 'start', uid: host, eventId: 'game_test' })).json();
  assert.equal(started.status, 'playing');
  assert.ok([14, 15].includes(started.ownHand.length));
  assert.equal(Object.keys(started.handCounts).length, 4);
  assert.equal('hands' in started, false);
  const listed = await (await doRequest(room, { action: 'list', uid: host })).json();
  assert.equal(listed.events[0].status, 'playing');
});

test('rejects nonparticipants and non-hosts from protected game actions', async () => {
  const room = new GameRoom({ storage: { sql: new MemorySql() } });
  await doRequest(room, { action: 'create', uid: 'uid_host', eventId: 'game_private', game: 'tavla', title: 'Tavla' });
  const outsider = await doRequest(room, { action: 'get', uid: 'uid_outsider', eventId: 'game_private' });
  assert.equal(outsider.status, 403);
  const cancel = await doRequest(room, { action: 'cancel', uid: 'uid_outsider', eventId: 'game_private' });
  assert.equal(cancel.status, 403);
});

test('game API rechecks Firebase server membership and replaces client-supplied identity', async () => {
  let received;
  const gameEnv = {
    ...env,
    GAME_ROOMS: {
      idFromName: (name) => name,
      get: (id) => ({
        fetch: async (_url, init) => {
          received = { id, body: JSON.parse(init.body) };
          return Response.json({ events: [] });
        },
      }),
    },
  };
  const good = await handleRequest(makeGameRequest(signFirebaseToken(), {
    action: 'list', serverId: 'server1', uid: 'spoofed_user',
  }), gameEnv, fakeFetch, cache);
  assert.equal(good.status, 200);
  assert.equal(received.id, 'server1');
  assert.equal(received.body.uid, 'uid_test_123');

  const denied = await handleRequest(makeGameRequest(signFirebaseToken({ sub: 'uid_not_member' }), {
    action: 'list', serverId: 'server1',
  }), gameEnv, fakeFetch, cache);
  assert.equal(denied.status, 403);
});
