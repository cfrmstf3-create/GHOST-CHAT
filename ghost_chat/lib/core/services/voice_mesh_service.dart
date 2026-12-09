import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;
import 'dart:math' as math;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:crypto/crypto.dart' as crypto;
import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

import '../security/webrtc_e2ee_service.dart';
import 'app_data_service.dart';
import 'livekit_bridge_service.dart';
import 'voice_fx_service.dart';
import 'voice_room_policy.dart';
import 'firestore_rest.dart';
import 'firestore_service.dart';
import 'mssql_api_service.dart';
import 'webrtc_service.dart';

/// Sunucu ses odasındaki uzak katılımcının durumu ve medya işleyicisi.
class VoicePeerState {
  final String uid;
  String name;
  String? avatar;
  bool muted;
  bool speaking;
  bool camera;
  bool screen;
  double x;
  double y;
  int seat;
  String emote;
  DateTime? emoteAt;
  bool knock;
  String admitUid;
  double volume;
  final RTCVideoRenderer renderer = RTCVideoRenderer();
  RTCPeerConnection? pc;
  RTCRtpSender? audioSender;
  RTCRtpSender? videoSender;
  MediaStream? remoteStream;
  bool remoteDescSet = false;
  final List<RTCIceCandidate> pendingCandidates = [];
  final List<FrameCryptor> frameCryptors = [];
  final Set<String> attachedCryptorIds = {};
  String? e2eeCallId;

  /// Karşı tarafın o anki oturum kimliği (her katılışta yenilenir). Değişirse
  /// kişi odadan çıkıp yeniden girmiştir: eski PeerConnection atılıp yenisi kurulur.
  String session = '';

  /// Bağlantı yeniden deneme sayısı (bağlanınca sıfırlanır).
  int restarts = 0;

  /// Son konuşma anı. Seviye kısa süre düşünce çerçeve hemen sönmesin.
  DateTime? spokeAt;

  /// Geçerli offer/answer pazarlığının kimliği. Eski bir offer'a ait cevap
  /// veya ICE adayı yeni bağlantıya uygulanmaz.
  String offerId = '';

  /// Offer gönderildikten / bağlantı kurulmaya başladıktan sonra bağlanmazsa
  /// yeniden deneme zamanlayıcısı.
  Timer? connectWatchdog;
  bool connected = false;

  VoicePeerState({
    required this.uid,
    required this.name,
    this.avatar,
    this.muted = false,
    this.speaking = false,
    this.camera = false,
    this.screen = false,
    this.x = 0.5,
    this.y = 0.62,
    this.seat = -1,
    this.emote = '',
    this.emoteAt,
    this.knock = false,
    this.admitUid = '',
    this.volume = 1.0,
  });
}

/// Sunucu Ses Odaları için Çoklu Kullanıcı WebRTC Mesh Motoru (Blaze gerektirmez).
///
/// Firestore `voice_rooms/{channelId}/participants` ve `voice_rooms/{channelId}/signals`
/// üzerinden 6 katılımcıya kadar gerçek zamanlı P2P ses, kamera ve ekran paylaşımı kurar.
class VoiceMeshService extends ChangeNotifier {
  VoiceMeshService._() {
    AppDataService.instance.addListener(_onAudioPrefs);
    LiveKitBridgeService.instance.addListener(_syncSfuTracks);
  }
  static final VoiceMeshService instance = VoiceMeshService._();

  static const int maxMeshPeers = VoiceRoomPolicy.maxRemotePeers;

  bool _usingSfu = false;
  bool get isUsingSfu => _usingSfu && LiveKitBridgeService.instance.isConnected;

  /// Katılımcının şu an gerçekten konuşup konuşmadığını döner (yalnızca aktif konuşmada yeşil ışık).
  bool isSpeaking(String uid) {
    if (uid.isEmpty) return false;
    final isMe = uid == _myUid;
    if (isMe && _muted) return false;

    if (LiveKitBridgeService.instance.isConnected) {
      final room = LiveKitBridgeService.instance.room;
      if (room != null) {
        if (isMe) {
          final local = room.localParticipant;
          if (local != null &&
              (local.isSpeaking || local.audioLevel >= 0.02)) {
            return true;
          }
        } else {
          for (final remote in room.remoteParticipants.values) {
            if (remote.identity == uid &&
                (remote.isSpeaking || remote.audioLevel >= 0.02)) {
              return true;
            }
          }
        }
      }
    }

    if (isMe) {
      if (_pushToTalk) return _pttActive;
      return _localSpeaking;
    }
    final peer = _peers[uid];
    if (peer == null || peer.muted) return false;
    return peer.speaking;
  }

  void _syncSfuTracks() {
    if (!_usingSfu || !LiveKitBridgeService.instance.isConnected) return;
    var changed = false;
    for (final peer in _peers.values) {
      final stream =
          LiveKitBridgeService.instance.remoteVideoStreamOf(peer.uid);
      if (peer.renderer.srcObject != stream) {
        peer.renderer.srcObject = stream;
        changed = true;
      }
    }
    // Yerel kamera/ekran yayını değiştiyse önizleme de güncellensin.
    final localId = LiveKitBridgeService.instance.localVideoStream?.id;
    if (localId != _lastSfuLocalStreamId) {
      _lastSfuLocalStreamId = localId;
      changed = true;
    }
    final speakerKey = _readSfuSpeakerKey();
    if (speakerKey != _sfuSpeakerKey) {
      _sfuSpeakerKey = speakerKey;
      changed = true;
    }
    if (changed) notifyListeners();
  }

  String _readSfuSpeakerKey() {
    final room = LiveKitBridgeService.instance.room;
    if (room == null) return '';
    final ids = <String>[
      if (room.localParticipant?.isSpeaking == true)
        room.localParticipant!.identity,
    ];
    for (final participant in room.remoteParticipants.values) {
      if (participant.isSpeaking) ids.add(participant.identity);
    }
    ids.sort();
    return ids.join('|');
  }

  String? _lastSfuLocalStreamId;

  String? _channelId;
  String? _joiningId;
  int _session = 0;
  String? _myUid;
  String _myName = '';
  String? _myAvatar;
  bool _muted = false;
  bool _deafened = false;
  bool _pushToTalk = false;
  bool _pttActive = false;
  bool _proximityAudio = false;
  String _watchUrl = '';
  String _watchTitle = '';
  DateTime? _watchUpdatedAt;
  String? _whisperTargetUid;
  String _whisperTargetName = '';
  bool get pushToTalk => _pushToTalk;
  bool get isPttTalking => _pttActive;
  bool get isMuted => _muted;
  bool get proximityAudio => _proximityAudio;
  String get watchUrl => _watchUrl;
  String get watchTitle => _watchTitle;
  String? get whisperTargetUid => _whisperTargetUid;
  String get whisperTargetName => _whisperTargetName;
  bool get isWhispering =>
      _whisperTargetUid != null && _whisperTargetUid!.isNotEmpty;

  /// Fısıltı (Whisper): Sesin yalnızca seçili kişiye gitmesini sağlar;
  /// null verildiğinde tüm odaya normal konuşmaya döner.
  ///
  /// Mikrofon track'i tüm eşlerle paylaşıldığı için `track.enabled` ile eş
  /// bazında açma/kapama yapılamaz (son eş herkes için kazanıyordu). Bunun
  /// yerine hedef dışındaki eşlerin ses göndericisinden track çıkarılır.
  void setWhisperTarget(String? uid, {String name = ''}) {
    final clean = uid?.trim();
    if (clean == null || clean.isEmpty) {
      _whisperTargetUid = null;
      _whisperTargetName = '';
    } else {
      _whisperTargetUid = clean;
      _whisperTargetName = name.trim().isEmpty ? clean : name.trim();
    }
    unawaited(_applyAudioSenders());
    notifyListeners();
  }

  bool _audioAllowedFor(String uid) =>
      _whisperTargetUid == null || uid == _whisperTargetUid;

  MediaStreamTrack? get _localAudioTrack {
    final tracks = _localAudioStream?.getAudioTracks() ?? const [];
    return tracks.isNotEmpty ? tracks.first : null;
  }

  /// Her eşin ses göndericisini güncel mikrofon track'ine (veya fısıltı
  /// hedefi değilse `null`'a) bağlar. Mikrofon akışı değiştiğinde de çağrılır;
  /// aksi halde eşler durdurulmuş eski track'i göndermeye devam eder ve
  /// kimse sesi duymaz.
  Future<void> _applyAudioSenders() async {
    final track = _localAudioTrack;
    for (final peer in _peers.values.toList()) {
      final sender = peer.audioSender;
      if (sender == null) continue;
      try {
        await sender.replaceTrack(_audioAllowedFor(peer.uid) ? track : null);
      } catch (e) {
        debugPrint('VoiceMesh: ses göndericisi güncellenemedi (${peer.uid}): $e');
      }
    }
  }

