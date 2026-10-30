import 'dart:convert';

import 'package:crypto/crypto.dart' as crypto;
import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart' show debugPrint, compute;

import '../services/firestore_service.dart';
import 'secure_storage_service.dart';

/// Birebir DM'ler için uçtan uca şifreleme (E2EE).
///
/// Kriptografik yapı:
/// * **Anahtar anlaşması:** X25519 (Curve25519 ECDH). Her cihaz kendi anahtar
///   çiftini üretir; gizli anahtar yalnızca OS kasasında durur, sunucuya
///   sadece açık anahtar yüklenir.
/// * **Anahtar türetme:** HKDF-SHA256 (salt = sıralı iki UID, info = sürüm).
/// * **Şifreleme:** AES-256-GCM (AEAD). `gönderen|alıcı` UID'leri AAD olarak
///   bağlanır → şifreli paket başka sohbete taşınamaz/kurcalanamaz.
///
/// Sunucu (Firestore) mesaj metnini **asla** göremez; yalnızca
/// `e2ee:v1:<base64url>` biçiminde opak bir paket saklar.
class E2EEService {
  E2EEService._();
  static final E2EEService instance = E2EEService._();

  static const String prefix = 'e2ee:v1:';
  static const Duration _peerKeyTtl = Duration(minutes: 5);

  final X25519 _x25519 = X25519();
  final AesGcm _aead = AesGcm.with256bits();
  final Hkdf _hkdf = Hkdf(hmac: Hmac.sha256(), outputLength: 32);

  String? _uid;
  SimpleKeyPair? _keyPair;
  String? _publicKeyB64;

  final Map<String, String> _peerKeys = {};
  final Map<String, DateTime> _peerFetchedAt = {};
  final Map<String, String> _plainCache = {};
  final Set<String> keyChangedPeers = {};

  bool get isReady => _keyPair != null && _uid != null;
  String? get publicKey => _publicKeyB64;

  static bool isEncrypted(String text) => text.startsWith(prefix);

  /// Oturum açıldığında çağrılır: anahtar çiftini yükler/üretir ve açık
  /// anahtarı profil dokümanına yayımlar.
  Future<void> init(String uid) async {
    if (uid.isEmpty) return;
    if (_uid == uid && _keyPair != null) return;
    try {
      final vault = SecureStorageService.instance;
      final storageKey = 'e2ee.x25519.$uid';
      final seedB64 = await vault.read(storageKey);

      SimpleKeyPair kp;
      if (seedB64 == null) {
        kp = await _x25519.newKeyPair();
        final seed = await kp.extractPrivateKeyBytes();
        await vault.write(storageKey, base64Encode(seed));
      } else {
        kp = await _x25519.newKeyPairFromSeed(base64Decode(seedB64));
      }

      final pub = await kp.extractPublicKey();
      _keyPair = kp;
      _uid = uid;
      _publicKeyB64 = base64Encode(pub.bytes);

      final remote = await FirestoreService.fetchE2EEPublicKey(uid);
      if (remote != _publicKeyB64) {
        await FirestoreService.publishE2EEPublicKey(uid, _publicKeyB64!);
      }
      debugPrint('🔐 E2EE hazır (X25519 + AES-256-GCM)');
    } catch (e) {
      debugPrint('E2EE init hatası: $e');
    }
  }

  /// Çıkışta bellekteki anahtarları temizler (kasadaki gizli anahtar,
  /// aynı kullanıcının eski mesajlarını okuyabilmesi için korunur).
  void reset() {
    _uid = null;
    _keyPair = null;
    _publicKeyB64 = null;
    _peerKeys.clear();
    _peerFetchedAt.clear();
    _plainCache.clear();
    keyChangedPeers.clear();
  }

  Future<String?> _peerKey(String peerUid) async {
    final cached = _peerKeys[peerUid];
    final at = _peerFetchedAt[peerUid];
    if (cached != null && at != null && DateTime.now().difference(at) < _peerKeyTtl) {
      return cached;
    }
    final remote = await FirestoreService.fetchE2EEPublicKey(peerUid);
    if (remote == null) return cached;

    // TOFU (Trust On First Use): ilk görülen anahtarı kasaya sabitle,
    // değişirse kullanıcıyı uyar (sunucu tarafı anahtar değişimi / MITM).
    final vault = SecureStorageService.instance;
    final pinned = await vault.read('e2ee.peer.$_uid.$peerUid');
    if (pinned == null) {
      await vault.write('e2ee.peer.$_uid.$peerUid', remote);
    } else if (pinned != remote) {
      keyChangedPeers.add(peerUid);
      debugPrint('⚠️ E2EE: $peerUid güvenlik anahtarı değişti!');
      await vault.write('e2ee.peer.$_uid.$peerUid', remote);
    }

    _peerKeys[peerUid] = remote;
    _peerFetchedAt[peerUid] = DateTime.now();
    return remote;
  }

  Future<SecretKey> _deriveKey(String otherPubB64, String uidA, String uidB) async {
    final shared = await _x25519.sharedSecretKey(
      keyPair: _keyPair!,
      remotePublicKey: SimplePublicKey(
        base64Decode(otherPubB64),
        type: KeyPairType.x25519,
      ),
    );
    final ids = [uidA, uidB]..sort();
    return _hkdf.deriveKey(
      secretKey: shared,
      nonce: utf8.encode('ghost-e2ee-salt|${ids[0]}|${ids[1]}'),
      info: utf8.encode('ghost-chat-dm-v1'),
    );
  }

  /// Metni [peerUid] için şifreler. Karşı tarafın açık anahtarı yoksa
  /// (eski sürüm istemci) düz metin döner.
  Future<String> encryptFor(String peerUid, String plaintext) async {
    if (!isReady || plaintext.isEmpty) return plaintext;
    try {
      final peerPub = await _peerKey(peerUid);
      if (peerPub == null) return plaintext;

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
    } catch (e) {
      debugPrint('E2EE şifreleme hatası: $e');
      return plaintext;
    }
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
      final env = await compute(_parseEnvelopeInIsolate, payload.substring(prefix.length));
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
    final peer = await _peerKey(peerUid);
    if (peer == null) return null;
    final keys = [_publicKeyB64!, peer]..sort();
    final digest = crypto.sha512.convert(utf8.encode(keys.join('|'))).bytes;
    final buf = StringBuffer();
    for (var i = 0; i < 12; i++) {
      final chunk = (digest[i * 3] << 16) | (digest[i * 3 + 1] << 8) | digest[i * 3 + 2];
      buf.write((chunk % 100000).toString().padLeft(5, '0'));
      if (i != 11) buf.write(i % 4 == 3 ? '\n' : ' ');
    }
    return buf.toString();
  }
}

/// Ağır JSON ve Base64 çözme işlemlerini ana UI iş parçacığından ayırıp
/// arka plan Isolate (iş parçacığı) üzerinde çözer (Lag/Donmayı önler).
Map<String, dynamic> _parseEnvelopeInIsolate(String rawBase64UrlPayload) {
  final jsonString = utf8.decode(base64Url.decode(rawBase64UrlPayload));
  return Map<String, dynamic>.from(jsonDecode(jsonString) as Map);
}
