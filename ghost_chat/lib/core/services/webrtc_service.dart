import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:http/http.dart' as http;

import '../security/auth_token_manager.dart';
import '../security/webrtc_e2ee_service.dart';
import 'app_data_service.dart';
import 'call_foreground_service.dart';
import 'call_signaling_service.dart';
import 'media_codec_optimizer.dart';
import 'screen_share_capture.dart';

/// Karşı tarafın medya durumu (kamera açık mı, ekran paylaşıyor mu, mikrofon kapalı mı).
class RemoteMediaState {
  final bool video;
  final bool screen;
  final bool muted;
  final int ts;

  const RemoteMediaState({
    this.video = false,
    this.screen = false,
    this.muted = false,
    this.ts = 0,
  });

  bool get showsVideo => video || screen;

  Map<String, dynamic> toMap() =>
      {'video': video, 'screen': screen, 'muted': muted, 'ts': ts};

  static RemoteMediaState? fromMap(dynamic raw) {
    if (raw is! Map) return null;
    return RemoteMediaState(
      video: raw['video'] == true,
      screen: raw['screen'] == true,
      muted: raw['muted'] == true,
      ts: (raw['ts'] as num?)?.toInt() ?? 0,
    );
  }
}

/// Bire bir sesli / görüntülü arama için WebRTC motoru.
///
/// Tasarım ilkeleri:
/// * Ses ve video için iki sabit transceiver kullanılır. Video transceiver
///   sesli aramada da `sendrecv` olarak açılır; böylece kamera açma veya
///   ekran paylaşımı yeniden SDP pazarlığı gerektirmeden
///   `RTCRtpSender.replaceTrack` ile yapılır.
/// * Medya durumu (kamera / ekran / mikrofon) hem DataChannel hem de sinyal
///   kanalı üzerinden karşı tarafa bildirilir.
/// * Uzak ICE adayları uzak SDP ayarlanana kadar kuyrukta bekletilir.
///
/// SES KALİTESİ OPTİMİZASYONLARI:
/// * AEC (Acoustic Echo Cancellation), ANS (Automatic Noise Suppression),
///   AGC (Automatic Gain Control) varsayılan olarak açıktır (openLocalMedia).
/// * Opus codec ayarları: FEC (Forward Error Correction) paket kaybını telafi
///   eder, DTX (Discontinuous Transmission) sessizlik sırasında bant genişliği
///   tasarrufu sağlar, bitrate 32-40kbps sohbet için idealdir.
///   NOT: Flutter WebRTC bu ayarları doğrudan API olarak sunmaz; sunucu/SDP
///   seviyesinde yapılandırılmalıdır.
/// * Jitter Buffer: WebRTC'nin otomatik jitter buffer'ı kullanılır, manuel
///   ayar gerekli değildir.
///
/// AĞ GEÇİŞİ VE TURN GEREKSİNİMLERİ:
/// * Aşağıdaki STUN/TURN sunucuları farklı ağlar arası (farklı şehirler,
///   mobil veri ↔ Wi-Fi) güvenilir bağlantı için YETERLİ DEĞİLDİR.
/// * Üretim ortamında TURN sunucusu (Coturn/Twilio/Metered ücretli/LiveKit)
///   yapılandırılmalıdır.
/// * TCP fallback NAT/güvenlik duvarı kısıtlamalarına karşı önerilir.
class WebRTCService {
  WebRTCService() {
    AppDataService.instance.addListener(_applyAudioPrefs);
  }

  /// ============================================================================
  /// ICE SUNUCULARI - ÜRETİM İÇİN GÜNCELLEME GEREKLİ!
  /// ============================================================================
  /// UYARI: Aşağıdaki ücretsiz TURN sunucuları test içindir.
  /// Farklı ağlardaki kullanıcılar (mobil veri ↔ ev Wi-Fi'si, farklı şehirler)
  /// için güvenilir bağlantı, KENDİ TURN sunucunuzu (Coturn, Metered ücretli,
  /// Twilio, LiveKit Cloud vb.) eklemenizi gerektirir.
  ///
  /// Önerilen yapılandırma:
  /// 1. Coturn sunucusunu VPS'te kurun (UDP + TCP)
  /// 2. TCP fallback ekleyin (güvenlik duvarı kısıtlamaları için)
  /// 3. turn:your-turn-server.com:3478 (UDP)
  /// 4. turn:your-turn-server.com:3478?transport=tcp (TCP fallback)
  /// ============================================================================
  static const String _turnUrl =
      String.fromEnvironment('GHOST_TURN_URL', defaultValue: '');
  static const String _turnUsername =
      String.fromEnvironment('GHOST_TURN_USERNAME', defaultValue: '');
  static const String _turnCredential =
      String.fromEnvironment('GHOST_TURN_CREDENTIAL', defaultValue: '');
  static const String _turnEndpoint = String.fromEnvironment(
    'GHOST_TURN_ENDPOINT',
    defaultValue:
        'https://ghost-chat-backend-voae.onrender.com/api/turn/credentials',
  );

  static const Duration _turnFastTimeout = Duration(seconds: 3);
  static const Duration _turnColdStartTimeout = Duration(seconds: 25);

  static String _runtimeTurnUrl = '';
  static String _runtimeTurnUsername = '';
  static String _runtimeTurnCredential = '';
  static List<Map<String, dynamic>> _runtimeIceServers = const [];
  static DateTime? _runtimeTurnFetchedAt;
  static bool _turnEndpointMissing = false;
  static Future<bool>? _turnLoadInFlight;

  /// Çalışma zamanında (ör. uzak yapılandırmadan) TURN sunucusu tanımlamak için.
  static void configureRuntimeTurn({
    required String url,
    String username = '',
    String credential = '',
  }) {
    _runtimeTurnUrl = url.trim();
    _runtimeTurnUsername = username.trim();
    _runtimeTurnCredential = credential.trim();
  }

  /// Test ve sıfırlama için dinamik TURN önbelleğini temizler.
  @visibleForTesting
  static void resetRuntimeTurn() {
    _runtimeTurnUrl = '';
    _runtimeTurnUsername = '';
    _runtimeTurnCredential = '';
    _runtimeIceServers = const [];
    _runtimeTurnFetchedAt = null;
    _turnEndpointMissing = false;
    _turnLoadInFlight = null;
  }

  /// Derleme zamanı TURN'ü veya backend'den gelen ICE sunucusu var mı?
  static bool get hasTurnRelay {
    if (_turnUrl.isNotEmpty || _runtimeTurnUrl.isNotEmpty) return true;
    return _runtimeIceServers.isNotEmpty;
  }

  /// Backend (`/api/turn/credentials`) üzerinden dinamik TURN ICE sunucularını
  /// yükler. `--dart-define=GHOST_TURN_URL` veya manuel `configureRuntimeTurn`
  /// tanımlıysa istek atmaz. 404 (eski backend) oturum boyunca tekrar denenmez.
  /// Hata/503 durumunda sessizce STUN yoluna devam edilir.
  static Future<bool> ensureRuntimeTurnLoaded({
    http.Client? client,
    Future<String?> Function()? authTokenResolver,
    Duration? timeout,
  }) async {
    if (_turnUrl.isNotEmpty || _runtimeTurnUrl.isNotEmpty) {
      return true;
    }
    if (_turnEndpointMissing) return false;
    final fetchedAt = _runtimeTurnFetchedAt;
    if (_runtimeIceServers.isNotEmpty &&
        fetchedAt != null &&
        DateTime.now().difference(fetchedAt) < const Duration(minutes: 10)) {
      return true;
    }
    final inflight = _turnLoadInFlight;
    if (inflight != null) return inflight;
    final future = _fetchRuntimeTurn(
      client: client,
      authTokenResolver: authTokenResolver,
      timeout: timeout ?? _turnFastTimeout,
    );
    _turnLoadInFlight = future;
    try {
      return await future;
    } finally {
      if (identical(_turnLoadInFlight, future)) {
        _turnLoadInFlight = null;
      }
    }
  }

