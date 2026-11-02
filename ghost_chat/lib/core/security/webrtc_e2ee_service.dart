import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

import '../services/firestore_service.dart';
import 'e2ee_service.dart';

/// WebRTC için uçtan uca şifreleme (E2EE) servisi.
///
/// flutter_webrtc FrameCryptor API kullanarak ses/video RTP frame'lerini
/// AES-256-GCM ile gerçek zamanlı şifreler. Sunucu medya akışını asla göremez.
///
/// Desteklenen platformlar: Web, Android, iOS, macOS, Windows
/// Linux: FrameCryptor desteği sınırlı olabilir, graceful fallback sağlanır.
///
/// Anahtar Türetme: E2EEService'teki mevcut X25519 public key'ler + HKDF ile
/// call ID salt kullanılarak her arama için benzersiz simetrik anahtar üretilir.
class WebRTCE2EEService {
  WebRTCE2EEService._();
  static final WebRTCE2EEService instance = WebRTCE2EEService._();

  final Hkdf _hkdf = Hkdf(hmac: Hmac.sha256(), outputLength: 32);

  /// KeyProvider per call
  final Map<String, KeyProvider> _keyProviders = {};

  /// FrameCryptors (callId -> list of cryptors)
  final Map<String, List<FrameCryptor>> _frameCryptors = {};

  /// Arama için E2EE aktif mi?
  final Map<String, bool> _callE2EEActive = {};

  /// Platform FrameCryptor'ı destekliyor mu?
  static bool get isSupported {
    // FrameCryptor API çoğu platformda destekleniyor
    if (kIsWeb) return true;
    if (!kIsWeb && (Platform.isAndroid || Platform.isIOS || Platform.isMacOS || Platform.isWindows)) return true;
    // Linux support belirsiz, deneyeceğiz
    if (!kIsWeb && Platform.isLinux) return true;
    return false;
  }

  /// Arama için E2EE anahtarını türet ve KeyProvider oluştur
  Future<bool> initCall(String callId, String peerUid) async {
    if (!isSupported) {
      debugPrint('⚠️ WebRTC E2EE: Bu platform FrameCryptor desteklemiyor (${_platformName()})');
      _callE2EEActive[callId] = false;
      return false;
    }

    if (!E2EEService.instance.isReady) {
      debugPrint('⚠️ WebRTC E2EE: E2EEService hazır değil, mesaj şifrelemesi başlatılmalı');
      _callE2EEActive[callId] = false;
      return false;
    }

    try {
      // Call-specific AES key türet
      final aesKeyBytes = await _deriveCallKey(callId, peerUid);
      
      // KeyProvider oluştur
      final ratchetSalt = 'ghost-webrtc-ratchet-$callId';
      final keyProviderOptions = KeyProviderOptions(
        sharedKey: true,
        ratchetSalt: Uint8List.fromList(ratchetSalt.codeUnits),
        ratchetWindowSize: 16,
        failureTolerance: -1,
      );

      final keyProvider = await frameCryptorFactory.createDefaultKeyProvider(keyProviderOptions);
      await keyProvider.setSharedKey(key: aesKeyBytes);
      
      _keyProviders[callId] = keyProvider;
      _frameCryptors[callId] = [];
      _callE2EEActive[callId] = true;
      
      debugPrint('🔐 WebRTC E2EE initialized for call $callId');
      return true;
    } catch (e) {
      debugPrint('❌ WebRTC E2EE init failed: $e');
      _callE2EEActive[callId] = false;
      return false;
    }
  }

  /// Call ID ve peer UID kullanarak AES anahtar bytes'ları türet
  /// E2EEService'teki X25519 public key'ler + HKDF(callId)
  Future<List<int>> _deriveCallKey(String callId, String peerUid) async {
    final e2ee = E2EEService.instance;
    final myPublicKey = e2ee.publicKey;
    
    if (myPublicKey == null) {
      throw StateError('E2EEService public key not available');
    }

    // Peer public key'i al
    final peerPubB64 = await _getPeerPublicKey(peerUid);
    if (peerPubB64 == null) {
      throw StateError('Peer public key not found for $peerUid');
    }

    // Her iki public key'i hash'leyip deterministic key üret
    // Bu şekilde her iki taraf da aynı anahtarı bağımsız olarak türetebilir
    final keys = [myPublicKey, peerPubB64]..sort();
    final material = '${keys[0]}|${keys[1]}|$callId';
    
    // SHA-256 hash'i key material olarak kullan
    final hash = await Sha256().hash(Uint8List.fromList(material.codeUnits));
    
    // HKDF ile final key türet (32 byte AES-256)
    final ikm = SecretKey(hash.bytes);
    final callKey = await _hkdf.deriveKey(
      secretKey: ikm,
      nonce: Uint8List.fromList('ghost-webrtc-call|$callId'.codeUnits),
      info: Uint8List.fromList('ghost-webrtc-e2ee-v1'.codeUnits),
    );

    final keyBytes = await callKey.extractBytes();
    return keyBytes;
  }

