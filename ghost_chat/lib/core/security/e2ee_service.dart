import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart' as crypto;
import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart'
    show ChangeNotifier, compute, debugPrint, visibleForTesting;

import 'dart:math';

import '../services/firestore_rest.dart';
import '../services/firestore_service.dart';
import 'secure_storage_service.dart';

/// E2EE şifreleme / anahtar doğrulama hatası (sessiz düz metne düşüşü engeller).
class E2EEException implements Exception {
  final String message;
  const E2EEException(this.message);
  @override
  String toString() => 'E2EEException: $message';
}

/// TOFU (Trust On First Use) anahtar değişikliği veya sabitlenmiş anahtarın
/// kaybolması (olası downgrade saldırısı) durumunda fırlatılır.
class E2EETofuException extends E2EEException {
  final String peerUid;
  const E2EETofuException(this.peerUid, super.message);
  @override
  String toString() => 'E2EETofuException($peerUid): $message';
}

/// Karşı tarafın E2EE açık anahtarı henüz sunucuda bulunmadığında fırlatılır.
class E2EEKeyMissingException extends E2EEException {
  final String peerUid;
  const E2EEKeyMissingException(this.peerUid, super.message);
  @override
  String toString() => 'E2EEKeyMissingException($peerUid): $message';
}

/// Birebir DM'ler ve WebRTC aramaları için uçtan uca şifreleme (E2EE).
///
/// Kriptografik yapı:
/// * **Anahtar anlaşması:** X25519 (Curve25519 ECDH). Her cihaz kendi anahtar
///   çiftini üretir; gizli anahtar yalnızca OS kasasında durur, sunucuya
///   sadece açık anahtar yüklenir.
/// * **Anahtar türetme:** HKDF-SHA256 (salt = sıralı iki UID, info = sürüm).
/// * **Şifreleme:** AES-256-GCM (AEAD). `gönderen|alıcı` UID'leri AAD olarak
///   bağlanır → şifreli paket başka sohbete taşınamaz/kurcalanamaz.
/// * **TOFU koruması:** Karşı tarafın anahtarı değişirse sessizce üzerine
///   yazılmaz; kullanıcı onayı ([acceptKeyChange]) beklenir.
/// * **Downgrade koruması:** Şifreleme hatasında veya daha önce sabitlenmiş
///   anahtar kaybolduğunda sessizce düz metin döndürülmez ([E2EEException]).
class E2EEService with ChangeNotifier {
  E2EEService._();
  static final E2EEService instance = E2EEService._();

  static const String prefix = 'e2ee:v1:';
  static const String groupPrefix = 'e2ee:g1:';
  static const Duration _peerKeyTtl = Duration(minutes: 5);

  final X25519 _x25519 = X25519();
  final AesGcm _aead = AesGcm.with256bits();
  final Hkdf _hkdf = Hkdf(hmac: Hmac.sha256(), outputLength: 32);

  String? _uid;
  SimpleKeyPair? _keyPair;
  String? _publicKeyB64;
  bool _recoveredFromCorruption = false;

  final Map<String, String> _peerKeys = {};
  final Map<String, DateTime> _peerFetchedAt = {};
  final Map<String, String> _plainCache = {};

  /// TOFU: Bekleyen doğrulanmamış anahtar değişiklikleri (`peerUid -> newPubKey`).
  final Map<String, String> _pendingKeyChanges = {};
  final Set<String> keyChangedPeers = {};

  /// Test amaçlı bağımlılık enjeksiyonu (üretimde null → Firestore/SecureStorage).
  Future<String?> Function(String peerUid)? _peerKeyFetcherOverride;
  final Map<String, String>? _pinnedStoreOverride = null;
  Map<String, String>? _testPinnedStore;

  bool get isReady => _keyPair != null && _uid != null;
  String? get currentUid => _uid;
  String? get publicKey => _publicKeyB64;
  bool get recoveredFromCorruption => _recoveredFromCorruption;

  /// Kendi açık anahtarı hiçbir depoya yazılamadığında true.
  /// Kayıtlı eş anahtarları silinmez; yalnızca yeniden deneme başarısızdır.
  bool _keyPublishFailed = false;
  bool get keyPublishFailed => _keyPublishFailed;
  String? keyPublishWarning;

