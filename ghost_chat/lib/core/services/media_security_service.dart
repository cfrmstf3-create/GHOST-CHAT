import 'dart:io';
import 'package:flutter/foundation.dart';
import '../security/input_sanitizer.dart';
import '../security/auth_token_manager.dart';
import 'media_service.dart';

/// Güvenli medya yükleme servisi.
///
/// Dosyayı istemcide doğrular, ardından Firebase Storage'a yükler.
class MediaSecurityService {
  MediaSecurityService._();

  /// Dosyayı yüklemeden önce istemci tarafında doğrula.
  ///
  /// Uzantı, MIME type, magic bytes ve boyut kontrolü yapar.
  /// Hata varsa açıklama döner, yoksa null.
  static Future<String?> validateBeforeUpload(File file) async {
    return await FileSecurity.validateFileUpload(file);
  }

  /// Doğrulanmış dosyayı Firebase Storage'a yükler.
  static Future<String?> uploadSecure(File file) async {
    final validationError = await validateBeforeUpload(file);
    if (validationError != null) {
      debugPrint('❌ Dosya doğrulama hatası: $validationError');
      throw Exception(validationError);
    }

    final token = await AuthTokenManager.instance.getValidIdToken();
    if (token == null) {
      throw Exception('Kimlik doğrulama gerekli. Lütfen giriş yapın.');
    }

    final ext = FileSecurity.extensionOf(file.path);
    final String? url;
    if (FileSecurity.allowedImageExtensions.contains(ext)) {
      url = await MediaService.processAndUploadImage(file);
    } else if (FileSecurity.allowedVideoExtensions.contains(ext)) {
      url = await MediaService.processAndUploadVideo(file);
    } else {
      url = await MediaService.processAndUploadDocument(file);
    }
    if (url == null || url.isEmpty) {
      throw BackendUnavailableException('Firebase Storage yüklemesi başarısız');
    }
    return url;
  }
}

/// Backend kullanılamaz durumu (fallback yapılabilir)
class BackendUnavailableException implements Exception {
  final String message;
  BackendUnavailableException(this.message);

  @override
  String toString() => 'BackendUnavailable: $message';
}
