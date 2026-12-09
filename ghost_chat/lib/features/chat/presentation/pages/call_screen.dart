import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/security/e2ee_service.dart';
import '../../../../core/security/webrtc_e2ee_service.dart';
import '../../../../core/services/app_data_service.dart';
import '../../../../core/services/call_signaling_service.dart';
import '../../../../core/services/firestore_service.dart';
import '../../../../core/services/livekit_bridge_service.dart';
import '../../../../core/services/push_notification_service.dart';
import '../../../../core/services/voice_fx_service.dart';
import '../../../../core/services/webrtc_service.dart';
import '../../../../core/widgets/ui/ghost_ui.dart';
import '../widgets/screen_source_picker.dart';

enum CallType { voice, video }

enum CallState { ringing, connecting, inCall, reconnecting, ended }

/// Bire bir sesli / görüntülü arama ekranı.
///
/// Akış:
/// * Giden arama: davet gönderilir → yerel medya + offer → answer beklenir.
/// * Gelen arama: kullanıcı "Kabul et"e basınca yerel medya açılır,
///   offer alınır ve answer gönderilir.
class CallScreen extends StatefulWidget {
  final GhostUserModel remoteUser;
  final CallType callType;
  final bool isIncoming;
  final String? callId;

  const CallScreen({
    super.key,
    required this.remoteUser,
    required this.callType,
    this.isIncoming = false,
    this.callId,
  });

  @override
  State<CallScreen> createState() => _CallScreenState();
}

