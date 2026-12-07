import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

import '../security/auth_token_manager.dart';
import '../security/pinned_http_client.dart';

/// İyzico Ödeme Servisi (Cloud Functions Callable + Render.com / Özel REST Backend)
///
/// Tüm istekler [SecureHttp.client] (HTTPS + sertifika sabitleme) ve
/// Firebase `Authorization: Bearer <idToken>` başlığı ile gönderilir.
class PaymentService {
  /// Derleme zamanında `--dart-define=GHOST_PAYMENTS_ENABLED=true` ile açılır.
  static const bool _paymentEnabled =
      bool.fromEnvironment('GHOST_PAYMENTS_ENABLED', defaultValue: false);

  /// Backend adresi `--dart-define=GHOST_BACKEND_URL=https://...` ile ezilebilir.
  static const String _baseUrl = String.fromEnvironment(
    'GHOST_BACKEND_URL',
    defaultValue: 'https://ghost-chat-backend-voae.onrender.com',
  );

  @visibleForTesting
  static http.Client? httpClientOverrideForTesting;

  @visibleForTesting
  static String? backendUrlOverrideForTesting;

  @visibleForTesting
  static bool? paymentEnabledOverrideForTesting;

  @visibleForTesting
  static Future<String?> Function()? idTokenProviderForTesting;

  @visibleForTesting
  static Future<bool> Function(String url)? urlLauncherOverrideForTesting;

  static bool get isEnabled =>
      paymentEnabledOverrideForTesting ?? _paymentEnabled;

  static String get _effectiveBaseUrl {
    final raw = (backendUrlOverrideForTesting ?? _baseUrl).trim();
    return raw.endsWith('/') ? raw.substring(0, raw.length - 1) : raw;
  }

  static http.Client get _client =>
      httpClientOverrideForTesting ?? SecureHttp.client;

  /// `GHOST_BACKEND_URL` Cloud Functions (`cloudfunctions.net`) hedefliyorsa `true` döner.
  @visibleForTesting
  static bool isCloudFunctionsBackend([String? baseUrl]) {
    final raw = (baseUrl ?? _effectiveBaseUrl).trim();
    final uri = Uri.tryParse(raw);
    final host = uri?.host.toLowerCase() ?? '';
    if (host.isNotEmpty) {
      return host == 'cloudfunctions.net' ||
          host.endsWith('.cloudfunctions.net');
    }
    return raw.toLowerCase().contains('cloudfunctions.net');
  }

  /// İşlem adına göre Cloud Functions veya özel REST uç noktasını oluşturur.
  ///
  /// Desteklenen işlemler: `'createPayment'`, `'checkSupporter'`, `'marketPurchase'`.
  @visibleForTesting
  static Uri buildEndpointUri(String operation, [String? baseUrl]) {
    final raw = (baseUrl ?? _effectiveBaseUrl).trim();
    final normalized =
        raw.endsWith('/') ? raw.substring(0, raw.length - 1) : raw;
    final callable = isCloudFunctionsBackend(normalized);
    final String path;
    switch (operation) {
      case 'createPayment':
        path = callable ? '/createIyzicoPayment' : '/create-payment';
        break;
      case 'checkSupporter':
        path = callable ? '/checkSupporterStatus' : '/check-supporter';
        break;
      case 'marketPurchase':
        path = callable
            ? '/createMarketPayment'
            : '/api/payment/market-purchase';
        break;
      default:
        throw ArgumentError('Bilinmeyen ödeme işlemi: $operation');
    }
    return Uri.parse('$normalized$path');
  }

  /// Cloud Functions `onCall` uç noktaları için `{"data": ...}` zarfı uygular;
  /// özel REST backend'ler için düz JSON döndürür.
  @visibleForTesting
  static Map<String, dynamic> encodeRequestPayload(
    Map<String, dynamic> payload, {
    bool? isCloudFunctions,
  }) {
    final callable = isCloudFunctions ?? isCloudFunctionsBackend();
    return callable ? <String, dynamic>{'data': payload} : payload;
  }

