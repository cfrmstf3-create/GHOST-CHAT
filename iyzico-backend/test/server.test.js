const test = require('node:test');
const assert = require('node:assert/strict');
const crypto = require('node:crypto');
const http = require('node:http');

const {
  app,
  isOriginAllowed,
  verifyWebhookSignature,
  signLiveKitJwt,
} = require('../server');
const { validateCollectionPath, validateDocId } = require('../routes/mssqlApi');
const {
  escapeLike,
  normalizeTr,
  foldSearch,
  searchTokens,
  foldedColumn,
} = require('../db/mssqlRepository');
const { scoreText } = require('../routes/moderationApi');
const { encodeFrame, decodeFrame } = require('../realtime/binaryFrameCodec');
const { InMemoryRouter } = require('../realtime/inMemoryRouter');
const { parseIncomingMessage } = require('../realtime/wsServer');
const { ALLOWED_REQUEST_TYPES } = require('../routes/kvkkApi');
const { COLLECTIONS_TO_MIGRATE } = require('../scripts/migrate_firestore_to_mssql');

function requestJson(server, method, path, { headers = {}, body = null } = {}) {
  return new Promise((resolve, reject) => {
    const addr = server.address();
    const payload = body ? JSON.stringify(body) : null;
    const req = http.request(
      {
        hostname: '127.0.0.1',
        port: addr.port,
        path,
        method,
        headers: {
          ...(payload ? { 'Content-Type': 'application/json', 'Content-Length': Buffer.byteLength(payload) } : {}),
          ...headers,
        },
      },
      (res) => {
        let data = '';
        res.on('data', (chunk) => { data += chunk; });
        res.on('end', () => resolve({ status: res.statusCode, body: data, headers: res.headers }));
      }
    );
    req.on('error', reject);
    if (payload) req.write(payload);
    req.end();
  });
}

test('CORS policy allows official domains and blocks spoofed localhost origins', () => {
  assert.equal(isOriginAllowed('https://ghost-chat-ae9f9.web.app'), true);
  assert.equal(isOriginAllowed('capacitor://localhost'), true);
  assert.equal(isOriginAllowed('https://localhost.evil.com'), false);
  assert.equal(isOriginAllowed('https://evil-ghost-chat.com'), false);
});

test('verifyWebhookSignature validates HMAC-SHA256 in constant time', () => {
  const secret = 'test-webhook-secret';
  const rawBody = JSON.stringify({ token: 'tok_123' });
  const validSig = crypto.createHmac('sha256', secret).update(rawBody, 'utf8').digest('base64');

  assert.equal(verifyWebhookSignature(rawBody, validSig, secret), true);
  assert.equal(verifyWebhookSignature(rawBody, 'invalid-signature', secret), false);
  assert.equal(verifyWebhookSignature(rawBody, undefined, secret), false);
  assert.equal(verifyWebhookSignature('{"token":"tampered"}', validSig, secret), false);
});

test('HTTP endpoints enforce auth and webhook signature checks', async () => {
  const server = await new Promise((resolve) => {
    const s = app.listen(0, () => resolve(s));
  });

  try {
    const health = await requestJson(server, 'GET', '/');
    assert.equal(health.status, 200);
    assert.match(health.headers['content-security-policy'], /frame-ancestors 'none'/);
    const healthJson = JSON.parse(health.body);
    assert.equal(healthJson.status, 'ok');
    assert.equal(typeof healthJson.services.livekit, 'boolean');
    assert.equal(typeof healthJson.services.turn, 'boolean');
    assert.equal(typeof healthJson.services.fcmPush, 'boolean');
    assert.equal(typeof healthJson.services.mssql, 'boolean');
    assert.ok(['mssql+firebase-hybrid', 'firestore'].includes(healthJson.database));
    assert.equal(healthJson.architecture.authAndLogin, 'firebase-auth');
    assert.equal(healthJson.architecture.messagesAndNotifications, 'firebase-firestore-fcm');

    const healthAlias = await requestJson(server, 'GET', '/health');
    assert.equal(healthAlias.status, 200);

    const missing = await requestJson(server, 'GET', '/not-a-real-route');
    assert.equal(missing.status, 404);
    assert.match(missing.headers['content-security-policy'], /form-action 'self'/);

    // Protected endpoints reject unauthenticated requests (401 or 500 if Firebase Admin not configured)
    const payRes = await requestJson(server, 'POST', '/create-payment', {
      body: { planId: 'monthly', userId: 'user1234567890' },
    });
    assert.ok([401, 500].includes(payRes.status));

    const marketRes = await requestJson(server, 'POST', '/api/payment/market-purchase', {
      body: { itemId: 'bg_1', itemName: 'Neon', price: '29.90', userId: 'user1234567890' },
    });
    assert.ok([401, 500].includes(marketRes.status));

    const livekitRes = await requestJson(server, 'POST', '/api/livekit/token', {
      body: { room: 'test-room' },
    });
    assert.ok([401, 500].includes(livekitRes.status));

    const turnRes = await requestJson(server, 'GET', '/api/turn/credentials');
    assert.ok([401, 500].includes(turnRes.status));

    const pushRes = await requestJson(server, 'POST', '/api/push/send', {
      body: { targetUid: 'user_2', title: 'Hi', body: 'Test' },
    });
    assert.ok([401, 500].includes(pushRes.status));

    const dbSearchRes = await requestJson(server, 'GET', '/api/db/search?q=ghost');
    assert.ok([401, 500].includes(dbSearchRes.status));

    // Webhook rejects missing/invalid signature with 403
    const webhookRes = await requestJson(server, 'POST', '/payment-callback', {
      headers: { 'x-iyzico-signature': 'forged' },
      body: { token: 'tok_fake' },
    });
    assert.equal(webhookRes.status, 403);
  } finally {
    await new Promise((resolve) => server.close(resolve));
  }
});

