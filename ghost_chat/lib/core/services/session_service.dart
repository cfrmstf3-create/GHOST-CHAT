import 'dart:io' show Platform;
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';
import '../models/session_model.dart';
import 'token_service.dart';
import 'firestore_rest.dart';

/// Session service for device tracking and session management.
///
/// Each login creates a unique session document in Firestore users/{uid}/sessions/{sessionId}.
/// Sessions include device info, IP (best-effort), and last activity timestamp.
class SessionService {
  static final SessionService instance = SessionService._();
  SessionService._();

  final _deviceInfo = DeviceInfoPlugin();
  String? _currentSessionId;

  static const String _sessionIdKey = 'current_session_id';
  final _storage = const FlutterSecureStorage(
    aOptions: AndroidOptions(),
  );

  String? get currentSessionId => _currentSessionId;

  /// Creates a new session for the user
  Future<String> createSession(String uid) async {
    try {
      final sessionId = _generateSessionId();
      final deviceInfo = await _collectDeviceInfo();
      final refreshToken = TokenService.instance.generateRefreshToken();
      final refreshTokenHash =
          TokenService.instance.hashRefreshToken(refreshToken);

      final session = SessionModel(
        sessionId: sessionId,
        deviceType: deviceInfo['deviceType'] ?? 'unknown',
        deviceName: deviceInfo['deviceName'] ?? 'Unknown Device',
        appVersion: deviceInfo['appVersion'] ?? '1.0.0',
        ipAddress: await _getIpAddress(),
        location: null, // Could be enhanced with geolocation API
        createdAt: DateTime.now(),
        lastActive: DateTime.now(),
        refreshTokenHash: refreshTokenHash,
      );

      // Store session in Firestore
      await FirestoreRest.setDoc(
          'users/$uid/sessions', sessionId, session.toJson());

      _currentSessionId = sessionId;
      // Persist session ID and link it in TokenService
      await _storage.write(key: _sessionIdKey, value: sessionId);
      await TokenService.instance.saveSessionId(sessionId);

      return sessionId;
    } catch (e) {
      debugPrint('Error creating session: $e');
      // Fallback session ID if Firestore unavailable
      final fallback = _generateSessionId();
      _currentSessionId = fallback;
      await _storage
          .write(key: _sessionIdKey, value: fallback)
          .catchError((_) {});
      return fallback;
    }
  }

  /// Returns the current session ID, loading from secure storage if needed
  Future<String?> getCurrentSessionId() async {
    if (_currentSessionId != null) return _currentSessionId;
    try {
      _currentSessionId = await _storage.read(key: _sessionIdKey);
      return _currentSessionId;
    } catch (e) {
      debugPrint('Error reading session ID from storage: $e');
      return null;
    }
  }

  /// Gets all sessions for a user
  Future<List<SessionModel>> getAllSessions(String uid) async {
    try {
      final docs = await FirestoreRest.query('users/$uid/sessions');
      return docs.map((doc) => SessionModel.fromJson(doc)).toList()
        ..sort((a, b) => b.lastActive.compareTo(a.lastActive));
    } catch (e) {
      debugPrint('Error getting sessions: $e');
      return [];
    }
  }

  /// Updates last active timestamp for session
  Future<void> updateSessionActivity(String uid, String sessionId) async {
    try {
      await FirestoreRest.setDoc(
        'users/$uid/sessions',
        sessionId,
        {'lastActive': DateTime.now().toIso8601String()},
        merge: true,
      );
    } catch (e) {
      debugPrint('Error updating session activity: $e');
    }
  }

  /// Revokes a specific session (soft-delete for remote invalidation)
  Future<void> revokeSession(String uid, String sessionId) async {
    try {
      // Soft-delete: Mark as revoked instead of deleting
      await FirestoreRest.setDoc(
        'users/$uid/sessions',
        sessionId,
        {
          'revokedAt': DateTime.now().toIso8601String(),
          'refreshTokenHash': null, // Invalidate token immediately
        },
        merge: true,
      );

      // Revoke associated tokens if it's the current session
      if (sessionId == _currentSessionId) {
        await TokenService.instance.revokeToken(sessionId);
        _currentSessionId = null;
        await _storage.delete(key: _sessionIdKey).catchError((_) {});
      }

      debugPrint('✅ Session $sessionId revoked for user $uid');
    } catch (e) {
      debugPrint('Error revoking session: $e');
      rethrow;
    }
  }

  /// Revokes all sessions except the current one
  Future<void> revokeAllOtherSessions(
      String uid, String currentSessionId) async {
    try {
      final sessions = await getAllSessions(uid);
      for (final session in sessions) {
        if (session.sessionId != currentSessionId) {
          await revokeSession(uid, session.sessionId);
        }
      }
    } catch (e) {
      debugPrint('Error revoking all other sessions: $e');
      rethrow;
    }
  }

