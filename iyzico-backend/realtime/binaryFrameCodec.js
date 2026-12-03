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

module.exports = {
  encodeFrame,
  decodeFrame,
  TOKEN_TABLE,
};