  void setProximityAudio(bool enabled) {
    _proximityAudio = enabled;
    _applySpatial();
    notifyListeners();
  }

  /// Oda içinde ortak izleme (Watch-Together) bağlantısını ayarlar.
  void setWatchTogether({required String url, String title = ''}) {
    final clean = url.trim();
    if (clean.isEmpty) return;
    _watchUrl = clean;
    _watchTitle = title.trim().isEmpty ? clean : title.trim();
    _watchUpdatedAt = DateTime.now();
    notifyListeners();
    unawaited(_publishWatchTogether());
  }

  void clearWatchTogether() {
    _watchUrl = '';
    _watchTitle = '';
    _watchUpdatedAt = DateTime.now();
    notifyListeners();
    unawaited(_publishWatchTogether());
  }

  Future<void> _publishWatchTogether() async {
    final ch = _channelId;
    final uid = _myUid;
    if (ch == null || uid == null) return;
    final payload = <String, dynamic>{
      'type': 'watch_together',
      'uid': 'watch_together',
      'watchUrl': _watchUrl,
      'watchTitle': _watchTitle,
      'byUid': uid,
      'updatedAt':
          (_watchUpdatedAt ?? DateTime.now()).toUtc().toIso8601String(),
    };
    const colSuffix = 'social';
    if (_useRest) {
      try {
        await FirestoreRest.setDoc(
          'voice_rooms/$ch/$colSuffix',
          'watch_together',
          payload,
          merge: true,
        );
      } catch (_) {}
      return;
    }
    try {
      await FirebaseFirestore.instance
          .collection('voice_rooms/$ch/$colSuffix')
          .doc('watch_together')
          .set(payload, SetOptions(merge: true));
    } catch (_) {
      try {
        await FirestoreRest.setDoc(
          'voice_rooms/$ch/$colSuffix',
          'watch_together',
          payload,
          merge: true,
        );
      } catch (_) {}
    }
  }

  /// İki nokta arasındaki mesafeye göre mekânsal ses katsayısı (0.08–1.0).
  static double computeProximityGain(
    double x1,
    double y1,
    double x2,
    double y2,
  ) {
    final dx = x2 - x1;
    final dy = y2 - y1;
    final dist = math.sqrt(dx * dx + dy * dy);
    return (1.15 - dist * 1.35).clamp(0.08, 1.0);
  }

  double getPeerVolume(String uid) => _peers[uid]?.volume ?? 1.0;

  /// Belirli bir katılımcının yerel ses seviyesini %0–%200 arasında ayarlar.
  Future<void> setPeerVolume(String uid, double volume) async {
    final clamped = volume.clamp(0.0, 2.0);
    final peer = _peers[uid];
    if (peer == null) return;
    peer.volume = clamped;
    _applySpatial();
    notifyListeners();
  }

  /// Bas-Konuş (Push-to-Talk) modunu açıp kapatır.
  Future<void> setPushToTalk(bool enabled) async {
    _pushToTalk = enabled;
    _pttActive = false;
    if (enabled) {
      await updateLocalMedia(muted: true);
    } else {
      notifyListeners();
    }
  }

  /// Bas-Konuş tuşuna basılı tutulduğunda mikrofonu geçici olarak açar.
  Future<void> setPttTalking(bool active) async {
    if (!_pushToTalk) return;
    _pttActive = active;
    await updateLocalMedia(muted: !active);
  }

  bool _cameraOn = false;
  bool _screenOn = false;
  bool _videoAllowed = true;
  double _x = 0.5;
  double _y = 0.78;
  int _seat = -1;
  DateTime? _lastPlaceSent;

  double get placeX => _x;
  double get placeY => _y;
  int get placeSeat => _seat;
  double? walkX;
  double? walkZ;
  String _emote = '';
  DateTime? _emoteAt;
  bool _knock = false;
  bool _admitted = false;
  String _admitUid = '';

  bool get knocking => _knock;
  String get myEmote => _emote;
  DateTime? get myEmoteAt => _emoteAt;

  void walkToward(VoicePeerState peer) {
    walkX = peer.x * 12 - 6;
    walkZ = peer.y * 12 - 6;
    notifyListeners();
  }

  void clearWalk() {
    if (walkX == null && walkZ == null) return;
    walkX = null;
    walkZ = null;
    notifyListeners();
  }

  bool takeAdmitted() {
    if (!_admitted) return false;
    _admitted = false;
    _knock = false;
    return true;
  }

  Future<void> setRoomCue({
    String? emote,
    bool? knock,
    String? admitUid,
  }) async {
    if (emote != null) {
      _emote = emote;
      _emoteAt = DateTime.now();
    }
    if (knock != null) _knock = knock;
    if (admitUid != null) _admitUid = admitUid;
    notifyListeners();
    final ch = _channelId;
    final uid = _myUid;
    if (ch == null || uid == null) return;
    try {
      await FirestoreRest.setDoc(
          'voice_rooms/$ch/social',
          uid,
          {
            'uid': uid,
            'emote': _emote,
            'emoteAt': _emoteAt?.toIso8601String() ?? '',
            'knock': _knock,
            'admitUid': _admitUid,
            'updatedAt': DateTime.now().toIso8601String(),
          },
          merge: true);
    } catch (_) {}
  }

  MediaStream? _localAudioStream;
  MediaStream? _localVideoStream;
  bool _ownsLocalAudioStream = false;

  Uint8List? _roomKeyBytes;
  KeyProvider? _roomKeyProvider;
  bool _enablePeerE2EE = false;

  @visibleForTesting
  FrameCryptorFactory? cryptorFactoryForTest;

  bool get isRoomE2EEActive =>
      (_roomKeyBytes != null || _enablePeerE2EE) &&
      WebRTCE2EEService.isSupported;

  /// Oda ses/video şifrelemesi için simetrik anahtar materyali veya eş bazlı
  /// FrameCryptor E2EE ayarlar. Anahtar materyali verilmezse E2EE kapalı kalır.
  void setRoomKeyMaterial({
    Uint8List? roomKeyBytes,
    String? roomKey,
    bool enablePeerE2ee = false,
  }) {
    _roomKeyBytes = _normalizeRoomKey(roomKeyBytes, roomKey);
    _enablePeerE2EE = enablePeerE2ee;
    notifyListeners();
  }

  static Uint8List? _normalizeRoomKey(Uint8List? keyBytes, String? roomKey) {
    if (keyBytes != null && keyBytes.isNotEmpty) {
      if (keyBytes.length == 32) {
        return Uint8List.fromList(keyBytes);
      }
      return Uint8List.fromList(crypto.sha256.convert(keyBytes).bytes);
    }
    if (roomKey != null && roomKey.trim().isNotEmpty) {
      return Uint8List.fromList(
        crypto.sha256.convert(utf8.encode(roomKey.trim())).bytes,
      );
    }
    return null;
  }

  final Map<String, VoicePeerState> _peers = {};
  final Set<String> _processedSignals = {};

  StreamSubscription<QuerySnapshot>? _participantsSub;
  StreamSubscription<QuerySnapshot>? _socialSub;
  StreamSubscription<QuerySnapshot>? _signalsSub;
  Timer? _restPollTimer;
  Timer? _heartbeatTimer;
  Timer? _levelTimer;
  RTCPeerConnection? _meterPc;
  RTCPeerConnection? _meterAnswer;
  String? _meterTrackId;
  bool _meterFailed = false;
  bool _localSpeaking = false;
  DateTime? _spokeAt;
  String _sfuSpeakerKey = '';
  bool _userLeavePending = false;

  String? get activeChannelId => _channelId;
  String? get selfUid => _myUid;

  /// Mini karttaki Ayrıl düğmesi bunu bir kez tüketir; sunucu ekranı
  /// ses kanalından çıkar ve oda yeniden katılmaz.
  bool takeUserLeave() {
    final pending = _userLeavePending;
    _userLeavePending = false;
    return pending;
  }
  String? get joiningId => _joiningId;
  bool get videoAllowed => _videoAllowed;
  List<VoicePeerState> get peers => _peers.values.toList();
  bool get isCameraOn => _cameraOn;
  bool get isScreenOn => _screenOn;

  /// Yerel önizlemede gösterilecek akış: SFU'da LiveKit'in yayınladığı
  /// kamera/ekran, Mesh'te uygulamanın verdiği video akışı.
  MediaStream? get localPreviewStream => isUsingSfu
      ? LiveKitBridgeService.instance.localVideoStream
      : _localVideoStream;

  /// Bu katılıştaki oturum kimliği; sinyaller ve varlık kaydı bununla
  /// eşlenir, önceki oturumlardan kalan sinyaller yok sayılır.
  String _mySession = '';
  DateTime? _joinedAt;
  bool _downgrading = false;
  static final math.Random _rng = math.Random.secure();

  @visibleForTesting
  String get mySessionForTest => _mySession;

  static String _newSession() =>
      '${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}'
      '${_rng.nextInt(1 << 31).toRadixString(36)}';

