import test from 'node:test';
import assert from 'node:assert/strict';
import * as crypto from 'crypto';
import {
  handleCreateLivekitToken,
  handleCreateMarketPayment,
  handleGhostWebhook,
  handleIyzicoWebhook,
  isCallerAdmin,
  signLivekitJwt,
  verifyLivekitRoomAccess,
  verifyWebhookSignature,
} from '../index';

interface FakeDocSnapshot {
  exists: boolean;
  data: () => Record<string, unknown> | undefined;
}

function createFakeFirestore(initial: Record<string, Record<string, unknown>> = {}) {
  const store = new Map<string, Record<string, unknown>>(
    Object.entries(initial).map(([k, v]) => [k, { ...v }]),
  );

  const makeDocRef = (path: string) => ({
    path,
    async get(): Promise<FakeDocSnapshot> {
      const val = store.get(path);
      return {
        exists: val !== undefined,
        data: () => (val ? { ...val } : undefined),
      };
    },
    async set(data: Record<string, unknown>) {
      store.set(path, { ...data });
    },
    async update(data: Record<string, unknown>) {
      const existing = store.get(path);
      if (!existing) {
        throw new Error(`NOT_FOUND: ${path}`);
      }
      const next = { ...existing };
      for (const [k, v] of Object.entries(data)) {
        if (v && typeof v === 'object' && (v as { __arrayUnion?: string }).__arrayUnion) {
          const item = (v as { __arrayUnion: string }).__arrayUnion;
          const arr = Array.isArray(next[k]) ? [...(next[k] as unknown[])] : [];
          if (!arr.includes(item)) arr.push(item);
          next[k] = arr;
        } else {
          next[k] = v;
        }
      }
      store.set(path, next);
    },
  });

  const makeCollection = (prefix: string): any => ({
    doc(id: string) {
      const docPath = `${prefix}/${id}`;
      return {
        ...makeDocRef(docPath),
        collection(sub: string) {
          return makeCollection(`${docPath}/${sub}`);
        },
      };
    },
    where(field: string, op: string, value: unknown) {
      return {
        limit(n: number) {
          return {
            async get() {
              const docs: Array<{ data: () => Record<string, unknown> }> = [];
              for (const [path, data] of store.entries()) {
                if (!path.startsWith(`${prefix}/`)) continue;
                const rest = path.slice(prefix.length + 1);
                if (rest.includes('/')) continue;
                if (op === '==' && data[field] === value) {
                  docs.push({ data: () => ({ ...data }) });
                  if (docs.length >= n) break;
                }
              }
              return { empty: docs.length === 0, docs };
            },
          };
        },
      };
    },
  });

  const db: any = {
    collection(name: string) {
      return makeCollection(name);
    },
    async runTransaction<T>(fn: (tx: any) => Promise<T>): Promise<T> {
      const tx = {
        get: (ref: any) => ref.get(),
        set: (ref: any, data: Record<string, unknown>) => ref.set(data),
        update: (ref: any, data: Record<string, unknown>) => ref.update(data),
      };
      return fn(tx);
    },
  };

  return { db, store };
}

function signBody(rawBody: string, secret: string): string {
  return crypto.createHmac('sha256', secret).update(rawBody, 'utf8').digest('base64');
}

test('isCallerAdmin supports custom claims and verified bootstrap emails only', () => {
  assert.equal(isCallerAdmin({ uid: 'u1', token: { admin: true } }), true);
  assert.equal(isCallerAdmin({ uid: 'u2', token: { role: 'admin' } }), true);
  assert.equal(
    isCallerAdmin({
      uid: 'u3',
      token: { email: 'cfrmstf@gmail.com', email_verified: true },
    }),
    true,
  );
  assert.equal(
    isCallerAdmin({
      uid: 'u4',
      token: { email: 'cfrmstf3@gmail.com', email_verified: false },
    }),
    false,
  );
  assert.equal(
    isCallerAdmin({
      uid: 'u5',
      token: { email: 'random@example.com', email_verified: true },
    }),
    false,
  );
  assert.equal(isCallerAdmin(null), false);
});

