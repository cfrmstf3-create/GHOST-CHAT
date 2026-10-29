import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'firestore_service.dart';

class WebRTCService {
  RTCPeerConnection? _peerConnection;
  MediaStream? _localStream;
  MediaStream? _remoteStream;
  
  final List<RTCIceCandidate> _iceCandidateQueue = [];
  bool _isRemoteDescriptionSet = false;
  
  final _remoteStreamController = StreamController<MediaStream>.broadcast();
  Stream<MediaStream> get remoteStreamUpdates => _remoteStreamController.stream;

  Function(RTCPeerConnectionState)? onConnectionStateChanged;
  Function(RTCIceConnectionState)? onIceConnectionStateChanged;

  // STUN/TURN sunucuları (4G/5G Hücresel Veri ve Simetrik NAT aşımı için OpenRelay TURN)
  final Map<String, dynamic> _configuration = {
    'iceServers': [
      {'urls': 'stun:stun.l.google.com:19302'},
      {'urls': 'stun:stun1.l.google.com:19302'},
      {'urls': 'stun:stun2.l.google.com:19302'},
      {'urls': 'stun:stun3.l.google.com:19302'},
      {'urls': 'stun:stun4.l.google.com:19302'},
      {'urls': 'stun:stun.cloudflare.com:3478'},
      {'urls': 'stun:global.stun.twilio.com:3478'},
      {
        'urls': [
          'turn:openrelay.metered.ca:80',
          'turn:openrelay.metered.ca:443',
          'turn:openrelay.metered.ca:443?transport=tcp',
          'turns:openrelay.metered.ca:443?transport=tcp',
        ],
        'username': 'openrelayproject',
        'credential': 'openrelayproject',
      },
    ],
    'sdpSemantics': 'unified-plan',
  };

  final Map<String, dynamic> _constraints = {
    'mandatory': {},
    'optional': [
      {'DtlsSrtpKeyAgreement': true},
    ],
  };

  /// Get local media stream (audio and/or video)
  Future<MediaStream?> getLocalStream({
    required bool audio,
    required bool video,
  }) async {
    try {
      final Map<String, dynamic> mediaConstraints = {
        'audio': audio
            ? {
                'echoCancellation': true,
                'noiseSuppression': true,
                'autoGainControl': true,
                'highpassFilter': true,
              }
            : false,
        'video': video
            ? {
                'facingMode': 'user',
                'optional': [],
              }
            : false,
      };

      _localStream = await navigator.mediaDevices.getUserMedia(mediaConstraints);
      return _localStream;
    } catch (e) {
      debugPrint('Error getting local stream: $e');
      return null;
    }
  }

  /// Initialize peer connection and set up listeners
  Future<bool> initializePeerConnection({
    required String callId,
    required bool isOffer,
  }) async {
    try {
      _peerConnection = await createPeerConnection(_configuration, _constraints);

      // Add local stream tracks to peer connection
      if (_localStream != null) {
        _localStream!.getTracks().forEach((track) {
          track.enabled = true;
          _peerConnection!.addTrack(track, _localStream!);
        });
      }

      // Listen for remote stream tracks (Unified Plan)
      _peerConnection!.onTrack = (RTCTrackEvent event) {
        debugPrint('WebRTC: onTrack called (kind: ${event.track.kind})');
        event.track.enabled = true;
        if (event.streams.isNotEmpty) {
          _remoteStream = event.streams[0];
          _remoteStreamController.add(_remoteStream!);
        } else if (_remoteStream != null) {
          _remoteStream!.addTrack(event.track);
          _remoteStreamController.add(_remoteStream!);
        }
      };

      // Legacy/Plan-B fallback listener
      _peerConnection!.onAddStream = (MediaStream stream) {
        debugPrint('WebRTC: onAddStream called');
        for (var track in stream.getTracks()) {
          track.enabled = true;
        }
        _remoteStream = stream;
        _remoteStreamController.add(stream);
      };

      // Listen for ICE candidates
      _peerConnection!.onIceCandidate = (RTCIceCandidate candidate) {
        debugPrint('WebRTC: ICE candidate generated: ${candidate.candidate}');
        _handleIceCandidate(callId, candidate, isOffer);
      };

      // Connection state monitoring
      _peerConnection!.onConnectionState = (RTCPeerConnectionState state) {
        debugPrint('WebRTC: Connection state: $state');
        onConnectionStateChanged?.call(state);
      };

      _peerConnection!.onIceConnectionState = (RTCIceConnectionState state) {
        debugPrint('WebRTC: ICE connection state: $state');
        onIceConnectionStateChanged?.call(state);
      };

      return true;
    } catch (e) {
      debugPrint('Error initializing peer connection: $e');
      return false;
    }
  }

  /// Create offer (caller side)
  Future<RTCSessionDescription?> createOffer(String callId, {bool isVideo = true}) async {
    if (_peerConnection == null) {
      debugPrint('Error: Peer connection not initialized');
      return null;
    }

    try {
      RTCSessionDescription offer = await _peerConnection!.createOffer({
        'offerToReceiveAudio': true,
        'offerToReceiveVideo': isVideo,
      });

      await _peerConnection!.setLocalDescription(offer);
      
      // Write offer to Firebase
      await FirestoreService.writeCallSignal(
        callId,
        'offer',
        {
          'type': offer.type,
          'sdp': offer.sdp,
        },
      );

      debugPrint('WebRTC: Offer created and sent');
      return offer;
    } catch (e) {
      debugPrint('Error creating offer: $e');
      return null;
    }
  }