  bool get _useRest =>
      MssqlApiService.handlesCollection('voice_rooms') ||
      !FirestoreService.isAvailable ||
      (!kIsWeb && (Platform.isWindows || Platform.isLinux));

  /// Belirtilen ses odasına katılır ve odadaki diğer katılımcılarla WebRTC bağlantısı kurar.
  Future<void> joinRoom({
    required String channelId,
    required String uid,
    required String name,
    String? avatar,
    MediaStream? audioStream,
    MediaStream? videoStream,
    bool muted = false,
    bool cameraOn = false,
    bool screenOn = false,
    Uint8List? roomKeyBytes,
    String? roomKey,
    bool enableE2ee = false,
  }) async {
    if (uid.isEmpty || channelId.isEmpty) return;
    if (_channelId == channelId && _myUid == uid) return;
    if (_joiningId == channelId) return;
    final session = ++_session;
    _joiningId = channelId;
    var openedMic = false;
    var sfuConnected = false;
    var roomCommitted = false;
    final resolvedRoomKeyBytes =
        _normalizeRoomKey(roomKeyBytes, roomKey) ?? _roomKeyBytes;
    final resolvedPeerE2ee = enableE2ee || _enablePeerE2EE;
    try {
      final others = await _countActiveOthers(channelId, uid);
      if (session != _session) return;

      final sfuEnabled = VoiceFxService.instance.isSfuEnabled;
      // Avoid creating an SFU session for a room that is already at its hard limit.
      if (sfuEnabled && !VoiceRoomPolicy.canJoin(others, sfuActive: true)) {
        throw const VoiceRoomFullException(
          VoiceRoomPolicy.sfuMaxParticipants,
        );
      }
      if (sfuEnabled) {
        sfuConnected = await LiveKitBridgeService.instance.connectToRoom(
          roomName: channelId,
          displayName: name,
          enableMic: !muted,
          enableCamera: cameraOn,
          enableScreenShare: screenOn,
          e2eeKeyBytes: resolvedRoomKeyBytes,
        );
        if (session != _session) {
          if (sfuConnected) {
            await LiveKitBridgeService.instance.disconnect();
          }
          return;
        }
      }

      if (!VoiceRoomPolicy.canJoin(others, sfuActive: sfuConnected)) {
        throw VoiceRoomFullException(
          sfuConnected
              ? VoiceRoomPolicy.sfuMaxParticipants
              : VoiceRoomPolicy.maxParticipants,
        );
      }
      _videoAllowed =
          VoiceRoomPolicy.allowVideo(others + 1, sfuActive: sfuConnected);
      if (!_videoAllowed) {
        videoStream = null;
        cameraOn = false;
        screenOn = false;
      }

      await _dropRoom(disconnectSfu: false);
      if (session != _session) return;

      _roomKeyBytes = resolvedRoomKeyBytes;
      _enablePeerE2EE = resolvedPeerE2ee;
      if (_roomKeyBytes != null) {
        await _ensureRoomKeyProvider(channelId);
      }

      _usingSfu = sfuConnected;
      _channelId = channelId;
      _myUid = uid;
      _mySession = _newSession();
      _joinedAt = DateTime.now();
      roomCommitted = true;
      _myName = name;
      _myAvatar = avatar;
      _muted = muted;
      _cameraOn = cameraOn;
      _screenOn = screenOn;
      _localAudioStream = audioStream;
      _localVideoStream = videoStream;

      if (!_usingSfu && _localAudioStream == null) {
        openedMic = await _openOwnedMic(session);
        if (session != _session) return;
      }
      if (session != _session) {
        if (openedMic) {
          await _releaseMic(_localAudioStream);
          _ownsLocalAudioStream = false;
        }
        return;
      }

      // Telefonda ses odası ahizeden değil hoparlörden çalınır; aksi halde
      // Android sesli iletişimde ahizeye yönlendirip "ses gelmiyor" sanılıyordu.
      if (WebRTCService.isMobile) {
        unawaited(Helper.setSpeakerphoneOn(true).catchError((_) {}));
      }

      await _publishPresence();
      if (session != _session) return;
      _startSignalingListeners(channelId, uid);
      if (session != _session) return;

      _heartbeatTimer = Timer.periodic(const Duration(seconds: 20), (_) {
        if (session != _session) return;
        _publishPresence();
      });
      _startLevelMeter();
    } catch (e) {
      debugPrint('VoiceMesh: odaya katılım tamamlanamadı: $e');
      if (session == _session) {
        if (roomCommitted) {
          await _dropRoom();
        } else {
          if (sfuConnected) {
            await LiveKitBridgeService.instance.disconnect();
          }
          if (openedMic && _ownsLocalAudioStream) {
            await _releaseMic(_localAudioStream);
            _ownsLocalAudioStream = false;
          }
        }
      }
      rethrow;
    } finally {
      if (_joiningId == channelId && session == _session) {
        _joiningId = null;
      }
    }
  }

  /// Mesh modu için servise ait mikrofonu açar ve tüm eşlerin ses
  /// göndericisine bağlar. Başarılıysa `true`.
  Future<bool> _openOwnedMic(int session) async {
    try {
      final mic = await navigator.mediaDevices.getUserMedia({
        'audio': AppDataService.instance.microphoneConstraints,
        'video': false,
      });
      if (session != _session) {
        await _releaseMic(mic);
        return false;
      }
      _localAudioStream = mic;
      _ownsLocalAudioStream = true;
      for (final t in mic.getAudioTracks()) {
        t.enabled = !_muted;
      }
      _onAudioPrefs();
      await _applyAudioSenders();
      return true;
    } catch (e) {
      debugPrint('VoiceMesh: yerel mikrofon açılamadı: $e');
      return false;
    }
  }

  Future<void> _releaseMic(MediaStream? mic) async {
    if (mic == null) return;
    if (identical(mic, _localAudioStream)) _localAudioStream = null;
    try {
      for (final track in mic.getAudioTracks()) {
        try {
          await track.stop();
        } catch (_) {}
      }
      await mic.dispose();
    } catch (_) {}
  }

  Future<int> _countActiveOthers(String channelId, String uid) async {
    List<Map<String, dynamic>> docs = const [];
    if (!_useRest) {
      try {
        final snap = await FirebaseFirestore.instance
            .collection('voice_rooms/$channelId/participants')
            .get();
        docs = snap.docs.map((d) => d.data()).toList();
      } catch (_) {}
    }
    if (docs.isEmpty) {
      docs = await FirestoreRest.query('voice_rooms/$channelId/participants');
    }
    final now = DateTime.now();
    var count = 0;
    for (final d in docs) {
      final other = '${d['uid'] ?? d['_docId'] ?? ''}';
      if (other.isEmpty || other == uid) continue;
      if (!_presenceFresh(d['updatedAt'], now)) continue;
      count++;
    }
    return count;
  }

  Future<void> updateLocalMedia({
    MediaStream? audioStream,
    MediaStream? videoStream,
    bool? muted,
    bool? deafened,
    bool? cameraOn,
    bool? screenOn,
  }) async {
    if (cameraOn == true && !_videoAllowed) cameraOn = false;
    if (screenOn == true && !_videoAllowed) screenOn = false;
    // Yalnızca gerçekten ses track'i olan bir akış mikrofon olarak kabul edilir
    // (kamera akışı yanlışlıkla verilirse mikrofon kapanıp ses kesiliyordu).
    if (audioStream != null &&
        !identical(audioStream, _localAudioStream) &&
        audioStream.getAudioTracks().isNotEmpty) {
      if (_ownsLocalAudioStream && _localAudioStream != null) {
        await _releaseMic(_localAudioStream);
      }
      _ownsLocalAudioStream = false;
      _localAudioStream = audioStream;
      for (final t in audioStream.getAudioTracks()) {
        t.enabled = !_muted;
      }
      // Eşler artık durdurulmuş eski track'i değil yenisini göndermeli.
      await _applyAudioSenders();
    }
    if (muted != null) {
      _muted = muted;
      if (_usingSfu) {
        await LiveKitBridgeService.instance.setMicrophoneEnabled(!_muted);
      } else if (!_muted && _localAudioStream == null && _channelId != null) {
        // Odaya mikrofonsuz girildiyse (izin sonradan verildi vb.) şimdi aç.
        await _openOwnedMic(_session);
      }
      for (final t in (_localAudioStream?.getAudioTracks() ?? const [])) {
        t.enabled = !_muted;
      }
    }
    if (deafened != null) {
      _deafened = deafened;
      if (_usingSfu) {
        await LiveKitBridgeService.instance.setDeafened(_deafened);
      }
      for (final peer in _peers.values) {
        for (final t in (peer.remoteStream?.getAudioTracks() ?? const [])) {
          t.enabled = !_deafened;
        }
      }
    }
    if (cameraOn != null) {
      _cameraOn = cameraOn;
      if (_usingSfu) {
        final ok =
            await LiveKitBridgeService.instance.setCameraEnabled(_cameraOn);
        if (!ok && _cameraOn) _cameraOn = false;
      }
    }
    if (screenOn != null) {
      _screenOn = screenOn;
      if (_usingSfu) {
        final ok =
            await LiveKitBridgeService.instance.setScreenShareEnabled(_screenOn);
        if (!ok && _screenOn) _screenOn = false;
      }
    }

    if (videoStream != _localVideoStream &&
        (cameraOn != null || screenOn != null || videoStream != null)) {
      _localVideoStream = videoStream;
      final newVideoTrack =
          (videoStream != null && videoStream.getVideoTracks().isNotEmpty)
              ? videoStream.getVideoTracks().first
              : null;
      for (final peer in _peers.values) {
        try {
          await peer.videoSender?.replaceTrack(newVideoTrack);
          if (newVideoTrack != null && peer.videoSender != null) {
            await _setupPeerSenderCryptor(peer, peer.videoSender!, 'video');
          }
        } catch (e) {
          debugPrint('VoiceMesh replaceTrack error: $e');
        }
      }
    }

    _onAudioPrefs();
    await _publishPresence();
    notifyListeners();
  }

