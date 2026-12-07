import http from 'k6/http';
import ws from 'k6/ws';
import { check, fail, sleep } from 'k6';
import { Counter, Rate, Trend } from 'k6/metrics';

/**
 * Ghost Chat — Grafana k6 yük testi senaryosu (self-run evidence, not a certification)
 *
 * Profiller:
 *   PROFILE=smoke      (varsayılan yerel doğrulama: 50 VU)
 *   PROFILE=stress     (orta ölçek: 50 -> 500 -> 1000 VU)
 *   PROFILE=breakpoint (kurumsal VPS kırılma noktası: 1000 -> 10000 VU)
 *   PROFILE=flow       (single-user API flow checks; requires an authorized Firebase ID token)
 */

const BASE_URL = (__ENV.BASE_URL || 'http://127.0.0.1:3000').replace(/\/+$/, '');
const WS_URL = __ENV.WS_URL || BASE_URL.replace(/^http/, 'ws') + '/ws';
const PROFILE = (__ENV.PROFILE || 'smoke').toLowerCase();
const AUTH_TOKEN = __ENV.K6_AUTH_TOKEN || '';
const RECEIVER_TOKEN = __ENV.K6_RECEIVER_TOKEN || AUTH_TOKEN;
const USER_UID = __ENV.K6_USER_UID || '';
const RECEIVER_UID = __ENV.K6_RECEIVER_UID || USER_UID;
const WS_SAMPLE_EVERY = Number(__ENV.K6_WS_SAMPLE_EVERY ||
  (PROFILE === 'breakpoint' ? 500 : (PROFILE === 'stress' ? 100 : 5)));
const METRICS_SAMPLE_EVERY = Number(__ENV.K6_METRICS_SAMPLE_EVERY ||
  (PROFILE === 'breakpoint' ? 500 : (PROFILE === 'stress' ? 100 : 1)));

const wsConnectMs = new Trend('ghost_ws_connect_ms', true);
const wsSuccessRate = new Rate('ghost_ws_handshake_success');
const wsAuthSuccessRate = new Rate('ghost_ws_auth_success');
const breakpointErrors = new Counter('ghost_breakpoint_errors');
const messageFlowSuccess = new Rate('ghost_message_flow_success');
const voiceTokenSuccess = new Rate('ghost_voice_token_success');
const uploadFlowSuccess = new Rate('ghost_upload_flow_success');
const paymentSandboxSuccess = new Rate('ghost_payment_sandbox_success');

const STAGES_BY_PROFILE = {
  smoke: [
    { duration: '15s', target: 25 },
    { duration: '20s', target: 50 },
    { duration: '10s', target: 0 },
  ],
  stress: [
    { duration: '30s', target: 100 },
    { duration: '1m', target: 500 },
    // Small measurement margin avoids k6 sampling a peak just below 1,000.
    { duration: '45s', target: 1100 },
    { duration: '30s', target: 0 },
  ],
  breakpoint: [
    { duration: '1m', target: 500 },
    { duration: '1m', target: 2000 },
    { duration: '1m', target: 5000 },
    { duration: '1m', target: 10000 },
    { duration: '30s', target: 0 },
  ],
  // Deliberately one VU: upload/payment have external side effects and tight IP limits.
  flow: [
    { duration: '5s', target: 1 },
    { duration: '20s', target: 1 },
    { duration: '5s', target: 0 },
  ],
};

export const options = {
  stages: STAGES_BY_PROFILE[PROFILE] || STAGES_BY_PROFILE.smoke,
  thresholds: {
    http_req_failed: ['rate<0.01'],
    ...(PROFILE !== 'flow' ? {
      http_req_duration: ['p(95)<200', 'p(99)<500'],
    } : {}),
    ghost_ws_handshake_success: ['rate>0.95'],
    ...(AUTH_TOKEN ? { ghost_ws_auth_success: ['rate>0.95'] } : {}),
    ...(PROFILE === 'flow' || __ENV.K6_MESSAGE_FLOW === 'true' ? {
      ghost_message_flow_success: ['rate>0.95'],
    } : {}),
  },
  summaryTrendStats: ['avg', 'min', 'med', 'p(90)', 'p(95)', 'p(99)', 'max'],
};

