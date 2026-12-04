/**
 * Ghost Chat - Elasticsearch Tam-Metin Arama Motoru İstemcisi
 *
 * - Sunucu içi kanal mesajları, genel gönderiler, kullanıcılar ve sunucular için
 *   Türkçe karakter katlamalı (İ/ı/ş/ğ/ü/ö/ç) Elasticsearch indeksleme ve sorgulama.
 * - ELASTICSEARCH_URL yapılandırılmamışsa süreç içi ters indeks (in-memory fallback)
 *   ile test ve geliştirme ortamlarında kesintisiz çalışır.
 */

const TURKISH_INDEX_SETTINGS = {
  settings: {
    number_of_shards: 1,
    number_of_replicas: 0,
    analysis: {
      analyzer: {
        turkish_ghost: {
          type: 'custom',
          tokenizer: 'standard',
          filter: ['turkish_lowercase', 'asciifolding'],
        },
      },
      filter: {
        turkish_lowercase: {
          type: 'lowercase',
          language: 'turkish',
        },
      },
    },
  },
  mappings: {
    properties: {
      id: { type: 'keyword' },
      entityType: { type: 'keyword' },
      serverId: { type: 'keyword' },
      channelId: { type: 'keyword' },
      authorUid: { type: 'keyword' },
      authorName: { type: 'text', analyzer: 'turkish_ghost' },
      title: { type: 'text', analyzer: 'turkish_ghost' },
      content: { type: 'text', analyzer: 'turkish_ghost' },
      tags: { type: 'keyword' },
      createdAt: { type: 'date' },
    },
  },
};

const localIndex = new Map(); // `${index}:${id}` -> doc

function normalizeTurkish(str) {
  return String(str || '')
    .replace(/İ/g, 'i')
    .replace(/I/g, 'i')
    .replace(/ı/g, 'i')
    .replace(/Ş/g, 's')
    .replace(/ş/g, 's')
    .replace(/Ğ/g, 'g')
    .replace(/ğ/g, 'g')
    .replace(/Ü/g, 'u')
    .replace(/ü/g, 'u')
    .replace(/Ö/g, 'o')
    .replace(/ö/g, 'o')
    .replace(/Ç/g, 'c')
    .replace(/ç/g, 'c')
    .toLowerCase()
    .trim();
}

function isElasticsearchConfigured() {
  return Boolean(process.env.ELASTICSEARCH_URL && process.env.ELASTICSEARCH_URL.trim());
}

function getBaseUrl() {
  return String(process.env.ELASTICSEARCH_URL || '').replace(/\/+$/, '');
}

function buildHeaders() {
  const headers = { 'Content-Type': 'application/json' };
  if (process.env.ELASTICSEARCH_API_KEY) {
    headers.Authorization = `ApiKey ${process.env.ELASTICSEARCH_API_KEY.trim()}`;
  } else if (process.env.ELASTICSEARCH_USERNAME && process.env.ELASTICSEARCH_PASSWORD) {
    const basic = Buffer.from(
      `${process.env.ELASTICSEARCH_USERNAME}:${process.env.ELASTICSEARCH_PASSWORD}`
    ).toString('base64');
    headers.Authorization = `Basic ${basic}`;
  }
  return headers;
}

async function ensureIndices() {
  if (!isElasticsearchConfigured()) return { ok: true, mode: 'local-fallback' };
  const indices = ['ghost_messages', 'ghost_posts', 'ghost_servers', 'ghost_users'];
  for (const idx of indices) {
    try {
      const check = await fetch(`${getBaseUrl()}/${idx}`, {
        method: 'HEAD',
        headers: buildHeaders(),
      });
      if (check.status === 404) {
        await fetch(`${getBaseUrl()}/${idx}`, {
          method: 'PUT',
          headers: buildHeaders(),
          body: JSON.stringify(TURKISH_INDEX_SETTINGS),
        });
      }
    } catch (_) {}
  }
  return { ok: true, mode: 'elasticsearch', indices };
}

