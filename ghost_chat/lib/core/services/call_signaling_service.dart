import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'firestore_service.dart';

/// Ultra-hızlı, kesintisiz ve sıfır-kota WebRTC Sinyalleşme Motoru.
///
/// 1. Yerel Ağ (LAN/Wi-Fi) UDP Broadcast (Port 45454) - 0 gecikme, internet bağımsız
/// 2. Genel Bulut MQTT Broker (broker.emqx.io / broker.hivemq.com) - 0 maliyet, sınırsız kota
/// 3. Firebase Cloud Firestore Köprüsü (yedek kanal)
class CallSignalingService {
  static final CallSignalingService _instance = CallSignalingService._internal();
  static CallSignalingService get instance => _instance;
  CallSignalingService._internal();

  String? _myUid;

  // Socket & MQTT bağlantıları
  RawDatagramSocket? _udpSocket;
  Socket? _mqttSocket;
  Timer? _mqttPingTimer;
  Timer? _mqttReconnectTimer;
  bool _mqttConnecting = false;
  bool _mqttConnected = false;
  int _packetIdCounter = 1;
  final BytesBuilder _mqttBuffer = BytesBuilder(copy: false);

  static const int _lanPort = 45454;
  static const List<String> _mqttBrokers = ['broker.emqx.io', 'broker.hivemq.com'];
  int _currentBrokerIdx = 0;

  // Akış kontrolcüleri
  final StreamController<Map<String, dynamic>> _incomingCallsController =
      StreamController<Map<String, dynamic>>.broadcast();
  Stream<Map<String, dynamic>> get incomingCallsStream =>
      _incomingCallsController.stream;

  // Çağrı bazlı sinyal ve durum akışları: callId -> controller
  final Map<String, StreamController<Map<String, dynamic>>> _callUpdateControllers = {};
  final Map<String, StreamController<Map<String, dynamic>>> _offerControllers = {};
  final Map<String, StreamController<Map<String, dynamic>>> _answerControllers = {};
  final Map<String, StreamController<Map<String, dynamic>>> _callerIceControllers = {};
  final Map<String, StreamController<Map<String, dynamic>>> _answererIceControllers = {};

  // Sinyal yarış durumlarını (race condition) önlemek için önbellek
  final Map<String, Map<String, dynamic>> _cachedCallUpdates = {};
  final Map<String, Map<String, dynamic>> _cachedOffers = {};
  final Map<String, Map<String, dynamic>> _cachedAnswers = {};
  final Map<String, List<Map<String, dynamic>>> _cachedCallerIce = {};
  final Map<String, List<Map<String, dynamic>>> _cachedAnswererIce = {};

  final Set<String> _processedMessageSignatures = {};
  final Set<String> _activeCallTopics = {};

  /// Kullanıcı oturumu açtığında sinyal servisini başlat
  Future<void> init(String myUid, {String? username}) async {
    if (_myUid == myUid && _mqttConnected && _udpSocket != null) return;
    _myUid = myUid;

    debugPrint('CallSignalingService: Başlatılıyor (UID: $myUid)');

    // 1. Yerel Ağ UDP Broadcast dinleyicisini başlat
    _initLanUdp();

    // 2. Global MQTT Sinyal Bağlantısını başlat
    _connectMqtt();
  }

  // ==================== YEREL AĞ (LAN UDP) SİNYALLEŞME ====================

  void _initLanUdp() async {
    try {
      _udpSocket?.close();
      _udpSocket = await RawDatagramSocket.bind(
        InternetAddress.anyIPv4,
        _lanPort,
        reuseAddress: true,
        reusePort: false,
      );
      _udpSocket?.broadcastEnabled = true;

      _udpSocket?.listen((RawSocketEvent event) {
        if (event == RawSocketEvent.read) {
          final datagram = _udpSocket?.receive();
          if (datagram != null) {
            try {
              final text = utf8.decode(datagram.data);
              final map = jsonDecode(text) as Map<String, dynamic>;
              _dispatchIncomingSignal(map, source: 'LAN');
            } catch (e) {
              // Ignore corrupt packets
            }
          }
        }
      });
      debugPrint('CallSignalingService: LAN UDP Broadcast dinleniyor ($_lanPort)');
    } catch (e) {
      debugPrint('CallSignalingService: LAN UDP başlatılamadı: $e');
    }
  }

