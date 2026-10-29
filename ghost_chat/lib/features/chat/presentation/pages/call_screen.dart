import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/services/app_data_service.dart';
import '../../../../core/services/firestore_service.dart';
import '../../../../core/services/webrtc_service.dart';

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
  bool _isCameraOff = false;
  bool _isSpeakerOn = true;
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

  @override
  void initState() {
    super.initState();

    _callId = widget.callId ?? 'call_${DateTime.now().millisecondsSinceEpoch}';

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
    _callSub = FirestoreService.listenToCallUpdates(_callId).listen((callData) {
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

    // 3. Firestore'da çağrı dokümanı oluştur (status: ringing)
    await FirestoreService.initiateCall(
      callId: _callId,
      callerUid: currentUser.uid,
      callerName: currentUser.fullName.isNotEmpty ? currentUser.fullName : currentUser.username,
      callerAvatar: currentUser.profileImageUrl,
      receiverUid: widget.remoteUser.uid,
      callType: widget.callType == CallType.video ? 'video' : 'voice',
    );

    // 4. WebRTC donanımını başlat ve Offer SDP'si üret
    await _initWebRTC(isCaller: true);
  }

  // ==================== GELEN ARAMA (INCOMING) ====================

  void _setupIncomingCallListener() {
    // Arayan kişi vazgeçerse çağrı anında kapanır
    _callSub = FirestoreService.listenToCallUpdates(_callId).listen((callData) {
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

    // 2. Firestore'da çağrı durumunu 'inCall' yap (arayan taraf hemen anlasın)
    await FirestoreService.acceptCall(_callId);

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
        if (mounted) {
          setState(() {
            _remoteRenderer.srcObject = remoteStream;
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
    _offerSub = FirestoreService.listenToCallSignal(_callId, 'offer').listen((offerData) async {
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
    _answerSub = FirestoreService.listenToCallSignal(_callId, 'answer').listen((answerData) {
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
    _callerIceSub = FirestoreService.listenToIceCandidates(_callId, 'callerIceCandidates').listen((candidateData) {
      if (candidateData.isNotEmpty) {
        _webrtcService.addIceCandidate(candidateData);
      }
    });
  }

  void _listenForAnswererIceCandidates() {
    _answererIceSub = FirestoreService.listenToIceCandidates(_callId, 'answererIceCandidates').listen((candidateData) {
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
        FirestoreService.rejectCall(_callId);
      } else {
        FirestoreService.endCall(_callId);
      }
    }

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
    return Scaffold(
      body: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: widget.callType == CallType.video
                ? [
                    const Color(0xFF0D0020),
                    const Color(0xFF1A0040),
                    const Color(0xFF0D0030),
                  ]
                : [
                    const Color(0xFF050010),
                    const Color(0xFF0D001A),
                    const Color(0xFF050015),
                  ],
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
          ),
        ),
        child: SafeArea(
          child: Column(
            children: [
              const SizedBox(height: 36),

              // Çağrı türü etiketi
              _buildCallTypeChip(),
              const SizedBox(height: 24),

              // Avatar veya Video Görünümü
              _buildAvatarSection(),
              const SizedBox(height: 20),

              // Kullanıcı adı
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
                style: const TextStyle(
                  color: AppColors.hintText,
                  fontSize: 14,
                ),
              ),
              const SizedBox(height: 16),

              // Durum metni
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

              // Kontrol Butonları
              _buildControlButtons(),
              const SizedBox(height: 36),
            ],
          ),
        ),
      ),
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
            style: const TextStyle(
              color: AppColors.lightNeonPurple,
              fontWeight: FontWeight.w600,
              fontSize: 13,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAvatarSection() {
    if (widget.callType == CallType.video &&
        _callState == CallState.inCall &&
        _webrtcInitialized &&
        !_webrtcFailed) {
      return _buildVideoSection();
    }
    return _buildAvatarDisplay();
  }

  Widget _buildVideoSection() {
    return Container(
      width: MediaQuery.of(context).size.width * 0.82,
      height: MediaQuery.of(context).size.height * 0.48,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        color: Colors.black,
        border: Border.all(color: AppColors.primaryNeonPurple.withOpacity(0.4)),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: Stack(
          children: [
            // Remote video
            _remoteRenderer.srcObject != null
                ? RTCVideoView(_remoteRenderer, mirror: false)
                : Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const CircularProgressIndicator(color: AppColors.primaryNeonPurple),
                        const SizedBox(height: 14),
                        Text(
                          'Görüntü aktarılıyor...',
                          style: TextStyle(color: Colors.white.withOpacity(0.7), fontSize: 13),
                        ),
                      ],
                    ),
                  ),

            // Local video (sağ üst köşe)
            Positioned(
              top: 14,
              right: 14,
              child: Container(
                width: 110,
                height: 150,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: AppColors.primaryNeonPurple.withOpacity(0.6),
                    width: 2,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withOpacity(0.5),
                      blurRadius: 10,
                    ),
                  ],
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: _localRenderer.srcObject != null
                      ? RTCVideoView(_localRenderer, mirror: true)
                      : Container(color: Colors.black54),
                ),
              ),
            ),
          ],
        ),
      ),
    );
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
      return const Center(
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
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            _buildRoundButton(
              icon: _isMuted ? Icons.mic_off_rounded : Icons.mic_rounded,
              color: _isMuted
                  ? Colors.redAccent.withOpacity(0.8)
                  : AppColors.surfaceColor,
              label: _isMuted ? 'Mikrofon Kapalı' : 'Sessize Al',
              onPressed: () {
                setState(() => _isMuted = !_isMuted);
                _webrtcService.toggleAudio(!_isMuted);
              },
            ),
            if (widget.callType == CallType.video)
              _buildRoundButton(
                icon: _isCameraOff
                    ? Icons.videocam_off_rounded
                    : Icons.videocam_rounded,
                color: _isCameraOff
                    ? Colors.redAccent.withOpacity(0.8)
                    : AppColors.surfaceColor,
                label: _isCameraOff ? 'Kamera Kapalı' : 'Kamera',
                onPressed: () {
                  setState(() => _isCameraOff = !_isCameraOff);
                  _webrtcService.toggleVideo(!_isCameraOff);
                },
              ),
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
          ],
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
          style: const TextStyle(
            color: AppColors.secondaryText,
            fontSize: 11,
          ),
        ),
      ],
    );
  }
}
