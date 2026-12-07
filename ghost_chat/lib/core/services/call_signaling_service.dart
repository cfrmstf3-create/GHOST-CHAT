import 'dart:async';

import 'package:flutter/foundation.dart';

import 'call_signaling_io.dart'
    if (dart.library.js_interop) 'call_signaling_io_stub.dart'
    if (dart.library.html) 'call_signaling_io_stub.dart';
import 'firestore_service.dart';

/// Güvenli WebRTC Sinyalleşme Motoru.
///
/// Varsayılan olarak tüm arama davetleri, durum güncellemeleri, SDP
/// teklif/cevapları ve ICE adayları yalnızca kimliği doğrulanmış
/// [FirestoreService] (`calls/{callId}`) kanalı üzerinden iletilir.
///
/// Şifresiz LAN UDP Broadcast (45454) ve genel MQTT broker (`1883`) yolları
/// güvenlik nedeniyle varsayılan olarak kapalıdır
/// (`--dart-define=GHOST_INSECURE_PUBLIC_SIGNALING=false`).
class CallSignalingService {
  static final CallSignalingService _instance =
      CallSignalingService._internal();
  static CallSignalingService get instance => _instance;

  CallSignalingService._internal() {
    _ioTransport = CallSignalingIoTransport(
      onSignal: _dispatchIncomingSignal,
      getMyUid: () => _myUid,
      getActiveCallTopics: () => _activeCallTopics,
    );
  }

  /// Açık metin LAN UDP / genel MQTT sinyalleşmesinin varsayılan durumu (`false`).
  static const bool defaultAllowInsecurePublicSignaling = bool.fromEnvironment(
    'GHOST_INSECURE_PUBLIC_SIGNALING',
    defaultValue: false,
  );

  bool _allowInsecurePublicSignaling = defaultAllowInsecurePublicSignaling;

  /// Açık metin genel sinyal taşıyıcılarının etkin olup olmadığını döndürür.
  bool get isInsecurePublicSignalingEnabled => _allowInsecurePublicSignaling;

  late final CallSignalingIoTransport _ioTransport;
  String? _myUid;
  String? _lastError;

  /// Son sinyalleşme hatası (tanı / UI bildirimi için).
  String? get lastError => _lastError;

  final StreamController<String> _errorController =
      StreamController<String>.broadcast();
  Stream<String> get errorStream => _errorController.stream;

  void _recordSignalingError(String op, Object error) {
    final msg = 'CallSignalingService.$op: $error';
    _lastError = msg;
    debugPrint(msg);
    if (!_errorController.isClosed) {
      _errorController.add(msg);
    }
  }

  // Akış kontrolcüleri
  final StreamController<Map<String, dynamic>> _incomingCallsController =
      StreamController<Map<String, dynamic>>.broadcast();
  Stream<Map<String, dynamic>> get incomingCallsStream =>
      _incomingCallsController.stream;

  // Çağrı bazlı sinyal ve durum akışları: callId -> controller
  final Map<String, StreamController<Map<String, dynamic>>>
      _callUpdateControllers = {};
  final Map<String, StreamController<Map<String, dynamic>>> _offerControllers =
      {};
  final Map<String, StreamController<Map<String, dynamic>>> _answerControllers =
      {};
  final Map<String, StreamController<Map<String, dynamic>>>
      _callerIceControllers = {};
  final Map<String, StreamController<Map<String, dynamic>>>
      _answererIceControllers = {};

  // Aktif Firestore abonelikleri: callId -> StreamSubscription (sızıntıyı önler)
  final Map<String, StreamSubscription<Map<String, dynamic>>>
      _callUpdateFsSubs = {};
  final Map<String, StreamSubscription<Map<String, dynamic>>> _offerFsSubs = {};
  final Map<String, StreamSubscription<Map<String, dynamic>>> _answerFsSubs =
      {};
  final Map<String, StreamSubscription<Map<String, dynamic>>> _callerIceFsSubs =
      {};
  final Map<String, StreamSubscription<Map<String, dynamic>>>
      _answererIceFsSubs = {};

  // Sinyal yarış durumlarını (race condition) önlemek için önbellek
  final Map<String, Map<String, dynamic>> _cachedCallUpdates = {};
  final Map<String, Map<String, dynamic>> _cachedOffers = {};
  final Map<String, Map<String, dynamic>> _cachedAnswers = {};
  final Map<String, List<Map<String, dynamic>>> _cachedCallerIce = {};
  final Map<String, List<Map<String, dynamic>>> _cachedAnswererIce = {};