class _CallScreenState extends State<CallScreen>
    with SingleTickerProviderStateMixin {
  late final String _callId;
  late final bool _isCaller;
  final WebRTCService _rtc = WebRTCService();

  final RTCVideoRenderer _localRenderer = RTCVideoRenderer();
  final RTCVideoRenderer _remoteRenderer = RTCVideoRenderer();
  late final Future<void> _renderersReady;

  CallState _state = CallState.ringing;
  String _endReason = '';
  bool _hangingUp = false;
  bool _cleanedUp = false;
  bool _sfuFallbackActive = false;
  bool _sfuConnecting = false;
  // SFU her platformda açık. Windows dahil LiveKit Cloud kendi rölesini
  // kullanır; aksi halde Windows `sfuDisabled` yazıp karşı tarafı da
  // STUN-only P2P'ye kilitliyordu. Yeniden bağlanma zamanlayıcısı
  // LiveKitBridgeService içinde oda kapatılarak atlanır.
  bool _sfuDisabledForCall = false;
  bool _sfuRelaySignalConsumed = false;
  bool _sfuCameraOn = false;
  bool _sfuScreenSharing = false;
  Map<String, dynamic>? _pendingAnswer;

  Duration _duration = Duration.zero;
  Timer? _durationTimer;
  Timer? _ringTimeout;
  Timer? _connectTimeout;
  Timer? _sfuFallbackTimer;
  Timer? _reconnectTimer;
  Timer? _hideControlsTimer;

  bool _speakerOn = true;
  bool _controlsVisible = true;
  bool _busy = false; // ekran paylaşımı / kamera geçişi sürerken
  Offset? _pipOffset;

  /// Ön kamera önizlemesi ayna gibi gösterilir: başını sola çevirince
  /// önizlemede de sola döner. Karşı taraf görüntüyü her zaman gerçek
  /// yönüyle görür; bu yalnızca kendi önizlemeni etkiler. Kullanıcının
  /// tercihi uygulama açık kaldıkça sonraki aramalarda da korunur.
  static bool _mirrorLocal = true;

  /// SFU'ya geçildi ama karşı taraf henüz LiveKit odasına girmedi. Bu sürede
  /// P2P bağlantısı kapatılmaz; karşı taraf gelmezse P2P'ye geri dönülür.
  bool _sfuAwaitingPeer = false;
  Timer? _sfuPeerWaitTimer;

  /// SFU geçişi bir kez başarısız olduysa (karşı taraf gelmedi) tekrar denenmez.
  bool _sfuGaveUp = false;

  static const Duration sfuPeerJoinTimeout = Duration(seconds: 20);

  final List<StreamSubscription> _subs = [];

  late final AnimationController _pulse;

  bool get _isVideoCall => widget.callType == CallType.video;
  bool get _forceRelay =>
      AppDataService.instance.shouldForceRelayForPeer(widget.remoteUser.uid);
  bool get _isLocalCameraOn =>
      _sfuFallbackActive ? _sfuCameraOn : _rtc.isCameraEnabled;
  bool get _isLocalScreenSharing =>
      _sfuFallbackActive ? _sfuScreenSharing : _rtc.isScreenSharing;
  String get _remoteName => widget.remoteUser.fullName.isNotEmpty
      ? widget.remoteUser.fullName
      : widget.remoteUser.username;

  String get _connectFailureReason => WebRTCService.hasTurnRelay
      ? 'Bağlantı kurulamadı. Ağınızı kontrol edin.'
      : 'Bağlantı kurulamadı. Röle sunucusu yanıt vermiyor; farklı ağlarda görüşme için TURN servisi gerekir.';

  // =====================================================================
  // YAŞAM DÖNGÜSÜ
  // =====================================================================

  @override
  void initState() {
    super.initState();
    if (WebRTCService.isMobile) {
      SystemChrome.setPreferredOrientations([
        DeviceOrientation.portraitUp,
        DeviceOrientation.portraitDown,
      ]);
    }
    _isCaller = !widget.isIncoming;
    _callId = widget.callId ??
        'call_${DateTime.now().millisecondsSinceEpoch}_${AppDataService.instance.currentUser.uid}';
    _speakerOn = _isVideoCall;

    _pulse = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 1600))
      ..repeat();
    _renderersReady = Future.wait([
      _localRenderer.initialize().catchError((_) {}),
      _remoteRenderer.initialize().catchError((_) {}),
    ]);

    _listenCallUpdates();

    if (_isCaller) {
      _startOutgoing();
    } else {
      _state = CallState.ringing;
      _ringTimeout = Timer(const Duration(seconds: 45), () {
        if (_state == CallState.ringing) _hangUp(reason: 'Cevapsız arama');
      });
    }
  }

  @override
  void dispose() {
    if (WebRTCService.isMobile) {
      SystemChrome.setPreferredOrientations([
        DeviceOrientation.portraitUp,
        DeviceOrientation.portraitDown,
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]);
    }
    _cancelTimers();
    for (final s in _subs) {
      s.cancel();
    }
    _pulse.dispose();
    _localRenderer.srcObject = null;
    _remoteRenderer.srcObject = null;
    _localRenderer.dispose();
    _remoteRenderer.dispose();
    // H-2: _hangUp içinde zaten _rtc.dispose() çağrılmış olabilir, tekrar çağırmaktan kaçın
    if (!_hangingUp) {
      _rtc.dispose();
    }
    if (_sfuFallbackActive) {
      LiveKitBridgeService.instance.removeListener(_onSfuUpdated);
      unawaited(LiveKitBridgeService.instance.disconnect());
    }
    _cleanupSignalingOnce();
    super.dispose();
  }

  void _cleanupSignalingOnce() {
    if (_cleanedUp) return;
    _cleanedUp = true;
    CallSignalingService.instance.cleanupCall(_callId);
    FirestoreService.cleanupCallSignaling(_callId);
  }

  void _cancelTimers() {
    _durationTimer?.cancel();
    _ringTimeout?.cancel();
    _connectTimeout?.cancel();
    _sfuFallbackTimer?.cancel();
    _reconnectTimer?.cancel();
    _hideControlsTimer?.cancel();
    _sfuPeerWaitTimer?.cancel();
  }

  // =====================================================================
  // SİNYALLEŞME
  // =====================================================================

  void _listenCallUpdates() {
    _subs.add(CallSignalingService.instance
        .listenToCallUpdates(_callId)
        .listen((data) {
      if (!mounted || _state == CallState.ended) return;
      // Eski sürüm `sfuDisabled` yazınca iki taraf da STUN'a düşüyordu.
      // Farklı ağlarda o yol kurulamaz. Röle her zaman açık kalır.
      final status = data['status']?.toString();

      if (status == 'rejected') {
        _hangUp(
            remote: true,
            reason: _isCaller ? 'Arama reddedildi' : 'Arama sonlandı');
        return;
      }
      if (status == 'ended' || status == 'cancelled') {
        _hangUp(
            remote: true,
            reason: _isCaller ? 'Arama sonlandı' : 'Arayan kapattı');
        return;
      }

      if (_isCaller &&
          (status == 'inCall' || status == 'accepted') &&
          _state == CallState.ringing) {
        _ringTimeout?.cancel();
        setState(() => _state = CallState.connecting);
        _armConnectTimeout();
      }

      if (_isCaller && data['answer'] is Map) {
        _applyOrQueueAnswer(Map<String, dynamic>.from(data['answer'] as Map));
      }

      final sfuSignalActive = data['sfuRelay'] is Map &&
          (data['sfuRelay'] as Map)['active'] == true;
      if (_sfuDisabledForCall) {
        _sfuRelaySignalConsumed = true;
      } else if (!sfuSignalActive) {
        _sfuRelaySignalConsumed = false;
      } else if (!_sfuFallbackActive &&
          !_sfuConnecting &&
          !_sfuRelaySignalConsumed &&
          _state != CallState.ringing) {
        _sfuRelaySignalConsumed = true;
        unawaited(_activateSfuRelay(notifyPeer: false));
      }

      final remoteMedia =
          _isCaller ? data['answererMedia'] : data['callerMedia'];
      if (remoteMedia != null) _rtc.applyRemoteState(remoteMedia);
    }));
  }

  Future<bool> _ensurePermissions() async {
    if (kIsWeb || !(Platform.isAndroid || Platform.isIOS)) return true;
    try {
      // KVKK ölçülülük ve özellik bazlı izin ilkesi:
      // İzin henüz verilmemişse sistem penceresinden önce neden istendiğini açıkla.
      final micStatus = await Permission.microphone.status;
      final camStatus = _isVideoCall
          ? await Permission.camera.status
          : PermissionStatus.granted;
      if ((!micStatus.isGranted && !micStatus.isLimited) ||
          (_isVideoCall && !camStatus.isGranted && !camStatus.isLimited)) {
        if (mounted) {
          final allow = await showGhostConfirm(
            context,
            title: _isVideoCall ? 'Mikrofon ve Kamera İzni' : 'Mikrofon İzni',
            message: _isVideoCall
                ? 'Yalnızca bu görüntülü görüşmeyi gerçekleştirmek için mikrofon ve kameranıza erişim gerekiyor. Başka amaçla kullanılmaz.'
                : 'Yalnızca bu sesli görüşmeyi gerçekleştirmek için mikrofonunuza erişim gerekiyor. Başka amaçla kullanılmaz.',
            confirmLabel: 'Devam Et',
          );
          if (!allow) return false;
        }
      }
      final mic = await Permission.microphone.request();
      if (!mic.isGranted && !mic.isLimited) return false;
      if (_isVideoCall) {
        // Kamera izni reddedilse bile sesli devam edilebilir.
        await Permission.camera.request();
      }
      if (Platform.isAndroid) {
        // Arama bildirimi için (isteğe bağlı, reddedilirse sorun değil).
        unawaited(Permission.notification.request());
      }
      return true;
    } catch (e) {
      debugPrint('İzin hatası: $e');
      return true;
    }
  }

  Future<bool> _prepareMedia() async {
    try {
      await _rtc.openLocalMedia(video: _isVideoCall);
    } catch (e) {
      if (_state == CallState.ended) return false;
      debugPrint('Yerel medya açılamadı: $e');
      final msg = e.toString();
      String reason = 'Mikrofona erişilemedi';
      if (msg.contains('NotFound')) reason = 'Mikrofon bulunamadı';
      if (msg.contains('NotReadable')) {
        reason = 'Mikrofon başka bir uygulama tarafından kullanılıyor';
      }
      _hangUp(reason: reason);
      return false;
    }
    await _renderersReady;
    if (!mounted) return false;
    _localRenderer.srcObject = _rtc.cameraStream;
    await _rtc.setSpeakerphoneOn(_speakerOn);

    _subs.add(_rtc.remoteStreamUpdates.listen((stream) {
      if (!mounted) return;
      _bindRemoteRenderer(stream);
      _rtc.setSpeakerphoneOn(_speakerOn);
      _rtc.refreshAudioGain(); // re-apply volume on new remote stream
    }));
    _subs.add(_rtc.remoteStateUpdates.listen((s) {
      if (!mounted) return;
      // Karşı taraf kamerayı / ekran paylaşımını açtığında görüntüleyiciyi
      // video track'e yeniden bağla (yerel katman ilk bağlamada track'i
      // kaçırmış olabilir).
      if (s.showsVideo && !_sfuFallbackActive) {
        final stream = _rtc.remoteStream;
        if (stream != null) _bindRemoteRenderer(stream);
      }
      setState(() {});
    }));
    _subs.add(_rtc.localChanges.listen((_) {
      if (!mounted) return;
      setState(() => _localRenderer.srcObject = _rtc.cameraStream);
    }));
    _subs.add(_rtc.connectionStateUpdates.listen(_onConnectionState));
    return true;
  }

  /// Uzak görüntüleyiciyi akışa ve varsa doğrudan video track'ine bağlar.
  /// Track id ile bağlamak, video track'in akışa sonradan eklendiği veya
  /// ayrı bir akışta geldiği durumlarda da görüntünün gelmesini garanti eder.
  void _bindRemoteRenderer(MediaStream stream) {
    if (_sfuFallbackActive) return;
    final videoTrack = _rtc.remoteVideoTrack;
    // Renderer'ı video track'ini kesin içeren akışa bağla (ses akışına değil).
    final videoStream = _rtc.remoteVideoStream ?? stream;
    if (videoTrack?.id != null) {
      unawaited(_remoteRenderer
          .setSrcObject(stream: videoStream, trackId: videoTrack!.id)
          .catchError((Object e) {
        debugPrint('Uzak görüntü bağlanamadı: $e');
        _remoteRenderer.srcObject = videoStream;
      }));
    } else {
      _remoteRenderer.srcObject = videoStream;
    }
    setState(() {});
  }

  void _applyOrQueueAnswer(Map<String, dynamic> answer) {
    if (answer.isEmpty) return;
    _rtc.handleAnswer(answer).then((applied) {
      if (!applied && !_sfuFallbackActive) {
        _pendingAnswer = answer;
      }
    });
  }

  Future<void> _startOutgoing() async {
    if (!await _ensurePermissions()) {
      _hangUp(reason: 'Mikrofon izni gerekli');
      return;
    }

    _subs.add(
        CallSignalingService.instance.listenToAnswer(_callId).listen((answer) {
      if (answer.isEmpty) return;
      _ringTimeout?.cancel();
      if (mounted && _state == CallState.ringing) {
        setState(() => _state = CallState.connecting);
        _armConnectTimeout();
      }
      _applyOrQueueAnswer(answer);
    }));
    _subs.add(CallSignalingService.instance
        .listenToIceCandidates(_callId, isCaller: false)
        .listen((c) => c.isNotEmpty ? _rtc.addRemoteIce(c) : null));

    final me = AppDataService.instance.currentUser;
    final callerDisplay = me.fullName.isNotEmpty ? me.fullName : me.username;
    await CallSignalingService.instance.initiateCall(
      callId: _callId,
      callerUid: me.uid,
      callerName: callerDisplay,
      callerAvatar: me.profileImageUrl,
      callerEmail: me.email,
      receiverUid: widget.remoteUser.uid,
      callType: _isVideoCall ? 'video' : 'voice',
      sfuDisabled: _sfuDisabledForCall,
    );
    unawaited(
      PushNotificationService.instance.sendPushToUser(
        targetUid: widget.remoteUser.uid,
        fromUid: me.uid,
        title:
            _isVideoCall ? '📹 Gelen Görüntülü Arama' : '📞 Gelen Sesli Arama',
        body: '$callerDisplay seni arıyor...',
      ),
    );
    if (!mounted || _state == CallState.ended) return;

    _ringTimeout = Timer(const Duration(seconds: 45), () {
      if (_state == CallState.ringing) _hangUp(reason: 'Cevap verilmedi');
    });

    if (WebRTCService.isMobile) {
      try {
        await _rtc.startCallForegroundService();
      } catch (e) {
        debugPrint('ForegroundService başlatma uyarısı: $e');
      }
    }
    if (!await _prepareMedia()) return;
    try {
      await _rtc.createPeer(
        callId: _callId,
        peerUid: widget.remoteUser.uid,
        isCaller: true,
        enableFrameCryptor:
            E2EEService.instance.isReady && WebRTCE2EEService.isSupported,
        forceRelay: _forceRelay,
      );
      await _rtc.makeOffer();
      final queued = _pendingAnswer;
      if (queued != null) {
        _pendingAnswer = null;
        await _rtc.handleAnswer(queued);
      }
    } catch (e) {
      debugPrint('Offer oluşturulamadı: $e');
      _hangUp(reason: 'Bağlantı başlatılamadı');
    }
  }

  Future<void> _accept({bool withVideo = true}) async {
    if (_state != CallState.ringing) return;
    _ringTimeout?.cancel();
    setState(() => _state = CallState.connecting);

    if (!await _ensurePermissions()) {
      _hangUp(reason: 'Mikrofon izni gerekli');
      return;
    }
    if (WebRTCService.isMobile) {
      try {
        await _rtc.startCallForegroundService();
      } catch (e) {
        debugPrint('ForegroundService başlatma uyarısı: $e');
      }
    }
    if (!await _prepareMedia()) return;
    if (!withVideo && _rtc.isCameraEnabled) await _rtc.setCameraEnabled(false);

    try {
      await _rtc.createPeer(
        callId: _callId,
        peerUid: widget.remoteUser.uid,
        isCaller: false,
        enableFrameCryptor:
            E2EEService.instance.isReady && WebRTCE2EEService.isSupported,
        forceRelay: _forceRelay,
      );
    } catch (e) {
      debugPrint('Peer oluşturulamadı: $e');
      _hangUp(reason: 'Bağlantı başlatılamadı');
      return;
    }

    _subs.add(
        CallSignalingService.instance.listenToOffer(_callId).listen((offer) {
      if (offer.isNotEmpty) _rtc.handleOffer(offer);
    }));
    _subs.add(CallSignalingService.instance
        .listenToIceCandidates(_callId, isCaller: true)
        .listen((c) => c.isNotEmpty ? _rtc.addRemoteIce(c) : null));

    await CallSignalingService.instance.acceptCall(
      _callId,
      sfuDisabled: _sfuDisabledForCall,
    );
    _armConnectTimeout();
  }

  void _armConnectTimeout() {
    _connectTimeout?.cancel();
    _sfuFallbackTimer?.cancel();
    // Ses, aynı ağ şartı olmadan LiveKit sunucusundan gider.
    // Doğrudan P2P yalnızca aynı Wi-Fi'de tesadüfen kurulur; ona güvenilmez.
    if (VoiceFxService.instance.isSfuEnabled &&
        !_sfuDisabledForCall &&
        !_sfuFallbackActive) {
      _sfuFallbackTimer = Timer(const Duration(milliseconds: 400), () {
        if (mounted &&
            (_state == CallState.connecting ||
                _state == CallState.reconnecting)) {
          unawaited(_activateSfuRelay());
        }
      });
    }
    // Increased from 35s to 45s to allow slower networks more time to establish ICE connection
    _connectTimeout = Timer(const Duration(seconds: 45), () {
      if (_state == CallState.connecting && !_sfuFallbackActive) {
        _hangUp(reason: _connectFailureReason);
      }
    });
  }

  bool get _isRemoteMuted => _sfuFallbackActive
      ? LiveKitBridgeService.instance.isRemoteMuted(widget.remoteUser.uid)
      : _rtc.remoteState.muted;

  void _onSfuUpdated() {
    if (!mounted || !_sfuFallbackActive) return;
    final lk = LiveKitBridgeService.instance;
    if (!lk.isConnected || lk.reconnectAbandoned) {
      unawaited(_revertSfuToP2p());
      return;
    }
    if (_sfuAwaitingPeer && lk.hasRemoteParticipant(widget.remoteUser.uid)) {
      // Karşı taraf SFU odasına girdi: artık P2P bağlantısı güvenle kapatılabilir.
      _sfuAwaitingPeer = false;
      _sfuPeerWaitTimer?.cancel();
      unawaited(_rtc.finalizeSfuHandoff());
    }
    final local = lk.localVideoStream;
    final remote = lk.remoteVideoStreamOf(widget.remoteUser.uid);
    setState(() {
      if (_localRenderer.srcObject != local) {
        _localRenderer.srcObject = local;
      }
      if (_remoteRenderer.srcObject != remote) {
        _remoteRenderer.srcObject = remote;
      }
    });
    if (_showRemoteVideo && _controlsVisible) {
      _scheduleHideControls();
    }
  }

  Future<void> _activateSfuRelay({bool notifyPeer = true}) async {
    if (!mounted ||
        _state == CallState.ended ||
        _sfuFallbackActive ||
        _sfuConnecting ||
        _sfuDisabledForCall ||
        _sfuGaveUp ||
        !VoiceFxService.instance.isSfuEnabled) {
      return;
    }
    // LiveKit bağlantısı tek: kullanıcı bir sunucu ses odasında SFU üzerinden
    // konuşuyorsa aramayı oraya taşımak odayı sessizce koparırdı.
    final busyRoom = LiveKitBridgeService.instance.connectedRoomName;
    if (busyRoom != null && busyRoom != 'call_$_callId') {
      debugPrint('SFU geçişi atlandı: LiveKit başka odada ($busyRoom)');
      return;
    }
    _sfuConnecting = true;
    try {
      final wantMic = _rtc.isMicEnabled;
      final wantCam = _rtc.isCameraEnabled;
      final wantScreen = _rtc.isScreenSharing;
      var localMediaReleased = false;

      // SFU'da E2EE yalnızca iki taraf P2P pazarlığında aynı anahtarda
      // anlaştıysa açılır; tek taraflı şifreleme sessiz aramaya yol açar.
      Uint8List? sfuE2eeKey;
      if (_rtc.e2eeConfirmed &&
          E2EEService.instance.isReady &&
          widget.remoteUser.uid.isNotEmpty) {
        try {
          final derived = await E2EEService.instance.deriveCallKey(
            callId: _callId,
            peerUid: widget.remoteUser.uid,
          );
          if (derived.isNotEmpty) {
            sfuE2eeKey = Uint8List.fromList(derived);
          }
        } on E2EETofuException catch (e) {
          debugPrint('SFU E2EE TOFU doğrulama hatası: $e');
          if (mounted && _state != CallState.ended) {
            showGhostToast(
              context,
              'Güvenlik anahtarı doğrulanamadı; SFU geçişi engellendi',
              type: GhostToastType.error,
            );
          }
          return;
        } on E2EEKeyMissingException catch (e) {
          debugPrint('SFU E2EE eş anahtarı yok, DTLS-SRTP ile devam: $e');
        } catch (e) {
          debugPrint('SFU E2EE anahtar türetme uyarısı: $e');
        }
      }
      if (!mounted || _state == CallState.ended) return;

      final me = AppDataService.instance.currentUser;
      // LiveKit oda bağlantısı başarıyla kurulmadan yerel P2P medya ve _pc yok edilmez.
      final ok = await LiveKitBridgeService.instance.connectToRoom(
        roomName: 'call_$_callId',
        displayName: me.fullName.isNotEmpty ? me.fullName : me.username,
        enableMic: wantMic,
        enableCamera: wantCam,
        enableScreenShare: wantScreen,
        e2eeKeyBytes: sfuE2eeKey,
        requireMicPublish: wantMic,
        onConnectedBeforePublish: () async {
          if (!mounted || _state == CallState.ended) return;
          localMediaReleased = true;
          await _rtc.releaseLocalMediaForSfu(closePeerConnection: false);
        },
      );

      if (!mounted || _state == CallState.ended) {
        if (ok) {
          unawaited(LiveKitBridgeService.instance.disconnect());
        }
        return;
      }

      if (!ok) {
        if (localMediaReleased) {
          await _rtc.reacquireLocalMedia(
            video: wantCam,
            micEnabled: wantMic,
          );
        }
        if (mounted && _state != CallState.ended) {
          final msg = LiveKitBridgeService.instance.lastDiagnostic?.message ??
              LiveKitBridgeService.instance.lastError ??
              'SFU bağlantısı kurulamadı, P2P bağlantısı korunuyor';
          showGhostToast(context, msg, type: GhostToastType.warning);
        }
        return;
      }

      // P2P bağlantısı karşı taraf SFU odasına girene kadar açık kalır
      // (bkz. _onSfuUpdated). Gelmezse _revertSfuToP2p ile geri dönülür;
      // önceden burada hemen kapatılıyordu ve karşı taraf SFU'ya
      // bağlanamazsa iki taraf da sessiz kalıyordu.
      _sfuFallbackActive = true;
      _sfuAwaitingPeer = !LiveKitBridgeService.instance
          .hasRemoteParticipant(widget.remoteUser.uid);
      if (!_sfuAwaitingPeer) {
        await _rtc.finalizeSfuHandoff();
      } else {
        _sfuPeerWaitTimer?.cancel();
        _sfuPeerWaitTimer = Timer(sfuPeerJoinTimeout, () {
          if (mounted && _sfuAwaitingPeer && _state != CallState.ended) {
            unawaited(_revertSfuToP2p());
          }
        });
      }
      _sfuCameraOn = wantCam;
      _sfuScreenSharing = wantScreen;
      _connectTimeout?.cancel();
      _reconnectTimer?.cancel();
      _ringTimeout?.cancel();
      if (notifyPeer) {
        unawaited(
          FirestoreService.writeCallSignal(
            _callId,
            'sfuRelay',
            {'active': true, 'room': 'call_$_callId'},
          ),
        );
      }
      LiveKitBridgeService.instance.addListener(_onSfuUpdated);
      _onSfuUpdated();

      if (_state != CallState.inCall) {
        setState(() => _state = CallState.inCall);
        _durationTimer ??= Timer.periodic(const Duration(seconds: 1), (_) {
          if (mounted) {
            setState(() => _duration += const Duration(seconds: 1));
          }
        });
        _rtc.startCallForegroundService();
        _scheduleHideControls();
      }
    } finally {
      _sfuConnecting = false;
    }
  }

  /// Karşı taraf belirlenen sürede SFU odasına girmediyse LiveKit'ten çıkıp
  /// açık tutulan P2P bağlantısına geri döner (yerel medya yeniden bağlanır).
  Future<void> _revertSfuToP2p() async {
    if (!mounted || _state == CallState.ended || !_sfuFallbackActive) return;
    _sfuFallbackActive = false;
    debugPrint('SFU: karşı taraf odaya gelmedi, P2P bağlantısına dönülüyor');
    _sfuGaveUp = true;
    _sfuAwaitingPeer = false;
    _sfuPeerWaitTimer?.cancel();
    final wantCam = _sfuCameraOn;
    final wantMic = _rtc.isMicEnabled;
    LiveKitBridgeService.instance.removeListener(_onSfuUpdated);
    _sfuFallbackActive = false;
    _sfuCameraOn = false;
    _sfuScreenSharing = false;
    await LiveKitBridgeService.instance.disconnect();
    if (!mounted || _state == CallState.ended) return;
    await _rtc.reacquireLocalMedia(video: wantCam, micEnabled: wantMic);
    if (!mounted || _state == CallState.ended) return;
    setState(() {
      _localRenderer.srcObject = _rtc.cameraStream;
      _remoteRenderer.srcObject = null;
    });
    final remote = _rtc.remoteStream;
    if (remote != null) _bindRemoteRenderer(remote);
    await _rtc.setSpeakerphoneOn(_speakerOn);

    if (_rtc.isPeerConnected) {
      if (_state != CallState.inCall) setState(() => _state = CallState.inCall);
      return;
    }
    // P2P de bağlı değil: kısa bir süre daha bekle, gelmezse aramayı bitir.
    setState(() => _state = CallState.reconnecting);
    _reconnectTimer?.cancel();
    _reconnectTimer = Timer(const Duration(seconds: 20), () {
      if (_state == CallState.reconnecting && !_sfuFallbackActive) {
        _hangUp(reason: _connectFailureReason);
      }
    });
    if (mounted) {
      showGhostToast(
        context,
        'Röle sunucusuna geçilemedi, doğrudan bağlantı deneniyor',
        type: GhostToastType.warning,
      );
    }
  }

  void _onConnectionState(RTCPeerConnectionState s) {
    if (!mounted || _state == CallState.ended) return;
    switch (s) {
      case RTCPeerConnectionState.RTCPeerConnectionStateConnected:
        // SFU'dayken (karşı tarafı beklerken) eski P2P'nin bağlı kalması
        // durumu değiştirmez.
        if (_sfuFallbackActive) break;
        _connectTimeout?.cancel();
        _reconnectTimer?.cancel();
        _ringTimeout?.cancel();
        if (_state != CallState.inCall) {
          setState(() => _state = CallState.inCall);
          _durationTimer ??= Timer.periodic(const Duration(seconds: 1), (_) {
            if (mounted) {
              setState(() => _duration += const Duration(seconds: 1));
            }
          });
          _rtc.startCallForegroundService();
          _scheduleHideControls();
        }
        break;
      case RTCPeerConnectionState.RTCPeerConnectionStateDisconnected:
      case RTCPeerConnectionState.RTCPeerConnectionStateFailed:
        if (_sfuFallbackActive) break;
        if (s == RTCPeerConnectionState.RTCPeerConnectionStateFailed &&
            !_sfuDisabledForCall &&
            !_sfuGaveUp &&
            VoiceFxService.instance.isSfuEnabled) {
          unawaited(_activateSfuRelay());
          break;
        }
        if (_state == CallState.inCall) {
          setState(() => _state = CallState.reconnecting);
          _reconnectTimer?.cancel();
          _reconnectTimer = Timer(const Duration(seconds: 25), () {
            if (_state == CallState.reconnecting && !_sfuFallbackActive) {
              _hangUp(reason: 'Bağlantı koptu');
            }
          });
        }
        break;
      default:
        break;
    }
  }

  /// Aramayı sonlandırır. Birden çok kez çağrılması güvenlidir.
  void _hangUp({bool remote = false, String reason = 'Arama sonlandı'}) {
    if (_hangingUp) return;
    _hangingUp = true;
    final wasRinging = _state == CallState.ringing;
    _cancelTimers();

    if (!remote) {
      if (widget.isIncoming && wasRinging) {
        CallSignalingService.instance.rejectCall(_callId);
      } else {
        CallSignalingService.instance.endCall(_callId);
      }
    }

    // Medyayı hemen bırak (kamera ışığı / mikrofon anında kapansın).
    _rtc.dispose();
    if (_sfuFallbackActive) {
      LiveKitBridgeService.instance.removeListener(_onSfuUpdated);
      unawaited(LiveKitBridgeService.instance.disconnect());
      _sfuFallbackActive = false;
    }

    if (mounted) {
      setState(() {
        _state = CallState.ended;
        _endReason = reason;
        _controlsVisible = true;
      });
    }
    Future.delayed(const Duration(milliseconds: 1400), () {
      if (mounted && Navigator.of(context).canPop()) {
        Navigator.of(context).pop();
      }
    });
  }

  // =====================================================================
  // KONTROLLER
  // =====================================================================

  void _toggleMic() {
    final next = !_rtc.isMicEnabled;
    _rtc.setMicEnabled(next);
    if (_sfuFallbackActive) {
      unawaited(LiveKitBridgeService.instance.setMicrophoneEnabled(next));
    }
    setState(() {});
  }

  Future<void> _toggleCamera() async {
    if (_busy) return;
    if (!_isLocalCameraOn &&
        !kIsWeb &&
        (Platform.isAndroid || Platform.isIOS)) {
      final cam = await Permission.camera.request();
      if (!cam.isGranted) {
        if (mounted) {
          showGhostToast(context, 'Kamera izni verilmedi',
              type: GhostToastType.warning);
        }
        return;
      }
    }
    setState(() => _busy = true);
    if (_sfuFallbackActive) {
      final next = !_sfuCameraOn;
      final ok = await LiveKitBridgeService.instance.setCameraEnabled(next);
      if (!mounted) return;
      setState(() {
        if (ok || !next) {
          _sfuCameraOn = next;
        }
        _busy = false;
      });
      if (!ok && next) {
        showGhostToast(context, 'Kamera açılamadı', type: GhostToastType.error);
      }
      _onSfuUpdated();
      return;
    }
    final next = !_rtc.isCameraEnabled;
    final ok = await _rtc.setCameraEnabled(next);
    if (!mounted) return;
    setState(() => _busy = false);
    if (!ok) {
      showGhostToast(context, 'Kamera açılamadı', type: GhostToastType.error);
    }
  }

  Future<void> _toggleScreenShare() async {
    if (_busy) return;
    if (_sfuFallbackActive) {
      setState(() => _busy = true);
      final next = !_sfuScreenSharing;
      final ok =
          await LiveKitBridgeService.instance.setScreenShareEnabled(next);
      if (!mounted) return;
      setState(() {
        if (ok || !next) {
          _sfuScreenSharing = next;
        }
        _busy = false;
      });
      if (!ok && next) {
        showGhostToast(context, 'Ekran paylaşımı başlatılamadı',
            type: GhostToastType.error);
      }
      _onSfuUpdated();
      return;
    }
    if (_rtc.isScreenSharing) {
      setState(() => _busy = true);
      await _rtc.stopScreenShare();
      if (mounted) setState(() => _busy = false);
      return;
    }
    if (_state != CallState.inCall) {
      showGhostToast(context, 'Ekran paylaşımı için arama bağlanmalı',
          type: GhostToastType.warning);
      return;
    }

    DesktopCapturerSource? source;
    if (WebRTCService.isDesktop) {
      final sources = await _rtc.getScreenSources();
      if (!mounted) return;
      if (sources.isNotEmpty) {
        source = await showScreenSourcePicker(context, sources);
        if (source == null) return; // kullanıcı vazgeçti
      }
    }

    setState(() => _busy = true);
    try {
      final started = await _rtc.startScreenShare(source: source);
      if (mounted && started) {
        showGhostToast(context, 'Ekranınız paylaşılıyor',
            type: GhostToastType.success);
      }
    } catch (e) {
      debugPrint('Ekran paylaşımı hatası: $e');
      if (mounted) {
        final msg = e is UnsupportedError || e is StateError
            ? (e is UnsupportedError ? e.message : (e as StateError).message)
            : 'Ekran paylaşımı başlatılamadı';
        showGhostToast(context, msg ?? 'Ekran paylaşımı başlatılamadı',
            type: GhostToastType.error);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _toggleSpeaker() async {
    setState(() => _speakerOn = !_speakerOn);
    if (_sfuFallbackActive) {
      await LiveKitBridgeService.instance.setSpeakerphoneOn(_speakerOn);
    } else {
      await _rtc.setSpeakerphoneOn(_speakerOn);
    }
  }

  Future<void> _switchCamera() async {
    if (_sfuFallbackActive) {
      await LiveKitBridgeService.instance.switchCamera();
    } else {
      await _rtc.switchCamera();
    }
    if (mounted) setState(() {});
  }

  void _scheduleHideControls() {
    _hideControlsTimer?.cancel();
    if (!_showRemoteVideo) return;
    _hideControlsTimer = Timer(const Duration(seconds: 5), () {
      if (mounted && _showRemoteVideo && _state == CallState.inCall) {
        setState(() => _controlsVisible = false);
      }
    });
  }

  void _onSurfaceTap() {
    setState(() => _controlsVisible = !_controlsVisible);
    if (_controlsVisible) _scheduleHideControls();
  }

  Future<void> _showDeviceSettings() async {
    final devices = await _rtc.enumerateDevices();
    if (!mounted) return;
    final inputs = devices.where((d) => d.kind == 'audioinput').toList();
    final outputs = devices.where((d) => d.kind == 'audiooutput').toList();
    final cams = devices.where((d) => d.kind == 'videoinput').toList();

    await showDialog(
      context: context,
      builder: (ctx) => _DeviceSettingsDialog(
        inputs: inputs,
        outputs: outputs,
        cameras: cams,
        onInput: (id) => _sfuFallbackActive
            ? LiveKitBridgeService.instance.selectAudioInput(id)
            : _rtc.selectAudioInput(id),
        onOutput: (id) => _sfuFallbackActive
            ? LiveKitBridgeService.instance.selectAudioOutput(id)
            : _rtc.selectAudioOutput(id),
        onCamera: (id) async {
          if (_sfuFallbackActive) {
            final ok =
                await LiveKitBridgeService.instance.setCameraEnabled(true);
            if (mounted && ok) setState(() => _sfuCameraOn = true);
            return ok;
          }
          return _rtc.setCameraEnabled(true, deviceId: id);
        },
      ),
    );
  }

  Future<bool> _confirmLeave() async {
    if (_state == CallState.ended) return true;
    final ok = await showGhostConfirm(
      context,
      title: 'Aramayı sonlandır?',
      message: '$_remoteName ile olan arama kapatılacak.',
      confirmLabel: 'Sonlandır',
      variant: GhostButtonVariant.danger,
    );
    if (ok) _hangUp();
    return false;
  }

  // =====================================================================
  // ARAYÜZ
  // =====================================================================

  bool get _remoteHasVideoTrack =>
      (!_sfuFallbackActive && _rtc.remoteVideoTrack != null) ||
      (_remoteRenderer.srcObject?.getVideoTracks().isNotEmpty ?? false);

  bool get _showRemoteVideo {
    if (_state != CallState.inCall && _state != CallState.reconnecting) {
      return false;
    }
    if (_sfuFallbackActive) {
      return _remoteHasVideoTrack ||
          LiveKitBridgeService.instance
                  .remoteVideoStreamOf(widget.remoteUser.uid) !=
              null;
    }
    if (!_remoteHasVideoTrack) return false;
    if (_rtc.remoteStateKnown) return _rtc.remoteState.showsVideo;
    if (_remoteRenderer.videoWidth > 0 && _remoteRenderer.videoHeight > 0) {
      return true;
    }
    return _isVideoCall; // durum bilgisi henüz gelmediyse arama tipine göre tahmin et
  }

  String get _statusText {
    switch (_state) {
      case CallState.ringing:
        return widget.isIncoming
            ? (_isVideoCall ? 'Görüntülü arama geliyor' : 'Sesli arama geliyor')
            : 'Aranıyor…';
      case CallState.connecting:
        return 'Bağlanıyor…';
      case CallState.inCall:
        return _formatDuration(_duration);
      case CallState.reconnecting:
        return 'Yeniden bağlanıyor…';
      case CallState.ended:
        return _endReason;
    }
  }

  String _formatDuration(Duration d) {
    final h = d.inHours;
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return h > 0 ? '$h:$m:$s' : '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final showVideo = _showRemoteVideo;
    return PopScope(
      canPop: _state == CallState.ended,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _confirmLeave();
      },
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.light,
        child: Scaffold(
          backgroundColor: const Color(0xFF07080B),
          body: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: showVideo ? _onSurfaceTap : null,
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (showVideo) _buildRemoteVideo() else _buildAudioBackdrop(),
                if (showVideo)
                  // Okunabilirlik için üst/alt karartma
                  IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            Colors.black
                                .withOpacity(_controlsVisible ? 0.55 : 0),
                            Colors.transparent,
                            Colors.transparent,
                            Colors.black
                                .withOpacity(_controlsVisible ? 0.6 : 0),
                          ],
                          stops: const [0, 0.22, 0.7, 1],
                        ),
                      ),
                    ),
                  ),
                SafeArea(
                  child: Column(
                    children: [
                      _AnimatedVisibility(
                        visible: _controlsVisible || !showVideo,
                        child: _buildTopBar(showVideo),
                      ),
                      Expanded(
                          child: showVideo
                              ? const SizedBox()
                              : _buildCallerInfo()),
                      if (_isLocalScreenSharing) _buildScreenShareBanner(),
                      _AnimatedVisibility(
                        visible: _controlsVisible || !showVideo,
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                          child:
                              _state == CallState.ringing && widget.isIncoming
                                  ? _buildIncomingActions()
                                  : _buildControlBar(),
                        ),
                      ),
                    ],
                  ),
                ),
                if (_isLocalCameraOn && _state != CallState.ended)
                  _buildLocalPreview(),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildRemoteVideo() {
    final screen = _sfuFallbackActive
        ? LiveKitBridgeService.instance
            .isRemoteScreenSharing(widget.remoteUser.uid)
        : _rtc.remoteState.screen;
    return Container(
      color: Colors.black,
      child: Stack(
        fit: StackFit.expand,
        children: [
          RTCVideoView(
            _remoteRenderer,
            objectFit: screen
                ? RTCVideoViewObjectFit.RTCVideoViewObjectFitContain
                : RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
          ),
          if (_isRemoteMuted)
            Positioned(
              left: 16,
              bottom: 120,
              child: _pill(
                  icon: Icons.mic_off_rounded, label: '$_remoteName sessizde'),
            ),
        ],
      ),
    );
  }

  Widget _buildAudioBackdrop() {
    final provider = ghostImageProvider(widget.remoteUser.profileImageUrl);
    return Stack(
      fit: StackFit.expand,
      children: [
        Container(
          decoration: BoxDecoration(
            gradient: RadialGradient(
              center: const Alignment(0, -0.35),
              radius: 1.1,
              colors: [
                AppColors.accent.withOpacity(0.22),
                const Color(0xFF07080B),
              ],
            ),
          ),
        ),
        if (provider != null)
          Opacity(
            opacity: 0.12,
            child: Image(
                image: provider,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => const SizedBox()),
          ),
      ],
    );
  }

  Widget _buildTopBar(bool overVideo) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 8, 16, 0),
      child: Row(
        children: [
          IconButton(
            tooltip: 'Geri',
            onPressed: _confirmLeave,
            icon: const Icon(Icons.keyboard_arrow_down_rounded,
                color: Colors.white, size: 28),
          ),
          const SizedBox(width: 4),
          if (overVideo) ...[
            GhostAvatar(
                imageUrl: widget.remoteUser.profileImageUrl,
                name: _remoteName,
                size: 36),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _remoteName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        color: Colors.white,
                        fontSize: 15,
                        fontWeight: FontWeight.w600),
                  ),
                  Text(
                    _statusText,
                    style: TextStyle(
                        color: Colors.white.withOpacity(0.75), fontSize: 12.5),
                  ),
                ],
              ),
            ),
          ] else
            const Spacer(),
          _buildE2EEIndicator(),
        ],
      ),
    );
  }

  Widget _buildE2EEIndicator() {
    final isFrameE2EE = _sfuFallbackActive
        ? LiveKitBridgeService.instance.isE2eeEnabled
        : WebRTCE2EEService.instance.isE2EEActive(_callId);
    final isConnected = _state == CallState.inCall;
    final label = _forceRelay
        ? (isFrameE2EE ? 'E2EE · IP Korumalı' : 'Şifreli · IP Korumalı')
        : (isFrameE2EE ? 'Uçtan Uca Şifreli' : 'Şifreli Arama');
    final color =
        isConnected ? const Color(0xFF4ADE80) : Colors.white.withOpacity(0.88);

    return GestureDetector(
      onTap: _showCallSecuritySheet,
      child: _pill(icon: Icons.lock_rounded, label: label, color: color),
    );
  }

  Future<void> _showCallSecuritySheet() async {
    final isFrameE2EE = _sfuFallbackActive
        ? LiveKitBridgeService.instance.isE2eeEnabled
        : WebRTCE2EEService.instance.isE2EEActive(_callId);
    String? safetyCode;
    if (E2EEService.instance.isReady && widget.remoteUser.uid.isNotEmpty) {
      try {
        final keyBytes = await E2EEService.instance.deriveCallKey(
          callId: _callId,
          peerUid: widget.remoteUser.uid,
        );
        if (keyBytes.length >= 6) {
          final hex = keyBytes
              .take(6)
              .map((b) => b.toRadixString(16).padLeft(2, '0').toUpperCase())
              .join();
          safetyCode =
              '${hex.substring(0, 4)} · ${hex.substring(4, 8)} · ${hex.substring(8, 12)}';
        }
      } catch (_) {}
    }
    if (!mounted) return;
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF14161D),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: const Row(
          children: [
            Icon(Icons.verified_user_rounded,
                color: Color(0xFF4ADE80), size: 22),
            SizedBox(width: 10),
            Text('Şifreli Arama',
                style: TextStyle(color: Colors.white, fontSize: 17)),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              isFrameE2EE
                  ? 'Ses ve görüntü akışı DTLS-SRTP + AES-256-GCM FrameCryptor ile uçtan uca şifrelenmektedir.'
                  : 'Ses ve görüntü akışı iki cihaz arasında zorunlu DTLS-SRTP (P2P) protokolü ile şifrelenmektedir.',
              style: TextStyle(
                  color: Colors.white.withOpacity(0.8), fontSize: 13.5),
            ),
            if (safetyCode != null) ...[
              const SizedBox(height: 16),
              Text(
                'Doğrulama Kodu (X25519)',
                style: TextStyle(
                    color: Colors.white.withOpacity(0.55),
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 6),
              Container(
                width: double.infinity,
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  color: Colors.white.withOpacity(0.06),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                      color: const Color(0xFF4ADE80).withOpacity(0.35)),
                ),
                child: Text(
                  safetyCode,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Color(0xFF4ADE80),
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.5,
                  ),
                ),
              ),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Tamam'),
          ),
        ],
      ),
    );
  }

  Widget _buildCallerInfo() {
    final ringing =
        _state == CallState.ringing || _state == CallState.connecting;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 200,
              height: 200,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  if (ringing)
                    AnimatedBuilder(
                      animation: _pulse,
                      builder: (_, __) => CustomPaint(
                        size: const Size(200, 200),
                        painter: _RipplePainter(_pulse.value, AppColors.accent),
                      ),
                    ),
                  Container(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                          color: Colors.white.withOpacity(0.12), width: 4),
                    ),
                    child: GhostAvatar(
                      imageUrl: widget.remoteUser.profileImageUrl,
                      name: _remoteName,
                      size: 120,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            Text(
              _remoteName,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 26,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.3,
              ),
            ),
            const SizedBox(height: 8),
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 200),
              child: Text(
                _statusText,
                key: ValueKey(
                    _state == CallState.inCall ? 'timer' : _statusText),
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: _state == CallState.ended
                      ? AppColors.errorColor.withOpacity(0.9)
                      : Colors.white.withOpacity(0.7),
                  fontSize: 15,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
            if (_isRemoteMuted && _state == CallState.inCall) ...[
              const SizedBox(height: 14),
              _pill(icon: Icons.mic_off_rounded, label: 'Mikrofonu kapalı'),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildScreenShareBanner() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
        decoration: BoxDecoration(
          color: AppColors.accent.withOpacity(0.18),
          borderRadius: BorderRadius.circular(AppRadius.pill),
          border: Border.all(color: AppColors.accent.withOpacity(0.4)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.screen_share_rounded,
                color: Colors.white, size: 18),
            const SizedBox(width: 8),
            const Flexible(
              child: Text(
                'Ekranınızı paylaşıyorsunuz',
                style: TextStyle(
                    color: Colors.white,
                    fontSize: 13,
                    fontWeight: FontWeight.w600),
              ),
            ),
            const SizedBox(width: 10),
            TextButton(
              style: TextButton.styleFrom(
                backgroundColor: Colors.white,
                foregroundColor: Colors.black,
                minimumSize: const Size(0, 30),
                padding: const EdgeInsets.symmetric(horizontal: 12),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(AppRadius.pill)),
              ),
              onPressed: _busy ? null : _toggleScreenShare,
              child: const Text('Durdur',
                  style:
                      TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildIncomingActions() {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      children: [
        _CallActionButton(
          icon: Icons.call_end_rounded,
          label: 'Reddet',
          color: AppColors.errorColor,
          size: 68,
          onTap: () => _hangUp(reason: 'Arama reddedildi'),
        ),
        if (_isVideoCall)
          _CallActionButton(
            icon: Icons.call_rounded,
            label: 'Sesli yanıtla',
            color: Colors.white.withOpacity(0.16),
            size: 68,
            onTap: () => _accept(withVideo: false),
          ),
        _CallActionButton(
          icon: _isVideoCall ? Icons.videocam_rounded : Icons.call_rounded,
          label: 'Kabul et',
          color: AppColors.successColor,
          size: 68,
          onTap: () => _accept(),
        ),
      ],
    );
  }

  Widget _buildControlBar() {
    final ended = _state == CallState.ended;
    final mobile = WebRTCService.isMobile;
    final buttons = <Widget>[
      _ControlButton(
        icon: _rtc.isMicEnabled ? Icons.mic_rounded : Icons.mic_off_rounded,
        tooltip: _rtc.isMicEnabled ? 'Sesi kapat' : 'Sesi aç',
        active: !_rtc.isMicEnabled,
        activeColor: Colors.white,
        onTap: ended ? null : _toggleMic,
      ),
      _ControlButton(
        icon: _isLocalCameraOn
            ? Icons.videocam_rounded
            : Icons.videocam_off_rounded,
        tooltip: _isLocalCameraOn ? 'Kamerayı kapat' : 'Kamerayı aç',
        active: _isLocalCameraOn,
        onTap: ended || _busy ? null : _toggleCamera,
      ),
      if (WebRTCService.screenShareSupported)
        _ControlButton(
          icon: _isLocalScreenSharing
              ? Icons.stop_screen_share_rounded
              : Icons.screen_share_rounded,
          tooltip: _isLocalScreenSharing ? 'Paylaşımı durdur' : 'Ekran paylaş',
          active: _isLocalScreenSharing,
          onTap: ended || _busy ? null : _toggleScreenShare,
        ),
      if (mobile && _isLocalCameraOn)
        _ControlButton(
          icon: Icons.cameraswitch_rounded,
          tooltip: 'Kamerayı çevir',
          onTap: ended ? null : _switchCamera,
        ),
      if (mobile)
        _ControlButton(
          icon: _speakerOn
              ? Icons.volume_up_rounded
              : Icons.phone_in_talk_rounded,
          tooltip: _speakerOn ? 'Hoparlör' : 'Ahize',
          active: _speakerOn,
          onTap: ended ? null : _toggleSpeaker,
        )
      else
        _ControlButton(
          icon: Icons.tune_rounded,
          tooltip: 'Cihaz ayarları',
          onTap: ended ? null : _showDeviceSettings,
        ),
      _ControlButton(
        icon: Icons.call_end_rounded,
        tooltip: 'Aramayı bitir',
        background: AppColors.errorColor,
        wide: true,
        onTap: ended ? null : () => _hangUp(),
      ),
    ];

    return Center(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
        decoration: BoxDecoration(
          color: const Color(0xFF15161C).withOpacity(0.92),
          borderRadius: BorderRadius.circular(AppRadius.pill),
          border: Border.all(color: Colors.white.withOpacity(0.08)),
          boxShadow: [
            BoxShadow(
                color: Colors.black.withOpacity(0.35),
                blurRadius: 24,
                offset: const Offset(0, 8))
          ],
        ),
        child: Wrap(
          spacing: 8,
          runSpacing: 8,
          alignment: WrapAlignment.center,
          children: buttons,
        ),
      ),
    );
  }

  Widget _buildLocalPreview() {
    final size = MediaQuery.sizeOf(context);
    final mobile = size.width < 700;
    final w = mobile ? 108.0 : 240.0;
    final h = mobile ? 160.0 : 135.0;
    final pad = MediaQuery.paddingOf(context);
    final maxX = size.width - w - 12;
    final maxY = size.height - h - 12 - pad.bottom;
    final minY = 12 + pad.top + 56;
    _pipOffset ??= Offset(maxX, minY);
    final off = Offset(
        _pipOffset!.dx.clamp(12, maxX), _pipOffset!.dy.clamp(minY, maxY));

    return Positioned(
      left: off.dx,
      top: off.dy,
      child: GestureDetector(
        onPanUpdate: (d) => setState(() => _pipOffset = off + d.delta),
        onDoubleTap: () {
          setState(() => _mirrorLocal = !_mirrorLocal);
          showGhostToast(
            context,
            _mirrorLocal ? 'Ayna modu açık' : 'Ayna modu kapalı (doğal yön)',
            duration: const Duration(seconds: 1),
          );
        },
        child: Container(
          width: w,
          height: h,
          decoration: BoxDecoration(
            color: const Color(0xFF15161C),
            borderRadius: BorderRadius.circular(AppRadius.lg),
            border: Border.all(color: Colors.white.withOpacity(0.15)),
            boxShadow: [
              BoxShadow(color: Colors.black.withOpacity(0.4), blurRadius: 16)
            ],
          ),
          clipBehavior: Clip.antiAlias,
          child: Stack(
            fit: StackFit.expand,
            children: [
              RTCVideoView(
                _localRenderer,
                // Arka kamera ve ekran paylaşımı aynalanmaz (yazılar ters
                // görünmesin); masaüstü web kamerası her zaman ön kameradır.
                mirror: WebRTCService.shouldMirrorLocal(
                  userPrefersMirror: _mirrorLocal,
                  frontCamera: _sfuFallbackActive
                      ? LiveKitBridgeService.instance.isLocalCameraFront
                      : _rtc.isFrontCamera,
                  screenSharing: _isLocalScreenSharing,
                ),
                objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
              ),
              Positioned(
                top: 4,
                right: 4,
                child: GestureDetector(
                  onTap: () {
                    setState(() => _mirrorLocal = !_mirrorLocal);
                    showGhostToast(
                      context,
                      _mirrorLocal
                          ? 'Ayna modu açık'
                          : 'Ayna modu kapalı (doğal yön)',
                      duration: const Duration(seconds: 1),
                    );
                  },
                  child: Container(
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      color: Colors.black.withOpacity(0.55),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      Icons.flip_rounded,
                      size: 13,
                      color: _mirrorLocal ? AppColors.accent : Colors.white70,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _pill({required IconData icon, required String label, Color? color}) {
    final iconColor = color ?? Colors.white.withOpacity(0.85);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.black.withOpacity(0.35),
        borderRadius: BorderRadius.circular(AppRadius.pill),
        border: Border.all(color: Colors.white.withOpacity(0.1)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: iconColor),
          const SizedBox(width: 6),
          Text(label,
              style: TextStyle(
                  color: iconColor, fontSize: 12, fontWeight: FontWeight.w500)),
        ],
      ),
    );
  }
}

// =====================================================================
// YARDIMCI BİLEŞENLER
// =====================================================================

class _AnimatedVisibility extends StatelessWidget {
  final bool visible;
  final Widget child;
  const _AnimatedVisibility({required this.visible, required this.child});

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      ignoring: !visible,
      child: AnimatedOpacity(
        opacity: visible ? 1 : 0,
        duration: const Duration(milliseconds: 220),
        child: child,
      ),
    );
  }
}

class _ControlButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;
  final bool active;
  final Color? activeColor;
  final Color? background;
  final bool wide;

  const _ControlButton({
    required this.icon,
    required this.tooltip,
    this.onTap,
    this.active = false,
    this.activeColor,
    this.background,
    this.wide = false,
  });

  @override
  Widget build(BuildContext context) {
    final bg = background ??
        (active
            ? (activeColor ?? Colors.white)
            : Colors.white.withOpacity(0.08));
    final fg = background != null
        ? Colors.white
        : (active ? Colors.black : Colors.white);
    return Tooltip(
      message: tooltip,
      child: Opacity(
        opacity: onTap == null ? 0.45 : 1,
        child: Material(
          color: bg,
          shape: wide
              ? RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(AppRadius.pill))
              : const CircleBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: SizedBox(
              width: wide ? 72 : 52,
              height: 52,
              child: Icon(icon, color: fg, size: 24),
            ),
          ),
        ),
      ),
    );
  }
}

class _CallActionButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  final double size;
  final VoidCallback onTap;

  const _CallActionButton({
    required this.icon,
    required this.label,
    required this.color,
    required this.size,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Material(
          color: color,
          shape: const CircleBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: SizedBox(
                width: size,
                height: size,
                child: Icon(icon, color: Colors.white, size: 30)),
          ),
        ),
        const SizedBox(height: 10),
        Text(label,
            style: TextStyle(
                color: Colors.white.withOpacity(0.8),
                fontSize: 13,
                fontWeight: FontWeight.w500)),
      ],
    );
  }
}