  static bool isEncrypted(String text) => text.startsWith(prefix);
  static bool isGroupEncrypted(String text) => text.startsWith(groupPrefix);

  /// Bu oturumda zaten çözülmüş/şifrelenmiş bir yükün düz metni (yoksa null).
  /// Yerel arama, şifreli yükü tekrar çözmeden içerikte arayabilsin diye.
  String? cachedPlaintext(String payload) => _plainCache[payload];

  /// Test ortamında gerçek Firebase / OS keychain olmadan servisi başlatır.
  @visibleForTesting
  Future<void> initForTesting({
    required String uid,
    SimpleKeyPair? keyPair,
    required Future<String?> Function(String peerUid) peerKeyFetcher,
  }) async {
    _clearState();
    final kp = keyPair ?? await _x25519.newKeyPair();
    final pub = await kp.extractPublicKey();
    _uid = uid;
    _keyPair = kp;
    _publicKeyB64 = base64Encode(pub.bytes);
    _peerKeyFetcherOverride = peerKeyFetcher;
    _testPinnedStore = {};
    notifyListeners();
  }

  /// Oturum açıldığında çağrılır: anahtar çiftini yükler/üretir ve açık
  /// anahtarı profil dokümanına yayımlar.
  Future<void> init(String uid) async {
    if (uid.isEmpty) return;
    if (_uid == uid && _keyPair != null) return;
    _recoveredFromCorruption = false;
    try {
      final vault = SecureStorageService.instance;
      final storageKey = 'e2ee.x25519.$uid';
      final seedB64 = await vault.read(storageKey);

      SimpleKeyPair kp;
      if (seedB64 == null || seedB64.trim().isEmpty) {
        kp = await _x25519.newKeyPair();
        final seed = await kp.extractPrivateKeyBytes();
        await vault.write(storageKey, base64Encode(seed));
      } else {
        try {
          final seedBytes = base64Decode(seedB64.trim());
          if (seedBytes.length != 32) {
            throw FormatException(
              'Geçersiz X25519 tohum uzunluğu: ${seedBytes.length}',
            );
          }
          kp = await _x25519.newKeyPairFromSeed(seedBytes);
          await kp.extractPublicKey();
        } catch (corruptErr) {
          debugPrint(
            '⚠️ E2EE bozuk kimlik anahtarı tespit edildi ($uid), yenileniyor: $corruptErr',
          );
          await vault.delete(storageKey);
          kp = await _x25519.newKeyPair();
          final seed = await kp.extractPrivateKeyBytes();
          await vault.write(storageKey, base64Encode(seed));
          _recoveredFromCorruption = true;
        }
      }

      final pub = await kp.extractPublicKey();
      _keyPair = kp;
      _uid = uid;
      _publicKeyB64 = base64Encode(pub.bytes);

      debugPrint('🔐 E2EE hazır (X25519 + AES-256-GCM)');
      notifyListeners();
      unawaited(_publishOwnKeyWithRetry(uid));
    } catch (e) {
      debugPrint('E2EE init hatası: $e');
    }
  }

  /// Açık anahtarı yeniden yazar. Karşı taraf anahtar istediğinde de çağrılır.
  Future<void> retryPublishPublicKey() {
    final uid = _uid;
    if (uid == null || uid.isEmpty) return Future<void>.value();
    return _publishOwnKeyWithRetry(uid);
  }

  Future<void> _publishOwnKeyWithRetry(String uid) async {
    if (_publicKeyB64 == null || _publicKeyB64!.isEmpty) return;
    Object? lastError;
    for (var attempt = 0; attempt < 3; attempt++) {
      if (_uid != uid || _publicKeyB64 == null) return;
      try {
        await FirestoreService.publishE2EEPublicKey(uid, _publicKeyB64!);
        if (_keyPublishFailed || keyPublishWarning != null) {
          _keyPublishFailed = false;
          keyPublishWarning = null;
          notifyListeners();
        }
        return;
      } catch (e) {
        lastError = e;
        await Future<void>.delayed(Duration(seconds: 2 * (attempt + 1)));
      }
    }
    if (_uid != uid) return;
    _keyPublishFailed = true;
    keyPublishWarning =
        'Güvenlik anahtarın sunucuya yazılamadı. Karşı taraf sana şifreli mesaj gönderemeyebilir.';
    debugPrint('E2EE açık anahtar senkronizasyon hatası: $lastError');
    notifyListeners();
  }

