/**
 * Ghost Chat - Gerçek Zamanlı WebSocket Sunucusu (/ws)
 *
 * - FunXMPP ilhamlı kompakt ikili çerçeve (binaryFrameCodec) + JSON desteği
 * - Mnesia tarzı RAM yönlendirme (InMemoryRouter) üzerinden milisaniyelik
 *   arama sinyali (call_signal), yazıyor (typing), çevrimiçi durum (presence)
 *   ve geçici mesaj teslimatı (ephemeral msg + ACK sonrası anında silme)
 * - Her bağlantı için izole hata sınırı (supervisor) ve flood koruması
 */

const { getApps } = require('firebase-admin/app');
const { getAuth } = require('firebase-admin/auth');
const { routerInstance } = require('./inMemoryRouter');
const { encodeFrame, decodeFrame, encodeEtfMap, decodeEtfMap, isEtfBuffer } = require('./binaryFrameCodec');
const metrics = require('../infra/prometheusMetrics');

const MAX_PAYLOAD_BYTES = 64 * 1024;
const AUTH_TIMEOUT_MS = 10000;
const HEARTBEAT_MS = 30000;
const FLOOD_WINDOW_MS = 5000;
const FLOOD_MAX_FRAMES = 30;

async function defaultVerifyToken(token) {
  if (!token || getApps().length === 0) return null;
  try {
    const decoded = await getAuth().verifyIdToken(token);
    return { uid: decoded.uid, email: decoded.email || null };
  } catch (_) {
    return null;
  }
}

function parseIncomingMessage(raw, isBinary) {
  if (Buffer.isBuffer(raw) && isEtfBuffer(raw)) {
    return { frame: decodeEtfMap(raw), binary: true, format: 'erlpack' };
  }
  if (isBinary || (Buffer.isBuffer(raw) && raw.length >= 3 && raw[0] === 0x47 && raw[1] === 0x43 && raw[2] === 0x01)) {
    return { frame: decodeFrame(raw), binary: true, format: 'funxmpp' };
  }
  const text = Buffer.isBuffer(raw) ? raw.toString('utf8') : String(raw);
  const parsed = JSON.parse(text);
  if (!parsed || typeof parsed !== 'object') {
    throw new Error('Geçersiz JSON çerçevesi');
  }
  return { frame: parsed, binary: false, format: 'json' };
}

function sendFrame(ws, frame, preferBinary = true, format = 'funxmpp') {
  if (ws.readyState !== 1) return false;
  if (preferBinary && format === 'erlpack') {
    ws.send(encodeEtfMap(frame), { binary: true });
    return true;
  }
  try {
    if (preferBinary) {
      ws.send(encodeFrame(frame), { binary: true });
    } else {
      ws.send(JSON.stringify(frame));
    }
    return true;
  } catch (_) {
    return false;
  }
}

