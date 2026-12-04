import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'mssql_api_service.dart';

/// Ghost Chat - KVKK PII Maskelemeli Canlı Hata & Çökme Telemetri Servisi.
///
/// * `SENTRY_DSN` (`--dart-define=SENTRY_DSN=...`) tanımlıysa doğrudan Sentry
///   Store API'sine gönderir.
/// * Ayrıca Ghost Chat backend `/api/telemetry/error` uç noktasına hız-sınırlı
///   (dakikada en fazla 10 rapor) hata özeti iletir.
/// * 6698 KVKK gereği e-posta, JWT/Bearer token ve telefon numaralarını maskeler.
class CrashTelemetryService {
  CrashTelemetryService._();
  static final CrashTelemetryService instance = CrashTelemetryService._();

  static const String _sentryDsn = String.fromEnvironment('SENTRY_DSN');

  @visibleForTesting
  http.Client? httpClientForTest;

  @visibleForTesting
  bool enabled = !kDebugMode;

  final List<DateTime> _recentSent = [];
  static const int _maxPerMinute = 10;

  /// KVKK uyumlu PII maskeleme (e-posta, JWT, Bearer token, telefon).
  static String scrubPii(String input) {
    var out = input;
    out = out.replaceAll(
      RegExp(r'Bearer\s+[A-Za-z0-9\-._~+/]+=*', caseSensitive: false),
      'Bearer [REDACTED]',
    );
    out = out.replaceAll(
      RegExp(r'eyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}'),
      '[JWT_REDACTED]',
    );
    out = out.replaceAll(
      RegExp(r'[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}'),
      '[EMAIL_REDACTED]',
    );
    out = out.replaceAll(
      RegExp(r'\+?\d[\d\s\-]{8,14}\d'),
      '[PHONE_REDACTED]',
    );
    return out;
  }

  /// Sentry DSN'ini parse edip store endpoint + auth header üretir.
  static ({Uri endpoint, String authHeader})? parseSentryDsn(String dsn) {
    final trimmed = dsn.trim();
    if (trimmed.isEmpty) return null;
    try {
      final uri = Uri.parse(trimmed);
      final publicKey = uri.userInfo.split(':').first;
      final segments = uri.pathSegments.where((s) => s.isNotEmpty).toList();
      if (publicKey.isEmpty || segments.isEmpty) return null;
      final projectId = segments.last;
      final endpoint = uri.replace(
        userInfo: '',
        path: '/api/$projectId/store/',
      );
      final authHeader =
          'Sentry sentry_version=7, sentry_client=ghost-chat/4.1.0, sentry_key=$publicKey';
      return (endpoint: endpoint, authHeader: authHeader);
    } catch (_) {
      return null;
    }
  }

  bool _allowSend() {
    final now = DateTime.now();
    _recentSent.removeWhere((t) => now.difference(t).inSeconds >= 60);
    if (_recentSent.length >= _maxPerMinute) return false;
    _recentSent.add(now);
    return true;
  }

  Future<void> captureError(
    Object error, {
    StackTrace? stack,
    String source = 'flutter',
    String? dsnOverride,
  }) async {
    if (!enabled && httpClientForTest == null) return;
    if (!_allowSend()) return;

    final safeMsg = scrubPii('$error');
    final safeStack = stack != null
        ? scrubPii(stack.toString()).split('\n').take(12).join('\n')
        : '';

    final client = httpClientForTest ?? http.Client();
    try {
      // 1. Sentry DSN varsa doğrudan Sentry'ye gönder
      final sentryTarget = parseSentryDsn(dsnOverride ?? _sentryDsn);
      if (sentryTarget != null) {
        await client
            .post(
              sentryTarget.endpoint,
              headers: {
                'Content-Type': 'application/json',
                'X-Sentry-Auth': sentryTarget.authHeader,
              },
              body: jsonEncode({
                'platform': 'other',
                'level': 'error',
                'release': 'ghost-chat@4.1.0',
                'message': safeMsg.length > 400 ? safeMsg.substring(0, 400) : safeMsg,
                'tags': {
                  'source': source,
                  'platform': kIsWeb ? 'web' : defaultTargetPlatform.name,
                },
                'extra': {'stack': safeStack},
              }),
            )
            .timeout(const Duration(seconds: 4));
      }

      // 2. Ghost Chat backend /api/telemetry/error
      await client
          .post(
            Uri.parse('${MssqlApiService.baseUrl}/api/telemetry/error'),
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode({
              'message': safeMsg.length > 400 ? safeMsg.substring(0, 400) : safeMsg,
              'stack': safeStack,
              'source': source,
              'platform': kIsWeb ? 'web' : defaultTargetPlatform.name,
              'version': '4.1.0',
            }),
          )
          .timeout(const Duration(seconds: 4));
    } catch (_) {
      // Telemetri asla uygulamayı çökertmemeli
    } finally {
      if (httpClientForTest == null) client.close();
    }
  }

  @visibleForTesting
  void resetForTest() {
    _recentSent.clear();
    httpClientForTest = null;
    enabled = !kDebugMode;
  }
}