  void _clearState() {
    _uid = null;
    _keyPair = null;
    _publicKeyB64 = null;
    _recoveredFromCorruption = false;
    _keyPublishFailed = false;
    keyPublishWarning = null;
    _peerKeys.clear();
    _peerFetchedAt.clear();
    _plainCache.clear();
    _pendingKeyChanges.clear();
    keyChangedPeers.clear();
    _peerKeyFetcherOverride = null;
    _testPinnedStore = null;
    backupFetcherOverrideForTesting = null;
  }

  /// Çıkışta bellekteki anahtarları temizler (kasadaki gizli anahtar,
  /// aynı kullanıcının eski mesajlarını okuyabilmesi için korunur).
  void reset() {
    final wasActive =
        isReady || _pendingKeyChanges.isNotEmpty || keyChangedPeers.isNotEmpty;
    _clearState();
    if (wasActive) {
      notifyListeners();
    }
  }

  Future<String?> _readPinned(String key) async {
    final testStore = _testPinnedStore ?? _pinnedStoreOverride;
    if (testStore != null) return testStore[key];
    return SecureStorageService.instance.read(key);
  }

  Future<void> _writePinned(String key, String value) async {
    final testStore = _testPinnedStore ?? _pinnedStoreOverride;
    if (testStore != null) {
      testStore[key] = value;
      return;
    }
    await SecureStorageService.instance.write(key, value);
  }

  /// Kullanıcının karşı tarafın yeni anahtarını (cihaz değişikliği sonrası)
  /// bilinçli olarak onaylamasını sağlar.
  Future<void> acceptKeyChange(String peerUid) async {
    final pending = _pendingKeyChanges.remove(peerUid);
    keyChangedPeers.remove(peerUid);
    if (pending != null && _uid != null) {
      await _writePinned('e2ee.peer.$_uid.$peerUid', pending);
      _peerKeys[peerUid] = pending;
      _peerFetchedAt[peerUid] = DateTime.now();
    }
    notifyListeners();
  }

  bool hasUnverifiedKeyChange(String peerUid) =>
      _pendingKeyChanges.containsKey(peerUid) ||
      keyChangedPeers.contains(peerUid);

  bool get hasAnyUnverifiedKeyChange =>
      _pendingKeyChanges.isNotEmpty || keyChangedPeers.isNotEmpty;

  @visibleForTesting
  void expirePeerKeyCacheForTesting([String? peerUid]) {
    if (peerUid == null) {
      _peerKeys.clear();
      _peerFetchedAt.clear();
    } else {
      _peerKeys.remove(peerUid);
      _peerFetchedAt.remove(peerUid);
    }
  }