  /// Cloud Functions `onCall` yanıtındaki `{"result": ...}` zarfını çözer
  /// ve `{"error": ...}` yapısını istisna olarak yükseltir.
  @visibleForTesting
  static Map<String, dynamic> decodeResponsePayload(
    String body, {
    bool? isCloudFunctions,
  }) {
    final decoded = json.decode(body);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Geçersiz JSON yanıtı');
    }
    final callable = isCloudFunctions ?? isCloudFunctionsBackend();
    if (callable) {
      final err = decoded['error'];
      if (err is Map) {
        final msg = err['message']?.toString();
        throw Exception(
            (msg != null && msg.isNotEmpty) ? msg : 'Cloud Functions hatası');
      }
      if (decoded.containsKey('result')) {
        final result = decoded['result'];
        if (result is Map<String, dynamic>) return result;
        if (result is Map) return Map<String, dynamic>.from(result);
      }
    }
    return decoded;
  }

  static Never _throwHttpError(
    http.Response response, {
    required bool isCloudFunctions,
  }) {
    final bodyText = utf8.decode(response.bodyBytes);
    try {
      final errData = decodeResponsePayload(
        bodyText,
        isCloudFunctions: isCloudFunctions,
      );
      final rawErr = errData['error'];
      if (rawErr is Map && rawErr['message'] != null) {
        final msg = rawErr['message'].toString();
        if (msg.isNotEmpty) throw Exception(msg);
      }
      final msg = rawErr?.toString() ?? errData['message']?.toString();
      if (msg != null && msg.isNotEmpty) {
        throw Exception(msg);
      }
    } on FormatException {
      // JSON değilse aşağıdaki ham HTTP hatasına düş
    }
    throw Exception('HTTP ${response.statusCode}: $bodyText');
  }

  /// Ödeme planları
  static const Map<String, Map<String, dynamic>> plans = {
    'monthly': {
      'name': 'Aylık Supporter',
      'price': '50.00',
      'currency': 'TRY',
      'period': 'monthly',
    },
    'yearly': {
      'name': 'Yıllık Supporter',
      'price': '300.00',
      'currency': 'TRY',
      'period': 'yearly',
    },
    'onetime': {
      'name': 'Tek Seferlik Bağış',
      'price': '100.00',
      'currency': 'TRY',
      'period': 'onetime',
    },
  };

  static Future<String?> _getOptionalIdToken() async {
    final provider = idTokenProviderForTesting;
    if (provider != null) return provider();
    return AuthTokenManager.instance.getValidIdToken();
  }

  static Future<String> _requireIdToken() async {
    final token = await _getOptionalIdToken();
    if (token == null || token.isEmpty) {
      throw Exception('Kullanıcı oturumu bulunamadı. Lütfen tekrar giriş yapın.');
    }
    return token;
  }

  /// İyzico ödeme sayfası oluştur ve aç
  static Future<bool> initiatePayment({
    required String planId,
    required String userId,
    required String userEmail,
    required String userName,
  }) async {
    if (!isEnabled) {
      throw Exception('Ödeme sistemi yakında aktif olacak! 🚀');
    }

    try {
      debugPrint('💳 İyzico ödeme başlatılıyor: $planId');

      final plan = plans[planId];
      if (plan == null) {
        throw Exception('Geçersiz plan ID: $planId');
      }

      final token = await _requireIdToken();
      final callable = isCloudFunctionsBackend();

      final response = await _client
          .post(
        buildEndpointUri('createPayment'),
        headers: SecureHttp.jsonHeaders(token),
        body: json.encode(encodeRequestPayload(
          {
            'planId': planId,
            'userId': userId,
            'userEmail': userEmail,
            'userName': userName,
          },
          isCloudFunctions: callable,
        )),
      )
          .timeout(
        const Duration(seconds: 60),
        onTimeout: () {
          throw Exception('Backend yanıt vermiyor. Lütfen tekrar deneyin.');
        },
      );

      if (response.statusCode == 200) {
        final data = decodeResponsePayload(
          utf8.decode(response.bodyBytes),
          isCloudFunctions: callable,
        );

        if (data['success'] == true && data['checkoutFormUrl'] != null) {
          final url = data['checkoutFormUrl'] as String;
          debugPrint('✅ İyzico checkout URL alındı');
          return await _openPaymentPage(url);
        } else {
          final error = data['error'] ?? 'Bilinmeyen hata';
          debugPrint('❌ İyzico ödeme hatası: $error');
          throw Exception(error);
        }
      } else {
        _throwHttpError(response, isCloudFunctions: callable);
      }
    } catch (e) {
      debugPrint('❌ Ödeme başlatma hatası: $e');
      rethrow;
    }
  }

  /// İyzico checkout sayfasını tarayıcıda aç (yalnızca https izinli)
  static Future<bool> _openPaymentPage(String url) async {
    try {
      final uri = Uri.tryParse(url);
      if (uri == null || uri.scheme != 'https') {
        throw Exception('Geçersiz veya güvensiz ödeme bağlantısı');
      }

      final launcherOverride = urlLauncherOverrideForTesting;
      if (launcherOverride != null) {
        return await launcherOverride(url);
      }

      if (await canLaunchUrl(uri)) {
        await launchUrl(
          uri,
          mode: LaunchMode.externalApplication,
        );
        return true;
      } else {
        throw Exception('Ödeme sayfası açılamadı');
      }
    } catch (e) {
      debugPrint('❌ URL açma hatası: $e');
      return false;
    }
  }

  /// Kullanıcının supporter durumunu kontrol et (kimlik doğrulamalı)
  static Future<bool> checkSupporterStatus(String userId) async {
    try {
      final token = await _getOptionalIdToken();
      if (token == null || token.isEmpty) return false;
      final callable = isCloudFunctionsBackend();

      final response = await _client
          .post(
            buildEndpointUri('checkSupporter'),
            headers: SecureHttp.jsonHeaders(token),
            body: json.encode(encodeRequestPayload(
              {'userId': userId},
              isCloudFunctions: callable,
            )),
          )
          .timeout(const Duration(seconds: 15));

      if (response.statusCode == 200) {
        final data = decodeResponsePayload(
          utf8.decode(response.bodyBytes),
          isCloudFunctions: callable,
        );
        return data['isSupporter'] == true;
      }
      return false;
    } catch (e) {
      debugPrint('❌ Supporter durum kontrolü hatası: $e');
      return false;
    }
  }

  /// Market ürünü satın al
  static Future<bool> purchaseMarketItem({
    required String userId,
    required String userEmail,
    required String userName,
    required String itemId,
    required String itemName,
    required double price,
  }) async {
    if (!isEnabled) {
      throw Exception('Ödeme sistemi yakında aktif olacak! 🚀');
    }

    try {
      debugPrint('💳 Market ürünü ödeme başlatılıyor: $itemName ($price TRY)');

      final token = await _requireIdToken();
      final callable = isCloudFunctionsBackend();

      final response = await _client
          .post(
        buildEndpointUri('marketPurchase'),
        headers: SecureHttp.jsonHeaders(token),
        body: json.encode(encodeRequestPayload(
          {
            'itemId': itemId,
            'price': price.toStringAsFixed(2),
            'itemName': itemName,
            'userId': userId,
            'userEmail': userEmail,
            'userName': userName,
          },
          isCloudFunctions: callable,
        )),
      )
          .timeout(
        const Duration(seconds: 60),
        onTimeout: () {
          throw Exception('Backend yanıt vermiyor. Lütfen tekrar deneyin.');
        },
      );

      if (response.statusCode == 200) {
        final data = decodeResponsePayload(
          utf8.decode(response.bodyBytes),
          isCloudFunctions: callable,
        );

        if (data['success'] == true && data['checkoutFormUrl'] != null) {
          final url = data['checkoutFormUrl'] as String;
          debugPrint('✅ İyzico market checkout URL alındı');
          return await _openPaymentPage(url);
        } else {
          final error = data['error'] ?? 'Bilinmeyen hata';
          debugPrint('❌ Market ödeme hatası: $error');
          throw Exception(error);
        }
      } else {
        _throwHttpError(response, isCloudFunctions: callable);
      }
    } catch (e) {
      debugPrint('❌ Market ödeme başlatma hatası: $e');
      rethrow;
    }
  }

  /// Test modu - Sandbox kartları (yalnızca debug modda kullanılır)
  static String get testInfo {
    if (!kDebugMode) return '';
    return '''
İyzico Test Kartları:

✅ Başarılı Ödeme:
   5528 7900 0000 0008 (MasterCard)
   4766 6200 0000 0001 (Visa)

❌ Başarısız Ödeme:
   4111 1111 1111 1129

🔒 3D Secure:
   5890 0400 0000 0016 (MasterCard)
   4603 4500 0000 0000 (Visa)

CVV: 123
Son Kullanma: 12/30
''';
  }
}