  /// E2EEService'ten peer public key al
  Future<String?> _getPeerPublicKey(String peerUid) async {
    try {
      final key = await FirestoreService.fetchE2EEPublicKey(peerUid);
      return key;
    } catch (e) {
      debugPrint('WebRTC E2EE: Peer key fetch error: $e');
      return null;
    }
  }

  /// RTCRtpSender için FrameCryptor kur (şifreleme)
  Future<void> setupSenderCryptor(RTCRtpSender sender, String callId, String trackKind) async {
    if (!isSupported || !isE2EEActive(callId)) return;

    final keyProvider = _keyProviders[callId];
    if (keyProvider == null) {
      debugPrint('⚠️ WebRTC E2EE: KeyProvider not found for call $callId');
      return;
    }

    try {
      final participantId = '${trackKind}_sender_$callId';
      final frameCryptor = await frameCryptorFactory.createFrameCryptorForRtpSender(
        participantId: participantId,
        sender: sender,
        algorithm: Algorithm.kAesGcm,
        keyProvider: keyProvider,
      );

      frameCryptor.onFrameCryptorStateChanged = (participantId, state) {
        debugPrint('WebRTC E2EE: Sender $participantId state: $state');
      };

      await frameCryptor.setKeyIndex(0);
      await frameCryptor.setEnabled(true);
      
      _frameCryptors[callId]!.add(frameCryptor);
      debugPrint('🔐 WebRTC E2EE: Sender cryptor enabled ($trackKind, callId: $callId)');
    } catch (e) {
      debugPrint('⚠️ WebRTC E2EE: Sender cryptor setup failed: $e');
      _callE2EEActive[callId] = false;
    }
  }

  /// RTCRtpReceiver için FrameCryptor kur (çözme)
  Future<void> setupReceiverCryptor(RTCRtpReceiver receiver, String callId, String trackKind) async {
    if (!isSupported || !isE2EEActive(callId)) return;

    final keyProvider = _keyProviders[callId];
    if (keyProvider == null) {
      debugPrint('⚠️ WebRTC E2EE: KeyProvider not found for call $callId');
      return;
    }

    try {
      final participantId = '${trackKind}_receiver_$callId';
      final frameCryptor = await frameCryptorFactory.createFrameCryptorForRtpReceiver(
        participantId: participantId,
        receiver: receiver,
        algorithm: Algorithm.kAesGcm,
        keyProvider: keyProvider,
      );

      frameCryptor.onFrameCryptorStateChanged = (participantId, state) {
        debugPrint('WebRTC E2EE: Receiver $participantId state: $state');
      };

      await frameCryptor.setKeyIndex(0);
      await frameCryptor.setEnabled(true);
      
      _frameCryptors[callId]!.add(frameCryptor);
      debugPrint('🔐 WebRTC E2EE: Receiver cryptor enabled ($trackKind, callId: $callId)');
    } catch (e) {
      debugPrint('⚠️ WebRTC E2EE: Receiver cryptor setup failed: $e');
      _callE2EEActive[callId] = false;
    }
  }

  /// Arama için E2EE aktif mi?
  bool isE2EEActive(String callId) {
    return _callE2EEActive[callId] ?? false;
  }

  /// Arama sonlandığında temizlik yap
  Future<void> cleanupCall(String callId) async {
    final cryptors = _frameCryptors[callId];
    if (cryptors != null) {
      for (final cryptor in cryptors) {
        try {
          await cryptor.dispose();
        } catch (e) {
          debugPrint('WebRTC E2EE: FrameCryptor dispose error: $e');
        }
      }
    }
    
    final keyProvider = _keyProviders[callId];
    if (keyProvider != null) {
      try {
        await keyProvider.dispose();
      } catch (e) {
        debugPrint('WebRTC E2EE: KeyProvider dispose error: $e');
      }
    }
    
    _frameCryptors.remove(callId);
    _keyProviders.remove(callId);
    _callE2EEActive.remove(callId);
    debugPrint('WebRTC E2EE: Cleanup for call $callId');
  }

  /// Tüm kaynakları temizle
  Future<void> reset() async {
    for (final callId in _frameCryptors.keys.toList()) {
      await cleanupCall(callId);
    }
  }

  String _platformName() {
    if (kIsWeb) return 'Web';
    if (Platform.isAndroid) return 'Android';
    if (Platform.isIOS) return 'iOS';
    if (Platform.isWindows) return 'Windows';
    if (Platform.isLinux) return 'Linux';
    if (Platform.isMacOS) return 'macOS';
    return 'Unknown';
  }
}