  Future<String?> _peerKey(String peerUid) async {
    final cached = _peerKeys[peerUid];
    final at = _peerFetchedAt[peerUid];
    if (cached != null &&
        at != null &&
        DateTime.now().difference(at) < _peerKeyTtl) {
      return cached;
    }

    final List<String> remotes;
    var confirmedMissing = false;
    var transportFailed = false;
    if (_peerKeyFetcherOverride != null) {
      final remote = await _peerKeyFetcherOverride!(peerUid);
      remotes = (remote == null || remote.isEmpty) ? const [] : [remote];
      confirmedMissing = remotes.isEmpty;
    } else {
      final lookup = await FirestoreService.lookupE2EEPublicKey(peerUid);
      remotes = lookup.keys;
      confirmedMissing = lookup.confirmedMissing;
      transportFailed = lookup.transportFailed;
    }
    final pinKey = 'e2ee.peer.$_uid.$peerUid';
    final pinned = await _readPinned(pinKey);

    if (remotes.length > 1) {
      final pending = (pinned != null && remotes.contains(pinned))
          ? remotes.firstWhere((key) => key != pinned)
          : remotes.first;
      keyChangedPeers.add(peerUid);
      _pendingKeyChanges[peerUid] = pending;
      notifyListeners();
      throw E2EETofuException(
        peerUid,
        'Karşı tarafın güvenlik anahtarı iki kayıtta farklı. Güvenlik numarasını doğrulayıp onaylayın.',
      );
    }

    final remote = remotes.isEmpty ? null : remotes.first;
    if (remote == null) {
      if (transportFailed && !confirmedMissing) {
        throw E2EEException(
          'Karşı tarafın güvenlik anahtarı doğrulanamadı. Bağlantını kontrol edip yeniden dene.',
        );
      }
      // Daha önce sabitlenmiş bir anahtar varken sunucu anahtarı yoksa
      // şifreleme yapılmaz ve sabit anahtar silinmez.
      if (pinned != null && confirmedMissing) {
        throw E2EETofuException(
          peerUid,
          'Karşı tarafın güvenlik anahtarı sunucuda yok. Mesaj gönderilmedi. Karşı taraf güncel uygulamayı açınca anahtar yeniden yazılır. Bu cihazdaki kayıtlı anahtar silinmedi.',
        );
      }
      return cached;
    }

    // TOFU (Trust On First Use): ilk görülen anahtarı kasaya sabitle.
    // Değişirse sessizce üzerine YAZMA; kullanıcı onayı bekle.
    _decodeX25519PublicKey(remote);
    if (pinned == null) {
      await _writePinned(pinKey, remote);
      _peerKeys[peerUid] = remote;
      _peerFetchedAt[peerUid] = DateTime.now();
      return remote;
    } else if (pinned != remote) {
      keyChangedPeers.add(peerUid);
      _pendingKeyChanges[peerUid] = remote;
      debugPrint(
          '⚠️ E2EE TOFU uyarısı: $peerUid güvenlik anahtarı değişti! Onay bekleniyor.');
      notifyListeners();
      // Yeni anahtarı kullanmadan önce doğrulama/onay bekle.
      throw E2EETofuException(
        peerUid,
        'Karşı tarafın ($peerUid) güvenlik anahtarı değişti. Güvenlik numarasını doğrulayıp onaylayın.',
      );
    }

    final hadPending = _pendingKeyChanges.remove(peerUid) != null;
    final hadFlag = keyChangedPeers.remove(peerUid);
    _peerKeys[peerUid] = remote;
    _peerFetchedAt[peerUid] = DateTime.now();
    if (hadPending || hadFlag) {
      notifyListeners();
    }
    return remote;
  }

  List<int> _decodeX25519PublicKey(String pubB64) {
    final List<int> bytes;
    try {
      bytes = base64Decode(pubB64.trim());
    } catch (e) {
      throw E2EEException('Geçersiz eş açık anahtarı (base64): $e');
    }
    if (bytes.length != 32) {
      throw E2EEException(
        'Geçersiz eş açık anahtarı uzunluğu (${bytes.length} bayt, 32 bekleniyordu).',
      );
    }
    return bytes;
  }

  Future<SecretKey> _deriveKey(
    String otherPubB64,
    String uidA,
    String uidB, {
    String? saltPrefix,
    String? infoLabel,
  }) async {
    final pubBytes = _decodeX25519PublicKey(otherPubB64);
    final SecretKey shared;
    try {
      shared = await _x25519.sharedSecretKey(
        keyPair: _keyPair!,
        remotePublicKey: SimplePublicKey(
          pubBytes,
          type: KeyPairType.x25519,
        ),
      );
    } catch (e) {
      throw E2EEException('X25519 anahtar anlaşması başarısız: $e');
    }
    final ids = [uidA, uidB]..sort();
    final salt = '${saltPrefix ?? 'ghost-e2ee-salt'}|${ids[0]}|${ids[1]}';
    return _hkdf.deriveKey(
      secretKey: shared,
      nonce: utf8.encode(salt),
      info: utf8.encode(infoLabel ?? 'ghost-chat-dm-v1'),
    );
  }

  /// WebRTC çağrıları için gerçek X25519 ECDH + HKDF-SHA256 tabanlı
  /// 32-byte (AES-256) simetrik anahtar türetir.
  ///
  /// Sunucu veya 3. taraflar gizli anahtara sahip olmadığı için bu anahtarı
  /// kesinlikle hesaplayamaz.
  Future<List<int>> deriveCallKey({
    required String callId,
    required String peerUid,
  }) async {
    if (!isReady) {
      throw const E2EEException('E2EEService henüz başlatılmadı.');
    }
    if (callId.isEmpty || peerUid.isEmpty) {
      throw const E2EEException('callId ve peerUid boş olamaz.');
    }
    final peerPub = await _peerKey(peerUid);
    if (peerPub == null) {
      throw E2EEKeyMissingException(
        peerUid,
        'Karşı tarafın ($peerUid) E2EE açık anahtarı yok.',
      );
    }
    final callKey = await _deriveKey(
      peerPub,
      _uid!,
      peerUid,
      saltPrefix: 'ghost-webrtc-call|$callId',
      infoLabel: 'ghost-webrtc-e2ee-v2',
    );
    return callKey.extractBytes();
  }

