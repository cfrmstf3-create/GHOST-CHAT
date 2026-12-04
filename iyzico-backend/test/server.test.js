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
const { escapeLike, normalizeTr } = require('../db/mssqlRepository');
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
        res.on('end', () => resolve({ status: res.statusCode, body: data }));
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
