/**
 * Ghost Chat - Prometheus Metrik Toplayıcı (/metrics)
 *
 * Sıfır harici bağımlılıkla Prometheus 0.0.4 metin formatında HTTP gecikmesi,
 * WebSocket bağlantıları, Redis önbellek isabet oranı, moderasyon kararları
 * ve Read-States ACK metriklerini dışa aktarır.
 */

const counters = {
  httpRequests: new Map(), // `${method}|${route}|${status}` -> count
  redisHits: 0,
  redisMisses: 0,
  moderationDecisions: new Map(), // `${action}|${engine}` -> count
  readStateAcks: 0,
  searchQueries: new Map(), // `${engine}` -> count
};

const LATENCY_BUCKETS = [5, 15, 50, 150, 500, 1500];
const latencyCounts = new Array(LATENCY_BUCKETS.length + 1).fill(0);
let latencySum = 0;
let latencyTotal = 0;
let activeWsConnections = 0;

function incMap(map, key, by = 1) {
  map.set(key, (map.get(key) || 0) + by);
}

function recordHttpRequest(method, route, status, durationMs) {
  const cleanRoute = String(route || 'unknown').replace(/"/g, '').slice(0, 64);
  incMap(counters.httpRequests, `${method}|${cleanRoute}|${status}`);
  const ms = Number(durationMs) || 0;
  latencySum += ms;
  latencyTotal += 1;
  for (let i = 0; i < LATENCY_BUCKETS.length; i += 1) {
    if (ms <= LATENCY_BUCKETS[i]) {
      latencyCounts[i] += 1;
    }
  }
  latencyCounts[LATENCY_BUCKETS.length] += 1;
}

function recordRedisHit() {
  counters.redisHits += 1;
}

function recordRedisMiss() {
  counters.redisMisses += 1;
}

function recordModeration(action, engine = 'node') {
  incMap(counters.moderationDecisions, `${action}|${engine}`);
}

function recordReadStateAck() {
  counters.readStateAcks += 1;
}

function recordSearchQuery(engine = 'local-fallback') {
  incMap(counters.searchQueries, engine);
}

function setActiveWsConnections(count) {
  activeWsConnections = Math.max(0, Number(count) || 0);
}

function metricsMiddleware(req, res, next) {
  const start = process.hrtime.bigint();
  res.on('finish', () => {
    const durationMs = Number(process.hrtime.bigint() - start) / 1e6;
    const route = req.baseUrl ? `${req.baseUrl}${req.route?.path || ''}` : req.path;
    recordHttpRequest(req.method, route, res.statusCode, durationMs);
  });
  next();
}

function renderPrometheusMetrics() {
  const lines = [];
  const mem = process.memoryUsage();

  lines.push('# HELP ghost_process_uptime_seconds Backend process uptime in seconds.');
  lines.push('# TYPE ghost_process_uptime_seconds gauge');
  lines.push(`ghost_process_uptime_seconds ${process.uptime().toFixed(2)}`);

  lines.push('# HELP ghost_process_resident_memory_bytes Resident set size in bytes.');
  lines.push('# TYPE ghost_process_resident_memory_bytes gauge');
  lines.push(`ghost_process_resident_memory_bytes ${mem.rss}`);

  lines.push('# HELP ghost_ws_active_connections Active WebSocket connections.');
  lines.push('# TYPE ghost_ws_active_connections gauge');
  lines.push(`ghost_ws_active_connections ${activeWsConnections}`);

  lines.push('# HELP ghost_redis_cache_hits_total Redis cache hit count.');
  lines.push('# TYPE ghost_redis_cache_hits_total counter');
  lines.push(`ghost_redis_cache_hits_total ${counters.redisHits}`);

  lines.push('# HELP ghost_redis_cache_misses_total Redis cache miss count.');
  lines.push('# TYPE ghost_redis_cache_misses_total counter');
  lines.push(`ghost_redis_cache_misses_total ${counters.redisMisses}`);

  lines.push('# HELP ghost_read_state_acks_total Read-State acknowledgements processed.');
  lines.push('# TYPE ghost_read_state_acks_total counter');
  lines.push(`ghost_read_state_acks_total ${counters.readStateAcks}`);

  lines.push('# HELP ghost_http_requests_total Total HTTP requests by method, route and status.');
  lines.push('# TYPE ghost_http_requests_total counter');
  for (const [key, val] of counters.httpRequests.entries()) {
    const [method, route, status] = key.split('|');
    lines.push(
      `ghost_http_requests_total{method="${method}",route="${route}",status="${status}"} ${val}`
    );
  }

  lines.push('# HELP ghost_http_request_duration_ms HTTP request duration histogram in ms.');
  lines.push('# TYPE ghost_http_request_duration_ms histogram');
  for (let i = 0; i < LATENCY_BUCKETS.length; i += 1) {
    lines.push(
      `ghost_http_request_duration_ms_bucket{le="${LATENCY_BUCKETS[i]}"} ${latencyCounts[i]}`
    );
  }
  lines.push(`ghost_http_request_duration_ms_bucket{le="+Inf"} ${latencyCounts[LATENCY_BUCKETS.length]}`);
  lines.push(`ghost_http_request_duration_ms_sum ${latencySum.toFixed(2)}`);
  lines.push(`ghost_http_request_duration_ms_count ${latencyTotal}`);

  lines.push('# HELP ghost_moderation_decisions_total AI moderation decisions by action and engine.');
  lines.push('# TYPE ghost_moderation_decisions_total counter');
  for (const [key, val] of counters.moderationDecisions.entries()) {
    const [action, engine] = key.split('|');
    lines.push(`ghost_moderation_decisions_total{action="${action}",engine="${engine}"} ${val}`);
  }

  lines.push('# HELP ghost_search_queries_total Search queries by backend engine.');
  lines.push('# TYPE ghost_search_queries_total counter');
  for (const [engine, val] of counters.searchQueries.entries()) {
    lines.push(`ghost_search_queries_total{engine="${engine}"} ${val}`);
  }

  return `${lines.join('\n')}\n`;
}

module.exports = {
  metricsMiddleware,
  renderPrometheusMetrics,
  recordHttpRequest,
  recordRedisHit,
  recordRedisMiss,
  recordModeration,
  recordReadStateAck,
  recordSearchQuery,
  setActiveWsConnections,
};
