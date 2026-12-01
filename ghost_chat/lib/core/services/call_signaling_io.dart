import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';

/// Optional legacy LAN UDP + MQTT TCP transport for [CallSignalingService].
///
/// Disabled by default (`GHOST_INSECURE_PUBLIC_SIGNALING=false`) because
/// plaintext LAN broadcast and public MQTT brokers (`1883`) are unauthenticated.
class CallSignalingIoTransport {
  CallSignalingIoTransport({
    required void Function(Map<String, dynamic> msg, {required String source})
        onSignal,
    required String? Function() getMyUid,
    required Iterable<String> Function() getActiveCallTopics,
  })  : _onSignal = onSignal,
        _getMyUid = getMyUid,
        _getActiveCallTopics = getActiveCallTopics;

  final void Function(Map<String, dynamic> msg, {required String source})
      _onSignal;
  final String? Function() _getMyUid;
  final Iterable<String> Function() _getActiveCallTopics;

  RawDatagramSocket? _udpSocket;
  Socket? _mqttSocket;
  Timer? _mqttPingTimer;
  Timer? _mqttReconnectTimer;
  bool _mqttConnecting = false;
  bool _mqttConnected = false;
  bool _disposed = false;
  int _packetIdCounter = 1;
  final BytesBuilder _mqttBuffer = BytesBuilder(copy: false);

  static const int _lanPort = 45454;
  static const List<String> _mqttBrokers = [
    'broker.emqx.io',
    'broker.hivemq.com',
  ];
  int _currentBrokerIdx = 0;

  bool get isMqttConnected => _mqttConnected;
  bool get isUdpActive => _udpSocket != null;

  Future<void> start() async {
    _disposed = false;
    await _initLanUdp();
    await _connectMqtt();
  }

  // ==================== LAN UDP ====================

  Future<void> _initLanUdp() async {
    if (_disposed) return;
    try {
      _udpSocket?.close();
      _udpSocket = await RawDatagramSocket.bind(
        InternetAddress.anyIPv4,
        _lanPort,
        reuseAddress: true,
        reusePort: false,
      );
      if (_disposed) {
        _udpSocket?.close();
        _udpSocket = null;
        return;
      }
      _udpSocket?.broadcastEnabled = true;

      _udpSocket?.listen((RawSocketEvent event) {
        if (event == RawSocketEvent.read) {
          final datagram = _udpSocket?.receive();
          if (datagram != null) {
            try {
              final text = utf8.decode(datagram.data);
              final map = jsonDecode(text) as Map<String, dynamic>;
              _onSignal(map, source: 'LAN');
            } catch (_) {
              // Ignore corrupt packets
            }
          }
        }
      });
      debugPrint(
          'CallSignalingService: LAN UDP Broadcast dinleniyor ($_lanPort)');
    } catch (e) {
      debugPrint('CallSignalingService: LAN UDP başlatılamadı: $e');
    }
  }

  void sendLanPacket(Map<String, dynamic> data) {
    if (_disposed || _udpSocket == null) return;
    try {
      final bytes = utf8.encode(jsonEncode({...data, 'from': _getMyUid()}));
      _udpSocket?.send(bytes, InternetAddress('255.255.255.255'), _lanPort);
      _udpSocket?.send(bytes, InternetAddress('127.0.0.1'), _lanPort);
    } catch (e) {
      debugPrint('CallSignalingService: LAN UDP gönderim hatası: $e');
    }
  }

  // ==================== MQTT ====================

  Future<void> _connectMqtt() async {
    final myUid = _getMyUid();
    if (_disposed ||
        _mqttConnecting ||
        _mqttConnected ||
        myUid == null ||
        myUid.isEmpty) {
      return;
    }
    _mqttConnecting = true;

    final brokerHost = _mqttBrokers[_currentBrokerIdx % _mqttBrokers.length];
    final clientId = 'ghost_${myUid}_${Random().nextInt(999999)}';

    try {
      debugPrint(
          'CallSignalingService: MQTT ($brokerHost:1883) bağlanılıyor...');
      final socket = await Socket.connect(
        brokerHost,
        1883,
        timeout: const Duration(seconds: 5),
      );
      if (_disposed) {
        socket.destroy();
        _mqttConnecting = false;
        return;
      }

      _mqttSocket = socket;
      _mqttConnecting = false;
      _mqttBuffer.clear();

      final clientBytes = utf8.encode(clientId);
      final varHeader = [
        0x00,
        0x04,
        0x4d,
        0x51,
        0x54,
        0x54,
        0x04,
        0x02,
        0x00,
        0x3c,
      ];
      final payload = [
        clientBytes.length >> 8,
        clientBytes.length & 0xff,
        ...clientBytes,
      ];
      final remLen = _encodeRemainingLength(varHeader.length + payload.length);
      final connectPacket = [0x10, ...remLen, ...varHeader, ...payload];

      socket.add(connectPacket);

      socket.listen(
        (data) => _handleMqttIncoming(data),
        onError: (err) {
          debugPrint('CallSignalingService: MQTT soket hatası: $err');
          _onMqttDisconnected();
        },
        onDone: () {
          debugPrint('CallSignalingService: MQTT soket kapandı');
          _onMqttDisconnected();
        },
      );
    } catch (e) {
      debugPrint('CallSignalingService: MQTT bağlantı hatası: $e');
      _mqttConnecting = false;
      _onMqttDisconnected();
    }
  }

  void _onMqttDisconnected() {
    _mqttConnected = false;
    _mqttPingTimer?.cancel();
    _mqttPingTimer = null;
    _mqttSocket?.destroy();
    _mqttSocket = null;

    _mqttReconnectTimer?.cancel();
    if (_disposed) return;
    _mqttReconnectTimer = Timer(const Duration(seconds: 4), () {
      _currentBrokerIdx++;
      _connectMqtt();
    });
  }