test('verifyWebhookSignature validates HMAC-SHA256 in timing-safe manner', () => {
  const secret = 'test_secret_123';
  const body = JSON.stringify({ token: 'tok_123' });
  const validSig = signBody(body, secret);

  assert.equal(verifyWebhookSignature(body, validSig, secret), true);
  assert.equal(verifyWebhookSignature(body, 'wrong', secret), false);
  assert.equal(verifyWebhookSignature(`${body} `, validSig, secret), false);
  assert.equal(verifyWebhookSignature(body, undefined, secret), false);
  assert.equal(verifyWebhookSignature(body, validSig, ''), false);
});

test('handleCreateMarketPayment validates auth, resolves server price, and records pending payment', async () => {
  const { db, store } = createFakeFirestore({
    'marketplace/custom_frame': {
      name: 'Özel Çerçeve',
      price: 75,
      isFree: false,
      type: 'avatarFrame',
    },
    'marketplace/free_flag': {
      name: 'Ücretsiz Bayrak',
      price: 0,
      isFree: true,
      type: 'countryFlag',
    },
  });

  const deps = {
    db,
    createCheckoutForm: async (req: Record<string, unknown>) => ({
      status: 'success',
      token: 'mkt_tok_1',
      paymentPageUrl: `https://sandbox.iyzipay.com/pay/${req.price}`,
    }),
    serverTimestamp: () => 'SERVER_TS',
  };

  await assert.rejects(
    () => handleCreateMarketPayment({ itemId: 'bg_006', userId: 'u1', userEmail: 'a@b.c', userName: 'Ali' }, null, '1.2.3.4', deps),
    (err: any) => err.code === 'unauthenticated',
  );

  await assert.rejects(
    () => handleCreateMarketPayment(
      { itemId: 'bg_006', userId: 'u2', userEmail: 'a@b.c', userName: 'Ali' },
      { uid: 'u1' },
      '1.2.3.4',
      deps,
    ),
    (err: any) => err.code === 'permission-denied',
  );

  await assert.rejects(
    () => handleCreateMarketPayment(
      { itemId: 'unknown_item', userId: 'u1', userEmail: 'a@b.c', userName: 'Ali' },
      { uid: 'u1' },
      '1.2.3.4',
      deps,
    ),
    (err: any) => err.code === 'not-found',
  );

  await assert.rejects(
    () => handleCreateMarketPayment(
      { itemId: 'free_flag', userId: 'u1', userEmail: 'a@b.c', userName: 'Ali' },
      { uid: 'u1' },
      '1.2.3.4',
      deps,
    ),
    (err: any) => err.code === 'invalid-argument',
  );

  // Even if client passes tampered price, server uses catalog/marketplace price
  const res = await handleCreateMarketPayment(
    {
      itemId: 'bg_006',
      userId: 'u1',
      userEmail: 'a@b.c',
      userName: 'Ali Veli',
      price: '0.01',
    },
    { uid: 'u1' },
    '1.2.3.4',
    deps,
  );

  assert.equal(res.success, true);
  assert.equal(res.token, 'mkt_tok_1');
  assert.equal(res.checkoutFormUrl, 'https://sandbox.iyzipay.com/pay/25.00');
  const saved = store.get('payments/mkt_tok_1');
  assert.equal(saved?.type, 'market');
  assert.equal(saved?.price, '25.00');
  assert.equal(saved?.itemId, 'bg_006');
  assert.equal(saved?.status, 'pending');

  // Firestore marketplace collection overrides catalog
  const res2 = await handleCreateMarketPayment(
    { itemId: 'custom_frame', userId: 'u1', userEmail: 'a@b.c', userName: 'Ali' },
    { uid: 'u1' },
    '1.2.3.4',
    deps,
  );
  assert.equal(res2.checkoutFormUrl, 'https://sandbox.iyzipay.com/pay/75.00');
});

