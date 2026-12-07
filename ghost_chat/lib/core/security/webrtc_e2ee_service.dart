import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart' as crypto;
import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

import 'e2ee_service.dart';

/// WebRTC için uçtan uca şifreleme (E2EE) servisi.
///
/// flutter_webrtc FrameCryptor API kullanarak ses/video RTP frame'lerini
/// AES-256-GCM ile gerçek zamanlı şifreler. Sunucu medya akışını asla göremez.
///
/// Desteklenen platformlar: Web, Android, iOS, macOS, Windows, Linux.
///
/// Anahtar Türetme: [E2EEService.deriveCallKey] üzerinden gerçek X25519 ECDH
/// gizli ortak anahtarı + HKDF-SHA256 (`callId` tuzu ile) kullanılır.
class WebRTCE2EEService {
  WebRTCE2EEService._();
  static final WebRTCE2EEService instance = WebRTCE2EEService._();

  /// KeyProvider per call
  final Map<String, KeyProvider> _keyProviders = {};

  /// FrameCryptors (callId -> list of cryptors)
  final Map<String, List<FrameCryptor>> _frameCryptors = {};

  /// Arama için E2EE aktif mi?
  final Map<String, bool> _callE2EEActive = {};

  /// Yinelenen FrameCryptor kurulumlarını önler (`callId -> participantIds`)
  final Map<String, Set<String>> _attachedParticipants = {};

  /// Türetilen anahtarın açığa çıkarmayan parmak izi (`callId -> keyCheck`).
  /// Offer/answer ile karşılaştırılır; iki taraf farklı anahtar türettiyse
  /// (ör. aynı hesap başka cihazda yeni anahtar yayınladıysa) FrameCryptor
  /// kapatılır, aksi halde arama "bağlı" görünür ama hiç ses/görüntü gelmez.
  final Map<String, String> _keyChecks = {};

  @visibleForTesting
  FrameCryptorFactory? cryptorFactoryForTest;

  @visibleForTesting
  Future<List<int>> Function(String callId, String peerUid)?
      deriveCallKeyForTest;

  @visibleForTesting
  int attachedCryptorCountForTest(String callId) =>
      _frameCryptors[callId]?.length ?? 0;

  @visibleForTesting
  void resetTestOverrides() {
    cryptorFactoryForTest = null;
    deriveCallKeyForTest = null;
  }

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
    if (_keyProviders.containsKey(callId) ||
        _frameCryptors.containsKey(callId)) {
      await cleanupCall(callId);
    }

    if (!isSupported) {
      debugPrint('⚠️ WebRTC E2EE: Bu platform FrameCryptor desteklemiyor (${_platformName()})');
      _callE2EEActive[callId] = false;
      return false;
    }

    if (!E2EEService.instance.isReady && deriveCallKeyForTest == null) {
      debugPrint('⚠️ WebRTC E2EE: E2EEService hazır değil, mesaj şifrelemesi başlatılmalı');
      _callE2EEActive[callId] = false;
      return false;
    }

