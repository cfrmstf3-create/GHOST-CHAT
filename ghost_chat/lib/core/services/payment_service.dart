import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:http/http.dart' as http;

/// İyzico Ödeme Servisi (Render.com Backend)
/// 
/// Ghost Chat için İyzico entegrasyonu.
/// Supporter badge alımı için ödeme işlemlerini yönetir.
class PaymentService {
  // Render.com backend URL (LIVE!)
  static const String _baseUrl = 'https://ghost-chat-backend-voae.onrender.com';
  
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

  /// İyzico ödeme sayfası oluştur ve aç
  /// 
  /// [planId]: 'monthly', 'yearly', veya 'onetime'
  /// [userId]: Kullanıcının Firebase UID'si
  /// [userEmail]: Kullanıcının e-posta adresi
  /// [userName]: Kullanıcının adı
  /// 
  /// Returns: Ödeme başarıyla başlatıldıysa true
  static Future<bool> initiatePayment({
    required String planId,
    required String userId,
    required String userEmail,
    required String userName,
  }) async {
    try {
      debugPrint('💳 İyzico ödeme başlatılıyor: $planId');
      
      // Plan bilgilerini al
      final plan = plans[planId];
      if (plan == null) {
        throw Exception('Geçersiz plan ID: $planId');
      }

      // Render backend'e POST isteği (60 saniye timeout - cold start için)
      final response = await http.post(
        Uri.parse('$_baseUrl/create-payment'),
        headers: {'Content-Type': 'application/json'},
        body: json.encode({
          'planId': planId,
          'userId': userId,
          'userEmail': userEmail,
          'userName': userName,
        }),
      ).timeout(
        const Duration(seconds: 60),
        onTimeout: () {
          throw Exception('Backend yanıt vermiyor. Lütfen tekrar deneyin.');
        },
      );

      if (response.statusCode == 200) {
        final data = json.decode(response.body) as Map<String, dynamic>;

        if (data['success'] == true && data['checkoutFormUrl'] != null) {
          // İyzico checkout sayfasını aç
          final url = data['checkoutFormUrl'] as String;
          debugPrint('✅ İyzico checkout URL alındı: $url');
          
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

  /// İyzico checkout sayfasını tarayıcıda aç
  static Future<bool> _openPaymentPage(String url) async {
    try {
      final uri = Uri.parse(url);
      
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

  /// Kullanıcının supporter durumunu kontrol et
  /// 
  /// Render backend'den kullanıcının badge durumunu sorgular.
  static Future<bool> checkSupporterStatus(String userId) async {
    try {
      final response = await http.post(
        Uri.parse('$_baseUrl/check-supporter'),
        headers: {'Content-Type': 'application/json'},
        body: json.encode({'userId': userId}),
      );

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

  /// Test modu - Sandbox kartları
  /// 
  /// İyzico test kartları:
  /// - Başarılı: 5528790000000008 (Master), 4766620000000001 (Visa)
  /// - Başarısız: 4111111111111129
  /// - 3D Secure: 5890040000000016 (Master), 4603450000000000 (Visa)
  /// 
  /// CVV: 123
  /// Son Kullanma: 12/30
  static const String testInfo = '''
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
