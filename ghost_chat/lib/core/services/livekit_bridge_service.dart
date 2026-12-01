import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../security/auth_token_manager.dart';
import 'voice_fx_service.dart';

enum LiveKitConnectionState {
  idle,
  fetchingToken,
  ready,
  fallbackMesh,
}

class LiveKitRoomCredentials {
  final String url;
  final String token;
  final String room;
  final String identity;
  final DateTime fetchedAt;

  const LiveKitRoomCredentials({
    required this.url,
    required this.token,
    required this.room,
    required this.identity,
    required this.fetchedAt,
  });

  bool get isValid => url.isNotEmpty && token.isNotEmpty;
}

/// LiveKit Cloud SFU köprüsü:
/// `POST /api/livekit/token` uç noktasından Firebase ID token doğrulamasıyla
/// imzalı LiveKit JWT'si alır. Backend'de `LIVEKIT_API_SECRET` henüz tanımlı
/// değilse veya ağ erişilemiyorsa sorunsuzca P2P WebRTC Mesh moduna düşer.
class LiveKitBridgeService extends ChangeNotifier {
  LiveKitBridgeService._();
  static final LiveKitBridgeService instance = LiveKitBridgeService._();

  LiveKitConnectionState _state = LiveKitConnectionState.idle;
  LiveKitRoomCredentials? _activeCredentials;
  String? _lastError;

  LiveKitConnectionState get state => _state;
  LiveKitRoomCredentials? get activeCredentials => _activeCredentials;
  String? get lastError => _lastError;
  bool get isSfuReady =>
      _state == LiveKitConnectionState.ready &&
      (_activeCredentials?.isValid ?? false);

  /// Oda için imzalı LiveKit JWT token'ı ister.
  /// Başarılı olursa [LiveKitRoomCredentials] döner; aksi halde `null` döner
  /// ve durumu [LiveKitConnectionState.fallbackMesh] olarak işaretler.
  Future<LiveKitRoomCredentials?> requestRoomToken({
    required String roomName,
    String? displayName,
    http.Client? client,
  }) async {
    final cleanRoom = roomName.trim();
    if (cleanRoom.isEmpty) {
      _state = LiveKitConnectionState.fallbackMesh;
      _lastError = 'Geçersiz oda adı';
      notifyListeners();
      return null;
    }

    _state = LiveKitConnectionState.fetchingToken;
    _lastError = null;
    notifyListeners();

    final httpClient = client ?? http.Client();
    final shouldClose = client == null;

    try {
      final idToken = await _resolveFirebaseIdToken();
      if (idToken == null || idToken.isEmpty) {
        _state = LiveKitConnectionState.fallbackMesh;
        _lastError = 'Oturum jetonu bulunamadı (P2P Mesh aktif)';
        notifyListeners();
        return null;
      }

      final uri = Uri.parse(VoiceFxService.instance.tokenEndpoint);
      final resp = await httpClient
          .post(
            uri,
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $idToken',
            },
            body: jsonEncode({
              'room': cleanRoom,
              if (displayName != null && displayName.trim().isNotEmpty)
                'name': displayName.trim(),
            }),
          )
          .timeout(const Duration(seconds: 8));

      if (resp.statusCode == 200) {
        final body = jsonDecode(resp.body) as Map<String, dynamic>;
        final creds = LiveKitRoomCredentials(
          url: '${body['url'] ?? VoiceFxService.instance.sfuServerUrl}',
          token: '${body['token'] ?? ''}',
          room: '${body['room'] ?? cleanRoom}',
          identity: '${body['identity'] ?? ''}',
          fetchedAt: DateTime.now(),
        );
        if (creds.isValid) {
          _activeCredentials = creds;
          _state = LiveKitConnectionState.ready;
          _lastError = null;
          notifyListeners();
          return creds;
        }
      }

      _state = LiveKitConnectionState.fallbackMesh;
      _lastError = 'SFU jetonu alınamadı (HTTP ${resp.statusCode})';
      notifyListeners();
      return null;
    } catch (e) {
      _state = LiveKitConnectionState.fallbackMesh;
      _lastError = 'SFU erişilemedi, P2P Mesh devrede';
      notifyListeners();
      return null;
    } finally {
      if (shouldClose) httpClient.close();
    }
  }

  void disconnect() {
    _activeCredentials = null;
    _state = LiveKitConnectionState.idle;
    _lastError = null;
    notifyListeners();
  }

  Future<String?> _resolveFirebaseIdToken() async {
    try {
      if (Firebase.apps.isNotEmpty) {
        final token = await FirebaseAuth.instance.currentUser?.getIdToken();
        if (token != null && token.isNotEmpty) return token;
      }
    } catch (_) {}
    try {
      return await AuthTokenManager.instance.getValidIdToken();
    } catch (_) {
      return null;
    }
  }
}