async function indexDocument(indexName, id, doc) {
  const safeIndex = String(indexName || 'ghost_messages').replace(/[^a-z0-9_-]/gi, '');
  const safeId = String(id || '').trim().slice(0, 128);
  if (!safeId) return false;

  const normalizedDoc = {
    ...doc,
    id: safeId,
    indexedAt: new Date().toISOString(),
  };

  if (isElasticsearchConfigured()) {
    try {
      const res = await fetch(
        `${getBaseUrl()}/${encodeURIComponent(safeIndex)}/_doc/${encodeURIComponent(safeId)}`,
        {
          method: 'PUT',
          headers: buildHeaders(),
          body: JSON.stringify(normalizedDoc),
          signal: AbortSignal.timeout(2500),
        }
      );
      return res.ok;
    } catch (_) {
      // Fall through to local index
    }
  }

  localIndex.set(`${safeIndex}:${safeId}`, normalizedDoc);
  return true;
}

async function searchDocuments({
  index = 'ghost_messages',
  q = '',
  serverId = null,
  channelId = null,
  authorUid = null,
  limit = 25,
} = {}) {
  const cleanQ = String(q || '').trim().slice(0, 120);
  const safeLimit = Math.max(1, Math.min(50, Number(limit) || 25));

  if (isElasticsearchConfigured()) {
    try {
      const must = [];
      const filter = [];
      if (cleanQ) {
        must.push({
          multi_match: {
            query: cleanQ,
            fields: ['content^3', 'title^2', 'authorName^1.5'],
            fuzziness: 'AUTO',
          },
        });
      } else {
        must.push({ match_all: {} });
      }
      if (serverId) filter.push({ term: { serverId: String(serverId) } });
      if (channelId) filter.push({ term: { channelId: String(channelId) } });
      if (authorUid) filter.push({ term: { authorUid: String(authorUid) } });

      const body = {
        size: safeLimit,
        query: { bool: { must, filter } },
        sort: [{ _score: 'desc' }, { createdAt: { order: 'desc', unmapped_type: 'date' } }],
      };

      const res = await fetch(`${getBaseUrl()}/${encodeURIComponent(index)}/_search`, {
        method: 'POST',
        headers: buildHeaders(),
        body: JSON.stringify(body),
        signal: AbortSignal.timeout(2500),
      });
      if (res.ok) {
        const json = await res.json();
        const hits = Array.isArray(json?.hits?.hits) ? json.hits.hits : [];
        return {
          engine: 'elasticsearch',
          total: Number(json?.hits?.total?.value ?? hits.length),
          hits: hits.map((h) => ({ id: h._id, score: h._score, ...h._source })),
        };
      }
    } catch (_) {
      // Fallback to local inverted scan
    }
  }

  const needle = normalizeTurkish(cleanQ);
  const tokens = needle ? needle.split(/\s+/).filter(Boolean) : [];
  const matched = [];
  for (const [k, doc] of localIndex.entries()) {
    if (!k.startsWith(`${index}:`)) continue;
    if (serverId && doc.serverId !== serverId) continue;
    if (channelId && doc.channelId !== channelId) continue;
    if (authorUid && doc.authorUid !== authorUid) continue;
    if (tokens.length > 0) {
      const hay = normalizeTurkish(
        `${doc.title || ''} ${doc.content || ''} ${doc.authorName || ''}`
      );
      if (!tokens.every((t) => hay.includes(t))) continue;
    }
    matched.push(doc);
  }
  matched.sort((a, b) => String(b.createdAt || '').localeCompare(String(a.createdAt || '')));
  return {
    engine: 'local-fallback',
    total: matched.length,
    hits: matched.slice(0, safeLimit),
  };
}

async function pingElasticsearch() {
  if (!isElasticsearchConfigured()) {
    return { ok: true, mode: 'local-fallback', indexedDocs: localIndex.size };
  }
  try {
    const res = await fetch(`${getBaseUrl()}/_cluster/health`, {
      headers: buildHeaders(),
      signal: AbortSignal.timeout(1500),
    });
    if (!res.ok) return { ok: false, mode: 'elasticsearch', status: res.status };
    const data = await res.json();
    return { ok: true, mode: 'elasticsearch', clusterStatus: data.status };
  } catch (err) {
    return { ok: false, mode: 'elasticsearch-error', error: err.message };
  }
}

function clearLocalIndex() {
  localIndex.clear();
}

module.exports = {
  TURKISH_INDEX_SETTINGS,
  normalizeTurkish,
  isElasticsearchConfigured,
  ensureIndices,
  indexDocument,
  searchDocuments,
  pingElasticsearch,
  clearLocalIndex,
};
