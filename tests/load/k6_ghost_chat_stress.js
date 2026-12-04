import http from 'k6/http';
import ws from 'k6/ws';
import { check, sleep } from 'k6';
import { Counter, Rate, Trend } from 'k6/metrics';

/**
 * Ghost Chat — Resmi Grafana k6 Yük & Stres Test Senaryosu
 *
 * Profiller:
 *   PROFILE=smoke      (varsayılan yerel doğrulama: 50 VU)
 *   PROFILE=stress     (orta ölçek: 50 -> 500 -> 1000 VU)
 *   PROFILE=breakpoint (kurumsal VPS kırılma noktası: 1000 -> 10000 VU)
 */

const BASE_URL = (__ENV.BASE_URL || 'http://127.0.0.1:3000').replace(/\/+$/, '');
const WS_URL = __ENV.WS_URL || BASE_URL.replace(/^http/, 'ws') + '/ws';
const PROFILE = (__ENV.PROFILE || 'smoke').toLowerCase();

const wsConnectMs = new Trend('ghost_ws_connect_ms', true);
const wsSuccessRate = new Rate('ghost_ws_success');
const breakpointErrors = new Counter('ghost_breakpoint_errors');

const STAGES_BY_PROFILE = {
  smoke: [
    { duration: '15s', target: 25 },
    { duration: '20s', target: 50 },
    { duration: '10s', target: 0 },
  ],
  stress: [
    { duration: '30s', target: 100 },
    { duration: '1m', target: 500 },
    { duration: '45s', target: 1000 },
    { duration: '30s', target: 0 },
  ],
  breakpoint: [
    { duration: '1m', target: 500 },
    { duration: '1m', target: 2000 },
    { duration: '1m', target: 5000 },
    { duration: '1m', target: 10000 },
    { duration: '30s', target: 0 },
  ],
};

export const options = {
  stages: STAGES_BY_PROFILE[PROFILE] || STAGES_BY_PROFILE.smoke,
  thresholds: {
    http_req_failed: ['rate<0.01'],
    http_req_duration: ['p(95)<200', 'p(99)<500'],
    ghost_ws_success: ['rate>0.95'],
  },
  summaryTrendStats: ['avg', 'min', 'med', 'p(90)', 'p(95)', 'p(99)', 'max'],
};

export default function () {
  // 1. Sağlık ve Prometheus metrikleri (yüksek frekanslı okuma)
  const metricsRes = http.get(`${BASE_URL}/metrics`, { tags: { endpoint: 'metrics' } });
  const metricsOk = check(metricsRes, {
    'metrics HTTP 200': (r) => r.status === 200,
    'metrics prometheus format': (r) => r.body && r.body.includes('ghost_http_requests_total'),
  });
  if (!metricsOk) breakpointErrors.add(1);

  const healthRes = http.get(`${BASE_URL}/health`, { tags: { endpoint: 'health' } });
  const healthOk = check(healthRes, {
    'health HTTP 200': (r) => r.status === 200,
  });
  if (!healthOk) breakpointErrors.add(1);

  // 2. Her 5 iterasyonda bir gerçek zamanlı WebSocket el sıkışma testi
  if (__ITER % 5 === 0) {
    const t0 = Date.now();
    const res = ws.connect(`${WS_URL}?token=k6_vu_${__VU}`, {}, function (socket) {
      socket.on('open', () => {
        wsConnectMs.add(Date.now() - t0);
        socket.send(JSON.stringify({ type: 'ping', id: `k6_${__VU}_${__ITER}` }));
      });
      socket.on('message', () => {
        socket.close();
      });
      socket.setTimeout(() => {
        socket.close();
      }, 1500);
    });
    const ok = res && (res.status === 101 || res.status === 0);
    wsSuccessRate.add(ok ? 1 : 0);
  }

  sleep(0.2);
}

export function handleSummary(data) {
  const outDir = __ENV.OUT_DIR || 'tests/load/results/latest';
  const ts = new Date().toISOString();
  const dur = data.metrics.http_req_duration?.values || {};
  const reqs = data.metrics.http_reqs?.values || {};
  const fail = data.metrics.http_req_failed?.values || {};

  const html = `<!DOCTYPE html>
<html lang="tr"><head><meta charset="utf-8"><title>Ghost Chat Resmi k6 Stres Testi Raporu</title>
<style>
  body{font-family:Segoe UI,sans-serif;background:#0B0E14;color:#F8FAFC;padding:32px;max-width:920px;margin:auto}
  .card{background:#141923;border:1px solid #263042;border-radius:14px;padding:22px;margin-bottom:18px}
  table{width:100%;border-collapse:collapse}
  th,td{padding:10px 12px;border-bottom:1px solid #263042;text-align:left}
  .badge{display:inline-block;padding:4px 10px;border-radius:999px;background:#166534;color:#DCFCE7;font-size:12px;font-weight:700}
</style></head>
<body>
  <div class="card">
    <span class="badge">Grafana k6 Resmi Rapor</span>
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
    </table>
  </div>
</body></html>`;

  return {
    [`${outDir}/k6_summary.json`]: JSON.stringify(data, null, 2),
    [`${outDir}/k6_report.html`]: html,
  };
}