  final Set<String> _processedMessageSignatures = {};
  final Set<String> _activeCallTopics = {};

  @visibleForTesting
  Stream<Map<String, dynamic>> Function(String callId)
      callUpdatesStreamFactory = FirestoreService.listenToCallUpdates;

  @visibleForTesting
  Stream<Map<String, dynamic>> Function(String callId, String path)
      callSignalStreamFactory = FirestoreService.listenToCallSignal;

  @visibleForTesting
  Stream<Map<String, dynamic>> Function(String callId, String path)
      iceCandidatesStreamFactory = FirestoreService.listenToIceCandidates;

  @visibleForTesting
  int activeFirestoreSubscriptionCount(String callId) {
    var count = 0;
    if (_callUpdateFsSubs.containsKey(callId)) count++;
    if (_offerFsSubs.containsKey(callId)) count++;
    if (_answerFsSubs.containsKey(callId)) count++;
    if (_callerIceFsSubs.containsKey(callId)) count++;
    if (_answererIceFsSubs.containsKey(callId)) count++;
    return count;
  }

  @visibleForTesting
  void setInsecurePublicSignalingForTest(bool enabled) {
    _allowInsecurePublicSignaling = enabled;
    if (!enabled) {
      _ioTransport.dispose();
    }
  }

  @visibleForTesting
  void resetForTest() {
    _allowInsecurePublicSignaling = defaultAllowInsecurePublicSignaling;
    _ioTransport.dispose();
    _myUid = null;
    for (final callId in {
      ..._callUpdateControllers.keys,
      ..._offerControllers.keys,
      ..._answerControllers.keys,
      ..._callerIceControllers.keys,
      ..._answererIceControllers.keys,
      ..._callUpdateFsSubs.keys,
      ..._offerFsSubs.keys,
      ..._answerFsSubs.keys,
      ..._callerIceFsSubs.keys,
      ..._answererIceFsSubs.keys,
    }) {
      cleanupCall(callId);
    }
    _processedMessageSignatures.clear();
    _activeCallTopics.clear();
    callUpdatesStreamFactory = FirestoreService.listenToCallUpdates;
    callSignalStreamFactory = FirestoreService.listenToCallSignal;
    iceCandidatesStreamFactory = FirestoreService.listenToIceCandidates;
  }

  /// Kullanıcı oturumu açtığında sinyal servisini başlat
  Future<void> init(String myUid, {String? username}) async {
    if (_myUid == myUid) {
      if (!_allowInsecurePublicSignaling) return;
      if (_ioTransport.isMqttConnected && _ioTransport.isUdpActive) return;
    }

    if (_myUid != null && _myUid != myUid) {
      _ioTransport.dispose();
      _processedMessageSignatures.clear();
    }

    _myUid = myUid;
    debugPrint(
      'CallSignalingService: Başlatılıyor (UID: $myUid, insecurePublicSignaling=$_allowInsecurePublicSignaling)',
    );

    if (_allowInsecurePublicSignaling) {
      await _ioTransport.start();
    }
  }

  void _sendLanPacket(Map<String, dynamic> data) {
    if (!_allowInsecurePublicSignaling) return;
    _ioTransport.sendLanPacket(data);
  }

  void _mqttSubscribe(String topic) {
    if (!_allowInsecurePublicSignaling) return;
    if (topic.startsWith('ghostchat/calls/')) _activeCallTopics.add(topic);
    _ioTransport.mqttSubscribe(topic);
  }

  void _mqttPublish(String topic, Map<String, dynamic> data) {
    if (!_allowInsecurePublicSignaling) return;
    _ioTransport.mqttPublish(topic, data);
  }

  // ==================== SİNYAL DAĞITIMI (DISPATCH) ====================

