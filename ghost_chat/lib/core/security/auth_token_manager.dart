import 'dart:async';
import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart' show debugPrint;

import 'pinned_http_client.dart';
import 'secure_storage_service.dart';

/// Kısa ömürlü Access Token (Firebase ID Token / JWT) + uzun ömürlü
/// Refresh Token yöneticisi.
///
/// * Token'lar **yalnızca** OS şifreli kasasında ([SecureStorageService])
///   saklanır; SharedPreferences veya düz dosyaya asla yazılmaz.
/// * Access token süresi dolmadan 5 dk önce sessizce yenilenir
///   (`securetoken.googleapis.com`).
/// * Eşzamanlı istekler tek bir yenileme işlemini paylaşır.
class AuthTokenManager {
  AuthTokenManager._();
  static final AuthTokenManager instance = AuthTokenManager._();

  static const String _apiKey = 'AIzaSyCck-ZZg8qWRthly8gs4JSQbF9M8_AYkIQ';
  static const String _kId = 'auth.id_token';
  static const String _kRefresh = 'auth.refresh_token';
  static const String _kExpiry = 'auth.expiry';
  static const String _kUid = 'auth.uid';
  static const Duration _refreshMargin = Duration(minutes: 5);

  String? _idToken;
  String? _refreshToken;
  String? _uid;
  DateTime? _expiry;
  bool _loaded = false;
  Future<String?>? _inflightRefresh;

  String? get uid => _uid;
  bool get hasSession =>
      (_refreshToken ?? '').isNotEmpty || (_idToken ?? '').isNotEmpty;

  Future<void> _ensureLoaded() async {
    if (_loaded) return;
    final s = SecureStorageService.instance;
    _idToken = await s.read(_kId);
    _refreshToken = await s.read(_kRefresh);
    _uid = await s.read(_kUid);
    final e = await s.read(_kExpiry);
    _expiry = e == null ? null : DateTime.tryParse(e);
    _loaded = true;
  }

  /// Firebase Auth REST yanıtından (signIn / signUp / token) oturumu kaydeder.
  Future<void> saveFromAuthResponse(Map<String, dynamic> data) async {
    final id = (data['idToken'] ?? data['id_token']) as String?;
    final refresh = (data['refreshToken'] ?? data['refresh_token']) as String?;
    final uid = (data['localId'] ?? data['user_id']) as String?;
    final expiresIn =
        int.tryParse('${data['expiresIn'] ?? data['expires_in'] ?? 3600}') ?? 3600;
    if (id == null || id.isEmpty) return;

    await _ensureLoaded();
    final userChanged = uid != null && uid.isNotEmpty && _uid != null && uid != _uid;
    _idToken = id;
    if (refresh != null && refresh.isNotEmpty) {
      _refreshToken = refresh;
    } else if (userChanged) {
      _refreshToken = null;
    }
    if (uid != null && uid.isNotEmpty) {
      _uid = uid;
    }
    _expiry = DateTime.now().add(Duration(seconds: expiresIn));
    _loaded = true;

    final s = SecureStorageService.instance;
    await s.write(_kId, id);
    if (refresh != null && refresh.isNotEmpty) {
      await s.write(_kRefresh, refresh);
    } else if (userChanged) {
      await s.delete(_kRefresh);
    }
    await s.write(_kExpiry, _expiry!.toIso8601String());
    if (_uid != null && _uid!.isNotEmpty) await s.write(_kUid, _uid!);
  }

  /// Geçerli bir access token döndürür; gerekirse yeniler.
  /// Oturum yoksa `null` döner (istek anonim gider).
  Future<String?> getValidIdToken() async {
    // Yerel Firebase SDK aktifse (Windows/Android) token'ı oradan al.
    try {
      final u = FirebaseAuth.instance.currentUser;
      if (u != null) return await u.getIdToken();
    } catch (_) {}

    await _ensureLoaded();
    if ((_refreshToken ?? '').isEmpty) return _idToken;

    final exp = _expiry;
    if (_idToken != null &&
        exp != null &&
        DateTime.now().isBefore(exp.subtract(_refreshMargin))) {
      return _idToken;
    }
    return _inflightRefresh ??= _refresh().whenComplete(() {
      _inflightRefresh = null;
    });
  }

  Future<String?> _refresh() async {
    try {
      final res = await SecureHttp.client.post(
        Uri.parse('https://securetoken.googleapis.com/v1/token?key=$_apiKey'),
        headers: {'Content-Type': 'application/x-www-form-urlencoded'},
        body: 'grant_type=refresh_token&refresh_token='
            '${Uri.encodeQueryComponent(_refreshToken!)}',
      );
      if (res.statusCode != 200) {
        debugPrint('AuthTokenManager: yenileme başarısız ${res.statusCode}');
        if (res.statusCode == 400) {
          // Refresh token iptal edilmiş / şifre değişmiş → oturumu kapat.
          await clear();
        }
        return null;
      }
      await saveFromAuthResponse(
          Map<String, dynamic>.from(jsonDecode(res.body) as Map));
      return _idToken;
    } catch (e) {
      debugPrint('AuthTokenManager: yenileme hatası $e');
      return _idToken;
    }
  }

  /// Çıkışta tüm token'ları kasadan siler.
  Future<void> clear() async {
    _idToken = null;
    _refreshToken = null;
    _expiry = null;
    _uid = null;
    _loaded = true;
    await SecureStorageService.instance.deleteByPrefix('auth.');
  }
}
