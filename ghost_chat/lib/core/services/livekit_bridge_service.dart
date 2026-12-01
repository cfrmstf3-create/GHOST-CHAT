import 'dart:async';
import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart' as webrtc;
import 'package:http/http.dart' as http;
import 'package:livekit_client/livekit_client.dart' as lk;

import '../security/auth_token_manager.dart';
import 'voice_fx_service.dart';

enum LiveKitConnectionState {
  idle,
  fetchingToken,
  connecting,
  ready,
  connected,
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

/// LiveKit Cloud SFU medya köprüsü (`livekit_client`):
///
/// 1. `POST /api/livekit/token` uç noktasından Firebase ID token doğrulamasıyla
///    imzalı LiveKit JWT'si alır.
/// 2. LiveKit Cloud SFU odasına tek bağlantı açar (100–500 kişi kapasite +
///    dahili TURN/relay ile 4.5G/CGNAT uyumluluğu).
/// 3. Backend'de `LIVEKIT_API_SECRET` henüz tanımlı değilse veya ağ erişilemezse
///    sorunsuzca P2P WebRTC Mesh moduna ([LiveKitConnectionState.fallbackMesh])
///    düşer.
class LiveKitBridgeService extends ChangeNotifier {
  LiveKitBridgeService._();
  static final LiveKitBridgeService instance = LiveKitBridgeService._();

  LiveKitConnectionState _state = LiveKitConnectionState.idle;
  LiveKitRoomCredentials? _activeCredentials;
  String? _lastError;
  lk.Room? _room;
  lk.EventsListener<lk.RoomEvent>? _listener;
  bool _deafened = false;

  LiveKitConnectionState get state => _state;
  LiveKitRoomCredentials? get activeCredentials => _activeCredentials;
  String? get lastError => _lastError;
  lk.Room? get room => _room;

  bool get isConnected =>
      _state == LiveKitConnectionState.connected && _room != null;

  bool get isSfuReady =>
      (_state == LiveKitConnectionState.ready ||
          _state == LiveKitConnectionState.connected) &&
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
    } catch (_) {
      _state = LiveKitConnectionState.fallbackMesh;
      _lastError = 'SFU erişilemedi, P2P Mesh devrede';
      notifyListeners();
      return null;
    } finally {
      if (shouldClose) httpClient.close();
    }
  }

  /// LiveKit SFU odasına bağlanır ve ses/görüntü yayınını başlatır.
  /// Başarılı olursa `true`, aksi halde `false` döner (P2P Mesh yedek olarak devam eder).
  Future<bool> connectToRoom({
    required String roomName,
    String? displayName,
    bool enableMic = true,
    bool enableCamera = false,
    bool enableScreenShare = false,
  }) async {
    await disconnect();
    final creds = await requestRoomToken(
      roomName: roomName,
      displayName: displayName,
    );
    if (creds == null || !creds.isValid) return false;

    _state = LiveKitConnectionState.connecting;
    notifyListeners();

    lk.Room? room;
    try {
      final fx = VoiceFxService.instance;
      room = lk.Room(
        roomOptions: lk.RoomOptions(
          adaptiveStream: true,
          dynacast: true,
          defaultAudioCaptureOptions: lk.AudioCaptureOptions(
            echoCancellation: fx.echoCancellation,
            noiseSuppression: fx.noiseSuppression,
            autoGainControl: fx.autoGainControl,
          ),
          defaultAudioPublishOptions: const lk.AudioPublishOptions(
            dtx: true,
          ),
        ),
      );

      _listener = room.createListener()
        ..on<lk.RoomEvent>((event) {
          if (event is lk.TrackSubscribedEvent && _deafened) {
            final track = event.track;
            if (track is lk.RemoteAudioTrack) {
              unawaited(track.disable());
            }
          }
          notifyListeners();
        });

      await room
          .connect(creds.url, creds.token)
          .timeout(const Duration(seconds: 12));

      _room = room;
      _state = LiveKitConnectionState.connected;
      _lastError = null;

      try {
        await room.localParticipant?.setMicrophoneEnabled(enableMic);
      } catch (_) {}
      if (enableCamera) {
        try {
          await room.localParticipant?.setCameraEnabled(true);
        } catch (_) {}
      }
      if (enableScreenShare) {
        try {
          await room.localParticipant?.setScreenShareEnabled(true);
        } catch (_) {}
      }

      notifyListeners();
      return true;
    } catch (_) {
      try {
        await _listener?.dispose();
      } catch (_) {}
      _listener = null;
      try {
        await room?.disconnect();
        await room?.dispose();
      } catch (_) {}
      _room = null;
      _state = LiveKitConnectionState.fallbackMesh;
      _lastError = 'LiveKit SFU bağlantısı kurulamadı, P2P Mesh aktif';
      notifyListeners();
      return false;
    }
  }

  Future<void> setMicrophoneEnabled(bool enabled) async {
    if (!isConnected) return;
    try {
      await _room?.localParticipant?.setMicrophoneEnabled(enabled);
      notifyListeners();
    } catch (_) {}
  }

  Future<void> setCameraEnabled(bool enabled) async {
    if (!isConnected) return;
    try {
      await _room?.localParticipant?.setCameraEnabled(enabled);
      notifyListeners();
    } catch (_) {}
  }

  Future<void> setScreenShareEnabled(bool enabled) async {
    if (!isConnected) return;
    try {
      await _room?.localParticipant?.setScreenShareEnabled(enabled);
      notifyListeners();
    } catch (_) {}
  }

  Future<void> setDeafened(bool deafened) async {
    _deafened = deafened;
    final r = _room;
    if (r == null) return;
    for (final p in r.remoteParticipants.values) {
      for (final pub in p.audioTrackPublications) {
        final track = pub.track;
        if (track is lk.RemoteAudioTrack) {
          try {
            if (deafened) {
              await track.disable();
            } else {
              await track.enable();
            }
          } catch (_) {}
        }
      }
    }
    notifyListeners();
  }

  /// Belirli bir katılımcının (Firebase UID / LiveKit identity) aktif video
  /// veya ekran paylaşımı [webrtc.MediaStream] akışını döner.
  webrtc.MediaStream? remoteVideoStreamOf(String identity) {
    final r = _room;
    if (r == null || identity.isEmpty) return null;
    final p = r.remoteParticipants[identity];
    if (p == null) return null;
    for (final pub in p.videoTrackPublications) {
      final track = pub.track;
      if (track is lk.RemoteVideoTrack && !pub.muted) {
        return track.mediaStream;
      }
    }
    return null;
  }

  /// Yerel kullanıcının aktif kamera/ekran [webrtc.MediaStream] akışı.
  webrtc.MediaStream? get localVideoStream {
    final lp = _room?.localParticipant;
    if (lp == null) return null;
    for (final pub in lp.videoTrackPublications) {
      final track = pub.track;
      if (track is lk.LocalVideoTrack && !pub.muted) {
        return track.mediaStream;
      }
    }
    return null;
  }

  Future<void> disconnect() async {
    _deafened = false;
    final listener = _listener;
    _listener = null;
    final room = _room;
    _room = null;
    _activeCredentials = null;
    _state = LiveKitConnectionState.idle;
    _lastError = null;
    try {
      await listener?.dispose();
    } catch (_) {}
    try {
      await room?.disconnect();
    } catch (_) {}
    try {
      await room?.dispose();
    } catch (_) {}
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
