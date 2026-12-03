import 'dart:convert';
import 'dart:typed_data';

/// FunXMPP ilhamlı kompakt ikili (binary) mesaj paketleyici.
///
/// Mobil veri tasarrufu ve düşük gecikme için sık kullanılan protokol alanlarını
/// (type, id, chatId, senderUid, receiverUid, text, timestamp, status, ack vb.)
/// tam metin yerine tek baytlık token kimlikleriyle kodlar.
///
/// Çerçeve formatı:
///   [0x47, 0x43] (Magic: 'GC')
///   [0x01]       (Sürüm)
///   [fieldCount] (1 bayt, 0..255)
///   Tekrarlanan alanlar:
///     [keyType: 0x01=tokenId(1B) | 0x02=rawKey(len1B + utf8)]
///     [valType: 0x00=null | 0x01=bool(1B) | 0x02=int64(8B) | 0x03=string(len2B + utf8)]
class BinaryMessageCodec {
  BinaryMessageCodec._();

  static const int _magic0 = 0x47; // 'G'
  static const int _magic1 = 0x43; // 'C'
  static const int _version = 0x01;

  static const int _keyToken = 0x01;
  static const int _keyRaw = 0x02;

  static const int _valNull = 0x00;
  static const int _valBool = 0x01;
  static const int _valInt = 0x02;
  static const int _valString = 0x03;

  static const List<String> _tokenTable = [
    'type', // 0
    'id', // 1
    'chatId', // 2
    'senderUid', // 3
    'receiverUid', // 4
    'text', // 5
    'timestamp', // 6
    'status', // 7
    'presence', // 8
    'typing', // 9
    'ack', // 10
    'e2ee', // 11
    'mediaUrl', // 12
    'callId', // 13
    'channelId', // 14
    'serverId', // 15
    'isRead', // 16
    'ephemeral', // 17
  ];

  static final Map<String, int> _tokenIndex = {
    for (var i = 0; i < _tokenTable.length; i++) _tokenTable[i]: i,
  };

  /// Haritayı kompakt ikili bayt dizisine dönüştürür.
  static Uint8List encode(Map<String, dynamic> frame) {
    final builder = BytesBuilder(copy: false);
    builder.addByte(_magic0);
    builder.addByte(_magic1);
    builder.addByte(_version);

    final entries = frame.entries.take(255).toList();
    builder.addByte(entries.length);

    for (final entry in entries) {
      final tokenId = _tokenIndex[entry.key];
      if (tokenId != null) {
        builder.addByte(_keyToken);
        builder.addByte(tokenId);
      } else {
        final keyBytes = utf8.encode(entry.key);
        final clippedLen = keyBytes.length > 255 ? 255 : keyBytes.length;
        builder.addByte(_keyRaw);
        builder.addByte(clippedLen);
        builder.add(keyBytes.sublist(0, clippedLen));
      }

      final v = entry.value;
      if (v == null) {
        builder.addByte(_valNull);
      } else if (v is bool) {
        builder.addByte(_valBool);
        builder.addByte(v ? 1 : 0);
      } else if (v is int) {
        builder.addByte(_valInt);
        final bd = ByteData(8)..setInt64(0, v, Endian.big);
        builder.add(bd.buffer.asUint8List());
      } else {
        final str = v is String ? v : jsonEncode(v);
        final strBytes = utf8.encode(str);
        final len = strBytes.length > 65535 ? 65535 : strBytes.length;
        builder.addByte(_valString);
        builder.addByte((len >> 8) & 0xFF);
        builder.addByte(len & 0xFF);
        builder.add(strBytes.sublist(0, len));
      }
    }

    return builder.toBytes();
  }

  /// İkili çerçeveyi tekrar `Map<String, dynamic>` yapısına çözer.
  static Map<String, dynamic> decode(Uint8List bytes) {
    if (bytes.length < 4 ||
        bytes[0] != _magic0 ||
        bytes[1] != _magic1 ||
        bytes[2] != _version) {
      throw const FormatException('Geçersiz Ghost Binary çerçeve başlığı');
    }

    final result = <String, dynamic>{};
    final count = bytes[3];
    var offset = 4;

    for (var i = 0; i < count; i++) {
      if (offset >= bytes.length) break;
      final keyType = bytes[offset++];
      String key;
      if (keyType == _keyToken) {
        final id = bytes[offset++];
        key = (id < _tokenTable.length) ? _tokenTable[id] : 'tok_$id';
      } else if (keyType == _keyRaw) {
        final kLen = bytes[offset++];
        key = utf8.decode(bytes.sublist(offset, offset + kLen));
        offset += kLen;
      } else {
        throw FormatException('Bilinmeyen anahtar tipi: $keyType');
      }

      final valType = bytes[offset++];
      switch (valType) {
        case _valNull:
          result[key] = null;
          break;
        case _valBool:
          result[key] = bytes[offset++] == 1;
          break;
        case _valInt:
          final bd = ByteData.sublistView(bytes, offset, offset + 8);
          result[key] = bd.getInt64(0, Endian.big);
          offset += 8;
          break;
        case _valString:
          final sLen = (bytes[offset] << 8) | bytes[offset + 1];
          offset += 2;
          result[key] = utf8.decode(bytes.sublist(offset, offset + sLen));
          offset += sLen;
          break;
        default:
          throw FormatException('Bilinmeyen değer tipi: $valType');
      }
    }

    return result;
  }
}
