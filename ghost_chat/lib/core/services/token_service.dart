import 'dart:convert';
import 'dart:math';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'firestore_rest.dart';

/// Token service for managing short-lived access tokens and refresh token rotation.
///
/// Access tokens: 15-30 minutes lifespan (JWT format)
/// Refresh tokens: 30 days lifespan (secure random)
/// All tokens stored in flutter_secure_storage
class TokenService {
  static final TokenService instance = TokenService._();
  TokenService._();

  final _storage = const FlutterSecureStorage(
    aOptions: AndroidOptions(),
  );

  static const String _accessTokenKey = 'ghost_access_token';
  static const String _refreshTokenKey = 'ghost_refresh_token';
  static const String _accessTokenExpiryKey = 'ghost_access_token_expiry';
  static const String _uidKey = 'auth_uid';
  static const String _sessionIdKey = 'auth_session_id';
  static const Duration _accessTokenDuration = Duration(minutes: 30);

  /// Generates a JWT access token with given uid and expiry duration
  String generateAccessToken(String uid, {Duration? expiry}) {
    final duration = expiry ?? _accessTokenDuration;
    final now = DateTime.now();
    final expiryTime = now.add(duration);

    // Simple JWT payload (in production, this should be signed by backend)
    final payload = {
      'uid': uid,
      'iat': now.millisecondsSinceEpoch ~/ 1000,
      'exp': expiryTime.millisecondsSinceEpoch ~/ 1000,
      'type': 'access',
    };

    // Base64 encode (simplified JWT - should be signed in production)
    final header = base64Url
        .encode(utf8.encode(jsonEncode({'typ': 'JWT', 'alg': 'HS256'})));
    final body = base64Url.encode(utf8.encode(jsonEncode(payload)));
    final signature = _generateSignature('$header.$body');

    return '$header.$body.$signature';
  }

  /// Generates a secure random refresh token
  String generateRefreshToken() {
    final random = Random.secure();
    final bytes = List<int>.generate(32, (_) => random.nextInt(256));
    return base64Url.encode(bytes);
  }

  /// Stores access token, refresh token, and uid securely
  Future<void> storeTokens(String accessToken, String refreshToken,
      {String? uid}) async {
    try {
      if (accessToken.isEmpty || refreshToken.isEmpty) {
        debugPrint('❌ Cannot store empty tokens');
        return;
      }
      final futures = [
        _storage.write(key: _accessTokenKey, value: accessToken),
        _storage.write(key: _refreshTokenKey, value: refreshToken),
        _storage.write(
          key: _accessTokenExpiryKey,
          value: DateTime.now().add(_accessTokenDuration).toIso8601String(),
        ),
      ];
      if (uid != null && uid.isNotEmpty) {
        futures.add(_storage.write(key: _uidKey, value: uid));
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
      await _storage.write(key: _uidKey, value: uid);
      debugPrint('✅ UID saved successfully');
    } catch (e) {
      debugPrint('❌ Error saving uid: $e');
      rethrow;
    }
  }

  /// Gets the stored UID (does NOT decode the JWT)
  Future<String?> getStoredUid() async {
    try {
      return await _storage.read(key: _uidKey);
    } catch (e) {
      debugPrint('Error reading stored uid: $e');
      return null;
    }
  }

  /// Saves the current session ID for remote invalidation check
  Future<void> saveSessionId(String sessionId) async {
    try {
      await _storage.write(key: _sessionIdKey, value: sessionId);
    } catch (e) {
      debugPrint('Error saving session id: $e');
    }
  }

  /// Gets the stored session ID
  Future<String?> getStoredSessionId() async {
    try {
      return await _storage.read(key: _sessionIdKey);
    } catch (e) {
      debugPrint('Error reading stored session id: $e');
      return null;
    }
  }

  /// Gets current access token or refreshes if expired
  Future<String?> getAccessToken() async {
    try {
      final token = await _storage.read(key: _accessTokenKey);
      if (token == null || token.isEmpty) return null;

      // Check if expired with improved validation
      final expiryStr = await _storage.read(key: _accessTokenExpiryKey);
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
      final refreshToken = await _storage.read(key: _refreshTokenKey);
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
      // Verify the refresh token matches what we stored locally
      final storedRefresh = await _storage.read(key: _refreshTokenKey);
      if (storedRefresh != refreshToken) {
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
          if (storedHash != currentHash) {
            debugPrint(
                '❌ Refresh token hash mismatch - token may be compromised');
            await clearTokens();
            return null;
          }
        }
      }

      // Generate new access token
      final newAccessToken = generateAccessToken(uid);
      await _storage.write(key: _accessTokenKey, value: newAccessToken);
      await _storage.write(
        key: _accessTokenExpiryKey,
        value: DateTime.now().add(_accessTokenDuration).toIso8601String(),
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
      await Future.wait([
        _storage.delete(key: _accessTokenKey),
        _storage.delete(key: _refreshTokenKey),
        _storage.delete(key: _accessTokenExpiryKey),
        _storage.delete(key: _uidKey),
        _storage.delete(key: _sessionIdKey),
      ]);
    } catch (e) {
      debugPrint('Error clearing tokens: $e');
    }
  }

  /// Gets refresh token
  Future<String?> getRefreshToken() async {
    try {
      return await _storage.read(key: _refreshTokenKey);
    } catch (e) {
      debugPrint('Error getting refresh token: $e');
      return null;
    }
  }

  /// Simple signature generation (in production use proper HMAC-SHA256)
  String _generateSignature(String data) {
    final bytes = utf8.encode(data);
    final digest = sha256.convert(bytes);
    return base64Url.encode(digest.bytes);
  }

  /// Hashes a refresh token for storage in Firestore
  String hashRefreshToken(String token) {
    final bytes = utf8.encode(token);
    final digest = sha256.convert(bytes);
    return digest.toString();
  }
}
