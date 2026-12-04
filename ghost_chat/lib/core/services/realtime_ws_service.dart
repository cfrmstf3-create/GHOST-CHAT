import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

import '../chat/binary_message_codec.dart';
import '../security/auth_token_manager.dart';
import 'local_message_store.dart';
import 'mssql_api_service.dart';
import 'realtime_ws_io.dart'
    if (dart.library.js_interop) 'realtime_ws_stub.dart'
    if (dart.library.html) 'realtime_ws_stub.dart';

/// Ghost Chat - FunXMPP İkili Çerçeveli Gerçek Zamanlı WebSocket İstemcisi.
///
/// * Backend `/ws` uç noktasına Firebase ID Token ile bağlanır.
/// * Tüm çerçeveleri kompakt ikili formatla ([BinaryMessageCodec]) iletir.
/// * Arama sinyali, "yazıyor..." bilgisi, çevrimiçi durum ve geçici mesajları
///   sıfır polling gecikmesiyle işler.
/// * Gelen geçici (WhatsApp modu) mesajı önce [LocalMessageStoreService] içine
///   kaydeder, ardından sunucuya anında `ack` göndererek sunucudan silinmesini sağlar.
class RealtimeWsService extends ChangeNotifier {
  RealtimeWsService._();
  static final RealtimeWsService instance = RealtimeWsService._();

  final RealtimeWsTransport _transport = RealtimeWsTransport();

  bool _shouldRun = false;
  bool _connected = false;
  int _reconnectAttempt = 0;
  Timer? _reconnectTimer;

  final _typingCtrl = StreamController<Map<String, dynamic>>.broadcast();
  final _callSignalCtrl = StreamController<Map<String, dynamic>>.broadcast();
  final _ephemeralMsgCtrl = StreamController<Map<String, dynamic>>.broadcast();

  bool get isConnected => _connected && _transport.isConnected;
  Stream<Map<String, dynamic>> get typingStream => _typingCtrl.stream;
  Stream<Map<String, dynamic>> get callSignalStream => _callSignalCtrl.stream;
  Stream<Map<String, dynamic>> get ephemeralMessageStream =>
      _ephemeralMsgCtrl.stream;

  /// Backend HTTPS adresini `wss://.../ws` WebSocket URI'sine çevirir.
  static Uri buildWsUri([String? baseUrlOverride]) {
    final raw = (baseUrlOverride ?? MssqlApiService.baseUrl).trim();
    final httpUri = Uri.parse(raw);
    final scheme = httpUri.scheme == 'http' ? 'ws' : 'wss';
    return httpUri.replace(scheme: scheme, path: '/ws', query: null);
  }

  Future<void> connect() async {
    _shouldRun = true;
    _reconnectTimer?.cancel();
    if (isConnected) return;

    String? token;
    try {
      if (Firebase.apps.isNotEmpty) {
        token = await FirebaseAuth.instance.currentUser?.getIdToken();
      }
    } catch (_) {}
    token ??= await AuthTokenManager.instance.getValidIdToken();
    if (token == null || token.isEmpty) return;

    try {
      final uri = buildWsUri();
      await _transport.connect(
        uri: uri,
        headers: {'Authorization': 'Bearer $token'},
        onBinary: _handleBinary,
        onText: _handleText,
        onDone: _onDisconnected,
        onError: (_) => _onDisconnected(),
      );
      _connected = true;
      _reconnectAttempt = 0;
      notifyListeners();
    } catch (e) {
      debugPrint('RealtimeWsService.connect: $e');
      _scheduleReconnect();
    }
  }

  Future<void> disconnect() async {
    _shouldRun = false;
    _reconnectTimer?.cancel();
    _connected = false;
    await _transport.close();
    notifyListeners();
  }

  void _onDisconnected() {
    if (_connected) {
      _connected = false;
      notifyListeners();
    }
    if (_shouldRun) _scheduleReconnect();
  }

  void _scheduleReconnect() {
    _reconnectTimer?.cancel();
    if (!_shouldRun) return;
    _reconnectAttempt = (_reconnectAttempt + 1).clamp(1, 5);
    final delaySec = (1 << _reconnectAttempt).clamp(2, 30);
    _reconnectTimer = Timer(Duration(seconds: delaySec), () {
      if (_shouldRun) unawaited(connect());
    });
  }

  void _handleBinary(Uint8List bytes) {
    try {
      final frame = BinaryMessageCodec.decode(bytes);
      _dispatchFrame(frame);
    } catch (e) {
      debugPrint('RealtimeWsService._handleBinary: $e');
    }
  }

  void _handleText(String text) {
    try {
      final decoded = jsonDecode(text);
      if (decoded is Map) {
        _dispatchFrame(Map<String, dynamic>.from(decoded));
      }
    } catch (e) {
      debugPrint('RealtimeWsService._handleText: $e');
    }
  }

  /// Test ve gerçek zamanlı akış için gelen çerçeveyi yönlendirir.
  @visibleForTesting
  void handleIncomingFrameForTest(Map<String, dynamic> frame) {
    _dispatchFrame(frame);
  }

  void _dispatchFrame(Map<String, dynamic> frame) {
    final type = '${frame['type'] ?? ''}';
    switch (type) {
      case 'typing':
        if (!_typingCtrl.isClosed) _typingCtrl.add(frame);
        break;
      case 'call_signal':
        if (!_callSignalCtrl.isClosed) _callSignalCtrl.add(frame);
        break;
      case 'msg':
        if (!_ephemeralMsgCtrl.isClosed) _ephemeralMsgCtrl.add(frame);
        final id = '${frame['id'] ?? ''}';
        if (id.isNotEmpty) {
          unawaited(
            LocalMessageStoreService.instance
                .saveMessage(
                  LocalStoredMessage(
                    id: id,
                    chatId: '${frame['chatId'] ?? ''}',
                    senderUid: '${frame['senderUid'] ?? ''}',
                    receiverUid: '${frame['receiverUid'] ?? ''}',
                    text: '${frame['text'] ?? ''}',
                    createdAt: DateTime.fromMillisecondsSinceEpoch(
                      (frame['timestamp'] as num?)?.toInt() ??
                          DateTime.now().millisecondsSinceEpoch,
                    ),
                    isEncrypted: frame['e2ee'] == true,
                    purgedFromServer: true,
                  ),
                )
                .then((_) => sendAck(id)),
          );
        }
        break;
      default:
        break;
    }
  }

  void sendBinaryFrame(Map<String, dynamic> frame) {
    if (!isConnected) return;
    _transport.sendBytes(BinaryMessageCodec.encode(frame));
  }

  void sendPresence(String status) {
    sendBinaryFrame({'type': 'presence', 'status': status});
  }

  void sendTyping(String receiverUid, bool isTyping) {
    sendBinaryFrame({
      'type': 'typing',
      'receiverUid': receiverUid,
      'typing': isTyping,
    });
  }

  void sendCallSignal(String receiverUid, Map<String, dynamic> signal) {
    sendBinaryFrame({
      ...signal,
      'type': 'call_signal',
      'receiverUid': receiverUid,
    });
  }

  void sendAck(String messageId) {
    if (messageId.isEmpty) return;
    sendBinaryFrame({'type': 'ack', 'id': messageId});
  }
}