  static Future<bool> _fetchRuntimeTurn({
    http.Client? client,
    Future<String?> Function()? authTokenResolver,
    required Duration timeout,
  }) async {
    String? idToken;
    if (authTokenResolver != null) {
      idToken = await authTokenResolver();
    } else {
      try {
        if (Firebase.apps.isNotEmpty) {
          idToken = await FirebaseAuth.instance.currentUser?.getIdToken();
        }
      } catch (_) {}
      if (idToken == null || idToken.isEmpty) {
        try {
          idToken = await AuthTokenManager.instance.getValidIdToken();
        } catch (_) {}
      }
    }
    if (idToken == null || idToken.isEmpty) {
      return false;
    }

    final httpClient = client ?? http.Client();
    final shouldClose = client == null;
    try {
      final resp = await httpClient.get(
        Uri.parse(_turnEndpoint),
        headers: {'Authorization': 'Bearer $idToken'},
      ).timeout(timeout);
      if (resp.statusCode == 404) {
        _turnEndpointMissing = true;
        return false;
      }
      if (resp.statusCode != 200) {
        return false;
      }
      final decoded = jsonDecode(resp.body);
      if (decoded is! Map) {
        return false;
      }
      final rawList = decoded['iceServers'];
      if (rawList is! List) {
        return false;
      }
      final parsed = <Map<String, dynamic>>[];
      for (final item in rawList) {
        if (item is Map && item['urls'] != null) {
          parsed.add(Map<String, dynamic>.from(item));
        }
      }
      if (parsed.isEmpty) {
        return false;
      }
      _runtimeIceServers = parsed;
      _runtimeTurnFetchedAt = DateTime.now();
      return true;
    } catch (e) {
      debugPrint('WebRTCService.ensureRuntimeTurnLoaded: $e');
      return false;
    } finally {
      if (shouldClose) {
        httpClient.close();
      }
    }
  }

  static List<Map<String, dynamic>> get iceServers {
    final activeTurnUrl =
        _runtimeTurnUrl.isNotEmpty ? _runtimeTurnUrl : _turnUrl;
    final activeTurnUser =
        _runtimeTurnUrl.isNotEmpty ? _runtimeTurnUsername : _turnUsername;
    final activeTurnCred =
        _runtimeTurnUrl.isNotEmpty ? _runtimeTurnCredential : _turnCredential;
    return [
      {
        'urls': [
          'stun:stun.l.google.com:19302',
          'stun:stun1.l.google.com:19302',
          'stun:stun2.l.google.com:19302',
          'stun:stun.cloudflare.com:3478',
        ],
      },
      if (activeTurnUrl.isNotEmpty)
        {
          'urls': [
            activeTurnUrl,
            if (!activeTurnUrl.contains('transport='))
              '$activeTurnUrl?transport=tcp',
          ],
          if (activeTurnUser.isNotEmpty) 'username': activeTurnUser,
          if (activeTurnCred.isNotEmpty) 'credential': activeTurnCred,
        },
      ..._runtimeIceServers,
    ];
  }

  RTCPeerConnection? _pc;
  RTCDataChannel? _dc;
  RTCRtpSender? _audioSender;
  RTCRtpSender? _videoSender;

  MediaStream? _micStream;
  MediaStream? _cameraStream;
  MediaStream? _screenStream;
  MediaStream? _remoteStream;
  MediaStream? _remoteFallbackStream;
  MediaStreamTrack? _remoteVideoTrack;
  MediaStream? _remoteVideoStream;
  MediaStream? _remoteVideoOwnStream;

  String? _callId;
  String? _peerUid;
  bool _isCaller = false;
  bool _remoteDescriptionSet = false;
  bool _offerHandled = false;
  bool _answerHandled = false;
  bool _closed = false;
  bool _forceRelay = false;
  bool _e2eeConfirmed = false;
  bool _peerConnected = false;

  /// P2P bağlantısı şu an bağlı mı (SFU geçişi geri alınırken kullanılır)?
  bool get isPeerConnected => _peerConnected && _pc != null && !_closed;
  final List<Map<String, dynamic>> _pendingRemoteIce = [];

  bool _micEnabled = true;
  bool _screenSharing = false;
  String _facingMode = 'user';

  RemoteMediaState _remoteState = const RemoteMediaState();
  bool _remoteStateKnown = false;

  final _remoteStreamCtrl = StreamController<MediaStream>.broadcast();
  final _remoteStateCtrl = StreamController<RemoteMediaState>.broadcast();
  final _connectionCtrl = StreamController<RTCPeerConnectionState>.broadcast();
  final _localChangedCtrl = StreamController<void>.broadcast();

  // ---------------- Okuma API'si ----------------
  Stream<MediaStream> get remoteStreamUpdates => _remoteStreamCtrl.stream;
  Stream<RemoteMediaState> get remoteStateUpdates => _remoteStateCtrl.stream;
  Stream<RTCPeerConnectionState> get connectionStateUpdates =>
      _connectionCtrl.stream;

  /// Yerel önizleme / durum değiştiğinde tetiklenir.
  Stream<void> get localChanges => _localChangedCtrl.stream;

  MediaStream? get remoteStream => _remoteStream;

  /// Karşı tarafın video alıcısındaki track (kamera veya ekran paylaşımı).
  /// Ekran paylaşımı / kamera `replaceTrack` ile değiştiğinde aynı kalır;
  /// görüntüleyici doğrudan bu track'e bağlanır.
  MediaStreamTrack? get remoteVideoTrack => _remoteVideoTrack;

  /// Uzak video track'ini KESİN içeren akış (renderer bunu kullanmalı).
  MediaStream? get remoteVideoStream => _remoteVideoStream;
  MediaStream? get cameraStream => _cameraStream;
  MediaStream? get screenStream => _screenStream;
  RemoteMediaState get remoteState => _remoteState;
  bool get remoteStateKnown => _remoteStateKnown;
  bool get isMicEnabled => _micEnabled;
  bool get isCameraEnabled =>
      _cameraStream?.getVideoTracks().isNotEmpty ?? false;
  bool get isScreenSharing => _screenSharing;
  bool get hasMicrophone => _micStream?.getAudioTracks().isNotEmpty ?? false;
  bool get isFrontCamera => _facingMode == 'user';
  bool get isRelayOnly => _forceRelay;

  /// İki taraf offer/answer ile FrameCryptor'da ve aynı anahtarda anlaştı mı?
  /// SFU'ya geçerken E2EE yalnızca bu durumda açılır; tek taraflı şifreleme
  /// sessiz aramaya yol açar.
  bool get e2eeConfirmed =>
      _e2eeConfirmed &&
      _callId != null &&
      WebRTCE2EEService.instance.isE2EEActive(_callId!);

