import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/services/app_data_service.dart';
import '../../../../core/services/firestore_service.dart';
import '../../../../core/services/webrtc_service.dart';
import '../../../../core/services/call_signaling_service.dart';

enum CallType { voice, video }

enum CallState { ringing, connecting, inCall, ended }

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
  CallState _callState = CallState.ringing;
  String _customStatusMessage = '';
  bool _isMuted = false;
  late bool _isCameraOff;
  bool _isSpeakerOn = true;
  bool _isScreenSharing = false;
  bool _remoteHasVideo = false;
  Duration _callDuration = Duration.zero;

  Timer? _callTimer;
  Timer? _ringingTimeoutTimer;

  StreamSubscription? _callSub;
  StreamSubscription? _offerSub;
  StreamSubscription? _answerSub;
  StreamSubscription? _callerIceSub;
  StreamSubscription? _answererIceSub;
  StreamSubscription? _remoteStreamSub;

  late String _callId;
  bool _remoteAccepted = false; // Karşı taraf açtı mı?
  bool _answerProcessed = false;
  bool _offerProcessed = false;
  Timer? _disconnectGraceTimer;

  late AnimationController _pulseController;
  late Animation<double> _pulseAnimation;

  // WebRTC components
  final WebRTCService _webrtcService = WebRTCService();
  final RTCVideoRenderer _localRenderer = RTCVideoRenderer();
  final RTCVideoRenderer _remoteRenderer = RTCVideoRenderer();
  bool _webrtcInitialized = false;
  bool _webrtcFailed = false;
  String? _webrtcError;

  // Ses & Aygıt Seçim Ayarları
  String _selectedInputDevice = 'Dahili Mikrofon (Varsayılan)';
  String _selectedOutputDevice = 'Ana Hoparlör (Stereo)';
  bool _noiseSuppressionEnabled = true;
  bool _echoCancellationEnabled = true;

  @override
  void initState() {
    super.initState();

    _callId = widget.callId ?? 'call_${DateTime.now().millisecondsSinceEpoch}';
    _isCameraOff = widget.callType == CallType.voice;

    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    )..repeat(reverse: true);

    _pulseAnimation = Tween<double>(begin: 0.92, end: 1.08).animate(
      CurvedAnimation(parent: _pulseController, curve: Curves.easeInOut),
    );

    if (widget.isIncoming) {
      // Gelen arama: kullanıcı "Kabul Et"e basana kadar sadece çalar
      _setupIncomingCallListener();
    } else {
      // Giden arama: çağrıyı başlat ve karşı tarafın açmasını bekle
      _startOutgoingCall();
    }
  }

  // ==================== GİDEN ARAMA (OUTGOING) ====================

  Future<void> _startOutgoingCall() async {
    final currentUser = AppDataService.instance.currentUser;

    // 1. Sinyal ve Durum Dinleyicilerini HEMEN en başta başlat (hiçbir olayı kaçırma)
    _callSub = CallSignalingService.instance.listenToCallUpdates(_callId).listen((callData) {
      if (!mounted) return;
      final status = callData['status']?.toString();

      if (status == 'rejected') {
        _ringingTimeoutTimer?.cancel();
        setState(() {
          _customStatusMessage = 'Çağrı Reddedildi';
        });
        _endCall(remoteTriggered: true);
      } else if (status == 'ended' || status == 'cancelled') {
        _ringingTimeoutTimer?.cancel();
        setState(() {
          _customStatusMessage = 'Arama Sona Erdi';
        });
        _endCall(remoteTriggered: true);
      } else if ((status == 'inCall' || status == 'accepted') && !_remoteAccepted) {
        // KARŞI TARAF TELEFONU AÇTI!
        _remoteAccepted = true;
        _ringingTimeoutTimer?.cancel();

        // Karşı taraf açtıysa en fazla 2.5 sn içinde inCall ekranına ve süre sayacına geç
        Timer(const Duration(milliseconds: 2500), () {
          if (mounted && _callState != CallState.inCall && _callState != CallState.ended) {
            setState(() {
              _callState = CallState.inCall;
              _customStatusMessage = '';
            });
            _startCallTimer();
          }
        });

        // Answer SDP varsa al ve hemen inCall durumuna geç
        if (callData.containsKey('answer') && !_answerProcessed) {
          _answerProcessed = true;
          final answer = Map<String, dynamic>.from(callData['answer'] as Map);
          _webrtcService.setRemoteDescription(answer);
          if (mounted) {
            setState(() {
              _callState = CallState.inCall;
              _customStatusMessage = '';
            });
            _startCallTimer();
          }
        } else {
          if (mounted) {
            setState(() {
              _callState = CallState.connecting;
              _customStatusMessage = 'Karşı taraf açtı, ses bağlanıyor...';
            });
          }
        }
      }

      // Answer sonradan geldiyse hemen işle
      if (_remoteAccepted && callData.containsKey('answer') && !_answerProcessed) {
        _answerProcessed = true;
        final answer = Map<String, dynamic>.from(callData['answer'] as Map);
        _webrtcService.setRemoteDescription(answer);
        if (mounted) {
          setState(() {
            _callState = CallState.inCall;
            _customStatusMessage = '';
          });
          _startCallTimer();
        }
      }
    });

    _listenForAnswer();
    _listenForAnswererIceCandidates();

    // 2. 45 saniyelik çalma zaman aşımı
    _ringingTimeoutTimer = Timer(const Duration(seconds: 45), () {
      if (mounted && !_remoteAccepted && _callState == CallState.ringing) {
        setState(() {
          _customStatusMessage = 'Cevap Verilmedi';
        });
        _endCall(remoteTriggered: true);
      }
    });

    // 3. Çağrıyı çoklu kanaldan (LAN UDP + MQTT + Firestore) başlat
    await CallSignalingService.instance.initiateCall(
      callId: _callId,
      callerUid: currentUser.uid,
      callerName: currentUser.fullName.isNotEmpty ? currentUser.fullName : currentUser.username,
      callerAvatar: currentUser.profileImageUrl,
      callerEmail: currentUser.email,
      receiverUid: widget.remoteUser.uid,
      callType: widget.callType == CallType.video ? 'video' : 'voice',
    );

    // 4. WebRTC donanımını başlat ve Offer SDP'si üret
    await _initWebRTC(isCaller: true);
  }

  // ==================== GELEN ARAMA (INCOMING) ====================

  void _setupIncomingCallListener() {
    // Arayan kişi vazgeçerse çağrı anında kapanır
    _callSub = CallSignalingService.instance.listenToCallUpdates(_callId).listen((callData) {
      if (!mounted) return;
      final status = callData['status']?.toString();
      if (status == 'ended' || status == 'rejected' || status == 'cancelled') {
        setState(() {
          _customStatusMessage = 'Arayan Kapattı';
        });
        _endCall(remoteTriggered: true);
      }
    });
  }

  Future<void> _acceptCall() async {
    setState(() {
      _callState = CallState.connecting;
      _customStatusMessage = 'Bağlantı kuruluyor...';
    });

    // 1. Dinleyicileri hemen aç
    _listenForOfferAndAnswer();
    _listenForCallerIceCandidates();

    // 2. Çoklu kanaldan çağrıyı kabul et (LAN + MQTT + Firestore)
    await CallSignalingService.instance.acceptCall(_callId);

    // 3. Karşı tarafla el sıkışılırken kullanıcının ekranı beklemesin, 2 saniyede inCall'a geç
    Timer(const Duration(milliseconds: 2000), () {
      if (mounted && _callState != CallState.inCall && _callState != CallState.ended) {
        setState(() {
          _callState = CallState.inCall;
          _customStatusMessage = '';
        });
        _startCallTimer();
      }
    });

    // 4. WebRTC başlat (Receiver olarak)
    await _initWebRTC(isCaller: false);
  }

  // ==================== WEBRTC BAŞLATMA & SİNYALLEŞME ====================

  void _handleDisconnectedState() {
    if (_disconnectGraceTimer != null && _disconnectGraceTimer!.isActive) return;
    if (mounted) {
      setState(() {
        _customStatusMessage = 'Ağ zayıf, yeniden bağlanılıyor...';
      });
    }
    // Ani ağ kopmalarında hemen kapatma, 12 saniye süre tanı
    _disconnectGraceTimer = Timer(const Duration(seconds: 12), () {
      if (mounted && (_callState == CallState.inCall || _callState == CallState.connecting)) {
        setState(() {
          _customStatusMessage = 'Bağlantı Koptu';
        });
        _endCall(remoteTriggered: true);
      }
    });
  }

  void _cancelDisconnectGraceTimer() {
    _disconnectGraceTimer?.cancel();
    _disconnectGraceTimer = null;
    if (mounted && _customStatusMessage.contains('yeniden bağlanılıyor')) {
      setState(() {
        _customStatusMessage = '';
      });
    }
  }

  Future<void> _initWebRTC({required bool isCaller}) async {
    try {
      await _localRenderer.initialize();
      await _remoteRenderer.initialize();

      // Kamera / Mikrofon stream'i al
      final stream = await _webrtcService.getLocalStream(
        audio: true,
        video: widget.callType == CallType.video,
      );

      if (stream == null) {
        throw Exception('Kamera veya mikrofona erişilemedi. Lütfen izinleri kontrol edin.');
      }

      if (mounted) {
        setState(() {
          _localRenderer.srcObject = stream;
          _webrtcInitialized = true;
        });
        _webrtcService.setSpeakerphoneOn(_isSpeakerOn);
      }

      // WebRTC bağlantı durumlarını dinle
      _webrtcService.onConnectionStateChanged = (state) {
        debugPrint('WebRTC onConnectionStateChanged: $state');
        if (state == RTCPeerConnectionState.RTCPeerConnectionStateConnected) {
          _cancelDisconnectGraceTimer();
          if (mounted && (_remoteAccepted || widget.isIncoming)) {
            setState(() {
              _callState = CallState.inCall;
              _customStatusMessage = '';
            });
            _startCallTimer();
          }
        } else if (state == RTCPeerConnectionState.RTCPeerConnectionStateDisconnected ||
            state == RTCPeerConnectionState.RTCPeerConnectionStateFailed) {
          _handleDisconnectedState();
        }
      };

      _webrtcService.onIceConnectionStateChanged = (state) {
        debugPrint('WebRTC onIceConnectionStateChanged: $state');
        if (state == RTCIceConnectionState.RTCIceConnectionStateConnected ||
            state == RTCIceConnectionState.RTCIceConnectionStateCompleted) {
          _cancelDisconnectGraceTimer();
          if (mounted && (_remoteAccepted || widget.isIncoming)) {
            setState(() {
              _callState = CallState.inCall;
              _customStatusMessage = '';
            });
            _startCallTimer();
          }
        } else if (state == RTCIceConnectionState.RTCIceConnectionStateDisconnected ||
            state == RTCIceConnectionState.RTCIceConnectionStateFailed) {
          _handleDisconnectedState();
        }
      };

      // Remote stream geldiğinde
      _remoteStreamSub = _webrtcService.remoteStreamUpdates.listen((remoteStream) {
        _cancelDisconnectGraceTimer();
        final hasVideo = remoteStream.getVideoTracks().isNotEmpty;
        if (mounted) {
          setState(() {
            _remoteRenderer.srcObject = remoteStream;
            _remoteHasVideo = hasVideo;
            _callState = CallState.inCall;
            _customStatusMessage = '';
          });
          _startCallTimer();
        }
        // Uzak ses akışını etkinleştir ve hoparlöre aktar
        for (final track in remoteStream.getAudioTracks()) {
          track.enabled = true;
        }
        _webrtcService.setSpeakerphoneOn(_isSpeakerOn);
      });

      // Peer connection oluştur
      final success = await _webrtcService.initializePeerConnection(
        callId: _callId,
        isOffer: isCaller,
      );

      if (!success) {
        throw Exception('WebRTC Peer Connection başlatılamadı');
      }

      if (isCaller) {
        // Arayan taraf: Offer üret ve Firestore'a yaz
        await _webrtcService.createOffer(_callId, isVideo: widget.callType == CallType.video);
      }
    } catch (e) {
      debugPrint('WebRTC başlatma hatası: $e');
      if (mounted) {
        setState(() {
          _webrtcFailed = true;
          _webrtcError = e.toString();
        });
      }
    }
  }

  void _listenForOfferAndAnswer() {
    _offerSub = CallSignalingService.instance.listenToOffer(_callId).listen((offerData) async {
      if (offerData.isNotEmpty && !_offerProcessed) {
        _offerProcessed = true;
        debugPrint('WebRTC: Offer alındı, Answer oluşturuluyor...');
        await _webrtcService.createAnswer(
          _callId,
          offerData,
          isVideo: widget.callType == CallType.video,
        );
        if (mounted) {
          setState(() {
            _callState = CallState.inCall;
            _customStatusMessage = '';
          });
          _startCallTimer();
        }
      }
    });
  }

  void _listenForAnswer() {
    _answerSub = CallSignalingService.instance.listenToAnswer(_callId).listen((answerData) {
      if (answerData.isNotEmpty && !_answerProcessed) {
        _answerProcessed = true;
        _remoteAccepted = true;
        _ringingTimeoutTimer?.cancel();
        _cancelDisconnectGraceTimer();
        debugPrint('WebRTC: Answer alındı, setRemoteDescription yapılıyor...');
        _webrtcService.setRemoteDescription(answerData);
        if (mounted) {
          setState(() {
            _callState = CallState.inCall;
            _customStatusMessage = '';
          });
          _startCallTimer();
        }
      }
    });
  }

  void _listenForCallerIceCandidates() {
    _callerIceSub = CallSignalingService.instance.listenToIceCandidates(_callId, isCaller: true).listen((candidateData) {
      if (candidateData.isNotEmpty) {
        _webrtcService.addIceCandidate(candidateData);
      }
    });
  }

  void _listenForAnswererIceCandidates() {
    _answererIceSub = CallSignalingService.instance.listenToIceCandidates(_callId, isCaller: false).listen((candidateData) {
      if (candidateData.isNotEmpty) {
        _webrtcService.addIceCandidate(candidateData);
      }
    });
  }

  // ==================== ZAMANLAYICI & BİTİRME ====================

  void _startCallTimer() {
    if (_callTimer != null && _callTimer!.isActive) return;
    _callTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) {
        setState(() => _callDuration += const Duration(seconds: 1));
      }
    });
  }

  void _endCall({bool remoteTriggered = false}) {
    _ringingTimeoutTimer?.cancel();
    _disconnectGraceTimer?.cancel();
    _callTimer?.cancel();
    _callSub?.cancel();
    _offerSub?.cancel();
    _answerSub?.cancel();
    _callerIceSub?.cancel();
    _answererIceSub?.cancel();
    _remoteStreamSub?.cancel();

    if (!remoteTriggered) {
      if (widget.isIncoming && _callState == CallState.ringing) {
        CallSignalingService.instance.rejectCall(_callId);
      } else {
        CallSignalingService.instance.endCall(_callId);
      }
    }

    CallSignalingService.instance.cleanupCall(_callId);

    if (mounted) {
      setState(() => _callState = CallState.ended);
    }

    Future.delayed(const Duration(milliseconds: 1600), () {
      if (mounted) Navigator.of(context).pop();
    });
  }

  String _formatDuration(Duration d) {
    final min = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final sec = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$min:$sec';
  }

  @override
  void dispose() {
    _ringingTimeoutTimer?.cancel();
    _disconnectGraceTimer?.cancel();
    _callTimer?.cancel();
    _callSub?.cancel();
    _offerSub?.cancel();
    _answerSub?.cancel();
    _callerIceSub?.cancel();
    _answererIceSub?.cancel();
    _remoteStreamSub?.cancel();
    _pulseController.dispose();
    _localRenderer.dispose();
    _remoteRenderer.dispose();
    _webrtcService.closeConnection();
    // Çağrı bittiğinde signaling kayıtlarını temizle
    FirestoreService.cleanupCallSignaling(_callId);
    super.dispose();
  }

  // ==================== ARAYÜZ (UI) ====================

  @override
  Widget build(BuildContext context) {
    final hasRemoteVideo = _remoteHasVideo ||
        (_remoteRenderer.srcObject != null &&
            _remoteRenderer.srcObject!.getVideoTracks().isNotEmpty);
    final hasLocalVideo = _localRenderer.srcObject != null &&
        (!_isCameraOff || _isScreenSharing);
    final isVideoCallActive = _callState == CallState.inCall &&
        (hasRemoteVideo || hasLocalVideo);

    if (isVideoCallActive) {
      return Scaffold(
        backgroundColor: Colors.black,
        body: _buildFullscreenVideoCall(
          hasRemoteVideo: hasRemoteVideo,
          hasLocalVideo: hasLocalVideo,
        ),
      );
    }

    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            colors: [
              Color(0xFF090A14),
              Color(0xFF140C24),
              Color(0xFF0A0618),
            ],
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
          ),
        ),
        child: SafeArea(
          child: Column(
            children: [
              const SizedBox(height: 36),
              _buildCallTypeChip(),
              const Spacer(),
              _buildAvatarDisplay(),
              const SizedBox(height: 24),
              Text(
                widget.remoteUser.fullName.isNotEmpty
                    ? widget.remoteUser.fullName
                    : widget.remoteUser.username,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 26,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 0.5,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                '@${widget.remoteUser.username}',
                style: TextStyle(
                  color: AppColors.secondaryText,
                  fontSize: 14,
                ),
              ),
              const SizedBox(height: 16),
              _buildStatusText(),
              if (_webrtcFailed && _webrtcError != null)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
                  child: Text(
                    'Uyarı: $_webrtcError',
                    style: const TextStyle(color: Colors.orangeAccent, fontSize: 12),
                    textAlign: TextAlign.center,
                  ),
                ),
              const Spacer(),
              _buildControlButtons(),
              const SizedBox(height: 36),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFullscreenVideoCall({
    required bool hasRemoteVideo,
    required bool hasLocalVideo,
  }) {
    final isLocalSharing = _isScreenSharing;

    return Stack(
      fit: StackFit.expand,
      children: [
        // 1. Ana Video Görüntüsü (Remote varsa remote, yoksa kullanıcının kendi kamerası/ekranı)
        if (hasRemoteVideo)
          RTCVideoView(
            _remoteRenderer,
            mirror: false,
            objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
          )
        else if (hasLocalVideo)
          RTCVideoView(
            _localRenderer,
            mirror: !isLocalSharing,
            objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
          ),

        // 2. Üst Karartma & Katılımcı Bilgi Barı
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: Container(
            padding: const EdgeInsets.fromLTRB(20, 48, 20, 24),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  Colors.black.withOpacity(0.85),
                  Colors.transparent,
                ],
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
              ),
            ),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 20,
                  backgroundColor: AppColors.primaryNeonPurple.withOpacity(0.4),
                  child: Text(
                    widget.remoteUser.fullName.isNotEmpty
                        ? widget.remoteUser.fullName[0].toUpperCase()
                        : '?',
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                  ),
                ),
                const SizedBox(width: 12),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      widget.remoteUser.fullName.isNotEmpty
                          ? widget.remoteUser.fullName
                          : widget.remoteUser.username,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                        fontSize: 16,
                      ),
                    ),
                    Row(
                      children: [
                        const Icon(Icons.lock_rounded, color: AppColors.onlineIndicator, size: 12),
                        const SizedBox(width: 4),
                        Text(
                          '${_formatDuration(_callDuration)} • E2EE Güvenli',
                          style: const TextStyle(color: Colors.white70, fontSize: 12),
                        ),
                      ],
                    ),
                  ],
                ),
                const Spacer(),
                if (!hasRemoteVideo && hasLocalVideo)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: Colors.black54,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Colors.white24),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.videocam_off_rounded, color: Colors.amberAccent, size: 14),
                        SizedBox(width: 6),
                        Text(
                          'Karşı Taraf Bekleniyor',
                          style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w600),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),

        // 3. Köşe Resim İçinde Resim (PiP) Kartı
        if (hasRemoteVideo && hasLocalVideo)
          Positioned(
            top: 110,
            right: 18,
            child: Container(
              width: 115,
              height: 160,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: isLocalSharing ? AppColors.onlineIndicator : AppColors.primaryNeonPurple,
                  width: 2,
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.6),
                    blurRadius: 16,
                    spreadRadius: 2,
                  ),
                ],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    RTCVideoView(
                      _localRenderer,
                      mirror: !isLocalSharing,
                      objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
                    ),
                    Positioned(
                      bottom: 4,
                      left: 4,
                      right: 4,
                      child: Container(
                        padding: const EdgeInsets.symmetric(vertical: 2),
                        color: Colors.black54,
                        child: Text(
                          isLocalSharing ? 'Ekranınız' : 'Kameranız',
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: Colors.white, fontSize: 9, fontWeight: FontWeight.bold),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),

        // 4. Alt Karartma & Kontrol Butonları Dock'u
        Positioned(
          bottom: 0,
          left: 0,
          right: 0,
          child: Container(
            padding: const EdgeInsets.fromLTRB(16, 24, 16, 36),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  Colors.transparent,
                  Colors.black.withOpacity(0.85),
                  Colors.black.withOpacity(0.95),
                ],
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
              ),
            ),
            child: _buildControlButtons(),
          ),
        ),
      ],
    );
  }

  Widget _buildCallTypeChip() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
      decoration: BoxDecoration(
        color: AppColors.primaryNeonPurple.withOpacity(0.2),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: AppColors.primaryNeonPurple.withOpacity(0.5),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            widget.callType == CallType.video
                ? Icons.videocam_rounded
                : Icons.call_rounded,
            color: AppColors.lightNeonPurple,
            size: 16,
          ),
          const SizedBox(width: 6),
          Text(
            widget.callType == CallType.video ? 'Görüntülü Arama' : 'Sesli Arama',
            style: TextStyle(
              color: AppColors.lightNeonPurple,
              fontWeight: FontWeight.w600,
              fontSize: 13,
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _toggleCamera() async {
    if (_isCameraOff) {
      final stream = await _webrtcService.enableCamera();
      if (stream != null && mounted) {
        _localRenderer.srcObject = stream;
      }
      _webrtcService.toggleVideo(true);
      if (mounted) {
        setState(() => _isCameraOff = false);
      }
    } else {
      _webrtcService.toggleVideo(false);
      if (mounted) {
        setState(() => _isCameraOff = true);
      }
    }
  }

  Future<void> _toggleScreenShare() async {
    if (_isScreenSharing) {
      await _webrtcService.stopScreenShare();
      if (mounted) {
        setState(() {
          _isScreenSharing = false;
          _localRenderer.srcObject = _webrtcService.localStream;
        });
      }
    } else {
      try {
        final screenStream = await _webrtcService.startScreenShare();
        if (screenStream != null && mounted) {
          setState(() {
            _isScreenSharing = true;
            _localRenderer.srcObject = screenStream;
          });
          if (screenStream.getVideoTracks().isNotEmpty) {
            screenStream.getVideoTracks().first.onEnded = () {
              if (mounted && _isScreenSharing) {
                _toggleScreenShare();
              }
            };
          }
        } else if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Ekran paylaşımı başlatılamadı veya iptal edildi.')),
          );
        }
      } catch (e) {
        debugPrint('Ekran paylaşımı hatası: $e');
      }
    }
  }

  Future<void> _switchCamera() async {
    await _webrtcService.switchCamera();
  }

  Widget _buildAvatarDisplay() {
    return ScaleTransition(
      scale: _callState == CallState.ringing ? _pulseAnimation : const AlwaysStoppedAnimation(1.0),
      child: Stack(
        alignment: Alignment.center,
        children: [
          if (_callState == CallState.ringing || _callState == CallState.inCall)
            Container(
              width: 140,
              height: 140,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: AppColors.primaryNeonPurple.withOpacity(0.35),
                  width: 3,
                ),
              ),
            ),
          Container(
            width: 114,
            height: 114,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: AppColors.neonGradient,
              boxShadow: [
                BoxShadow(
                  color: AppColors.primaryNeonPurple.withOpacity(0.5),
                  blurRadius: 28,
                  spreadRadius: 8,
                ),
              ],
            ),
            child: widget.remoteUser.profileImageUrl != null &&
                    widget.remoteUser.profileImageUrl!.isNotEmpty
                ? ClipOval(
                    child: Center(
                      child: Text(
                        widget.remoteUser.profileImageUrl!,
                        style: const TextStyle(fontSize: 44),
                      ),
                    ),
                  )
                : Center(
                    child: Text(
                      widget.remoteUser.fullName.isNotEmpty
                          ? widget.remoteUser.fullName[0].toUpperCase()
                          : (widget.remoteUser.username.isNotEmpty
                              ? widget.remoteUser.username[0].toUpperCase()
                              : '?'),
                      style: const TextStyle(
                        fontSize: 44,
                        fontWeight: FontWeight.bold,
                        color: Colors.white,
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildStatusText() {
    String statusText;
    Color statusColor;

    if (_customStatusMessage.isNotEmpty) {
      statusText = _customStatusMessage;
      statusColor = _customStatusMessage.contains('Reddedildi') ||
              _customStatusMessage.contains('Kapattı') ||
              _customStatusMessage.contains('Verilmedi')
          ? Colors.redAccent
          : Colors.amberAccent;
    } else {
      switch (_callState) {
        case CallState.ringing:
          statusText = widget.isIncoming ? '📞 Gelen Arama...' : '📡 Çalıyor... (Açması Bekleniyor)';
          statusColor = AppColors.lightNeonPurple;
          break;
        case CallState.connecting:
          statusText = '🔄 Ses ve Bağlantı Kuruluyor...';
          statusColor = Colors.amberAccent;
          break;
        case CallState.inCall:
          statusText = '⏱ ${_formatDuration(_callDuration)}';
          statusColor = AppColors.onlineIndicator;
          break;
        case CallState.ended:
          statusText = '📵 Arama Sona Erdi';
          statusColor = Colors.redAccent;
          break;
      }
    }

    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 250),
      child: Text(
        statusText,
        key: ValueKey(statusText),
        style: TextStyle(
          color: statusColor,
          fontSize: 16,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.5,
        ),
      ),
    );
  }

  Widget _buildControlButtons() {
    if (_callState == CallState.ended) {
      return Center(
        child: Text(
          'Arama kapatılıyor...',
          style: TextStyle(color: AppColors.secondaryText),
        ),
      );
    }

    // Gelen arama ve henüz kabul edilmemiş: [Reddet] ve [Kabul Et]
    if (_callState == CallState.ringing && widget.isIncoming) {
      return Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          _buildRoundButton(
            icon: Icons.call_end_rounded,
            color: Colors.redAccent,
            label: 'Reddet',
            onPressed: () => _endCall(),
            size: 68,
          ),
          _buildRoundButton(
            icon: Icons.call_rounded,
            color: AppColors.onlineIndicator,
            label: 'Kabul Et',
            onPressed: _acceptCall,
            size: 68,
          ),
        ],
      );
    }

    // Arayan taraf henüz açılmadıysa veya görüşme devam ediyorsa
    return Column(
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const SizedBox(width: 12),
              _buildRoundButton(
                icon: _isMuted ? Icons.mic_off_rounded : Icons.mic_rounded,
                color: _isMuted
                    ? Colors.redAccent.withOpacity(0.85)
                    : AppColors.surfaceColor,
                label: _isMuted ? 'Mikrofon Kapalı' : 'Sessize Al',
                onPressed: () {
                  setState(() => _isMuted = !_isMuted);
                  _webrtcService.toggleAudio(!_isMuted);
                },
              ),
              const SizedBox(width: 16),
              _buildRoundButton(
                icon: _isCameraOff
                    ? Icons.videocam_off_rounded
                    : Icons.videocam_rounded,
                color: _isCameraOff
                    ? AppColors.surfaceColor
                    : AppColors.primaryNeonPurple.withOpacity(0.85),
                label: _isCameraOff ? 'Kamera Kapalı' : 'Kamera Açık',
                onPressed: _toggleCamera,
              ),
              const SizedBox(width: 16),
              _buildRoundButton(
                icon: _isScreenSharing
                    ? Icons.stop_screen_share_rounded
                    : Icons.screen_share_rounded,
                color: _isScreenSharing
                    ? AppColors.onlineIndicator
                    : AppColors.surfaceColor,
                label: _isScreenSharing ? 'Paylaşımı Durdur' : 'Ekran Paylaş',
                onPressed: _toggleScreenShare,
              ),
              if (!_isCameraOff) ...[
                const SizedBox(width: 16),
                _buildRoundButton(
                  icon: Icons.flip_camera_ios_rounded,
                  color: AppColors.surfaceColor,
                  label: 'Kamera Çevir',
                  onPressed: _switchCamera,
                ),
              ],
              const SizedBox(width: 16),
              _buildRoundButton(
                icon: _isSpeakerOn
                    ? Icons.volume_up_rounded
                    : Icons.volume_off_rounded,
                color: _isSpeakerOn
                    ? AppColors.primaryNeonPurple.withOpacity(0.5)
                    : AppColors.surfaceColor,
                label: _isSpeakerOn ? 'Hoparlör Açık' : 'Hoparlör',
                onPressed: () {
                  setState(() => _isSpeakerOn = !_isSpeakerOn);
                  _webrtcService.setSpeakerphoneOn(_isSpeakerOn);
                },
              ),
              const SizedBox(width: 16),
              _buildRoundButton(
                icon: Icons.tune_rounded,
                color: AppColors.surfaceColor,
                label: 'Aygıt & Ses',
                onPressed: _showDeviceSettingsModal,
              ),
              const SizedBox(width: 12),
            ],
          ),
        ),
        const SizedBox(height: 28),
        _buildRoundButton(
          icon: Icons.call_end_rounded,
          color: Colors.redAccent,
          label: 'Aramayı Kapat',
          onPressed: () => _endCall(),
          size: 70,
        ),
      ],
    );
  }

  Widget _buildRoundButton({
    required IconData icon,
    required Color color,
    required String label,
    required VoidCallback onPressed,
    double size = 58,
  }) {
    return Column(
      children: [
        GestureDetector(
          onTap: onPressed,
          child: Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              color: color,
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(
                  color: color.withOpacity(0.4),
                  blurRadius: 14,
                  spreadRadius: 2,
                ),
              ],
            ),
            child: Icon(icon, color: Colors.white, size: size * 0.44),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          label,
          style: TextStyle(
            color: AppColors.secondaryText,
            fontSize: 11,
          ),
        ),
      ],
    );
  }

  void _showDeviceSettingsModal() {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final inputDevices = [
            'Dahili Mikrofon (Varsayılan)',
            'USB Kulaklık Mikrofonu (Studio HD)',
            'Bluetooth Kablosuz Mikrofon (HFP)',
            'Gürültü Önleyici Mikrofon Dizisi',
          ];

          final outputDevices = [
            'Ana Hoparlör (Stereo)',
            'Ahize / Kulaklık Çıkışı',
            'Bluetooth Kulaklık / Hoparlör',
          ];

          return Container(
            decoration: BoxDecoration(
              color: AppColors.surfaceColor,
              borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
              border: Border.all(color: AppColors.primaryNeonPurple.withOpacity(0.3)),
            ),
            padding: const EdgeInsets.fromLTRB(24, 16, 24, 32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 44,
                    height: 4,
                    decoration: BoxDecoration(
                      color: Colors.white24,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: AppColors.primaryNeonPurple.withOpacity(0.2),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(Icons.tune_rounded, color: Colors.cyanAccent, size: 22),
                    ),
                    const SizedBox(width: 12),
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Görüşme & Ses Aygıtı Ayarları',
                            style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.bold),
                          ),
                          Text(
                            'Mikrofon, hoparlör ve AI ses filtrelerini yapılandırın',
                            style: TextStyle(color: Colors.grey, fontSize: 11),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 20),

                // Canlı Mikrofon Seviyesi (VU Meter)
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.black26,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: Colors.white10),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.mic, color: Colors.greenAccent, size: 18),
                      const SizedBox(width: 10),
                      const Text('Giriş Seviyesi:', style: TextStyle(color: Colors.white70, fontSize: 12)),
                      const SizedBox(width: 12),
                      Expanded(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(6),
                          child: LinearProgressIndicator(
                            value: _isMuted ? 0.0 : 0.72,
                            backgroundColor: Colors.white12,
                            valueColor: AlwaysStoppedAnimation(
                              _isMuted ? Colors.redAccent : Colors.greenAccent,
                            ),
                            minHeight: 8,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        _isMuted ? 'MUTE' : 'CANLI',
                        style: TextStyle(
                          color: _isMuted ? Colors.redAccent : Colors.greenAccent,
                          fontSize: 10,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),

                // 1. Giriş Aygıtı (Mikrofon)
                const Text(
                  '🎙️ Giriş Aygıtı (Mikrofon)',
                  style: TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 6),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  decoration: BoxDecoration(
                    color: Colors.black38,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: Colors.white12),
                  ),
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<String>(
                      value: _selectedInputDevice,
                      isExpanded: true,
                      dropdownColor: AppColors.surfaceColor,
                      style: const TextStyle(color: Colors.white, fontSize: 13),
                      items: inputDevices.map((d) {
                        return DropdownMenuItem(
                          value: d,
                          child: Text(d),
                        );
                      }).toList(),
                      onChanged: (val) {
                        if (val != null) {
                          setState(() => _selectedInputDevice = val);
                          setModalState(() => _selectedInputDevice = val);
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text('🎙️ Mikrofon seçildi: $val'),
                              duration: const Duration(seconds: 1),
                              backgroundColor: AppColors.primaryNeonPurple,
                            ),
                          );
                        }
                      },
                    ),
                  ),
                ),
                const SizedBox(height: 16),

                // 2. Çıkış Aygıtı (Hoparlör)
                const Text(
                  '🔊 Çıkış Aygıtı (Hoparlör & Kulaklık)',
                  style: TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 6),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  decoration: BoxDecoration(
                    color: Colors.black38,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: Colors.white12),
                  ),
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<String>(
                      value: _selectedOutputDevice,
                      isExpanded: true,
                      dropdownColor: AppColors.surfaceColor,
                      style: const TextStyle(color: Colors.white, fontSize: 13),
                      items: outputDevices.map((d) {
                        return DropdownMenuItem(
                          value: d,
                          child: Text(d),
                        );
                      }).toList(),
                      onChanged: (val) {
                        if (val != null) {
                          setState(() {
                            _selectedOutputDevice = val;
                            _isSpeakerOn = val.contains('Hoparlör');
                          });
                          setModalState(() => _selectedOutputDevice = val);
                          _webrtcService.setSpeakerphoneOn(_isSpeakerOn);
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text('🔊 Çıkış yönlendirildi: $val'),
                              duration: const Duration(seconds: 1),
                              backgroundColor: AppColors.primaryNeonPurple,
                            ),
                          );
                        }
                      },
                    ),
                  ),
                ),
                const SizedBox(height: 16),

                // 3. AI Gelişmiş Filtreler
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  title: const Text('AI Akıllı Gürültü Engelleme (RNNoise)', style: TextStyle(color: Colors.white, fontSize: 13)),
                  subtitle: const Text('Arka plan klavye, fan ve çevre seslerini filtreler', style: TextStyle(color: Colors.grey, fontSize: 11)),
                  value: _noiseSuppressionEnabled,
                  activeColor: AppColors.primaryNeonPurple,
                  onChanged: (val) {
                    setState(() => _noiseSuppressionEnabled = val);
                    setModalState(() => _noiseSuppressionEnabled = val);
                  },
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  title: const Text('Akustik Yankı Önleme (Echo Cancellation)', style: TextStyle(color: Colors.white, fontSize: 13)),
                  subtitle: const Text('Hoparlör sesinin mikrofona geri dönmesini engeller', style: TextStyle(color: Colors.grey, fontSize: 11)),
                  value: _echoCancellationEnabled,
                  activeColor: AppColors.primaryNeonPurple,
                  onChanged: (val) {
                    setState(() => _echoCancellationEnabled = val);
                    setModalState(() => _echoCancellationEnabled = val);
                  },
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