  /// Sahne üzerindeki yer. Ses, uzaklığa göre kısılır.
  void updatePlace({required double x, required double y, required int seat}) {
    _x = x.clamp(0.08, 0.92);
    _y = y.clamp(0.16, 0.94);
    _seat = seat;
    _applySpatial();
    notifyListeners();
    final now = DateTime.now();
    if (_lastPlaceSent == null ||
        now.difference(_lastPlaceSent!) > const Duration(milliseconds: 220)) {
      _lastPlaceSent = now;
      _publishPresence();
    }
  }

  void _onAudioPrefs() {
    _applySpatial();
    final gain = AppDataService.instance.micGain;
    for (final track in _localAudioStream?.getAudioTracks() ?? const []) {
      Helper.setVolume(gain, track).catchError((_) {});
    }
  }

  void _applySpatial() {
    for (final peer in _peers.values) {
      final tracks = peer.remoteStream?.getAudioTracks() ?? const [];
      final base = _deafened ? 0.0 : _volumeFor(peer.x, peer.y);
      final volume = (base * peer.volume).clamp(0.0, 2.0);
      for (final track in tracks) {
        track.enabled = volume > 0.02;
        if (volume > 0.02) {
          Helper.setVolume(volume, track).catchError((_) {});
        }
      }
    }
  }

  double _volumeFor(double x, double y) {
    final level = _proximityAudio ? computeProximityGain(_x, _y, x, y) : 1.0;
    return (level * AppDataService.instance.speakerGain).toDouble();
  }

  static double _coord(dynamic raw, double fallback) {
    if (raw is num) return raw.toDouble().clamp(0.0, 1.0);
    return double.tryParse('$raw')?.clamp(0.0, 1.0) ?? fallback;
  }

  static bool _presenceFresh(dynamic raw, DateTime now) {
    final seen = _timeOf(raw);
    if (seen == null) return false;
    return now.difference(seen).inSeconds <= 45;
  }

  static DateTime? _timeOf(dynamic raw) {
    if (raw is Timestamp) return raw.toDate();
    if (raw is DateTime) return raw;
    if (raw is String) return DateTime.tryParse(raw);
    if (raw is int) return DateTime.fromMillisecondsSinceEpoch(raw);
    if (raw is Map && raw['_seconds'] is num) {
      return DateTime.fromMillisecondsSinceEpoch(
          (raw['_seconds'] as num).toInt() * 1000);
    }
    return null;
  }

  Future<void> _publishPresence() async {
    final session = _session;
    final ch = _channelId;
    final uid = _myUid;
    if (ch == null || uid == null) return;

    final data = <String, dynamic>{
      'uid': uid,
      'name': _myName,
      'avatar': _myAvatar,
      'muted': _muted,
      'camera': _cameraOn,
      'screen': _screenOn,
      'x': _x,
      'y': _y,
      'seat': _seat,
      // Oturum + taşıma katmanı: yeniden katılımı ve SFU/Mesh karışık odayı
      // diğer istemcilerin fark etmesi için.
      'session': _mySession,
      'transport': _usingSfu ? 'sfu' : 'mesh',
      'updatedAt': DateTime.now().toIso8601String(),
    };

    if (session != _session || _channelId != ch) return;
    if (_useRest) {
      await FirestoreRest.setDoc('voice_rooms/$ch/participants', uid, data,
          merge: true);
    } else {
      try {
        await FirebaseFirestore.instance
            .collection('voice_rooms/$ch/participants')
            .doc(uid)
            .set(data, SetOptions(merge: true));
      } catch (_) {
        await FirestoreRest.setDoc('voice_rooms/$ch/participants', uid, data,
            merge: true);
      }
    }
    if (session != _session) {
      final col = 'voice_rooms/$ch/participants';
      if (_useRest) {
        unawaited(FirestoreRest.deleteDoc(col, uid));
      } else {
        unawaited(FirebaseFirestore.instance
            .collection(col)
            .doc(uid)
            .delete()
            .catchError((_) {}));
      }
    }
  }

  void _startSignalingListeners(String channelId, String myUid) {
    if (!_useRest) {
      try {
        final db = FirebaseFirestore.instance;
        _participantsSub = db
            .collection('voice_rooms/$channelId/participants')
            .snapshots()
            .listen((snap) {
          final docs = snap.docs.map((d) => d.data()).toList();
          _reconcileParticipants(docs);
        });

        _signalsSub = db
            .collection('voice_rooms/$channelId/signals')
            .where('toUid', isEqualTo: myUid)
            .snapshots()
            .listen((snap) {
          for (final doc in snap.docs) {
            final map = Map<String, dynamic>.from(doc.data());
            map['id'] = doc.id;
            _handleSignal(map);
          }
        });
        _socialSub = db
            .collection('voice_rooms/$channelId/social')
            .snapshots()
            .listen((snap) {
          _applySocial(snap.docs.map((d) => d.data()).toList());
        }, onError: (_) {});
        return;
      } catch (e) {
        debugPrint('VoiceMesh SDK listener fallback to REST: $e');
      }
    }

    _restPollTimer =
        Timer.periodic(const Duration(milliseconds: 1600), (_) async {
      if (_channelId != channelId) return;
      try {
        final pDocs =
            await FirestoreRest.query('voice_rooms/$channelId/participants');
        await _reconcileParticipants(pDocs);
        final socialDocs =
            await FirestoreRest.query('voice_rooms/$channelId/social');
        _applySocial(socialDocs);

        final sDocs = await FirestoreRest.query(
          'voice_rooms/$channelId/signals',
          where: [
            ['toUid', '==', myUid]
          ],
        );
        for (final sig in sDocs) {
          await _handleSignal(sig);
        }
      } catch (_) {}
    });
  }

  Future<void> _reconcileParticipants(List<Map<String, dynamic>> docs) async {
    final myUid = _myUid;
    final ch = _channelId;
    if (myUid == null || ch == null) return;

    final now = DateTime.now();
    final activeRemoteUids = <String>{};
    var meshPeerPresent = false;

    for (final d in docs) {
      final uid = '${d['uid'] ?? d['_id'] ?? ''}';
      if (uid.isEmpty || uid == myUid) continue;

      if (!_presenceFresh(d['updatedAt'], now)) continue;

      activeRemoteUids.add(uid);
      final remoteSession = '${d['session'] ?? ''}';
      if ('${d['transport'] ?? ''}' == 'mesh') meshPeerPresent = true;

      var peer = _peers[uid];
      if (peer != null &&
          remoteSession.isNotEmpty &&
          peer.session.isNotEmpty &&
          peer.session != remoteSession) {
        // Kişi odadan çıkıp yeniden girdi: eski bağlantı artık ölü.
        await _disposePeer(uid);
        if (_channelId != ch || _myUid != myUid) return;
        peer = null;
      }
      if (peer != null && peer.session.isEmpty && remoteSession.isNotEmpty) {
        peer.session = remoteSession;
      }
      if (peer == null) {
        if (_peers.length >= maxMeshPeers) continue;
        final created = VoicePeerState(
          uid: uid,
          name: '${d['name'] ?? 'Katılımcı'}',
          avatar: d['avatar'] as String?,
          muted: d['muted'] == true,
          camera: d['camera'] == true,
          screen: d['screen'] == true,
          x: _coord(d['x'], 0.5),
          y: _coord(d['y'], 0.62),
          seat: d['seat'] is int ? d['seat'] as int : -1,
        )..session = remoteSession;
        await created.renderer.initialize();
        if (_channelId != ch || _myUid != myUid) {
          try {
            await created.renderer.dispose();
          } catch (_) {}
          return;
        }
        if (_peers.containsKey(uid) || _peers.length >= maxMeshPeers) {
          try {
            await created.renderer.dispose();
          } catch (_) {}
          peer = _peers[uid];
          if (peer == null) continue;
        } else {
          _peers[uid] = created;
          peer = created;
          notifyListeners();

          // Glare önleme: alfabetik olarak küçük UID bağlantıyı başlatır (Offer)
          if (myUid.compareTo(uid) < 0) {
            await _initiateOffer(peer);
          }
          continue;
        }
      }
      peer
        ..name = '${d['name'] ?? peer.name}'
        ..avatar = d['avatar'] as String? ?? peer.avatar
        ..muted = d['muted'] == true
        ..camera = d['camera'] == true
        ..screen = d['screen'] == true
        ..x = _coord(d['x'], peer.x)
        ..y = _coord(d['y'], peer.y)
        ..seat = d['seat'] is int ? d['seat'] as int : peer.seat;
      notifyListeners();
      _applySpatial();
    }

    // Odadan ayrılan katılımcıları temizle
    final removed =
        _peers.keys.where((uid) => !activeRemoteUids.contains(uid)).toList();
    for (final uid in removed) {
      await _disposePeer(uid);
    }
    if (removed.isNotEmpty) notifyListeners();

    // Karışık oda: biz SFU'dayken SFU'ya bağlanamamış (Mesh'te kalmış) biri
    // varsa birbirimizi hiç duymayız. Herkesin ortak paydası olan Mesh'e geç.
    if (_usingSfu && meshPeerPresent) {
      unawaited(_downgradeToMesh());
    }
  }