  Future<({String payload, bool isEncrypted})> encryptForWithStatus(
    String peerUid,
    String plaintext, {
    bool allowPlaintextIfPeerUnregistered = false,
  }) async {
    final result = await encryptFor(
      peerUid,
      plaintext,
      allowPlaintextIfPeerUnregistered: allowPlaintextIfPeerUnregistered,
    );
    return (
      payload: result,
      isEncrypted: plaintext.isNotEmpty && isEncrypted(result),
    );
  }

  /// Metni [peerUid] için şifreler.
  ///
  /// [allowPlaintextIfPeerUnregistered] varsayılan olarak `false`'tur:
  /// şifreleme hatasında veya eksik anahtarda sessizce düz metne düşmez,
  /// [E2EEException] fırlatır.
  Future<String> encryptFor(
    String peerUid,
    String plaintext, {
    bool allowPlaintextIfPeerUnregistered = false,
  }) async {
    if (plaintext.isEmpty) return plaintext;
    if (!isReady) {
      throw const E2EEException(
          'E2EE hazır değil; şifresiz gönderim engellendi.');
    }

    final peerPub = await _peerKey(peerUid);
    if (peerPub == null) {
      if (allowPlaintextIfPeerUnregistered) {
        return plaintext;
      }
      throw E2EEKeyMissingException(
        peerUid,
        'Karşı tarafın ($peerUid) E2EE anahtarı bulunamadı; şifresiz gönderim engellendi.',
      );
    }

    final key = await _deriveKey(peerPub, _uid!, peerUid);
    final box = await _aead.encrypt(
      utf8.encode(plaintext),
      secretKey: key,
      aad: utf8.encode('$_uid|$peerUid'),
    );
    final envelope = {
      's': _publicKeyB64,
      'r': peerPub,
      'n': base64Encode(box.nonce),
      'c': base64Encode(box.cipherText),
      'm': base64Encode(box.mac.bytes),
    };
    final out = prefix + base64Url.encode(utf8.encode(jsonEncode(envelope)));
    _plainCache[out] = plaintext;
    return out;
  }

  /// Şifreli paketi çözer. Şifreli değilse metni olduğu gibi döndürür.
  Future<String> decrypt(
    String payload, {
    required String senderUid,
    required String receiverUid,
  }) async {
    if (!isEncrypted(payload)) return payload;
    final hit = _plainCache[payload];
    if (hit != null) return hit;
    if (!isReady) return '🔒 Şifreli mesaj';

    try {
      final env = await compute(
          _parseEnvelopeInIsolate, payload.substring(prefix.length));
      final iAmSender = senderUid == _uid;
      final myKeyInEnvelope = iAmSender ? env['s'] : env['r'];
      final otherPub = (iAmSender ? env['r'] : env['s']) as String;
      if (myKeyInEnvelope != _publicKeyB64) {
        return '🔒 Bu mesaj başka bir cihazın anahtarıyla şifrelenmiş';
      }
      final peerUid = iAmSender ? receiverUid : senderUid;
      final key = await _deriveKey(otherPub, _uid!, peerUid);
      final clear = await _aead.decrypt(
        SecretBox(
          base64Decode(env['c'] as String),
          nonce: base64Decode(env['n'] as String),
          mac: Mac(base64Decode(env['m'] as String)),
        ),
        secretKey: key,
        aad: utf8.encode('$senderUid|$receiverUid'),
      );
      final text = utf8.decode(clear);
      _plainCache[payload] = text;
      return text;
    } catch (e) {
      debugPrint('E2EE çözme hatası: $e');
      return '⚠️ Mesaj doğrulanamadı (kurcalanmış olabilir)';
    }
  }