  /// Yerel önizleme aynalansın mı? Masaüstü web kameraları her zaman kullanıcıya
  /// bakar; mobilde yalnızca ön kamera aynalanır (arka kamerada yazılar ters
  /// görünmesin). Ekran paylaşımı hiçbir zaman aynalanmaz. Karşı tarafa giden
  /// görüntü hiçbir durumda aynalanmaz; bu yalnızca önizlemeyi etkiler.
  /// Kamera etiketinden yön: Android "Camera 1, Facing back", iOS "Back Camera".
  @visibleForTesting
  static String? facingFromLabel(String label) {
    final l = label.toLowerCase();
    if (l.contains('back') || l.contains('rear') || l.contains('environment')) {
      return 'environment';
    }
    if (l.contains('front') || l.contains('user') || l.contains('selfie')) {
      return 'user';
    }
    return null;
  }

  static bool shouldMirrorLocal({
    required bool userPrefersMirror,
    required bool frontCamera,
    required bool screenSharing,
    bool? desktop,
  }) {
    if (!userPrefersMirror || screenSharing) return false;
    if (desktop ?? isDesktop) return true;
    return frontCamera;
  }

  @visibleForTesting
  bool get hasVideoSenderForTest => _videoSender != null;

  @visibleForTesting
  bool get hasPeerConnectionForTest => _pc != null && !_closed;

  /// Bire bir aramada video kodeği: VP8 her cihazda donanım/yazılım
  /// kodlayıcıyla çalışır ve FrameCryptor (E2EE) ile uyumludur. AV1 telefonlarda
  /// yazılımla kodlandığı için kare gönderemiyor, karşı taraf siyah ekran
  /// görüyordu; bu yüzden P2P'de kullanıcı tercihine bakılmaz.
  static const PreferredVideoCodec p2pVideoCodec = PreferredVideoCodec.vp8;

  static bool get isMobile => !kIsWeb && (Platform.isAndroid || Platform.isIOS);
  static bool get isDesktop =>
      !kIsWeb && (Platform.isWindows || Platform.isLinux || Platform.isMacOS);

  /// Ekran paylaşımı bu platformda destekleniyor mu?
  static bool get screenShareSupported => !kIsWeb && !Platform.isIOS;

  // =====================================================================
  // YEREL MEDYA
  // =====================================================================

  /// Mikrofonu (zorunlu) ve isteğe bağlı olarak kamerayı açar.
  /// Mikrofon açılamazsa istisna fırlatır. Kamera açılamazsa sesli devam eder.
  Future<void> openLocalMedia({required bool video}) async {
    _micStream = await _getUserMediaWithFallback(
      primary: {
        'audio': AppDataService.instance.microphoneConstraints,
        'video': false,
      },
      fallback: {'audio': true, 'video': false},
    );

    if (video) {
      try {
        _cameraStream = await _openCamera();
      } catch (e) {
        debugPrint('WebRTC: Kamera açılamadı, sesli devam ediliyor: $e');
        _cameraStream = null;
      }
    }
    if (_closed) {
      // Arama, medya açılırken kapatıldı: donanımı hemen serbest bırak.
      await _disposeStream(_micStream);
      await _disposeStream(_cameraStream);
      _micStream = null;
      _cameraStream = null;
      throw StateError('Arama kapatıldı');
    }
    _applyAudioPrefs();
    _emitLocal();
  }

  Future<MediaStream> _getUserMediaWithFallback({
    required Map<String, dynamic> primary,
    required Map<String, dynamic> fallback,
  }) async {
    final needsAudio = fallback['audio'] != false;
    final needsVideo = fallback['video'] != false;
    try {
      final stream = await navigator.mediaDevices.getUserMedia(primary);
      if (needsAudio && stream.getAudioTracks().isEmpty) {
        await _disposeStream(stream);
        throw StateError('Mikrofon açıldı ama ses track bulunamadı');
      }
      if (needsVideo && stream.getVideoTracks().isEmpty) {
        await _disposeStream(stream);
        throw StateError('Kamera açıldı ama görüntü track bulunamadı');
      }
      return stream;
    } catch (e) {
      debugPrint(
          'WebRTC: getUserMedia birincil kısıtlar başarısız ($e), yedek deneniyor');
      final stream = await navigator.mediaDevices.getUserMedia(fallback);
      if (needsAudio && stream.getAudioTracks().isEmpty) {
        debugPrint('WebRTC: UYARI - Mikrofon açıldı ama ses track bulunamadı');
        await _disposeStream(stream);
        throw StateError('Mikrofon açıldı ama ses track bulunamadı');
      }
      if (needsVideo && stream.getVideoTracks().isEmpty) {
        debugPrint(
            'WebRTC: UYARI - Kamera açıldı ama görüntü track bulunamadı');
        await _disposeStream(stream);
        throw StateError('Kamera açıldı ama görüntü track bulunamadı');
      }
      debugPrint(
          'WebRTC: yedek akış açıldı (audio=${stream.getAudioTracks().length}, video=${stream.getVideoTracks().length})');
      return stream;
    }
  }

  Future<MediaStream> _openCamera({String? deviceId}) {
    final Map<String, dynamic> videoConstraints = deviceId != null
        ? {
            'deviceId': deviceId,
            'width': {'ideal': 1280},
            'height': {'ideal': 720},
            'frameRate': {'ideal': 30},
          }
        : {
            'facingMode': _facingMode,
            'width': {'ideal': 1280},
            'height': {'ideal': 720},
            'frameRate': {'ideal': 30},
          };
    return _getUserMediaWithFallback(
      primary: {'audio': false, 'video': videoConstraints},
      fallback: {'audio': false, 'video': true},
    );
  }

  Map<String, dynamic> _peerConnectionConfig({required bool forceRelay}) {
    return {
      'iceServers': iceServers,
      'sdpSemantics': 'unified-plan',
      'bundlePolicy': 'max-bundle',
      'rtcpMuxPolicy': 'require',
      'iceCandidatePoolSize': 2,
      if (forceRelay) 'iceTransportPolicy': 'relay',
      if (kIsWeb && WebRTCE2EEService.isSupported)
        'encodedInsertableStreams': true,
    };
  }

  /// Soğuk başlayan TURN uç noktası geç yanıt verirse açık eşleşmenin ICE
  /// sunucularını günceller. Uç nokta yoksa (404) yeniden beklemez.
  Future<void> _upgradeIceWithTurn() async {
    final ok = await ensureRuntimeTurnLoaded(timeout: _turnColdStartTimeout);
    final pc = _pc;
    if (!ok || _closed || pc == null || _peerConnected) return;
    try {
      await pc.setConfiguration(_peerConnectionConfig(forceRelay: _forceRelay));
      await pc.restartIce();
    } catch (e) {
      debugPrint('WebRTCService TURN ICE yenileme: $e');
    }
  }

  // =====================================================================
  // PEER CONNECTION
  // =====================================================================

