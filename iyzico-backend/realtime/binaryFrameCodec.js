/**
 * FunXMPP ilhamlı kompakt ikili (binary) çerçeve kodlayıcı/çözücü (Node.js).
 * Flutter'daki BinaryMessageCodec ile bayt-düzeyinde birebir uyumludur.
 */

const MAGIC_0 = 0x47; // 'G'
const MAGIC_1 = 0x43; // 'C'
const VERSION = 0x01;

const KEY_TOKEN = 0x01;
const KEY_RAW = 0x02;

const VAL_NULL = 0x00;
const VAL_BOOL = 0x01;
const VAL_INT = 0x02;
const VAL_STRING = 0x03;

const TOKEN_TABLE = [
  'type',
  'id',
  'chatId',
  'senderUid',
  'receiverUid',
  'text',
  'timestamp',
  'status',
  'presence',
  'typing',
  'ack',
  'e2ee',
  'mediaUrl',
  'callId',
  'channelId',
  'serverId',
  'isRead',
  'ephemeral',
];

const TOKEN_INDEX = new Map(TOKEN_TABLE.map((k, i) => [k, i]));

function encodeFrame(frame) {
  const entries = Object.entries(frame || {}).slice(0, 255);
  const chunks = [Buffer.from([MAGIC_0, MAGIC_1, VERSION, entries.length])];

  for (const [key, val] of entries) {
    if (TOKEN_INDEX.has(key)) {
      chunks.push(Buffer.from([KEY_TOKEN, TOKEN_INDEX.get(key)]));
    } else {
      const kb = Buffer.from(String(key), 'utf8').subarray(0, 255);
      chunks.push(Buffer.from([KEY_RAW, kb.length]), kb);
    }

    if (val === null || val === undefined) {
      chunks.push(Buffer.from([VAL_NULL]));
    } else if (typeof val === 'boolean') {
      chunks.push(Buffer.from([VAL_BOOL, val ? 1 : 0]));
    } else if (typeof val === 'number' && Number.isInteger(val)) {
      const buf = Buffer.alloc(9);
      buf[0] = VAL_INT;
      buf.writeBigInt64BE(BigInt(val), 1);
      chunks.push(buf);
    } else {
      const str = typeof val === 'string' ? val : JSON.stringify(val);
      const sb = Buffer.from(str, 'utf8').subarray(0, 65535);
      const hdr = Buffer.alloc(3);
      hdr[0] = VAL_STRING;
      hdr.writeUInt16BE(sb.length, 1);
      chunks.push(hdr, sb);
    }
  }

  return Buffer.concat(chunks);
}

function decodeFrame(buffer) {
  const buf = Buffer.isBuffer(buffer) ? buffer : Buffer.from(buffer);
  if (buf.length < 4 || buf[0] !== MAGIC_0 || buf[1] !== MAGIC_1 || buf[2] !== VERSION) {
    throw new Error('Invalid Ghost Binary frame header');
  }
  const count = buf[3];
  let offset = 4;
  const out = {};

  for (let i = 0; i < count; i++) {
    if (offset >= buf.length) break;
    const keyType = buf[offset++];
    let key;
    if (keyType === KEY_TOKEN) {
      const id = buf[offset++];
      key = id < TOKEN_TABLE.length ? TOKEN_TABLE[id] : `tok_${id}`;
    } else if (keyType === KEY_RAW) {
      const kLen = buf[offset++];
      key = buf.subarray(offset, offset + kLen).toString('utf8');
      offset += kLen;
    } else {
      throw new Error(`Unknown key type: ${keyType}`);
    }

    const valType = buf[offset++];
    if (valType === VAL_NULL) {
      out[key] = null;
    } else if (valType === VAL_BOOL) {
      out[key] = buf[offset++] === 1;
    } else if (valType === VAL_INT) {
      out[key] = Number(buf.readBigInt64BE(offset));
      offset += 8;
    } else if (valType === VAL_STRING) {
      const sLen = buf.readUInt16BE(offset);
      offset += 2;
      out[key] = buf.subarray(offset, offset + sLen).toString('utf8');
      offset += sLen;
    } else {
      throw new Error(`Unknown value type: ${valType}`);
    }
  }

  return out;
}

