import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:url_launcher/url_launcher.dart';

/// Masaüstü (Windows / Linux / macOS) için tarayıcı tabanlı gerçek Google OAuth 2.0 sonucu.
class DesktopGoogleAuthResult {
  final String? uid;
  final String? idToken;
  final String? accessToken;
  final String? firebaseIdToken;
  final String? firebaseRefreshToken;
  final String? email;
  final String? displayName;
  final String? photoUrl;

  const DesktopGoogleAuthResult({
    this.uid,
    this.idToken,
    this.accessToken,
    this.firebaseIdToken,
    this.firebaseRefreshToken,
    this.email,
    this.displayName,
    this.photoUrl,
  });

  bool get hasTokens =>
      (firebaseIdToken != null && firebaseIdToken!.isNotEmpty) ||
      (idToken != null && idToken!.isNotEmpty) ||
      (accessToken != null && accessToken!.isNotEmpty);
}

/// Windows/Linux masaüstünde klasik tarayıcı yönlendirmeli gerçek Google ile Giriş.
///
/// 1. `http://localhost:<rastgele_port>` üzerinde tek kullanımlık yerel HTTP
///    sunucusu başlatır (`localhost`, Firebase Auth'ta varsayılan yetkili alan adıdır).
/// 2. Tarayıcıda resmi Firebase + Google Hesap Seçici açılır.
/// 3. Kullanıcı hesabını seçtiğinde tarayıcı `POST /callback` (JSON + CSRF `state`)
///    ile doğrulanmış Firebase JWT + Google token'larını doğrudan uygulamaya iletir.
class DesktopGoogleAuthService {
  DesktopGoogleAuthService._();

  static const String _firebaseApiKey =
      'AIzaSyCck-ZZg8qWRthly8gs4JSQbF9M8_AYkIQ';
  static const String _firebaseAuthDomain = 'ghost-chat-ae9f9.firebaseapp.com';
  static const String _firebaseProjectId = 'ghost-chat-ae9f9';

  static String _randomState() {
    final rng = Random.secure();
    const chars =
        'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789';
    return List.generate(32, (_) => chars[rng.nextInt(chars.length)]).join();
  }