test('handleIyzicoWebhook rejects invalid/slash tokens with 400 and returns 404 before calling retrieveCheckoutForm', async () => {
  const { db } = createFakeFirestore();
  const secret = 'webhook_secret';
  let retrieveCalls = 0;

  for (const badToken of ['', 'bad/token', 'bad..token', 'bad token']) {
    const rawBody = JSON.stringify({ token: badToken });
    const sig = signBody(rawBody, secret);
    const badRes = await handleIyzicoWebhook(
      { rawBody, signature: sig, body: { token: badToken } },
      {
        db,
        secretKey: secret,
        retrieveCheckoutForm: async () => {
          retrieveCalls += 1;
          return { status: 'success', paymentStatus: 'SUCCESS' };
        },
        serverTimestamp: () => 'TS',
        arrayUnion: (val) => ({ __arrayUnion: val }),
      },
    );
    assert.equal(badRes.status, 400);
  }

  const rawBody = JSON.stringify({ token: 'missing_tok' });
  const sig = signBody(rawBody, secret);
  const missingRes = await handleIyzicoWebhook(
    { rawBody, signature: sig, body: { token: 'missing_tok' } },
    {
      db,
      secretKey: secret,
      retrieveCheckoutForm: async () => {
        retrieveCalls += 1;
        return { status: 'success', paymentStatus: 'SUCCESS' };
      },
      serverTimestamp: () => 'TS',
      arrayUnion: (val) => ({ __arrayUnion: val }),
    },
  );
  assert.equal(missingRes.status, 404);
  assert.equal(retrieveCalls, 0);
});

test('handleIyzicoWebhook rejects currency or paidPrice mismatch with 400', async () => {
  const { db, store } = createFakeFirestore({
    'payments/sup_tok': {
      type: 'supporter',
      userId: 'u2',
      planId: 'monthly',
      price: '50.00',
      status: 'pending',
    },
    'users/u2': {
      uid: 'u2',
      badge: '',
    },
  });
  const secret = 'webhook_secret';
  const rawBody = JSON.stringify({ token: 'sup_tok' });
  const sig = signBody(rawBody, secret);

  const wrongCurrency = await handleIyzicoWebhook(
    { rawBody, signature: sig, body: { token: 'sup_tok' } },
    {
      db,
      secretKey: secret,
      retrieveCheckoutForm: async () => ({
        status: 'success',
        paymentStatus: 'SUCCESS',
        currency: 'USD',
        paidPrice: '50.00',
      }),
      serverTimestamp: () => 'TS',
      arrayUnion: (val) => ({ __arrayUnion: val }),
    },
  );
  assert.equal(wrongCurrency.status, 400);
  assert.equal(store.get('payments/sup_tok')?.status, 'pending');
  assert.equal(store.get('users/u2')?.badge, '');

  const underpaid = await handleIyzicoWebhook(
    { rawBody, signature: sig, body: { token: 'sup_tok' } },
    {
      db,
      secretKey: secret,
      retrieveCheckoutForm: async () => ({
        status: 'success',
        paymentStatus: 'SUCCESS',
        currency: 'TRY',
        paidPrice: '10.00',
      }),
      serverTimestamp: () => 'TS',
      arrayUnion: (val) => ({ __arrayUnion: val }),
    },
  );
  assert.equal(underpaid.status, 400);
  assert.equal(store.get('payments/sup_tok')?.status, 'pending');
  assert.equal(store.get('users/u2')?.badge, '');
});