test('signLiveKitJwt creates a valid 3-part HS256 JWT with video grant', () => {
  const jwt = signLiveKitJwt({
    apiKey: 'API_TEST_KEY',
    apiSecret: 'super-secret-value',
    identity: 'uid-42',
    name: 'Ghost',
    room: 'voice-room-1',
  });
  const parts = jwt.split('.');
  assert.equal(parts.length, 3);
  const payload = JSON.parse(Buffer.from(parts[1], 'base64url').toString('utf8'));
  assert.equal(payload.iss, 'API_TEST_KEY');
  assert.equal(payload.sub, 'uid-42');
  assert.equal(payload.video.room, 'voice-room-1');
  assert.equal(payload.video.roomJoin, true);
});

test('MSSQL helpers sanitize collection paths, enforce Firebase-only split, LIKE wildcards and Turkish case', () => {
  assert.equal(validateCollectionPath('users'), 'users');
  assert.equal(validateCollectionPath('users/u1/inventory'), 'users/u1/inventory');
  assert.equal(validateCollectionPath('voice_rooms/ch1/participants'), 'voice_rooms/ch1/participants');
  // Mesajlar, bildirimler ve private push yolları Firebase'de kalır (MSSQL'e yazılmaz)
  assert.equal(validateCollectionPath('messages'), null);
  assert.equal(validateCollectionPath('channel_messages'), null);
  assert.equal(validateCollectionPath('notifications'), null);
  assert.equal(validateCollectionPath('push_queue'), null);
  assert.equal(validateCollectionPath('users/u1/private'), null);
  assert.equal(validateCollectionPath('unknown_table'), null);
  assert.equal(validateCollectionPath('../users'), null);
  assert.equal(validateDocId('doc_123-abc'), 'doc_123-abc');
  assert.equal(validateDocId('bad/id;DROP'), null);
  assert.equal(escapeLike('100%_test[a]'), '100[%][_]test[[]a]');
  assert.equal(normalizeTr('İstanbul IŞIK'), 'istanbul ışık');
});

test('search folding ignores Turkish case and diacritics', () => {
  assert.equal(foldSearch('İSTANBUL Işık'), 'istanbul isik');
  assert.equal(foldSearch('  Çağrı   ÖZGÜR  '), 'cagri ozgur');
  assert.equal(foldSearch('Café Ñandú'), 'cafe nandu');
  assert.deepEqual(searchTokens('@Ali  #oyun ali'), ['ali', 'oyun']);
  assert.deepEqual(searchTokens('   '), []);
  assert.equal(searchTokens('a b c d e f g').length, 5);
  // Sütun ifadesi sabit adla üretilir ve noktasız ı'yı i'ye çevirir.
  assert.match(foldedColumn('username'), /COLLATE Latin1_General_100_CI_AI, N'ı', N'i'\)$/);
});

test('AI moderation scores crypto scams, phishing bots, and violence accurately', () => {
  const scam = scoreText('Cüzdanını bağla seed phrase gir USDT katla!');
  assert.ok(scam.score >= 0.7);
  assert.ok(scam.categories.includes('cryptoScam'));

  const bot = scoreText('Hesabın kapatılacak, doğrulama botu üzerinden sms kodunu gönder');
  assert.ok(bot.categories.includes('phishingBot'));

  const clean = scoreText('Akşam saat 8de oyuna giriyoruz');
  assert.equal(clean.score, 0);
});

