import 'dart:convert';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:mime/mime.dart';
import '../security/input_sanitizer.dart';
import '../security/pinned_http_client.dart';
import '../security/watermark_service.dart';
import 'app_data_service.dart';
import 'package:firebase_auth/firebase_auth.dart';

class MediaService {
  static const String _storageBucket = 'ghost-chat-ae9f9.appspot.com';

  /// Masaüstü ve tüm platformlarda dosya/resim seçici açar.
  static Future<File?> pickImage() async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['jpg', 'jpeg', 'png', 'gif', 'webp'],
        allowMultiple: false,
      );

      if (result != null && result.files.isNotEmpty) {
        final path = result.files.single.path;
        if (path != null && path.isNotEmpty) {
          final file = File(path);
          // Güvenlik: Magic-byte ve uzantı doğrulaması
          final err = await FileSecurity.validateImageUpload(file);
          if (err != null) {
            debugPrint('Güvenlik uyarısı: $err');
            return null;
          }
          return file;
        }
      }
    } catch (e) {
      debugPrint('MediaService.pickImage hatası: $e');
    }
    return null;
  }

  /// Video seçici açar (.mp4, .mkv, .mov, .webm, .avi)
  static Future<File?> pickVideo() async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['mp4', 'mkv', 'mov', 'webm', 'avi'],
        allowMultiple: false,
      );

      if (result != null && result.files.isNotEmpty) {
        final path = result.files.single.path;
        if (path != null && path.isNotEmpty) {
          return File(path);
        }
      }
    } catch (e) {
      debugPrint('MediaService.pickVideo hatası: $e');
    }
    return null;
  }

  /// Genel dosya seçici.
  static Future<File?> pickAnyFile() async {
    try {
      final result = await FilePicker.platform.pickFiles(
        allowMultiple: false,
      );

      if (result != null && result.files.isNotEmpty) {
        final path = result.files.single.path;
        if (path != null && path.isNotEmpty) {
          return File(path);
        }
      }
    } catch (e) {
      debugPrint('MediaService.pickAnyFile hatası: $e');
    }
    return null;
  }

  /// Resmi Base64 Veri URI formatına çevirir (küçük ve orta boyutlu görseller için offline-ready).
  static Future<String> fileToBase64DataUri(File file) async {
    final bytes = await file.readAsBytes();
    final ext = file.path.split('.').last.toLowerCase();
    final mime = ext == 'png'
        ? 'image/png'
        : ext == 'gif'
            ? 'image/gif'
            : ext == 'webp'
                ? 'image/webp'
                : 'image/jpeg';
    final base64String = base64Encode(bytes);
    return 'data:$mime;base64,$base64String';
  }

  /// Resmi önce Firebase Storage REST'e yüklemeyi dener; başarısız olursa optimize Base64 Data URI olarak döner.
  static Future<String?> processAndUploadImage(File file) async {
    try {
      // Güvenlik: Kapsamlı dosya doğrulama (uzantı, MIME, magic bytes, boyut)
      final validationError = await FileSecurity.validateFileUpload(file);
      if (validationError != null) {
        throw Exception(validationError);
      }

      // Watermarking: Eğer ayarları açıksa filigran gömülür
      File fileToUpload = file;
      if (AppDataService.instance.watermarkingEnabled) {
        final currentUser = FirebaseAuth.instance.currentUser;
        if (currentUser != null) {
          final watermarkData = '${currentUser.uid}|${DateTime.now().millisecondsSinceEpoch}';
          final watermarkedFile = await WatermarkService.instance.embedWatermark(file, watermarkData);
          if (watermarkedFile != null) {
            fileToUpload = watermarkedFile;
            debugPrint('✅ Watermark embedded before upload');
          } else {
            debugPrint('⚠️ Watermark embedding failed, uploading original');
          }
        }
      }

      final bytes = await fileToUpload.readAsBytes();

      final fileName =
          'media_${DateTime.now().millisecondsSinceEpoch}_${fileToUpload.path.split('/').last.split('\\').last}';

      // 1. Firebase Storage REST upload dene
      try {
        // MIME type'ı magic bytes ile tespit edilenden al
        final detectedMime = FileSecurity.detectImageMime(bytes);
        final contentType = detectedMime ?? lookupMimeType(fileToUpload.path) ?? 'application/octet-stream';

        final uri = Uri.parse(
          'https://firebasestorage.googleapis.com/v0/b/$_storageBucket/o?uploadType=media&name=uploads/$fileName',
        );

        final response = await SecureHttp.client
            .post(
              uri,
              headers: {'Content-Type': contentType},
              body: bytes,
            )
            .timeout(const Duration(seconds: 10));

        if (response.statusCode == 200 || response.statusCode == 201) {
          final data = jsonDecode(response.body);
          final downloadToken = data['downloadTokens'] ?? '';
          final publicUrl =
              'https://firebasestorage.googleapis.com/v0/b/$_storageBucket/o/uploads%2F$fileName?alt=media&token=$downloadToken';
          
          // Watermarked geçici dosyayı temizle
          if (fileToUpload != file) {
            try {
              await fileToUpload.delete();
            } catch (_) {}
          }
          
          return publicUrl;
        }
      } catch (uploadErr) {
        debugPrint(
            'Firebase Storage upload yapılamadı, Base64 fallback kullanılıyor: $uploadErr');
      }

      // 2. Fallback: Base64 Data URI
      final result = await fileToBase64DataUri(fileToUpload);
      
      // Watermarked geçici dosyayı temizle
      if (fileToUpload != file) {
        try {
          await fileToUpload.delete();
        } catch (_) {}
      }
      
      return result;
    } catch (e) {
      debugPrint('MediaService.processAndUploadImage hatası: $e');
      return null;
    }
  }
}