  Future<void> createPeer({
    required String callId,
    required String peerUid,
    required bool isCaller,
    bool enableFrameCryptor = false,
    bool forceRelay = false,
  }) async {
    if (_closed) throw StateError('Arama kapatıldı');
    _callId = callId;
    _peerUid = peerUid;
    _isCaller = isCaller;
    _forceRelay = forceRelay;

    // WebRTC P2P medya akışı her platformda zorunlu DTLS-SRTP ile şifrelenir.
    // Ek FrameCryptor katmanı platform desteği ve ortak pazarlıkla tüm
    // platformlarda (masaüstü ve mobil dahil) simetrik olarak etkinleştirilir.
    if (enableFrameCryptor && WebRTCE2EEService.isSupported) {
      await WebRTCE2EEService.instance.initCall(callId, peerUid);
    }

    // Dinamik TURN sunucusu varsa hızlıca (en fazla 3 sn) yükle.
    // Render soğuk başlangıcı bu süreyi aşarsa bağlantı STUN ile açılır ve
    // kimlik bilgisi gelince ICE yenilenir.
    try {
      await ensureRuntimeTurnLoaded(
        timeout: forceRelay ? _turnColdStartTimeout : _turnFastTimeout,
      );
    } catch (_) {}

    final config = _peerConnectionConfig(forceRelay: forceRelay);
    final created = await createPeerConnection(config);

    if (_closed) {
      await created.close();
      throw StateError('Arama kapatıldı');
    }
    _pc = created;
    final pc = created;
    if (!hasTurnRelay && !_turnEndpointMissing && !_closed) {
      unawaited(_upgradeIceWithTurn());
    }

    pc.onIceCandidate = (candidate) {
      if (candidate.candidate == null || candidate.candidate!.isEmpty) return;
      CallSignalingService.instance.sendIceCandidate(
        callId,
        {
          'candidate': candidate.candidate,
          'sdpMid': candidate.sdpMid,
          'sdpMLineIndex': candidate.sdpMLineIndex,
        },
        isCaller: isCaller,
      );
    };

    pc.onTrack = _onRemoteTrack;

    pc.onConnectionState = (state) {
      debugPrint('WebRTC: bağlantı durumu $state');
      _peerConnected =
          state == RTCPeerConnectionState.RTCPeerConnectionStateConnected;
      if (!_connectionCtrl.isClosed) _connectionCtrl.add(state);
      if (state == RTCPeerConnectionState.RTCPeerConnectionStateConnected) {
        _applyBitrateLimits();
        _sendMediaState();
      }
    };

    pc.onIceConnectionState = (state) {
      debugPrint('WebRTC: ICE durumu $state');
      // Bazı platformlarda onConnectionState tetiklenmez; ICE durumundan türet.
      if (_connectionCtrl.isClosed) return;
      if (state == RTCIceConnectionState.RTCIceConnectionStateConnected ||
          state == RTCIceConnectionState.RTCIceConnectionStateCompleted) {
        _peerConnected = true;
        _applyBitrateLimits();
        _sendMediaState();
        _connectionCtrl
            .add(RTCPeerConnectionState.RTCPeerConnectionStateConnected);
      } else if (state == RTCIceConnectionState.RTCIceConnectionStateFailed) {
        _peerConnected = false;
        _connectionCtrl
            .add(RTCPeerConnectionState.RTCPeerConnectionStateFailed);
      } else if (state ==
          RTCIceConnectionState.RTCIceConnectionStateDisconnected) {
        _peerConnected = false;
        _connectionCtrl
            .add(RTCPeerConnectionState.RTCPeerConnectionStateDisconnected);
      }
    };

    // Medya durumu için önceden pazarlıklı (negotiated) DataChannel.
    try {
      final init = RTCDataChannelInit()
        ..negotiated = true
        ..id = 7
        ..ordered = true;
      _dc = await pc.createDataChannel('ghost-state', init);
      _dc!.onDataChannelState = (state) {
        if (state == RTCDataChannelState.RTCDataChannelOpen) _sendMediaState();
      };
      _dc!.onMessage = (msg) {
        try {
          final map = jsonDecode(msg.text) as Map<String, dynamic>;
          if (map['type'] == 'state') applyRemoteState(map);
        } catch (_) {}
      };
    } catch (e) {
      debugPrint(
          'WebRTC: DataChannel oluşturulamadı (sinyal kanalı kullanılacak): $e');
    }

    if (isCaller) {
      // Sabit sıra: önce ses, sonra video. Video sesli aramada da sendrecv.
      final streams = _micStream != null ? [_micStream!] : <MediaStream>[];
      final audioTrack = _micStream?.getAudioTracks().firstOrNull;
      final audioInit = RTCRtpTransceiverInit(
          direction: TransceiverDirection.SendRecv, streams: streams);
      final audioTx = audioTrack != null
          ? await pc.addTransceiver(
              track: audioTrack,
              kind: RTCRtpMediaType.RTCRtpMediaTypeAudio,
              init: audioInit)
          : await pc.addTransceiver(
              kind: RTCRtpMediaType.RTCRtpMediaTypeAudio, init: audioInit);
      _audioSender = audioTx.sender;

      final camTrack = _cameraStream?.getVideoTracks().firstOrNull;
      final videoInit = RTCRtpTransceiverInit(
        direction: TransceiverDirection.SendRecv,
        streams: streams,
      );
      final videoTx = camTrack != null
          ? await pc.addTransceiver(
              track: camTrack,
              kind: RTCRtpMediaType.RTCRtpMediaTypeVideo,
              init: videoInit,
            )
          : await pc.addTransceiver(
              kind: RTCRtpMediaType.RTCRtpMediaTypeVideo,
              init: videoInit,
            );
      _videoSender = videoTx.sender;

      // E2EE sender cryptors kur
      // Not: Sesli aramada (camTrack == null) boş video transceiver'a FrameCryptor
      // bağlamak Android native C++ katmanında çökme (SIGSEGV) tetikleyebilir.
      if (WebRTCE2EEService.instance.isE2EEActive(callId)) {
        if (audioTrack != null) {
          await WebRTCE2EEService.instance
              .setupSenderCryptor(_audioSender!, callId, 'audio');
        }
        final video = _videoSender;
        if (video != null && camTrack != null) {
          await WebRTCE2EEService.instance
              .setupSenderCryptor(video, callId, 'video');
        }
      }
    }
  }

