import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart' as crypto;
import 'package:flutter/foundation.dart' show debugPrint, kIsWeb;
import 'package:http/http.dart' as http;

/// MITM saldırısı tespit edildiğinde fırlatılır.
class CertificatePinningException implements IOException {
  final String host;
  final String reason;
  CertificatePinningException(this.host, this.reason);
  @override
  String toString() => 'CertificatePinningException($host): $reason';
}

/// Sertifika sabitleme (certificate pinning) politikası.
///
/// İki katmanlı kontrol yapılır:
/// 1. **Issuer (CA) sabitleme** – Google/Firebase uç noktalarının sertifikası
///    yalnızca Google Trust Services veya GlobalSign tarafından imzalanmış
///    olabilir. Burp Suite / mitmproxy / Fiddler gibi araçların CA'sı sisteme
///    güvenilir olarak eklenmiş olsa bile issuer eşleşmediği için bağlantı
///    reddedilir.
/// 2. **Opsiyonel SHA-256 parmak izi** – kendi backend sunucun için
///    [fingerprints] listesine yaprak sertifikanın DER SHA-256 özetini ekle.
///    Liste doluysa sertifika birebir eşleşmek zorundadır.
class PinningPolicy {
  /// Pinleme tamamen kapatılabilir (yalnızca geliştirme için!).
  static const bool enforce =
      bool.fromEnvironment('GHOST_PINNING', defaultValue: true);

  static const Map<String, List<String>> _issuerPins = {
    'googleapis.com': [
      'Google Trust Services',
      'GlobalSign',
      'Google Internet Authority'
    ],
    'firebaseio.com': [
      'Google Trust Services',
      'GlobalSign',
      'Google Internet Authority'
    ],
    'firebasedatabase.app': [
      'Google Trust Services',
      'GlobalSign',
      'Google Internet Authority'
    ],
    'firebasestorage.app': [
      'Google Trust Services',
      'GlobalSign',
      'Google Internet Authority'
    ],
    'firebaseapp.com': [
      'Google Trust Services',
      'GlobalSign',
      'Google Internet Authority'
    ],
    'cloudfunctions.net': [
      'Google Trust Services',
      'GlobalSign',
      'Google Internet Authority'
    ],
    'onrender.com': ['Google Trust Services', 'Let\'s Encrypt'],
  };

  /// host → izin verilen yaprak sertifika SHA-256 (hex, küçük harf) listesi.
  ///
  /// ## Kendi Backend'iniz İçin Fingerprint Ekleme
  ///
  /// Eğer Ghost Chat'i kendi sunucunuzla kullanıyorsanız, MITM saldırılarını
  /// önlemek için sunucu sertifikanızın SHA-256 parmak izini bu listeye eklemelisiniz.
  ///
  /// ### Adım 1: Sertifika Parmak İzini Alın
  ///
  /// **Linux/macOS:**
  /// ```bash
  /// openssl s_client -connect api.example.com:443 </dev/null 2>/dev/null \
  ///   | openssl x509 -outform DER \
  ///   | sha256sum \
  ///   | cut -d' ' -f1
  /// ```
  ///
  /// **Windows PowerShell:**
  /// ```powershell
  /// $uri = "api.example.com:443"
  /// $tcpClient = New-Object System.Net.Sockets.TcpClient($uri.Split(':')[0], 443)
  /// $sslStream = New-Object System.Net.Security.SslStream($tcpClient.GetStream())
  /// $sslStream.AuthenticateAsClient($uri.Split(':')[0])
  /// $cert = $sslStream.RemoteCertificate
  /// $hash = [System.Security.Cryptography.SHA256]::Create().ComputeHash($cert.Export([System.Security.Cryptography.X509Certificates.X509ContentType]::Cert))
  /// [System.BitConverter]::ToString($hash).Replace("-", "").ToLower()
  /// ```
  ///
  /// **Alternatif: Online Araçlar**
  /// - https://www.ssllabs.com/ssltest/ (Certificate #1 > Fingerprints > SHA-256)
  /// - Browser'da siteyi ziyaret edin, sertifikayı görüntüle > Detaylar > Thumbprint (SHA-256)
  ///
  /// ### Adım 2: Fingerprint'i Aşağıdaki Map'e Ekleyin
  ///
  /// ```dart
  /// static const Map<String, List<String>> fingerprints = {
  ///   'api.example.com': [
  ///     'a1b2c3d4e5f6789012345678901234567890abcdef1234567890abcdef123456',
  ///   ],
  /// };
  /// ```
  ///
  /// **Wildcard Subdomain Desteği:**
  /// `'api.example.com'` tanımı aynı zamanda `*.api.example.com` için de geçerlidir.
  ///
  /// ### Adım 3: Sertifika Rotation (Yenileme)
  ///
  /// SSL sertifikaları genellikle 1-2 yılda bir yenilenir. Kullanıcıların
  /// uygulama güncellemesi yapmadan servis kesintisi yaşamaması için:
  ///
  /// 1. Yeni sertifikayı deploy etmeden 30 gün önce yeni fingerprint'i listeye ekleyin
  /// 2. Her iki fingerprint'i de (eski + yeni) listede tutun
  /// 3. Sunucuda sertifikayı değiştirin
  /// 4. 30 gün sonra eski fingerprint'i kaldıran yeni uygulama versiyonu yayınlayın
  ///
  /// ```dart
  /// 'api.example.com': [
  ///   'old_cert_fingerprint_expires_2025_06_01', // 30 gün sonra kaldırılacak
  ///   'new_cert_fingerprint_expires_2026_06_01', // Aktif
  /// ],
  /// ```
  ///
  /// ### Adım 4: Test Edin
  ///
  /// ```dart
  /// try {
  ///   final response = await SecureHttp.client.get(Uri.parse('https://api.example.com/health'));
  ///   print('Pinning OK: ${response.statusCode}');
  /// } on CertificatePinningException catch (e) {
  ///   print('Pinning FAILED: $e');
  ///   // MITM aracı (Burp Suite, mitmproxy) tespit edildi
  /// }
  /// ```
  ///
  /// ## Güvenlik Notları
  ///
  /// ⚠️ **Fingerprint doğruluğu kritiktir:** Yanlış fingerprint tüm kullanıcıların
  ///    backend'e erişimini engeller. Test ortamında doğrulayın.
  ///
  /// ⚠️ **Root'lu cihazlarda bypass edilebilir:** Frida, Xposed gibi araçlar runtime'da
  ///    pinlemeyi atlatabilir. Root algılama ile birlikte kullanın (bkz. INTEGRATION_GUIDE.md).
  ///
  /// ⚠️ **Development modunda devre dışı bırakma:**
  ///    `flutter run --dart-define=GHOST_PINNING=false` ile localhost'a bağlanabilirsiniz.
  ///    Production build'de asla kapatmayın!
  ///
  /// Daha fazla bilgi için: `lib/core/security/INTEGRATION_GUIDE.md`
  static const Map<String, List<String>> fingerprints = {};