  /// İki tarafın da karşılaştırabileceği 60 haneli güvenlik numarası
  /// (Signal "Safety Number" benzeri). Eşleşiyorsa araya giren yok demektir.
  Future<String?> safetyNumber(String peerUid) async {
    if (!isReady) return null;
    final fetcher =
        _peerKeyFetcherOverride ?? FirestoreService.fetchE2EEPublicKey;
    final peer = _pendingKeyChanges[peerUid] ??
        _peerKeys[peerUid] ??
        await fetcher(peerUid);
    if (peer == null) return null;
    final keys = [_publicKeyB64!, peer]..sort();
    final digest = crypto.sha512.convert(utf8.encode(keys.join('|'))).bytes;
    final buf = StringBuffer();
    for (var i = 0; i < 12; i++) {
      final chunk =
          (digest[i * 3] << 16) | (digest[i * 3 + 1] << 8) | digest[i * 3 + 2];
      buf.write((chunk % 100000).toString().padLeft(5, '0'));
      if (i != 11) buf.write(i % 4 == 3 ? '\n' : ' ');
    }
    return buf.toString();
  }

  // ── ÇOKLU CİHAZ ŞİFRELİ ANAHTAR YEDEKLEME (PBKDF2 + AES-256-GCM) ──

  /// 32-byte X25519 gizli anahtar tohumunu kullanıcının belirlediği kurtarma
  /// parolasıyla (PBKDF2-HMAC-SHA256, 100.000 iterasyon + AES-256-GCM) şifreler.
  @visibleForTesting
  Future<Map<String, dynamic>> encryptSeedWithPassphrase(
    List<int> seedBytes,
    String passphrase,
  ) async {
    if (passphrase.trim().length < 6) {
      throw const E2EEException(
          'Kurtarma parolası en az 6 karakter olmalıdır.');
    }
    final rng = Random.secure();
    final salt = List<int>.generate(16, (_) => rng.nextInt(256));
    final pbkdf2 = Pbkdf2(
      macAlgorithm: Hmac.sha256(),
      iterations: 100000,
      bits: 256,
    );
    final wrappingKey = await pbkdf2.deriveKeyFromPassword(
      password: passphrase,
      nonce: salt,
    );
    final box = await _aead.encrypt(
      seedBytes,
      secretKey: wrappingKey,
      aad: utf8.encode('ghost-e2ee-key-backup-v1'),
    );
    return {
      'version': 1,
      'kdf': 'PBKDF2-HMAC-SHA256-100000',
      'salt': base64Encode(salt),
      'nonce': base64Encode(box.nonce),
      'cipherText': base64Encode(box.cipherText),
      'mac': base64Encode(box.mac.bytes),
    };
  }

  /// Şifreli anahtar yedeğini kurtarma parolasıyla çözer.
  @visibleForTesting
  Future<List<int>> decryptSeedWithPassphrase(
    Map<String, dynamic> backup,
    String passphrase,
  ) async {
    try {
      final salt = base64Decode(backup['salt'] as String);
      final nonce = base64Decode(backup['nonce'] as String);
      final cipherText = base64Decode(backup['cipherText'] as String);
      final macBytes = base64Decode(backup['mac'] as String);

      final pbkdf2 = Pbkdf2(
        macAlgorithm: Hmac.sha256(),
        iterations: 100000,
        bits: 256,
      );
      final wrappingKey = await pbkdf2.deriveKeyFromPassword(
        password: passphrase,
        nonce: salt,
      );
      return await _aead.decrypt(
        SecretBox(cipherText, nonce: nonce, mac: Mac(macBytes)),
        secretKey: wrappingKey,
        aad: utf8.encode('ghost-e2ee-key-backup-v1'),
      );
    } catch (_) {
      throw const E2EEException('Kurtarma parolası hatalı veya yedek bozuk.');
    }
  }