  Future<void> _onRemoteTrack(RTCTrackEvent event) async {
    if (_closed) return;
    debugPrint(
        'WebRTC: uzak track geldi (${event.track.kind}), streams=${event.streams.length}');

    // E2EE receiver cryptor kur
    if (_callId != null && WebRTCE2EEService.instance.isE2EEActive(_callId!)) {
      final receiver = event.receiver;
      await WebRTCE2EEService.instance.setupReceiverCryptor(
          receiver, _callId!, event.track.kind ?? 'unknown');
    }

    MediaStream? stream = event.streams.isNotEmpty ? event.streams.first : null;
    if (stream == null) {
      try {
        _remoteFallbackStream ??= await createLocalMediaStream(
            'ghost_remote_${DateTime.now().millisecondsSinceEpoch}');
        await _remoteFallbackStream!.addTrack(event.track);
        stream = _remoteFallbackStream;
      } catch (e) {
        debugPrint('WebRTC: uzak track yedek akışa eklenemedi: $e');
      }
    }
    if (event.track.kind == 'video') {
      _remoteVideoTrack = event.track;
      event.track.enabled = true;
      // Video track'ini içeren akışı bul; yoksa yalnız video için akış oluştur.
      // (Telefon replaceTrack ile gönderdiğinde track akışsız / ayrı akışta
      // gelebiliyor; masaüstü renderer ses akışında video bulamayıp siyah kalıyordu.)
      MediaStream? videoHolder;
      for (final s in event.streams) {
        if (s.getVideoTracks().any((t) => t.id == event.track.id)) {
          videoHolder = s;
          break;
        }
      }
      if (videoHolder == null) {
        try {
          _remoteVideoOwnStream ??= await createLocalMediaStream(
              'ghost_remote_video_${DateTime.now().millisecondsSinceEpoch}');
          for (final old in _remoteVideoOwnStream!.getVideoTracks()) {
            if (old.id != event.track.id) {
              await _remoteVideoOwnStream!.removeTrack(old);
            }
          }
          if (!_remoteVideoOwnStream!
              .getVideoTracks()
              .any((t) => t.id == event.track.id)) {
            await _remoteVideoOwnStream!.addTrack(event.track);
          }
          videoHolder = _remoteVideoOwnStream;
        } catch (e) {
          debugPrint('WebRTC: uzak video akışı oluşturulamadı: $e');
        }
      }
      _remoteVideoStream = videoHolder ?? stream;
    }
    if (stream == null) {
      if (_remoteVideoTrack != null && _remoteStream != null) {
        if (!_remoteStreamCtrl.isClosed) _remoteStreamCtrl.add(_remoteStream!);
      }
      return;
    }

    // AUDIO FIX: Explicitly enable audio tracks
    for (final track in stream.getAudioTracks()) {
      track.enabled = true;
    }
    final audioTracks = stream.getAudioTracks();
    debugPrint(
        'WebRTC: remote audio tracks: ${audioTracks.length}, enabled: ${audioTracks.map((t) => t.enabled).toList()}');

    _remoteStream = stream;
    _applyAudioPrefs();
    if (!_remoteStreamCtrl.isClosed) _remoteStreamCtrl.add(stream);
  }

  // =====================================================================
  // SDP
  // =====================================================================

  /// Arayan taraf: offer üretir ve sinyal kanalına gönderir.
  Future<void> makeOffer() async {
    final pc = _pc;
    if (pc == null || _callId == null) {
      throw StateError('Peer connection hazır değil');
    }
    final rawOffer = await pc.createOffer({});
    final optimizedSdp = MediaCodecOptimizer.optimizeSdp(rawOffer.sdp ?? '',
        preferredVideo: p2pVideoCodec);
    final offer = RTCSessionDescription(optimizedSdp, rawOffer.type);
    await pc.setLocalDescription(offer);
    final e2ee = WebRTCE2EEService.instance;
    await CallSignalingService.instance.sendOffer(_callId!, {
      'type': offer.type,
      'sdp': offer.sdp,
      'frameCryptor': e2ee.isE2EEActive(_callId!),
      if (e2ee.keyCheckFor(_callId!) != null)
        'e2eeKeyCheck': e2ee.keyCheckFor(_callId!),
    });
    debugPrint(
        'WebRTC: offer gönderildi (Opus+FEC/DTX, Video=${p2pVideoCodec.sdpName})');
  }

  /// Aranan taraf: offer'ı uygular, yerel track'leri bağlar, answer gönderir.
  Future<bool> handleOffer(Map<String, dynamic> data) async {
    final pc = _pc;
    final sdp = data['sdp']?.toString() ?? '';
    if (pc == null || _callId == null || sdp.isEmpty || _offerHandled) {
      return false;
    }
    _offerHandled = true;
    try {
      final offerHasFrameCryptor = data['frameCryptor'] == true;
      final e2ee = WebRTCE2EEService.instance;
      if (offerHasFrameCryptor) {
        if (!e2ee.isE2EEActive(_callId!) &&
            WebRTCE2EEService.isSupported &&
            _peerUid != null) {
          await e2ee.initCall(_callId!, _peerUid!);
        }
        if (e2ee.keyCheckMismatch(_callId!, data['e2eeKeyCheck'])) {
          // İki taraf farklı anahtar türetti: şifreleme açık kalırsa hiçbir
          // kare çözülemez. FrameCryptor kapatılır, medya DTLS-SRTP ile
          // (taşımada şifreli) akmaya devam eder.
          debugPrint(
              'WebRTC: E2EE anahtar parmak izi uyuşmadı, FrameCryptor kapatılıyor');
          await e2ee.cleanupCall(_callId!);
        }
      } else if (e2ee.isE2EEActive(_callId!)) {
        // Karşı taraf FrameCryptor desteklemiyor veya kapalı: tek taraflı şifrelemeyi önle.
        await e2ee.cleanupCall(_callId!);
      }
      _e2eeConfirmed = offerHasFrameCryptor && e2ee.isE2EEActive(_callId!);

      await pc.setRemoteDescription(
          RTCSessionDescription(sdp, data['type']?.toString() ?? 'offer'));
      _remoteDescriptionSet = true;

      await _attachLocalTracksAfterOffer(sdp);

      final rawAnswer = await pc.createAnswer({});
      final optimizedAnswerSdp = MediaCodecOptimizer.optimizeSdp(
          rawAnswer.sdp ?? '',
          preferredVideo: p2pVideoCodec);
      final answer = RTCSessionDescription(optimizedAnswerSdp, rawAnswer.type);
      await pc.setLocalDescription(answer);
      await CallSignalingService.instance.sendAnswer(_callId!, {
        'type': answer.type,
        'sdp': answer.sdp,
        'frameCryptor': e2ee.isE2EEActive(_callId!),
        if (e2ee.keyCheckFor(_callId!) != null)
          'e2eeKeyCheck': e2ee.keyCheckFor(_callId!),
      });
      debugPrint(
          'WebRTC: answer gönderildi (Opus+FEC/DTX, Video=${p2pVideoCodec.sdpName})');

      await _flushPendingIce();
      return true;
    } catch (e) {
      debugPrint('WebRTC: offer işlenemedi: $e');
      _offerHandled = false;
      return false;
    }
  }

  /// Offer sonrası oluşan transceiver'lara yerel ses/video track'lerini bağlar
  /// ve yönlerini sendrecv yapar (sonradan kamera / ekran paylaşımı için).
  Future<void> _attachLocalTracksAfterOffer(String offerSdp) async {
    final pc = _pc!;
    final midKinds = _parseMidKinds(offerSdp);
    final transceivers = await pc.getTransceivers();
    final streams = _micStream != null ? [_micStream!] : <MediaStream>[];

    for (final t in transceivers) {
      String? kind = midKinds[t.mid];
      kind ??= t.receiver.track?.kind;
      if (kind == 'audio' && _audioSender == null) {
        final track = _micStream?.getAudioTracks().firstOrNull;
        _audioSender = await _bindTransceiver(t, track, streams);
      } else if (kind == 'video' && _videoSender == null) {
        final track = _cameraStream?.getVideoTracks().firstOrNull;
        _videoSender = await _bindTransceiver(t, track, streams);
      }
    }

    // Beklenmedik durumda (transceiver eşlenemedi) klasik addTrack'e geri dön.
    if (_audioSender == null) {
      final track = _micStream?.getAudioTracks().firstOrNull;
      if (track != null) _audioSender = await pc.addTrack(track, _micStream!);
    }
    if (_videoSender == null) {
      await _ensureVideoSender();
    }

    // E2EE sender cryptor'ları aranan taraf (callee) için de simetrik kur.
    // Not: Sesli aramada (camTrack == null) boş video göndericisine FrameCryptor
    // bağlamak Android native katmanında SIGSEGV çökmesine yol açabilir.
    final callId = _callId;
    if (callId != null && WebRTCE2EEService.instance.isE2EEActive(callId)) {
      final audio = _audioSender;
      final audioTrack = _micStream?.getAudioTracks().firstOrNull;
      if (audio != null && audioTrack != null) {
        await WebRTCE2EEService.instance.setupSenderCryptor(
          audio,
          callId,
          'audio',
        );
      }
      final video = _videoSender;
      final camTrack = _cameraStream?.getVideoTracks().firstOrNull;
      if (video != null && camTrack != null) {
        await WebRTCE2EEService.instance.setupSenderCryptor(
          video,
          callId,
          'video',
        );
      }
    }
  }