const ETF_VERSION = 131; // 0x83 (Erlang External Term Format / erlpack)
const ETF_SMALL_INT = 97;
const ETF_INT = 98;
const ETF_BINARY = 109;
const ETF_MAP = 116;
const ETF_SMALL_ATOM_UTF8 = 119;

function encodeEtfString(str) {
  const sb = Buffer.from(String(str), 'utf8');
  const hdr = Buffer.alloc(5);
  hdr[0] = ETF_BINARY;
  hdr.writeUInt32BE(sb.length, 1);
  return Buffer.concat([hdr, sb]);
}

function encodeEtfAtom(atom) {
  const ab = Buffer.from(String(atom), 'utf8').subarray(0, 255);
  return Buffer.concat([Buffer.from([ETF_SMALL_ATOM_UTF8, ab.length]), ab]);
}

/**
 * Erlang/Elixir `erlpack` (ETF v131) ikili map serileştirici.
 * Elixir tarafındaki `:erlang.binary_to_term/1` ve `Erlpack.unpack/1` ile uyumludur.
 */
function encodeEtfMap(frame) {
  const entries = Object.entries(frame || {});
  const hdr = Buffer.alloc(6);
  hdr[0] = ETF_VERSION;
  hdr[1] = ETF_MAP;
  hdr.writeUInt32BE(entries.length, 2);
  const chunks = [hdr];

  for (const [k, v] of entries) {
    chunks.push(encodeEtfString(k));
    if (v === null || v === undefined) {
      chunks.push(encodeEtfAtom('nil'));
    } else if (typeof v === 'boolean') {
      chunks.push(encodeEtfAtom(v ? 'true' : 'false'));
    } else if (typeof v === 'number' && Number.isInteger(v)) {
      if (v >= 0 && v <= 255) {
        chunks.push(Buffer.from([ETF_SMALL_INT, v]));
      } else if (v >= -2147483648 && v <= 2147483647) {
        const b = Buffer.alloc(5);
        b[0] = ETF_INT;
        b.writeInt32BE(v, 1);
        chunks.push(b);
      } else {
        chunks.push(encodeEtfString(String(v)));
      }
    } else {
      chunks.push(encodeEtfString(typeof v === 'string' ? v : JSON.stringify(v)));
    }
  }
  return Buffer.concat(chunks);
}

function decodeEtfMap(buffer) {
  const buf = Buffer.isBuffer(buffer) ? buffer : Buffer.from(buffer);
  if (buf.length < 6 || buf[0] !== ETF_VERSION || buf[1] !== ETF_MAP) {
    throw new Error('Invalid ETF/erlpack map header');
  }
  const arity = buf.readUInt32BE(2);
  let offset = 6;
  const readTerm = () => {
    const tag = buf[offset++];
    if (tag === ETF_SMALL_INT) return buf[offset++];
    if (tag === ETF_INT) {
      const v = buf.readInt32BE(offset);
      offset += 4;
      return v;
    }
    if (tag === ETF_BINARY) {
      const len = buf.readUInt32BE(offset);
      offset += 4;
      const s = buf.subarray(offset, offset + len).toString('utf8');
      offset += len;
      return s;
    }
    if (tag === ETF_SMALL_ATOM_UTF8) {
      const len = buf[offset++];
      const a = buf.subarray(offset, offset + len).toString('utf8');
      offset += len;
      if (a === 'nil') return null;
      if (a === 'true') return true;
      if (a === 'false') return false;
      return a;
    }
    throw new Error(`Unsupported ETF tag: ${tag}`);
  };

  const out = {};
  for (let i = 0; i < arity; i++) {
    const key = String(readTerm());
    out[key] = readTerm();
  }
  return out;
}

function isEtfBuffer(buffer) {
  const buf = Buffer.isBuffer(buffer) ? buffer : Buffer.from(buffer);
  return buf.length >= 2 && buf[0] === ETF_VERSION && buf[1] === ETF_MAP;
}

module.exports = {
  encodeFrame,
  decodeFrame,
  encodeEtfMap,
  decodeEtfMap,
  isEtfBuffer,
  TOKEN_TABLE,
};