export default function () {
  // Health is sampled per iteration; the heavier metrics endpoint is sampled
  // less frequently at scale so the load generator doesn't churn local sockets.
  const healthRes = http.get(`${BASE_URL}/health`, { tags: { endpoint: 'health' } });
  const healthOk = check(healthRes, {
    'health HTTP 200': (r) => r.status === 200,
  });
  if (!healthOk) breakpointErrors.add(1);

  if (__ITER % METRICS_SAMPLE_EVERY === 0) {
    const metricsRes = http.get(`${BASE_URL}/metrics`, { tags: { endpoint: 'metrics' } });
    const metricsOk = check(metricsRes, {
      'metrics HTTP 200': (r) => r.status === 200,
      'metrics prometheus format': (r) => r.body && r.body.includes('ghost_http_requests_total'),
    });
    if (!metricsOk) breakpointErrors.add(1);
  }

  // Authenticated ephemeral message send -> drain -> ACK, using a test account.
  if (PROFILE === 'flow' || (__ENV.K6_MESSAGE_FLOW === 'true' && AUTH_TOKEN)) {
    if (!AUTH_TOKEN || !USER_UID || !RECEIVER_UID || (RECEIVER_UID !== USER_UID && !__ENV.K6_RECEIVER_TOKEN)) {
      fail('Set sender and receiver test identities/tokens; K6_RECEIVER_TOKEN is required for a different receiver');
    }
    const headers = {
      headers: { Authorization: `Bearer ${AUTH_TOKEN}`, 'Content-Type': 'application/json' },
      tags: { flow: 'message' },
    };
    const messageId = `k6_${__VU}_${__ITER}_${Date.now()}`;
    const enqueued = http.post(`${BASE_URL}/api/realtime/enqueue`, JSON.stringify({
      id: messageId,
      receiverUid: RECEIVER_UID,
      payload: { text: `k6 load probe ${messageId}` },
    }), headers);
    let messageOk = check(enqueued, {
      'message enqueue accepted': (r) => r.status === 200 && Boolean(r.json('success')),
    });

    if (messageOk) {
      const receiverHeaders = {
        headers: { Authorization: `Bearer ${RECEIVER_TOKEN}`, 'Content-Type': 'application/json' },
        tags: { flow: 'message' },
      };
      const drained = http.get(`${BASE_URL}/api/realtime/drain`, receiverHeaders);
      messageOk = check(drained, {
        'message queue drained': (r) => r.status === 200 && Array.isArray(r.json('messages')),
      });
      if (messageOk) {
        const messages = drained.json('messages') || [];
        const ids = messages.map((m) => m.id).filter(Boolean);
        if (ids.length > 0) {
          const ack = http.post(`${BASE_URL}/api/realtime/ack`, JSON.stringify({ messageIds: ids }), receiverHeaders);
          messageOk = check(ack, {
            'message acknowledged': (r) => r.status === 200 && Boolean(r.json('success')),
          });
        }
      }
    }
    messageFlowSuccess.add(messageOk ? 1 : 0);
    if (!messageOk) breakpointErrors.add(1);
  }

  // Optional API control-plane checks. These do not emulate a real WebRTC media call.
  if (PROFILE === 'flow' && __ITER === 0 && __ENV.K6_ENABLE_VOICE === 'true') {
    const voice = http.post(`${BASE_URL}/api/livekit/token`, JSON.stringify({
      room: `k6_load_${__VU}`,
      name: `k6-${__VU}`,
    }), {
      headers: { Authorization: `Bearer ${AUTH_TOKEN}`, 'Content-Type': 'application/json' },
      tags: { flow: 'voice-token' },
    });
    const ok = check(voice, {
      'LiveKit token issued': (r) => r.status === 200 && Boolean(r.json('token')),
    });
    voiceTokenSuccess.add(ok ? 1 : 0);
  }

  // Each opt-in action runs once in the single-VU flow profile. Upload writes to configured storage.
  if (PROFILE === 'flow' && __ITER === 0 && __ENV.K6_ENABLE_UPLOAD === 'true') {
    const upload = http.post(`${BASE_URL}/api/upload`, {
      file: http.file('Ghost Chat k6 upload probe', 'k6-probe.txt', 'text/plain'),
    }, {
      headers: { Authorization: `Bearer ${AUTH_TOKEN}` },
      tags: { flow: 'upload' },
    });
    const ok = check(upload, {
      'file upload stored': (r) => r.status === 200 && Boolean(r.json('downloadUrl')),
    });
    uploadFlowSuccess.add(ok ? 1 : 0);
  }

  // Checkout initialization calls the payment provider. Opt-in is explicit and single-shot.
  if (PROFILE === 'flow' && __ITER === 0 && __ENV.K6_ENABLE_PAYMENT_SANDBOX === 'true') {
    if (__ENV.K6_IYZICO_SANDBOX_CONFIRMED !== 'true') {
      fail('Set K6_IYZICO_SANDBOX_CONFIRMED=true only after confirming the backend uses iyzico sandbox credentials');
    }
    const payment = http.post(`${BASE_URL}/create-payment`, JSON.stringify({
      planId: 'monthly',
      userId: USER_UID,
      userEmail: __ENV.K6_USER_EMAIL || 'k6-load-test@example.invalid',
      userName: 'Ghost K6 Test',
    }), {
      headers: { Authorization: `Bearer ${AUTH_TOKEN}`, 'Content-Type': 'application/json' },
      tags: { flow: 'payment-sandbox' },
    });
    const ok = check(payment, {
      'sandbox checkout initialized': (r) => r.status === 200 && Boolean(r.json('checkoutFormUrl')),
    });
    paymentSandboxSuccess.add(ok ? 1 : 0);
  }

  // Sample WebSocket connection/auth separately from every HTTP iteration.
  if (__ITER % WS_SAMPLE_EVERY === 0) {
    const t0 = Date.now();
    let authRecorded = false;
    const res = ws.connect(WS_URL, {}, function (socket) {
      socket.on('open', () => {
        wsConnectMs.add(Date.now() - t0);
        if (AUTH_TOKEN) {
          socket.send(JSON.stringify({ type: 'auth', token: AUTH_TOKEN }));
        } else {
          socket.close();
        }
      });
      socket.on('message', (data) => {
        if (AUTH_TOKEN) {
          let authenticated = false;
          try {
            authenticated = JSON.parse(data).type === 'auth_ok';
          } catch (_) {}
          wsAuthSuccessRate.add(authenticated ? 1 : 0);
          authRecorded = true;
        }
        socket.close();
      });
      socket.setTimeout(() => {
        socket.close();
      }, 1500);
    });
    const ok = res && (res.status === 101 || res.status === 0);
    wsSuccessRate.add(ok ? 1 : 0);
    if (AUTH_TOKEN && ok && !authRecorded) wsAuthSuccessRate.add(0);
  }

  sleep(0.2);
}