  void _sendLanPacket(Map<String, dynamic> data) {
    if (_udpSocket == null) return;
    try {
      final bytes = utf8.encode(jsonEncode({...data, 'from': _myUid}));
      // Yerel alt ağ broadcast adresine gönder
      _udpSocket?.send(bytes, InternetAddress('255.255.255.255'), _lanPort);
      // Ayrıca localhost döngüsü
      _udpSocket?.send(bytes, InternetAddress('127.0.0.1'), _lanPort);
    } catch (e) {
      debugPrint('CallSignalingService: LAN UDP gönderim hatası: $e');
    }
  }

  // ==================== GLOBAL BULUT MQTT SİNYALLEŞME ====================

  void _connectMqtt() async {
    if (_mqttConnecting || _mqttConnected || _myUid == null || _myUid!.isEmpty) return;
    _mqttConnecting = true;

    final brokerHost = _mqttBrokers[_currentBrokerIdx % _mqttBrokers.length];
    final clientId = 'ghost_${_myUid}_${Random().nextInt(999999)}';

    try {
      debugPrint('CallSignalingService: MQTT ($brokerHost:1883) bağlanılıyor...');
      final socket = await Socket.connect(
        brokerHost,
        1883,
        timeout: const Duration(seconds: 5),
      );

      _mqttSocket = socket;
      _mqttConnecting = false;
      _mqttBuffer.clear();

      // MQTT CONNECT paketi hazırla
      final clientBytes = utf8.encode(clientId);
      final varHeader = [0x00, 0x04, 0x4d, 0x51, 0x54, 0x54, 0x04, 0x02, 0x00, 0x3c]; // Clean session, 60s keepalive
      final payload = [clientBytes.length >> 8, clientBytes.length & 0xff, ...clientBytes];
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
    _mqttSocket?.destroy();
    _mqttSocket = null;

    _mqttReconnectTimer?.cancel();
    _mqttReconnectTimer = Timer(const Duration(seconds: 4), () {
      _currentBrokerIdx++;
      _connectMqtt();
    });
  }

  /// TCP akışı MQTT paketlerini parçalı teslim edebilir (SDP'ler birkaç KB'dır).
  /// Gelen baytlar tamponda biriktirilir ve yalnızca TAM paketler işlenir.
  void _handleMqttIncoming(Uint8List chunk) {
    if (chunk.isEmpty) return;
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
      if (!lenComplete) break; // uzunluk baytları henüz gelmedi

      final headerLen = lenOffset - cursor;
      final packetTotalLen = headerLen + remLen;
      if (cursor + packetTotalLen > data.length) break; // paketin kalanı bekleniyor

      final packetSlice = Uint8List.sublistView(data, cursor, cursor + packetTotalLen);

      try {
        if (packetType == 0x20 && packetSlice.length >= 4) {
          // CONNACK
          if (packetSlice[3] == 0x00) {
            _mqttConnected = true;
            debugPrint('CallSignalingService: MQTT bağlantısı BAŞARILI!');
            _mqttSubscribe('ghostchat/users/$_myUid/calls');
            for (final topic in _activeCallTopics) {
              _mqttSubscribe(topic);
            }

            _mqttPingTimer?.cancel();
            _mqttPingTimer = Timer.periodic(const Duration(seconds: 25), (_) {
              if (_mqttConnected && _mqttSocket != null) {
                _mqttSocket?.add([0xc0, 0x00]); // PINGREQ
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

    // İşlenmemiş (yarım) baytları bir sonraki parça için sakla.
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
      _dispatchIncomingSignal(map, source: 'MQTT ($topic)');
    } catch (e) {
      debugPrint('CallSignalingService: MQTT paket ayrıştırma hatası: $e');
    }
  }

  void _mqttSubscribe(String topic) {
    if (topic.startsWith('ghostchat/calls/')) _activeCallTopics.add(topic);
    if (!_mqttConnected || _mqttSocket == null) return;
    try {
      final pid = _packetIdCounter++;
      final topicBytes = utf8.encode(topic);
      final varHeader = [pid >> 8, pid & 0xff];
      final payload = [topicBytes.length >> 8, topicBytes.length & 0xff, ...topicBytes, 0x00];
      final remLen = _encodeRemainingLength(varHeader.length + payload.length);
      final packet = [0x82, ...remLen, ...varHeader, ...payload];
      _mqttSocket?.add(packet);
      debugPrint('CallSignalingService: Abone olundu -> $topic');
    } catch (_) {}
  }

  void _mqttPublish(String topic, Map<String, dynamic> data) {
    if (!_mqttConnected || _mqttSocket == null) return;
    try {
      final topicBytes = utf8.encode(topic);
      final payloadBytes = utf8.encode(jsonEncode({...data, 'from': _myUid}));
      final varHeader = [topicBytes.length >> 8, topicBytes.length & 0xff, ...topicBytes];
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

  // ==================== SİNYAL DAĞITIMI (DISPATCH) ====================

  void _dispatchIncomingSignal(Map<String, dynamic> msg, {required String source}) {
    // Kendi gönderdiğimiz paketlerin yankısını (LAN loopback / MQTT) yok say.
    final from = msg['from']?.toString();
    if (from != null && from.isNotEmpty && from == _myUid) return;

    final sig = '${msg['type']}_${msg['callId']}_${msg['timestamp']}_${msg['dataSig'] ?? ''}';
    if (_processedMessageSignatures.contains(sig)) return;
    _processedMessageSignatures.add(sig);
    if (_processedMessageSignatures.length > 300) {
      _processedMessageSignatures.clear();
    }

    final type = msg['type']?.toString();
    final callId = msg['callId']?.toString();

    // 1. Gelen Arama Daveti (Incoming Call Invite)
    if (type == 'call_invite') {
      final receiverUid = msg['receiverUid']?.toString();
      if (receiverUid == _myUid && msg['callerUid'] != _myUid) {
        debugPrint('CallSignalingService [$source]: Gelen Arama Alındı -> $callId');
        _incomingCallsController.add({
          'callId': callId,
          'callerUid': msg['callerUid'],
          'callerName': msg['callerName'] ?? 'Bilinmeyen Kullanıcı',
          'callerAvatar': msg['callerAvatar'],
          'callerEmail': msg['callerEmail'],
          'callType': msg['callType'] ?? 'voice',
          'status': 'ringing',
          'timestamp': msg['timestamp'] ?? DateTime.now().millisecondsSinceEpoch,
        });
      }
      return;
    }

    if (callId == null) return;

    // 2. Çağrı Durum Güncellemeleri (ringing, inCall, rejected, ended)
    if (type == 'call_status') {
      final status = msg['status']?.toString();
      debugPrint('CallSignalingService [$source]: Çağrı Durumu -> $status ($callId)');
      _cachedCallUpdates[callId] = {'status': status, ...msg};
      if (_callUpdateControllers.containsKey(callId)) {
        _callUpdateControllers[callId]?.add({'status': status, ...msg});
      }
      return;
    }

    // 2b. Karşı tarafın medya durumu (kamera / ekran / mikrofon)
    if (type == 'media_state') {
      final role = msg['role']?.toString() == 'caller' ? 'callerMedia' : 'answererMedia';
      final update = {role: msg['data']};
      _callUpdateControllers[callId]?.add(update);
      return;
    }

    // 3. WebRTC Offer
    if (type == 'offer') {
      debugPrint('CallSignalingService [$source]: Offer Alındı ($callId)');
      final offerData = Map<String, dynamic>.from(msg['data'] as Map);
      _cachedOffers[callId] = offerData;
      if (_offerControllers.containsKey(callId)) {
        _offerControllers[callId]?.add(offerData);
      }
      return;
    }

    // 4. WebRTC Answer
    if (type == 'answer') {
      debugPrint('CallSignalingService [$source]: Answer Alındı ($callId)');
      final answerData = Map<String, dynamic>.from(msg['data'] as Map);
      _cachedAnswers[callId] = answerData;
      if (_answerControllers.containsKey(callId)) {
        _answerControllers[callId]?.add(answerData);
      }
      if (_callUpdateControllers.containsKey(callId)) {
        _callUpdateControllers[callId]?.add({'status': 'inCall', 'answer': msg['data']});
      }
      return;
    }

    // 5. ICE Candidates
    if (type == 'caller_ice') {
      final candidateData = Map<String, dynamic>.from(msg['data'] as Map);
      _cachedCallerIce.putIfAbsent(callId, () => []).add(candidateData);
      if (_callerIceControllers.containsKey(callId)) {
        _callerIceControllers[callId]?.add(candidateData);
      }
      return;
    }

    if (type == 'answerer_ice') {
      final candidateData = Map<String, dynamic>.from(msg['data'] as Map);
      _cachedAnswererIce.putIfAbsent(callId, () => []).add(candidateData);
      if (_answererIceControllers.containsKey(callId)) {
        _answererIceControllers[callId]?.add(candidateData);
      }
      return;
    }
  }

  // ==================== ÇAĞRI BAŞLATMA & KONTROL METOTLARI ====================

  /// Yeni çağrı başlat ve tüm kanallardan yay
  Future<void> initiateCall({
    required String callId,
    required String callerUid,
    required String callerName,
    String? callerAvatar,
    String? callerEmail,
    required String receiverUid,
    required String callType,
  }) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final inviteData = {
      'type': 'call_invite',
      'callId': callId,
      'callerUid': callerUid,
      'callerName': callerName,
      'callerAvatar': callerAvatar,
      'callerEmail': callerEmail,
      'receiverUid': receiverUid,
      'callType': callType,
      'status': 'ringing',
      'timestamp': now,
    };

    // İlgili çağrı konusunu dinle
    _mqttSubscribe('ghostchat/calls/$callId');

    // 1. LAN Broadcast
    _sendLanPacket(inviteData);

    // 2. MQTT Cloud Relay
    _mqttPublish('ghostchat/users/$receiverUid/calls', inviteData);
    _mqttPublish('ghostchat/calls/$callId', inviteData);

    // 3. Firestore Yedek Kaydı
    try {
      await FirestoreService.initiateCall(
        callId: callId,
        callerUid: callerUid,
        callerName: callerName,
        callerAvatar: callerAvatar,
        receiverUid: receiverUid,
        callType: callType,
      );
    } catch (_) {}
  }

  /// Çağrıyı kabul et
  Future<void> acceptCall(String callId) async {
    _mqttSubscribe('ghostchat/calls/$callId');

    final statusData = {
      'type': 'call_status',
      'callId': callId,
      'status': 'inCall',
      'timestamp': DateTime.now().millisecondsSinceEpoch,
    };

    _sendLanPacket(statusData);
    _mqttPublish('ghostchat/calls/$callId', statusData);

    try {
      await FirestoreService.acceptCall(callId);
    } catch (_) {}
  }

  /// Çağrıyı reddet
  Future<void> rejectCall(String callId) async {
    final statusData = {
      'type': 'call_status',
      'callId': callId,
      'status': 'rejected',
      'timestamp': DateTime.now().millisecondsSinceEpoch,
    };

    _sendLanPacket(statusData);
    _mqttPublish('ghostchat/calls/$callId', statusData);

    try {
      await FirestoreService.rejectCall(callId);
    } catch (_) {}
  }

  /// Çağrıyı sonlandır
  Future<void> endCall(String callId) async {
    final statusData = {
      'type': 'call_status',
      'callId': callId,
      'status': 'ended',
      'timestamp': DateTime.now().millisecondsSinceEpoch,
    };

    _sendLanPacket(statusData);
    _mqttPublish('ghostchat/calls/$callId', statusData);

    try {
      await FirestoreService.endCall(callId);
    } catch (_) {}
  }

  // ==================== WEBRTC SDP & ICE GÖNDERME ====================

  Future<void> sendOffer(String callId, Map<String, dynamic> offer) async {
    _mqttSubscribe('ghostchat/calls/$callId');

    final packet = {
      'type': 'offer',
      'callId': callId,
      'data': offer,
      'timestamp': DateTime.now().millisecondsSinceEpoch,
    };

    _sendLanPacket(packet);
    _mqttPublish('ghostchat/calls/$callId', packet);

    try {
      await FirestoreService.writeCallSignal(callId, 'offer', offer);
    } catch (_) {}
  }

  Future<void> sendAnswer(String callId, Map<String, dynamic> answer) async {
    _mqttSubscribe('ghostchat/calls/$callId');

    final packet = {
      'type': 'answer',
      'callId': callId,
      'data': answer,
      'timestamp': DateTime.now().millisecondsSinceEpoch,
    };

    _sendLanPacket(packet);
    _mqttPublish('ghostchat/calls/$callId', packet);

    try {
      await FirestoreService.writeCallSignal(callId, 'answer', answer);
    } catch (_) {}
  }

  Future<void> sendIceCandidate(
    String callId,
    Map<String, dynamic> candidate, {
    required bool isCaller,
  }) async {
    final type = isCaller ? 'caller_ice' : 'answerer_ice';
    final path = isCaller ? 'callerIceCandidates' : 'answererIceCandidates';

    final packet = {
      'type': type,
      'callId': callId,
      'data': candidate,
      'dataSig': '${candidate['candidate']}_${candidate['sdpMLineIndex']}',
      'timestamp': DateTime.now().millisecondsSinceEpoch,
    };

    _sendLanPacket(packet);
    _mqttPublish('ghostchat/calls/$callId', packet);

    try {
      await FirestoreService.writeCallSignal(callId, path, candidate);
    } catch (_) {}
  }

  /// Kamera / ekran paylaşımı / mikrofon durumunu karşı tarafa bildirir.
  Future<void> sendMediaState(
    String callId,
    Map<String, dynamic> state, {
    required bool isCaller,
  }) async {
    final packet = {
      'type': 'media_state',
      'callId': callId,
      'role': isCaller ? 'caller' : 'answerer',
      'data': state,
      'timestamp': DateTime.now().millisecondsSinceEpoch,
      'dataSig': '${state['ts']}',
    };
    _sendLanPacket(packet);
    _mqttPublish('ghostchat/calls/$callId', packet);
    try {
      await FirestoreService.writeCallSignal(
        callId,
        isCaller ? 'callerMedia' : 'answererMedia',
        state,
      );
    } catch (_) {}
  }

  // ==================== DİNLEME AKIŞLARI (STREAMS) ====================

  Stream<Map<String, dynamic>> listenToCallUpdates(String callId) {
    _mqttSubscribe('ghostchat/calls/$callId');

    if (!_callUpdateControllers.containsKey(callId) ||
        _callUpdateControllers[callId]!.isClosed) {
      _callUpdateControllers[callId] = StreamController<Map<String, dynamic>>.broadcast();
    }

    final controller = _callUpdateControllers[callId]!;

    // Önbellekte varsa anında teslim et
    if (_cachedCallUpdates.containsKey(callId)) {
      scheduleMicrotask(() {
        if (!controller.isClosed) controller.add(_cachedCallUpdates[callId]!);
      });
    }

    // Ayrıca Firestore güncellemelerini de bu controller'a yönlendir
    StreamSubscription? fsSub;
    try {
      fsSub = FirestoreService.listenToCallUpdates(callId).listen((data) {
        if (!controller.isClosed) controller.add(data);
      });
    } catch (_) {}

    controller.onCancel = () {
      fsSub?.cancel();
    };

    return controller.stream;
  }

  Stream<Map<String, dynamic>> listenToOffer(String callId) {
    _mqttSubscribe('ghostchat/calls/$callId');

    if (!_offerControllers.containsKey(callId) ||
        _offerControllers[callId]!.isClosed) {
      _offerControllers[callId] = StreamController<Map<String, dynamic>>.broadcast();
    }

    final controller = _offerControllers[callId]!;

    // Önbellekte varsa anında teslim et
    if (_cachedOffers.containsKey(callId)) {
      scheduleMicrotask(() {
        if (!controller.isClosed) controller.add(_cachedOffers[callId]!);
      });
    }

    StreamSubscription? fsSub;
    try {
      fsSub = FirestoreService.listenToCallSignal(callId, 'offer').listen((data) {
        if (!controller.isClosed) controller.add(data);
      });
    } catch (_) {}

    controller.onCancel = () {
      fsSub?.cancel();
    };

    return controller.stream;
  }

  Stream<Map<String, dynamic>> listenToAnswer(String callId) {
    _mqttSubscribe('ghostchat/calls/$callId');

    if (!_answerControllers.containsKey(callId) ||
        _answerControllers[callId]!.isClosed) {
      _answerControllers[callId] = StreamController<Map<String, dynamic>>.broadcast();
    }

    final controller = _answerControllers[callId]!;

    // Önbellekte varsa anında teslim et
    if (_cachedAnswers.containsKey(callId)) {
      scheduleMicrotask(() {
        if (!controller.isClosed) controller.add(_cachedAnswers[callId]!);
      });
    }

    StreamSubscription? fsSub;
    try {
      fsSub = FirestoreService.listenToCallSignal(callId, 'answer').listen((data) {
        if (!controller.isClosed) controller.add(data);
      });
    } catch (_) {}

    controller.onCancel = () {
      fsSub?.cancel();
    };

    return controller.stream;
  }

  Stream<Map<String, dynamic>> listenToIceCandidates(
    String callId, {
    required bool isCaller,
  }) {
    _mqttSubscribe('ghostchat/calls/$callId');

    final path = isCaller ? 'callerIceCandidates' : 'answererIceCandidates';
    final targetMap = isCaller ? _callerIceControllers : _answererIceControllers;

    if (!targetMap.containsKey(callId) || targetMap[callId]!.isClosed) {
      targetMap[callId] = StreamController<Map<String, dynamic>>.broadcast();
    }

    final controller = targetMap[callId]!;

    // Önbellekteki birikmiş adayları anında teslim et
    final cachedList = isCaller ? _cachedCallerIce[callId] : _cachedAnswererIce[callId];
    if (cachedList != null && cachedList.isNotEmpty) {
      scheduleMicrotask(() {
        for (final cand in cachedList) {
          if (!controller.isClosed) controller.add(cand);
        }
      });
    }

    StreamSubscription? fsSub;
    try {
      fsSub = FirestoreService.listenToIceCandidates(callId, path).listen((data) {
        if (!controller.isClosed) controller.add(data);
      });
    } catch (_) {}

    controller.onCancel = () {
      fsSub?.cancel();
    };

    return controller.stream;
  }

  void cleanupCall(String callId) {
    _activeCallTopics.remove('ghostchat/calls/$callId');
    _callUpdateControllers.remove(callId)?.close();
    _offerControllers.remove(callId)?.close();
    _answerControllers.remove(callId)?.close();
    _callerIceControllers.remove(callId)?.close();
    _answererIceControllers.remove(callId)?.close();

    _cachedCallUpdates.remove(callId);
    _cachedOffers.remove(callId);
    _cachedAnswers.remove(callId);
    _cachedCallerIce.remove(callId);
    _cachedAnswererIce.remove(callId);
  }
}
