import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart' as crypto;
import 'package:cryptography/cryptography.dart';

/// Cihaz kasasında tutulan Ed25519 anahtarın üretimi, imzası ve PIN doğrulaması.
///
/// Ed25519, WebAuthn'un desteklediği imza algoritmalarından biridir. Özel
/// anahtar işletim sistemi kasasından çıkmaz. PIN, anahtarın kendisi değildir;
/// kullanıcının orada olduğunu doğrular.
class HardwareKeyCrypto {
  static final Ed25519 _alg = Ed25519();

  static Future<({String privateB64, String publicB64})> generate() async {
    final pair = await _alg.newKeyPair();
    final priv = await pair.extractPrivateKeyBytes();
    final pub = await pair.extractPublicKey();
    return (
      privateB64: base64Encode(priv),
      publicB64: base64Encode(pub.bytes),
    );
  }

  static List<int> freshChallenge() {
    final random = Random.secure();
    return List<int>.generate(32, (_) => random.nextInt(256));
  }

  static String pinHash(String pin, String salt) =>
      crypto.sha256.convert(utf8.encode('$salt:$pin')).toString();

  static Future<List<int>> sign(List<int> message, String privateB64) async {
    final pair = await _alg.newKeyPairFromSeed(base64Decode(privateB64));
    final signature = await _alg.sign(message, keyPair: pair);
    return signature.bytes;
  }

  static Future<bool> verify(
    List<int> message,
    String publicB64,
    List<int> signatureBytes,
  ) async {
    final publicKey = SimplePublicKey(
      base64Decode(publicB64),
      type: KeyPairType.ed25519,
    );
    return _alg.verify(
      message,
      signature: Signature(signatureBytes, publicKey: publicKey),
    );
  }
}