  /// SFU'dan P2P Mesh'e geçer: LiveKit bağlantısı kapanır, servise ait
  /// mikrofon açılır, eşler yeniden kurulur ve varlık kaydı `mesh` olarak
  /// güncellenir (küçük UID'li taraf offer gönderir).
  Future<void> _downgradeToMesh() async {
    if (!_usingSfu || _downgrading) return;
    final ch = _channelId;
    final myUid = _myUid;
    if (ch == null || myUid == null) return;
    _downgrading = true;
    final session = _session;
    try {
      debugPrint('VoiceMesh: odada Mesh katılımcı var, SFU\'dan Mesh\'e geçiliyor');
      _usingSfu = false;
      await LiveKitBridgeService.instance.disconnect();
      if (session != _session || _channelId != ch) return;
      // SFU'da kamera/ekran LiveKit'e aitti; Mesh'te kullanıcı yeniden açar.
      if (_localVideoStream == null) {
        _cameraOn = false;
        _screenOn = false;
      }
      for (final uid in _peers.keys.toList()) {
        await _disposePeer(uid);
      }
      if (_localAudioStream == null) {
        await _openOwnedMic(session);
        if (session != _session || _channelId != ch) return;
      }
      _startLevelMeter();
      notifyListeners();
      try {
        await _publishPresence();
      } catch (e) {
        debugPrint('VoiceMesh: Mesh geçişinde varlık kaydı yazılamadı: $e');
      }
      if (_useRest) return; // REST yoklaması bir sonraki turda eşleri kurar.
      try {
        final snap = await FirebaseFirestore.instance
            .collection('voice_rooms/$ch/participants')
            .get();
        if (session != _session || _channelId != ch) return;
        await _reconcileParticipants(snap.docs.map((d) => d.data()).toList());
      } catch (_) {}
    } finally {
      _downgrading = false;
    }
  }

  @visibleForTesting
  Future<void> reconcileParticipantsForTest(List<Map<String, dynamic>> docs) =>
      _reconcileParticipants(docs);

  @visibleForTesting
  void setUsingSfuForTest(bool value) => _usingSfu = value;

  @visibleForTesting
  bool get usingSfuFlagForTest => _usingSfu;

  void _applySocial(List<Map<String, dynamic>> docs) {
    final myUid = _myUid;
    for (final d in docs) {
      final uid = '${d['uid'] ?? d['_id'] ?? ''}';
      if (uid.isEmpty) continue;
      if (uid == 'watch_together' || d['type'] == 'watch_together') {
        final remoteAt = _timeOf(d['updatedAt']);
        if (remoteAt != null &&
            (_watchUpdatedAt == null || remoteAt.isAfter(_watchUpdatedAt!))) {
          _watchUrl = '${d['watchUrl'] ?? ''}'.trim();
          _watchTitle = '${d['watchTitle'] ?? ''}'.trim();
          _watchUpdatedAt = remoteAt;
        }
        continue;
      }
      if (myUid != null &&
          '${d['admitUid'] ?? ''}' == myUid &&
          uid != myUid &&
          _knock) {
        _knock = false;
        _admitted = true;
      }
      final peer = _peers[uid];
      if (peer == null) continue;
      peer
        ..emote = '${d['emote'] ?? ''}'
        ..emoteAt = DateTime.tryParse('${d['emoteAt'] ?? ''}')
        ..knock = d['knock'] == true
        ..admitUid = '${d['admitUid'] ?? ''}';
    }
    notifyListeners();
  }

  Future<KeyProvider?> _ensureRoomKeyProvider(String channelId) async {
    final keyBytes = _roomKeyBytes;
    if (keyBytes == null || !WebRTCE2EEService.isSupported) return null;
    if (_roomKeyProvider != null) return _roomKeyProvider;
    try {
      final factory = cryptorFactoryForTest ?? frameCryptorFactory;
      final ratchetSalt = 'ghost-mesh-ratchet-$channelId';
      final kp = await factory.createDefaultKeyProvider(
        KeyProviderOptions(
          sharedKey: true,
          ratchetSalt: Uint8List.fromList(ratchetSalt.codeUnits),
          ratchetWindowSize: 16,
          failureTolerance: -1,
        ),
      );
      await kp.setSharedKey(key: keyBytes);
      _roomKeyProvider = kp;
      return kp;
    } catch (e) {
      debugPrint('VoiceMesh E2EE KeyProvider oluşturulamadı: $e');
      return null;
    }
  }

  Future<String?> _ensurePeerE2eeCallId(VoicePeerState peer) async {
    final ch = _channelId;
    final myUid = _myUid;
    if (ch == null || myUid == null || !_enablePeerE2EE) return null;
    if (!WebRTCE2EEService.isSupported) return null;
    if (peer.e2eeCallId != null &&
        WebRTCE2EEService.instance.isE2EEActive(peer.e2eeCallId!)) {
      return peer.e2eeCallId;
    }
    final ids = [myUid, peer.uid]..sort();
    final callId = 'mesh_${ch}_${ids[0]}_${ids[1]}';
    final ok = await WebRTCE2EEService.instance.initCall(callId, peer.uid);
    if (!ok) return null;
    peer.e2eeCallId = callId;
    return callId;
  }

  Future<void> _setupPeerSenderCryptor(
    VoicePeerState peer,
    RTCRtpSender sender,
    String trackKind,
  ) async {
    final ch = _channelId;
    if (ch == null || !isRoomE2EEActive) return;

    if (_roomKeyBytes != null) {
      final kp = await _ensureRoomKeyProvider(ch);
      if (kp == null) return;
      final participantId = '${trackKind}_sender_${ch}_${peer.uid}';
      if (!peer.attachedCryptorIds.add(participantId)) return;
      try {
        final factory = cryptorFactoryForTest ?? frameCryptorFactory;
        final cryptor = await factory.createFrameCryptorForRtpSender(
          participantId: participantId,
          sender: sender,
          algorithm: Algorithm.kAesGcm,
          keyProvider: kp,
        );
        peer.frameCryptors.add(cryptor);
        await cryptor.setKeyIndex(0);
        await cryptor.setEnabled(true);
      } catch (e) {
        peer.attachedCryptorIds.remove(participantId);
        debugPrint('VoiceMesh E2EE sender cryptor hatası: $e');
      }
      return;
    }

    final callId = await _ensurePeerE2eeCallId(peer);
    if (callId != null) {
      final participantId = '${trackKind}_sender_$callId';
      await WebRTCE2EEService.instance
          .setupSenderCryptor(sender, callId, trackKind);
      if (WebRTCE2EEService.instance.isE2EEActive(callId)) {
        peer.attachedCryptorIds.add(participantId);
      } else {
        peer.attachedCryptorIds.clear();
      }
    }
  }

  Future<void> _setupPeerReceiverCryptor(
    VoicePeerState peer,
    RTCRtpReceiver? receiver,
    String trackKind,
  ) async {
    final ch = _channelId;
    if (ch == null || receiver == null || !isRoomE2EEActive) return;

    if (_roomKeyBytes != null) {
      final kp = await _ensureRoomKeyProvider(ch);
      if (kp == null) return;
      final participantId = '${trackKind}_receiver_${ch}_${peer.uid}';
      if (!peer.attachedCryptorIds.add(participantId)) return;
      try {
        final factory = cryptorFactoryForTest ?? frameCryptorFactory;
        final cryptor = await factory.createFrameCryptorForRtpReceiver(
          participantId: participantId,
          receiver: receiver,
          algorithm: Algorithm.kAesGcm,
          keyProvider: kp,
        );
        peer.frameCryptors.add(cryptor);
        await cryptor.setKeyIndex(0);
        await cryptor.setEnabled(true);
      } catch (e) {
        peer.attachedCryptorIds.remove(participantId);
        debugPrint('VoiceMesh E2EE receiver cryptor hatası: $e');
      }
      return;
    }

    final callId = await _ensurePeerE2eeCallId(peer);
    if (callId != null) {
      final participantId = '${trackKind}_receiver_$callId';
      await WebRTCE2EEService.instance
          .setupReceiverCryptor(receiver, callId, trackKind);
      if (WebRTCE2EEService.instance.isE2EEActive(callId)) {
        peer.attachedCryptorIds.add(participantId);
      } else {
        peer.attachedCryptorIds.clear();
      }
    }
  }