  static Future<DesktopGoogleAuthResult?> signInWithBrowser({
    Duration timeout = const Duration(minutes: 3),
  }) async {
    if (kIsWeb) return null;

    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final port = server.port;
    final state = _randomState();
    final completer = Completer<DesktopGoogleAuthResult?>();

    final authUri = Uri.parse('http://localhost:$port/start?state=$state');

    final sub = server.listen((HttpRequest req) async {
      try {
        if (req.uri.path == '/start') {
          req.response
            ..statusCode = HttpStatus.ok
            ..headers.contentType = ContentType.html
            ..write(_startPageHtml(port: port, state: state));
          await req.response.close();
          return;
        }

        if (req.uri.path == '/callback' && req.method == 'POST') {
          final bodyText = await utf8.decoder.bind(req).join();
          final payload = jsonDecode(bodyText) as Map<String, dynamic>;

          if (payload['state'] != state) {
            req.response
              ..statusCode = HttpStatus.forbidden
              ..headers.contentType = ContentType.json
              ..write(jsonEncode({'ok': false, 'error': 'state_mismatch'}));
            await req.response.close();
            return;
          }

          final result = DesktopGoogleAuthResult(
            uid: payload['uid']?.toString(),
            idToken: payload['id_token']?.toString(),
            accessToken: payload['access_token']?.toString(),
            firebaseIdToken: payload['firebase_id_token']?.toString(),
            firebaseRefreshToken: payload['refresh_token']?.toString(),
            email: payload['email']?.toString(),
            displayName: payload['name']?.toString(),
            photoUrl: payload['photo']?.toString(),
          );

          req.response
            ..statusCode = HttpStatus.ok
            ..headers.contentType = ContentType.json
            ..write(jsonEncode({'ok': true}));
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
        try {
          req.response
            ..statusCode = HttpStatus.internalServerError
            ..write('error');
          await req.response.close();
        } catch (_) {}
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

  static String _startPageHtml({required int port, required String state}) => '''
<!DOCTYPE html>
<html lang="tr">
<head>
  <meta charset="utf-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1.0" />
  <title>Ghost Chat — Google ile Giriş</title>
  <style>
    body {
      margin: 0; min-height: 100vh; display: flex; align-items: center; justify-content: center;
      background: #0B0E14; color: #F8FAFC; font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", sans-serif;
    }
    .card {
      background: #141923; border: 1px solid #263042; border-radius: 18px; padding: 36px;
      max-width: 420px; width: 92%; text-align: center; box-shadow: 0 20px 50px rgba(0,0,0,0.45);
    }
    h1 { margin: 0 0 8px; font-size: 22px; }
    p { color: #94A3B8; font-size: 14px; line-height: 1.5; }
    button {
      margin-top: 18px; width: 100%; padding: 13px 18px; border: 0; border-radius: 10px;
      background: #6366F1; color: #fff; font-size: 15px; font-weight: 600; cursor: pointer;
    }
    button:hover { background: #4F46E5; }
    .ok { color: #4ADE80; font-weight: 600; }
    .err { color: #F87171; margin-top: 14px; font-size: 13px; word-break: break-word; }
  </style>
</head>
<body>
  <div class="card">
    <h1>Ghost Chat — Google ile Giriş</h1>
    <p id="status">Google hesabınızı seçmek için aşağıdaki düğmeye tıklayın.</p>
    <button id="googleBtn" type="button">Google ile Devam Et</button>
    <div id="err" class="err"></div>
  </div>

  <script type="module">
    import { initializeApp } from 'https://www.gstatic.com/firebasejs/11.0.2/firebase-app.js';
    import { getAuth, GoogleAuthProvider, signInWithPopup } from 'https://www.gstatic.com/firebasejs/11.0.2/firebase-auth.js';

    const statusEl = document.getElementById('status');
    const errEl = document.getElementById('err');
    const btn = document.getElementById('googleBtn');

    const app = initializeApp({
      apiKey: '$_firebaseApiKey',
      authDomain: '$_firebaseAuthDomain',
      projectId: '$_firebaseProjectId',
    });
    const auth = getAuth(app);
    const provider = new GoogleAuthProvider();
    provider.setCustomParameters({ prompt: 'select_account' });

    async function startGoogle() {
      errEl.textContent = '';
      btn.disabled = true;
      statusEl.textContent = 'Google hesap seçici açılıyor...';
      try {
        const result = await signInWithPopup(auth, provider);
        const cred = GoogleAuthProvider.credentialFromResult(result);
        const user = result.user;
        const firebaseIdToken = await user.getIdToken();

        statusEl.textContent = 'Oturum Ghost Chat uygulamasına aktarılıyor...';
        const resp = await fetch('http://localhost:$port/callback', {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify({
            state: '$state',
            uid: user.uid || '',
            firebase_id_token: firebaseIdToken || '',
            refresh_token: user.refreshToken || '',
            id_token: cred?.idToken || '',
            access_token: cred?.accessToken || '',
            email: user.email || '',
            name: user.displayName || '',
            photo: user.photoURL || '',
          }),
        });
        if (!resp.ok) throw new Error('Uygulama yanıt vermedi (' + resp.status + ')');

        btn.style.display = 'none';
        statusEl.className = 'ok';
        statusEl.textContent = '✅ Google ile giriş tamamlandı! Ghost Chat uygulamasına dönebilirsiniz, bu sekmeyi kapatabilirsiniz.';
      } catch (e) {
        btn.disabled = false;
        errEl.textContent = e?.message || String(e);
        statusEl.textContent = 'Google girişi tamamlanamadı. Tekrar deneyebilirsiniz.';
      }
    }

    btn.addEventListener('click', startGoogle);
  </script>
</body>
</html>
''';
}