test('handleIyzicoWebhook grants market inventory idempotently and keeps supporter badge as string', async () => {
  const { db, store } = createFakeFirestore({
    'payments/mkt_tok': {
      type: 'market',
      userId: 'u1',
      itemId: 'bg_006',
      itemType: 'profileBackground',
      price: '25.00',
      status: 'pending',
    },
    'payments/sup_tok': {
      type: 'supporter',
      userId: 'u2',
      planId: 'monthly',
      price: '50.00',
      status: 'pending',
    },
    'payments/sup_verified_tok': {
      type: 'supporter',
      userId: 'u3',
      planId: 'yearly',
      price: '300.00',
      status: 'pending',
    },
    'users/u2': {
      uid: 'u2',
      badge: '',
    },
    'users/u3': {
      uid: 'u3',
      badge: 'VERIFIED',
    },
  });

  const secret = 'webhook_secret';
  const deps = {
    db,
    secretKey: secret,
    retrieveCheckoutForm: async (token: string) => ({
      status: 'success',
      paymentStatus: 'SUCCESS',
      currency: 'TRY',
      paidPrice: token === 'mkt_tok' ? '25.00' : token === 'sup_tok' ? '50.00' : '300.00',
      paymentId: `pay_${token}`,
    }),
    serverTimestamp: () => 'TS',
    arrayUnion: (val: string) => ({ __arrayUnion: val }),
  };

  const mktRaw = JSON.stringify({ token: 'mkt_tok' });
  const mktSig = signBody(mktRaw, secret);
  const res1 = await handleIyzicoWebhook(
    { rawBody: mktRaw, signature: mktSig, body: { token: 'mkt_tok' } },
    deps,
  );
  assert.equal(res1.status, 200);
  assert.equal(store.get('payments/mkt_tok')?.status, 'success');
  assert.equal(store.get('users/u1/inventory/bg_006')?.itemId, 'bg_006');
  assert.equal(store.get('users/u1/inventory/bg_006')?.equipped, false);
  assert.equal(store.get('users/u1/inventory/bg_006')?.isFree, false);

  // User equips the item, then duplicate webhook arrives: must stay idempotent & preserve equipped=true
  store.set('users/u1/inventory/bg_006', {
    ...store.get('users/u1/inventory/bg_006'),
    equipped: true,
  });
  const res1Dup = await handleIyzicoWebhook(
    { rawBody: mktRaw, signature: mktSig, body: { token: 'mkt_tok' } },
    deps,
  );
  assert.equal(res1Dup.status, 200);
  assert.equal(store.get('users/u1/inventory/bg_006')?.equipped, true);

  // Supporter payment grants SUPPORTER badge as a string (never an array)
  const supRaw = JSON.stringify({ token: 'sup_tok' });
  const supSig = signBody(supRaw, secret);
  const res2 = await handleIyzicoWebhook(
    { rawBody: supRaw, signature: supSig, body: { token: 'sup_tok' } },
    deps,
  );
  assert.equal(res2.status, 200);
  assert.equal(typeof store.get('users/u2')?.badge, 'string');
  assert.equal(store.get('users/u2')?.badge, 'SUPPORTER');
  assert.deepEqual(store.get('users/u2')?.badges, ['SUPPORTER']);
  assert.equal(store.get('payments/sup_tok')?.status, 'success');

  // Existing string badge (e.g., VERIFIED) is preserved while adding SUPPORTER to badges
  const supVRaw = JSON.stringify({ token: 'sup_verified_tok' });
  const supVSig = signBody(supVRaw, secret);
  const res3 = await handleIyzicoWebhook(
    { rawBody: supVRaw, signature: supVSig, body: { token: 'sup_verified_tok' } },
    deps,
  );
  assert.equal(res3.status, 200);
  assert.equal(store.get('users/u3')?.badge, 'VERIFIED');
  assert.deepEqual(store.get('users/u3')?.badges, ['SUPPORTER']);
});