  Future<RTCPeerConnection> _ensurePeerConnection(VoicePeerState peer) async {
    if (peer.pc != null) return peer.pc!;
    final ch = _channelId;

    final pcConfig = <String, dynamic>{
      'iceServers': WebRTCService.iceServers,
      'sdpSemantics': 'unified-plan',
      if (kIsWeb && isRoomE2EEActive) 'encodedInsertableStreams': true,
    };
    final pc = await createPeerConnection(pcConfig);
    if (_channelId != ch || _peers[peer.uid] != peer) {
      try {
        await pc.close();
      } catch (_) {}
      try {
        await pc.dispose();
      } catch (_) {}
      throw StateError(
          'VoiceMesh: oda veya eş değiştiği için bağlantı iptal edildi');
    }
    if (peer.pc != null) {
      try {
        await pc.close();
      } catch (_) {}
      try {
        await pc.dispose();
      } catch (_) {}
      return peer.pc!;
    }
    peer.pc = pc;
    peer.connected = false;

    final audioTrack = _audioAllowedFor(peer.uid) ? _localAudioTrack : null;
    final audioTx = audioTrack != null
        ? await pc.addTransceiver(
            track: audioTrack,
            kind: RTCRtpMediaType.RTCRtpMediaTypeAudio,
            init:
                RTCRtpTransceiverInit(direction: TransceiverDirection.SendRecv),
          )
        : await pc.addTransceiver(
            kind: RTCRtpMediaType.RTCRtpMediaTypeAudio,
            init:
                RTCRtpTransceiverInit(direction: TransceiverDirection.SendRecv),
          );
    peer.audioSender = audioTx.sender;

    final videoTrack = (_localVideoStream != null &&
            _localVideoStream!.getVideoTracks().isNotEmpty)
        ? _localVideoStream!.getVideoTracks().first
        : null;
    final videoTx = videoTrack != null
        ? await pc.addTransceiver(
            track: videoTrack,
            kind: RTCRtpMediaType.RTCRtpMediaTypeVideo,
            init:
                RTCRtpTransceiverInit(direction: TransceiverDirection.SendRecv),
          )
        : await pc.addTransceiver(
            kind: RTCRtpMediaType.RTCRtpMediaTypeVideo,
            init:
                RTCRtpTransceiverInit(direction: TransceiverDirection.SendRecv),
          );
    peer.videoSender = videoTx.sender;

    if (isRoomE2EEActive) {
      if (audioTrack != null) {
        await _setupPeerSenderCryptor(peer, peer.audioSender!, 'audio');
      }
      if (videoTrack != null) {
        await _setupPeerSenderCryptor(peer, peer.videoSender!, 'video');
      }
    }

    pc.onIceCandidate = (RTCIceCandidate c) {
      if (c.candidate == null || c.candidate!.isEmpty) return;
      _sendSignal(
        toUid: peer.uid,
        type: 'ice',
        payload: {
          'candidate': c.candidate,
          'sdpMid': c.sdpMid,
          'sdpMLineIndex': c.sdpMLineIndex,
        },
      );
    };

    pc.onTrack = (RTCTrackEvent event) async {
      if (isRoomE2EEActive) {
        await _setupPeerReceiverCryptor(
          peer,
          event.receiver,
          event.track.kind ?? 'unknown',
        );
      }
      MediaStream? stream =
          event.streams.isNotEmpty ? event.streams.first : peer.remoteStream;
      stream ??= await createLocalMediaStream('mesh_remote_${peer.uid}');
      if (event.streams.isEmpty) {
        await stream.addTrack(event.track);
      }
      for (final t in stream.getAudioTracks()) {
        t.enabled = !_deafened;
      }
      peer.remoteStream = stream;
      peer.renderer.srcObject = stream;
      _applySpatial();
      notifyListeners();
    };

    pc.onConnectionState = (state) {
      if (_peers[peer.uid] != peer || peer.pc != pc) return;
      if (state == RTCPeerConnectionState.RTCPeerConnectionStateConnected) {
        _markPeerConnected(peer);
      } else if (state == RTCPeerConnectionState.RTCPeerConnectionStateFailed) {
        _onPeerFailed(peer);
      }
    };
    // Bazı platformlarda onConnectionState gelmez; ICE durumundan da izle.
    pc.onIceConnectionState = (state) {
      if (_peers[peer.uid] != peer || peer.pc != pc) return;
      if (state == RTCIceConnectionState.RTCIceConnectionStateConnected ||
          state == RTCIceConnectionState.RTCIceConnectionStateCompleted) {
        _markPeerConnected(peer);
      } else if (state == RTCIceConnectionState.RTCIceConnectionStateFailed) {
        _onPeerFailed(peer);
      }
    };

    _armPeerWatchdog(peer);
    return pc;
  }

  static const Duration peerConnectTimeout = Duration(seconds: 20);
  static const int maxPeerRestarts = 4;

  bool _isOfferer(String remoteUid) {
    final me = _myUid;
    return me != null && me.compareTo(remoteUid) < 0;
  }

  void _markPeerConnected(VoicePeerState peer) {
    peer.connectWatchdog?.cancel();
    peer.connectWatchdog = null;
    if (!peer.connected) {
      peer.connected = true;
      peer.restarts = 0;
      notifyListeners();
    }
  }

  /// Bağlantı belirli sürede kurulmazsa (offer kayboldu, ICE takıldı) yeniden
  /// dene. Offer'ı yalnızca küçük UID'li taraf gönderdiği için yeniden
  /// denemeyi de o yapar; diğer taraf yeni offer gelince bağlantıyı sıfırlar.
  void _armPeerWatchdog(VoicePeerState peer) {
    peer.connectWatchdog?.cancel();
    final session = _session;
    peer.connectWatchdog = Timer(peerConnectTimeout, () {
      if (session != _session || _peers[peer.uid] != peer) return;
      if (peer.connected) return;
      _onPeerFailed(peer);
    });
  }

  void _onPeerFailed(VoicePeerState peer) {
    if (_usingSfu || _peers[peer.uid] != peer) return;
    peer.connected = false;
    if (!_isOfferer(peer.uid)) return;
    if (peer.restarts >= maxPeerRestarts) {
      debugPrint('VoiceMesh: ${peer.uid} ile bağlantı kurulamadı, deneme bitti');
      return;
    }
    peer.restarts++;
    final session = _session;
    // Hafif geri çekilme: 1 sn, 2 sn, 3 sn...
    Future.delayed(Duration(seconds: peer.restarts), () async {
      if (session != _session || _peers[peer.uid] != peer || peer.connected) {
        return;
      }
      debugPrint(
          'VoiceMesh: ${peer.uid} bağlantısı yeniden kuruluyor (deneme ${peer.restarts})');
      await _resetPeerConnection(peer);
      await _initiateOffer(peer);
    });
  }

  /// Eşin PeerConnection'ını (ve ona bağlı şifreleyicileri) kapatır; eş
  /// kaydı ve görüntüleyicisi korunur, yeni bağlantı kurulabilir.
  Future<void> _resetPeerConnection(VoicePeerState peer) async {
    peer.connectWatchdog?.cancel();
    peer.connectWatchdog = null;
    peer.connected = false;
    for (final cryptor in peer.frameCryptors) {
      try {
        await cryptor.setEnabled(false);
      } catch (_) {}
      try {
        await cryptor.dispose();
      } catch (_) {}
    }
    peer.frameCryptors.clear();
    peer.attachedCryptorIds.clear();
    final pc = peer.pc;
    peer.pc = null;
    peer.audioSender = null;
    peer.videoSender = null;
    peer.remoteDescSet = false;
    peer.remoteStream = null;
    peer.pendingCandidates.clear();
    if (pc != null) {
      try {
        await pc.close();
      } catch (_) {}
      try {
        await pc.dispose();
      } catch (_) {}
    }
  }

  Future<void> _initiateOffer(VoicePeerState peer) async {
    if (_usingSfu) {
      _syncSfuTracks();
      return;
    }
    try {
      peer.offerId = '${_mySession}_${peer.restarts}_'
          '${DateTime.now().millisecondsSinceEpoch.toRadixString(36)}';
      final pc = await _ensurePeerConnection(peer);
      final offer = await pc.createOffer();
      await pc.setLocalDescription(offer);
      await _sendSignal(
        toUid: peer.uid,
        type: 'offer',
        payload: {'sdp': offer.sdp, 'sdpType': offer.type},
      );
    } catch (e) {
      debugPrint('VoiceMesh offer error (${peer.uid}): $e');
    }
  }