  /// Sesli aramada kamera kapalı olsa da video göndericisi durur.
  /// Ekran paylaşımı bu göndericinin track'ini değiştirir.
  Future<void> _ensureVideoSender() async {
    if (_videoSender != null || _pc == null) return;
    final transceivers = await _pc!.getTransceivers();
    for (final t in transceivers) {
      final kind = t.sender.track?.kind ?? t.receiver.track?.kind;
      if (kind == 'video') {
        _videoSender = t.sender;
        return;
      }
    }
    if (transceivers.length >= 2) {
      _videoSender = transceivers.last.sender;
    }
  }

  Future<RTCRtpSender> _bindTransceiver(
    RTCRtpTransceiver t,
    MediaStreamTrack? track,
    List<MediaStream> streams,
  ) async {
    try {
      await t.setDirection(TransceiverDirection.SendRecv);
    } catch (e) {
      debugPrint('WebRTC: setDirection uyarısı: $e');
    }
    if (track != null) {
      await t.sender.replaceTrack(track);
    }
    if (streams.isNotEmpty) {
      try {
        await t.sender.setStreams(streams);
      } catch (e) {
        debugPrint('WebRTC: setStreams uyarısı: $e');
      }
    }
    return t.sender;
  }

  Map<String, String> _parseMidKinds(String sdp) {
    final result = <String, String>{};
    String? currentKind;
    for (final raw in sdp.split('\n')) {
      final line = raw.trim();
      if (line.startsWith('m=')) {
        currentKind = line.substring(2).split(' ').first;
      } else if (line.startsWith('a=mid:') && currentKind != null) {
        result[line.substring(6)] = currentKind;
      }
    }
    return result;
  }

  /// Arayan taraf: answer'ı uygular.
  Future<bool> handleAnswer(Map<String, dynamic> data) async {
    final pc = _pc;
    final sdp = data['sdp']?.toString() ?? '';
    if (pc == null || sdp.isEmpty || _answerHandled || !_isCaller) return false;
    _answerHandled = true;
    try {
      final e2ee = WebRTCE2EEService.instance;
      final callId = _callId;
      if (callId != null && e2ee.isE2EEActive(callId)) {
        if (data.containsKey('frameCryptor') && data['frameCryptor'] != true) {
          // Aranan taraf FrameCryptor desteklemiyor: tek taraflı şifrelemeyi kapat.
          await e2ee.cleanupCall(callId);
        } else if (e2ee.keyCheckMismatch(callId, data['e2eeKeyCheck'])) {
          debugPrint(
              'WebRTC: E2EE anahtar parmak izi uyuşmadı, FrameCryptor kapatılıyor');
          await e2ee.cleanupCall(callId);
        }
      }
      _e2eeConfirmed = callId != null &&
          data['frameCryptor'] == true &&
          e2ee.isE2EEActive(callId);
      await pc.setRemoteDescription(
          RTCSessionDescription(sdp, data['type']?.toString() ?? 'answer'));
      _remoteDescriptionSet = true;
      await _flushPendingIce();
      debugPrint('WebRTC: answer uygulandı');
      return true;
    } catch (e) {
      debugPrint('WebRTC: answer uygulanamadı: $e');
      _answerHandled = false;
      return false;
    }
  }

  Future<void> addRemoteIce(Map<String, dynamic> data) async {
    if (_closed) return;
    if (_pc == null || !_remoteDescriptionSet) {
      _pendingRemoteIce.add(data);
      return;
    }
    await _addIce(data);
  }

  Future<void> _flushPendingIce() async {
    final list = List<Map<String, dynamic>>.from(_pendingRemoteIce);
    _pendingRemoteIce.clear();
    for (final c in list) {
      await _addIce(c);
    }
  }

  Future<void> _addIce(Map<String, dynamic> data) async {
    try {
      final idx = data['sdpMLineIndex'];
      await _pc?.addCandidate(RTCIceCandidate(
        data['candidate']?.toString(),
        data['sdpMid']?.toString(),
        idx is num ? idx.toInt() : int.tryParse('$idx'),
      ));
    } catch (e) {
      debugPrint('WebRTC: ICE adayı eklenemedi: $e');
    }
  }

  // =====================================================================
  // MEDYA KONTROLLERİ
  // =====================================================================

  void _applyAudioPrefs() {
    var mic = AppDataService.instance.micGain;
    if (mic == 0.0) mic = 1.0; // Default to 1.0 if 0 (silence)
    for (final track
        in _micStream?.getAudioTracks() ?? const <MediaStreamTrack>[]) {
      Helper.setVolume(mic, track).catchError((e) {
        debugPrint('WebRTC: Failed to set mic volume to $mic: $e');
      });
    }
    var speaker = AppDataService.instance.speakerGain;
    if (speaker == 0.0) speaker = 1.0; // Default to 1.0 if 0 (silence)
    debugPrint(
        'WebRTC: applying audio prefs — micGain=$mic, speakerGain=$speaker, remoteTracks=${_remoteStream?.getAudioTracks().length}');
    for (final track
        in _remoteStream?.getAudioTracks() ?? const <MediaStreamTrack>[]) {
      Helper.setVolume(speaker, track).catchError((e) {
        debugPrint(
            'WebRTC: Failed to set speaker volume to $speaker for track ${track.id}: $e');
      });
    }
  }

  /// Re-apply audio preferences (volume/gain) to current audio tracks.
  /// Call this after remote stream updates to ensure volume is set correctly.
  void refreshAudioGain() {
    _applyAudioPrefs();
  }

  /// Ayarlardaki mikrofon testini gerçek cihazla yapar ve donanımı hemen bırakır.
  static Future<bool> probeMicrophone() async {
    try {
      final stream = await navigator.mediaDevices.getUserMedia({
        'audio': AppDataService.instance.microphoneConstraints,
        'video': false,
      });
      final ok = stream.getAudioTracks().isNotEmpty;
      for (final track in stream.getTracks()) {
        await track.stop();
      }
      await stream.dispose();
      return ok;
    } catch (e) {
      debugPrint('Mikrofon testi başarısız: $e');
      return false;
    }
  }

  void setMicEnabled(bool enabled) {
    _micEnabled = enabled;
    for (final t in _micStream?.getAudioTracks() ?? <MediaStreamTrack>[]) {
      t.enabled = enabled;
    }
    _sendMediaState();
    _emitLocal();
  }

