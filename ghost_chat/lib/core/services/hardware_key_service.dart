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
  static const _probeKey = 'ghost_hw_probe';
  static const _attemptsKey = 'ghost_hw_failed_attempts_v1';
  static const _lockoutUntilKey = 'ghost_hw_lockout_until_v1';

  static const int maxFailedAttempts = 5;
  static const Duration lockoutDuration = Duration(seconds: 60);

  int _failedAttempts = 0;
  DateTime? _lockoutUntil;
  bool _lockoutSynced = false;

  @visibleForTesting
  DateTime Function() nowProvider = DateTime.now;

  DateTime _now() => nowProvider();

  static bool _constantTimeEquals(String a, String b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
    }
    return diff == 0;
  }

  bool get isLockedOut {
    final until = _lockoutUntil;
    if (until == null) return false;
    return _now().isBefore(until);
  }

  Duration get remainingLockout {
    final until = _lockoutUntil;
    if (until == null) return Duration.zero;
    final diff = until.difference(_now());
    return diff.isNegative ? Duration.zero : diff;
  }

  int get failedAttempts {
    if (_lockoutUntil != null && !isLockedOut) return 0;
    return _failedAttempts;
  }

  int get remainingAttempts =>
      (maxFailedAttempts - failedAttempts).clamp(0, maxFailedAttempts);

  Future<void> syncLockoutState() async {
    if (_lockoutSynced) return;
    _lockoutSynced = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedAttempts = prefs.getInt(_attemptsKey) ?? 0;
      final savedUntilMs = prefs.getInt(_lockoutUntilKey);
      if (savedAttempts > _failedAttempts) {
        _failedAttempts = savedAttempts;
      }
      if (savedUntilMs != null) {
        final savedUntil =
            DateTime.fromMillisecondsSinceEpoch(savedUntilMs);
        if (_lockoutUntil == null || savedUntil.isAfter(_lockoutUntil!)) {
          _lockoutUntil = savedUntil;
        }
      }
      if (_lockoutUntil != null && !isLockedOut) {
        await _clearLockoutState();
      }
    } catch (_) {}
  }

  Future<void> _recordFailedAttempt() async {
    _failedAttempts++;
    if (_failedAttempts >= maxFailedAttempts) {
      _lockoutUntil = _now().add(lockoutDuration);
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_attemptsKey, _failedAttempts);
      if (_lockoutUntil != null) {
        await prefs.setInt(
          _lockoutUntilKey,
          _lockoutUntil!.millisecondsSinceEpoch,
        );
      }
    } catch (_) {}
  }

  Future<void> _clearLockoutState() async {
    _failedAttempts = 0;
    _lockoutUntil = null;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_attemptsKey);
      await prefs.remove(_lockoutUntilKey);
    } catch (_) {}
  }

  @visibleForTesting
  Future<void> resetLockoutForTesting() async {
    nowProvider = DateTime.now;
    _lockoutSynced = false;
    await _clearLockoutState();
  }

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
    try {
      await SecureStorageService.instance.write(_probeKey, 'ok');
      final echoed = await SecureStorageService.instance.read(_probeKey);
      return SecureStorageService.instance.isVaultAvailable && echoed == 'ok';
    } finally {
      await SecureStorageService.instance.delete(_probeKey);
    }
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
    await _clearLockoutState();
  }

  /// PIN doğruysa ve kasa anahtarı meydan okumayı imzalayabiliyorsa true.
  Future<bool> unlock(String pin) async {
    await syncLockoutState();
    if (_lockoutUntil != null) {
      if (isLockedOut) {
        return false;
      }
      await _clearLockoutState();
    }

    try {
      final pub = await SecureStorageService.instance.read(_pubKey);
      final priv = await SecureStorageService.instance.read(_privKey);
      final storedPin = await SecureStorageService.instance.read(_pinKey);
      if (pub == null || priv == null || storedPin == null) return false;

      if (!RegExp(r'^\d{6}$').hasMatch(pin)) {
        await _recordFailedAttempt();
        return false;
      }

      final candidateHash = HardwareKeyCrypto.pinHash(pin, pub);
      if (!_constantTimeEquals(candidateHash, storedPin)) {
        await _recordFailedAttempt();
        return false;
      }

      final challenge = HardwareKeyCrypto.freshChallenge();
      final signature = await HardwareKeyCrypto.sign(challenge, priv);
      final verified = await HardwareKeyCrypto.verify(challenge, pub, signature);
      if (verified) {
        await _clearLockoutState();
        return true;
      }
      await _recordFailedAttempt();
      return false;
    } catch (e) {
      debugPrint('HardwareKeyService.unlock: $e');
      return false;
    }
  }

  Future<void> disable() async {
    await SecureStorageService.instance.delete(_privKey);
    await SecureStorageService.instance.delete(_pubKey);
    await SecureStorageService.instance.delete(_pinKey);
    await _clearLockoutState();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_flagKey, false);
    } catch (_) {}
  }
}