test('handleGhostWebhook validates channel existence and generates unique UUID message IDs', async () => {
  const validToken = 'a_very_secure_webhook_token_123456';
  const validHash = crypto.createHash('sha256').update(validToken, 'utf8').digest('hex');

  const { db, store } = createFakeFirestore({
    'channel_webhooks/hook_1': {
      tokenHash: validHash,
      channelId: 'ch_valid',
      name: 'BuildBot',
    },
    'channel_webhooks/hook_orphan': {
      tokenHash: crypto.createHash('sha256').update('orphan_webhook_token_1234567890', 'utf8').digest('hex'),
      channelId: 'ch_missing',
      name: 'OrphanBot',
    },
    'channels/ch_valid': {
      id: 'ch_valid',
      serverId: 'srv_1',
    },
  });

  const missingChan = await handleGhostWebhook(
    { method: 'POST', body: { token: 'orphan_webhook_token_1234567890', text: 'hello' } },
    { db, serverTimestamp: () => 'TS' },
  );
  assert.equal(missingChan.status, 404);

  const ok1 = await handleGhostWebhook(
    { method: 'POST', body: { token: validToken, text: 'Deploy #1' } },
    { db, serverTimestamp: () => 'TS' },
  );
  const ok2 = await handleGhostWebhook(
    { method: 'POST', body: { token: validToken, text: 'Deploy #2' } },
    { db, serverTimestamp: () => 'TS' },
  );
  assert.equal(ok1.status, 200);
  assert.equal(ok2.status, 200);
  const id1 = (ok1.body as { id: string }).id;
  const id2 = (ok2.body as { id: string }).id;
  assert.ok(id1.startsWith('cmsg_hook_'));
  assert.ok(id2.startsWith('cmsg_hook_'));
  assert.notEqual(id1, id2);
  assert.equal(store.get(`channel_messages/${id1}`)?.channelId, 'ch_valid');
  assert.equal(store.get(`channel_messages/${id2}`)?.text, 'Deploy #2');
});

test('signLivekitJwt produces valid HS256 JWT with LiveKit video grants', () => {
  const token = signLivekitJwt({
    apiKey: 'lk_key_test',
    apiSecret: 'lk_secret_test',
    identity: 'user_42',
    name: 'Ada Lovelace',
    room: 'call_room_99',
    ttlSeconds: 1800,
    nowSec: 1700000000,
  });

  const parts = token.split('.');
  assert.equal(parts.length, 3);

  const decodeB64Url = (s: string) =>
    JSON.parse(Buffer.from(s, 'base64url').toString('utf8'));

  const header = decodeB64Url(parts[0]);
  assert.equal(header.alg, 'HS256');
  assert.equal(header.typ, 'JWT');

  const payload = decodeB64Url(parts[1]);
  assert.equal(payload.iss, 'lk_key_test');
  assert.equal(payload.sub, 'user_42');
  assert.equal(payload.jti, 'user_42');
  assert.equal(payload.name, 'Ada Lovelace');
  assert.equal(payload.iat, 1700000000);
  assert.equal(payload.nbf, 1700000000);
  assert.equal(payload.exp, 1700001800);
  assert.deepEqual(payload.video, {
    roomJoin: true,
    room: 'call_room_99',
    canPublish: true,
    canSubscribe: true,
    canPublishData: true,
  });

  const expectedSig = crypto
    .createHmac('sha256', 'lk_secret_test')
    .update(`${parts[0]}.${parts[1]}`, 'utf8')
    .digest('base64url');
  assert.equal(parts[2], expectedSig);
});