    try {
      // Call-specific AES key türet
      final aesKeyBytes = Uint8List.fromList(await _deriveCallKey(callId, peerUid));
      
      // KeyProvider oluştur
      final ratchetSalt = 'ghost-webrtc-ratchet-$callId';
      final keyProviderOptions = KeyProviderOptions(
        sharedKey: true,
        ratchetSalt: Uint8List.fromList(ratchetSalt.codeUnits),
        ratchetWindowSize: 16,
        failureTolerance: -1,
      );

      final factory = cryptorFactoryForTest ?? frameCryptorFactory;
      final keyProvider = await factory.createDefaultKeyProvider(keyProviderOptions);
      await keyProvider.setSharedKey(key: aesKeyBytes);
      
      _keyProviders[callId] = keyProvider;
      _frameCryptors[callId] = [];
      _attachedParticipants[callId] = {};
      _keyChecks[callId] = computeKeyCheck(aesKeyBytes);
      _callE2EEActive[callId] = true;
      
      debugPrint('🔐 WebRTC E2EE initialized for call $callId');
      return true;
    } catch (e) {
      debugPrint('❌ WebRTC E2EE init failed: $e');
      _callE2EEActive[callId] = false;
      return false;
    }
  }

  /// Call ID ve peer UID kullanarak gerçek X25519 ECDH + HKDF-SHA256 ile
  /// 32-byte AES-256 çağrı anahtarı türetir.
  Future<List<int>> _deriveCallKey(String callId, String peerUid) {
    final override = deriveCallKeyForTest;
    if (override != null) return override(callId, peerUid);
    return E2EEService.instance.deriveCallKey(
      callId: callId,
      peerUid: peerUid,
    );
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
      final attached = _attachedParticipants.putIfAbsent(callId, () => {});
      if (!attached.add(participantId)) return;

      final factory = cryptorFactoryForTest ?? frameCryptorFactory;
      final frameCryptor = await factory.createFrameCryptorForRtpSender(
        participantId: participantId,
        sender: sender,
        algorithm: Algorithm.kAesGcm,
        keyProvider: keyProvider,
      );
      _frameCryptors.putIfAbsent(callId, () => []).add(frameCryptor);

      frameCryptor.onFrameCryptorStateChanged = (participantId, state) {
        debugPrint('WebRTC E2EE: Sender $participantId state: $state');
      };

      await frameCryptor.setKeyIndex(0);
      await frameCryptor.setEnabled(true);

      debugPrint('🔐 WebRTC E2EE: Sender cryptor enabled ($trackKind, callId: $callId)');
    } catch (e) {
      debugPrint('⚠️ WebRTC E2EE: Sender cryptor setup failed: $e');
      await cleanupCall(callId);
    }
  }

  /// RTCRtpReceiver için FrameCryptor kur (çözme)
  Future<void> setupReceiverCryptor(RTCRtpReceiver? receiver, String callId, String trackKind) async {
    if (receiver == null || !isSupported || !isE2EEActive(callId)) return;

    final keyProvider = _keyProviders[callId];
    if (keyProvider == null) {
      debugPrint('⚠️ WebRTC E2EE: KeyProvider not found for call $callId');
      return;
    }

    try {
      final participantId = '${trackKind}_receiver_$callId';
      final attached = _attachedParticipants.putIfAbsent(callId, () => {});
      if (!attached.add(participantId)) return;

      final factory = cryptorFactoryForTest ?? frameCryptorFactory;
      final frameCryptor = await factory.createFrameCryptorForRtpReceiver(
        participantId: participantId,
        receiver: receiver,
        algorithm: Algorithm.kAesGcm,
        keyProvider: keyProvider,
      );
      _frameCryptors.putIfAbsent(callId, () => []).add(frameCryptor);

      frameCryptor.onFrameCryptorStateChanged = (participantId, state) {
        debugPrint('WebRTC E2EE: Receiver $participantId state: $state');
      };

      await frameCryptor.setKeyIndex(0);
      await frameCryptor.setEnabled(true);

      debugPrint('🔐 WebRTC E2EE: Receiver cryptor enabled ($trackKind, callId: $callId)');
    } catch (e) {
      debugPrint('⚠️ WebRTC E2EE: Receiver cryptor setup failed: $e');
      await cleanupCall(callId);
    }
  }

  /// Arama için E2EE aktif mi?
  bool isE2EEActive(String callId) {
    return _callE2EEActive[callId] ?? false;
  }

  /// Aktif aramanın anahtar parmak izi (E2EE kapalıysa `null`).
  String? keyCheckFor(String callId) =>
      isE2EEActive(callId) ? _keyChecks[callId] : null;

  /// Anahtarın tek yönlü parmak izi: SHA-256(etiket || anahtar) ilk 12 baytı.
  /// Anahtarın kendisi bundan geri elde edilemez.
  static String computeKeyCheck(List<int> keyBytes) {
    final digest = crypto.sha256
        .convert([...utf8.encode('ghost-webrtc-keycheck-v1|'), ...keyBytes]);
    return base64Url.encode(digest.bytes.sublist(0, 12));
  }

  /// Karşı tarafın gönderdiği parmak izi bizimkiyle uyuşmuyorsa `true`.
  /// Parmak izi gönderilmediyse (eski sürüm) uyuşmazlık sayılmaz.
  bool keyCheckMismatch(String callId, Object? remoteCheck) {
    final remote = remoteCheck?.toString() ?? '';
    if (remote.isEmpty) return false;
    final local = _keyChecks[callId];
    if (local == null || local.isEmpty) return false;
    return local != remote;
  }

  /// Arama sonlandığında temizlik yap
  Future<void> cleanupCall(String callId) async {
    final cryptors = _frameCryptors[callId];
    if (cryptors != null) {
      for (final cryptor in cryptors) {
        try {
          await cryptor.setEnabled(false);
        } catch (_) {}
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
    _attachedParticipants.remove(callId);
    _keyChecks.remove(callId);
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