  /// Create answer (receiver side)
  Future<RTCSessionDescription?> createAnswer(
    String callId,
    Map<String, dynamic> offerData, {
    bool isVideo = true,
  }) async {
    if (_peerConnection == null) {
      debugPrint('Error: Peer connection not initialized');
      return null;
    }

    try {
      RTCSessionDescription offer = RTCSessionDescription(
        offerData['sdp']?.toString(),
        offerData['type']?.toString(),
      );

      await _peerConnection!.setRemoteDescription(offer);
      _isRemoteDescriptionSet = true;

      // Process queued ICE candidates
      await _processQueuedIceCandidates();

      RTCSessionDescription answer = await _peerConnection!.createAnswer({
        'offerToReceiveAudio': true,
        'offerToReceiveVideo': isVideo,
      });

      await _peerConnection!.setLocalDescription(answer);

      // Write answer to Firebase
      await FirestoreService.writeCallSignal(
        callId,
        'answer',
        {
          'type': answer.type,
          'sdp': answer.sdp,
        },
      );

      debugPrint('WebRTC: Answer created and sent');
      return answer;
    } catch (e) {
      debugPrint('Error creating answer: $e');
      return null;
    }
  }

  /// Set remote description (caller receives answer)
  Future<void> setRemoteDescription(Map<String, dynamic> answerData) async {
    if (_peerConnection == null) {
      debugPrint('Error: Peer connection not initialized');
      return;
    }

    try {
      RTCSessionDescription answer = RTCSessionDescription(
        answerData['sdp']?.toString(),
        answerData['type']?.toString(),
      );

      await _peerConnection!.setRemoteDescription(answer);
      _isRemoteDescriptionSet = true;

      // Process queued ICE candidates
      await _processQueuedIceCandidates();

      debugPrint('WebRTC: Remote description set (answer)');
    } catch (e) {
      debugPrint('Error setting remote description: $e');
    }
  }

  /// Add ICE candidate
  Future<void> addIceCandidate(Map<String, dynamic> candidateData) async {
    if (_peerConnection == null) {
      debugPrint('Error: Peer connection not initialized');
      return;
    }

    try {
      final sdpMLineIndex = candidateData['sdpMLineIndex'] is num
          ? (candidateData['sdpMLineIndex'] as num).toInt()
          : (candidateData['sdpMLineIndex'] != null
              ? int.tryParse(candidateData['sdpMLineIndex'].toString())
              : null);

      RTCIceCandidate candidate = RTCIceCandidate(
        candidateData['candidate']?.toString(),
        candidateData['sdpMid']?.toString(),
        sdpMLineIndex,
      );

      if (_isRemoteDescriptionSet) {
        await _peerConnection!.addCandidate(candidate);
        debugPrint('WebRTC: ICE candidate added');
      } else {
        // Queue candidate until remote description is set
        _iceCandidateQueue.add(candidate);
        debugPrint('WebRTC: ICE candidate queued');
      }
    } catch (e) {
      debugPrint('Error adding ICE candidate: $e');
    }
  }

  /// Process queued ICE candidates
  Future<void> _processQueuedIceCandidates() async {
    if (_iceCandidateQueue.isEmpty) return;

    debugPrint('WebRTC: Processing ${_iceCandidateQueue.length} queued ICE candidates');
    
    for (var candidate in _iceCandidateQueue) {
      try {
        await _peerConnection!.addCandidate(candidate);
      } catch (e) {
        debugPrint('Error adding queued candidate: $e');
      }
    }
    
    _iceCandidateQueue.clear();
  }

  /// Handle ICE candidate generation
  void _handleIceCandidate(
    String callId,
    RTCIceCandidate candidate,
    bool isOffer,
  ) {
    if (candidate.candidate == null) return;

    final path = isOffer ? 'callerIceCandidates' : 'answererIceCandidates';
    final candidateData = {
      'candidate': candidate.candidate,
      'sdpMid': candidate.sdpMid,
      'sdpMLineIndex': candidate.sdpMLineIndex,
      'timestamp': DateTime.now().millisecondsSinceEpoch,
    };

    // Write to Firebase
    FirestoreService.writeCallSignal(
      callId,
      path,
      candidateData,
    );
  }

  /// Toggle local audio
  void toggleAudio(bool enabled) {
    if (_localStream == null) return;
    
    _localStream!.getAudioTracks().forEach((track) {
      track.enabled = enabled;
    });
  }

  /// Toggle local video
  void toggleVideo(bool enabled) {
    if (_localStream == null) return;
    
    _localStream!.getVideoTracks().forEach((track) {
      track.enabled = enabled;
    });
  }

  /// Toggle speakerphone (mobil: Android & iOS hoparlör / ahize geçişi)
  void setSpeakerphoneOn(bool enable) {
    try {
      Helper.setSpeakerphoneOn(enable);
    } catch (e) {
      debugPrint('Speakerphone ayarlama hatası: $e');
    }
  }

  /// Switch camera (front/back)
  Future<void> switchCamera() async {
    if (_localStream == null) return;

    try {
      final videoTrack = _localStream!.getVideoTracks().first;
      await Helper.switchCamera(videoTrack);
    } catch (e) {
      debugPrint('Error switching camera: $e');
    }
  }

  /// Close connection and clean up
  Future<void> closeConnection() async {
    try {
      await _localStream?.dispose();
      await _remoteStream?.dispose();
      await _peerConnection?.close();
      
      _localStream = null;
      _remoteStream = null;
      _peerConnection = null;
      _isRemoteDescriptionSet = false;
      _iceCandidateQueue.clear();
      
      debugPrint('WebRTC: Connection closed and cleaned up');
    } catch (e) {
      debugPrint('Error closing connection: $e');
    }
  }

  /// Dispose the service
  void dispose() {
    closeConnection();
    _remoteStreamController.close();
  }
}
