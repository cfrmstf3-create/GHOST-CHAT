import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../security/input_sanitizer.dart';
import '../security/auth_token_manager.dart';

/// Güvenli medya yükleme servisi.
///
/// Dosyaları yüklemeden önce istemci tarafında doğrular,
/// ardından backend'e gönderir (ClamAV virüs taraması ve EXIF temizleme için).
class MediaSecurityService {
  MediaSecurityService._();

  static const String _backendUrl = 'http://localhost:3000';

  /// Dosyayı yüklemeden önce istemci tarafında doğrula.
  ///
  /// Uzantı, MIME type, magic bytes ve boyut kontrolü yapar.
  /// Hata varsa açıklama döner, yoksa null.
  static Future<String?> validateBeforeUpload(File file) async {
    return await FileSecurity.validateFileUpload(file);
  }

  /// Dosyayı güvenli şekilde backend'e yükle.
  ///
  /// Backend:
  /// - Kimlik doğrulama kontrolü yapar
  /// - Multer ile dosya boyutu ve türünü kontrol eder
  /// - ClamAV ile virüs taraması yapar
  /// - Sharp ile EXIF metadata'sını temizler
  /// - Firebase Storage'a yükler
  ///
  /// Returns: Download URL veya null (hata durumunda)
  /// Throws: Exception if validation fails or virus detected (no fallback for these)
  static Future<String?> uploadSecure(File file) async {
    // 1. İstemci tarafı doğrulama (fallback yapma, hata fırlat)
    final validationError = await validateBeforeUpload(file);
    if (validationError != null) {
      debugPrint('❌ Dosya doğrulama hatası: $validationError');
      throw Exception(validationError);
    }

    try {
      // 2. Auth token al
      final token = await AuthTokenManager.instance.getValidIdToken();
      if (token == null) {
        throw Exception('Kimlik doğrulama gerekli. Lütfen giriş yapın.');
      }

      // 3. Multipart request oluştur
      final uri = Uri.parse('$_backendUrl/api/upload');
      final request = http.MultipartRequest('POST', uri);

      // Auth header ekle
      request.headers['Authorization'] = 'Bearer $token';

      // Dosyayı ekle
      final fileBytes = await file.readAsBytes();
      final multipartFile = http.MultipartFile.fromBytes(
        'file',
        fileBytes,
        filename: file.path.split('/').last.split('\\').last,
      );
      request.files.add(multipartFile);

      debugPrint('📤 Backend\'e yükleniyor (güvenli): ${file.path}');

      // 4. Request gönder
      final streamedResponse = await request.send().timeout(
        const Duration(seconds: 30),
        onTimeout: () {
          throw BackendUnavailableException('Timeout');
        },
      );

      final response = await http.Response.fromStream(streamedResponse);

      // 5. Response'u işle
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        if (data['success'] == true) {
          final downloadUrl = data['downloadUrl'] as String?;
          debugPrint('✅ Dosya güvenli yükleme ile başarılı: $downloadUrl');
          return downloadUrl;
        } else {
          throw BackendUnavailableException(data['error'] ?? 'Backend error');
        }
      } else if (response.statusCode == 422) {
        // Virüs tespit edildi - FALLBACK YAPMA!
        final data = jsonDecode(response.body);
        final virusName = data['virus'] ?? 'Bilinmeyen';
        debugPrint('🚨 Virüs tespit edildi: $virusName');
        throw Exception('Virüs tespit edildi: $virusName');
      } else if (response.statusCode == 429) {
        // Rate limit - kullanıcı hatası, fallback yapma
        throw Exception(
            'Çok fazla yükleme denemesi. Lütfen daha sonra tekrar deneyin.');
      } else if (response.statusCode == 401) {
        // Auth hatası - kullanıcı hatası, fallback yapma
        throw Exception('Oturum süresi doldu. Lütfen yeniden giriş yapın.');
      } else if (response.statusCode >= 500) {
        // Server hatası - fallback yapılabilir
        throw BackendUnavailableException(
            'Server error ${response.statusCode}');
      } else {
        // Diğer hatalar - fallback yapılabilir
        throw BackendUnavailableException(
            'Backend error ${response.statusCode}');
      }
    } on BackendUnavailableException catch (e) {
      debugPrint('⚠️  Backend kullanılamıyor: ${e.message}');
      rethrow; // Caller fallback yapacak
    } catch (e) {
      if (e is Exception && e.toString().contains('Virüs tespit edildi')) {
        rethrow; // Virüs hatalarını fallback yapma
      }
      if (e is Exception && e.toString().contains('Çok fazla yükleme')) {
        rethrow; // Rate limit hatalarını fallback yapma
      }
      if (e is Exception && e.toString().contains('Oturum süresi doldu')) {
        rethrow; // Auth hatalarını fallback yapma
      }
      // Network hataları vs. - fallback yapılabilir
      debugPrint('⚠️  Backend bağlantı hatası: $e');
      throw BackendUnavailableException(e.toString());
    }
  }
}

/// Backend kullanılamaz durumu (fallback yapılabilir)
class BackendUnavailableException implements Exception {
  final String message;
  BackendUnavailableException(this.message);

  @override
  String toString() => 'BackendUnavailable: $message';
}
