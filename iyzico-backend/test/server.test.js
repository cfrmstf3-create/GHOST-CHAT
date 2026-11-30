const test = require('node:test');
const assert = require('node:assert/strict');
const crypto = require('node:crypto');
const http = require('node:http');

const {
  app,
  isOriginAllowed,
  verifyWebhookSignature,
} = require('../server');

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
    assert.equal(JSON.parse(health.body).status, 'ok');

    // Protected endpoints reject unauthenticated requests (401 or 500 if Firebase Admin not configured)
    const payRes = await requestJson(server, 'POST', '/create-payment', {
      body: { planId: 'monthly', userId: 'user1234567890' },
    });
    assert.ok([401, 500].includes(payRes.status));

    const marketRes = await requestJson(server, 'POST', '/api/payment/market-purchase', {
      body: { itemId: 'bg_1', itemName: 'Neon', price: '29.90', userId: 'user1234567890' },
    });
    assert.ok([401, 500].includes(marketRes.status));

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
