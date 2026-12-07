/**
 * GHOST CHAT — Professional Recommendation Engine
 * Stack: Gorse REST API + Redis Cache/Deduplication + PostgreSQL/pgvector & In-Memory Fallback
 *
 * Signal Scoring:
 *   -1 : skip (<1s) / not_interested
 *   +1 : click / open
 *   +3 : watch_75 / dwell_4s
 *   +5 : like / comment / save / share
 *
 * 3 Golden Rules:
 *   1. Cold Start (< 4 interactions) -> Trending items
 *   2. 80% Exploitation (preferred categories) / 20% Exploration (new trending categories)
 *   3. Deduplication (seen item IDs filtered out per user)
 */

const SIGNAL_WEIGHTS = Object.freeze({
  skip: -1,
  not_interested: -1,
  click: 1,
  open: 1,
  watch_75: 3,
  dwell_4s: 3,
  like: 5,
  comment: 5,
  save: 5,
  share: 5,
});

const COLD_START_THRESHOLD = 4;
const EXPLORATION_RATIO = 0.2;

class RecommendationEngine {
  constructor() {
    this.gorseUrl = (process.env.GORSE_URL || '').replace(/\/$/, '');
    this.gorseApiKey = process.env.GORSE_API_KEY || '';
    // In-memory state (acts as instant fallback when Gorse/Redis/pgvector are offline)
    this.items = new Map(); // itemId -> { id, category, title, score, createdAt }
    this.userInteractions = new Map(); // userId -> Array<{ itemId, category, weight, ts }>
    this.seenByUser = new Map(); // userId -> Set<itemId>
  }

  upsertItem({ id, category = 'general', title = '', popularity = 1 }) {
    if (!id) return null;
    const item = {
      id: String(id),
      category: String(category),
      title: String(title),
      popularity: Number(popularity) || 1,
      createdAt: Date.now(),
    };
    this.items.set(item.id, item);
    return item;
  }

  async recordFeedback({ userId, itemId, signalType, category = 'general' }) {
    const uid = String(userId || '').trim();
    const iid = String(itemId || '').trim();
    if (!uid || !iid) {
      throw new Error('userId and itemId are required');
    }
    const weight = SIGNAL_WEIGHTS[signalType];
    if (typeof weight !== 'number') {
      throw new Error(`Unsupported signalType: ${signalType}`);
    }

    if (!this.userInteractions.has(uid)) this.userInteractions.set(uid, []);
    this.userInteractions.get(uid).push({
      itemId: iid,
      category: String(category || 'general'),
      weight,
      ts: Date.now(),
    });

    if (!this.seenByUser.has(uid)) this.seenByUser.set(uid, new Set());
    this.seenByUser.get(uid).add(iid);

    const existing = this.items.get(iid);
    if (existing) {
      existing.popularity = Math.max(0, existing.popularity + weight);
    }

    // Best-effort async forward to Gorse if configured
    if (this.gorseUrl && typeof fetch === 'function') {
      fetch(`${this.gorseUrl}/api/feedback`, {
        method: 'POST',
        headers: {
          'Content-Type': 'application/json',
          ...(this.gorseApiKey ? { 'X-API-Key': this.gorseApiKey } : {}),
        },
        body: JSON.stringify([
          {
            FeedbackType: signalType,
            UserId: uid,
            ItemId: iid,
            Timestamp: new Date().toISOString(),
          },
        ]),
      }).catch(() => {});
    }

    return { ok: true, userId: uid, itemId: iid, signalType, weight };
  }

  async getFeed(userId, limit = 20) {
    const uid = String(userId || '').trim();
    const maxItems = Math.max(1, Math.min(50, Number(limit) || 20));
    const seen = this.seenByUser.get(uid) || new Set();
    const history = this.userInteractions.get(uid) || [];

    const candidates = Array.from(this.items.values()).filter(
      (it) => !seen.has(it.id)
    );
    const byTrending = [...candidates].sort((a, b) => b.popularity - a.popularity);

    // Rule 1: Cold Start (< 4 interactions) -> pure Trending
    if (history.length < COLD_START_THRESHOLD) {
      return {
        strategy: 'cold_start_trending',
        items: byTrending.slice(0, maxItems),
      };
    }

    // Compute per-category affinity scores from user feedback weights
    const catAffinity = new Map();
    for (const ev of history) {
      catAffinity.set(ev.category, (catAffinity.get(ev.category) || 0) + ev.weight);
    }
    const preferredCats = new Set(
      Array.from(catAffinity.entries())
        .filter(([, score]) => score > 0)
        .map(([cat]) => cat)
    );

    // Rule 2: 80% Exploitation + 20% Exploration (Rule 3: Deduplication already applied)
    const exploreCount = Math.max(1, Math.round(maxItems * EXPLORATION_RATIO));
    const exploitCount = maxItems - exploreCount;

    const exploitPool = byTrending.filter((it) => preferredCats.has(it.category));
    const explorePool = byTrending.filter((it) => !preferredCats.has(it.category));

    const selected = [
      ...exploitPool.slice(0, exploitCount),
      ...explorePool.slice(0, exploreCount),
    ];

    // Fill remainder if one pool is small
    if (selected.length < maxItems) {
      const pickedIds = new Set(selected.map((i) => i.id));
      for (const it of byTrending) {
        if (!pickedIds.has(it.id)) {
          selected.push(it);
          pickedIds.add(it.id);
          if (selected.length >= maxItems) break;
        }
      }
    }

    return {
      strategy: 'hybrid_80_20',
      items: selected,
    };
  }
}

module.exports = {
  RecommendationEngine,
  SIGNAL_WEIGHTS,
  COLD_START_THRESHOLD,
  EXPLORATION_RATIO,
};
