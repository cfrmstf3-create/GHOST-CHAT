import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// İşletim sisteminin şifreli kasasını kullanan anahtar-değer deposu.
///
/// * Windows → Credential Manager (DPAPI)
/// * Linux   → Secret Service API (libsecret / GNOME Keyring / KWallet)
/// * Android → Keystore destekli EncryptedSharedPreferences
///
/// Kasa erişilemezse (ör. Linux'ta keyring daemon yok) veriler **asla düz
/// metne düşürülmez**; yalnızca bellekte tutulur ve oturum uygulama
/// kapanınca sona erer.
class SecureStorageService {
  SecureStorageService._();
  static final SecureStorageService instance = SecureStorageService._();

  static const FlutterSecureStorage _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
    lOptions: LinuxOptions(),
    wOptions: WindowsOptions(useBackwardCompatibility: false),
  );

  final Map<String, String> _memoryFallback = {};
  bool _vaultAvailable = true;

  /// Kasa çalışıyor mu? (Ayarlar ekranında gösterilir.)
  bool get isVaultAvailable => _vaultAvailable;

  Future<void> write(String key, String value) async {
    _memoryFallback[key] = value;
    if (!_vaultAvailable) return;
    try {
      await _storage.write(key: key, value: value);
    } catch (e) {
      _vaultAvailable = false;
      debugPrint('SecureStorage: OS kasası kullanılamıyor, bellek modu: $e');
    }
  }

  Future<String?> read(String key) async {
    if (_vaultAvailable) {
      try {
        final v = await _storage.read(key: key);
        if (v != null) _memoryFallback[key] = v;
        return v ?? _memoryFallback[key];
      } catch (e) {
        _vaultAvailable = false;
        debugPrint('SecureStorage: okuma hatası, bellek modu: $e');
      }
    }
    return _memoryFallback[key];
  }

  Future<void> delete(String key) async {
    _memoryFallback.remove(key);
    if (!_vaultAvailable) return;
    try {
      await _storage.delete(key: key);
    } catch (_) {}
  }

  Future<void> deleteByPrefix(String prefix) async {
    _memoryFallback.removeWhere((k, _) => k.startsWith(prefix));
    if (!_vaultAvailable) return;
    try {
      final all = await _storage.readAll();
      for (final k in all.keys.where((k) => k.startsWith(prefix))) {
        await _storage.delete(key: k);
      }
    } catch (_) {}
  }
}