  Future<void> _handleSignal(Map<String, dynamic> sig) async {
    if (_usingSfu) return;
    final id = '${sig['id'] ?? sig['_id'] ?? ''}';
    if (id.isNotEmpty) {
      if (_processedSignals.length > 500) {
        _processedSignals.clear();
      }
      if (!_processedSignals.add(id)) return;
    }

    final ch = _channelId;
    final myUid = _myUid;
    final fromUid = '${sig['fromUid'] ?? ''}';
    final type = '${sig['type'] ?? ''}';
    if (ch == null || myUid == null || fromUid.isEmpty || fromUid == myUid) {
      return;
    }

    if (isStaleSignal(
      sig,
      mySession: _mySession,
      joinedAt: _joinedAt,
      knownPeerSession: _peers[fromUid]?.session ?? '',
    )) {
      // Önceki bir katılıştan / eski bağlantıdan kalan sinyal: uygulamak
      // yeni bağlantıyı bozuyordu. Sadece sil.
      _deleteSignalDoc(id);
      return;
    }
    final fromSession = '${sig['fromSession'] ?? ''}';

    var peer = _peers[fromUid];
    if (peer != null &&
        type == 'offer' &&
        fromSession.isNotEmpty &&
        peer.session.isNotEmpty &&
        peer.session != fromSession) {
      // Karşı taraf yeniden katıldı ve yeni oturumla offer gönderdi.
      await _disposePeer(fromUid);
      if (_channelId != ch || _myUid != myUid) return;
      peer = null;
    }
    if (peer == null) {
      if (_peers.length >= maxMeshPeers) return;
      final created = VoicePeerState(
        uid: fromUid,
        name: '${sig['fromName'] ?? 'Katılımcı'}',
      );
      await created.renderer.initialize();
      if (_channelId != ch || _myUid != myUid) {
        try {
          await created.renderer.dispose();
        } catch (_) {}
        return;
      }
      final existing = _peers[fromUid];
      if (existing != null) {
        try {
          await created.renderer.dispose();
        } catch (_) {}
        peer = existing;
      } else if (_peers.length >= maxMeshPeers) {
        try {
          await created.renderer.dispose();
        } catch (_) {}
        return;
      } else {
        _peers[fromUid] = created;
        peer = created;
        notifyListeners();
      }
    }
    if (peer.session.isEmpty && fromSession.isNotEmpty) {
      peer.session = fromSession;
    }
    final sigOfferId = '${sig['offerId'] ?? ''}';
    if (type != 'offer' &&
        sigOfferId.isNotEmpty &&
        peer.offerId.isNotEmpty &&
        sigOfferId != peer.offerId) {
      // Yeniden denemeden önceki pazarlığa ait cevap/ICE.
      _deleteSignalDoc(id);
      return;
    }

    try {
      if (type == 'offer' && peer.pc != null) {
        // Mesh'te yeniden pazarlık yapılmaz (kamera/ekran replaceTrack ile
        // değişir); gelen her offer yeni bir bağlantıdır. Eski PeerConnection
        // üzerine uygulamak DTLS parmak izi değiştiği için başarısız oluyor,
        // yeniden giren kişiyle bağlantı hiç kurulamıyordu.
        final existing = peer.pc!;
        final hadState = peer.remoteDescSet ||
            (await existing.getLocalDescription()) != null;
        if (hadState) await _resetPeerConnection(peer);
      }
      if (type == 'offer') peer.offerId = sigOfferId;
      final pc = await _ensurePeerConnection(peer);
      if (type == 'offer') {
        final sdp = sig['sdp'] as String?;
        if (sdp == null) return;
        await pc.setRemoteDescription(RTCSessionDescription(sdp, 'offer'));
        peer.remoteDescSet = true;
        for (final c in peer.pendingCandidates) {
          await pc.addCandidate(c);
        }
        peer.pendingCandidates.clear();

        final answer = await pc.createAnswer();
        await pc.setLocalDescription(answer);
        await _sendSignal(
          toUid: fromUid,
          type: 'answer',
          payload: {'sdp': answer.sdp, 'sdpType': answer.type},
        );
      } else if (type == 'answer') {
        final sdp = sig['sdp'] as String?;
        if (sdp == null) return;
        await pc.setRemoteDescription(RTCSessionDescription(sdp, 'answer'));
        peer.remoteDescSet = true;
        for (final c in peer.pendingCandidates) {
          await pc.addCandidate(c);
        }
        peer.pendingCandidates.clear();
      } else if (type == 'ice') {
        final candStr = sig['candidate'] as String?;
        if (candStr == null) return;
        final candidate = RTCIceCandidate(
          candStr,
          sig['sdpMid'] as String?,
          (sig['sdpMLineIndex'] as num?)?.toInt(),
        );
        if (peer.remoteDescSet) {
          await pc.addCandidate(candidate);
        } else {
          peer.pendingCandidates.add(candidate);
        }
      }
    } catch (e) {
      debugPrint('VoiceMesh signal error ($type from $fromUid): $e');
    }

    // İşlenen sinyal dokümanını temizle
    _deleteSignalDoc(id);
  }

  void _deleteSignalDoc(String id) {
    final ch = _channelId;
    if (id.isEmpty || ch == null) return;
    final col = 'voice_rooms/$ch/signals';
    if (_useRest) {
      unawaited(FirestoreRest.deleteDoc(col, id).catchError((_) {}));
    } else {
      unawaited(FirebaseFirestore.instance
          .collection(col)
          .doc(id)
          .delete()
          .catchError((_) {}));
    }
  }

  /// Sinyal bu katılışa ait değilse `true`:
  /// * `toSession` bizim şu anki oturumumuz değil (önceki katılışa gönderilmiş),
  /// * cevap/ICE, karşı tarafın bildiğimiz oturumundan değil (eski bağlantı),
  /// * oturum bilgisi olmayan (eski sürüm) sinyal katılmamızdan çok önce yazılmış.
  @visibleForTesting
  static bool isStaleSignal(
    Map<String, dynamic> sig, {
    required String mySession,
    required DateTime? joinedAt,
    required String knownPeerSession,
  }) {
    final toSession = '${sig['toSession'] ?? ''}';
    final fromSession = '${sig['fromSession'] ?? ''}';
    final type = '${sig['type'] ?? ''}';
    if (toSession.isNotEmpty && mySession.isNotEmpty && toSession != mySession) {
      return true;
    }
    if (type != 'offer' &&
        fromSession.isNotEmpty &&
        knownPeerSession.isNotEmpty &&
        fromSession != knownPeerSession) {
      return true;
    }
    if (toSession.isEmpty && joinedAt != null) {
      final created = _timeOf(sig['createdAt']);
      if (created != null &&
          created.isBefore(joinedAt.subtract(const Duration(seconds: 10)))) {
        return true;
      }
    }
    return false;
  }

  Future<void> _sendSignal({
    required String toUid,
    required String type,
    required Map<String, dynamic> payload,
  }) async {
    final ch = _channelId;
    final myUid = _myUid;
    if (ch == null || myUid == null) return;

    final sigId =
        'sig_${myUid}_${toUid}_${DateTime.now().microsecondsSinceEpoch}';
    final data = <String, dynamic>{
      'fromUid': myUid,
      'fromName': _myName,
      'toUid': toUid,
      'type': type,
      ...payload,
      'fromSession': _mySession,
      'toSession': _peers[toUid]?.session ?? '',
      'offerId': _peers[toUid]?.offerId ?? '',
      'createdAt': DateTime.now().toIso8601String(),
    };

    final col = 'voice_rooms/$ch/signals';
    if (_useRest) {
      await FirestoreRest.setDoc(col, sigId, data);
      return;
    }
    try {
      await FirebaseFirestore.instance.collection(col).doc(sigId).set(data);
    } catch (_) {
      await FirestoreRest.setDoc(col, sigId, data);
    }
  }

  Future<void> _disposePeer(String uid) async {
    final peer = _peers.remove(uid);
    if (peer == null) return;
    final e2eeCallId = peer.e2eeCallId;
    peer.e2eeCallId = null;
    await _resetPeerConnection(peer);
    if (e2eeCallId != null) {
      await WebRTCE2EEService.instance.cleanupCall(e2eeCallId);
    }
    try {
      peer.renderer.srcObject = null;
      await peer.renderer.dispose();
    } catch (_) {}
  }

  void _startLevelMeter() {
    _levelTimer ??= Timer.periodic(const Duration(milliseconds: 220), (_) {
      unawaited(_sampleLevels());
    });
  }