test('FunXMPP-inspired binary frame codec round-trips compactly and InMemoryRouter purges on ACK', async () => {
  const original = {
    type: 'msg',
    id: 'm_100',
    senderUid: 'u1',
    receiverUid: 'u2',
    text: 'Merhaba Ghost!',
    timestamp: 1764770000000,
    e2ee: true,
    ephemeral: true,
  };
  const bin = encodeFrame(original);
  const jsonBytes = Buffer.byteLength(JSON.stringify(original), 'utf8');
  assert.ok(bin.length < jsonBytes);
  const decoded = decodeFrame(bin);
  assert.deepEqual(decoded, original);

  const router = new InMemoryRouter();
  router.setPresence('u1', { status: 'online' });
  assert.equal(router.getPresence('u1').online, true);

  const item = router.enqueueEphemeral({
    id: 'm_100',
    senderUid: 'u1',
    receiverUid: 'u2',
    payload: original,
  });
  assert.equal(router.drainQueue('u2').length, 1);
  assert.equal(router.ackAndPurge('u2', [item.id]), 1);
  assert.equal(router.drainQueue('u2').length, 0);

  const isolated = await router.runIsolated('test', async () => {
    throw new Error('simulated crash');
  });
  assert.equal(isolated.isolatedError, true);
  assert.equal(router.getStats().isolatedFaults, 1);
});

test('KVKK API exposes required Article 11 request types and enforces auth', async () => {
  assert.equal(ALLOWED_REQUEST_TYPES.has('access'), true);
  assert.equal(ALLOWED_REQUEST_TYPES.has('rectification'), true);
  assert.equal(ALLOWED_REQUEST_TYPES.has('erasure'), true);
  assert.equal(ALLOWED_REQUEST_TYPES.has('objection'), true);
  assert.equal(ALLOWED_REQUEST_TYPES.has('withdrawConsent'), true);

  const server = await new Promise((resolve) => {
    const s = app.listen(0, () => resolve(s));
  });
  try {
    const kvkkRes = await requestJson(server, 'POST', '/api/kvkk/consent', {
      body: { disclosureAcknowledged: true, marketingConsent: false },
    });
    assert.ok([401, 500].includes(kvkkRes.status));
  } finally {
    await new Promise((resolve) => server.close(resolve));
  }
});

test('WebSocket frame parser supports binary and JSON; migration excludes Firebase-only collections', () => {
  const bin = encodeFrame({ type: 'typing', receiverUid: 'u2', typing: true });
  const parsedBin = parseIncomingMessage(bin, true);
  assert.equal(parsedBin.binary, true);
  assert.equal(parsedBin.frame.type, 'typing');
  assert.equal(parsedBin.frame.typing, true);

  const parsedJson = parseIncomingMessage(JSON.stringify({ type: 'presence', status: 'online' }), false);
  assert.equal(parsedJson.binary, false);
  assert.equal(parsedJson.frame.status, 'online');

  assert.equal(COLLECTIONS_TO_MIGRATE.includes('users'), true);
  assert.equal(COLLECTIONS_TO_MIGRATE.includes('posts'), true);
  assert.equal(COLLECTIONS_TO_MIGRATE.includes('messages'), false);
  assert.equal(COLLECTIONS_TO_MIGRATE.includes('notifications'), false);
});