  void _dispatchIncomingSignal(Map<String, dynamic> msg,
      {required String source}) {
    if (!_allowInsecurePublicSignaling) return;

    // Kendi gönderdiğimiz paketlerin yankısını yok say.
    final from = msg['from']?.toString();
    if (from != null && from.isNotEmpty && from == _myUid) return;

    final sig =
        '${msg['type']}_${msg['callId']}_${msg['timestamp']}_${msg['dataSig'] ?? ''}';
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
        debugPrint(
            'CallSignalingService [$source]: Gelen Arama Alındı -> $callId');
        _incomingCallsController.add({
          'callId': callId,
          'callerUid': msg['callerUid'],
          'callerName': msg['callerName'] ?? 'Bilinmeyen Kullanıcı',
          'callerAvatar': msg['callerAvatar'],
          'callerEmail': msg['callerEmail'],
          'callType': msg['callType'] ?? 'voice',
          'status': 'ringing',
          'timestamp':
              msg['timestamp'] ?? DateTime.now().millisecondsSinceEpoch,
        });
      }
      return;
    }

    if (callId == null) return;

    // 2. Çağrı Durum Güncellemeleri (ringing, inCall, rejected, ended)
    if (type == 'call_status') {
      final status = msg['status']?.toString();
      debugPrint(
          'CallSignalingService [$source]: Çağrı Durumu -> $status ($callId)');
      _cachedCallUpdates[callId] = {'status': status, ...msg};
      if (_callUpdateControllers.containsKey(callId)) {
        _callUpdateControllers[callId]?.add({'status': status, ...msg});
      }
      return;
    }

    // 2b. Karşı tarafın medya durumu (kamera / ekran / mikrofon)
    if (type == 'media_state') {
      final role =
          msg['role']?.toString() == 'caller' ? 'callerMedia' : 'answererMedia';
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
        _callUpdateControllers[callId]
            ?.add({'status': 'inCall', 'answer': msg['data']});
      }
      return;
    }

    // 5. ICE Candidates
    if (type == 'caller_ice') {
      final candidateData = Map<String, dynamic>.from(msg['data'] as Map);
      final list = _cachedCallerIce.putIfAbsent(callId, () => []);
      if (list.length < 200) list.add(candidateData);
      if (_callerIceControllers.containsKey(callId)) {
        _callerIceControllers[callId]?.add(candidateData);
      }
      return;
    }

    if (type == 'answerer_ice') {
      final candidateData = Map<String, dynamic>.from(msg['data'] as Map);
      final list = _cachedAnswererIce.putIfAbsent(callId, () => []);
      if (list.length < 200) list.add(candidateData);
      if (_answererIceControllers.containsKey(callId)) {
        _answererIceControllers[callId]?.add(candidateData);
      }
      return;
    }
  }

  // ==================== ÇAĞRI BAŞLATMA & KONTROL METOTLARI ====================

  /// Yeni çağrı başlat ve kimliği doğrulanmış sinyal kanalından ilet.
  Future<void> initiateCall({
    required String callId,
    required String callerUid,
    required String callerName,
    String? callerAvatar,
    String? callerEmail,
    required String receiverUid,
    required String callType,
    bool sfuDisabled = false,
  }) async {
    if (_allowInsecurePublicSignaling) {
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
        'sfuDisabled': sfuDisabled,
        'status': 'ringing',
        'timestamp': now,
      };
      _mqttSubscribe('ghostchat/calls/$callId');
      _sendLanPacket(inviteData);
      _mqttPublish('ghostchat/users/$receiverUid/calls', inviteData);
      _mqttPublish('ghostchat/calls/$callId', inviteData);
    }

    try {
      await FirestoreService.initiateCall(
        callId: callId,
        callerUid: callerUid,
        callerName: callerName,
        callerAvatar: callerAvatar,
        receiverUid: receiverUid,
        callType: callType,
        sfuDisabled: sfuDisabled,
      );
    } catch (e) {
      _recordSignalingError('initiateCall', e);
    }
  }

  /// Çağrıyı kabul et
  Future<void> acceptCall(
    String callId, {
    bool sfuDisabled = false,
  }) async {
    if (_allowInsecurePublicSignaling) {
      _mqttSubscribe('ghostchat/calls/$callId');
      final statusData = {
        'type': 'call_status',
        'callId': callId,
        'status': 'inCall',
        if (sfuDisabled) 'sfuDisabled': true,
        'timestamp': DateTime.now().millisecondsSinceEpoch,
      };
      _sendLanPacket(statusData);
      _mqttPublish('ghostchat/calls/$callId', statusData);
    }

    try {
      await FirestoreService.acceptCall(callId, sfuDisabled: sfuDisabled);
    } catch (e) {
      _recordSignalingError('acceptCall', e);
    }
  }

  /// Çağrıyı reddet
  Future<void> rejectCall(String callId) async {
    if (_allowInsecurePublicSignaling) {
      final statusData = {
        'type': 'call_status',
        'callId': callId,
        'status': 'rejected',
        'timestamp': DateTime.now().millisecondsSinceEpoch,
      };
      _sendLanPacket(statusData);
      _mqttPublish('ghostchat/calls/$callId', statusData);
    }

    try {
      await FirestoreService.rejectCall(callId);
    } catch (e) {
      _recordSignalingError('rejectCall', e);
    }
  }

  /// Çağrıyı sonlandır
  Future<void> endCall(String callId) async {
    if (_allowInsecurePublicSignaling) {
      final statusData = {
        'type': 'call_status',
        'callId': callId,
        'status': 'ended',
        'timestamp': DateTime.now().millisecondsSinceEpoch,
      };
      _sendLanPacket(statusData);
      _mqttPublish('ghostchat/calls/$callId', statusData);
    }

    try {
      await FirestoreService.endCall(callId);
    } catch (e) {
      _recordSignalingError('endCall', e);
    }
  }

  // ==================== WEBRTC SDP & ICE GÖNDERME ====================

  Future<void> sendOffer(String callId, Map<String, dynamic> offer) async {
    if (_allowInsecurePublicSignaling) {
      _mqttSubscribe('ghostchat/calls/$callId');
      final packet = {
        'type': 'offer',
        'callId': callId,
        'data': offer,
        'timestamp': DateTime.now().millisecondsSinceEpoch,
      };
      _sendLanPacket(packet);
      _mqttPublish('ghostchat/calls/$callId', packet);
    }

    try {
      await FirestoreService.writeCallSignal(callId, 'offer', offer);
    } catch (e) {
      _recordSignalingError('sendOffer', e);
    }
  }

  Future<void> sendAnswer(String callId, Map<String, dynamic> answer) async {
    if (_allowInsecurePublicSignaling) {
      _mqttSubscribe('ghostchat/calls/$callId');
      final packet = {
        'type': 'answer',
        'callId': callId,
        'data': answer,
        'timestamp': DateTime.now().millisecondsSinceEpoch,
      };
      _sendLanPacket(packet);
      _mqttPublish('ghostchat/calls/$callId', packet);
    }

    try {
      await FirestoreService.writeCallSignal(callId, 'answer', answer);
    } catch (e) {
      _recordSignalingError('sendAnswer', e);
    }
  }

  Future<void> sendIceCandidate(
    String callId,
    Map<String, dynamic> candidate, {
    required bool isCaller,
  }) async {
    final path = isCaller ? 'callerIceCandidates' : 'answererIceCandidates';

    if (_allowInsecurePublicSignaling) {
      final type = isCaller ? 'caller_ice' : 'answerer_ice';
      final packet = {
        'type': type,
        'callId': callId,
        'data': candidate,
        'dataSig': '${candidate['candidate']}_${candidate['sdpMLineIndex']}',
        'timestamp': DateTime.now().millisecondsSinceEpoch,
      };
      _sendLanPacket(packet);
      _mqttPublish('ghostchat/calls/$callId', packet);
    }

    try {
      await FirestoreService.writeCallSignal(callId, path, candidate);
    } catch (e) {
      _recordSignalingError('sendIceCandidate', e);
    }
  }

  /// Kamera / ekran paylaşımı / mikrofon durumunu karşı tarafa bildirir.
  Future<void> sendMediaState(
    String callId,
    Map<String, dynamic> state, {
    required bool isCaller,
  }) async {
    if (_allowInsecurePublicSignaling) {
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
    }
    try {
      await FirestoreService.writeCallSignal(
        callId,
        isCaller ? 'callerMedia' : 'answererMedia',
        state,
      );
    } catch (e) {
      _recordSignalingError('sendMediaState', e);
    }
  }

  // ==================== DİNLEME AKIŞLARI (STREAMS) ====================

  Stream<Map<String, dynamic>> listenToCallUpdates(String callId) {
    _mqttSubscribe('ghostchat/calls/$callId');

    if (!_callUpdateControllers.containsKey(callId) ||
        _callUpdateControllers[callId]!.isClosed) {
      _callUpdateControllers[callId] =
          StreamController<Map<String, dynamic>>.broadcast();
    }

    final controller = _callUpdateControllers[callId]!;

    // Önceki Firestore aboneliğini sızıntıyı önlemek için iptal et.
    _callUpdateFsSubs.remove(callId)?.cancel();

    // Önbellekte varsa anında teslim et
    if (_cachedCallUpdates.containsKey(callId)) {
      scheduleMicrotask(() {
        if (!controller.isClosed) controller.add(_cachedCallUpdates[callId]!);
      });
    }

    try {
      _callUpdateFsSubs[callId] = callUpdatesStreamFactory(callId).listen(
        (data) {
          if (!controller.isClosed) controller.add(data);
        },
        onError: (_) {},
      );
    } catch (_) {}

    controller.onCancel = () {
      _callUpdateFsSubs.remove(callId)?.cancel();
    };

    return controller.stream;
  }

  Stream<Map<String, dynamic>> listenToOffer(String callId) {
    _mqttSubscribe('ghostchat/calls/$callId');

    if (!_offerControllers.containsKey(callId) ||
        _offerControllers[callId]!.isClosed) {
      _offerControllers[callId] =
          StreamController<Map<String, dynamic>>.broadcast();
    }

    final controller = _offerControllers[callId]!;

    _offerFsSubs.remove(callId)?.cancel();

    // Önbellekte varsa anında teslim et
    if (_cachedOffers.containsKey(callId)) {
      scheduleMicrotask(() {
        if (!controller.isClosed) controller.add(_cachedOffers[callId]!);
      });
    }

    try {
      _offerFsSubs[callId] = callSignalStreamFactory(callId, 'offer').listen(
        (data) {
          if (!controller.isClosed) controller.add(data);
        },
        onError: (_) {},
      );
    } catch (_) {}

    controller.onCancel = () {
      _offerFsSubs.remove(callId)?.cancel();
    };

    return controller.stream;
  }

  Stream<Map<String, dynamic>> listenToAnswer(String callId) {
    _mqttSubscribe('ghostchat/calls/$callId');

    if (!_answerControllers.containsKey(callId) ||
        _answerControllers[callId]!.isClosed) {
      _answerControllers[callId] =
          StreamController<Map<String, dynamic>>.broadcast();
    }

    final controller = _answerControllers[callId]!;

    _answerFsSubs.remove(callId)?.cancel();

    // Önbellekte varsa anında teslim et
    if (_cachedAnswers.containsKey(callId)) {
      scheduleMicrotask(() {
        if (!controller.isClosed) controller.add(_cachedAnswers[callId]!);
      });
    }

    try {
      _answerFsSubs[callId] = callSignalStreamFactory(callId, 'answer').listen(
        (data) {
          if (!controller.isClosed) controller.add(data);
        },
        onError: (_) {},
      );
    } catch (_) {}

    controller.onCancel = () {
      _answerFsSubs.remove(callId)?.cancel();
    };

    return controller.stream;
  }

  Stream<Map<String, dynamic>> listenToIceCandidates(
    String callId, {
    required bool isCaller,
  }) {
    _mqttSubscribe('ghostchat/calls/$callId');

    final path = isCaller ? 'callerIceCandidates' : 'answererIceCandidates';
    final targetMap =
        isCaller ? _callerIceControllers : _answererIceControllers;
    final subMap = isCaller ? _callerIceFsSubs : _answererIceFsSubs;

    if (!targetMap.containsKey(callId) || targetMap[callId]!.isClosed) {
      targetMap[callId] = StreamController<Map<String, dynamic>>.broadcast();
    }

    final controller = targetMap[callId]!;

    subMap.remove(callId)?.cancel();

    // Önbellekteki birikmiş adayları anında teslim et
    final cachedList =
        isCaller ? _cachedCallerIce[callId] : _cachedAnswererIce[callId];
    if (cachedList != null && cachedList.isNotEmpty) {
      scheduleMicrotask(() {
        for (final cand in cachedList) {
          if (!controller.isClosed) controller.add(cand);
        }
      });
    }

    try {
      subMap[callId] = iceCandidatesStreamFactory(callId, path).listen(
        (data) {
          if (!controller.isClosed) controller.add(data);
        },
        onError: (_) {},
      );
    } catch (_) {}

    controller.onCancel = () {
      subMap.remove(callId)?.cancel();
    };

    return controller.stream;
  }

  void cleanupCall(String callId) {
    _activeCallTopics.remove('ghostchat/calls/$callId');

    _callUpdateFsSubs.remove(callId)?.cancel();
    _offerFsSubs.remove(callId)?.cancel();
    _answerFsSubs.remove(callId)?.cancel();
    _callerIceFsSubs.remove(callId)?.cancel();
    _answererIceFsSubs.remove(callId)?.cancel();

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