  void _handleMqttIncoming(Uint8List chunk) {
    if (_disposed || chunk.isEmpty) return;
    _mqttBuffer.add(chunk);
    final data = _mqttBuffer.takeBytes();

    int cursor = 0;
    while (cursor < data.length) {
      final headerByte = data[cursor];
      final packetType = headerByte & 0xf0;

      int remLen = 0;
      int multiplier = 1;
      int lenOffset = cursor + 1;
      bool lenComplete = false;
      while (lenOffset < data.length && lenOffset - cursor <= 4) {
        final b = data[lenOffset++];
        remLen += (b & 0x7f) * multiplier;
        multiplier *= 128;
        if ((b & 0x80) == 0) {
          lenComplete = true;
          break;
        }
      }
      if (!lenComplete) break;

      final headerLen = lenOffset - cursor;
      final packetTotalLen = headerLen + remLen;
      if (cursor + packetTotalLen > data.length) break;

      final packetSlice =
          Uint8List.sublistView(data, cursor, cursor + packetTotalLen);

      try {
        if (packetType == 0x20 && packetSlice.length >= 4) {
          if (packetSlice[3] == 0x00) {
            _mqttConnected = true;
            debugPrint('CallSignalingService: MQTT bağlantısı BAŞARILI!');
            final myUid = _getMyUid();
            if (myUid != null && myUid.isNotEmpty) {
              mqttSubscribe('ghostchat/users/$myUid/calls');
            }
            for (final topic in _getActiveCallTopics()) {
              mqttSubscribe(topic);
            }

            _mqttPingTimer?.cancel();
            _mqttPingTimer = Timer.periodic(const Duration(seconds: 25), (_) {
              if (_mqttConnected && _mqttSocket != null) {
                _mqttSocket?.add([0xc0, 0x00]);
              }
            });
          }
        } else if (packetType == 0x30) {
          _parseMqttPublish(packetSlice, remLen: remLen, headerLen: headerLen);
        }
      } catch (e) {
        debugPrint('CallSignalingService: MQTT paket işleme hatası: $e');
      }

      cursor += packetTotalLen;
    }

    if (cursor < data.length) {
      _mqttBuffer.add(Uint8List.sublistView(data, cursor));
    }
  }

  void _parseMqttPublish(Uint8List packet, {int? remLen, int? headerLen}) {
    try {
      int idx = headerLen ?? 1;
      if (headerLen == null) {
        while (idx < packet.length) {
          final b = packet[idx++];
          if ((b & 0x80) == 0) break;
        }
      }
      if (idx + 2 > packet.length) return;
      final topicLen = (packet[idx] << 8) | packet[idx + 1];
      idx += 2;
      if (idx + topicLen > packet.length) return;
      final topic = utf8.decode(packet.sublist(idx, idx + topicLen));
      idx += topicLen;

      final payloadBytes = packet.sublist(idx);
      final payload = utf8.decode(payloadBytes);

      final map = jsonDecode(payload) as Map<String, dynamic>;
      _onSignal(map, source: 'MQTT ($topic)');
    } catch (e) {
      debugPrint('CallSignalingService: MQTT paket ayrıştırma hatası: $e');
    }
  }

  void mqttSubscribe(String topic) {
    if (_disposed || !_mqttConnected || _mqttSocket == null) return;
    try {
      final pid = _packetIdCounter++;
      final topicBytes = utf8.encode(topic);
      final varHeader = [pid >> 8, pid & 0xff];
      final payload = [
        topicBytes.length >> 8,
        topicBytes.length & 0xff,
        ...topicBytes,
        0x00,
      ];
      final remLen = _encodeRemainingLength(varHeader.length + payload.length);
      final packet = [0x82, ...remLen, ...varHeader, ...payload];
      _mqttSocket?.add(packet);
      debugPrint('CallSignalingService: Abone olundu -> $topic');
    } catch (_) {}
  }

  void mqttPublish(String topic, Map<String, dynamic> data) {
    if (_disposed || !_mqttConnected || _mqttSocket == null) return;
    try {
      final topicBytes = utf8.encode(topic);
      final payloadBytes =
          utf8.encode(jsonEncode({...data, 'from': _getMyUid()}));
      final varHeader = [
        topicBytes.length >> 8,
        topicBytes.length & 0xff,
        ...topicBytes,
      ];
      final remLen = _encodeRemainingLength(varHeader.length + payloadBytes.length);
      final packet = [0x30, ...remLen, ...varHeader, ...payloadBytes];
      _mqttSocket?.add(packet);
    } catch (e) {
      debugPrint('CallSignalingService: MQTT Publish hatası: $e');
    }
  }

  List<int> _encodeRemainingLength(int length) {
    final List<int> bytes = [];
    do {
      var digit = length % 128;
      length = length ~/ 128;
      if (length > 0) digit |= 0x80;
      bytes.add(digit);
    } while (length > 0);
    return bytes;
  }

  void dispose() {
    _disposed = true;
    _mqttConnected = false;
    _mqttConnecting = false;
    _mqttPingTimer?.cancel();
    _mqttPingTimer = null;
    _mqttReconnectTimer?.cancel();
    _mqttReconnectTimer = null;
    _mqttBuffer.clear();
    try {
      _udpSocket?.close();
    } catch (_) {}
    _udpSocket = null;
    try {
      _mqttSocket?.destroy();
    } catch (_) {}
    _mqttSocket = null;
  }
}
