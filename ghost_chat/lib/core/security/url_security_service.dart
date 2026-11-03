import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

/// URL güvenlik durumu
enum UrlSafetyStatus {
  safe,
  blacklisted,
  suspicious,
  error,
}

/// URL güvenlik sonucu
class UrlSafetyResult {
  final UrlSafetyStatus status;
  final List<String> threatTypes;
  final String? message;

  const UrlSafetyResult({
    required this.status,
    this.threatTypes = const [],
    this.message,
  });

  bool get isSafe => status == UrlSafetyStatus.safe;
  bool get requiresWarning =>
      status == UrlSafetyStatus.blacklisted || status == UrlSafetyStatus.suspicious;
}

/// Zararlı URL tespiti ve Google Safe Browsing API entegrasyonu
class UrlSecurityService {
  UrlSecurityService._();

  /// Bilinen phishing, malware ve şüpheli alan adları
  static final Set<String> _blacklist = {
    // Phishing domains
    '5z8.info',
    'bit.ly/suspicious',
    'tinyurl.com/malware',
    'goo.gl/phishing',
    // Common malware domains (örnekler)
    'evil.com',
    'malware-site.net',
    'phishing-example.com',
    'fake-bank.com',
    'free-downloads.xyz',
    // IP-based suspicious hosts
    '192.168.',
    '10.0.',
    '172.16.',
    'localhost',
    '127.0.0.1',
  };

  /// Oturum boyunca kullanıcının "Yine de Aç" dediği URL'ler (geçici whitelist)
  static final Set<String> _sessionWhitelist = {};

  /// Google Safe Browsing API anahtarı (opsiyonel, environment veya ayarlardan)
  static String? _safeBrowsingApiKey;

  /// Safe Browsing API sonuçları için 24 saatlik önbellek
  static final Map<String, _CachedResult> _apiCache = {};

  static void setSafeBrowsingApiKey(String? key) {
    _safeBrowsingApiKey = key;
  }

  /// Oturum whitelist'ine URL ekle
  static void addToSessionWhitelist(String url) {
    _sessionWhitelist.add(url);
  }

  /// URL'in oturum whitelist'inde olup olmadığını kontrol et
  static bool isWhitelisted(String url) {
    return _sessionWhitelist.contains(url);
  }

  /// URL'in yerel blacklist'te olup olmadığını kontrol et
  static bool isBlacklisted(Uri uri) {
    final host = uri.host.toLowerCase();
    
    // Tam eşleşme
    if (_blacklist.contains(host)) return true;
    
    // Partial eşleşme (subdomain kontrolü)
    for (final blacklisted in _blacklist) {
      if (host.endsWith('.$blacklisted') || host.contains(blacklisted)) {
        return true;
      }
    }
    
    return false;
  }

  /// URL güvenliğini kontrol et (ana metod)
  static Future<UrlSafetyResult> checkUrlSafety(String url) async {
    try {
      // Oturum whitelist kontrolü
      if (isWhitelisted(url)) {
        return const UrlSafetyResult(status: UrlSafetyStatus.safe);
      }

      // URI parse
      final uri = Uri.tryParse(url);
      if (uri == null || !uri.hasScheme) {
        return const UrlSafetyResult(
          status: UrlSafetyStatus.error,
          message: 'Geçersiz URL formatı',
        );
      }

      // Yerel blacklist kontrolü
      if (isBlacklisted(uri)) {
        return const UrlSafetyResult(
          status: UrlSafetyStatus.blacklisted,
          message: 'Bu bağlantı bilinen zararlı siteler listesinde',
          threatTypes: ['LOCAL_BLACKLIST'],
        );
      }

      // Google Safe Browsing API kontrolü (eğer API key varsa)
      if (_safeBrowsingApiKey != null && _safeBrowsingApiKey!.isNotEmpty) {
        final apiResult = await _queryGoogleSafeBrowsing(url);
        if (apiResult != null) {
          return apiResult;
        }
      }

      // Hiçbir tehdit bulunamadı
      return const UrlSafetyResult(status: UrlSafetyStatus.safe);
    } catch (e) {
      debugPrint('URL güvenlik kontrolü hatası: $e');
      return UrlSafetyResult(
        status: UrlSafetyStatus.error,
        message: 'Güvenlik kontrolü yapılamadı: $e',
      );
    }
  }

  /// Google Safe Browsing API'ye sorgu gönder
  static Future<UrlSafetyResult?> _queryGoogleSafeBrowsing(String url) async {
    try {
      // Önbellekte var mı kontrol et
      final cached = _apiCache[url];
      if (cached != null && !cached.isExpired) {
        return cached.result;
      }

      // API endpoint
      const apiUrl = 'https://safebrowsing.googleapis.com/v4/threatMatches:find';
      final fullUrl = '$apiUrl?key=$_safeBrowsingApiKey';

      // Request body
      final requestBody = {
        'client': {
          'clientId': 'ghost-chat',
          'clientVersion': '1.0.0',
        },
        'threatInfo': {
          'threatTypes': [
            'MALWARE',
            'SOCIAL_ENGINEERING',
            'UNWANTED_SOFTWARE',
            'POTENTIALLY_HARMFUL_APPLICATION',
          ],
          'platformTypes': ['ANY_PLATFORM'],
          'threatEntryTypes': ['URL'],
          'threatEntries': [
            {'url': url}
          ],
        },
      };

      // HTTP POST isteği (5 saniye timeout)
      final response = await http
          .post(
            Uri.parse(fullUrl),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode(requestBody),
          )
          .timeout(const Duration(seconds: 5));

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        
        // Tehdit bulundu mu?
        if (data.containsKey('matches') && data['matches'] is List) {
          final matches = data['matches'] as List;
          if (matches.isNotEmpty) {
            final threatTypes = matches
                .map((m) => m['threatType'] as String?)
                .where((t) => t != null)
                .cast<String>()
                .toList();

            final result = UrlSafetyResult(
              status: UrlSafetyStatus.suspicious,
              threatTypes: threatTypes,
              message: 'Google Safe Browsing tarafından tehlikeli olarak işaretlenmiş',
            );

            // Önbelleğe kaydet
            _apiCache[url] = _CachedResult(result, DateTime.now());
            return result;
          }
        }

        // Tehdit bulunamadı
        final result = const UrlSafetyResult(status: UrlSafetyStatus.safe);
        _apiCache[url] = _CachedResult(result, DateTime.now());
        return result;
      } else {
        debugPrint('Safe Browsing API hatası: ${response.statusCode}');
        return null; // Yerel blacklist'e geri dön
      }
    } on TimeoutException {
      debugPrint('Safe Browsing API timeout');
      return null; // Yerel blacklist'e geri dön
    } catch (e) {
      debugPrint('Safe Browsing API isteği başarısız: $e');
      return null; // Yerel blacklist'e geri dön
    }
  }

  /// Önbelleği temizle
  static void clearCache() {
    _apiCache.clear();
  }

  /// Oturum whitelist'ini temizle
  static void clearSessionWhitelist() {
    _sessionWhitelist.clear();
  }
}

/// Önbellek için zaman damgalı sonuç wrapper'ı
class _CachedResult {
  final UrlSafetyResult result;
  final DateTime timestamp;

  _CachedResult(this.result, this.timestamp);

  bool get isExpired =>
      DateTime.now().difference(timestamp) > const Duration(hours: 24);
}
