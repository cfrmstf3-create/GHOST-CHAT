#!/usr/bin/env node
/**
 * Ghost Chat - Gerçek HTTP + Binary WebSocket Yük & Gecikme Testi (Load Benchmark)
 *
 * Kullanım:
 *   npm run load-test
 */

const { WebSocket } = require('ws');
const { app } = require('../server');
const { attachWebSocketServer } = require('../realtime/wsServer');
const { encodeFrame, encodeEtfMap } = require('../realtime/binaryFrameCodec');

const HTTP_REQUESTS = Number(process.env.LOAD_HTTP_COUNT || 400);
const HTTP_CONCURRENCY = Number(process.env.LOAD_HTTP_CONCURRENCY || 40);
const WS_CLIENTS = Number(process.env.LOAD_WS_CLIENTS || 100);

function percentile(sorted, p) {
  if (!sorted.length) return 0;
  const idx = Math.min(sorted.length - 1, Math.floor((p / 100) * sorted.length));
  return sorted[idx];
}

async function runHttpBenchmark(baseUrl) {
  const latencies = [];
  let errors = 0;
  let nextIdx = 0;
  const startAll = process.hrtime.bigint();

  async function worker() {
    while (true) {
      const idx = nextIdx++;
      if (idx >= HTTP_REQUESTS) break;
      const t0 = process.hrtime.bigint();
      try {
        const res = await fetch(`${baseUrl}/metrics`);
        if (!res.ok) errors += 1;
        await res.text();
      } catch (_) {
        errors += 1;
      }
      const ms = Number(process.hrtime.bigint() - t0) / 1e6;
      latencies.push(ms);
    }
  }

  await Promise.all(Array.from({ length: HTTP_CONCURRENCY }, () => worker()));
  const totalSec = Number(process.hrtime.bigint() - startAll) / 1e9;
  latencies.sort((a, b) => a - b);

  return {
    requests: HTTP_REQUESTS,
    concurrency: HTTP_CONCURRENCY,
    errors,
    rps: Math.round(HTTP_REQUESTS / Math.max(0.001, totalSec)),
    p50Ms: Number(percentile(latencies, 50).toFixed(2)),
    p95Ms: Number(percentile(latencies, 95).toFixed(2)),
    p99Ms: Number(percentile(latencies, 99).toFixed(2)),
  };
}

async function runWsBenchmark(port) {
  const startAll = process.hrtime.bigint();
  let connected = 0;
  let acked = 0;
  let errors = 0;

  const tasks = Array.from({ length: WS_CLIENTS }, (_, i) => {
    return new Promise((resolve) => {
      const ws = new WebSocket(`ws://127.0.0.1:${port}/ws?token=load_user_${i}`);
      const timer = setTimeout(() => {
        errors += 1;
        ws.terminate();
        resolve();
      }, 6000);

      ws.on('open', () => {
        connected += 1;
        // Yarısı FunXMPP ikili çerçeve, yarısı Erlpack ETF gönderir
        const payload =
          i % 2 === 0
            ? encodeFrame({ type: 'ping', id: `p_${i}` })
            : encodeEtfMap({ type: 'ping', id: `p_${i}` });
        ws.send(payload);
      });

      ws.on('message', () => {
        acked += 1;
        clearTimeout(timer);
        ws.close();
        resolve();
      });

      ws.on('error', () => {
        errors += 1;
        clearTimeout(timer);
        resolve();
      });
    });
  });

  await Promise.all(tasks);
  const totalMs = Number(process.hrtime.bigint() - startAll) / 1e6;
  return {
    clients: WS_CLIENTS,
    connected,
    acked,
    errors,
    durationMs: Math.round(totalMs),
  };
}

async function main() {
  const server = await new Promise((resolve) => {
    const s = app.listen(0, () => resolve(s));
  });
  attachWebSocketServer(server, {
    verifyToken: async (tok) => ({ uid: tok || 'load_guest' }),
  });

  const { port } = server.address();
  const baseUrl = `http://127.0.0.1:${port}`;

  try {
    const httpStats = await runHttpBenchmark(baseUrl);
    const wsStats = await runWsBenchmark(port);
    const memMb = Number((process.memoryUsage().rss / (1024 * 1024)).toFixed(1));

    console.log('\n🚀 Ghost Chat v4.1.0 Gerçek Yük Testi Sonuçları:');
    console.log('HTTP (/metrics):', JSON.stringify(httpStats));
    console.log('WebSocket (/ws FunXMPP+Erlpack):', JSON.stringify(wsStats));
    console.log(`Process RSS Bellek: ${memMb} MB\n`);

    if (httpStats.errors > 0 || wsStats.errors > 0 || wsStats.connected < WS_CLIENTS) {
      process.exitCode = 1;
    }
  } finally {
    await new Promise((resolve) => server.close(resolve));
  }
}

main().catch((err) => {
  console.error('❌ Load test hatası:', err);
  process.exit(1);
});
