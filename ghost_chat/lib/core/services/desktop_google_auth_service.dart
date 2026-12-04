import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:url_launcher/url_launcher.dart';

/// Masaüstü (Windows / Linux / macOS) için tarayıcı tabanlı gerçek Google OAuth 2.0 sonucu.
class DesktopGoogleAuthResult {
  final String? idToken;
  final String? accessToken;
  final String? firebaseIdToken;
  final String? firebaseRefreshToken;
  final String? email;
  final String? displayName;
  final String? photoUrl;

  const DesktopGoogleAuthResult({
    this.idToken,
    this.accessToken,
    this.firebaseIdToken,
    this.firebaseRefreshToken,
    this.email,
    this.displayName,
    this.photoUrl,
  });

  bool get hasTokens =>
      (idToken != null && idToken!.isNotEmpty) ||
      (accessToken != null && accessToken!.isNotEmpty);
}

/// Windows/Linux masaüstünde klasik tarayıcı yönlendirmeli gerçek Google ile Giriş.
///
/// 1. `http://127.0.0.1:<rastgele_port>/callback` üzerinde tek kullanımlık yerel HTTP
///    sunucusu başlatır (CSRF `state` korumalı).
/// 2. Kullanıcının varsayılan tarayıcısında resmi Google Hesap Seçici sayfasını açar
///    (`https://ghost-chat-ae9f9.web.app/auth-desktop.html` veya tanımlıysa doğrudan
///    `GOOGLE_DESKTOP_CLIENT_ID` ile `accounts.google.com`).
/// 3. Kullanıcı Google hesabını seçtiğinde tarayıcı token'ları `127.0.0.1` üzerine geri
///    döner ve uygulama Firebase Auth oturumunu otomatik tamamlar.
class DesktopGoogleAuthService {
  DesktopGoogleAuthService._();

  static const String _desktopClientId =
      String.fromEnvironment('GOOGLE_DESKTOP_CLIENT_ID');
  static const String _authBridgeBaseUrl = String.fromEnvironment(
    'GHOST_AUTH_BRIDGE_URL',
    defaultValue: 'https://ghost-chat-ae9f9.web.app/auth-desktop.html',
  );

  static String _randomState() {
    final rng = Random.secure();
    const chars = 'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789';
    return List.generate(32, (_) => chars[rng.nextInt(chars.length)]).join();
  }

  /// Klasik tarayıcı yönlendirmeli Google girişini başlatır ve sonucu bekler.
  static Future<DesktopGoogleAuthResult?> signInWithBrowser({
    Duration timeout = const Duration(minutes: 3),
  }) async {
    if (kIsWeb) return null;

    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final port = server.port;
    final state = _randomState();
    final completer = Completer<DesktopGoogleAuthResult?>();

    final redirectUri = 'http://127.0.0.1:$port/callback';

    // Doğrudan Desktop OAuth Client ID verilmişse accounts.google.com'a,
    // yoksa yetkili Firebase Hosting köprüsüne (ghost-chat-ae9f9.web.app) yönlendir.
    final Uri authUri = _desktopClientId.isNotEmpty
        ? Uri.https('accounts.google.com', '/o/oauth2/v2/auth', {
            'client_id': _desktopClientId,
            'redirect_uri': redirectUri,
            'response_type': 'token id_token',
            'scope': 'openid email profile',
            'state': state,
            'nonce': _randomState(),
            'prompt': 'select_account',
          })
        : Uri.parse(_authBridgeBaseUrl).replace(queryParameters: {
            'port': '$port',
            'state': state,
            'mode': 'google',
          });

    final sub = server.listen((HttpRequest req) async {
      try {
        if (req.uri.path == '/callback') {
          final params = req.uri.queryParameters;

          // Implicit fragment (#id_token=...) durumunda tarayıcıdan query'ye çevir
          if (params.isEmpty && req.method == 'GET') {
            req.response
              ..statusCode = HttpStatus.ok
              ..headers.contentType = ContentType.html
              ..write(_fragmentForwardHtml);
            await req.response.close();
            return;
          }

          if (params['state'] != state) {
            req.response
              ..statusCode = HttpStatus.forbidden
              ..headers.contentType = ContentType.html
              ..write(_resultHtml(false, 'Güvenlik doğrulaması (state) eşleşmedi.'));
            await req.response.close();
            return;
          }

          if (params['error'] != null && params['error']!.isNotEmpty) {
            req.response
              ..statusCode = HttpStatus.ok
              ..headers.contentType = ContentType.html
              ..write(_resultHtml(false, 'Google girişi iptal edildi: ${params['error']}'));
            await req.response.close();
            if (!completer.isCompleted) completer.complete(null);
            return;
          }

          final result = DesktopGoogleAuthResult(
            idToken: params['id_token'],
            accessToken: params['access_token'],
            firebaseIdToken: params['firebase_id_token'],
            firebaseRefreshToken: params['refresh_token'],
            email: params['email'],
            displayName: params['name'],
            photoUrl: params['photo'],
          );

          req.response
            ..statusCode = HttpStatus.ok
            ..headers.contentType = ContentType.html
            ..write(_resultHtml(true, 'Google ile giriş tamamlandı! Ghost Chat uygulamasına dönebilirsiniz.'));
          await req.response.close();

          if (!completer.isCompleted) {
            completer.complete(result.hasTokens ? result : null);
          }
          return;
        }

        req.response.statusCode = HttpStatus.notFound;
        await req.response.close();
      } catch (e) {
        debugPrint('DesktopGoogleAuthService callback error: $e');
      }
    });

    try {
      final launched = await launchUrl(
        authUri,
        mode: LaunchMode.externalApplication,
      );
      if (!launched) {
        throw Exception('Tarayıcı açılamadı: $authUri');
      }
      return await completer.future.timeout(timeout, onTimeout: () => null);
    } finally {
      await sub.cancel();
      await server.close(force: true);
    }
  }

  static const String _fragmentForwardHtml = '''
<!DOCTYPE html><html lang="tr"><head><meta charset="utf-8"><title>Ghost Chat Giriş</title></head>
<body style="background:#0B0E14;color:#E2E8F0;font-family:sans-serif;display:flex;align-items:center;justify-content:center;height:100vh;">
<p>Google oturumu doğrulanıyor...</p>
<script>
if (window.location.hash && window.location.hash.length > 1) {
  window.location.replace('/callback?' + window.location.hash.substring(1));
}
</script></body></html>
''';

  static String _resultHtml(bool ok, String message) => '''
<!DOCTYPE html><html lang="tr"><head><meta charset="utf-8"><title>Ghost Chat - Google Giriş</title></head>
<body style="background:#0B0E14;color:#F8FAFC;font-family:-apple-system,Segoe UI,sans-serif;display:flex;align-items:center;justify-content:center;height:100vh;margin:0;">
  <div style="background:#141923;border:1px solid ${ok ? '#22C55E' : '#EF4444'};border-radius:16px;padding:32px 36px;max-width:420px;text-align:center;">
    <div style="font-size:40px;margin-bottom:12px;">${ok ? '✅' : '⚠️'}</div>
    <h2 style="margin:0 0 10px 0;">Ghost Chat</h2>
    <p style="color:#CBD5E1;line-height:1.5;margin:0;">$message</p>
    <p style="color:#64748B;font-size:12px;margin-top:16px;">Bu sekmeyi kapatabilirsiniz.</p>
  </div>
</body></html>
''';
}