  /// Collects device information
  Future<Map<String, String>> _collectDeviceInfo() async {
    String appVersion = '1.0.0';
    try {
      final pkgInfo = await PackageInfo.fromPlatform();
      appVersion = '${pkgInfo.version}+${pkgInfo.buildNumber}';
    } catch (_) {}

    try {
      if (kIsWeb) {
        final webInfo = await _deviceInfo.webBrowserInfo;
        return {
          'deviceType': 'web',
          'deviceName':
              '${webInfo.browserName} ${webInfo.platform ?? ''}'.trim(),
          'appVersion': appVersion,
        };
      }

      if (Platform.isAndroid) {
        final androidInfo = await _deviceInfo.androidInfo;
        return {
          'deviceType': 'android',
          'deviceName': '${androidInfo.brand} ${androidInfo.model}',
          'appVersion': appVersion,
        };
      }

      if (Platform.isIOS) {
        final iosInfo = await _deviceInfo.iosInfo;
        return {
          'deviceType': 'ios',
          'deviceName': '${iosInfo.name} (${iosInfo.model})',
          'appVersion': appVersion,
        };
      }

      if (Platform.isLinux) {
        final linuxInfo = await _deviceInfo.linuxInfo;
        return {
          'deviceType': 'linux',
          'deviceName': linuxInfo.prettyName,
          'appVersion': appVersion,
        };
      }

      if (Platform.isWindows) {
        final windowsInfo = await _deviceInfo.windowsInfo;
        return {
          'deviceType': 'windows',
          'deviceName': windowsInfo.computerName,
          'appVersion': appVersion,
        };
      }

      if (Platform.isMacOS) {
        final macInfo = await _deviceInfo.macOsInfo;
        return {
          'deviceType': 'macos',
          'deviceName': macInfo.computerName,
          'appVersion': appVersion,
        };
      }
    } catch (e) {
      debugPrint('Error collecting device info: $e');
    }

    return {
      'deviceType': 'unknown',
      'deviceName': 'Unknown Device',
      'appVersion': appVersion,
    };
  }

  /// Gets IP address with fallback services (best-effort, may fail)
  static const List<String> _ipServices = [
    'https://api.ipify.org?format=json',
    'https://icanhazip.com',
    'https://ifconfig.me/ip',
  ];

  Future<String?> _getIpAddress() async {
    for (int i = 0; i < _ipServices.length; i++) {
      final serviceUrl = _ipServices[i];
      try {
        final response = await http
            .get(Uri.parse(serviceUrl))
            .timeout(const Duration(seconds: 3));

        if (response.statusCode == 200) {
          String? ip;

          if (serviceUrl.contains('ipify')) {
            // parse {"ip":"x.x.x.x"}
            final json = response.body;
            final start = json.indexOf('"ip":"') + 6;
            final end = json.indexOf('"', start);
            if (start > 5 && end > start) {
              ip = json.substring(start, end);
            }
          } else {
            // Plain text response
            ip = response.body.trim();
          }

          // Validate IP format
          if (ip != null && _isValidIp(ip)) {
            debugPrint('✅ IP fetched from ${Uri.parse(serviceUrl).host}: $ip');
            return ip;
          }
        }
      } catch (e) {
        debugPrint('IP fetch failed from $serviceUrl: $e');
        if (i < _ipServices.length - 1) {
          debugPrint('   Trying next service...');
        }
      }
    }

    debugPrint('⚠️ All IP services failed, proceeding with null');
    return null;
  }

  /// Validates IPv4 or IPv6 format
  bool _isValidIp(String ip) {
    // IPv4 validation
    final ipv4 = RegExp(r'^(\d{1,3}\.){3}\d{1,3}$');
    if (ipv4.hasMatch(ip)) {
      final parts = ip.split('.');
      return parts.every(
          (part) => int.tryParse(part) != null && int.parse(part) <= 255);
    }

    // IPv6 validation (basic)
    if (ip.contains(':')) {
      return ip.split(':').length >= 3; // Simplified check
    }

    return false;
  }

  /// Generates a unique session ID
  String _generateSessionId() {
    const chars = 'abcdefghijklmnopqrstuvwxyz0123456789';
    final random = Random.secure();
    final timestamp = DateTime.now().millisecondsSinceEpoch.toString();
    final randomPart =
        List.generate(16, (_) => chars[random.nextInt(chars.length)]).join();
    return 'sess_${timestamp}_$randomPart';
  }

  /// Clears current session ID
  Future<void> clearCurrentSession() async {
    _currentSessionId = null;
    try {
      await _storage.delete(key: _sessionIdKey);
    } catch (e) {
      debugPrint('Error clearing session ID from storage: $e');
    }
  }
}