export function handleSummary(data) {
  const outDir = __ENV.OUT_DIR || 'tests/load/results/latest';
  const ts = new Date().toISOString();
  const dur = data.metrics.http_req_duration?.values || {};
  const reqs = data.metrics.http_reqs?.values || {};
  const fail = data.metrics.http_req_failed?.values || {};
  const ws = data.metrics.ghost_ws_handshake_success?.values || {};
  const wsAuth = data.metrics.ghost_ws_auth_success?.values || {};
  const messages = data.metrics.ghost_message_flow_success?.values || {};
  const voice = data.metrics.ghost_voice_token_success?.values || {};
  const uploads = data.metrics.ghost_upload_flow_success?.values || {};
  const payments = data.metrics.ghost_payment_sandbox_success?.values || {};

  const html = `<!DOCTYPE html>
<html lang="tr"><head><meta charset="utf-8"><title>Ghost Chat k6 Test Evidence</title>
<style>
  body{font-family:Segoe UI,sans-serif;background:#0B0E14;color:#F8FAFC;padding:32px;max-width:920px;margin:auto}
  .card{background:#141923;border:1px solid #263042;border-radius:14px;padding:22px;margin-bottom:18px}
  table{width:100%;border-collapse:collapse}
  th,td{padding:10px 12px;border-bottom:1px solid #263042;text-align:left}
  .badge{display:inline-block;padding:4px 10px;border-radius:999px;background:#166534;color:#DCFCE7;font-size:12px;font-weight:700}
</style></head>
<body>
  <div class="card">
    <span class="badge">Self-run test evidence — not a certification</span>
    <h1>Ghost Chat — Yük &amp; Stres Testi Raporu</h1>
    <p>Zaman Damgası (UTC): <b>${ts}</b> | Profil: <b>${PROFILE}</b> | Hedef: <b>${BASE_URL}</b></p>
  </div>
  <div class="card">
    <h2>Temel Performans Metrikleri</h2>
    <table>
      <tr><th>Metrik</th><th>Değer</th></tr>
      <tr><td>Toplam HTTP İsteği</td><td>${reqs.count ?? 0} (${(reqs.rate ?? 0).toFixed(1)} req/s)</td></tr>
      <tr><td>Hata Oranı</td><td>${((fail.rate ?? 0) * 100).toFixed(3)}%</td></tr>
      <tr><td>P50 (Medyan) Gecikme</td><td>${(dur.med ?? 0).toFixed(2)} ms</td></tr>
      <tr><td>P95 Gecikme</td><td>${(dur['p(95)'] ?? 0).toFixed(2)} ms</td></tr>
      <tr><td>P99 Gecikme</td><td>${(dur['p(99)'] ?? 0).toFixed(2)} ms</td></tr>
      <tr><td>Maksimum Gecikme</td><td>${(dur.max ?? 0).toFixed(2)} ms</td></tr>
      <tr><td>WebSocket bağlantı handshake başarısı</td><td>${((ws.rate ?? 0) * 100).toFixed(2)}%</td></tr>
      <tr><td>WebSocket uygulama kimlik doğrulaması</td><td>${wsAuth.rate == null ? 'token ile çalıştırılmadı' : `${(wsAuth.rate * 100).toFixed(2)}%`}</td></tr>
      <tr><td>Mesaj enqueue/drain/ack başarı oranı</td><td>${messages.rate == null ? 'çalıştırılmadı' : `${(messages.rate * 100).toFixed(2)}%`}</td></tr>
      <tr><td>LiveKit token API</td><td>${voice.rate == null ? 'çalıştırılmadı' : `${(voice.rate * 100).toFixed(2)}%`}</td></tr>
      <tr><td>Dosya yükleme (Storage yazımı)</td><td>${uploads.rate == null ? 'çalıştırılmadı' : `${(uploads.rate * 100).toFixed(2)}%`}</td></tr>
      <tr><td>iyzico sandbox checkout başlatma</td><td>${payments.rate == null ? 'çalıştırılmadı' : `${(payments.rate * 100).toFixed(2)}%`}</td></tr>
    </table>
  </div>
</body></html>`;

  return {
    [`${outDir}/k6_summary.json`]: JSON.stringify(data, null, 2),
    [`${outDir}/k6_report.html`]: html,
  };
}