class _RipplePainter extends CustomPainter {
  final double t;
  final Color color;
  _RipplePainter(this.t, this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    for (var i = 0; i < 3; i++) {
      final p = (t + i / 3) % 1.0;
      final radius = 64 + p * 36;
      final paint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = color.withOpacity((1 - p) * 0.45);
      canvas.drawCircle(center, radius, paint);
    }
  }

  @override
  bool shouldRepaint(_RipplePainter old) => old.t != t;
}

class _DeviceSettingsDialog extends StatefulWidget {
  final List<MediaDeviceInfo> inputs;
  final List<MediaDeviceInfo> outputs;
  final List<MediaDeviceInfo> cameras;
  final Future<void> Function(String) onInput;
  final Future<void> Function(String) onOutput;
  final Future<bool> Function(String) onCamera;

  const _DeviceSettingsDialog({
    required this.inputs,
    required this.outputs,
    required this.cameras,
    required this.onInput,
    required this.onOutput,
    required this.onCamera,
  });

  @override
  State<_DeviceSettingsDialog> createState() => _DeviceSettingsDialogState();
}

class _DeviceSettingsDialogState extends State<_DeviceSettingsDialog> {
  String? _input;
  String? _output;
  String? _camera;

  Widget _section(
    String title,
    IconData icon,
    List<MediaDeviceInfo> devices,
    String? selected,
    void Function(String) onSelect,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        GhostSectionHeader(
            title: title, padding: const EdgeInsets.fromLTRB(4, 12, 4, 6)),
        if (devices.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
            child: Text('Cihaz bulunamadı',
                style: TextStyle(color: AppColors.textMuted, fontSize: 13)),
          )
        else
          ...devices.map((d) => GhostListTile(
                dense: true,
                icon: icon,
                title: d.label.isEmpty ? 'Varsayılan cihaz' : d.label,
                selected: selected == d.deviceId,
                trailing: selected == d.deviceId
                    ? Icon(Icons.check_rounded,
                        color: AppColors.accent, size: 18)
                    : null,
                onTap: () => onSelect(d.deviceId),
              )),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Ses ve görüntü'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _section('Mikrofon', Icons.mic_rounded, widget.inputs, _input,
                  (id) {
                setState(() => _input = id);
                widget.onInput(id);
              }),
              _section(
                  'Hoparlör', Icons.volume_up_rounded, widget.outputs, _output,
                  (id) {
                setState(() => _output = id);
                widget.onOutput(id);
              }),
              _section(
                  'Kamera', Icons.videocam_rounded, widget.cameras, _camera,
                  (id) {
                setState(() => _camera = id);
                widget.onCamera(id);
              }),
            ],
          ),
        ),
      ),
      actions: [
        GhostButton(
            label: 'Tamam',
            compact: true,
            onPressed: () => Navigator.pop(context)),
      ],
    );
  }
}