  /// Cihazdaki X25519 kimlik anahtarını uçtan uca şifreleyip `users/{uid}/private/e2ee_backup`
  /// altına kaydeder. Sunucu parolayı veya ham gizli anahtarı asla göremez.
  Future<void> backupIdentityKey(String passphrase) async {
    if (!isReady || _keyPair == null || _uid == null) {
      throw const E2EEException('E2EE anahtarı henüz hazır değil.');
    }
    final seed = await _keyPair!.extractPrivateKeyBytes();
    final encrypted = await encryptSeedWithPassphrase(seed, passphrase);
    final ok = await FirestoreRest.setDoc(
      'users/$_uid/private',
      'e2ee_backup',
      {
        ...encrypted,
        'publicKey': _publicKeyB64,
        'updatedAt': DateTime.now().toIso8601String(),
      },
      merge: true,
    );
    if (!ok) {
      throw const E2EEException('Şifreli anahtar yedeği buluta kaydedilemedi.');
    }
  }

  @visibleForTesting
  Future<Map<String, dynamic>?> Function(String uid)?
      backupFetcherOverrideForTesting;

  /// Başka bir cihazda yedeklenen X25519 kimlik anahtarını kurtarma parolasıyla
  /// indirip bu cihaza yükler; böylece tüm cihazlarda aynı şifreli mesajlar okunur.
  Future<void> restoreIdentityKey(String passphrase) async {
    if (_uid == null || _uid!.isEmpty) {
      throw const E2EEException('Kullanıcı oturumu bulunamadı.');
    }
    final fetcher = backupFetcherOverrideForTesting;
    final doc = fetcher != null
        ? await fetcher(_uid!)
        : await FirestoreRest.getDoc('users/$_uid/private', 'e2ee_backup');
    if (doc == null || doc['cipherText'] == null) {
      throw const E2EEException(
          'Bu hesap için kayıtlı anahtar yedeği bulunamadı.');
    }
    final seed = await decryptSeedWithPassphrase(doc, passphrase);
    final kp = await _x25519.newKeyPairFromSeed(seed);
    final pub = await kp.extractPublicKey();

    await SecureStorageService.instance
        .write('e2ee.x25519.$_uid', base64Encode(seed));
    _keyPair = kp;
    _publicKeyB64 = base64Encode(pub.bytes);
    _recoveredFromCorruption = false;
    _plainCache.clear();
    try {
      await FirestoreService.publishE2EEPublicKey(_uid!, _publicKeyB64!);
    } catch (e) {
      debugPrint('E2EE yedek anahtar yayımlama hatası: $e');
    }
    notifyListeners();
  }

  // ── GRUP DM & TOPLULUK GRUP ŞİFRELEMESİ (X25519 + AES-256-GCM) ──

  /// Grup mesajları için 32-byte rastgele AES-256 simetrik anahtarı üretir.
  List<int> generateGroupKey() {
    final rng = Random.secure();
    return List<int>.generate(32, (_) => rng.nextInt(256));
  }

  /// Grup simetrik anahtarını her üyenin X25519 açık anahtarıyla sarar.
  Future<Map<String, String>> wrapGroupKeyForMembers({
    required String groupId,
    required List<int> groupKeyBytes,
    required List<String> memberUids,
  }) async {
    if (!isReady || _uid == null || _publicKeyB64 == null) return const {};
    if (groupKeyBytes.length != 32) {
      throw const E2EEException('Geçersiz grup anahtarı uzunluğu.');
    }
    final out = <String, String>{};
    final targets =
        {...memberUids, _uid!}.where((u) => u.trim().isNotEmpty).toList();
    for (final memberUid in targets) {
      String? memberPub;
      if (memberUid == _uid) {
        memberPub = _publicKeyB64;
      } else {
        try {
          memberPub = await _peerKey(memberUid);
        } catch (e) {
          debugPrint('Grup anahtar sarma atlandı ($memberUid): $e');
          continue;
        }
      }
      if (memberPub == null || memberPub.isEmpty) continue;
      try {
        final wrapKey = await _deriveKey(
          memberPub,
          _uid!,
          memberUid,
          saltPrefix: 'ghost-group-wrap|$groupId',
          infoLabel: 'ghost-group-key-v1',
        );
        final box = await _aead.encrypt(
          groupKeyBytes,
          secretKey: wrapKey,
          aad: utf8.encode('ghost-group-wrap|$groupId|$_uid|$memberUid'),
        );
        final payload = {
          'f': _uid,
          's': _publicKeyB64,
          'n': base64Encode(box.nonce),
          'c': base64Encode(box.cipherText),
          'm': base64Encode(box.mac.bytes),
        };
        out[memberUid] = base64Url.encode(utf8.encode(jsonEncode(payload)));
      } catch (e) {
        debugPrint('Grup anahtar sarma hatası ($memberUid): $e');
      }
    }
    return out;
  }

