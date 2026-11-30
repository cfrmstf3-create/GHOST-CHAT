import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:url_launcher/url_launcher.dart';

import '../security/auth_token_manager.dart';
import '../security/pinned_http_client.dart';

/// İyzico Ödeme Servisi (Render.com / Özel Backend)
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

  static bool get isEnabled => _paymentEnabled;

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

  static Future<String> _requireIdToken() async {
    final token = await AuthTokenManager.instance.getValidIdToken();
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
    if (!_paymentEnabled) {
      throw Exception('Ödeme sistemi yakında aktif olacak! 🚀');
    }

    try {
      debugPrint('💳 İyzico ödeme başlatılıyor: $planId');

      final plan = plans[planId];
      if (plan == null) {
        throw Exception('Geçersiz plan ID: $planId');
      }

      final token = await _requireIdToken();

      final response = await SecureHttp.client
          .post(
        Uri.parse('$_baseUrl/create-payment'),
        headers: SecureHttp.jsonHeaders(token),
        body: json.encode({
          'planId': planId,
          'userId': userId,
          'userEmail': userEmail,
          'userName': userName,
        }),
      )
          .timeout(
        const Duration(seconds: 60),
        onTimeout: () {
          throw Exception('Backend yanıt vermiyor. Lütfen tekrar deneyin.');
        },
      );

      if (response.statusCode == 200) {
        final data = json.decode(response.body) as Map<String, dynamic>;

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
        throw Exception('HTTP ${response.statusCode}: ${response.body}');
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
      final token = await AuthTokenManager.instance.getValidIdToken();
      if (token == null || token.isEmpty) return false;

      final response = await SecureHttp.client
          .post(
            Uri.parse('$_baseUrl/check-supporter'),
            headers: SecureHttp.jsonHeaders(token),
            body: json.encode({'userId': userId}),
          )
          .timeout(const Duration(seconds: 15));

      if (response.statusCode == 200) {
        final data = json.decode(response.body) as Map<String, dynamic>;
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
    if (!_paymentEnabled) {
      throw Exception('Ödeme sistemi yakında aktif olacak! 🚀');
    }

    try {
      debugPrint('💳 Market ürünü ödeme başlatılıyor: $itemName ($price TRY)');

      final token = await _requireIdToken();

      final response = await SecureHttp.client
          .post(
        Uri.parse('$_baseUrl/api/payment/market-purchase'),
        headers: SecureHttp.jsonHeaders(token),
        body: json.encode({
          'itemId': itemId,
          'price': price.toStringAsFixed(2),
          'itemName': itemName,
          'userId': userId,
          'userEmail': userEmail,
          'userName': userName,
        }),
      )
          .timeout(
        const Duration(seconds: 60),
        onTimeout: () {
          throw Exception('Backend yanıt vermiyor. Lütfen tekrar deneyin.');
        },
      );

      if (response.statusCode == 200) {
        final data = json.decode(response.body) as Map<String, dynamic>;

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
        throw Exception('HTTP ${response.statusCode}: ${response.body}');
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
