import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../security/secure_storage_service.dart';
import 'hardware_key_crypto.dart';

class HardwareKeyException implements Exception {
  final String message;
  const HardwareKeyException(this.message);
  @override
  String toString() => message;
}

/// Donanım kasasına bağlı cihaz anahtarı.
///
/// Özel anahtar Android Keystore, iOS Keychain, Windows DPAPI veya Linux
/// Secret Service içinde durur. Açılışta kullanıcı PIN'i doğrulanır, ardından
/// anahtar rastgele bir meydan okumayı imzalar. İmza aynı cihazdaki açık
/// anahtarla kontrol edilir. Harici YubiKey dolaşımı bu kasayı kullanmaz;
/// desteklenmeyen platformda kayıt reddedilir, biyometriye düşülmez.
class HardwareKeyService {
  HardwareKeyService._();
  static final HardwareKeyService instance = HardwareKeyService._();

  static const _flagKey = 'ghost_hw_enabled_v1';
  static const _privKey = 'ghost_hw_priv_v1';
  static const _pubKey = 'ghost_hw_pub_v1';
  static const _pinKey = 'ghost_hw_pin_v1';

  Future<bool> isEnabled() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getBool(_flagKey) == true;
    } catch (_) {
      return false;
    }
  }

  /// Kasa yazılamıyorsa anahtar yalnızca bellekte kalır; bu kayıt kabul edilmez.
  Future<bool> get isVaultReady async {
    await SecureStorageService.instance.write('ghost_hw_probe', 'ok');
    final echoed = await SecureStorageService.instance.read('ghost_hw_probe');
    return SecureStorageService.instance.isVaultAvailable && echoed == 'ok';
  }

  Future<void> enroll(String pin) async {
    if (!RegExp(r'^\d{6}$').hasMatch(pin)) {
      throw const HardwareKeyException('PIN 6 haneli olmalıdır.');
    }
    if (!await isVaultReady) {
      throw const HardwareKeyException(
        'İşletim sistemi anahtar kasası kullanılamıyor. Donanım anahtarı kaydedilemedi.',
      );
    }
    final material = await HardwareKeyCrypto.generate();
    await SecureStorageService.instance.write(_privKey, material.privateB64);
    await SecureStorageService.instance.write(_pubKey, material.publicB64);
    await SecureStorageService.instance.write(
      _pinKey,
      HardwareKeyCrypto.pinHash(pin, material.publicB64),
    );
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_flagKey, true);
  }

  /// PIN doğruysa ve kasa anahtarı meydan okumayı imzalayabiliyorsa true.
  Future<bool> unlock(String pin) async {
    try {
      final pub = await SecureStorageService.instance.read(_pubKey);
      final priv = await SecureStorageService.instance.read(_privKey);
      final storedPin = await SecureStorageService.instance.read(_pinKey);
      if (pub == null || priv == null || storedPin == null) return false;
      if (HardwareKeyCrypto.pinHash(pin, pub) != storedPin) return false;
      final challenge = HardwareKeyCrypto.freshChallenge();
      final signature = await HardwareKeyCrypto.sign(challenge, priv);
      return await HardwareKeyCrypto.verify(challenge, pub, signature);
    } catch (e) {
      debugPrint('HardwareKeyService.unlock: $e');
      return false;
    }
  }

  Future<void> disable() async {
    await SecureStorageService.instance.delete(_privKey);
    await SecureStorageService.instance.delete(_pubKey);
    await SecureStorageService.instance.delete(_pinKey);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_flagKey, false);
    } catch (_) {}
  }
}
