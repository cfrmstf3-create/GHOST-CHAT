import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import '../security/secure_storage_service.dart';
import 'firestore_rest.dart';

/// Token service for managing short-lived access tokens and refresh token rotation.
///
/// Access tokens: 15-30 minutes lifespan (HS256-signed JWT format)
/// Refresh tokens: 30 days lifespan (secure random)
/// All tokens and the 256-bit HMAC signing secret are stored in [SecureStorageService].
class TokenService {
  static final TokenService instance = TokenService._();
  TokenService._();

  static const String _accessTokenKey = 'ghost_access_token';
  static const String _refreshTokenKey = 'ghost_refresh_token';
  static const String _accessTokenExpiryKey = 'ghost_access_token_expiry';
  static const String _uidKey = 'auth_uid';
  static const String _sessionIdKey = 'auth_session_id';
  static const String _hmacSecretKey = 'ghost_token_hmac_secret';
  static const Duration _accessTokenDuration = Duration(minutes: 30);

  List<int>? _hmacSecretBytes;
  final List<List<int>> _ephemeralFallbackSecrets = [];
  Future<void>? _initFuture;

  void _addEphemeralFallback(List<int> secret) {
    if (_ephemeralFallbackSecrets.any((s) => _constantTimeBytesEquals(s, secret))) {
      return;
    }
    if (_ephemeralFallbackSecrets.length >= 4) {
      _ephemeralFallbackSecrets.removeAt(0);
    }
    _ephemeralFallbackSecrets.add(secret);
  }

  /// Loads or generates the 256-bit device HMAC secret from [SecureStorageService].
  Future<void> init() => _initFuture ??= _initInternal();

  Future<void> _initInternal() async {
    try {
      final storage = SecureStorageService.instance;
      final stored = await storage.read(_hmacSecretKey);
      if (stored != null && stored.isNotEmpty) {
        final decoded = _tryDecodeB64Url(stored);
        if (decoded != null && decoded.length == 32) {
          final previous = _hmacSecretBytes;
          if (previous != null && !_constantTimeBytesEquals(previous, decoded)) {
            _addEphemeralFallback(previous);
          }
          _hmacSecretBytes = decoded;
          return;
        }
      }
      final bytes = _hmacSecretBytes ?? _generateRandomBytes(32);
      _hmacSecretBytes = bytes;
      await storage.write(_hmacSecretKey, _b64UrlEncode(bytes));
    } catch (e) {
      debugPrint('TokenService init error: $e');
      _hmacSecretBytes ??= _generateRandomBytes(32);
    } finally {
      _initFuture = null;
    }
  }

  List<int> _getOrCreateSyncSecretBytes() {
    final existing = _hmacSecretBytes;
    if (existing != null) return existing;
    final bytes = _generateRandomBytes(32);
    _hmacSecretBytes = bytes;
    unawaited(init());
    return bytes;
  }

  static List<int> _generateRandomBytes(int length) {
    final random = Random.secure();
    return List<int>.generate(length, (_) => random.nextInt(256));
  }

  static String _b64UrlEncode(List<int> bytes) =>
      base64Url.encode(bytes).replaceAll('=', '');

  static List<int>? _tryDecodeB64Url(String input) {
    try {
      return base64Url.decode(base64Url.normalize(input));
    } catch (_) {
      return null;
    }
  }