  Future<void> _stopLevelMeter() async {
    _levelTimer?.cancel();
    _levelTimer = null;
    _localSpeaking = false;
    _spokeAt = null;
    _meterFailed = false;
    _meterTrackId = null;
    final pcs = <RTCPeerConnection?>[_meterPc, _meterAnswer];
    _meterPc = null;
    _meterAnswer = null;
    for (final pc in pcs) {
      if (pc == null) continue;
      try {
        await pc.close();
      } catch (_) {}
      try {
        await pc.dispose();
      } catch (_) {}
    }
  }

  bool _heldSpeaking(bool hot, DateTime? at, void Function(DateTime?) write) {
    final now = DateTime.now();
    if (hot) {
      write(now);
      return true;
    }
    if (at != null && now.difference(at).inMilliseconds < 480) return true;
    if (at != null) write(null);
    return false;
  }

  double? _audioLevel(List<StatsReport> stats, {required bool remote}) {
    double? best;
    for (final report in stats) {
      final type = report.type;
      final values = report.values;
      final kind = '${values['kind'] ?? values['mediaType'] ?? ''}';
      if (kind.isNotEmpty && kind != 'audio') continue;
      final wanted = remote
          ? type == 'inbound-rtp'
          : (type == 'media-source' || type == 'outbound-rtp');
      if (!wanted) continue;
      final raw = values['audioLevel'];
      final level = raw is num ? raw.toDouble() : double.tryParse('$raw');
      if (level == null) continue;
      if (best == null || level > best) best = level;
    }
    return best;
  }

  Future<double?> _localLevel() async {
    final track = _localAudioTrack;
    if (track == null || _muted) return 0;
    for (final peer in _peers.values) {
      final pc = peer.pc;
      if (pc == null) continue;
      try {
        final level = _audioLevel(await pc.getStats(track), remote: false);
        if (level != null) return level;
      } catch (_) {}
    }
    await _ensureMeter(track);
    final meter = _meterPc;
    if (meter == null) return null;
    try {
      return _audioLevel(await meter.getStats(track), remote: false);
    } catch (_) {
      return null;
    }
  }

  Future<void> _ensureMeter(MediaStreamTrack track) async {
    if (_meterFailed) return;
    if (_meterPc != null && _meterTrackId == track.id) return;
    final previous = <RTCPeerConnection?>[_meterPc, _meterAnswer];
    _meterPc = null;
    _meterAnswer = null;
    _meterTrackId = null;
    for (final pc in previous) {
      if (pc == null) continue;
      try {
        await pc.close();
      } catch (_) {}
      try {
        await pc.dispose();
      } catch (_) {}
    }
    final stream = _localAudioStream;
    if (stream == null) return;
    try {
      final config = <String, dynamic>{'iceServers': <dynamic>[]};
      final send = await createPeerConnection(config);
      final recv = await createPeerConnection(config);
      send.onIceCandidate = (candidate) {
        if (candidate.candidate != null) {
          recv.addCandidate(candidate);
        }
      };
      recv.onIceCandidate = (candidate) {
        if (candidate.candidate != null) {
          send.addCandidate(candidate);
        }
      };
      await send.addTrack(track, stream);
      final offer = await send.createOffer();
      await send.setLocalDescription(offer);
      await recv.setRemoteDescription(offer);
      final answer = await recv.createAnswer();
      await recv.setLocalDescription(answer);
      await send.setRemoteDescription(answer);
      _meterPc = send;
      _meterAnswer = recv;
      _meterTrackId = track.id;
    } catch (e) {
      _meterFailed = true;
      debugPrint('VoiceMesh: konuşma ölçer açılamadı: $e');
    }
  }

  Future<void> _sampleLevels() async {
    if (_channelId == null) return;
    if (_usingSfu && LiveKitBridgeService.instance.isConnected) {
      final room = LiveKitBridgeService.instance.room;
      final local = room?.localParticipant;
      final localHot = !_muted &&
          local != null &&
          (local.isSpeaking || local.audioLevel >= 0.02);
      final localNow = _heldSpeaking(localHot, _spokeAt, (v) => _spokeAt = v);
      var changed = localNow != _localSpeaking;
      _localSpeaking = localNow;
      final remotes = room?.remoteParticipants.values;
      if (remotes != null) {
        for (final participant in remotes) {
        final peer = _peers[participant.identity];
        if (peer == null) continue;
        final hot = !peer.muted &&
            (participant.isSpeaking || participant.audioLevel >= 0.02);
        final now = _heldSpeaking(hot, peer.spokeAt, (v) => peer.spokeAt = v);
        if (now != peer.speaking) {
          peer.speaking = now;
          changed = true;
        }
        }
      }
      if (changed) notifyListeners();
      return;
    }
    var changed = false;
    final localHot = !_muted && ((await _localLevel()) ?? 0) >= 0.02;
    final localNow = _heldSpeaking(localHot, _spokeAt, (v) => _spokeAt = v);
    if (localNow != _localSpeaking) {
      _localSpeaking = localNow;
      changed = true;
    }
    for (final peer in _peers.values.toList()) {
      double? level;
      final pc = peer.pc;
      if (pc != null && !peer.muted && !_deafened) {
        try {
          level = _audioLevel(await pc.getStats(), remote: true);
        } catch (_) {}
      }
      final hot = !peer.muted && (level ?? 0) >= 0.02;
      final now = _heldSpeaking(hot, peer.spokeAt, (v) => peer.spokeAt = v);
      if (now != peer.speaking) {
        peer.speaking = now;
        changed = true;
      }
    }
    if (changed) notifyListeners();
  }

  /// Odadan ayrılır ve tüm eş bağlantılarını + sunucu kaydını temizler.
  Future<void> leaveRoom() async {
    _userLeavePending = true;
    _session++;
    _joiningId = null;
    await _dropRoom(disconnectSfu: true);
  }

  Future<void> _dropRoom({bool disconnectSfu = true}) async {
    await _stopLevelMeter();
    final prevCh = _channelId;
    final prevUid = _myUid;
    _channelId = null;
    _myUid = null;
    _seat = -1;
    _usingSfu = false;
    _mySession = '';
    _joinedAt = null;
    if (disconnectSfu) {
      await LiveKitBridgeService.instance.disconnect();
    }

    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
    _restPollTimer?.cancel();
    _restPollTimer = null;
    await _participantsSub?.cancel();
    _participantsSub = null;
    await _socialSub?.cancel();
    _socialSub = null;
    await _signalsSub?.cancel();
    _signalsSub = null;
    _processedSignals.clear();
    walkX = null;
    walkZ = null;
    _knock = false;
    _emote = '';
    _admitUid = '';
    _watchUrl = '';
    _watchTitle = '';
    _watchUpdatedAt = null;

    for (final uid in _peers.keys.toList()) {
      await _disposePeer(uid);
    }

    final kp = _roomKeyProvider;
    _roomKeyProvider = null;
    _roomKeyBytes = null;
    _enablePeerE2EE = false;
    if (kp != null) {
      try {
        await kp.dispose();
      } catch (_) {}
    }

    if (_ownsLocalAudioStream && _localAudioStream != null) {
      await _releaseMic(_localAudioStream);
    }
    _ownsLocalAudioStream = false;
    _localAudioStream = null;
    _localVideoStream = null;
    _deafened = false;
    _muted = false;
    _cameraOn = false;
    _screenOn = false;

    if (prevCh != null && prevUid != null) {
      unawaited(FirestoreRest.deleteDoc('voice_rooms/$prevCh/social', prevUid));
      final col = 'voice_rooms/$prevCh/participants';
      if (_useRest) {
        unawaited(FirestoreRest.deleteDoc(col, prevUid));
      } else {
        unawaited(FirebaseFirestore.instance
            .collection(col)
            .doc(prevUid)
            .delete()
            .catchError((_) {}));
      }
    }

    notifyListeners();
  }

  @visibleForTesting
  void setRoomForTest({required String channelId, required String myUid}) {
    _channelId = channelId;
    _myUid = myUid;
  }

  @visibleForTesting
  Future<void> handleSignalForTest(Map<String, dynamic> sig) =>
      _handleSignal(sig);

  @visibleForTesting
  void addPeerForTest(VoicePeerState peer) {
    _peers[peer.uid] = peer;
  }

  @visibleForTesting
  bool get ownsLocalAudioStreamForTest => _ownsLocalAudioStream;

  @visibleForTesting
  MediaStream? get localAudioStreamForTest => _localAudioStream;

  @visibleForTesting
  int get attachedCryptorCountForTest {
    var count = 0;
    for (final peer in _peers.values) {
      if (peer.frameCryptors.isNotEmpty) {
        count += peer.frameCryptors.length;
      } else if (peer.e2eeCallId != null &&
          WebRTCE2EEService.instance.isE2EEActive(peer.e2eeCallId!)) {
        count += peer.attachedCryptorIds.length;
      }
    }
    return count;
  }

  @visibleForTesting
  Future<void> dropRoomForTest() {
    cryptorFactoryForTest = null;
    return _dropRoom();
  }
}