test('verifyLivekitRoomAccess enforces call participant, server membership, and admin-only world rooms', async () => {
  const { db } = createFakeFirestore({
    'calls/c_1': { callerUid: 'u_alice', receiverUid: 'u_bob' },
    'servers/srv_1': { ownerId: 'u_owner', bannedIds: ['u_banned'] },
    'server_members/srv_1_u_member': { userId: 'u_member', serverId: 'srv_1' },
    'channels/ch_voice': { serverId: 'srv_1', type: 'voice' },
    'channels/ch_world': { serverId: 'srv_1', type: 'voice', world: 'fish' },
  });

  // 1-on-1 call rooms
  await verifyLivekitRoomAccess(db, { uid: 'u_alice' }, 'call_c_1');
  await verifyLivekitRoomAccess(db, { uid: 'u_bob' }, 'call_c_1');
  await assert.rejects(
    () => verifyLivekitRoomAccess(db, { uid: 'u_intruder' }, 'call_c_1'),
    (err: any) => err.code === 'permission-denied',
  );
  await assert.rejects(
    () => verifyLivekitRoomAccess(db, { uid: 'u_alice' }, 'call_missing'),
    (err: any) => err.code === 'not-found',
  );

  // Regular voice channel: member & owner allowed, non-member & banned rejected
  await verifyLivekitRoomAccess(db, { uid: 'u_member' }, 'ch_voice');
  await verifyLivekitRoomAccess(db, { uid: 'u_owner' }, 'ch_voice');
  await assert.rejects(
    () => verifyLivekitRoomAccess(db, { uid: 'u_outsider' }, 'ch_voice'),
    (err: any) => err.code === 'permission-denied',
  );
  await assert.rejects(
    () => verifyLivekitRoomAccess(db, { uid: 'u_banned' }, 'ch_voice'),
    (err: any) => err.code === 'permission-denied',
  );

  // 3D world channel: non-admin owner/member rejected, admin allowed
  await assert.rejects(
    () => verifyLivekitRoomAccess(db, { uid: 'u_owner' }, 'ch_world'),
    (err: any) => err.code === 'permission-denied',
  );
  await assert.rejects(
    () => verifyLivekitRoomAccess(db, { uid: 'u_member' }, 'ch_world'),
    (err: any) => err.code === 'permission-denied',
  );
  await verifyLivekitRoomAccess(
    db,
    { uid: 'u_admin', token: { admin: true } },
    'ch_world',
  );
});

test('handleCreateLivekitToken enforces auth, returns failed-precondition (503) when unconfigured, and issues signed JWT', async () => {
  const { db } = createFakeFirestore({
    'calls/call_ok': { callerUid: 'u1', receiverUid: 'u2' },
    'servers/srv_1': { ownerId: 'u_owner', bannedIds: [] },
    'channels/ch_world': { serverId: 'srv_1', type: 'voice', world: 'camp' },
  });

  // Unauthenticated caller rejected
  await assert.rejects(
    () => handleCreateLivekitToken(
      { room: 'call_call_ok' },
      null,
      {
        db,
        apiKey: 'lk_key',
        apiSecret: 'lk_secret',
        sfuUrl: 'wss://lk.example.com',
      },
    ),
    (err: any) => err.code === 'unauthenticated',
  );

  // Invalid room name rejected
  await assert.rejects(
    () => handleCreateLivekitToken(
      { room: 'bad/room name' },
      { uid: 'u1' },
      {
        db,
        apiKey: 'lk_key',
        apiSecret: 'lk_secret',
        sfuUrl: 'wss://lk.example.com',
      },
    ),
    (err: any) => err.code === 'invalid-argument',
  );

  // Missing LIVEKIT_API_KEY / LIVEKIT_API_SECRET cleanly fails with failed-precondition (HTTP 503)
  await assert.rejects(
    () => handleCreateLivekitToken(
      { room: 'call_call_ok' },
      { uid: 'u1' },
      {
        db,
        apiKey: '',
        apiSecret: '',
        sfuUrl: 'wss://lk.example.com',
      },
    ),
    (err: any) => err.code === 'failed-precondition',
  );

  // Admin-only world channel blocked for non-admin
  await assert.rejects(
    () => handleCreateLivekitToken(
      { room: 'ch_world' },
      { uid: 'u_owner' },
      {
        db,
        apiKey: 'lk_key',
        apiSecret: 'lk_secret',
        sfuUrl: 'wss://lk.example.com',
      },
    ),
    (err: any) => err.code === 'permission-denied',
  );

  // Valid authorized request returns signed JWT
  const res = await handleCreateLivekitToken(
    { room: 'call_call_ok', name: 'Kullanıcı 1' },
    { uid: 'u1' },
    {
      db,
      apiKey: 'lk_key',
      apiSecret: 'lk_secret',
      sfuUrl: 'wss://lk.example.com',
      nowSec: () => 1700000100,
    },
  );
  assert.equal(res.url, 'wss://lk.example.com');
  assert.equal(res.room, 'call_call_ok');
  assert.equal(res.identity, 'u1');
  assert.equal(res.token.split('.').length, 3);
});