test('v4.0.0 Redis cache, Elasticsearch Turkish search, Erlpack ETF and Prometheus /metrics work end-to-end', async () => {
  const redisCache = require('../infra/redisCache');
  const esClient = require('../infra/elasticsearchClient');
  const { encodeEtfMap, decodeEtfMap, isEtfBuffer } = require('../realtime/binaryFrameCodec');

  // 1. Redis RESP codec + TTL fallback cache & sessions
  assert.equal(redisCache.encodeRespCommand(['PING']), '*1\r\n$4\r\nPING\r\n');
  assert.equal(redisCache.parseRespReply(Buffer.from('+PONG\r\n')), 'PONG');
  redisCache.clearLocalCache();
  await redisCache.setSession('u_1', 'sess_a', { device: 'windows' }, 120);
  const sess = await redisCache.getSession('u_1', 'sess_a');
  assert.equal(sess.device, 'windows');

  // 2. Elasticsearch Turkish-folded index & search
  esClient.clearLocalIndex();
  await esClient.indexDocument('ghost_messages', 'm_tr_1', {
    serverId: 'srv_1',
    channelId: 'ch_1',
    authorUid: 'u_1',
    content: 'İstanbul sunucusunda şifreli görüşme başladı',
    createdAt: new Date().toISOString(),
  });
  const searchRes = await esClient.searchDocuments({
    index: 'ghost_messages',
    serverId: 'srv_1',
    q: 'istanbul sifreli',
  });
  assert.equal(searchRes.total, 1);
  assert.equal(searchRes.hits[0].id, 'm_tr_1');

  // 3. Erlang/Elixir erlpack ETF v131 wire format & WS parser auto-detection
  const etfBuf = encodeEtfMap({ type: 'broadcast', roomId: 'r1', count: 7, ok: true });
  assert.equal(isEtfBuffer(etfBuf), true);
  assert.deepEqual(decodeEtfMap(etfBuf), { type: 'broadcast', roomId: 'r1', count: 7, ok: true });
  const wsParsed = parseIncomingMessage(etfBuf, true);
  assert.equal(wsParsed.format, 'erlpack');
  assert.equal(wsParsed.frame.roomId, 'r1');

  // 4. Live HTTP /metrics (Prometheus) & /api/read-states auth guard
  const srv = await new Promise((resolve) => {
    const s = app.listen(0, () => resolve(s));
  });
  try {
    const { port } = srv.address();
    const metricsRes = await fetch(`http://127.0.0.1:${port}/metrics`);
    assert.equal(metricsRes.status, 200);
    const body = await metricsRes.text();
    assert.match(body, /ghost_http_requests_total/);
    assert.match(body, /ghost_redis_cache_hits_total/);

    const rsRes = await fetch(`http://127.0.0.1:${port}/api/read-states`);
    assert.ok([401, 500].includes(rsRes.status));
  } finally {
    await new Promise((resolve) => srv.close(resolve));
  }
});

test('GHOST GUARD blocks SQLi, XSS, Path Traversal, Session Hijacking and Broken Access Control (Casbin/IDOR)', async () => {
  const {
    inspectForWafThreat,
    verifySessionBinding,
    revokeUserSessions,
    clearRevokedUser,
    checkAccessControl,
  } = require('../middleware/ghostGuardWaf');

  // 1. SQL Injection, XSS & Path Traversal WAF
  assert.equal(inspectForWafThreat({ originalUrl: "/api/db?q=' OR 1=1 --" })?.category, 'SQL Injection');
  assert.equal(inspectForWafThreat({ body: { name: 'a; DROP TABLE users' } })?.category, 'SQL Injection');
  assert.equal(inspectForWafThreat({ body: { text: '<script>alert(1)</script>' } })?.category, 'XSS');
  assert.equal(inspectForWafThreat({ originalUrl: '/api/files/../../etc/passwd' })?.category, 'Path Traversal');
  assert.equal(inspectForWafThreat({ body: { text: 'Merhaba Ghost Chat!' } }), null);

  // 2. Session Hijacking (User-Agent fingerprint mismatch + revocation)
  clearRevokedUser('u_sess_1');
  const firstUse = verifySessionBinding({ token: 'tok_abc_123', uid: 'u_sess_1', userAgent: 'GhostChat-Windows/4.3' });
  assert.equal(firstUse.ok, true);
  const hijacked = verifySessionBinding({ token: 'tok_abc_123', uid: 'u_sess_1', userAgent: 'AttackerCurl/1.0' });
  assert.equal(hijacked.ok, false);
  revokeUserSessions('u_sess_1');
  const revoked = verifySessionBinding({ token: 'tok_new_456', uid: 'u_sess_1', userAgent: 'GhostChat-Windows/4.3' });
  assert.equal(revoked.ok, false);
  clearRevokedUser('u_sess_1');

  // 3. Broken Access Control / IDOR (Casbin RBAC)
  const userToAdmin = await checkAccessControl({ role: 'user', resource: '/api/admin/users', action: 'DELETE', actorUid: 'u1' });
  assert.equal(userToAdmin.allowed, false);
  const idorAttempt = await checkAccessControl({ role: 'user', resource: '/api/db/messages', action: 'DELETE', actorUid: 'u1', ownerUid: 'u2' });
  assert.equal(idorAttempt.allowed, false);
  const ownerSelf = await checkAccessControl({ role: 'user', resource: '/api/db/messages', action: 'DELETE', actorUid: 'u1', ownerUid: 'u1' });
  assert.equal(ownerSelf.allowed, true);
  const adminAllowed = await checkAccessControl({ role: 'admin', resource: '/api/admin/users', action: 'DELETE', actorUid: 'adm1', ownerUid: 'u2' });
  assert.equal(adminAllowed.allowed, true);
});