  static bool hostIsPinned(String host) {
    final issuers = _match(_issuerPins, host);
    final fps = _match(fingerprints, host);
    return issuers != null || (fps != null && fps.isNotEmpty);
  }

  static List<String>? _match(Map<String, List<String>> map, String host) {
    for (final e in map.entries) {
      if (host == e.key || host.endsWith('.${e.key}')) return e.value;
    }
    return null;
  }

  static void verify(String host, X509Certificate? cert) {
    if (!enforce) return;
    final issuers = _match(_issuerPins, host);
    final fps = _match(fingerprints, host);
    if (issuers == null && fps == null) return; // pinlenmemiş host

    if (cert == null) {
      throw CertificatePinningException(host, 'Sertifika alınamadı');
    }
    if (fps != null && fps.isNotEmpty) {
      final fp = crypto.sha256.convert(cert.der).toString();
      if (!fps.contains(fp)) {
        throw CertificatePinningException(host, 'Parmak izi eşleşmedi: $fp');
      }
    }
    if (issuers != null) {
      final issuer = cert.issuer;
      if (!issuers.any(issuer.contains)) {
        throw CertificatePinningException(
            host, 'Beklenmeyen sertifika sağlayıcısı: $issuer');
      }
    }
  }
}

/// Sadece HTTPS'e izin veren, geçersiz sertifikayı asla kabul etmeyen ve
/// [PinningPolicy] ile sertifika sabitleme yapan HTTP istemcisi.
class PinnedHttpClient extends http.BaseClient {
  final HttpClient _inner;

  PinnedHttpClient()
      : _inner = HttpClient()
          ..connectionTimeout = const Duration(seconds: 15)
          ..idleTimeout = const Duration(seconds: 30)
          // Geçersiz / self-signed sertifikaları ASLA kabul etme.
          ..badCertificateCallback = ((_, __, ___) => false);

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final uri = request.url;
    if (uri.scheme != 'https') {
      throw CertificatePinningException(
          uri.host, 'Şifresiz bağlantı engellendi (${uri.scheme}://)');
    }

    final ioReq = await _inner.openUrl(request.method, uri);
    ioReq
      ..followRedirects = request.followRedirects
      ..maxRedirects = request.maxRedirects
      ..persistentConnection = request.persistentConnection;
    request.headers.forEach(ioReq.headers.set);

    final body = await request.finalize().toBytes();
    ioReq.contentLength = body.length;
    if (body.isNotEmpty) ioReq.add(body);

    final ioRes = await ioReq.close();

    try {
      PinningPolicy.verify(uri.host, ioRes.certificate);
    } catch (e) {
      debugPrint('🚨 $e');
      // Yanıt gövdesini tüketmeden bağlantıyı kapat.
      unawaited(ioRes.drain<void>().catchError((_) {}));
      rethrow;
    }

    final headers = <String, String>{};
    ioRes.headers.forEach((k, v) => headers[k] = v.join(','));

    return http.StreamedResponse(
      ioRes.handleError((Object e) => throw http.ClientException('$e', uri)),
      ioRes.statusCode,
      contentLength: ioRes.compressionState ==
              HttpClientResponseCompressionState.decompressed
          ? null
          : (ioRes.contentLength < 0 ? null : ioRes.contentLength),
      request: request,
      headers: headers,
      isRedirect: ioRes.isRedirect,
      persistentConnection: ioRes.persistentConnection,
      reasonPhrase: ioRes.reasonPhrase,
    );
  }

  @override
  void close() => _inner.close(force: true);
}

/// Uygulama genelinde kullanılacak tekil güvenli istemci.
class SecureHttp {
  SecureHttp._();
  static final http.Client client = kIsWeb ? http.Client() : PinnedHttpClient();

  static Map<String, String> jsonHeaders([String? bearer]) => {
        'Content-Type': 'application/json',
        if (bearer != null && bearer.isNotEmpty)
          'Authorization': 'Bearer $bearer',
      };

  static dynamic decode(http.Response r) =>
      jsonDecode(utf8.decode(r.bodyBytes));
}
