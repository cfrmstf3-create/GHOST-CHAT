"use strict";
var __createBinding = (this && this.__createBinding) || (Object.create ? (function(o, m, k, k2) {
    if (k2 === undefined) k2 = k;
    var desc = Object.getOwnPropertyDescriptor(m, k);
    if (!desc || ("get" in desc ? !m.__esModule : desc.writable || desc.configurable)) {
      desc = { enumerable: true, get: function() { return m[k]; } };
    }
    Object.defineProperty(o, k2, desc);
}) : (function(o, m, k, k2) {
    if (k2 === undefined) k2 = k;
    o[k2] = m[k];
}));
var __setModuleDefault = (this && this.__setModuleDefault) || (Object.create ? (function(o, v) {
    Object.defineProperty(o, "default", { enumerable: true, value: v });
}) : function(o, v) {
    o["default"] = v;
});
var __importStar = (this && this.__importStar) || function (mod) {
    if (mod && mod.__esModule) return mod;
    var result = {};
    if (mod != null) for (var k in mod) if (k !== "default" && Object.prototype.hasOwnProperty.call(mod, k)) __createBinding(result, mod, k);
    __setModuleDefault(result, mod);
    return result;
};
var __importDefault = (this && this.__importDefault) || function (mod) {
    return (mod && mod.__esModule) ? mod : { "default": mod };
};
Object.defineProperty(exports, "__esModule", { value: true });
const node_test_1 = __importDefault(require("node:test"));
const strict_1 = __importDefault(require("node:assert/strict"));
const crypto = __importStar(require("crypto"));
const index_1 = require("../index");
function createFakeFirestore(initial = {}) {
    const store = new Map(Object.entries(initial).map(([k, v]) => [k, { ...v }]));
    const makeDocRef = (path) => ({
        path,
        async get() {
            const val = store.get(path);
            return {
                exists: val !== undefined,
                data: () => (val ? { ...val } : undefined),
            };
        },
        async set(data) {
            store.set(path, { ...data });
        },
        async update(data) {
            const existing = store.get(path);
            if (!existing) {
                throw new Error(`NOT_FOUND: ${path}`);
            }
            const next = { ...existing };
            for (const [k, v] of Object.entries(data)) {
                if (v && typeof v === 'object' && v.__arrayUnion) {
                    const item = v.__arrayUnion;
                    const arr = Array.isArray(next[k]) ? [...next[k]] : [];
                    if (!arr.includes(item))
                        arr.push(item);
                    next[k] = arr;
                }
                else {
                    next[k] = v;
                }
            }
            store.set(path, next);
        },
    });
    const makeCollection = (prefix) => ({
        doc(id) {
            const docPath = `${prefix}/${id}`;
            return {
                ...makeDocRef(docPath),
                collection(sub) {
                    return makeCollection(`${docPath}/${sub}`);
                },
            };
        },
        where(field, op, value) {
            return {
                limit(n) {
                    return {
                        async get() {
                            const docs = [];
                            for (const [path, data] of store.entries()) {
                                if (!path.startsWith(`${prefix}/`))
                                    continue;
                                const rest = path.slice(prefix.length + 1);
                                if (rest.includes('/'))
                                    continue;
                                if (op === '==' && data[field] === value) {
                                    docs.push({ data: () => ({ ...data }) });
                                    if (docs.length >= n)
                                        break;
                                }
                            }
                            return { empty: docs.length === 0, docs };
                        },
                    };
                },
            };
        },
    });
    const db = {
        collection(name) {
            return makeCollection(name);
        },
        async runTransaction(fn) {
            const tx = {
                get: (ref) => ref.get(),
                set: (ref, data) => ref.set(data),
                update: (ref, data) => ref.update(data),
            };
            return fn(tx);
        },
    };
    return { db, store };
}
function signBody(rawBody, secret) {
    return crypto.createHmac('sha256', secret).update(rawBody, 'utf8').digest('base64');
}
(0, node_test_1.default)('isCallerAdmin supports custom claims and verified bootstrap emails only', () => {
    strict_1.default.equal((0, index_1.isCallerAdmin)({ uid: 'u1', token: { admin: true } }), true);
    strict_1.default.equal((0, index_1.isCallerAdmin)({ uid: 'u2', token: { role: 'admin' } }), true);
    strict_1.default.equal((0, index_1.isCallerAdmin)({
        uid: 'u3',
        token: { email: 'cfrmstf@gmail.com', email_verified: true },
    }), true);
    strict_1.default.equal((0, index_1.isCallerAdmin)({
        uid: 'u4',
        token: { email: 'cfrmstf3@gmail.com', email_verified: false },
    }), false);
    strict_1.default.equal((0, index_1.isCallerAdmin)({
        uid: 'u5',
        token: { email: 'random@example.com', email_verified: true },
    }), false);
    strict_1.default.equal((0, index_1.isCallerAdmin)(null), false);
});
(0, node_test_1.default)('verifyWebhookSignature validates HMAC-SHA256 in timing-safe manner', () => {
    const secret = 'test_secret_123';
    const body = JSON.stringify({ token: 'tok_123' });
    const validSig = signBody(body, secret);
    strict_1.default.equal((0, index_1.verifyWebhookSignature)(body, validSig, secret), true);
    strict_1.default.equal((0, index_1.verifyWebhookSignature)(body, 'wrong', secret), false);
    strict_1.default.equal((0, index_1.verifyWebhookSignature)(`${body} `, validSig, secret), false);
    strict_1.default.equal((0, index_1.verifyWebhookSignature)(body, undefined, secret), false);
    strict_1.default.equal((0, index_1.verifyWebhookSignature)(body, validSig, ''), false);
});
(0, node_test_1.default)('handleCreateMarketPayment validates auth, resolves server price, and records pending payment', async () => {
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
        createCheckoutForm: async (req) => ({
            status: 'success',
            token: 'mkt_tok_1',
            paymentPageUrl: `https://sandbox.iyzipay.com/pay/${req.price}`,
        }),
        serverTimestamp: () => 'SERVER_TS',
    };
    await strict_1.default.rejects(() => (0, index_1.handleCreateMarketPayment)({ itemId: 'bg_006', userId: 'u1', userEmail: 'a@b.c', userName: 'Ali' }, null, '1.2.3.4', deps), (err) => err.code === 'unauthenticated');
    await strict_1.default.rejects(() => (0, index_1.handleCreateMarketPayment)({ itemId: 'bg_006', userId: 'u2', userEmail: 'a@b.c', userName: 'Ali' }, { uid: 'u1' }, '1.2.3.4', deps), (err) => err.code === 'permission-denied');
    await strict_1.default.rejects(() => (0, index_1.handleCreateMarketPayment)({ itemId: 'unknown_item', userId: 'u1', userEmail: 'a@b.c', userName: 'Ali' }, { uid: 'u1' }, '1.2.3.4', deps), (err) => err.code === 'not-found');
    await strict_1.default.rejects(() => (0, index_1.handleCreateMarketPayment)({ itemId: 'free_flag', userId: 'u1', userEmail: 'a@b.c', userName: 'Ali' }, { uid: 'u1' }, '1.2.3.4', deps), (err) => err.code === 'invalid-argument');
    // Even if client passes tampered price, server uses catalog/marketplace price
    const res = await (0, index_1.handleCreateMarketPayment)({
        itemId: 'bg_006',
        userId: 'u1',
        userEmail: 'a@b.c',
        userName: 'Ali Veli',
        price: '0.01',
    }, { uid: 'u1' }, '1.2.3.4', deps);
    strict_1.default.equal(res.success, true);
    strict_1.default.equal(res.token, 'mkt_tok_1');
    strict_1.default.equal(res.checkoutFormUrl, 'https://sandbox.iyzipay.com/pay/25.00');
    const saved = store.get('payments/mkt_tok_1');
    strict_1.default.equal(saved?.type, 'market');
    strict_1.default.equal(saved?.price, '25.00');
    strict_1.default.equal(saved?.itemId, 'bg_006');
    strict_1.default.equal(saved?.status, 'pending');
    // Firestore marketplace collection overrides catalog
    const res2 = await (0, index_1.handleCreateMarketPayment)({ itemId: 'custom_frame', userId: 'u1', userEmail: 'a@b.c', userName: 'Ali' }, { uid: 'u1' }, '1.2.3.4', deps);
    strict_1.default.equal(res2.checkoutFormUrl, 'https://sandbox.iyzipay.com/pay/75.00');
});
(0, node_test_1.default)('handleIyzicoWebhook rejects invalid/slash tokens with 400 and returns 404 before calling retrieveCheckoutForm', async () => {
    const { db } = createFakeFirestore();
    const secret = 'webhook_secret';
    let retrieveCalls = 0;
    for (const badToken of ['', 'bad/token', 'bad..token', 'bad token']) {
        const rawBody = JSON.stringify({ token: badToken });
        const sig = signBody(rawBody, secret);
        const badRes = await (0, index_1.handleIyzicoWebhook)({ rawBody, signature: sig, body: { token: badToken } }, {
            db,
            secretKey: secret,
            retrieveCheckoutForm: async () => {
                retrieveCalls += 1;
                return { status: 'success', paymentStatus: 'SUCCESS' };
            },
            serverTimestamp: () => 'TS',
            arrayUnion: (val) => ({ __arrayUnion: val }),
        });
        strict_1.default.equal(badRes.status, 400);
    }
    const rawBody = JSON.stringify({ token: 'missing_tok' });
    const sig = signBody(rawBody, secret);
    const missingRes = await (0, index_1.handleIyzicoWebhook)({ rawBody, signature: sig, body: { token: 'missing_tok' } }, {
        db,
        secretKey: secret,
        retrieveCheckoutForm: async () => {
            retrieveCalls += 1;
            return { status: 'success', paymentStatus: 'SUCCESS' };
        },
        serverTimestamp: () => 'TS',
        arrayUnion: (val) => ({ __arrayUnion: val }),
    });
    strict_1.default.equal(missingRes.status, 404);
    strict_1.default.equal(retrieveCalls, 0);
});
(0, node_test_1.default)('handleIyzicoWebhook rejects currency or paidPrice mismatch with 400', async () => {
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
    const wrongCurrency = await (0, index_1.handleIyzicoWebhook)({ rawBody, signature: sig, body: { token: 'sup_tok' } }, {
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
    });
    strict_1.default.equal(wrongCurrency.status, 400);
    strict_1.default.equal(store.get('payments/sup_tok')?.status, 'pending');
    strict_1.default.equal(store.get('users/u2')?.badge, '');
    const underpaid = await (0, index_1.handleIyzicoWebhook)({ rawBody, signature: sig, body: { token: 'sup_tok' } }, {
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
    });
    strict_1.default.equal(underpaid.status, 400);
    strict_1.default.equal(store.get('payments/sup_tok')?.status, 'pending');
    strict_1.default.equal(store.get('users/u2')?.badge, '');
});
(0, node_test_1.default)('handleIyzicoWebhook grants market inventory idempotently and keeps supporter badge as string', async () => {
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
        retrieveCheckoutForm: async (token) => ({
            status: 'success',
            paymentStatus: 'SUCCESS',
            currency: 'TRY',
            paidPrice: token === 'mkt_tok' ? '25.00' : token === 'sup_tok' ? '50.00' : '300.00',
            paymentId: `pay_${token}`,
        }),
        serverTimestamp: () => 'TS',
        arrayUnion: (val) => ({ __arrayUnion: val }),
    };
    const mktRaw = JSON.stringify({ token: 'mkt_tok' });
    const mktSig = signBody(mktRaw, secret);
    const res1 = await (0, index_1.handleIyzicoWebhook)({ rawBody: mktRaw, signature: mktSig, body: { token: 'mkt_tok' } }, deps);
    strict_1.default.equal(res1.status, 200);
    strict_1.default.equal(store.get('payments/mkt_tok')?.status, 'success');
    strict_1.default.equal(store.get('users/u1/inventory/bg_006')?.itemId, 'bg_006');
    strict_1.default.equal(store.get('users/u1/inventory/bg_006')?.equipped, false);
    strict_1.default.equal(store.get('users/u1/inventory/bg_006')?.isFree, false);
    // User equips the item, then duplicate webhook arrives: must stay idempotent & preserve equipped=true
    store.set('users/u1/inventory/bg_006', {
        ...store.get('users/u1/inventory/bg_006'),
        equipped: true,
    });
    const res1Dup = await (0, index_1.handleIyzicoWebhook)({ rawBody: mktRaw, signature: mktSig, body: { token: 'mkt_tok' } }, deps);
    strict_1.default.equal(res1Dup.status, 200);
    strict_1.default.equal(store.get('users/u1/inventory/bg_006')?.equipped, true);
    // Supporter payment grants SUPPORTER badge as a string (never an array)
    const supRaw = JSON.stringify({ token: 'sup_tok' });
    const supSig = signBody(supRaw, secret);
    const res2 = await (0, index_1.handleIyzicoWebhook)({ rawBody: supRaw, signature: supSig, body: { token: 'sup_tok' } }, deps);
    strict_1.default.equal(res2.status, 200);
    strict_1.default.equal(typeof store.get('users/u2')?.badge, 'string');
    strict_1.default.equal(store.get('users/u2')?.badge, 'SUPPORTER');
    strict_1.default.deepEqual(store.get('users/u2')?.badges, ['SUPPORTER']);
    strict_1.default.equal(store.get('payments/sup_tok')?.status, 'success');
    // Existing string badge (e.g., VERIFIED) is preserved while adding SUPPORTER to badges
    const supVRaw = JSON.stringify({ token: 'sup_verified_tok' });
    const supVSig = signBody(supVRaw, secret);
    const res3 = await (0, index_1.handleIyzicoWebhook)({ rawBody: supVRaw, signature: supVSig, body: { token: 'sup_verified_tok' } }, deps);
    strict_1.default.equal(res3.status, 200);
    strict_1.default.equal(store.get('users/u3')?.badge, 'VERIFIED');
    strict_1.default.deepEqual(store.get('users/u3')?.badges, ['SUPPORTER']);
});
(0, node_test_1.default)('handleGhostWebhook validates channel existence and generates unique UUID message IDs', async () => {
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
    const missingChan = await (0, index_1.handleGhostWebhook)({ method: 'POST', body: { token: 'orphan_webhook_token_1234567890', text: 'hello' } }, { db, serverTimestamp: () => 'TS' });
    strict_1.default.equal(missingChan.status, 404);
    const ok1 = await (0, index_1.handleGhostWebhook)({ method: 'POST', body: { token: validToken, text: 'Deploy #1' } }, { db, serverTimestamp: () => 'TS' });
    const ok2 = await (0, index_1.handleGhostWebhook)({ method: 'POST', body: { token: validToken, text: 'Deploy #2' } }, { db, serverTimestamp: () => 'TS' });
    strict_1.default.equal(ok1.status, 200);
    strict_1.default.equal(ok2.status, 200);
    const id1 = ok1.body.id;
    const id2 = ok2.body.id;
    strict_1.default.ok(id1.startsWith('cmsg_hook_'));
    strict_1.default.ok(id2.startsWith('cmsg_hook_'));
    strict_1.default.notEqual(id1, id2);
    strict_1.default.equal(store.get(`channel_messages/${id1}`)?.channelId, 'ch_valid');
    strict_1.default.equal(store.get(`channel_messages/${id2}`)?.text, 'Deploy #2');
});
(0, node_test_1.default)('signLivekitJwt produces valid HS256 JWT with LiveKit video grants', () => {
    const token = (0, index_1.signLivekitJwt)({
        apiKey: 'lk_key_test',
        apiSecret: 'lk_secret_test',
        identity: 'user_42',
        name: 'Ada Lovelace',
        room: 'call_room_99',
        ttlSeconds: 1800,
        nowSec: 1700000000,
    });
    const parts = token.split('.');
    strict_1.default.equal(parts.length, 3);
    const decodeB64Url = (s) => JSON.parse(Buffer.from(s, 'base64url').toString('utf8'));
    const header = decodeB64Url(parts[0]);
    strict_1.default.equal(header.alg, 'HS256');
    strict_1.default.equal(header.typ, 'JWT');
    const payload = decodeB64Url(parts[1]);
    strict_1.default.equal(payload.iss, 'lk_key_test');
    strict_1.default.equal(payload.sub, 'user_42');
    strict_1.default.equal(payload.jti, 'user_42');
    strict_1.default.equal(payload.name, 'Ada Lovelace');
    strict_1.default.equal(payload.iat, 1700000000);
    strict_1.default.equal(payload.nbf, 1700000000);
    strict_1.default.equal(payload.exp, 1700001800);
    strict_1.default.deepEqual(payload.video, {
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
    strict_1.default.equal(parts[2], expectedSig);
});
(0, node_test_1.default)('verifyLivekitRoomAccess enforces call participant, server membership, and admin-only world rooms', async () => {
    const { db } = createFakeFirestore({
        'calls/c_1': { callerUid: 'u_alice', receiverUid: 'u_bob' },
        'servers/srv_1': { ownerId: 'u_owner', bannedIds: ['u_banned'] },
        'server_members/srv_1_u_member': { userId: 'u_member', serverId: 'srv_1' },
        'channels/ch_voice': { serverId: 'srv_1', type: 'voice' },
        'channels/ch_world': { serverId: 'srv_1', type: 'voice', world: 'fish' },
    });
    // 1-on-1 call rooms
    await (0, index_1.verifyLivekitRoomAccess)(db, { uid: 'u_alice' }, 'call_c_1');
    await (0, index_1.verifyLivekitRoomAccess)(db, { uid: 'u_bob' }, 'call_c_1');
    await strict_1.default.rejects(() => (0, index_1.verifyLivekitRoomAccess)(db, { uid: 'u_intruder' }, 'call_c_1'), (err) => err.code === 'permission-denied');
    await strict_1.default.rejects(() => (0, index_1.verifyLivekitRoomAccess)(db, { uid: 'u_alice' }, 'call_missing'), (err) => err.code === 'not-found');
    // Regular voice channel: member & owner allowed, non-member & banned rejected
    await (0, index_1.verifyLivekitRoomAccess)(db, { uid: 'u_member' }, 'ch_voice');
    await (0, index_1.verifyLivekitRoomAccess)(db, { uid: 'u_owner' }, 'ch_voice');
    await strict_1.default.rejects(() => (0, index_1.verifyLivekitRoomAccess)(db, { uid: 'u_outsider' }, 'ch_voice'), (err) => err.code === 'permission-denied');
    await strict_1.default.rejects(() => (0, index_1.verifyLivekitRoomAccess)(db, { uid: 'u_banned' }, 'ch_voice'), (err) => err.code === 'permission-denied');
    // 3D world channel: non-admin owner/member rejected, admin allowed
    await strict_1.default.rejects(() => (0, index_1.verifyLivekitRoomAccess)(db, { uid: 'u_owner' }, 'ch_world'), (err) => err.code === 'permission-denied');
    await strict_1.default.rejects(() => (0, index_1.verifyLivekitRoomAccess)(db, { uid: 'u_member' }, 'ch_world'), (err) => err.code === 'permission-denied');
    await (0, index_1.verifyLivekitRoomAccess)(db, { uid: 'u_admin', token: { admin: true } }, 'ch_world');
});
(0, node_test_1.default)('handleCreateLivekitToken enforces auth, returns failed-precondition (503) when unconfigured, and issues signed JWT', async () => {
    const { db } = createFakeFirestore({
        'calls/call_ok': { callerUid: 'u1', receiverUid: 'u2' },
        'servers/srv_1': { ownerId: 'u_owner', bannedIds: [] },
        'channels/ch_world': { serverId: 'srv_1', type: 'voice', world: 'camp' },
    });
    // Unauthenticated caller rejected
    await strict_1.default.rejects(() => (0, index_1.handleCreateLivekitToken)({ room: 'call_call_ok' }, null, {
        db,
        apiKey: 'lk_key',
        apiSecret: 'lk_secret',
        sfuUrl: 'wss://lk.example.com',
    }), (err) => err.code === 'unauthenticated');
    // Invalid room name rejected
    await strict_1.default.rejects(() => (0, index_1.handleCreateLivekitToken)({ room: 'bad/room name' }, { uid: 'u1' }, {
        db,
        apiKey: 'lk_key',
        apiSecret: 'lk_secret',
        sfuUrl: 'wss://lk.example.com',
    }), (err) => err.code === 'invalid-argument');
    // Missing LIVEKIT_API_KEY / LIVEKIT_API_SECRET cleanly fails with failed-precondition (HTTP 503)
    await strict_1.default.rejects(() => (0, index_1.handleCreateLivekitToken)({ room: 'call_call_ok' }, { uid: 'u1' }, {
        db,
        apiKey: '',
        apiSecret: '',
        sfuUrl: 'wss://lk.example.com',
    }), (err) => err.code === 'failed-precondition');
    // Admin-only world channel blocked for non-admin
    await strict_1.default.rejects(() => (0, index_1.handleCreateLivekitToken)({ room: 'ch_world' }, { uid: 'u_owner' }, {
        db,
        apiKey: 'lk_key',
        apiSecret: 'lk_secret',
        sfuUrl: 'wss://lk.example.com',
    }), (err) => err.code === 'permission-denied');
    // Valid authorized request returns signed JWT
    const res = await (0, index_1.handleCreateLivekitToken)({ room: 'call_call_ok', name: 'Kullanıcı 1' }, { uid: 'u1' }, {
        db,
        apiKey: 'lk_key',
        apiSecret: 'lk_secret',
        sfuUrl: 'wss://lk.example.com',
        nowSec: () => 1700000100,
    });
    strict_1.default.equal(res.url, 'wss://lk.example.com');
    strict_1.default.equal(res.room, 'call_call_ok');
    strict_1.default.equal(res.identity, 'u1');
    strict_1.default.equal(res.token.split('.').length, 3);
});
//# sourceMappingURL=index.test.js.map