  /// Kamerayı açar / kapatır. Kapatıldığında donanım tamamen serbest bırakılır.
  Future<bool> setCameraEnabled(bool enabled, {String? deviceId}) async {
    try {
      if (enabled) {
        if (!isCameraEnabled || deviceId != null) {
          final old = _cameraStream;
          _cameraStream = await _openCamera(deviceId: deviceId);
          await _disposeStream(old);
          if (deviceId != null && isMobile) {
            // Cihaz listesinden seçilen kameranın yönünü etiketten çıkar;
            // aksi halde arka kamera seçilince önizleme ayna kalıyordu.
            final devices = await enumerateDevices();
            for (final d in devices) {
              if (d.deviceId == deviceId) {
                _facingMode = facingFromLabel(d.label) ?? _facingMode;
                break;
              }
            }
          }
        }
        if (!_screenSharing) {
          final track = _cameraStream!.getVideoTracks().first;
          // ÖNCE şifreleyici, SONRA track: aksi halde ilk keyframe şifresiz gider,
          // karşı tarafın çözücüsü onu atar ve görüntü kalıcı siyah kalır.
          if (_videoSender != null &&
              _callId != null &&
              WebRTCE2EEService.instance.isE2EEActive(_callId!)) {
            await WebRTCE2EEService.instance
                .setupSenderCryptor(_videoSender!, _callId!, 'video');
          }
          await _videoSender?.replaceTrack(track);
        }
      } else {
        if (!_screenSharing) await _videoSender?.replaceTrack(null);
        await _disposeStream(_cameraStream);
        _cameraStream = null;
      }
      await _updateForegroundService();
      _sendMediaState();
      _emitLocal();
      return true;
    } catch (e) {
      debugPrint('WebRTC: kamera değiştirilemedi: $e');
      _emitLocal();
      return false;
    }
  }

  Future<void> switchCamera() async {
    final track = _cameraStream?.getVideoTracks().firstOrNull;
    if (track == null) return;
    try {
      final switched = await Helper.switchCamera(track);
      // Masaüstünde "çevirme" yalnızca sonraki web kamerasına geçer; hepsi
      // kullanıcıya baktığı için yön değişmiş sayılmaz.
      if (isMobile) {
        _facingMode = switched ? 'user' : 'environment';
      }
      _emitLocal();
    } catch (e) {
      debugPrint('WebRTC: kamera çevrilemedi: $e');
    }
  }

  Future<void> setSpeakerphoneOn(bool on) async {
    if (!isMobile) return;
    try {
      await Helper.setSpeakerphoneOn(on);
    } catch (e) {
      debugPrint('WebRTC: hoparlör ayarlanamadı: $e');
    }
  }

  Future<List<MediaDeviceInfo>> enumerateDevices() async {
    try {
      return await navigator.mediaDevices.enumerateDevices();
    } catch (_) {
      return [];
    }
  }

  Future<void> selectAudioInput(String deviceId) async {
    try {
      await Helper.selectAudioInput(deviceId);
    } catch (e) {
      debugPrint('WebRTC: mikrofon seçilemedi: $e');
    }
  }

  Future<void> selectAudioOutput(String deviceId) async {
    try {
      await Helper.selectAudioOutput(deviceId);
    } catch (e) {
      debugPrint('WebRTC: hoparlör seçilemedi: $e');
    }
  }

  // ---------------- Ekran paylaşımı ----------------

  /// Masaüstünde paylaşılabilir ekran / pencere kaynaklarını döndürür.
  Future<List<DesktopCapturerSource>> getScreenSources() async {
    if (!isDesktop) return [];
    try {
      return await desktopCapturer.getSources(
        types: [SourceType.Screen, SourceType.Window],
        thumbnailSize: ThumbnailSize(320, 180),
      );
    } catch (e) {
      debugPrint('WebRTC: ekran kaynakları alınamadı: $e');
      return [];
    }
  }

  /// Ekran paylaşımını başlatır. Kullanıcı iptal ederse `false` döner;
  /// gerçek bir hata olursa açıklayıcı bir istisna fırlatır.
  Future<bool> startScreenShare({DesktopCapturerSource? source}) async {
    if (_screenSharing) return true;
    if (!screenShareSupported) {
      throw UnsupportedError('Ekran paylaşımı bu cihazda desteklenmiyor.');
    }
    await _ensureVideoSender();
    if (_videoSender == null) {
      throw StateError(
          'Bağlantı henüz hazır değil, lütfen birkaç saniye sonra tekrar deneyin.');
    }

    final MediaStream stream;
    try {
      final opened = await ScreenShareCapture.open(source: source);
      if (opened == null) return false;
      stream = opened;
    } catch (e) {
      debugPrint('WebRTC: Ekran paylaşımı stream oluşturulamadı: $e');
      await _updateForegroundService();
      rethrow;
    }

    final track = stream.getVideoTracks().firstOrNull;
    if (track == null) {
      debugPrint('WebRTC: Ekran paylaşımı track bulunamadı');
      await _disposeStream(stream);
      await _updateForegroundService();
      return false;
    }

    debugPrint('WebRTC: Ekran paylaşımı track oluşturuldu: ${track.id}');
    _screenStream = stream;
    _screenSharing = true;
    track.onEnded = () {
      debugPrint('WebRTC: Ekran paylaşımı track sonlandı');
      if (_screenSharing) stopScreenShare();
    };

    try {
      if (_callId != null &&
          WebRTCE2EEService.instance.isE2EEActive(_callId!)) {
        await WebRTCE2EEService.instance
            .setupSenderCryptor(_videoSender!, _callId!, 'video');
      }
      await _videoSender!.replaceTrack(track);
      debugPrint('WebRTC: Video sender track değiştirildi (ekran paylaşımı)');
    } catch (e) {
      debugPrint('WebRTC: Video sender track değiştirilemedi: $e');
      _screenSharing = false;
      await _disposeStream(_screenStream);
      _screenStream = null;
      await _updateForegroundService();
      rethrow;
    }

    // Kamera da açıksa ön plan servisi kamera tipini kaybetmesin.
    await _updateForegroundService();
    _applyBitrateLimits();
    _sendMediaState();
    _emitLocal();
    return true;
  }

  Future<void> stopScreenShare() async {
    if (!_screenSharing && _screenStream == null) return;
    _screenSharing = false;
    try {
      final cam = _cameraStream?.getVideoTracks().firstOrNull;
      if (!_closed) await _videoSender?.replaceTrack(cam);
    } catch (e) {
      debugPrint('WebRTC: video track geri alınamadı: $e');
    }
    final s = _screenStream;
    _screenStream = null;
    await _disposeStream(s);
    if (!_closed) {
      await _updateForegroundService();
      _applyBitrateLimits();
      _sendMediaState();
      _emitLocal();
    }
  }

  // =====================================================================
  // MEDYA DURUMU
  // =====================================================================

  RemoteMediaState get localMediaState => RemoteMediaState(
        video: isCameraEnabled,
        screen: _screenSharing,
        muted: !_micEnabled,
        ts: DateTime.now().millisecondsSinceEpoch,
      );

  void _sendMediaState() {
    if (_closed || _callId == null) return;
    final state = localMediaState;
    final dc = _dc;
    if (dc != null && dc.state == RTCDataChannelState.RTCDataChannelOpen) {
      try {
        dc.send(RTCDataChannelMessage(
            jsonEncode({'type': 'state', ...state.toMap()})));
      } catch (_) {}
    }
    CallSignalingService.instance
        .sendMediaState(_callId!, state.toMap(), isCaller: _isCaller);
  }

