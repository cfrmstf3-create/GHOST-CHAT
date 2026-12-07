/**
 * Mnesia & Erlang/BEAM İlhamlı Bellek İçi (In-Memory) Yönlendirme Tablosu,
 * Geçici Çevrimdışı Teslimat Kuyruğu ve İzole Hata Süpervizörü.
 *
 * - Yönlendirme / çevrimiçi durum (presence, typing, aktif düğüm) sıfır disk
 *   gecikmesiyle doğrudan RAM'de tutulur.
 * - Çevrimdışı alıcıya giden mesajlar yalnızca teslim edilene kadar geçici
 *   kuyrukta bekletilir; alıcı ACK gönderdiğinde anında bellekten silinir.
 * - Her bağlantı/işlem izole hata sınırı (supervisor) içinde yürütülür.
 */

const crypto = require('crypto');

const NODE_ID = process.env.GHOST_NODE_ID || `beam_node_${process.pid}`;
const MAX_QUEUED_PER_USER = 500;
const PRESENCE_TTL_MS = 90 * 1000;

class InMemoryRouter {
  constructor() {
    /** @type {Map<string, {uid:string, nodeId:string, status:string, typingTo:string|null, lastSeen:number}>} */
    this.presenceTable = new Map();
    /** @type {Map<string, Map<string, {id:string, senderUid:string, receiverUid:string, payload:object, binaryB64:string|null, queuedAt:number}>>} */
    this.ephemeralQueue = new Map();
    this.stats = {
      enqueuedTotal: 0,
      ackedPurgedTotal: 0,
      isolatedFaults: 0,
    };
  }

  /**
   * Erlang supervisor yaklaşımı: tek bir kullanıcı/istek hatasını izole eder.
   */
  async runIsolated(scope, fn) {
    try {
      return await fn();
    } catch (err) {
      this.stats.isolatedFaults += 1;
      console.error(`🛡️ [Supervisor:${scope}] İzole hata yakalandı ve kurtarıldı:`, err.message);
      return { isolatedError: true, error: err.message };
    }
  }

  setPresence(uid, { status = 'online', typingTo = null } = {}) {
    const cleanUid = String(uid || '').trim();
    if (!cleanUid) return null;
    const entry = {
      uid: cleanUid,
      nodeId: NODE_ID,
      status: String(status || 'online').slice(0, 24),
      typingTo: typingTo ? String(typingTo).slice(0, 128) : null,
      lastSeen: Date.now(),
    };
    this.presenceTable.set(cleanUid, entry);
    return entry;
  }

  getPresence(uid) {
    const entry = this.presenceTable.get(String(uid || '').trim());
    if (!entry) return { uid, online: false, status: 'offline', nodeId: null, lastSeen: null };
    const online = Date.now() - entry.lastSeen < PRESENCE_TTL_MS && entry.status !== 'offline';
    return {
      ...entry,
      online,
    };
  }

  enqueueEphemeral({ id, senderUid, receiverUid, payload, binaryB64 = null }) {
    const msgId = String(id || '').trim() || `eph_${crypto.randomBytes(8).toString('hex')}`;
    const target = String(receiverUid || '').trim();
    if (!target) throw new Error('receiverUid gerekli');

    if (!this.ephemeralQueue.has(target)) {
      this.ephemeralQueue.set(target, new Map());
    }
    const bucket = this.ephemeralQueue.get(target);
    if (bucket.size >= MAX_QUEUED_PER_USER) {
      const oldestKey = bucket.keys().next().value;
      if (oldestKey) bucket.delete(oldestKey);
    }

    const item = {
      id: msgId,
      senderUid: String(senderUid || ''),
      receiverUid: target,
      payload: payload || {},
      binaryB64,
      queuedAt: Date.now(),
    };
    bucket.set(msgId, item);
    this.stats.enqueuedTotal += 1;
    return item;
  }

  drainQueue(receiverUid) {
    const bucket = this.ephemeralQueue.get(String(receiverUid || '').trim());
    if (!bucket) return [];
    return Array.from(bucket.values()).sort((a, b) => a.queuedAt - b.queuedAt);
  }

  ackAndPurge(receiverUid, messageIds) {
    const bucket = this.ephemeralQueue.get(String(receiverUid || '').trim());
    if (!bucket || !Array.isArray(messageIds)) return 0;
    let purged = 0;
    for (const id of messageIds) {
      if (bucket.delete(String(id))) {
        purged += 1;
      }
    }
    if (bucket.size === 0) {
      this.ephemeralQueue.delete(String(receiverUid || '').trim());
    }
    this.stats.ackedPurgedTotal += purged;
    return purged;
  }

  getStats() {
    let pendingCount = 0;
    for (const bucket of this.ephemeralQueue.values()) {
      pendingCount += bucket.size;
    }
    return {
      nodeId: NODE_ID,
      activePresenceEntries: this.presenceTable.size,
      pendingEphemeralUsers: this.ephemeralQueue.size,
      pendingEphemeralMessages: pendingCount,
      ...this.stats,
    };
  }
}

const routerInstance = new InMemoryRouter();

module.exports = {
  InMemoryRouter,
  routerInstance,
};