  static bool _constantTimeBytesEquals(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a[i] ^ b[i];
    }
    return diff == 0;
  }

  static bool _constantTimeStringEquals(String a, String b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
    }
    return diff == 0;
  }

  @visibleForTesting
  void resetForTesting({bool clearSecret = true}) {
    _initFuture = null;
    if (clearSecret) {
      _hmacSecretBytes = null;
      _ephemeralFallbackSecrets.clear();
    }
  }

  /// Generates a synchronous HS256-signed JWT access token with given uid and expiry duration.
  String generateAccessToken(String uid, {Duration? expiry}) {
    final duration = expiry ?? _accessTokenDuration;
    final now = DateTime.now();
    final expiryTime = now.add(duration);

    final payload = {
      'uid': uid,
      'iat': now.millisecondsSinceEpoch ~/ 1000,
      'exp': expiryTime.millisecondsSinceEpoch ~/ 1000,
      'type': 'access',
    };

    final header = _b64UrlEncode(
      utf8.encode(jsonEncode({'typ': 'JWT', 'alg': 'HS256'})),
    );
    final body = _b64UrlEncode(utf8.encode(jsonEncode(payload)));
    final signature = _generateSignature('$header.$body');

    return '$header.$body.$signature';
  }

  /// Verifies an HS256-signed access token's signature, header, and expiration.
  /// Returns decoded payload claims if valid, or `null` if tampered/malformed/expired.
  Map<String, dynamic>? verifyAccessToken(String token) {
    if (token.isEmpty) return null;
    final parts = token.split('.');
    if (parts.length != 3) return null;
    final headerB64 = parts[0];
    final bodyB64 = parts[1];
    final sigB64 = parts[2];
    if (headerB64.isEmpty || bodyB64.isEmpty || sigB64.isEmpty) return null;

    final headerBytes = _tryDecodeB64Url(headerB64);
    final bodyBytes = _tryDecodeB64Url(bodyB64);
    final sigBytes = _tryDecodeB64Url(sigB64);
    if (headerBytes == null || bodyBytes == null || sigBytes == null) {
      return null;
    }

    try {
      final headerObj = jsonDecode(utf8.decode(headerBytes));
      if (headerObj is! Map) return null;
      if (headerObj['typ'] != 'JWT' || headerObj['alg'] != 'HS256') {
        return null;
      }

      if (!_verifyHmacSignature('$headerB64.$bodyB64', sigBytes)) {
        return null;
      }

      final bodyObj = jsonDecode(utf8.decode(bodyBytes));
      if (bodyObj is! Map) return null;
      final claims = Map<String, dynamic>.from(bodyObj);

      final uid = claims['uid'];
      final type = claims['type'];
      final exp = claims['exp'];
      final iat = claims['iat'];
      if (uid is! String || uid.isEmpty) return null;
      if (type != 'access') return null;
      if (exp is! int || iat is! int) return null;

      final nowSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      if (nowSec >= exp) return null;

      return claims;
    } catch (_) {
      return null;
    }
  }

  /// Generates a secure random refresh token
  String generateRefreshToken() {
    return base64Url.encode(_generateRandomBytes(32));
  }

  /// Stores access token, refresh token, and uid securely
  Future<void> storeTokens(String accessToken, String refreshToken,
      {String? uid}) async {
    try {
      await init();
      if (accessToken.isEmpty || refreshToken.isEmpty) {
        debugPrint('❌ Cannot store empty tokens');
        return;
      }
      final storage = SecureStorageService.instance;
      final futures = [
        storage.write(_accessTokenKey, accessToken),
        storage.write(_refreshTokenKey, refreshToken),
        storage.write(
          _accessTokenExpiryKey,
          DateTime.now().add(_accessTokenDuration).toIso8601String(),
        ),
      ];
      final effectiveUid = (uid != null && uid.isNotEmpty)
          ? uid
          : verifyAccessToken(accessToken)?['uid'] as String?;
      if (effectiveUid != null && effectiveUid.isNotEmpty) {
        futures.add(storage.write(_uidKey, effectiveUid));
      }
      await Future.wait(futures);
      debugPrint('✅ Tokens stored successfully');
    } catch (e) {
      debugPrint('❌ Error storing tokens: $e');
      rethrow;
    }
  }

  /// Saves the authenticated user UID for later token refresh
  Future<void> saveUid(String uid) async {
    try {
      if (uid.isEmpty) {
        debugPrint('❌ Cannot save empty UID');
        return;
      }
      await SecureStorageService.instance.write(_uidKey, uid);
      debugPrint('✅ UID saved successfully');
    } catch (e) {
      debugPrint('❌ Error saving uid: $e');
      rethrow;
    }
  }

  /// Gets the stored UID (does NOT decode the JWT)
  Future<String?> getStoredUid() async {
    try {
      return await SecureStorageService.instance.read(_uidKey);
    } catch (e) {
      debugPrint('Error reading stored uid: $e');
      return null;
    }
  }

  /// Saves the current session ID for remote invalidation check
  Future<void> saveSessionId(String sessionId) async {
    try {
      await SecureStorageService.instance.write(_sessionIdKey, sessionId);
    } catch (e) {
      debugPrint('Error saving session id: $e');
    }
  }

  /// Gets the stored session ID
  Future<String?> getStoredSessionId() async {
    try {
      return await SecureStorageService.instance.read(_sessionIdKey);
    } catch (e) {
      debugPrint('Error reading stored session id: $e');
      return null;
    }
  }

  /// Gets current access token or refreshes if expired
  Future<String?> getAccessToken() async {
    try {
      await init();
      final storage = SecureStorageService.instance;
      final token = await storage.read(_accessTokenKey);
      if (token == null || token.isEmpty) return null;

      // Check if expired with improved validation
      final expiryStr = await storage.read(_accessTokenExpiryKey);
      if (expiryStr != null && expiryStr.isNotEmpty) {
        final expiry = DateTime.tryParse(expiryStr);
        if (expiry != null) {
          final now = DateTime.now();
          // Add 30 second buffer to prevent edge cases
          if (now.isBefore(expiry.subtract(const Duration(seconds: 30)))) {
            return token;
          }
        }
      }

      // Try to refresh token if expired or no expiry found
      final refreshToken = await storage.read(_refreshTokenKey);
      if (refreshToken != null && refreshToken.isNotEmpty) {
        return await refreshAccessToken(refreshToken);
      }

      debugPrint('⚠️ No valid tokens found');
      return null;
    } catch (e) {
      debugPrint('❌ Error getting access token: $e');
      return null;
    }
  }

  /// Exchanges refresh token for new access token.
  /// Checks Firestore session existence to detect remote revocation.
  Future<String?> refreshAccessToken(String refreshToken) async {
    try {
      await init();
      final storage = SecureStorageService.instance;
      // Verify the refresh token matches what we stored locally
      final storedRefresh = await storage.read(_refreshTokenKey);
      if (storedRefresh == null ||
          !_constantTimeStringEquals(storedRefresh, refreshToken)) {
        return null;
      }

      // Read UID from secure storage — NEVER decode an expired JWT
      final uid = await getStoredUid();
      if (uid == null || uid.isEmpty) return null;

      // Check if the session still exists and is not revoked (remote revocation guard)
      final sessionId = await getStoredSessionId();
      if (sessionId != null && sessionId.isNotEmpty) {
        final sessionDoc =
            await FirestoreRest.getDoc('users/$uid/sessions', sessionId);

        if (sessionDoc == null) {
          // Session was deleted remotely — clear all local state
          debugPrint('❌ Session not found - may have been deleted');
          await clearTokens();
          return null;
        }

        // Check if session was revoked
        if (sessionDoc['revokedAt'] != null) {
          debugPrint(
              '❌ Session revoked remotely at ${sessionDoc['revokedAt']}');
          await clearTokens();
          return null;
        }

        // Verify the refresh token hash matches the session document
        final storedHash = sessionDoc['refreshTokenHash'] as String?;
        if (storedHash != null && storedHash.isNotEmpty) {
          final currentHash = hashRefreshToken(refreshToken);
          if (!_constantTimeStringEquals(storedHash, currentHash)) {
            debugPrint(
                '❌ Refresh token hash mismatch - token may be compromised');
            await clearTokens();
            return null;
          }
        }
      }

      // Generate new access token
      final newAccessToken = generateAccessToken(uid);
      await storage.write(_accessTokenKey, newAccessToken);
      await storage.write(
        _accessTokenExpiryKey,
        DateTime.now().add(_accessTokenDuration).toIso8601String(),
      );

      return newAccessToken;
    } catch (e) {
      debugPrint('Error refreshing access token: $e');
      return null;
    }
  }

  /// Revokes tokens for specific session (clears all local token storage)
  Future<void> revokeToken(String sessionId) async {
    await clearTokens();
  }

  /// Clears all stored tokens and identity data
  Future<void> clearTokens() async {
    try {
      final storage = SecureStorageService.instance;
      await Future.wait([
        storage.delete(_accessTokenKey),
        storage.delete(_refreshTokenKey),
        storage.delete(_accessTokenExpiryKey),
        storage.delete(_uidKey),
        storage.delete(_sessionIdKey),
      ]);
    } catch (e) {
      debugPrint('Error clearing tokens: $e');
    }
  }

  /// Gets refresh token
  Future<String?> getRefreshToken() async {
    try {
      return await SecureStorageService.instance.read(_refreshTokenKey);
    } catch (e) {
      debugPrint('Error getting refresh token: $e');
      return null;
    }
  }

  List<int> _computeHmacBytesWith(List<int> secret, String data) {
    final hmac = Hmac(sha256, secret);
    return hmac.convert(utf8.encode(data)).bytes;
  }

  bool _verifyHmacSignature(String signingInput, List<int> sigBytes) {
    final primary = _getOrCreateSyncSecretBytes();
    if (_constantTimeBytesEquals(
      sigBytes,
      _computeHmacBytesWith(primary, signingInput),
    )) {
      return true;
    }
    for (final fallback in _ephemeralFallbackSecrets) {
      if (_constantTimeBytesEquals(
        sigBytes,
        _computeHmacBytesWith(fallback, signingInput),
      )) {
        return true;
      }
    }
    return false;
  }

  /// Generates an HMAC-SHA256 signature keyed by the 256-bit device secret.
  String _generateSignature(String data) {
    final secret = _getOrCreateSyncSecretBytes();
    return _b64UrlEncode(_computeHmacBytesWith(secret, data));
  }

  /// Hashes a refresh token for storage in Firestore
  String hashRefreshToken(String token) {
    final bytes = utf8.encode(token);
    final digest = sha256.convert(bytes);
    return digest.toString();
  }
}