function attachWebSocketServer(httpServer, { verifyToken = defaultVerifyToken } = {}) {
  let WebSocketServer;
  try {
    ({ WebSocketServer } = require('ws'));
  } catch (_) {
    console.warn('⚠️ "ws" paketi yüklü değil — WebSocket sunucusu pasif (npm install ws ile etkinleşir).');
    return null;
  }

  const wss = new WebSocketServer({
    server: httpServer,
    path: '/ws',
    maxPayload: MAX_PAYLOAD_BYTES,
  });

  /** @type {Map<string, Set<import('ws').WebSocket>>} */
  const socketsByUid = new Map();

  function registerSocket(uid, ws) {
    if (!socketsByUid.has(uid)) socketsByUid.set(uid, new Set());
    socketsByUid.get(uid).add(ws);
    routerInstance.setPresence(uid, { status: 'online' });
  }

  function unregisterSocket(uid, ws) {
    const set = socketsByUid.get(uid);
    if (!set) return;
    set.delete(ws);
    if (set.size === 0) {
      socketsByUid.delete(uid);
      routerInstance.setPresence(uid, { status: 'offline' });
    }
  }

  function deliverToUser(targetUid, frame, preferBinary = true) {
    const set = socketsByUid.get(String(targetUid || '').trim());
    if (!set || set.size === 0) return 0;
    let sent = 0;
    for (const sock of set) {
      if (sendFrame(sock, frame, preferBinary)) sent += 1;
    }
    return sent;
  }

  const heartbeat = setInterval(() => {
    for (const ws of wss.clients) {
      if (ws.isAlive === false) {
        ws.terminate();
        continue;
      }
      ws.isAlive = false;
      try {
        ws.ping();
      } catch (_) {}
    }
  }, HEARTBEAT_MS);
  if (typeof heartbeat.unref === 'function') {
    heartbeat.unref();
  }

  wss.on('close', () => clearInterval(heartbeat));

  wss.on('connection', async (ws, req) => {
    ws.isAlive = true;
    ws.on('pong', () => {
      ws.isAlive = true;
    });

    let authedUid = null;
    let preferBinary = true;
    const frameTimes = [];

    const checkFlood = () => {
      const now = Date.now();
      while (frameTimes.length > 0 && now - frameTimes[0] > FLOOD_WINDOW_MS) {
        frameTimes.shift();
      }
      frameTimes.push(now);
      return frameTimes.length > FLOOD_MAX_FRAMES;
    };

    const completeAuth = (uid) => {
      authedUid = uid;
      clearTimeout(authTimer);
      registerSocket(uid, ws);
      sendFrame(ws, { type: 'auth_ok', status: 'connected', timestamp: Date.now() }, preferBinary);

      // Çevrimdışıyken geçici kuyrukta birikmiş mesajları anında ilet
      const pending = routerInstance.drainQueue(uid);
      for (const item of pending) {
        sendFrame(
          ws,
          {
            type: 'msg',
            id: item.id,
            senderUid: item.senderUid,
            receiverUid: item.receiverUid,
            text: String(item.payload?.text || ''),
            timestamp: item.queuedAt,
            ephemeral: true,
          },
          preferBinary
        );
      }
    };

    const authTimer = setTimeout(() => {
      if (!authedUid) {
        try {
          ws.close(4001, 'Auth timeout');
        } catch (_) {}
      }
    }, AUTH_TIMEOUT_MS);

    // Başlık veya query string üzerinden anında kimlik doğrulama
    try {
      const authHeader = String(req.headers.authorization || '');
      let initialToken = authHeader.startsWith('Bearer ') ? authHeader.slice(7).trim() : '';
      if (!initialToken && req.url) {
        const parsedUrl = new URL(req.url, 'http://localhost');
        initialToken = String(parsedUrl.searchParams.get('token') || '').trim();
      }
      if (initialToken) {
        const user = await verifyToken(initialToken);
        if (user?.uid) {
          completeAuth(user.uid);
        }
      }
    } catch (_) {}

    ws.on('message', async (raw, isBinary) => {
      await routerInstance.runIsolated(`ws:${authedUid || 'anon'}`, async () => {
        if (checkFlood()) {
          sendFrame(ws, { type: 'error', status: 'rate_limited' }, preferBinary);
          return;
        }

        const { frame, binary } = parseIncomingMessage(raw, isBinary);
        preferBinary = binary;
        const type = String(frame.type || '').trim();

        if (!authedUid) {
          if (type === 'auth' && frame.token) {
            const user = await verifyToken(String(frame.token));
            if (user?.uid) {
              completeAuth(user.uid);
              return;
            }
          }
          ws.close(4003, 'Unauthorized');
          return;
        }

        if (type === 'presence') {
          const status = String(frame.status || 'online');
          routerInstance.setPresence(authedUid, { status });
          return;
        }

        if (type === 'typing' && frame.receiverUid) {
          routerInstance.setPresence(authedUid, {
            status: 'online',
            typingTo: frame.typing ? String(frame.receiverUid) : null,
          });
          deliverToUser(
            frame.receiverUid,
            {
              type: 'typing',
              senderUid: authedUid,
              receiverUid: String(frame.receiverUid),
              typing: frame.typing === true,
              timestamp: Date.now(),
            },
            preferBinary
          );
          return;
        }

        if (type === 'call_signal' && frame.receiverUid) {
          deliverToUser(
            frame.receiverUid,
            {
              ...frame,
              type: 'call_signal',
              senderUid: authedUid,
              timestamp: Date.now(),
            },
            preferBinary
          );
          return;
        }

        if (type === 'msg' && frame.receiverUid) {
          const receiverUid = String(frame.receiverUid);
          const item = routerInstance.enqueueEphemeral({
            id: frame.id,
            senderUid: authedUid,
            receiverUid,
            payload: frame,
          });
          deliverToUser(
            receiverUid,
            {
              type: 'msg',
              id: item.id,
              chatId: String(frame.chatId || ''),
              senderUid: authedUid,
              receiverUid,
              text: String(frame.text || ''),
              timestamp: item.queuedAt,
              e2ee: frame.e2ee === true,
              ephemeral: true,
            },
            preferBinary
          );
          return;
        }

        if (type === 'ack' && frame.id) {
          const purged = routerInstance.ackAndPurge(authedUid, [String(frame.id)]);
          sendFrame(ws, { type: 'ack_ok', id: String(frame.id), ack: purged > 0 }, preferBinary);
        }
      });
    });

    ws.on('close', () => {
      clearTimeout(authTimer);
      if (authedUid) unregisterSocket(authedUid, ws);
    });
  });

  return {
    wss,
    deliverToUser,
    connectedUserCount: () => socketsByUid.size,
  };
}

module.exports = {
  attachWebSocketServer,
  parseIncomingMessage,
};