  /// DataChannel veya sinyal kanalından gelen uzak durumu uygular (en yenisi kazanır).
  void applyRemoteState(dynamic raw) {
    final s = RemoteMediaState.fromMap(raw);
    if (s == null) return;
    if (_remoteStateKnown && s.ts != 0 && s.ts < _remoteState.ts) return;
    _remoteState = s;
    _remoteStateKnown = true;
    if (!_remoteStateCtrl.isClosed) _remoteStateCtrl.add(s);
  }

  // =====================================================================
  // YARDIMCILAR
  // =====================================================================

  Future<void> _applyBitrateLimits() async {
    final sender = _videoSender;
    if (sender == null || _closed) return;
    try {
      final params = sender.parameters;
      final encodings = params.encodings;
      if (encodings == null || encodings.isEmpty) return;
      for (final e in encodings) {
        e.maxBitrate = _screenSharing ? 2500 * 1000 : 1500 * 1000;
        e.active = true;
      }
      // Ekran paylaşımında yazılar okunabilsin diye çözünürlük korunur;
      // kamerada akıcılık için dengeli mod kullanılır.
      params.degradationPreference = _screenSharing
          ? RTCDegradationPreference.MAINTAIN_RESOLUTION
          : RTCDegradationPreference.BALANCED;
      await sender.setParameters(params);
    } catch (e) {
      debugPrint('WebRTC: bitrate ayarlanamadı: $e');
    }
  }

  /// Android ön plan servisinin tiplerini mevcut duruma göre günceller.
  Future<void> _updateForegroundService() async {
    if (kIsWeb || !Platform.isAndroid || _closed) return;
    var types = CallForegroundService.typeMicrophone;
    if (isCameraEnabled) types |= CallForegroundService.typeCamera;
    if (_screenSharing) types |= CallForegroundService.typeMediaProjection;
    await CallForegroundService.start(
      types: types,
      text: _screenSharing ? 'Ekranınız paylaşılıyor' : 'Arama devam ediyor',
    );
  }

  /// Arama bağlandığında Android'de arka planda mikrofonun kesilmemesi için çağrılır.
  Future<void> startCallForegroundService() => _updateForegroundService();

  Future<void> _disposeStream(MediaStream? s) async {
    if (s == null) return;
    for (final t in s.getTracks()) {
      try {
        await t.stop();
      } catch (_) {}
    }
    try {
      await s.dispose();
    } catch (_) {}
  }

  void _emitLocal() {
    if (!_localChangedCtrl.isClosed) _localChangedCtrl.add(null);
  }

  /// LiveKit SFU rölesine geçilirken P2P mikrofon/kamera donanımını serbest
  /// bırakır (Android'de iki motorun aynı anda mikrofon tutmasını önler).
  ///
  /// [closePeerConnection] `false` olduğunda `_pc` açık tutulur ve SFU bağlantısı
  /// başarısız olursa [reacquireLocalMedia] ile P2P akışa geri dönülebilir.
  Future<void> releaseLocalMediaForSfu(
      {bool closePeerConnection = true}) async {
    if (!closePeerConnection) {
      try {
        await _audioSender?.replaceTrack(null);
      } catch (_) {}
      try {
        await _videoSender?.replaceTrack(null);
      } catch (_) {}
    }
    await _disposeStream(_screenStream);
    await _disposeStream(_cameraStream);
    await _disposeStream(_micStream);
    _screenStream = null;
    _cameraStream = null;
    _micStream = null;
    _screenSharing = false;
    if (closePeerConnection) {
      await finalizeSfuHandoff();
    }
    _emitLocal();
  }

  /// LiveKit SFU geçişi onaylandıktan sonra kalan P2P PeerConnection ve
  /// DataChannel kaynaklarını temizler.
  Future<void> finalizeSfuHandoff() async {
    try {
      await _dc?.close();
    } catch (_) {}
    try {
      await _pc?.close();
    } catch (_) {}
    try {
      await _pc?.dispose();
    } catch (_) {}
    _dc = null;
    _pc = null;
    _audioSender = null;
    _videoSender = null;
    _peerConnected = false;
    _pendingRemoteIce.clear();
  }

  /// SFU geçişi başarısız olursa P2P mikrofon/kamera akışını yeniden açıp
  /// mevcut PeerConnection göndericilerine bağlar.
  Future<bool> reacquireLocalMedia({
    required bool video,
    bool micEnabled = true,
  }) async {
    if (_closed) return false;
    try {
      _micStream ??= await _getUserMediaWithFallback(
        primary: {
          'audio': AppDataService.instance.microphoneConstraints,
          'video': false,
        },
        fallback: {'audio': true, 'video': false},
      );
      _micEnabled = micEnabled;
      for (final track in _micStream!.getAudioTracks()) {
        track.enabled = micEnabled;
      }
      final audioTrack = _micStream?.getAudioTracks().firstOrNull;
      if (audioTrack != null) {
        try {
          await _audioSender?.replaceTrack(audioTrack);
        } catch (_) {}
      }
      if (video && _cameraStream == null) {
        try {
          _cameraStream = await _openCamera();
          final camTrack = _cameraStream?.getVideoTracks().firstOrNull;
          if (camTrack != null) {
            try {
              await _videoSender?.replaceTrack(camTrack);
            } catch (_) {}
          }
        } catch (e) {
          debugPrint('WebRTC: SFU geri dönüşünde kamera açılamadı: $e');
          _cameraStream = null;
        }
      }
      if (_closed) {
        await _disposeStream(_micStream);
        await _disposeStream(_cameraStream);
        _micStream = null;
        _cameraStream = null;
        return false;
      }
      _applyAudioPrefs();
      _sendMediaState();
      _emitLocal();
      return true;
    } catch (e) {
      debugPrint('WebRTC: SFU geri dönüşünde medya yeniden açılamadı: $e');
      _emitLocal();
      return false;
    }
  }

  /// Tüm kaynakları serbest bırakır. Birden fazla kez çağrılması güvenlidir.
  Future<void> dispose() async {
    AppDataService.instance.removeListener(_applyAudioPrefs);
    if (_closed) return;
    _closed = true;
    _screenSharing = false;

    // E2EE temizlik
    if (_callId != null) {
      await WebRTCE2EEService.instance.cleanupCall(_callId!);
    }

    await _disposeStream(_screenStream);
    await _disposeStream(_cameraStream);
    await _disposeStream(_micStream);
    _screenStream = null;
    _cameraStream = null;
    _micStream = null;

    try {
      await _dc?.close();
    } catch (_) {}
    try {
      await _pc?.close();
    } catch (_) {}
    try {
      await _pc?.dispose();
    } catch (_) {}
    try {
      await _remoteFallbackStream?.dispose();
    } catch (_) {}
    try {
      await _remoteVideoOwnStream?.dispose();
    } catch (_) {}
    _remoteVideoOwnStream = null;
    _remoteVideoStream = null;
    _remoteVideoTrack = null;
    _pc = null;
    _dc = null;
    _remoteStream = null;
    _pendingRemoteIce.clear();

    await CallForegroundService.stop();

    // Guard StreamController closes to prevent double-close exceptions
    if (!_remoteStreamCtrl.isClosed) await _remoteStreamCtrl.close();
    if (!_remoteStateCtrl.isClosed) await _remoteStateCtrl.close();
    if (!_connectionCtrl.isClosed) await _connectionCtrl.close();
    if (!_localChangedCtrl.isClosed) await _localChangedCtrl.close();
  }
}