  /// Mevcut kullanıcının X25519 kimlik anahtarıyla sarılmış grup anahtarını çözer.
  Future<List<int>?> unwrapGroupKey({
    required String groupId,
    required Map<String, dynamic> wrappedKeys,
  }) async {
    if (!isReady || _uid == null || _keyPair == null) return null;
    final rawToken = wrappedKeys[_uid];
    if (rawToken is! String || rawToken.isEmpty) return null;
    try {
      final env = Map<String, dynamic>.from(
        jsonDecode(utf8.decode(base64Url.decode(rawToken))) as Map,
      );
      final senderUid = '${env['f'] ?? ''}';
      final senderPub = '${env['s'] ?? ''}';
      if (senderUid.isEmpty || senderPub.isEmpty) return null;
      _decodeX25519PublicKey(senderPub);

      if (senderUid == _uid) {
        if (senderPub != _publicKeyB64) return null;
      } else {
        final trustedPub = await _peerKey(senderUid);
        if (trustedPub == null || trustedPub != senderPub) return null;
      }

      final wrapKey = await _deriveKey(
        senderPub,
        _uid!,
        senderUid,
        saltPrefix: 'ghost-group-wrap|$groupId',
        infoLabel: 'ghost-group-key-v1',
      );
      final clear = await _aead.decrypt(
        SecretBox(
          base64Decode(env['c'] as String),
          nonce: base64Decode(env['n'] as String),
          mac: Mac(base64Decode(env['m'] as String)),
        ),
        secretKey: wrapKey,
        aad: utf8.encode('ghost-group-wrap|$groupId|$senderUid|$_uid'),
      );
      if (clear.length != 32) return null;
      return clear;
    } catch (e) {
      debugPrint('Grup anahtarı açılamadı ($groupId): $e');
      return null;
    }
  }

  /// Grup mesajını kompakt `e2ee:g1:<base64Url(nonce12|cipher|mac16)>` biçiminde şifreler.
  Future<String> encryptGroupText({
    required String groupId,
    required List<int> groupKeyBytes,
    required String plaintext,
  }) async {
    if (plaintext.isEmpty) return plaintext;
    final box = await _aead.encrypt(
      utf8.encode(plaintext),
      secretKey: SecretKey(groupKeyBytes),
      aad: utf8.encode('ghost-group-v1|$groupId'),
    );
    final packed = <int>[
      ...box.nonce,
      ...box.cipherText,
      ...box.mac.bytes,
    ];
    return '$groupPrefix${base64Url.encode(packed)}';
  }

  /// `e2ee:g1:...` biçimli grup mesajını çözer; şifreli değilse aynen döndürür,
  /// çözme/doğrulama hatasında `null` döndürür.
  Future<String?> decryptGroupText({
    required String groupId,
    required List<int> groupKeyBytes,
    required String payload,
  }) async {
    if (!isGroupEncrypted(payload)) return payload;
    try {
      final packed = base64Url.decode(payload.substring(groupPrefix.length));
      if (packed.length < 28) return null;
      final nonce = packed.sublist(0, 12);
      final macBytes = packed.sublist(packed.length - 16);
      final cipherText = packed.sublist(12, packed.length - 16);
      final clear = await _aead.decrypt(
        SecretBox(cipherText, nonce: nonce, mac: Mac(macBytes)),
        secretKey: SecretKey(groupKeyBytes),
        aad: utf8.encode('ghost-group-v1|$groupId'),
      );
      return utf8.decode(clear);
    } catch (e) {
      debugPrint('Grup mesajı çözülemedi ($groupId): $e');
      return null;
    }
  }
}

/// Ağır JSON ve Base64 çözme işlemlerini ana UI iş parçacığından ayırıp
/// arka plan Isolate (iş parçacığı) üzerinde çözer (Lag/Donmayı önler).
Map<String, dynamic> _parseEnvelopeInIsolate(String rawBase64UrlPayload) {
  final jsonString = utf8.decode(base64Url.decode(rawBase64UrlPayload));
  return Map<String, dynamic>.from(jsonDecode(jsonString) as Map);
}
